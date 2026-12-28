import {
  BLOB_CHUNK_BYTES,
  BLOB_GET_CHUNK_WINDOW,
  CORS_HEADERS,
  D1_BATCH_MAX_BYTES,
  D1_BATCH_STATEMENTS,
  MAX_BLOB_BYTES,
  ORPHAN_CHUNK_GRACE_MS,
  SAFE_INLINE_IMAGE_MIME_TYPES,
} from './constants.js';
import { ensureSchema, executeBatches, forEachSqlInChunk } from './db.js';
import {
  base64ToBytes,
  bytesToBase64,
  errorResponse,
  isValidSha256,
  jsonResponse,
  readJsonBody,
  sha256Hex,
} from './http.js';
import {
  detectBlobFormat,
  normalizeStrictSha256List,
  parseJsonArrayField,
  sanitizeBlobMimeType,
} from './sanitizers.js';

/**
 * @typedef {import('./http.js').D1PreparedStatement} D1PreparedStatement
 * @typedef {import('./http.js').D1Result} D1Result
 * @typedef {import('./http.js').WorkerEnv} WorkerEnv
 */

/**
 * Checks which SHA-256 blob hashes already exist in D1 and which are missing.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleBlobCheck(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const rawHashes = Array.isArray(body.hashes) ? body.hashes : null;
  if (!rawHashes) {
    return errorResponse('hashes 必须是数组', 400, 'INVALID_HASHES');
  }

  const normalized = normalizeStrictSha256List(rawHashes);
  if (normalized.hashes === null) {
    return errorResponse(
      `无效的 SHA-256 哈希: ${String(normalized.invalidHash)}`,
      400,
      'INVALID_HASH',
    );
  }
  const uniqueHashes = normalized.hashes;

  const existingSet = new Set();
  if (uniqueHashes.length > 0) {
    /** @type {D1PreparedStatement[]} */
    const statements = [];
    forEachSqlInChunk(uniqueHashes, (chunk, placeholders) => {
      statements.push(
        env.DB.prepare(
          `SELECT hash FROM sync_images WHERE hash IN (${placeholders})`,
        ).bind(...chunk),
      );
    });
    const batchResults = await executeBatches(env.DB, statements);
    for (const res of batchResults) {
      for (const row of res?.results || []) {
        existingSet.add(String(row.hash));
      }
    }
  }

  /** @type {string[]} */
  const existing = [];
  /** @type {string[]} */
  const missing = [];
  for (const h of uniqueHashes) {
    if (existingSet.has(h)) existing.push(h);
    else missing.push(h);
  }

  return jsonResponse({ ok: true, existing, missing });
}

/**
 * Parses a strictly non-negative integer `Content-Length` header value, or returns `null`.
 * @param {string | null} rawHeader
 * @returns {number | null}
 */
function parseNumericContentLength(rawHeader) {
  if (typeof rawHeader !== 'string') return null;
  const trimmed = rawHeader.trim();
  if (!/^\d+$/.test(trimmed)) return null;
  const parsed = Number(trimmed);
  return Number.isSafeInteger(parsed) ? parsed : null;
}

/**
 * Handles content-addressed blob uploads (`PUT /api/blobs/:hash` and `/api/images/:hash`),
 * encoding chunks on demand and flushing each D1 batch incrementally.
 * @param {string} hashParam
 * @param {Request} request
 * @param {WorkerEnv} env
 * @param {{ isImageEndpoint?: boolean }} [options]
 * @returns {Promise<Response>}
 */
export async function handleBlobPut(
  hashParam,
  request,
  env,
  { isImageEndpoint = false } = {},
) {
  const hash = hashParam.toLowerCase();
  if (!isValidSha256(hash)) {
    return errorResponse('无效的 SHA-256 哈希', 400, 'INVALID_HASH');
  }

  const declaredLength = parseNumericContentLength(
    request.headers.get('Content-Length'),
  );
  if (declaredLength !== null && declaredLength > MAX_BLOB_BYTES) {
    return errorResponse(
      `文件大小超过 ${MAX_BLOB_BYTES / (1024 * 1024)} MiB 限制`,
      413,
      'BLOB_TOO_LARGE',
    );
  }

  await ensureSchema(env.DB);

  const existing = await env.DB.prepare(
    'SELECT hash, size_bytes FROM sync_images WHERE hash = ?',
  )
    .bind(hash)
    .first();
  if (existing) {
    return jsonResponse({
      ok: true,
      hash,
      sizeBytes: Number(existing.size_bytes),
      deduplicated: true,
    });
  }

  const buffer = await request.arrayBuffer();
  if (buffer.byteLength === 0) {
    return errorResponse('文件内容不能为空', 400, 'EMPTY_BLOB');
  }
  if (buffer.byteLength > MAX_BLOB_BYTES) {
    return errorResponse(
      `文件大小超过 ${MAX_BLOB_BYTES / (1024 * 1024)} MiB 限制`,
      413,
      'BLOB_TOO_LARGE',
    );
  }

  const actualHash = await sha256Hex(buffer);
  if (actualHash !== hash) {
    return errorResponse('文件内容 SHA-256 校验不匹配', 400, 'HASH_MISMATCH');
  }

  const bytes = new Uint8Array(buffer);
  const { mimeType, ext } = detectBlobFormat(
    bytes,
    request.headers.get('X-Blob-Ext') || request.headers.get('X-Image-Ext'),
    request.headers.get('Content-Type'),
    { isImageEndpoint },
  );
  const chunkCount = Math.ceil(bytes.length / BLOB_CHUNK_BYTES);
  const createdAt = new Date().toISOString();

  /** @type {D1PreparedStatement[]} */
  let pendingStatements = [];
  let pendingBytes = 0;

  /**
   * Flushes the current D1 statement slice and releases encoded Base64 strings.
   * @returns {Promise<D1Result[]>}
   */
  async function flushPendingBatch() {
    if (pendingStatements.length === 0) return [];
    const results = await env.DB.batch(pendingStatements);
    pendingStatements = [];
    pendingBytes = 0;
    return results;
  }

  for (let i = 0; i < chunkCount; i++) {
    const start = i * BLOB_CHUNK_BYTES;
    const end = Math.min(start + BLOB_CHUNK_BYTES, bytes.length);
    const b64 = bytesToBase64(bytes.subarray(start, end));
    const stmtBytes = b64.length + hash.length + createdAt.length + 128;

    if (
      pendingStatements.length >= D1_BATCH_STATEMENTS ||
      (pendingStatements.length > 0 &&
        pendingBytes + stmtBytes > D1_BATCH_MAX_BYTES)
    ) {
      await flushPendingBatch();
    }

    pendingStatements.push(
      env.DB.prepare(
        'INSERT OR REPLACE INTO sync_image_chunks (hash, chunk_index, data_b64, created_at) VALUES (?, ?, ?, ?)',
      ).bind(hash, i, b64, createdAt),
    );
    pendingBytes += stmtBytes;
  }

  // 元信息最后写入，且仅在已落盘分块数完整等于 chunkCount 时提交，防止并发 GC 或中途中断留下残缺元数据
  const commitStmt = env.DB.prepare(
    `INSERT OR REPLACE INTO sync_images (hash, mime_type, ext, size_bytes, chunk_count, created_at)
     SELECT ?, ?, ?, ?, ?, ?
     WHERE (SELECT COUNT(*) FROM sync_image_chunks WHERE hash = ?) = ?
     RETURNING hash`,
  ).bind(
    hash,
    mimeType,
    ext,
    bytes.length,
    chunkCount,
    createdAt,
    hash,
    chunkCount,
  );
  const commitBytes =
    hash.length * 2 + mimeType.length + ext.length + createdAt.length + 192;

  if (
    pendingStatements.length >= D1_BATCH_STATEMENTS ||
    (pendingStatements.length > 0 &&
      pendingBytes + commitBytes > D1_BATCH_MAX_BYTES)
  ) {
    await flushPendingBatch();
  }

  pendingStatements.push(commitStmt);
  const finalBatchResults = await flushPendingBatch();
  const commitResult = finalBatchResults.at(-1);
  if (!commitResult?.results?.length) {
    return errorResponse(
      '文件分块写入中断，请重试上传',
      409,
      'UPLOAD_INTERRUPTED',
    );
  }

  return jsonResponse({
    ok: true,
    hash,
    mimeType,
    ext,
    sizeBytes: bytes.length,
    chunkCount,
    deduplicated: false,
  });
}

/**
 * Builds hardened download response headers for a blob.
 * @param {string} hash
 * @param {string} contentType
 * @param {number | null} contentLength
 * @returns {Record<string, string>}
 */
function buildBlobDownloadHeaders(hash, contentType, contentLength) {
  /** @type {Record<string, string>} */
  const headers = {
    'Content-Type': contentType,
    'Cache-Control': 'private, max-age=31536000, immutable',
    'X-Content-Type-Options': 'nosniff',
    ETag: `"${hash}"`,
    ...CORS_HEADERS,
  };
  if (contentLength !== null) {
    headers['Content-Length'] = String(contentLength);
  }
  if (!SAFE_INLINE_IMAGE_MIME_TYPES.has(contentType)) {
    headers['Content-Disposition'] = 'attachment';
  }
  return headers;
}

/**
 * Handles content-addressed blob downloads (`GET /api/blobs/:hash` and `/api/images/:hash`),
 * streaming multi-chunk blobs in bounded chunk windows to avoid full-blob memory buffering.
 * @param {string} hashParam
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleBlobGet(hashParam, env) {
  const hash = hashParam.toLowerCase();
  if (!isValidSha256(hash)) {
    return errorResponse('无效的 SHA-256 哈希', 400, 'INVALID_HASH');
  }

  const [metaRes, countRes, firstWindowRes] = await env.DB.batch([
    env.DB.prepare(
      'SELECT mime_type, size_bytes, chunk_count FROM sync_images WHERE hash = ?',
    ).bind(hash),
    env.DB.prepare(
      'SELECT COUNT(*) AS cnt FROM sync_image_chunks WHERE hash = ?',
    ).bind(hash),
    env.DB.prepare(
      'SELECT chunk_index, data_b64 FROM sync_image_chunks WHERE hash = ? AND chunk_index < ? ORDER BY chunk_index ASC',
    ).bind(hash, BLOB_GET_CHUNK_WINDOW),
  ]);

  const meta = metaRes?.results?.[0] ?? null;
  if (!meta) {
    return errorResponse('文件不存在', 404, 'NOT_FOUND');
  }

  const expectedChunks = Number(meta.chunk_count);
  const actualChunks = Number(countRes?.results?.[0]?.cnt ?? 0);
  const firstWindow = firstWindowRes?.results || [];
  const expectedFirstWindow = Math.min(expectedChunks, BLOB_GET_CHUNK_WINDOW);

  if (
    !Number.isInteger(expectedChunks) ||
    expectedChunks <= 0 ||
    actualChunks !== expectedChunks ||
    firstWindow.length !== expectedFirstWindow
  ) {
    return errorResponse('文件分块数据不完整', 500, 'CORRUPT_BLOB');
  }

  const contentType = sanitizeBlobMimeType(meta.mime_type);

  // Single-chunk fast path: decode directly from the first D1 batch in one round-trip
  if (expectedChunks === 1) {
    const bytes = base64ToBytes(String(firstWindow[0].data_b64));
    const headers = buildBlobDownloadHeaders(hash, contentType, bytes.length);
    return new Response(bytes, {
      status: 200,
      headers,
    });
  }

  const metaSizeBytes = Number(meta.size_bytes);
  const contentLength =
    Number.isInteger(metaSizeBytes) && metaSizeBytes >= 0
      ? metaSizeBytes
      : null;
  const headers = buildBlobDownloadHeaders(hash, contentType, contentLength);

  /** @type {Array<Record<string, unknown> | null>} */
  let currentWindow = firstWindow.slice();
  let windowPos = 0;
  let nextChunkIndex = firstWindow.length;

  const stream = new ReadableStream({
    async pull(controller) {
      try {
        while (windowPos >= currentWindow.length) {
          if (nextChunkIndex >= expectedChunks) {
            currentWindow = [];
            controller.close();
            return;
          }
          const windowEnd = Math.min(
            nextChunkIndex + BLOB_GET_CHUNK_WINDOW,
            expectedChunks,
          );
          const expectedCount = windowEnd - nextChunkIndex;
          const res = await env.DB.prepare(
            'SELECT chunk_index, data_b64 FROM sync_image_chunks WHERE hash = ? AND chunk_index >= ? AND chunk_index < ? ORDER BY chunk_index ASC',
          )
            .bind(hash, nextChunkIndex, windowEnd)
            .all();
          const rows = res?.results || [];
          if (rows.length !== expectedCount) {
            controller.error(new Error('文件分块数据不完整'));
            return;
          }
          currentWindow = rows.slice();
          windowPos = 0;
          nextChunkIndex = windowEnd;
        }

        const row = currentWindow[windowPos];
        currentWindow[windowPos] = null;
        windowPos++;
        if (!row || typeof row.data_b64 !== 'string') {
          controller.error(new Error('文件分块数据损坏'));
          return;
        }
        const decoded = base64ToBytes(row.data_b64);
        controller.enqueue(decoded);

        if (
          windowPos >= currentWindow.length &&
          nextChunkIndex >= expectedChunks
        ) {
          currentWindow = [];
          controller.close();
        }
      } catch (err) {
        controller.error(err);
      }
    },
    cancel() {
      currentWindow = [];
    },
  });

  return new Response(stream, {
    status: 200,
    headers,
  });
}

/**
 * Reclaims unreferenced blobs and expired orphan chunks past the upload grace period.
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleBlobGc(env) {
  await ensureSchema(env.DB);
  const [entryRowsRes, docRowsRes, blobRowsRes] = await Promise.all([
    env.DB.prepare(
      `SELECT preview_hash, references_json, vibes_json FROM sync_entries
       WHERE deleted_at IS NULL
         AND (preview_hash IS NOT NULL OR references_json != '[]' OR vibes_json != '[]')`,
    ).all(),
    env.DB.prepare(
      `SELECT blob_hashes_json FROM sync_documents
       WHERE deleted_at IS NULL
         AND blob_hashes_json != '[]'
         AND blob_hashes_json != ''`,
    ).all(),
    env.DB.prepare('SELECT hash FROM sync_images').all(),
  ]);

  const referencedHashes = new Set();
  for (const row of entryRowsRes?.results || []) {
    if (row.preview_hash)
      referencedHashes.add(String(row.preview_hash).toLowerCase());
    for (const ref of parseJsonArrayField(row.references_json)) {
      if (
        ref &&
        typeof ref === 'object' &&
        'imageHash' in ref &&
        typeof ref.imageHash === 'string' &&
        ref.imageHash
      ) {
        referencedHashes.add(ref.imageHash.toLowerCase());
      }
    }
    for (const vibe of parseJsonArrayField(row.vibes_json)) {
      if (
        vibe &&
        typeof vibe === 'object' &&
        'rawImageHash' in vibe &&
        typeof vibe.rawImageHash === 'string' &&
        vibe.rawImageHash
      ) {
        referencedHashes.add(vibe.rawImageHash.toLowerCase());
      }
      if (
        vibe &&
        typeof vibe === 'object' &&
        'thumbnailHash' in vibe &&
        typeof vibe.thumbnailHash === 'string' &&
        vibe.thumbnailHash
      ) {
        referencedHashes.add(vibe.thumbnailHash.toLowerCase());
      }
    }
  }

  for (const row of docRowsRes?.results || []) {
    for (const hash of parseJsonArrayField(row.blob_hashes_json)) {
      if (typeof hash === 'string' && hash) {
        referencedHashes.add(hash.toLowerCase());
      }
    }
  }

  const orphanHashes = (blobRowsRes?.results || [])
    .map((r) => String(r.hash).toLowerCase())
    .filter((h) => !referencedHashes.has(h));

  /** @type {D1PreparedStatement[]} */
  const statements = [];
  forEachSqlInChunk(orphanHashes, (chunk, placeholders) => {
    statements.push(
      env.DB.prepare(
        `DELETE FROM sync_image_chunks WHERE hash IN (${placeholders})`,
      ).bind(...chunk),
      env.DB.prepare(
        `DELETE FROM sync_images WHERE hash IN (${placeholders})`,
      ).bind(...chunk),
    );
  });
  // 仅回收超过宽限期（默认 15 分钟）且无对应 sync_images 记录的孤儿分块行，避免误删在途多批大文件上传
  const orphanCutoffIso = new Date(
    Date.now() - ORPHAN_CHUNK_GRACE_MS,
  ).toISOString();
  statements.push(
    env.DB.prepare(
      `DELETE FROM sync_image_chunks
       WHERE created_at < ?
         AND NOT EXISTS (
           SELECT 1 FROM sync_images WHERE sync_images.hash = sync_image_chunks.hash
         )`,
    ).bind(orphanCutoffIso),
  );
  await executeBatches(env.DB, statements);

  return jsonResponse({
    ok: true,
    deletedImages: orphanHashes.length,
    deletedBlobs: orphanHashes.length,
  });
}

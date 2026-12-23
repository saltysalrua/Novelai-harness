import {
  BLOB_CHUNK_BYTES,
  CORS_HEADERS,
  MAX_BLOB_BYTES,
  ORPHAN_CHUNK_GRACE_MS,
  SAFE_INLINE_IMAGE_MIME_TYPES,
  SQL_IN_BATCH_SIZE,
} from './constants.js';
import { ensureSchema, executeBatches } from './db.js';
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
  parseJsonArrayField,
  sanitizeBlobMimeType,
} from './sanitizers.js';

export async function handleBlobCheck(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const rawHashes = Array.isArray(body?.hashes) ? body.hashes : null;
  if (!rawHashes) {
    return errorResponse('hashes 必须是数组', 400, 'INVALID_HASHES');
  }

  const uniqueHashes = [];
  const seen = new Set();
  for (const h of rawHashes) {
    const clean = typeof h === 'string' ? h.trim().toLowerCase() : '';
    if (!isValidSha256(clean)) {
      return errorResponse(
        `无效的 SHA-256 哈希: ${String(h)}`,
        400,
        'INVALID_HASH',
      );
    }
    if (!seen.has(clean)) {
      seen.add(clean);
      uniqueHashes.push(clean);
    }
  }

  const existingSet = new Set();
  if (uniqueHashes.length > 0) {
    const statements = [];
    for (let i = 0; i < uniqueHashes.length; i += SQL_IN_BATCH_SIZE) {
      const chunk = uniqueHashes.slice(i, i + SQL_IN_BATCH_SIZE);
      const placeholders = chunk.map(() => '?').join(', ');
      statements.push(
        env.DB.prepare(
          `SELECT hash FROM sync_images WHERE hash IN (${placeholders})`,
        ).bind(...chunk),
      );
    }
    const batchResults = await executeBatches(env.DB, statements);
    for (const res of batchResults) {
      for (const row of res?.results || []) {
        existingSet.add(row.hash);
      }
    }
  }

  const existing = [];
  const missing = [];
  for (const h of uniqueHashes) {
    if (existingSet.has(h)) existing.push(h);
    else missing.push(h);
  }

  return jsonResponse({ ok: true, existing, missing });
}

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

  const statements = [];
  const statementBytes = [];
  for (let i = 0; i < chunkCount; i++) {
    const start = i * BLOB_CHUNK_BYTES;
    const end = Math.min(start + BLOB_CHUNK_BYTES, bytes.length);
    const b64 = bytesToBase64(bytes.subarray(start, end));
    statements.push(
      env.DB.prepare(
        'INSERT OR REPLACE INTO sync_image_chunks (hash, chunk_index, data_b64, created_at) VALUES (?, ?, ?, ?)',
      ).bind(hash, i, b64, createdAt),
    );
    statementBytes.push(b64.length + hash.length + createdAt.length + 128);
  }

  // 元信息最后写入，且仅在已落盘分块数完整等于 chunkCount 时提交，防止并发 GC 或中途中断留下残缺元数据
  statements.push(
    env.DB.prepare(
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
    ),
  );
  statementBytes.push(
    hash.length * 2 + mimeType.length + ext.length + createdAt.length + 192,
  );

  const batchResults = await executeBatches(env.DB, statements, statementBytes);
  const commitResult = batchResults.at(-1);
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

export async function handleBlobGet(hashParam, env) {
  const hash = hashParam.toLowerCase();
  if (!isValidSha256(hash)) {
    return errorResponse('无效的 SHA-256 哈希', 400, 'INVALID_HASH');
  }

  const [metaRes, chunksRes] = await env.DB.batch([
    env.DB.prepare(
      'SELECT mime_type, size_bytes, chunk_count FROM sync_images WHERE hash = ?',
    ).bind(hash),
    env.DB.prepare(
      'SELECT data_b64 FROM sync_image_chunks WHERE hash = ? ORDER BY chunk_index ASC',
    ).bind(hash),
  ]);

  const meta = metaRes?.results?.[0] ?? null;
  if (!meta) {
    return errorResponse('文件不存在', 404, 'NOT_FOUND');
  }

  const chunks = chunksRes?.results || [];
  if (chunks.length !== Number(meta.chunk_count)) {
    return errorResponse('文件分块数据不完整', 500, 'CORRUPT_BLOB');
  }

  const decodedParts = chunks.map((c) => base64ToBytes(c.data_b64));
  const totalBytes = decodedParts.reduce((acc, part) => acc + part.length, 0);
  const combined = new Uint8Array(totalBytes);
  let offset = 0;
  for (const part of decodedParts) {
    combined.set(part, offset);
    offset += part.length;
  }

  const contentType = sanitizeBlobMimeType(meta.mime_type);
  const headers = {
    'Content-Type': contentType,
    'Content-Length': String(combined.length),
    'Cache-Control': 'private, max-age=31536000, immutable',
    'X-Content-Type-Options': 'nosniff',
    ETag: `"${hash}"`,
    ...CORS_HEADERS,
  };
  if (!SAFE_INLINE_IMAGE_MIME_TYPES.has(contentType)) {
    headers['Content-Disposition'] = 'attachment';
  }

  return new Response(combined, {
    status: 200,
    headers,
  });
}

export async function handleBlobGc(env) {
  await ensureSchema(env.DB);
  const [entryRowsRes, docRowsRes, blobRowsRes] = await Promise.all([
    env.DB.prepare(
      `SELECT preview_hash, references_json, vibes_json FROM sync_entries
       WHERE deleted_at IS NULL`,
    ).all(),
    env.DB.prepare(
      `SELECT blob_hashes_json FROM sync_documents
       WHERE deleted_at IS NULL`,
    ).all(),
    env.DB.prepare('SELECT hash FROM sync_images').all(),
  ]);

  const referencedHashes = new Set();
  for (const row of entryRowsRes?.results || []) {
    if (row.preview_hash)
      referencedHashes.add(String(row.preview_hash).toLowerCase());
    for (const ref of parseJsonArrayField(row.references_json)) {
      if (ref && typeof ref.imageHash === 'string' && ref.imageHash) {
        referencedHashes.add(ref.imageHash.toLowerCase());
      }
    }
    for (const vibe of parseJsonArrayField(row.vibes_json)) {
      if (vibe && typeof vibe.rawImageHash === 'string' && vibe.rawImageHash) {
        referencedHashes.add(vibe.rawImageHash.toLowerCase());
      }
      if (
        vibe &&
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

  const statements = [];
  for (let i = 0; i < orphanHashes.length; i += SQL_IN_BATCH_SIZE) {
    const chunk = orphanHashes.slice(i, i + SQL_IN_BATCH_SIZE);
    const placeholders = chunk.map(() => '?').join(', ');
    statements.push(
      env.DB.prepare(
        `DELETE FROM sync_image_chunks WHERE hash IN (${placeholders})`,
      ).bind(...chunk),
      env.DB.prepare(
        `DELETE FROM sync_images WHERE hash IN (${placeholders})`,
      ).bind(...chunk),
    );
  }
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

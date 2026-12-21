/**
 * NovelAI Harness 全域云同步 Cloudflare Worker (Free Tier + D1, Protocol v2)
 *
 * 特性：
 * - 零绑卡免费方案：仅依赖 Cloudflare Workers (100k req/天) + D1 SQLite (5GB 免费空间)
 * - 极致省额度批量协议：POST /api/v2/sync/pull 与 /api/v2/sync/push 单次请求覆盖全部已选模块，
 *   按 sync_scope_meta revision 零读短路，无变更时全模块检查仅耗 1 次 Worker 请求与极少 D1 行读
 * - 通用 SHA-256 内容寻址去重块存储（每块 256 KiB），同时承载预览图、参考图、技能包文件、
 *   水印图、会话图片与 gzip 向量包，并统一参与孤儿 GC
 * - 100% 向后兼容 v1 词库接口 (/api/sync, /api/sync/push, /api/images/*) 与自动表结构迁移
 * - Bearer Token 鉴权 (常量时间 SHA-256 比较，未配置 SYNC_TOKEN 时拒绝服务)
 */

const PROTOCOL_VERSION = 2;
const WORKER_VERSION = '2.0.0';
const MAX_BLOB_BYTES = 8 * 1024 * 1024; // 8 MiB
const MAX_DOC_PAYLOAD_BYTES = 512 * 1024; // 512 KiB (< 1 MB D1 行限制)
const BLOB_CHUNK_BYTES = 256 * 1024; // 256 KiB -> Base64 ~342 KiB (< 1 MB D1 限制)
const SQL_IN_BATCH_SIZE = 50; // D1 单条 SQL 绑定参数上限 100，保守按 50 分片
const D1_BATCH_STATEMENTS = 50;

const SAFE_INLINE_IMAGE_MIME_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
]);

const SAFE_BLOB_MIME_TYPES = new Set([
  ...SAFE_INLINE_IMAGE_MIME_TYPES,
  'application/gzip',
  'application/json',
  'text/plain; charset=utf-8',
  'application/octet-stream',
]);

const DOCUMENT_SCOPES = new Set([
  'prompt_inbox',
  'agent_bundle',
  'preferences',
  'usage_ledger',
  'provider_profiles',
  'sessions',
  'library_vectors',
]);

const ALL_SCOPES = new Set(['prompt_library', ...DOCUMENT_SCOPES]);

const WORKER_CAPABILITIES = [
  'prompt_library',
  'prompt_inbox',
  'agent_bundle',
  'preferences',
  'usage_ledger',
  'provider_profiles',
  'sessions',
  'library_vectors',
  'blobs',
  'batch_v2',
];

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
  'Access-Control-Allow-Headers':
    'Authorization, Content-Type, X-Image-Ext, X-Blob-Ext',
  'Access-Control-Max-Age': '86400',
};

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...CORS_HEADERS,
    },
  });
}

function errorResponse(message, status = 400, code = 'BAD_REQUEST') {
  return jsonResponse({ ok: false, error: message, code }, status);
}

function isValidSha256(value) {
  return typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
}

function normalizeNamespace(raw) {
  const value = (typeof raw === 'string' ? raw : '').trim();
  if (!value) return 'default';
  if (value.length > 64 || !/^[a-zA-Z0-9._-]+$/.test(value)) {
    return null;
  }
  return value;
}

function parseTimestampMs(iso) {
  if (typeof iso !== 'string' || !iso.trim()) return null;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? ms : null;
}

function normalizeIsoString(raw, fallbackIso) {
  const ms = parseTimestampMs(raw);
  if (ms === null) return fallbackIso;
  return new Date(ms).toISOString();
}

async function timingSafeTokenEqual(expected, actual) {
  const encoder = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    crypto.subtle.digest('SHA-256', encoder.encode(actual)),
  ]);
  const bytesA = new Uint8Array(hashA);
  const bytesB = new Uint8Array(hashB);
  let diff = expected.length ^ actual.length;
  for (let i = 0; i < bytesA.length; i++) {
    diff |= bytesA[i] ^ bytesB[i];
  }
  return diff === 0;
}

async function authorize(request, env) {
  const configuredToken =
    typeof env.SYNC_TOKEN === 'string' ? env.SYNC_TOKEN.trim() : '';
  if (!configuredToken) {
    return errorResponse(
      'Worker 未配置 SYNC_TOKEN Secret，请先执行 wrangler secret put SYNC_TOKEN',
      500,
      'SERVER_NOT_CONFIGURED',
    );
  }
  const authHeader = request.headers.get('Authorization') || '';
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    return errorResponse('缺少有效的 Bearer Token', 401, 'UNAUTHORIZED');
  }
  const incomingToken = match[1].trim();
  const ok = await timingSafeTokenEqual(configuredToken, incomingToken);
  if (!ok) {
    return errorResponse('同步密钥验证失败', 401, 'UNAUTHORIZED');
  }
  return null;
}

async function sha256Hex(buffer) {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  const bytes = new Uint8Array(digest);
  let hex = '';
  for (let i = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex;
}

function bytesToBase64(bytes) {
  let binary = '';
  const sliceSize = 0x8000;
  for (let i = 0; i < bytes.length; i += sliceSize) {
    const slice = bytes.subarray(i, i + sliceSize);
    binary += String.fromCharCode(...slice);
  }
  return btoa(binary);
}

function base64ToBytes(b64) {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function sanitizeBlobMimeType(rawMimeType) {
  if (typeof rawMimeType !== 'string') return 'application/octet-stream';
  const trimmed = rawMimeType.trim().toLowerCase();
  if (SAFE_BLOB_MIME_TYPES.has(trimmed)) {
    return trimmed;
  }
  const base = trimmed.split(';')[0].trim();
  if (base === 'text/plain') {
    return 'text/plain; charset=utf-8';
  }
  if (SAFE_BLOB_MIME_TYPES.has(base)) {
    return base;
  }
  return 'application/octet-stream';
}

function detectBlobFormat(
  bytes,
  extHint,
  contentTypeHint,
  { isImageEndpoint = false } = {},
) {
  if (
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47 &&
    bytes[4] === 0x0d &&
    bytes[5] === 0x0a &&
    bytes[6] === 0x1a &&
    bytes[7] === 0x0a
  ) {
    return { mimeType: 'image/png', ext: 'png' };
  }
  if (
    bytes.length >= 3 &&
    bytes[0] === 0xff &&
    bytes[1] === 0xd8 &&
    bytes[2] === 0xff
  ) {
    return { mimeType: 'image/jpeg', ext: 'jpg' };
  }
  if (
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  ) {
    return { mimeType: 'image/webp', ext: 'webp' };
  }
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x47 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x38
  ) {
    return { mimeType: 'image/gif', ext: 'gif' };
  }
  if (
    !isImageEndpoint &&
    bytes.length >= 2 &&
    bytes[0] === 0x1f &&
    bytes[1] === 0x8b
  ) {
    return { mimeType: 'application/gzip', ext: 'gz' };
  }

  const cleanExt = (extHint || '')
    .trim()
    .toLowerCase()
    .replace(/^\./, '')
    .replace(/[^a-z0-9_-]/g, '')
    .slice(0, 16);
  if (cleanExt === 'jpg' || cleanExt === 'jpeg') {
    return { mimeType: 'image/jpeg', ext: 'jpg' };
  }
  if (cleanExt === 'webp') {
    return { mimeType: 'image/webp', ext: 'webp' };
  }
  if (cleanExt === 'gif') {
    return { mimeType: 'image/gif', ext: 'gif' };
  }
  if (cleanExt === 'png') {
    return { mimeType: 'image/png', ext: 'png' };
  }

  const ct = (contentTypeHint || '').split(';')[0].trim().toLowerCase();
  if (ct === 'image/jpeg') return { mimeType: 'image/jpeg', ext: 'jpg' };
  if (ct === 'image/webp') return { mimeType: 'image/webp', ext: 'webp' };
  if (ct === 'image/gif') return { mimeType: 'image/gif', ext: 'gif' };
  if (ct === 'image/png') return { mimeType: 'image/png', ext: 'png' };

  if (isImageEndpoint) {
    return { mimeType: 'image/png', ext: 'png' };
  }

  if (cleanExt === 'json' || ct === 'application/json') {
    return { mimeType: 'application/json', ext: cleanExt || 'json' };
  }
  if (
    cleanExt === 'md' ||
    cleanExt === 'txt' ||
    cleanExt === 'yaml' ||
    cleanExt === 'yml' ||
    ct === 'text/plain'
  ) {
    return { mimeType: 'text/plain; charset=utf-8', ext: cleanExt || 'txt' };
  }
  if (cleanExt === 'gz' || ct === 'application/gzip') {
    return { mimeType: 'application/gzip', ext: 'gz' };
  }
  return {
    mimeType: 'application/octet-stream',
    ext: cleanExt || 'bin',
  };
}

function parseJsonArrayField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function parseJsonObjectField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return {};
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed)
      ? parsed
      : {};
  } catch {
    return {};
  }
}

function sanitizeOptionalHash(raw) {
  if (typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase();
  return isValidSha256(clean) ? clean : null;
}

function sanitizeOptionalExt(raw, hasHash) {
  if (!hasHash || typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase().replace(/^\./, '');
  return clean ? clean.slice(0, 16) : null;
}

function sanitizeBlobHashes(rawList) {
  if (!Array.isArray(rawList)) return [];
  const out = [];
  const seen = new Set();
  for (let i = 0; i < rawList.length && out.length < 512; i++) {
    const h = sanitizeOptionalHash(rawList[i]);
    if (h && !seen.has(h)) {
      seen.add(h);
      out.push(h);
    }
  }
  return out;
}

function sanitizePreciseReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedTypes = new Set([
    'character',
    'character&style',
    'style',
    'costume',
    'outfit',
  ]);
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
    const imageHash = sanitizeOptionalHash(item.imageHash);
    if (!imageHash) continue;
    const imageExt = sanitizeOptionalExt(item.imageExt, true) || 'png';
    const rawType =
      typeof item.type === 'string' ? item.type.trim() : 'character&style';
    const type =
      rawType === 'outfit'
        ? 'costume'
        : allowedTypes.has(rawType)
          ? rawType
          : 'character&style';
    const id =
      typeof item.id === 'string' && item.id.trim()
        ? item.id.trim().slice(0, 128)
        : `ref_${i}`;
    const fileName =
      typeof item.fileName === 'string' && item.fileName.trim()
        ? item.fileName.trim().slice(0, 200)
        : null;
    const strength = Number.isFinite(Number(item.strength))
      ? Number(item.strength)
      : 1.0;
    const fidelity = Number.isFinite(Number(item.fidelity))
      ? Number(item.fidelity)
      : 1.0;
    const informationExtracted = Number.isFinite(
      Number(item.informationExtracted),
    )
      ? Number(item.informationExtracted)
      : 1.0;
    out.push({
      id,
      imageHash,
      imageExt,
      ...(fileName ? { fileName } : {}),
      type,
      preferSameOutfit:
        typeof item.preferSameOutfit === 'boolean'
          ? item.preferSameOutfit
          : type === 'character&style',
      strength,
      fidelity,
      informationExtracted,
      enabled: typeof item.enabled === 'boolean' ? item.enabled : true,
    });
  }
  return out;
}

function sanitizeVibeReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedSources = new Set([
    'rawImage',
    'naiv4vibe',
    'naiv4vibebundle',
    'pngEmbedded',
  ]);
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
    const rawImageHash = sanitizeOptionalHash(item.rawImageHash);
    const rawImageExt = sanitizeOptionalExt(
      item.rawImageExt,
      Boolean(rawImageHash),
    );
    const thumbnailHash = sanitizeOptionalHash(item.thumbnailHash);
    const thumbnailExt = sanitizeOptionalExt(
      item.thumbnailExt,
      Boolean(thumbnailHash),
    );
    const encodingsByModel = {};
    if (
      item.encodingsByModel &&
      typeof item.encodingsByModel === 'object' &&
      !Array.isArray(item.encodingsByModel)
    ) {
      for (const [k, v] of Object.entries(item.encodingsByModel)) {
        const key = String(k).trim();
        const val = typeof v === 'string' ? v.trim() : '';
        if (key && val) {
          encodingsByModel[key] = val;
        }
      }
    }
    const encodedInfoExtractedByModel = {};
    if (
      item.encodedInfoExtractedByModel &&
      typeof item.encodedInfoExtractedByModel === 'object' &&
      !Array.isArray(item.encodedInfoExtractedByModel)
    ) {
      for (const [k, v] of Object.entries(item.encodedInfoExtractedByModel)) {
        const key = String(k).trim();
        const num = Number(v);
        if (key && Number.isFinite(num)) {
          encodedInfoExtractedByModel[key] = num;
        }
      }
    }
    if (!rawImageHash && Object.keys(encodingsByModel).length === 0) continue;
    const id =
      typeof item.id === 'string' && item.id.trim()
        ? item.id.trim().slice(0, 128)
        : `vibe_${i}`;
    const displayName =
      typeof item.displayName === 'string' && item.displayName.trim()
        ? item.displayName.trim().slice(0, 200)
        : 'Vibe';
    const rawSource =
      typeof item.sourceType === 'string' ? item.sourceType.trim() : 'rawImage';
    const sourceType = allowedSources.has(rawSource) ? rawSource : 'rawImage';
    const strength = Number.isFinite(Number(item.strength))
      ? Number(item.strength)
      : 0.6;
    const rawInfo = Number(item.informationExtracted);
    const informationExtracted = Number.isFinite(rawInfo)
      ? Math.min(1.0, Math.max(0.01, rawInfo))
      : 1.0;
    out.push({
      id,
      displayName,
      sourceType,
      ...(rawImageHash
        ? { rawImageHash, rawImageExt: rawImageExt || 'png' }
        : {}),
      ...(thumbnailHash
        ? { thumbnailHash, thumbnailExt: thumbnailExt || 'png' }
        : {}),
      ...(Object.keys(encodingsByModel).length > 0 ? { encodingsByModel } : {}),
      ...(Object.keys(encodedInfoExtractedByModel).length > 0
        ? { encodedInfoExtractedByModel }
        : {}),
      strength,
      informationExtracted,
      enabled: typeof item.enabled === 'boolean' ? item.enabled : true,
    });
  }
  return out;
}

function sanitizeCharacterPrompts(rawList) {
  if (!Array.isArray(rawList)) return [];
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 24; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
    const prompt = typeof item.prompt === 'string' ? item.prompt.trim() : '';
    if (!prompt) continue;
    const name =
      typeof item.name === 'string' ? item.name.trim().slice(0, 120) : '';
    const negativePrompt =
      typeof item.negativePrompt === 'string' ? item.negativePrompt.trim() : '';
    out.push({
      ...(name ? { name } : {}),
      prompt,
      ...(negativePrompt ? { negativePrompt } : {}),
    });
  }
  return out;
}

function sanitizeLinkedEntryIds(rawList) {
  if (!Array.isArray(rawList)) return [];
  const out = [];
  const seen = new Set();
  for (let i = 0; i < rawList.length && out.length < 64; i++) {
    const raw = rawList[i];
    if (typeof raw !== 'string') continue;
    const id = raw.trim().slice(0, 200);
    if (id && !seen.has(id)) {
      seen.add(id);
      out.push(id);
    }
  }
  return out;
}

function mapRowToEntry(row) {
  let tags = [];
  if (typeof row.tags_json === 'string' && row.tags_json.trim()) {
    try {
      const parsed = JSON.parse(row.tags_json);
      if (Array.isArray(parsed)) {
        tags = parsed.map((t) => String(t));
      }
    } catch {
      tags = [];
    }
  }

  return {
    id: row.id,
    title: row.title,
    category: row.category,
    series: typeof row.series === 'string' ? row.series : '',
    prompt: row.prompt,
    negativePrompt: row.negative_prompt ?? '',
    prefixPrompt: row.prefix_prompt ?? '',
    suffixPrompt: row.suffix_prompt ?? '',
    tags,
    isFavorite: Boolean(row.is_favorite),
    isBuiltin: Boolean(row.is_builtin),
    previewHash: row.preview_hash || null,
    previewExt: row.preview_ext || null,
    characterPrompts: parseJsonArrayField(row.characters_json),
    linkedEntryIds: parseJsonArrayField(row.linked_ids_json),
    preciseReferences: parseJsonArrayField(row.references_json),
    vibeReferences: parseJsonArrayField(row.vibes_json),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    deletedAt: row.deleted_at || null,
    revision: Number(row.revision ?? 0),
  };
}

function mapRowToDocument(row) {
  return {
    docKey: row.doc_key,
    payload: parseJsonObjectField(row.payload_json),
    blobHashes: parseJsonArrayField(row.blob_hashes_json).map((x) => String(x)),
    updatedAt: row.updated_at,
    deletedAt: row.deleted_at || null,
    revision: Number(row.revision ?? 0),
  };
}

const migratedSchemaDbs = new WeakSet();

async function addColumnIfMissing(db, sql) {
  try {
    await db.prepare(sql).run();
  } catch (err) {
    const msg = String(err?.message || err || '').toLowerCase();
    if (!msg.includes('duplicate column')) {
      throw err;
    }
  }
}

async function ensureSchema(db) {
  if (migratedSchemaDbs.has(db)) return;

  // 1. 兼容旧版 sync_entries 逐列自动补齐
  const { results } = await db.prepare('PRAGMA table_info(sync_entries)').all();
  const cols = new Set((results || []).map((r) => r.name));
  if (!cols.has('prefix_prompt')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN prefix_prompt TEXT NOT NULL DEFAULT ''",
    );
  }
  if (!cols.has('suffix_prompt')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN suffix_prompt TEXT NOT NULL DEFAULT ''",
    );
  }
  if (!cols.has('references_json')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN references_json TEXT NOT NULL DEFAULT '[]'",
    );
  }
  if (!cols.has('vibes_json')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN vibes_json TEXT NOT NULL DEFAULT '[]'",
    );
  }
  if (!cols.has('characters_json')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN characters_json TEXT NOT NULL DEFAULT '[]'",
    );
  }
  if (!cols.has('linked_ids_json')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN linked_ids_json TEXT NOT NULL DEFAULT '[]'",
    );
  }
  if (!cols.has('series')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN series TEXT NOT NULL DEFAULT ''",
    );
  }

  // 2. 自动创建 v2 全域同步元数据表与通用文档表（零停机免手动跑 SQL）
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_scope_meta (
         namespace TEXT NOT NULL,
         scope TEXT NOT NULL,
         revision INTEGER NOT NULL DEFAULT 0,
         updated_at TEXT NOT NULL,
         PRIMARY KEY (namespace, scope)
       )`,
    )
    .run();

  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_documents (
         namespace TEXT NOT NULL,
         scope TEXT NOT NULL,
         doc_key TEXT NOT NULL,
         payload_json TEXT NOT NULL DEFAULT '{}',
         blob_hashes_json TEXT NOT NULL DEFAULT '[]',
         updated_at TEXT NOT NULL,
         deleted_at TEXT,
         revision INTEGER NOT NULL DEFAULT 0,
         PRIMARY KEY (namespace, scope, doc_key)
       )`,
    )
    .run();

  await db
    .prepare(
      `CREATE INDEX IF NOT EXISTS idx_sync_documents_ns_scope_rev
         ON sync_documents (namespace, scope, revision)`,
    )
    .run();

  migratedSchemaDbs.add(db);
}

async function executeBatches(db, statements) {
  const allResults = [];
  for (let i = 0; i < statements.length; i += D1_BATCH_STATEMENTS) {
    const slice = statements.slice(i, i + D1_BATCH_STATEMENTS);
    if (slice.length > 0) {
      const batchResults = await db.batch(slice);
      if (Array.isArray(batchResults)) {
        allResults.push(...batchResults);
      }
    }
  }
  return allResults;
}

async function allocateNamespaceRevision(db, namespace, serverNow) {
  const updated = await db
    .prepare(
      `INSERT INTO sync_meta (namespace, revision, updated_at)
       VALUES (?, 1, ?)
       ON CONFLICT(namespace) DO UPDATE SET
         revision = revision + 1,
         updated_at = excluded.updated_at
       RETURNING revision`,
    )
    .bind(namespace, serverNow)
    .first();

  return Number(updated?.revision ?? 1);
}

async function allocateScopeRevision(db, namespace, scope, serverNow) {
  const updated = await db
    .prepare(
      `INSERT INTO sync_scope_meta (namespace, scope, revision, updated_at)
       VALUES (?, ?, 1, ?)
       ON CONFLICT(namespace, scope) DO UPDATE SET
         revision = revision + 1,
         updated_at = excluded.updated_at
       RETURNING revision`,
    )
    .bind(namespace, scope, serverNow)
    .first();

  return Number(updated?.revision ?? 1);
}

async function handleHealth(url, env) {
  const namespace = normalizeNamespace(url.searchParams.get('namespace'));
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const [metaRow, entryStats, imageStats, scopeMetaRows, docStatsRows] =
    await Promise.all([
      env.DB.prepare(
        'SELECT revision, updated_at FROM sync_meta WHERE namespace = ?',
      )
        .bind(namespace)
        .first(),
      env.DB.prepare(
        `SELECT
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_entries
       WHERE namespace = ?`,
      )
        .bind(namespace)
        .first(),
      env.DB.prepare(
        `SELECT
         COUNT(*) AS image_count,
         COALESCE(SUM(size_bytes), 0) AS image_bytes
       FROM sync_images`,
      ).first(),
      env.DB.prepare(
        'SELECT scope, revision, updated_at FROM sync_scope_meta WHERE namespace = ?',
      )
        .bind(namespace)
        .all(),
      env.DB.prepare(
        `SELECT
         scope,
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_documents
       WHERE namespace = ?
       GROUP BY scope`,
      )
        .bind(namespace)
        .all(),
    ]);

  const promptRev = Number(metaRow?.revision ?? 0);
  const activeEntries = Number(entryStats?.active_count ?? 0);
  const tombstoneEntries = Number(entryStats?.tombstone_count ?? 0);
  const blobCount = Number(imageStats?.image_count ?? 0);
  const blobBytes = Number(imageStats?.image_bytes ?? 0);

  const scopeRevMap = new Map();
  for (const r of scopeMetaRows?.results || []) {
    scopeRevMap.set(r.scope, Number(r.revision ?? 0));
  }
  const docStatMap = new Map();
  for (const r of docStatsRows?.results || []) {
    docStatMap.set(r.scope, {
      activeCount: Number(r.active_count ?? 0),
      tombstoneCount: Number(r.tombstone_count ?? 0),
    });
  }

  const scopes = {
    prompt_library: {
      revision: promptRev,
      activeCount: activeEntries,
      tombstoneCount: tombstoneEntries,
    },
  };
  for (const scope of DOCUMENT_SCOPES) {
    const stat = docStatMap.get(scope);
    scopes[scope] = {
      revision: scopeRevMap.get(scope) ?? 0,
      activeCount: stat?.activeCount ?? 0,
      tombstoneCount: stat?.tombstoneCount ?? 0,
    };
  }

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    workerVersion: WORKER_VERSION,
    capabilities: WORKER_CAPABILITIES,
    namespace,
    revision: promptRev,
    activeEntries,
    tombstoneEntries,
    imageCount: blobCount,
    imageBytes: blobBytes,
    blobCount,
    blobBytes,
    scopes,
    serverTime: new Date().toISOString(),
  });
}

async function handleGetSync(url, env) {
  const namespace = normalizeNamespace(url.searchParams.get('namespace'));
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const sinceRaw = url.searchParams.get('since_rev');
  const sinceRev = sinceRaw !== null ? Number.parseInt(sinceRaw, 10) : null;

  const metaRow = await env.DB.prepare(
    'SELECT revision FROM sync_meta WHERE namespace = ?',
  )
    .bind(namespace)
    .first();

  const currentRev = Number(metaRow?.revision ?? 0);
  if (
    sinceRev !== null &&
    Number.isFinite(sinceRev) &&
    sinceRev >= 0 &&
    currentRev <= sinceRev
  ) {
    return jsonResponse({
      ok: true,
      namespace,
      revision: currentRev,
      unchanged: true,
      entries: [],
      serverTime: new Date().toISOString(),
    });
  }

  const query =
    sinceRev !== null && Number.isFinite(sinceRev) && sinceRev >= 0
      ? env.DB.prepare(
          'SELECT * FROM sync_entries WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC',
        ).bind(namespace, sinceRev)
      : env.DB.prepare(
          'SELECT * FROM sync_entries WHERE namespace = ? ORDER BY revision ASC, id ASC',
        ).bind(namespace);

  const { results } = await query.all();
  return jsonResponse({
    ok: true,
    namespace,
    revision: currentRev,
    unchanged: false,
    entries: (results || []).map(mapRowToEntry),
    serverTime: new Date().toISOString(),
  });
}

function validatePushEntry(raw, fallbackIso) {
  if (!raw || typeof raw !== 'object') {
    return { error: '条目必须是 JSON 对象' };
  }
  const id = typeof raw.id === 'string' ? raw.id.trim() : '';
  if (!id || id.length > 200) {
    return { error: '条目 id 无效' };
  }
  const deletedAt =
    raw.deletedAt !== null &&
    raw.deletedAt !== undefined &&
    String(raw.deletedAt).trim() !== ''
      ? normalizeIsoString(raw.deletedAt, fallbackIso)
      : null;

  const title = typeof raw.title === 'string' ? raw.title : '';
  const category =
    typeof raw.category === 'string' && raw.category.trim()
      ? raw.category.trim()
      : '其他';
  const series =
    deletedAt === null && typeof raw.series === 'string'
      ? raw.series.trim().slice(0, 120)
      : '';
  const prompt = typeof raw.prompt === 'string' ? raw.prompt : '';

  const catLower = category.trim().toLowerCase();
  const isChar = catLower === '角色' || catLower === 'character';
  const isStyle =
    catLower === '风格' || catLower === '画风' || catLower === 'style';

  const negativePrompt =
    (isChar || isStyle) && typeof raw.negativePrompt === 'string'
      ? raw.negativePrompt
      : '';
  const prefixPrompt =
    isStyle && typeof raw.prefixPrompt === 'string' ? raw.prefixPrompt : '';
  const suffixPrompt =
    isStyle && typeof raw.suffixPrompt === 'string' ? raw.suffixPrompt : '';

  const characterPrompts =
    deletedAt === null ? sanitizeCharacterPrompts(raw.characterPrompts) : [];
  const linkedEntryIds =
    deletedAt === null ? sanitizeLinkedEntryIds(raw.linkedEntryIds) : [];
  const preciseReferences =
    deletedAt === null ? sanitizePreciseReferences(raw.preciseReferences) : [];
  const vibeReferences =
    deletedAt === null ? sanitizeVibeReferences(raw.vibeReferences) : [];

  const hasPromptContent =
    characterPrompts.length > 0 ||
    (isStyle
      ? Boolean(
          prompt.trim() ||
            prefixPrompt.trim() ||
            suffixPrompt.trim() ||
            negativePrompt.trim(),
        )
      : Boolean(prompt.trim()));
  const hasContent =
    hasPromptContent ||
    preciseReferences.length > 0 ||
    vibeReferences.length > 0;

  if (deletedAt === null && (!title.trim() || !hasContent)) {
    return { error: `条目 ${id} 缺少 title 或 prompt` };
  }

  const tags = Array.isArray(raw.tags) ? raw.tags.map((t) => String(t)) : [];
  const previewHash =
    raw.previewHash && isValidSha256(String(raw.previewHash).toLowerCase())
      ? String(raw.previewHash).toLowerCase()
      : null;
  const previewExt =
    previewHash && typeof raw.previewExt === 'string' && raw.previewExt.trim()
      ? raw.previewExt.trim().toLowerCase().replace(/^\./, '')
      : null;

  const createdAt = normalizeIsoString(raw.createdAt, fallbackIso);
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);

  return {
    entry: {
      id,
      title,
      category,
      series,
      prompt,
      negativePrompt,
      prefixPrompt,
      suffixPrompt,
      tagsJson: JSON.stringify(tags),
      isFavorite: raw.isFavorite ? 1 : 0,
      isBuiltin: raw.isBuiltin ? 1 : 0,
      previewHash,
      previewExt,
      charactersJson: JSON.stringify(characterPrompts),
      linkedIdsJson: JSON.stringify(linkedEntryIds),
      referencesJson: JSON.stringify(preciseReferences),
      vibesJson: JSON.stringify(vibeReferences),
      createdAt,
      updatedAt,
      deletedAt,
    },
  };
}

const SAFE_SESSION_ID_PATTERN = /^[a-zA-Z0-9._-]+$/;

function isSafeSessionId(value) {
  if (typeof value !== 'string') return false;
  if (!value || value === '.' || value === '..') return false;
  if (value.includes('..') || value.includes('/') || value.includes('\\')) {
    return false;
  }
  return SAFE_SESSION_ID_PATTERN.test(value);
}

function validatePushDocument(raw, fallbackIso, scope = '') {
  if (!raw || typeof raw !== 'object') {
    return { error: '文档条目必须是 JSON 对象' };
  }
  const docKey = typeof raw.docKey === 'string' ? raw.docKey.trim() : '';
  if (!docKey || docKey.length > 200) {
    return { error: '文档 docKey 无效' };
  }
  const deletedAt =
    raw.deletedAt !== null &&
    raw.deletedAt !== undefined &&
    String(raw.deletedAt).trim() !== ''
      ? normalizeIsoString(raw.deletedAt, fallbackIso)
      : null;
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);
  const payloadObj =
    deletedAt === null &&
    raw.payload &&
    typeof raw.payload === 'object' &&
    !Array.isArray(raw.payload)
      ? raw.payload
      : {};
  if (scope === 'sessions') {
    const keySessionId = docKey.startsWith('session:')
      ? docKey.slice('session:'.length)
      : docKey;
    if (!isSafeSessionId(keySessionId)) {
      return { error: '会话文档 docKey 包含非法路径字符' };
    }
    if (
      payloadObj.sessionId !== undefined &&
      payloadObj.sessionId !== null &&
      !isSafeSessionId(String(payloadObj.sessionId).trim())
    ) {
      return { error: '会话文档 sessionId 包含非法路径字符' };
    }
  }
  const payloadJson = JSON.stringify(payloadObj);
  if (payloadJson.length > MAX_DOC_PAYLOAD_BYTES) {
    return {
      error: `文档 ${docKey} 超过 ${MAX_DOC_PAYLOAD_BYTES / 1024} KiB 上限，请改用 Blob 存储`,
    };
  }
  const blobHashes =
    deletedAt === null ? sanitizeBlobHashes(raw.blobHashes) : [];
  return {
    doc: {
      docKey,
      payloadJson,
      blobHashesJson: JSON.stringify(blobHashes),
      updatedAt,
      deletedAt,
    },
  };
}

function prepareUpsertEntry(db, namespace, e, nextRevision) {
  return db
    .prepare(
      `INSERT INTO sync_entries (
         namespace, id, title, category, series, prompt, negative_prompt, prefix_prompt, suffix_prompt, tags_json,
         is_favorite, is_builtin, preview_hash, preview_ext, characters_json, linked_ids_json, references_json, vibes_json,
         created_at, updated_at, deleted_at, revision
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(namespace, id) DO UPDATE SET
         title = excluded.title,
         category = excluded.category,
         series = excluded.series,
         prompt = excluded.prompt,
         negative_prompt = excluded.negative_prompt,
         prefix_prompt = excluded.prefix_prompt,
         suffix_prompt = excluded.suffix_prompt,
         tags_json = excluded.tags_json,
         is_favorite = excluded.is_favorite,
         is_builtin = excluded.is_builtin,
         preview_hash = excluded.preview_hash,
         preview_ext = excluded.preview_ext,
         characters_json = excluded.characters_json,
         linked_ids_json = excluded.linked_ids_json,
         references_json = excluded.references_json,
         vibes_json = excluded.vibes_json,
         created_at = excluded.created_at,
         updated_at = excluded.updated_at,
         deleted_at = excluded.deleted_at,
         revision = excluded.revision`,
    )
    .bind(
      namespace,
      e.id,
      e.title,
      e.category,
      e.series,
      e.prompt,
      e.negativePrompt,
      e.prefixPrompt,
      e.suffixPrompt,
      e.tagsJson,
      e.isFavorite,
      e.isBuiltin,
      e.previewHash,
      e.previewExt,
      e.charactersJson,
      e.linkedIdsJson,
      e.referencesJson,
      e.vibesJson,
      e.createdAt,
      e.updatedAt,
      e.deletedAt,
      nextRevision,
    );
}

function prepareUpsertDocument(db, namespace, scope, doc, nextRevision) {
  return db
    .prepare(
      `INSERT INTO sync_documents (
         namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(namespace, scope, doc_key) DO UPDATE SET
         payload_json = excluded.payload_json,
         blob_hashes_json = excluded.blob_hashes_json,
         updated_at = excluded.updated_at,
         deleted_at = excluded.deleted_at,
         revision = excluded.revision`,
    )
    .bind(
      namespace,
      scope,
      doc.docKey,
      doc.payloadJson,
      doc.blobHashesJson,
      doc.updatedAt,
      doc.deletedAt,
      nextRevision,
    );
}

async function fetchExistingTimestamps(db, namespace, ids) {
  const map = new Map();
  if (!ids || ids.length === 0) return map;
  const statements = [];
  for (let i = 0; i < ids.length; i += SQL_IN_BATCH_SIZE) {
    const chunk = ids.slice(i, i + SQL_IN_BATCH_SIZE);
    const placeholders = chunk.map(() => '?').join(', ');
    statements.push(
      db
        .prepare(
          `SELECT id, updated_at, deleted_at FROM sync_entries WHERE namespace = ? AND id IN (${placeholders})`,
        )
        .bind(namespace, ...chunk),
    );
  }
  const batchResults = await executeBatches(db, statements);
  for (const res of batchResults) {
    for (const row of res?.results || []) {
      const effectiveIso = row.deleted_at || row.updated_at;
      const ms = parseTimestampMs(effectiveIso) ?? 0;
      map.set(row.id, ms);
    }
  }
  return map;
}

async function fetchExistingDocumentTimestamps(db, namespace, scope, docKeys) {
  const map = new Map();
  if (!docKeys || docKeys.length === 0) return map;
  const statements = [];
  for (let i = 0; i < docKeys.length; i += SQL_IN_BATCH_SIZE) {
    const chunk = docKeys.slice(i, i + SQL_IN_BATCH_SIZE);
    const placeholders = chunk.map(() => '?').join(', ');
    statements.push(
      db
        .prepare(
          `SELECT doc_key, updated_at, deleted_at FROM sync_documents
           WHERE namespace = ? AND scope = ? AND doc_key IN (${placeholders})`,
        )
        .bind(namespace, scope, ...chunk),
    );
  }
  const batchResults = await executeBatches(db, statements);
  for (const res of batchResults) {
    for (const row of res?.results || []) {
      const effectiveIso = row.deleted_at || row.updated_at;
      const ms = parseTimestampMs(effectiveIso) ?? 0;
      map.set(row.doc_key, ms);
    }
  }
  return map;
}

function validateAndNormalizePromptEntries(rawEntries, serverNow) {
  const dedupById = new Map();
  for (const item of rawEntries) {
    const checked = validatePushEntry(item, serverNow);
    if (checked.error) {
      return { error: checked.error };
    }
    dedupById.set(checked.entry.id, checked.entry);
  }
  return { entries: Array.from(dedupById.values()) };
}

function validateAndNormalizeDocuments(rawDocs, serverNow, scope = '') {
  const dedupByKey = new Map();
  for (const item of rawDocs) {
    const checked = validatePushDocument(item, serverNow, scope);
    if (checked.error) {
      return { error: checked.error };
    }
    dedupByKey.set(checked.doc.docKey, checked.doc);
  }
  return { docs: Array.from(dedupByKey.values()) };
}

async function applyNormalizedPromptEntriesPush(
  db,
  namespace,
  mode,
  normalized,
  serverNow,
) {
  const nextRevision = await allocateNamespaceRevision(
    db,
    namespace,
    serverNow,
  );
  const statements = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const { results: existingRows } = await db
      .prepare(
        'SELECT id FROM sync_entries WHERE namespace = ? AND deleted_at IS NULL',
      )
      .bind(namespace)
      .all();

    const incomingActiveIds = new Set(
      normalized.filter((e) => e.deletedAt === null).map((e) => e.id),
    );

    for (const row of existingRows || []) {
      if (!incomingActiveIds.has(row.id)) {
        statements.push(
          db
            .prepare(
              `UPDATE sync_entries
               SET deleted_at = ?, updated_at = ?, series = '', preview_hash = NULL, preview_ext = NULL,
                   characters_json = '[]', linked_ids_json = '[]', references_json = '[]', vibes_json = '[]', revision = ?
               WHERE namespace = ? AND id = ?`,
            )
            .bind(serverNow, serverNow, nextRevision, namespace, row.id),
        );
        appliedCount++;
      }
    }

    for (const e of normalized) {
      statements.push(prepareUpsertEntry(db, namespace, e, nextRevision));
      appliedCount++;
    }
  } else {
    const existingTs = await fetchExistingTimestamps(
      db,
      namespace,
      normalized.map((e) => e.id),
    );

    for (const e of normalized) {
      const incomingMs = parseTimestampMs(e.deletedAt || e.updatedAt) ?? 0;
      const existingMs = existingTs.get(e.id);
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      statements.push(prepareUpsertEntry(db, namespace, e, nextRevision));
      appliedCount++;
    }
  }

  await executeBatches(db, statements);
  return { revision: nextRevision, appliedCount };
}

async function applyPromptEntriesPush(
  db,
  namespace,
  mode,
  rawEntries,
  serverNow,
) {
  const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
  if (checked.error) {
    return { error: checked.error };
  }
  return applyNormalizedPromptEntriesPush(
    db,
    namespace,
    mode,
    checked.entries,
    serverNow,
  );
}

async function applyNormalizedDocumentsPush(
  db,
  namespace,
  scope,
  mode,
  normalized,
  serverNow,
) {
  const nextRevision = await allocateScopeRevision(
    db,
    namespace,
    scope,
    serverNow,
  );
  const statements = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const { results: existingRows } = await db
      .prepare(
        'SELECT doc_key FROM sync_documents WHERE namespace = ? AND scope = ? AND deleted_at IS NULL',
      )
      .bind(namespace, scope)
      .all();

    const incomingActiveKeys = new Set(
      normalized.filter((d) => d.deletedAt === null).map((d) => d.docKey),
    );

    for (const row of existingRows || []) {
      if (!incomingActiveKeys.has(row.doc_key)) {
        statements.push(
          db
            .prepare(
              `UPDATE sync_documents
               SET deleted_at = ?, updated_at = ?, payload_json = '{}', blob_hashes_json = '[]', revision = ?
               WHERE namespace = ? AND scope = ? AND doc_key = ?`,
            )
            .bind(
              serverNow,
              serverNow,
              nextRevision,
              namespace,
              scope,
              row.doc_key,
            ),
        );
        appliedCount++;
      }
    }

    for (const doc of normalized) {
      statements.push(
        prepareUpsertDocument(db, namespace, scope, doc, nextRevision),
      );
      appliedCount++;
    }
  } else {
    const existingTs = await fetchExistingDocumentTimestamps(
      db,
      namespace,
      scope,
      normalized.map((d) => d.docKey),
    );

    for (const doc of normalized) {
      const incomingMs = parseTimestampMs(doc.deletedAt || doc.updatedAt) ?? 0;
      const existingMs = existingTs.get(doc.docKey);
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      statements.push(
        prepareUpsertDocument(db, namespace, scope, doc, nextRevision),
      );
      appliedCount++;
    }
  }

  await executeBatches(db, statements);
  return { revision: nextRevision, appliedCount };
}

async function applyDocumentsPush(
  db,
  namespace,
  scope,
  mode,
  rawDocs,
  serverNow,
) {
  const checked = validateAndNormalizeDocuments(rawDocs, serverNow, scope);
  if (checked.error) {
    return { error: checked.error };
  }
  return applyNormalizedDocumentsPush(
    db,
    namespace,
    scope,
    mode,
    checked.docs,
    serverNow,
  );
}

async function handlePushSync(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const rawEntries = Array.isArray(body?.entries) ? body.entries : null;
  if (!rawEntries) {
    return errorResponse('entries 必须是数组', 400, 'INVALID_ENTRIES');
  }

  const serverNow = new Date().toISOString();
  const result = await applyPromptEntriesPush(
    env.DB,
    namespace,
    mode,
    rawEntries,
    serverNow,
  );
  if (result.error) {
    return errorResponse(result.error, 400, 'INVALID_ENTRY');
  }

  return jsonResponse({
    ok: true,
    namespace,
    mode,
    revision: result.revision,
    appliedCount: result.appliedCount,
    serverTime: serverNow,
  });
}

async function handleV2Pull(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  const rawScopes = Array.isArray(body?.scopes) ? body.scopes : [];
  const requestedScopes = [];
  const seen = new Set();
  for (const s of rawScopes) {
    const scope = typeof s === 'string' ? s.trim() : '';
    if (!ALL_SCOPES.has(scope)) {
      return errorResponse(
        `不支持的同步作用域: ${String(s)}`,
        400,
        'INVALID_SCOPE',
      );
    }
    if (!seen.has(scope)) {
      seen.add(scope);
      requestedScopes.push(scope);
    }
  }

  await ensureSchema(env.DB);

  const cursors =
    body?.cursors && typeof body.cursors === 'object' ? body.cursors : {};
  const fullSet = new Set(
    Array.isArray(body?.fullScopes)
      ? body.fullScopes.map((s) => String(s))
      : [],
  );

  // 第一步：仅用最多 2 条轻量元数据查询获取全部作用域版本号，零读跳过未变动模块
  const needPromptMeta = seen.has('prompt_library');
  const needDocMeta = requestedScopes.some((s) => DOCUMENT_SCOPES.has(s));

  const [promptMetaRow, scopeMetaRows] = await Promise.all([
    needPromptMeta
      ? env.DB.prepare('SELECT revision FROM sync_meta WHERE namespace = ?')
          .bind(namespace)
          .first()
      : Promise.resolve(null),
    needDocMeta
      ? env.DB.prepare(
          'SELECT scope, revision FROM sync_scope_meta WHERE namespace = ?',
        )
          .bind(namespace)
          .all()
      : Promise.resolve({ results: [] }),
  ]);

  const docRevMap = new Map();
  for (const row of scopeMetaRows?.results || []) {
    docRevMap.set(row.scope, Number(row.revision ?? 0));
  }

  const responseScopes = {};
  const fetchTasks = [];

  for (const scope of requestedScopes) {
    const currentRev =
      scope === 'prompt_library'
        ? Number(promptMetaRow?.revision ?? 0)
        : (docRevMap.get(scope) ?? 0);
    const forceFull = fullSet.has(scope);
    const rawCursor = cursors[scope];
    const parsedCursor =
      !forceFull &&
      rawCursor !== null &&
      rawCursor !== undefined &&
      Number.isFinite(Number(rawCursor))
        ? Math.floor(Number(rawCursor))
        : null;

    if (
      parsedCursor !== null &&
      parsedCursor >= 0 &&
      currentRev <= parsedCursor
    ) {
      responseScopes[scope] =
        scope === 'prompt_library'
          ? { revision: currentRev, unchanged: true, entries: [] }
          : { revision: currentRev, unchanged: true, documents: [] };
      continue;
    }

    if (scope === 'prompt_library') {
      fetchTasks.push(
        (async () => {
          const stmt =
            parsedCursor !== null && parsedCursor >= 0
              ? env.DB.prepare(
                  'SELECT * FROM sync_entries WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC',
                ).bind(namespace, parsedCursor)
              : env.DB.prepare(
                  'SELECT * FROM sync_entries WHERE namespace = ? ORDER BY revision ASC, id ASC',
                ).bind(namespace);
          const { results } = await stmt.all();
          responseScopes[scope] = {
            revision: currentRev,
            unchanged: false,
            entries: (results || []).map(mapRowToEntry),
          };
        })(),
      );
    } else {
      fetchTasks.push(
        (async () => {
          const stmt =
            parsedCursor !== null && parsedCursor >= 0
              ? env.DB.prepare(
                  'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? AND revision > ? ORDER BY revision ASC, doc_key ASC',
                ).bind(namespace, scope, parsedCursor)
              : env.DB.prepare(
                  'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? ORDER BY revision ASC, doc_key ASC',
                ).bind(namespace, scope);
          const { results } = await stmt.all();
          responseScopes[scope] = {
            revision: currentRev,
            unchanged: false,
            documents: (results || []).map(mapRowToDocument),
          };
        })(),
      );
    }
  }

  await Promise.all(fetchTasks);

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    scopes: responseScopes,
    serverTime: new Date().toISOString(),
  });
}

async function handleV2Push(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const serverNow = new Date().toISOString();
  const scopeResults = {};

  let validatedPromptEntries = null;
  if (body?.prompt_library !== undefined && body?.prompt_library !== null) {
    const rawEntries = Array.isArray(body.prompt_library?.entries)
      ? body.prompt_library.entries
      : null;
    if (!rawEntries) {
      return errorResponse(
        'prompt_library.entries 必须是数组',
        400,
        'INVALID_ENTRIES',
      );
    }
    if (mode === 'replace' || rawEntries.length > 0) {
      const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
      if (checked.error) {
        return errorResponse(checked.error, 400, 'INVALID_ENTRY');
      }
      validatedPromptEntries = checked.entries;
    }
  }

  const rawDocumentsMap =
    body?.documents &&
    typeof body.documents === 'object' &&
    !Array.isArray(body.documents)
      ? body.documents
      : {};

  const validatedDocScopes = [];
  for (const [scope, rawDocs] of Object.entries(rawDocumentsMap)) {
    if (!DOCUMENT_SCOPES.has(scope)) {
      return errorResponse(
        `不支持的文档作用域: ${scope}`,
        400,
        'INVALID_SCOPE',
      );
    }
    if (!Array.isArray(rawDocs)) {
      return errorResponse(
        `documents.${scope} 必须是数组`,
        400,
        'INVALID_DOCUMENTS',
      );
    }
    if (mode !== 'replace' && rawDocs.length === 0) {
      continue;
    }
    const checked = validateAndNormalizeDocuments(rawDocs, serverNow, scope);
    if (checked.error) {
      return errorResponse(checked.error, 400, 'INVALID_DOCUMENT');
    }
    validatedDocScopes.push({ scope, docs: checked.docs });
  }

  await ensureSchema(env.DB);

  const pushTasks = [];
  if (validatedPromptEntries !== null) {
    pushTasks.push(
      (async () => {
        scopeResults.prompt_library = await applyNormalizedPromptEntriesPush(
          env.DB,
          namespace,
          mode,
          validatedPromptEntries,
          serverNow,
        );
      })(),
    );
  }
  for (const { scope, docs } of validatedDocScopes) {
    pushTasks.push(
      (async () => {
        scopeResults[scope] = await applyNormalizedDocumentsPush(
          env.DB,
          namespace,
          scope,
          mode,
          docs,
          serverNow,
        );
      })(),
    );
  }

  await Promise.all(pushTasks);

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    mode,
    scopes: scopeResults,
    serverTime: serverNow,
  });
}

async function handleBlobCheck(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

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

async function handleBlobPut(
  hashParam,
  request,
  env,
  { isImageEndpoint = false } = {},
) {
  const hash = hashParam.toLowerCase();
  if (!isValidSha256(hash)) {
    return errorResponse('无效的 SHA-256 哈希', 400, 'INVALID_HASH');
  }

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
  for (let i = 0; i < chunkCount; i++) {
    const start = i * BLOB_CHUNK_BYTES;
    const end = Math.min(start + BLOB_CHUNK_BYTES, bytes.length);
    const b64 = bytesToBase64(bytes.subarray(start, end));
    statements.push(
      env.DB.prepare(
        'INSERT OR REPLACE INTO sync_image_chunks (hash, chunk_index, data_b64) VALUES (?, ?, ?)',
      ).bind(hash, i, b64),
    );
  }

  // 元信息最后写入，防止未写完分块时被并发判定为已存在
  statements.push(
    env.DB.prepare(
      `INSERT OR REPLACE INTO sync_images (hash, mime_type, ext, size_bytes, chunk_count, created_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    ).bind(hash, mimeType, ext, bytes.length, chunkCount, createdAt),
  );

  await executeBatches(env.DB, statements);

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

async function handleBlobGet(hashParam, env) {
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

async function handleBlobGc(env) {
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
  if (orphanHashes.length === 0) {
    return jsonResponse({ ok: true, deletedImages: 0, deletedBlobs: 0 });
  }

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
  await executeBatches(env.DB, statements);

  return jsonResponse({
    ok: true,
    deletedImages: orphanHashes.length,
    deletedBlobs: orphanHashes.length,
  });
}

export async function handleRequest(request, env) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  const authError = await authorize(request, env);
  if (authError) return authError;

  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';

  if (request.method === 'GET' && path === '/api/health') {
    return handleHealth(url, env);
  }
  if (request.method === 'GET' && path === '/api/sync') {
    return handleGetSync(url, env);
  }
  if (request.method === 'POST' && path === '/api/sync/push') {
    return handlePushSync(request, env);
  }
  if (request.method === 'POST' && path === '/api/v2/sync/pull') {
    return handleV2Pull(request, env);
  }
  if (request.method === 'POST' && path === '/api/v2/sync/push') {
    return handleV2Push(request, env);
  }
  if (
    request.method === 'POST' &&
    (path === '/api/images/check' || path === '/api/blobs/check')
  ) {
    return handleBlobCheck(request, env);
  }
  if (
    request.method === 'POST' &&
    (path === '/api/images/gc' || path === '/api/blobs/gc')
  ) {
    return handleBlobGc(env);
  }

  const imageMatch = path.match(/^\/api\/images\/([a-fA-F0-9]{64})$/);
  if (imageMatch) {
    if (request.method === 'PUT') {
      return handleBlobPut(imageMatch[1], request, env, {
        isImageEndpoint: true,
      });
    }
    if (request.method === 'GET') {
      return handleBlobGet(imageMatch[1], env);
    }
  }

  const blobMatch = path.match(/^\/api\/blobs\/([a-fA-F0-9]{64})$/);
  if (blobMatch) {
    if (request.method === 'PUT') {
      return handleBlobPut(blobMatch[1], request, env, {
        isImageEndpoint: false,
      });
    }
    if (request.method === 'GET') {
      return handleBlobGet(blobMatch[1], env);
    }
  }

  return errorResponse('未找到对应接口', 404, 'NOT_FOUND');
}

export default {
  async fetch(request, env) {
    try {
      return await handleRequest(request, env);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      return errorResponse(`服务器内部错误: ${message}`, 500, 'INTERNAL_ERROR');
    }
  },
};

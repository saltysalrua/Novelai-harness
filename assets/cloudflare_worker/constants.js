/**
 * Shared protocol, D1 batching, pagination, blob, and CORS constants for the sync Worker.
 */

/** @type {number} */
export const PROTOCOL_VERSION = 2;

/** @type {string} */
export const WORKER_VERSION = '2.1.0';

/** @type {string} */
export const WORKER_BUILD_HASH = '0f466269b5ab';

/** @type {number} */
export const MAX_BLOB_BYTES = 8 * 1024 * 1024; // 8 MiB

/** @type {number} */
export const MAX_DOC_PAYLOAD_BYTES = 512 * 1024; // 512 KiB (< 1 MB D1 行限制)

/** @type {number} */
export const BLOB_CHUNK_BYTES = 256 * 1024; // 256 KiB -> Base64 ~342 KiB (< 1 MB D1 限制)

/** @type {number} */
export const BLOB_GET_CHUNK_WINDOW = 4; // 每次流式拉取最多 4 块 (~1 MiB 原始数据)

/** @type {number} */
export const SQL_IN_BATCH_SIZE = 50; // D1 单条 SQL 绑定参数上限 100，保守按 50 分片

/** @type {number} */
export const D1_BATCH_STATEMENTS = 50;

/** @type {number} */
export const MULTI_ROW_ENTRY_BATCH_SIZE = 4; // 4 × 23 = 92 绑定参数 (<= 100)

/** @type {number} */
export const MULTI_ROW_DOC_BATCH_SIZE = 12; // 12 × 8 = 96 绑定参数 (<= 100)

/** @type {number} */
export const D1_BATCH_MAX_BYTES = 1024 * 1024; // 单次 db.batch 保守载荷上限 1 MiB

/** @type {number} */
export const ORPHAN_CHUNK_GRACE_MS = 15 * 60 * 1000; // 15 分钟孤儿分块回收宽限期，避免误删在途多批上传

/** @type {number} */
export const DEFAULT_PULL_PAGE_LIMIT = 200;

/** @type {number} */
export const MAX_PULL_PAGE_LIMIT = 500;

/** @type {number} */
export const MAX_PULL_RESPONSE_BYTES = 2 * 1024 * 1024; // 单次分页 pull 响应保守字节上限 2 MiB

/** @type {ReadonlySet<string>} */
export const SAFE_INLINE_IMAGE_MIME_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
]);

/** @type {ReadonlySet<string>} */
export const SAFE_BLOB_MIME_TYPES = new Set([
  ...SAFE_INLINE_IMAGE_MIME_TYPES,
  'application/gzip',
  'application/json',
  'text/plain; charset=utf-8',
  'application/octet-stream',
]);

/** @type {ReadonlySet<string>} */
export const DOCUMENT_SCOPES = new Set([
  'prompt_inbox',
  'agent_bundle',
  'preferences',
  'usage_ledger',
  'provider_profiles',
  'sessions',
  'library_vectors',
]);

/** @type {ReadonlySet<string>} */
export const ALL_SCOPES = new Set(['prompt_library', ...DOCUMENT_SCOPES]);

/** @type {readonly string[]} */
export const WORKER_CAPABILITIES = [
  'prompt_library',
  'prompt_style_params',
  'prompt_inbox',
  'agent_bundle',
  'preferences',
  'usage_ledger',
  'provider_profiles',
  'sessions',
  'library_vectors',
  'blobs',
  'batch_v2',
  'pull_pagination_v2',
  'schema_auto_bootstrap',
];

/** @type {Readonly<Record<string, string>>} */
export const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
  'Access-Control-Allow-Headers':
    'Authorization, Content-Type, X-Image-Ext, X-Blob-Ext',
  'Access-Control-Max-Age': '86400',
};

/** @type {RegExp} */
export const SAFE_SESSION_ID_PATTERN = /^[a-zA-Z0-9._-]+$/;

export const PROTOCOL_VERSION = 2;
export const WORKER_VERSION = '2.0.0';
export const MAX_BLOB_BYTES = 8 * 1024 * 1024; // 8 MiB
export const MAX_DOC_PAYLOAD_BYTES = 512 * 1024; // 512 KiB (< 1 MB D1 行限制)
export const BLOB_CHUNK_BYTES = 256 * 1024; // 256 KiB -> Base64 ~342 KiB (< 1 MB D1 限制)
export const SQL_IN_BATCH_SIZE = 50; // D1 单条 SQL 绑定参数上限 100，保守按 50 分片
export const D1_BATCH_STATEMENTS = 50;
export const MULTI_ROW_ENTRY_BATCH_SIZE = 4; // 4 × 22 = 88 绑定参数 (<= 100)
export const MULTI_ROW_DOC_BATCH_SIZE = 12; // 12 × 8 = 96 绑定参数 (<= 100)
export const D1_BATCH_MAX_BYTES = 1024 * 1024; // 单次 db.batch 保守载荷上限 1 MiB
export const ORPHAN_CHUNK_GRACE_MS = 15 * 60 * 1000; // 15 分钟孤儿分块回收宽限期，避免误删在途多批上传

export const SAFE_INLINE_IMAGE_MIME_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
]);

export const SAFE_BLOB_MIME_TYPES = new Set([
  ...SAFE_INLINE_IMAGE_MIME_TYPES,
  'application/gzip',
  'application/json',
  'text/plain; charset=utf-8',
  'application/octet-stream',
]);

export const DOCUMENT_SCOPES = new Set([
  'prompt_inbox',
  'agent_bundle',
  'preferences',
  'usage_ledger',
  'provider_profiles',
  'sessions',
  'library_vectors',
]);

export const ALL_SCOPES = new Set(['prompt_library', ...DOCUMENT_SCOPES]);

export const WORKER_CAPABILITIES = [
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

export const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
  'Access-Control-Allow-Headers':
    'Authorization, Content-Type, X-Image-Ext, X-Blob-Ext',
  'Access-Control-Max-Age': '86400',
};

export const SAFE_SESSION_ID_PATTERN = /^[a-zA-Z0-9._-]+$/;

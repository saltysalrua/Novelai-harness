export const PROTOCOL_VERSION = 2;
export const WORKER_VERSION = '2.0.0';
export const MAX_BLOB_BYTES = 8 * 1024 * 1024; // 8 MiB
export const MAX_DOC_PAYLOAD_BYTES = 512 * 1024; // 512 KiB (< 1 MB D1 行限制)
export const BLOB_CHUNK_BYTES = 256 * 1024; // 256 KiB -> Base64 ~342 KiB (< 1 MB D1 限制)
export const SQL_IN_BATCH_SIZE = 50; // D1 单条 SQL 绑定参数上限 100，保守按 50 分片
export const D1_BATCH_STATEMENTS = 50;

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

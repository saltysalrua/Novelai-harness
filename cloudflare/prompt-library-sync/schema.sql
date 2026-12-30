-- NovelAI Harness 云同步 Cloudflare D1 数据库初始化脚本 (v2 全域批量同步)
-- 执行方式：
--   本地开发: npx wrangler d1 execute prompt_library_sync --local --file=./schema.sql
--   线上部署: npx wrangler d1 execute prompt_library_sync --remote --file=./schema.sql

-- 词库命名空间元数据与单调递增版本号 (v1 兼容保留)
CREATE TABLE IF NOT EXISTS sync_meta (
  namespace TEXT PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);

-- 全域各模块命名空间版本号 (单次批量拉取仅查本表即可跳过未变更模块，极省 D1 行读)
CREATE TABLE IF NOT EXISTS sync_scope_meta (
  namespace TEXT NOT NULL,
  scope TEXT NOT NULL,
  revision INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (namespace, scope)
);

-- 词库条目表（含软删除墓碑 deleted_at）
CREATE TABLE IF NOT EXISTS sync_entries (
  namespace TEXT NOT NULL,
  id TEXT NOT NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL,
  series TEXT NOT NULL DEFAULT '',
  prompt TEXT NOT NULL,
  negative_prompt TEXT NOT NULL DEFAULT '',
  prefix_prompt TEXT NOT NULL DEFAULT '',
  suffix_prompt TEXT NOT NULL DEFAULT '',
  style_params_json TEXT NOT NULL DEFAULT '{}',
  tags_json TEXT NOT NULL DEFAULT '[]',
  is_favorite INTEGER NOT NULL DEFAULT 0,
  is_builtin INTEGER NOT NULL DEFAULT 0,
  preview_hash TEXT,
  preview_ext TEXT,
  characters_json TEXT NOT NULL DEFAULT '[]',
  linked_ids_json TEXT NOT NULL DEFAULT '[]',
  references_json TEXT NOT NULL DEFAULT '[]',
  vibes_json TEXT NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  revision INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (namespace, id)
);

CREATE INDEX IF NOT EXISTS idx_sync_entries_ns_rev
  ON sync_entries (namespace, revision);

CREATE INDEX IF NOT EXISTS idx_sync_entries_ns_rev_id
  ON sync_entries (namespace, revision, id);

CREATE INDEX IF NOT EXISTS idx_sync_entries_preview_hash
  ON sync_entries (preview_hash);

-- 全域通用文档表（承载待整理区 / Agent 预设与技能 / 偏好 / 月度账单 / 供应商档案 / 会话 / 向量索引）
CREATE TABLE IF NOT EXISTS sync_documents (
  namespace TEXT NOT NULL,
  scope TEXT NOT NULL,
  doc_key TEXT NOT NULL,
  payload_json TEXT NOT NULL DEFAULT '{}',
  blob_hashes_json TEXT NOT NULL DEFAULT '[]',
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  revision INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (namespace, scope, doc_key)
);

CREATE INDEX IF NOT EXISTS idx_sync_documents_ns_scope_rev
  ON sync_documents (namespace, scope, revision);

CREATE INDEX IF NOT EXISTS idx_sync_documents_ns_scope_rev_key
  ON sync_documents (namespace, scope, revision, doc_key);

-- 通用二进制/图片元信息表（按 SHA-256 内容寻址去重，兼容 v1 预览图与 v2 技能/会话/向量块）
CREATE TABLE IF NOT EXISTS sync_images (
  hash TEXT PRIMARY KEY,
  mime_type TEXT NOT NULL,
  ext TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  chunk_count INTEGER NOT NULL,
  created_at TEXT NOT NULL
);

-- 通用二进制/图片分块表（每块 <= 256 KiB Base64，彻底规避 D1 单行 1MB 限制）
CREATE TABLE IF NOT EXISTS sync_image_chunks (
  hash TEXT NOT NULL,
  chunk_index INTEGER NOT NULL,
  data_b64 TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (hash, chunk_index)
);

CREATE INDEX IF NOT EXISTS idx_sync_image_chunks_created_at_hash
  ON sync_image_chunks (created_at, hash);

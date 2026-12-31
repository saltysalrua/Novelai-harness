import {
  D1_BATCH_MAX_BYTES,
  D1_BATCH_STATEMENTS,
  MAX_DOC_PAYLOAD_BYTES,
  MULTI_ROW_DOC_BATCH_SIZE,
  MULTI_ROW_ENTRY_BATCH_SIZE,
  SQL_IN_BATCH_SIZE,
} from './constants.js';
import { parseTimestampMs } from './http.js';
import { parseJsonArrayField, parseJsonObjectField } from './sanitizers.js';

/**
 * @typedef {import('./http.js').D1Database} D1Database
 * @typedef {import('./http.js').D1PreparedStatement} D1PreparedStatement
 * @typedef {import('./http.js').D1Result} D1Result
 * @typedef {import('./sanitizers.js').NormalizedPromptEntry} NormalizedPromptEntry
 * @typedef {import('./sanitizers.js').NormalizedSyncDocument} NormalizedSyncDocument
 */

/**
 * @typedef {Object} SyncEntryWirePayload
 * @property {string} id
 * @property {string} title
 * @property {string} category
 * @property {string} series
 * @property {string} prompt
 * @property {string} negativePrompt
 * @property {string} prefixPrompt
 * @property {string} suffixPrompt
 * @property {Record<string, unknown>} [styleParams]
 * @property {string[]} tags
 * @property {boolean} isFavorite
 * @property {boolean} isBuiltin
 * @property {string | null} previewHash
 * @property {string | null} previewExt
 * @property {unknown[]} characterPrompts
 * @property {unknown[]} linkedEntryIds
 * @property {unknown[]} preciseReferences
 * @property {unknown[]} vibeReferences
 * @property {string} createdAt
 * @property {string} updatedAt
 * @property {string | null} deletedAt
 * @property {number} revision
 */

/**
 * @typedef {Object} SyncDocumentWirePayload
 * @property {string} docKey
 * @property {Record<string, unknown>} payload
 * @property {string[]} blobHashes
 * @property {string} updatedAt
 * @property {string | null} deletedAt
 * @property {number} revision
 */

/**
 * @typedef {Object} StatementBatchPlan
 * @property {D1PreparedStatement[]} statements
 * @property {number[]} byteSizes
 */

/**
 * Maps a `sync_entries` D1 row to its wire JSON object representation.
 * @param {Record<string, unknown>} row
 * @returns {SyncEntryWirePayload}
 */
export function mapRowToEntry(row) {
  const tags = parseJsonArrayField(row.tags_json).map((t) => String(t));
  const styleParams = parseJsonObjectField(row.style_params_json);

  return {
    id: String(row.id ?? ''),
    title: String(row.title ?? ''),
    category: String(row.category ?? ''),
    series: typeof row.series === 'string' ? row.series : '',
    prompt: String(row.prompt ?? ''),
    negativePrompt: String(row.negative_prompt ?? ''),
    prefixPrompt: String(row.prefix_prompt ?? ''),
    suffixPrompt: String(row.suffix_prompt ?? ''),
    ...(Object.keys(styleParams).length > 0 ? { styleParams } : {}),
    tags,
    isFavorite: Boolean(row.is_favorite),
    isBuiltin: Boolean(row.is_builtin),
    previewHash: row.preview_hash ? String(row.preview_hash) : null,
    previewExt: row.preview_ext ? String(row.preview_ext) : null,
    characterPrompts: parseJsonArrayField(row.characters_json),
    linkedEntryIds: parseJsonArrayField(row.linked_ids_json),
    preciseReferences: parseJsonArrayField(row.references_json),
    vibeReferences: parseJsonArrayField(row.vibes_json),
    createdAt: String(row.created_at ?? ''),
    updatedAt: String(row.updated_at ?? ''),
    deletedAt: row.deleted_at ? String(row.deleted_at) : null,
    revision: Number(row.revision ?? 0),
  };
}

/**
 * Maps a `sync_documents` D1 row to its wire JSON object representation.
 * @param {Record<string, unknown>} row
 * @returns {SyncDocumentWirePayload}
 */
export function mapRowToDocument(row) {
  return {
    docKey: String(row.doc_key ?? ''),
    payload: parseJsonObjectField(row.payload_json),
    blobHashes: parseJsonArrayField(row.blob_hashes_json).map((x) => String(x)),
    updatedAt: String(row.updated_at ?? ''),
    deletedAt: row.deleted_at ? String(row.deleted_at) : null,
    revision: Number(row.revision ?? 0),
  };
}

/**
 * Resolves a stored JSON array column into a safe raw JSON array string without reparsing valid rows
 * when SQLite `json_valid(...)` confirms validity.
 * @param {unknown} raw
 * @param {unknown} validHint
 * @param {boolean} [stringifyElements=false]
 * @returns {string}
 */
function resolveRawJsonArray(raw, validHint, stringifyElements = false) {
  if (raw === '[]') return '[]';
  if (typeof raw !== 'string') return '[]';
  const trimmed = raw.trim();
  if (
    trimmed.length < 2 ||
    trimmed[0] !== '[' ||
    trimmed[trimmed.length - 1] !== ']'
  ) {
    return '[]';
  }
  if (validHint === 1) {
    return trimmed;
  }
  if (validHint === 0) {
    return '[]';
  }
  const parsed = parseJsonArrayField(trimmed);
  if (stringifyElements) {
    return JSON.stringify(parsed.map((item) => String(item)));
  }
  return JSON.stringify(parsed);
}

/**
 * Resolves a stored JSON object column into a safe raw JSON object string without reparsing valid rows
 * when SQLite `json_valid(...)` confirms validity.
 * @param {unknown} raw
 * @param {unknown} validHint
 * @returns {string}
 */
function resolveRawJsonObject(raw, validHint) {
  if (raw === '{}') return '{}';
  if (typeof raw !== 'string') return '{}';
  const trimmed = raw.trim();
  if (
    trimmed.length < 2 ||
    trimmed[0] !== '{' ||
    trimmed[trimmed.length - 1] !== '}'
  ) {
    return '{}';
  }
  if (validHint === 1) {
    return trimmed;
  }
  if (validHint === 0) {
    return '{}';
  }
  return JSON.stringify(parseJsonObjectField(trimmed));
}

/**
 * Serializes a `sync_entries` D1 row directly into a JSON string without double-serializing stored JSON columns.
 * @param {Record<string, unknown>} row
 * @returns {string}
 */
export function serializeEntryRowToJson(row) {
  const revisionNum = Number(row.revision ?? 0);
  const revisionStr = Number.isFinite(revisionNum) ? String(revisionNum) : '0';
  const series = typeof row.series === 'string' ? row.series : '';
  const previewHash = row.preview_hash
    ? JSON.stringify(String(row.preview_hash))
    : 'null';
  const previewExt = row.preview_ext
    ? JSON.stringify(String(row.preview_ext))
    : 'null';
  const deletedAt = row.deleted_at
    ? JSON.stringify(String(row.deleted_at))
    : 'null';
  const rawStyleParams = resolveRawJsonObject(
    row.style_params_json,
    row._style_params_valid,
  );
  const styleParamsPart =
    rawStyleParams !== '{}' ? `,"styleParams":${rawStyleParams}` : '';

  return (
    `{"id":${JSON.stringify(String(row.id ?? ''))}` +
    `,"title":${JSON.stringify(String(row.title ?? ''))}` +
    `,"category":${JSON.stringify(String(row.category ?? ''))}` +
    `,"series":${JSON.stringify(series)}` +
    `,"prompt":${JSON.stringify(String(row.prompt ?? ''))}` +
    `,"negativePrompt":${JSON.stringify(String(row.negative_prompt ?? ''))}` +
    `,"prefixPrompt":${JSON.stringify(String(row.prefix_prompt ?? ''))}` +
    `,"suffixPrompt":${JSON.stringify(String(row.suffix_prompt ?? ''))}` +
    styleParamsPart +
    `,"tags":${resolveRawJsonArray(row.tags_json, row._tags_valid, true)}` +
    `,"isFavorite":${row.is_favorite ? 'true' : 'false'}` +
    `,"isBuiltin":${row.is_builtin ? 'true' : 'false'}` +
    `,"previewHash":${previewHash}` +
    `,"previewExt":${previewExt}` +
    `,"characterPrompts":${resolveRawJsonArray(row.characters_json, row._characters_valid)}` +
    `,"linkedEntryIds":${resolveRawJsonArray(row.linked_ids_json, row._linked_ids_valid)}` +
    `,"preciseReferences":${resolveRawJsonArray(row.references_json, row._references_valid)}` +
    `,"vibeReferences":${resolveRawJsonArray(row.vibes_json, row._vibes_valid)}` +
    `,"createdAt":${JSON.stringify(String(row.created_at ?? ''))}` +
    `,"updatedAt":${JSON.stringify(String(row.updated_at ?? ''))}` +
    `,"deletedAt":${deletedAt}` +
    `,"revision":${revisionStr}}`
  );
}

/**
 * Serializes a `sync_documents` D1 row directly into a JSON string without double-serializing stored JSON columns.
 * @param {Record<string, unknown>} row
 * @returns {string}
 */
export function serializeDocumentRowToJson(row) {
  const revisionNum = Number(row.revision ?? 0);
  const revisionStr = Number.isFinite(revisionNum) ? String(revisionNum) : '0';
  const deletedAt = row.deleted_at
    ? JSON.stringify(String(row.deleted_at))
    : 'null';

  return (
    `{"docKey":${JSON.stringify(String(row.doc_key ?? ''))}` +
    `,"payload":${resolveRawJsonObject(row.payload_json, row._payload_valid)}` +
    `,"blobHashes":${resolveRawJsonArray(row.blob_hashes_json, row._blob_hashes_valid, true)}` +
    `,"updatedAt":${JSON.stringify(String(row.updated_at ?? ''))}` +
    `,"deletedAt":${deletedAt}` +
    `,"revision":${revisionStr}}`
  );
}

/** @type {WeakSet<D1Database>} */
const migratedSchemaDbs = new WeakSet();

/**
 * Executes an `ALTER TABLE ... ADD COLUMN` statement, ignoring duplicate-column errors.
 * @param {D1Database} db
 * @param {string} sql
 * @returns {Promise<void>}
 */
async function addColumnIfMissing(db, sql) {
  try {
    await db.prepare(sql).run();
  } catch (err) {
    const msg = String(
      err instanceof Error ? err.message : err || '',
    ).toLowerCase();
    if (!msg.includes('duplicate column')) {
      throw err;
    }
  }
}

/**
 * Performs idempotent zero-downtime DDL upgrades for legacy D1 schemas and caches per DB instance.
 * @param {D1Database} db
 * @returns {Promise<void>}
 */
export async function ensureSchema(db) {
  if (migratedSchemaDbs.has(db)) return;

  // 0. 冷启动自建全表（支持全新空 D1 数据库零手工 SQL 初始化）
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_meta (
         namespace TEXT PRIMARY KEY,
         revision INTEGER NOT NULL DEFAULT 0,
         updated_at TEXT NOT NULL
       )`,
    )
    .run();

  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_entries (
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
       )`,
    )
    .run();

  await db
    .prepare(
      `CREATE INDEX IF NOT EXISTS idx_sync_entries_ns_rev
         ON sync_entries (namespace, revision)`,
    )
    .run();

  await db
    .prepare(
      `CREATE INDEX IF NOT EXISTS idx_sync_entries_preview_hash
         ON sync_entries (preview_hash)`,
    )
    .run();

  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_images (
         hash TEXT PRIMARY KEY,
         mime_type TEXT NOT NULL,
         ext TEXT NOT NULL,
         size_bytes INTEGER NOT NULL,
         chunk_count INTEGER NOT NULL,
         created_at TEXT NOT NULL
       )`,
    )
    .run();

  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_image_chunks (
         hash TEXT NOT NULL,
         chunk_index INTEGER NOT NULL,
         data_b64 TEXT NOT NULL,
         created_at TEXT NOT NULL DEFAULT '',
         PRIMARY KEY (hash, chunk_index)
       )`,
    )
    .run();

  // 1. 兼容旧版 sync_entries 逐列自动补齐
  const { results } = await db.prepare('PRAGMA table_info(sync_entries)').all();
  const cols = new Set((results || []).map((r) => String(r.name)));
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
  if (!cols.has('style_params_json')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_entries ADD COLUMN style_params_json TEXT NOT NULL DEFAULT '{}'",
    );
  }

  await db
    .prepare(
      `CREATE INDEX IF NOT EXISTS idx_sync_entries_ns_rev_id
         ON sync_entries (namespace, revision, id)`,
    )
    .run();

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

  await db
    .prepare(
      `CREATE INDEX IF NOT EXISTS idx_sync_documents_ns_scope_rev_key
         ON sync_documents (namespace, scope, revision, doc_key)`,
    )
    .run();

  // 3. 兼容旧版 sync_image_chunks 补齐 created_at 列与覆盖索引（用于孤儿分块回收宽限期与避免全表扫描）
  const { results: chunkColsRes } = await db
    .prepare('PRAGMA table_info(sync_image_chunks)')
    .all();
  const chunkCols = new Set((chunkColsRes || []).map((r) => String(r.name)));
  if (chunkCols.size > 0) {
    if (!chunkCols.has('created_at')) {
      await addColumnIfMissing(
        db,
        "ALTER TABLE sync_image_chunks ADD COLUMN created_at TEXT NOT NULL DEFAULT ''",
      );
    }
    await db
      .prepare(
        `CREATE INDEX IF NOT EXISTS idx_sync_image_chunks_created_at_hash
           ON sync_image_chunks (created_at, hash)`,
      )
      .run();
  }

  migratedSchemaDbs.add(db);
}

/**
 * Executes prepared statements in sequential `db.batch` slices bounded by statement count and byte size.
 * @param {D1Database} db
 * @param {D1PreparedStatement[]} statements
 * @param {number[] | null} [statementBytes=null]
 * @returns {Promise<D1Result[]>}
 */
export async function executeBatches(db, statements, statementBytes = null) {
  /** @type {D1Result[]} */
  const allResults = [];
  if (!statements || statements.length === 0) return allResults;

  /** @type {D1PreparedStatement[]} */
  let slice = [];
  let sliceBytes = 0;

  async function flushSlice() {
    if (slice.length === 0) return;
    const batchResults = await db.batch(slice);
    if (Array.isArray(batchResults)) {
      allResults.push(...batchResults);
    }
    slice = [];
    sliceBytes = 0;
  }

  for (let i = 0; i < statements.length; i++) {
    const nextBytes = statementBytes ? (statementBytes[i] ?? 0) : 0;
    if (
      slice.length >= D1_BATCH_STATEMENTS ||
      (statementBytes &&
        slice.length > 0 &&
        sliceBytes + nextBytes > D1_BATCH_MAX_BYTES)
    ) {
      await flushSlice();
    }
    slice.push(statements[i]);
    sliceBytes += nextBytes;
  }
  await flushSlice();
  return allResults;
}

/**
 * Prepares an atomic revision increment statement for `sync_meta` (`prompt_library`).
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} serverNow
 * @returns {D1PreparedStatement}
 */
export function prepareAllocateNamespaceRevision(db, namespace, serverNow) {
  return db
    .prepare(
      `INSERT INTO sync_meta (namespace, revision, updated_at)
       VALUES (?, 1, ?)
       ON CONFLICT(namespace) DO UPDATE SET
         revision = revision + 1,
         updated_at = excluded.updated_at
       RETURNING revision`,
    )
    .bind(namespace, serverNow);
}

/**
 * Prepares an atomic revision increment statement for `sync_scope_meta`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {string} serverNow
 * @returns {D1PreparedStatement}
 */
export function prepareAllocateScopeRevision(db, namespace, scope, serverNow) {
  return db
    .prepare(
      `INSERT INTO sync_scope_meta (namespace, scope, revision, updated_at)
       VALUES (?, ?, 1, ?)
       ON CONFLICT(namespace, scope) DO UPDATE SET
         revision = revision + 1,
         updated_at = excluded.updated_at
       RETURNING revision`,
    )
    .bind(namespace, scope, serverNow);
}

/**
 * Atomically allocates and returns the next revision number for a namespace.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} serverNow
 * @returns {Promise<number>}
 */
export async function allocateNamespaceRevision(db, namespace, serverNow) {
  const updated = await prepareAllocateNamespaceRevision(
    db,
    namespace,
    serverNow,
  ).first();
  return Number(updated?.revision ?? 1);
}

/**
 * Invokes `onChunk` over slices of `items` sized safely for SQLite `IN (...)` parameter limits.
 * @template T
 * @param {readonly T[]} items
 * @param {(chunk: T[], placeholders: string) => void} onChunk
 * @param {number} [batchSize=SQL_IN_BATCH_SIZE]
 * @returns {void}
 */
export function forEachSqlInChunk(
  items,
  onChunk,
  batchSize = SQL_IN_BATCH_SIZE,
) {
  if (!items || items.length === 0) return;
  for (let i = 0; i < items.length; i += batchSize) {
    const chunk = items.slice(i, i + batchSize);
    const placeholders = chunk.map(() => '?').join(', ');
    onChunk(chunk, placeholders);
  }
}

/**
 * Packs multi-row SQL `INSERT ... ON CONFLICT` statements bounded by row count and UTF-8 byte size.
 * @template T
 * @param {D1Database} db
 * @param {readonly T[]} items
 * @param {{
 *   maxBatchSize: number,
 *   maxPayloadBytes: number,
 *   estimateBytes: (item: T) => number,
 *   rowPlaceholders: string,
 *   appendBindParams: (params: unknown[], item: T) => void,
 *   buildSql: (placeholders: string) => string,
 * }} config
 * @returns {StatementBatchPlan}
 */
function prepareMultiRowUpsert(
  db,
  items,
  {
    maxBatchSize,
    maxPayloadBytes,
    estimateBytes,
    rowPlaceholders,
    appendBindParams,
    buildSql,
  },
) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  /** @type {number[]} */
  const byteSizes = [];
  if (!items || items.length === 0) {
    return { statements, byteSizes };
  }

  /** @type {T[]} */
  let chunk = [];
  let chunkBytes = 0;

  function flushChunk() {
    if (chunk.length === 0) return;
    const placeholders = chunk.map(() => rowPlaceholders).join(', ');
    /** @type {unknown[]} */
    const params = [];
    for (const item of chunk) {
      appendBindParams(params, item);
    }
    statements.push(db.prepare(buildSql(placeholders)).bind(...params));
    byteSizes.push(chunkBytes);
    chunk = [];
    chunkBytes = 0;
  }

  for (const item of items) {
    const rowBytes = estimateBytes(item);
    if (
      chunk.length >= maxBatchSize ||
      (chunk.length > 0 && chunkBytes + rowBytes > maxPayloadBytes)
    ) {
      flushChunk();
    }
    chunk.push(item);
    chunkBytes += rowBytes;
  }
  flushChunk();

  return { statements, byteSizes };
}

const ENTRY_ROW_PLACEHOLDERS =
  '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)';

const ENTRY_UPSERT_CONFLICT = `ON CONFLICT(namespace, id) DO UPDATE SET
         title = excluded.title,
         category = excluded.category,
         series = excluded.series,
         prompt = excluded.prompt,
         negative_prompt = excluded.negative_prompt,
         prefix_prompt = excluded.prefix_prompt,
         suffix_prompt = excluded.suffix_prompt,
         style_params_json = excluded.style_params_json,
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
         revision = excluded.revision`;

const ENTRY_UPSERT_CONFLICT_PRESERVE_STYLE_PARAMS = `ON CONFLICT(namespace, id) DO UPDATE SET
         title = excluded.title,
         category = excluded.category,
         series = excluded.series,
         prompt = excluded.prompt,
         negative_prompt = excluded.negative_prompt,
         prefix_prompt = excluded.prefix_prompt,
         suffix_prompt = excluded.suffix_prompt,
         style_params_json = CASE
           WHEN sync_entries.deleted_at IS NULL THEN sync_entries.style_params_json
           ELSE excluded.style_params_json
         END,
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
         revision = excluded.revision`;

const utf8Encoder = new TextEncoder();

/**
 * Computes the UTF-8 byte length of a string.
 * @param {string | null | undefined} str
 * @returns {number}
 */
function utf8ByteLength(str) {
  return typeof str === 'string' && str.length > 0
    ? utf8Encoder.encode(str).byteLength
    : 0;
}

/**
 * Estimates the UTF-8 bind payload size of a normalized prompt entry.
 * @param {NormalizedPromptEntry} e
 * @returns {number}
 */
function estimateEntryBytes(e) {
  return (
    utf8ByteLength(e.id) +
    utf8ByteLength(e.title) +
    utf8ByteLength(e.category) +
    utf8ByteLength(e.series) +
    utf8ByteLength(e.prompt) +
    utf8ByteLength(e.negativePrompt) +
    utf8ByteLength(e.prefixPrompt) +
    utf8ByteLength(e.suffixPrompt) +
    utf8ByteLength(e.styleParamsJson) +
    utf8ByteLength(e.tagsJson) +
    utf8ByteLength(e.previewHash) +
    utf8ByteLength(e.previewExt) +
    utf8ByteLength(e.charactersJson) +
    utf8ByteLength(e.linkedIdsJson) +
    utf8ByteLength(e.referencesJson) +
    utf8ByteLength(e.vibesJson) +
    128
  );
}

/**
 * Appends bind parameters for one `sync_entries` row.
 * @param {unknown[]} params
 * @param {string} namespace
 * @param {NormalizedPromptEntry} e
 * @param {number} nextRevision
 * @returns {void}
 */
function appendEntryBindParams(params, namespace, e, nextRevision) {
  params.push(
    namespace,
    e.id,
    e.title,
    e.category,
    e.series,
    e.prompt,
    e.negativePrompt,
    e.prefixPrompt,
    e.suffixPrompt,
    e.styleParamsJson,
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

/**
 * Prepares multi-row upsert statements for `sync_entries`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly NormalizedPromptEntry[]} entries
 * @param {number} nextRevision
 * @returns {StatementBatchPlan}
 */
export function prepareUpsertEntriesMultiRow(
  db,
  namespace,
  entries,
  nextRevision,
) {
  /** @type {NormalizedPromptEntry[]} */
  const overwriteEntries = [];
  /** @type {NormalizedPromptEntry[]} */
  const preserveEntries = [];
  for (const entry of entries || []) {
    if (entry.preserveExistingStyleParams) {
      preserveEntries.push(entry);
    } else {
      overwriteEntries.push(entry);
    }
  }

  /** @param {readonly NormalizedPromptEntry[]} batch @param {string} conflictClause */
  const buildPlan = (batch, conflictClause) =>
    prepareMultiRowUpsert(db, batch, {
      maxBatchSize: MULTI_ROW_ENTRY_BATCH_SIZE,
      maxPayloadBytes: MAX_DOC_PAYLOAD_BYTES,
      estimateBytes: estimateEntryBytes,
      rowPlaceholders: ENTRY_ROW_PLACEHOLDERS,
      appendBindParams: (params, entry) =>
        appendEntryBindParams(params, namespace, entry, nextRevision),
      buildSql: (placeholders) =>
        `INSERT INTO sync_entries (
           namespace, id, title, category, series, prompt, negative_prompt, prefix_prompt, suffix_prompt, style_params_json, tags_json,
           is_favorite, is_builtin, preview_hash, preview_ext, characters_json, linked_ids_json, references_json, vibes_json,
           created_at, updated_at, deleted_at, revision
         ) VALUES ${placeholders}
         ${conflictClause}`,
    });

  const overwritePlan = buildPlan(overwriteEntries, ENTRY_UPSERT_CONFLICT);
  const preservePlan = buildPlan(
    preserveEntries,
    ENTRY_UPSERT_CONFLICT_PRESERVE_STYLE_PARAMS,
  );
  return {
    statements: [...overwritePlan.statements, ...preservePlan.statements],
    byteSizes: [...overwritePlan.byteSizes, ...preservePlan.byteSizes],
  };
}

const DOC_ROW_PLACEHOLDERS = '(?, ?, ?, ?, ?, ?, ?, ?)';

const DOC_UPSERT_CONFLICT = `ON CONFLICT(namespace, scope, doc_key) DO UPDATE SET
         payload_json = excluded.payload_json,
         blob_hashes_json = excluded.blob_hashes_json,
         updated_at = excluded.updated_at,
         deleted_at = excluded.deleted_at,
         revision = excluded.revision`;

/**
 * Estimates the UTF-8 bind payload size of a normalized sync document.
 * @param {NormalizedSyncDocument} doc
 * @returns {number}
 */
function estimateDocBytes(doc) {
  return (
    utf8ByteLength(doc.docKey) +
    utf8ByteLength(doc.payloadJson) +
    utf8ByteLength(doc.blobHashesJson) +
    96
  );
}

/**
 * Prepares multi-row upsert statements for `sync_documents`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {readonly NormalizedSyncDocument[]} docs
 * @param {number} nextRevision
 * @returns {StatementBatchPlan}
 */
export function prepareUpsertDocumentsMultiRow(
  db,
  namespace,
  scope,
  docs,
  nextRevision,
) {
  return prepareMultiRowUpsert(db, docs, {
    maxBatchSize: MULTI_ROW_DOC_BATCH_SIZE,
    maxPayloadBytes: MAX_DOC_PAYLOAD_BYTES,
    estimateBytes: estimateDocBytes,
    rowPlaceholders: DOC_ROW_PLACEHOLDERS,
    appendBindParams: (params, doc) => {
      params.push(
        namespace,
        scope,
        doc.docKey,
        doc.payloadJson,
        doc.blobHashesJson,
        doc.updatedAt,
        doc.deletedAt,
        nextRevision,
      );
    },
    buildSql: (placeholders) =>
      `INSERT INTO sync_documents (
         namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision
       ) VALUES ${placeholders}
       ${DOC_UPSERT_CONFLICT}`,
  });
}

/**
 * Prepares chunked timestamp lookup statements for `sync_entries`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly string[]} ids
 * @returns {D1PreparedStatement[]}
 */
export function prepareFetchExistingTimestampsStatements(db, namespace, ids) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  forEachSqlInChunk(ids, (chunk, placeholders) => {
    statements.push(
      db
        .prepare(
          `SELECT id, updated_at, deleted_at FROM sync_entries WHERE namespace = ? AND id IN (${placeholders})`,
        )
        .bind(namespace, ...chunk),
    );
  });
  return statements;
}

/**
 * Prepares chunked timestamp lookup statements for `sync_documents`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {readonly string[]} docKeys
 * @returns {D1PreparedStatement[]}
 */
export function prepareFetchExistingDocumentTimestampsStatements(
  db,
  namespace,
  scope,
  docKeys,
) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  forEachSqlInChunk(docKeys, (chunk, placeholders) => {
    statements.push(
      db
        .prepare(
          `SELECT doc_key, updated_at, deleted_at FROM sync_documents
           WHERE namespace = ? AND scope = ? AND doc_key IN (${placeholders})`,
        )
        .bind(namespace, scope, ...chunk),
    );
  });
  return statements;
}

/**
 * Builds a map of item key -> effective timestamp (epoch ms) from D1 batch results.
 * @param {readonly D1Result[]} batchResults
 * @param {string} keyColumn
 * @returns {Map<string, number>}
 */
export function parseTimestampMapFromBatchResults(batchResults, keyColumn) {
  /** @type {Map<string, number>} */
  const map = new Map();
  for (const res of batchResults) {
    for (const row of res?.results || []) {
      const effectiveIso = row.deleted_at || row.updated_at;
      const ms = parseTimestampMs(effectiveIso) ?? 0;
      map.set(String(row[keyColumn]), ms);
    }
  }
  return map;
}

/**
 * Fetches existing `sync_entries` timestamps for a list of IDs.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly string[]} ids
 * @returns {Promise<Map<string, number>>}
 */
export async function fetchExistingTimestamps(db, namespace, ids) {
  const statements = prepareFetchExistingTimestampsStatements(
    db,
    namespace,
    ids,
  );
  if (statements.length === 0) return new Map();
  const batchResults = await executeBatches(db, statements);
  return parseTimestampMapFromBatchResults(batchResults, 'id');
}

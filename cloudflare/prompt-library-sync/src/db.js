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

export function mapRowToEntry(row) {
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

export function mapRowToDocument(row) {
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

export async function ensureSchema(db) {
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

  // 3. 兼容旧版 sync_image_chunks 补齐 created_at 列（用于孤儿分块回收宽限期）
  const { results: chunkColsRes } = await db
    .prepare('PRAGMA table_info(sync_image_chunks)')
    .all();
  const chunkCols = new Set((chunkColsRes || []).map((r) => r.name));
  if (chunkCols.size > 0 && !chunkCols.has('created_at')) {
    await addColumnIfMissing(
      db,
      "ALTER TABLE sync_image_chunks ADD COLUMN created_at TEXT NOT NULL DEFAULT ''",
    );
  }

  migratedSchemaDbs.add(db);
}

export async function executeBatches(db, statements, statementBytes = null) {
  const allResults = [];
  if (!statements || statements.length === 0) return allResults;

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

export async function allocateNamespaceRevision(db, namespace, serverNow) {
  const updated = await prepareAllocateNamespaceRevision(
    db,
    namespace,
    serverNow,
  ).first();
  return Number(updated?.revision ?? 1);
}

export async function allocateScopeRevision(db, namespace, scope, serverNow) {
  const updated = await prepareAllocateScopeRevision(
    db,
    namespace,
    scope,
    serverNow,
  ).first();
  return Number(updated?.revision ?? 1);
}

const ENTRY_ROW_PLACEHOLDERS =
  '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)';

const ENTRY_UPSERT_CONFLICT = `ON CONFLICT(namespace, id) DO UPDATE SET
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
         revision = excluded.revision`;

const utf8Encoder = new TextEncoder();

function utf8ByteLength(str) {
  return typeof str === 'string' && str.length > 0
    ? utf8Encoder.encode(str).byteLength
    : 0;
}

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

export function prepareUpsertEntry(db, namespace, e, nextRevision) {
  const params = [];
  appendEntryBindParams(params, namespace, e, nextRevision);
  return db
    .prepare(
      `INSERT INTO sync_entries (
         namespace, id, title, category, series, prompt, negative_prompt, prefix_prompt, suffix_prompt, tags_json,
         is_favorite, is_builtin, preview_hash, preview_ext, characters_json, linked_ids_json, references_json, vibes_json,
         created_at, updated_at, deleted_at, revision
       ) VALUES ${ENTRY_ROW_PLACEHOLDERS}
       ${ENTRY_UPSERT_CONFLICT}`,
    )
    .bind(...params);
}

export function prepareUpsertEntriesMultiRow(
  db,
  namespace,
  entries,
  nextRevision,
) {
  const statements = [];
  const byteSizes = [];
  if (!entries || entries.length === 0) {
    return { statements, byteSizes };
  }

  let chunk = [];
  let chunkBytes = 0;

  function flushChunk() {
    if (chunk.length === 0) return;
    const placeholders = chunk.map(() => ENTRY_ROW_PLACEHOLDERS).join(', ');
    const params = [];
    for (const e of chunk) {
      appendEntryBindParams(params, namespace, e, nextRevision);
    }
    statements.push(
      db
        .prepare(
          `INSERT INTO sync_entries (
             namespace, id, title, category, series, prompt, negative_prompt, prefix_prompt, suffix_prompt, tags_json,
             is_favorite, is_builtin, preview_hash, preview_ext, characters_json, linked_ids_json, references_json, vibes_json,
             created_at, updated_at, deleted_at, revision
           ) VALUES ${placeholders}
           ${ENTRY_UPSERT_CONFLICT}`,
        )
        .bind(...params),
    );
    byteSizes.push(chunkBytes);
    chunk = [];
    chunkBytes = 0;
  }

  for (const e of entries) {
    const rowBytes = estimateEntryBytes(e);
    if (
      chunk.length >= MULTI_ROW_ENTRY_BATCH_SIZE ||
      (chunk.length > 0 && chunkBytes + rowBytes > MAX_DOC_PAYLOAD_BYTES)
    ) {
      flushChunk();
    }
    chunk.push(e);
    chunkBytes += rowBytes;
  }
  flushChunk();

  return { statements, byteSizes };
}

const DOC_ROW_PLACEHOLDERS = '(?, ?, ?, ?, ?, ?, ?, ?)';

const DOC_UPSERT_CONFLICT = `ON CONFLICT(namespace, scope, doc_key) DO UPDATE SET
         payload_json = excluded.payload_json,
         blob_hashes_json = excluded.blob_hashes_json,
         updated_at = excluded.updated_at,
         deleted_at = excluded.deleted_at,
         revision = excluded.revision`;

function estimateDocBytes(doc) {
  return (
    utf8ByteLength(doc.docKey) +
    utf8ByteLength(doc.payloadJson) +
    utf8ByteLength(doc.blobHashesJson) +
    96
  );
}

export function prepareUpsertDocument(db, namespace, scope, doc, nextRevision) {
  return db
    .prepare(
      `INSERT INTO sync_documents (
         namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision
       ) VALUES ${DOC_ROW_PLACEHOLDERS}
       ${DOC_UPSERT_CONFLICT}`,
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

export function prepareUpsertDocumentsMultiRow(
  db,
  namespace,
  scope,
  docs,
  nextRevision,
) {
  const statements = [];
  const byteSizes = [];
  if (!docs || docs.length === 0) {
    return { statements, byteSizes };
  }

  let chunk = [];
  let chunkBytes = 0;

  function flushChunk() {
    if (chunk.length === 0) return;
    const placeholders = chunk.map(() => DOC_ROW_PLACEHOLDERS).join(', ');
    const params = [];
    for (const doc of chunk) {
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
    }
    statements.push(
      db
        .prepare(
          `INSERT INTO sync_documents (
             namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision
           ) VALUES ${placeholders}
           ${DOC_UPSERT_CONFLICT}`,
        )
        .bind(...params),
    );
    byteSizes.push(chunkBytes);
    chunk = [];
    chunkBytes = 0;
  }

  for (const doc of docs) {
    const rowBytes = estimateDocBytes(doc);
    if (
      chunk.length >= MULTI_ROW_DOC_BATCH_SIZE ||
      (chunk.length > 0 && chunkBytes + rowBytes > MAX_DOC_PAYLOAD_BYTES)
    ) {
      flushChunk();
    }
    chunk.push(doc);
    chunkBytes += rowBytes;
  }
  flushChunk();

  return { statements, byteSizes };
}

export function prepareFetchExistingTimestampsStatements(db, namespace, ids) {
  const statements = [];
  if (!ids || ids.length === 0) return statements;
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
  return statements;
}

export function prepareFetchExistingDocumentTimestampsStatements(
  db,
  namespace,
  scope,
  docKeys,
) {
  const statements = [];
  if (!docKeys || docKeys.length === 0) return statements;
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
  return statements;
}

export function parseTimestampMapFromBatchResults(batchResults, keyColumn) {
  const map = new Map();
  for (const res of batchResults) {
    for (const row of res?.results || []) {
      const effectiveIso = row.deleted_at || row.updated_at;
      const ms = parseTimestampMs(effectiveIso) ?? 0;
      map.set(row[keyColumn], ms);
    }
  }
  return map;
}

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

export async function fetchExistingDocumentTimestamps(
  db,
  namespace,
  scope,
  docKeys,
) {
  const statements = prepareFetchExistingDocumentTimestampsStatements(
    db,
    namespace,
    scope,
    docKeys,
  );
  if (statements.length === 0) return new Map();
  const batchResults = await executeBatches(db, statements);
  return parseTimestampMapFromBatchResults(batchResults, 'doc_key');
}

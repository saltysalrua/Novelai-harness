import { forEachSqlInChunk } from './db.js';
import { parseTimestampMs } from './http.js';

/**
 * @typedef {import('./http.js').D1Database} D1Database
 * @typedef {import('./http.js').D1PreparedStatement} D1PreparedStatement
 * @typedef {import('./db.js').StatementBatchPlan} StatementBatchPlan
 */

/**
 * @typedef {Object} PushWritePlan
 * @property {D1PreparedStatement[]} statements
 * @property {number[]} byteSizes
 * @property {number} appliedCount
 */

/**
 * Builds tombstone `UPDATE` statements for removed `sync_entries` rows.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly string[]} tombstoneIds
 * @param {string} serverNow
 * @param {number} nextRevision
 * @returns {StatementBatchPlan}
 */
export function buildPromptEntryTombstoneStatements(
  db,
  namespace,
  tombstoneIds,
  serverNow,
  nextRevision,
) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  /** @type {number[]} */
  const byteSizes = [];
  forEachSqlInChunk(tombstoneIds, (chunk, placeholders) => {
    statements.push(
      db
        .prepare(
          `UPDATE sync_entries
           SET deleted_at = ?, updated_at = ?, series = '', style_params_json = '{}', preview_hash = NULL, preview_ext = NULL,
               characters_json = '[]', linked_ids_json = '[]', references_json = '[]', vibes_json = '[]', revision = ?
           WHERE namespace = ? AND id IN (${placeholders})`,
        )
        .bind(serverNow, serverNow, nextRevision, namespace, ...chunk),
    );
    byteSizes.push(chunk.length * 48 + 128);
  });
  return { statements, byteSizes };
}

/**
 * Builds tombstone `UPDATE` statements for removed `sync_documents` rows.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {readonly string[]} tombstoneKeys
 * @param {string} serverNow
 * @param {number} nextRevision
 * @returns {StatementBatchPlan}
 */
export function buildDocumentTombstoneStatements(
  db,
  namespace,
  scope,
  tombstoneKeys,
  serverNow,
  nextRevision,
) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  /** @type {number[]} */
  const byteSizes = [];
  forEachSqlInChunk(tombstoneKeys, (chunk, placeholders) => {
    statements.push(
      db
        .prepare(
          `UPDATE sync_documents
           SET deleted_at = ?, updated_at = ?, payload_json = '{}', blob_hashes_json = '[]', revision = ?
           WHERE namespace = ? AND scope = ? AND doc_key IN (${placeholders})`,
        )
        .bind(serverNow, serverNow, nextRevision, namespace, scope, ...chunk),
    );
    byteSizes.push(chunk.length * 48 + 128);
  });
  return { statements, byteSizes };
}

/**
 * Computes the set of tombstone and upsert D1 statements for a push operation (`merge` or `replace`).
 * @template {{ updatedAt: string, deletedAt: string | null }} T
 * @param {{
 *   mode: 'merge' | 'replace',
 *   items: readonly T[],
 *   getKey: (item: T) => string,
 *   existingRows?: readonly Record<string, unknown>[],
 *   existingRowKey?: string,
 *   existingTimestamps?: ReadonlyMap<string, number> | null,
 *   buildTombstoneStatements: (keys: string[]) => StatementBatchPlan,
 *   buildUpsertStatements: (items: T[]) => StatementBatchPlan,
 * }} options
 * @returns {PushWritePlan}
 */
export function buildPushWritePlan({
  mode,
  items,
  getKey,
  existingRows = [],
  existingRowKey = 'id',
  existingTimestamps = null,
  buildTombstoneStatements,
  buildUpsertStatements,
}) {
  /** @type {D1PreparedStatement[]} */
  const statements = [];
  /** @type {number[]} */
  const byteSizes = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const incomingActiveKeys = new Set(
      items.filter((item) => item.deletedAt === null).map(getKey),
    );
    /** @type {string[]} */
    const tombstoneKeys = [];
    for (const row of existingRows) {
      const key = String(row[existingRowKey]);
      if (!incomingActiveKeys.has(key)) {
        tombstoneKeys.push(key);
      }
    }
    const tombstones = buildTombstoneStatements(tombstoneKeys);
    statements.push(...tombstones.statements);
    byteSizes.push(...tombstones.byteSizes);
    appliedCount += tombstoneKeys.length;

    const upserts = buildUpsertStatements(Array.from(items));
    statements.push(...upserts.statements);
    byteSizes.push(...upserts.byteSizes);
    appliedCount += items.length;
  } else {
    /** @type {T[]} */
    const winningItems = [];
    for (const item of items) {
      const incomingMs =
        parseTimestampMs(item.deletedAt || item.updatedAt) ?? 0;
      const existingMs = existingTimestamps?.get(getKey(item));
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      winningItems.push(item);
    }
    const upserts = buildUpsertStatements(winningItems);
    statements.push(...upserts.statements);
    byteSizes.push(...upserts.byteSizes);
    appliedCount += winningItems.length;
  }

  return { statements, byteSizes, appliedCount };
}

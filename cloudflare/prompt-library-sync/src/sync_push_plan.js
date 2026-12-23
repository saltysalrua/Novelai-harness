import { SQL_IN_BATCH_SIZE } from './constants.js';
import { parseTimestampMs } from './http.js';

export function buildPromptEntryTombstoneStatements(
  db,
  namespace,
  tombstoneIds,
  serverNow,
  nextRevision,
) {
  const statements = [];
  const byteSizes = [];
  for (let i = 0; i < tombstoneIds.length; i += SQL_IN_BATCH_SIZE) {
    const chunk = tombstoneIds.slice(i, i + SQL_IN_BATCH_SIZE);
    const placeholders = chunk.map(() => '?').join(', ');
    statements.push(
      db
        .prepare(
          `UPDATE sync_entries
           SET deleted_at = ?, updated_at = ?, series = '', preview_hash = NULL, preview_ext = NULL,
               characters_json = '[]', linked_ids_json = '[]', references_json = '[]', vibes_json = '[]', revision = ?
           WHERE namespace = ? AND id IN (${placeholders})`,
        )
        .bind(serverNow, serverNow, nextRevision, namespace, ...chunk),
    );
    byteSizes.push(chunk.length * 48 + 128);
  }
  return { statements, byteSizes };
}

export function buildDocumentTombstoneStatements(
  db,
  namespace,
  scope,
  tombstoneKeys,
  serverNow,
  nextRevision,
) {
  const statements = [];
  const byteSizes = [];
  for (let i = 0; i < tombstoneKeys.length; i += SQL_IN_BATCH_SIZE) {
    const chunk = tombstoneKeys.slice(i, i + SQL_IN_BATCH_SIZE);
    const placeholders = chunk.map(() => '?').join(', ');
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
  }
  return { statements, byteSizes };
}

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
  const statements = [];
  const byteSizes = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const incomingActiveKeys = new Set(
      items.filter((item) => item.deletedAt === null).map(getKey),
    );
    const tombstoneKeys = [];
    for (const row of existingRows) {
      const key = row[existingRowKey];
      if (!incomingActiveKeys.has(key)) {
        tombstoneKeys.push(key);
      }
    }
    const tombstones = buildTombstoneStatements(tombstoneKeys);
    statements.push(...tombstones.statements);
    byteSizes.push(...tombstones.byteSizes);
    appliedCount += tombstoneKeys.length;

    const upserts = buildUpsertStatements(items);
    statements.push(...upserts.statements);
    byteSizes.push(...upserts.byteSizes);
    appliedCount += items.length;
  } else {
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

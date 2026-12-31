import {
  DOCUMENT_SCOPES,
  PROTOCOL_VERSION,
  WORKER_BUILD_HASH,
  WORKER_CAPABILITIES,
  WORKER_VERSION,
} from './constants.js';
import {
  allocateNamespaceRevision,
  ensureSchema,
  executeBatches,
  fetchExistingTimestamps,
  mapRowToEntry,
  prepareUpsertEntriesMultiRow,
} from './db.js';
import {
  errorResponse,
  jsonResponse,
  normalizeNamespace,
  readJsonBody,
} from './http.js';
import { validateAndNormalizePromptEntries } from './sanitizers.js';
import {
  buildPromptEntryTombstoneStatements,
  buildPushWritePlan,
} from './sync_push_plan.js';

/**
 * @typedef {import('./http.js').D1Database} D1Database
 * @typedef {import('./http.js').WorkerEnv} WorkerEnv
 * @typedef {import('./sanitizers.js').NormalizedPromptEntry} NormalizedPromptEntry
 */

/**
 * Handles `GET /api/health` and returns protocol capabilities, namespace stats, and per-scope revisions.
 * @param {URL} url
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleHealth(url, env) {
  const namespace = normalizeNamespace(url.searchParams.get('namespace'));
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const [metaRes, entryStatsRes, imageStatsRes, scopeMetaRows, docStatsRows] =
    await env.DB.batch([
      env.DB.prepare(
        'SELECT revision, updated_at FROM sync_meta WHERE namespace = ?',
      ).bind(namespace),
      env.DB.prepare(
        `SELECT
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_entries
       WHERE namespace = ?`,
      ).bind(namespace),
      env.DB.prepare(
        `SELECT
         COUNT(*) AS image_count,
         COALESCE(SUM(size_bytes), 0) AS image_bytes
       FROM sync_images`,
      ).bind(),
      env.DB.prepare(
        'SELECT scope, revision, updated_at FROM sync_scope_meta WHERE namespace = ?',
      ).bind(namespace),
      env.DB.prepare(
        `SELECT
         scope,
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_documents
       WHERE namespace = ?
       GROUP BY scope`,
      ).bind(namespace),
    ]);

  const metaRow = metaRes?.results?.[0] ?? null;
  const entryStats = entryStatsRes?.results?.[0] ?? null;
  const imageStats = imageStatsRes?.results?.[0] ?? null;

  const promptRev = Number(metaRow?.revision ?? 0);
  const activeEntries = Number(entryStats?.active_count ?? 0);
  const tombstoneEntries = Number(entryStats?.tombstone_count ?? 0);
  const blobCount = Number(imageStats?.image_count ?? 0);
  const blobBytes = Number(imageStats?.image_bytes ?? 0);

  /** @type {Map<string, number>} */
  const scopeRevMap = new Map();
  for (const r of scopeMetaRows?.results || []) {
    scopeRevMap.set(String(r.scope), Number(r.revision ?? 0));
  }
  /** @type {Map<string, { activeCount: number, tombstoneCount: number }>} */
  const docStatMap = new Map();
  for (const r of docStatsRows?.results || []) {
    docStatMap.set(String(r.scope), {
      activeCount: Number(r.active_count ?? 0),
      tombstoneCount: Number(r.tombstone_count ?? 0),
    });
  }

  /** @type {Record<string, { revision: number, activeCount: number, tombstoneCount: number }>} */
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
    workerBuildHash: WORKER_BUILD_HASH,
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

/**
 * Handles legacy v1 `GET /api/sync` prompt library pulls.
 * @param {URL} url
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleGetSync(url, env) {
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
      capabilities: WORKER_CAPABILITIES,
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
    capabilities: WORKER_CAPABILITIES,
    namespace,
    revision: currentRev,
    unchanged: false,
    entries: (results || []).map(mapRowToEntry),
    serverTime: new Date().toISOString(),
  });
}

/**
 * Applies a validated v1 prompt library push against D1.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {readonly NormalizedPromptEntry[]} normalized
 * @param {string} serverNow
 * @returns {Promise<{ revision: number, appliedCount: number }>}
 */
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
  /** @type {Array<Record<string, unknown>>} */
  let existingRows = [];
  /** @type {Map<string, number> | null} */
  let existingTimestamps = null;

  if (mode === 'replace') {
    const res = await db
      .prepare(
        'SELECT id FROM sync_entries WHERE namespace = ? AND deleted_at IS NULL',
      )
      .bind(namespace)
      .all();
    existingRows = res?.results || [];
  } else {
    existingTimestamps = await fetchExistingTimestamps(
      db,
      namespace,
      normalized.map((e) => e.id),
    );
  }

  const plan = buildPushWritePlan({
    mode,
    items: normalized,
    getKey: (e) => e.id,
    existingRows,
    existingRowKey: 'id',
    existingTimestamps,
    buildTombstoneStatements: (tombstoneIds) =>
      buildPromptEntryTombstoneStatements(
        db,
        namespace,
        tombstoneIds,
        serverNow,
        nextRevision,
      ),
    buildUpsertStatements: (entries) =>
      prepareUpsertEntriesMultiRow(db, namespace, entries, nextRevision),
  });

  await executeBatches(db, plan.statements, plan.byteSizes);
  return { revision: nextRevision, appliedCount: plan.appliedCount };
}

/**
 * Handles legacy v1 `POST /api/sync/push` prompt library pushes.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handlePushSync(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const namespace = normalizeNamespace(body.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const mode = body.mode === 'replace' ? 'replace' : 'merge';
  const rawEntries = Array.isArray(body.entries) ? body.entries : null;
  if (!rawEntries) {
    return errorResponse('entries 必须是数组', 400, 'INVALID_ENTRIES');
  }

  const serverNow = new Date().toISOString();
  const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
  if (checked.error !== null) {
    return errorResponse(checked.error, 400, 'INVALID_ENTRY');
  }

  const result = await applyNormalizedPromptEntriesPush(
    env.DB,
    namespace,
    mode,
    checked.entries,
    serverNow,
  );

  return jsonResponse({
    ok: true,
    capabilities: WORKER_CAPABILITIES,
    namespace,
    mode,
    revision: result.revision,
    appliedCount: result.appliedCount,
    serverTime: serverNow,
  });
}

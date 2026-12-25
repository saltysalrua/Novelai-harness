import { ALL_SCOPES, DOCUMENT_SCOPES, PROTOCOL_VERSION } from './constants.js';
import {
  ensureSchema,
  executeBatches,
  mapRowToDocument,
  mapRowToEntry,
} from './db.js';
import {
  errorResponse,
  jsonResponse,
  normalizeNamespace,
  readJsonBody,
} from './http.js';

function parseV2PullRequest(body) {
  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return {
      error: errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE'),
    };
  }

  const rawScopes = Array.isArray(body?.scopes) ? body.scopes : [];
  const requestedScopes = [];
  const seen = new Set();
  for (const s of rawScopes) {
    const scope = typeof s === 'string' ? s.trim() : '';
    if (!ALL_SCOPES.has(scope)) {
      return {
        error: errorResponse(
          `不支持的同步作用域: ${String(s)}`,
          400,
          'INVALID_SCOPE',
        ),
      };
    }
    if (!seen.has(scope)) {
      seen.add(scope);
      requestedScopes.push(scope);
    }
  }

  const cursors =
    body?.cursors && typeof body.cursors === 'object' ? body.cursors : {};
  const fullSet = new Set(
    Array.isArray(body?.fullScopes)
      ? body.fullScopes.map((s) => String(s))
      : [],
  );

  return { error: null, namespace, requestedScopes, seen, cursors, fullSet };
}

async function fetchV2PullMeta(db, namespace, requestedScopes, seen) {
  const needPromptMeta = seen.has('prompt_library');
  const needDocMeta = requestedScopes.some((s) => DOCUMENT_SCOPES.has(s));

  const metaStmts = [];
  let promptMetaIdx = -1;
  let docMetaIdx = -1;
  if (needPromptMeta) {
    promptMetaIdx = metaStmts.length;
    metaStmts.push(
      db
        .prepare('SELECT revision FROM sync_meta WHERE namespace = ?')
        .bind(namespace),
    );
  }
  if (needDocMeta) {
    docMetaIdx = metaStmts.length;
    metaStmts.push(
      db
        .prepare(
          'SELECT scope, revision FROM sync_scope_meta WHERE namespace = ?',
        )
        .bind(namespace),
    );
  }

  const metaResults = metaStmts.length > 0 ? await db.batch(metaStmts) : [];
  const promptMetaRow =
    promptMetaIdx >= 0
      ? (metaResults[promptMetaIdx]?.results?.[0] ?? null)
      : null;
  const scopeMetaRows =
    docMetaIdx >= 0
      ? (metaResults[docMetaIdx] ?? { results: [] })
      : { results: [] };

  const docRevMap = new Map();
  for (const row of scopeMetaRows?.results || []) {
    docRevMap.set(row.scope, Number(row.revision ?? 0));
  }

  return { promptMetaRow, docRevMap };
}

function buildPullScopeStatement(db, namespace, scope, parsedCursor) {
  const hasCursor = parsedCursor !== null && parsedCursor >= 0;
  if (scope === 'prompt_library') {
    return hasCursor
      ? db
          .prepare(
            'SELECT * FROM sync_entries WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC',
          )
          .bind(namespace, parsedCursor)
      : db
          .prepare(
            'SELECT * FROM sync_entries WHERE namespace = ? ORDER BY revision ASC, id ASC',
          )
          .bind(namespace);
  }
  return hasCursor
    ? db
        .prepare(
          'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? AND revision > ? ORDER BY revision ASC, doc_key ASC',
        )
        .bind(namespace, scope, parsedCursor)
    : db
        .prepare(
          'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? ORDER BY revision ASC, doc_key ASC',
        )
        .bind(namespace, scope);
}

function planV2PullDataQueries(
  db,
  namespace,
  requestedScopes,
  cursors,
  fullSet,
  promptMetaRow,
  docRevMap,
) {
  const responseScopes = {};
  const dataStmts = [];
  const dataMeta = [];

  for (const scope of requestedScopes) {
    const isPromptLibrary = scope === 'prompt_library';
    const currentRev = isPromptLibrary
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
      responseScopes[scope] = isPromptLibrary
        ? { revision: currentRev, unchanged: true, entries: [] }
        : { revision: currentRev, unchanged: true, documents: [] };
      continue;
    }

    dataStmts.push(buildPullScopeStatement(db, namespace, scope, parsedCursor));
    dataMeta.push({ scope, currentRev, isPromptLibrary });
  }

  return { responseScopes, dataStmts, dataMeta };
}

function populateV2PullScopeData(responseScopes, dataMeta, dataResults) {
  for (let i = 0; i < dataMeta.length; i++) {
    const meta = dataMeta[i];
    const rows = dataResults[i]?.results || [];
    responseScopes[meta.scope] = meta.isPromptLibrary
      ? {
          revision: meta.currentRev,
          unchanged: false,
          entries: rows.map(mapRowToEntry),
        }
      : {
          revision: meta.currentRev,
          unchanged: false,
          documents: rows.map(mapRowToDocument),
        };
  }
}

export async function handleV2Pull(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const parsed = parseV2PullRequest(body);
  if (parsed.error) return parsed.error;

  const { namespace, requestedScopes, seen, cursors, fullSet } = parsed;
  await ensureSchema(env.DB);

  // 第一步：将最多 2 条轻量元数据查询合并进 1 次 D1 batch，零读跳过未变动模块
  const { promptMetaRow, docRevMap } = await fetchV2PullMeta(
    env.DB,
    namespace,
    requestedScopes,
    seen,
  );

  const { responseScopes, dataStmts, dataMeta } = planV2PullDataQueries(
    env.DB,
    namespace,
    requestedScopes,
    cursors,
    fullSet,
    promptMetaRow,
    docRevMap,
  );

  if (dataStmts.length > 0) {
    const dataResults = await executeBatches(env.DB, dataStmts);
    populateV2PullScopeData(responseScopes, dataMeta, dataResults);
  }

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    scopes: responseScopes,
    serverTime: new Date().toISOString(),
  });
}

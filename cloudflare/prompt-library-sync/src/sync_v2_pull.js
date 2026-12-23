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

export async function handleV2Pull(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  const rawScopes = Array.isArray(body?.scopes) ? body.scopes : [];
  const requestedScopes = [];
  const seen = new Set();
  for (const s of rawScopes) {
    const scope = typeof s === 'string' ? s.trim() : '';
    if (!ALL_SCOPES.has(scope)) {
      return errorResponse(
        `不支持的同步作用域: ${String(s)}`,
        400,
        'INVALID_SCOPE',
      );
    }
    if (!seen.has(scope)) {
      seen.add(scope);
      requestedScopes.push(scope);
    }
  }

  await ensureSchema(env.DB);

  const cursors =
    body?.cursors && typeof body.cursors === 'object' ? body.cursors : {};
  const fullSet = new Set(
    Array.isArray(body?.fullScopes)
      ? body.fullScopes.map((s) => String(s))
      : [],
  );

  // 第一步：将最多 2 条轻量元数据查询合并进 1 次 D1 batch，零读跳过未变动模块
  const needPromptMeta = seen.has('prompt_library');
  const needDocMeta = requestedScopes.some((s) => DOCUMENT_SCOPES.has(s));

  const metaStmts = [];
  let promptMetaIdx = -1;
  let docMetaIdx = -1;
  if (needPromptMeta) {
    promptMetaIdx = metaStmts.length;
    metaStmts.push(
      env.DB.prepare('SELECT revision FROM sync_meta WHERE namespace = ?').bind(
        namespace,
      ),
    );
  }
  if (needDocMeta) {
    docMetaIdx = metaStmts.length;
    metaStmts.push(
      env.DB.prepare(
        'SELECT scope, revision FROM sync_scope_meta WHERE namespace = ?',
      ).bind(namespace),
    );
  }

  const metaResults = metaStmts.length > 0 ? await env.DB.batch(metaStmts) : [];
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

  const responseScopes = {};
  const dataStmts = [];
  const dataMeta = [];

  for (const scope of requestedScopes) {
    const currentRev =
      scope === 'prompt_library'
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
      responseScopes[scope] =
        scope === 'prompt_library'
          ? { revision: currentRev, unchanged: true, entries: [] }
          : { revision: currentRev, unchanged: true, documents: [] };
      continue;
    }

    if (scope === 'prompt_library') {
      const stmt =
        parsedCursor !== null && parsedCursor >= 0
          ? env.DB.prepare(
              'SELECT * FROM sync_entries WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC',
            ).bind(namespace, parsedCursor)
          : env.DB.prepare(
              'SELECT * FROM sync_entries WHERE namespace = ? ORDER BY revision ASC, id ASC',
            ).bind(namespace);
      dataStmts.push(stmt);
      dataMeta.push({ scope, currentRev, isPromptLibrary: true });
    } else {
      const stmt =
        parsedCursor !== null && parsedCursor >= 0
          ? env.DB.prepare(
              'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? AND revision > ? ORDER BY revision ASC, doc_key ASC',
            ).bind(namespace, scope, parsedCursor)
          : env.DB.prepare(
              'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? ORDER BY revision ASC, doc_key ASC',
            ).bind(namespace, scope);
      dataStmts.push(stmt);
      dataMeta.push({ scope, currentRev, isPromptLibrary: false });
    }
  }

  if (dataStmts.length > 0) {
    const dataResults = await executeBatches(env.DB, dataStmts);
    for (let i = 0; i < dataMeta.length; i++) {
      const meta = dataMeta[i];
      const rows = dataResults[i]?.results || [];
      if (meta.isPromptLibrary) {
        responseScopes[meta.scope] = {
          revision: meta.currentRev,
          unchanged: false,
          entries: rows.map(mapRowToEntry),
        };
      } else {
        responseScopes[meta.scope] = {
          revision: meta.currentRev,
          unchanged: false,
          documents: rows.map(mapRowToDocument),
        };
      }
    }
  }

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    scopes: responseScopes,
    serverTime: new Date().toISOString(),
  });
}

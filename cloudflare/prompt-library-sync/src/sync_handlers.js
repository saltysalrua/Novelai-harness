import {
  ALL_SCOPES,
  DOCUMENT_SCOPES,
  PROTOCOL_VERSION,
  WORKER_CAPABILITIES,
  WORKER_VERSION,
} from './constants.js';
import {
  allocateNamespaceRevision,
  allocateScopeRevision,
  ensureSchema,
  executeBatches,
  fetchExistingDocumentTimestamps,
  fetchExistingTimestamps,
  mapRowToDocument,
  mapRowToEntry,
  prepareUpsertDocument,
  prepareUpsertEntry,
} from './db.js';
import {
  errorResponse,
  jsonResponse,
  normalizeNamespace,
  parseTimestampMs,
} from './http.js';
import {
  validateAndNormalizeDocuments,
  validateAndNormalizePromptEntries,
} from './sanitizers.js';

export async function handleHealth(url, env) {
  const namespace = normalizeNamespace(url.searchParams.get('namespace'));
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const [metaRow, entryStats, imageStats, scopeMetaRows, docStatsRows] =
    await Promise.all([
      env.DB.prepare(
        'SELECT revision, updated_at FROM sync_meta WHERE namespace = ?',
      )
        .bind(namespace)
        .first(),
      env.DB.prepare(
        `SELECT
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_entries
       WHERE namespace = ?`,
      )
        .bind(namespace)
        .first(),
      env.DB.prepare(
        `SELECT
         COUNT(*) AS image_count,
         COALESCE(SUM(size_bytes), 0) AS image_bytes
       FROM sync_images`,
      ).first(),
      env.DB.prepare(
        'SELECT scope, revision, updated_at FROM sync_scope_meta WHERE namespace = ?',
      )
        .bind(namespace)
        .all(),
      env.DB.prepare(
        `SELECT
         scope,
         SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS active_count,
         SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END) AS tombstone_count
       FROM sync_documents
       WHERE namespace = ?
       GROUP BY scope`,
      )
        .bind(namespace)
        .all(),
    ]);

  const promptRev = Number(metaRow?.revision ?? 0);
  const activeEntries = Number(entryStats?.active_count ?? 0);
  const tombstoneEntries = Number(entryStats?.tombstone_count ?? 0);
  const blobCount = Number(imageStats?.image_count ?? 0);
  const blobBytes = Number(imageStats?.image_bytes ?? 0);

  const scopeRevMap = new Map();
  for (const r of scopeMetaRows?.results || []) {
    scopeRevMap.set(r.scope, Number(r.revision ?? 0));
  }
  const docStatMap = new Map();
  for (const r of docStatsRows?.results || []) {
    docStatMap.set(r.scope, {
      activeCount: Number(r.active_count ?? 0),
      tombstoneCount: Number(r.tombstone_count ?? 0),
    });
  }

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
    namespace,
    revision: currentRev,
    unchanged: false,
    entries: (results || []).map(mapRowToEntry),
    serverTime: new Date().toISOString(),
  });
}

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
  const statements = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const { results: existingRows } = await db
      .prepare(
        'SELECT id FROM sync_entries WHERE namespace = ? AND deleted_at IS NULL',
      )
      .bind(namespace)
      .all();

    const incomingActiveIds = new Set(
      normalized.filter((e) => e.deletedAt === null).map((e) => e.id),
    );

    for (const row of existingRows || []) {
      if (!incomingActiveIds.has(row.id)) {
        statements.push(
          db
            .prepare(
              `UPDATE sync_entries
               SET deleted_at = ?, updated_at = ?, series = '', preview_hash = NULL, preview_ext = NULL,
                   characters_json = '[]', linked_ids_json = '[]', references_json = '[]', vibes_json = '[]', revision = ?
               WHERE namespace = ? AND id = ?`,
            )
            .bind(serverNow, serverNow, nextRevision, namespace, row.id),
        );
        appliedCount++;
      }
    }

    for (const e of normalized) {
      statements.push(prepareUpsertEntry(db, namespace, e, nextRevision));
      appliedCount++;
    }
  } else {
    const existingTs = await fetchExistingTimestamps(
      db,
      namespace,
      normalized.map((e) => e.id),
    );

    for (const e of normalized) {
      const incomingMs = parseTimestampMs(e.deletedAt || e.updatedAt) ?? 0;
      const existingMs = existingTs.get(e.id);
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      statements.push(prepareUpsertEntry(db, namespace, e, nextRevision));
      appliedCount++;
    }
  }

  await executeBatches(db, statements);
  return { revision: nextRevision, appliedCount };
}

async function applyPromptEntriesPush(
  db,
  namespace,
  mode,
  rawEntries,
  serverNow,
) {
  const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
  if (checked.error) {
    return { error: checked.error };
  }
  return applyNormalizedPromptEntriesPush(
    db,
    namespace,
    mode,
    checked.entries,
    serverNow,
  );
}

async function applyNormalizedDocumentsPush(
  db,
  namespace,
  scope,
  mode,
  normalized,
  serverNow,
) {
  const nextRevision = await allocateScopeRevision(
    db,
    namespace,
    scope,
    serverNow,
  );
  const statements = [];
  let appliedCount = 0;

  if (mode === 'replace') {
    const { results: existingRows } = await db
      .prepare(
        'SELECT doc_key FROM sync_documents WHERE namespace = ? AND scope = ? AND deleted_at IS NULL',
      )
      .bind(namespace, scope)
      .all();

    const incomingActiveKeys = new Set(
      normalized.filter((d) => d.deletedAt === null).map((d) => d.docKey),
    );

    for (const row of existingRows || []) {
      if (!incomingActiveKeys.has(row.doc_key)) {
        statements.push(
          db
            .prepare(
              `UPDATE sync_documents
               SET deleted_at = ?, updated_at = ?, payload_json = '{}', blob_hashes_json = '[]', revision = ?
               WHERE namespace = ? AND scope = ? AND doc_key = ?`,
            )
            .bind(
              serverNow,
              serverNow,
              nextRevision,
              namespace,
              scope,
              row.doc_key,
            ),
        );
        appliedCount++;
      }
    }

    for (const doc of normalized) {
      statements.push(
        prepareUpsertDocument(db, namespace, scope, doc, nextRevision),
      );
      appliedCount++;
    }
  } else {
    const existingTs = await fetchExistingDocumentTimestamps(
      db,
      namespace,
      scope,
      normalized.map((d) => d.docKey),
    );

    for (const doc of normalized) {
      const incomingMs = parseTimestampMs(doc.deletedAt || doc.updatedAt) ?? 0;
      const existingMs = existingTs.get(doc.docKey);
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      statements.push(
        prepareUpsertDocument(db, namespace, scope, doc, nextRevision),
      );
      appliedCount++;
    }
  }

  await executeBatches(db, statements);
  return { revision: nextRevision, appliedCount };
}

export async function handlePushSync(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  await ensureSchema(env.DB);

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const rawEntries = Array.isArray(body?.entries) ? body.entries : null;
  if (!rawEntries) {
    return errorResponse('entries 必须是数组', 400, 'INVALID_ENTRIES');
  }

  const serverNow = new Date().toISOString();
  const result = await applyPromptEntriesPush(
    env.DB,
    namespace,
    mode,
    rawEntries,
    serverNow,
  );
  if (result.error) {
    return errorResponse(result.error, 400, 'INVALID_ENTRY');
  }

  return jsonResponse({
    ok: true,
    namespace,
    mode,
    revision: result.revision,
    appliedCount: result.appliedCount,
    serverTime: serverNow,
  });
}

export async function handleV2Pull(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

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

  // 第一步：仅用最多 2 条轻量元数据查询获取全部作用域版本号，零读跳过未变动模块
  const needPromptMeta = seen.has('prompt_library');
  const needDocMeta = requestedScopes.some((s) => DOCUMENT_SCOPES.has(s));

  const [promptMetaRow, scopeMetaRows] = await Promise.all([
    needPromptMeta
      ? env.DB.prepare('SELECT revision FROM sync_meta WHERE namespace = ?')
          .bind(namespace)
          .first()
      : Promise.resolve(null),
    needDocMeta
      ? env.DB.prepare(
          'SELECT scope, revision FROM sync_scope_meta WHERE namespace = ?',
        )
          .bind(namespace)
          .all()
      : Promise.resolve({ results: [] }),
  ]);

  const docRevMap = new Map();
  for (const row of scopeMetaRows?.results || []) {
    docRevMap.set(row.scope, Number(row.revision ?? 0));
  }

  const responseScopes = {};
  const fetchTasks = [];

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
      fetchTasks.push(
        (async () => {
          const stmt =
            parsedCursor !== null && parsedCursor >= 0
              ? env.DB.prepare(
                  'SELECT * FROM sync_entries WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC',
                ).bind(namespace, parsedCursor)
              : env.DB.prepare(
                  'SELECT * FROM sync_entries WHERE namespace = ? ORDER BY revision ASC, id ASC',
                ).bind(namespace);
          const { results } = await stmt.all();
          responseScopes[scope] = {
            revision: currentRev,
            unchanged: false,
            entries: (results || []).map(mapRowToEntry),
          };
        })(),
      );
    } else {
      fetchTasks.push(
        (async () => {
          const stmt =
            parsedCursor !== null && parsedCursor >= 0
              ? env.DB.prepare(
                  'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? AND revision > ? ORDER BY revision ASC, doc_key ASC',
                ).bind(namespace, scope, parsedCursor)
              : env.DB.prepare(
                  'SELECT * FROM sync_documents WHERE namespace = ? AND scope = ? ORDER BY revision ASC, doc_key ASC',
                ).bind(namespace, scope);
          const { results } = await stmt.all();
          responseScopes[scope] = {
            revision: currentRev,
            unchanged: false,
            documents: (results || []).map(mapRowToDocument),
          };
        })(),
      );
    }
  }

  await Promise.all(fetchTasks);

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    scopes: responseScopes,
    serverTime: new Date().toISOString(),
  });
}

export async function handleV2Push(request, env) {
  let body;
  try {
    body = await request.json();
  } catch {
    return errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON');
  }

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const serverNow = new Date().toISOString();
  const scopeResults = {};

  let validatedPromptEntries = null;
  if (body?.prompt_library !== undefined && body?.prompt_library !== null) {
    const rawEntries = Array.isArray(body.prompt_library?.entries)
      ? body.prompt_library.entries
      : null;
    if (!rawEntries) {
      return errorResponse(
        'prompt_library.entries 必须是数组',
        400,
        'INVALID_ENTRIES',
      );
    }
    if (mode === 'replace' || rawEntries.length > 0) {
      const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
      if (checked.error) {
        return errorResponse(checked.error, 400, 'INVALID_ENTRY');
      }
      validatedPromptEntries = checked.entries;
    }
  }

  const rawDocumentsMap =
    body?.documents &&
    typeof body.documents === 'object' &&
    !Array.isArray(body.documents)
      ? body.documents
      : {};

  const validatedDocScopes = [];
  for (const [scope, rawDocs] of Object.entries(rawDocumentsMap)) {
    if (!DOCUMENT_SCOPES.has(scope)) {
      return errorResponse(
        `不支持的文档作用域: ${scope}`,
        400,
        'INVALID_SCOPE',
      );
    }
    if (!Array.isArray(rawDocs)) {
      return errorResponse(
        `documents.${scope} 必须是数组`,
        400,
        'INVALID_DOCUMENTS',
      );
    }
    if (mode !== 'replace' && rawDocs.length === 0) {
      continue;
    }
    const checked = validateAndNormalizeDocuments(rawDocs, serverNow, scope);
    if (checked.error) {
      return errorResponse(checked.error, 400, 'INVALID_DOCUMENT');
    }
    validatedDocScopes.push({ scope, docs: checked.docs });
  }

  await ensureSchema(env.DB);

  const pushTasks = [];
  if (validatedPromptEntries !== null) {
    pushTasks.push(
      (async () => {
        scopeResults.prompt_library = await applyNormalizedPromptEntriesPush(
          env.DB,
          namespace,
          mode,
          validatedPromptEntries,
          serverNow,
        );
      })(),
    );
  }
  for (const { scope, docs } of validatedDocScopes) {
    pushTasks.push(
      (async () => {
        scopeResults[scope] = await applyNormalizedDocumentsPush(
          env.DB,
          namespace,
          scope,
          mode,
          docs,
          serverNow,
        );
      })(),
    );
  }

  await Promise.all(pushTasks);

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    mode,
    scopes: scopeResults,
    serverTime: serverNow,
  });
}

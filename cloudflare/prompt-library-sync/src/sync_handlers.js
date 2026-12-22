import {
  ALL_SCOPES,
  DOCUMENT_SCOPES,
  PROTOCOL_VERSION,
  SQL_IN_BATCH_SIZE,
  WORKER_CAPABILITIES,
  WORKER_VERSION,
} from './constants.js';
import {
  allocateNamespaceRevision,
  ensureSchema,
  executeBatches,
  fetchExistingTimestamps,
  mapRowToDocument,
  mapRowToEntry,
  parseTimestampMapFromBatchResults,
  prepareAllocateNamespaceRevision,
  prepareAllocateScopeRevision,
  prepareFetchExistingDocumentTimestampsStatements,
  prepareFetchExistingTimestampsStatements,
  prepareUpsertDocumentsMultiRow,
  prepareUpsertEntriesMultiRow,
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

function buildPromptEntryTombstoneStatements(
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

function buildDocumentTombstoneStatements(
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
  const byteSizes = [];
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

    const tombstoneIds = [];
    for (const row of existingRows || []) {
      if (!incomingActiveIds.has(row.id)) {
        tombstoneIds.push(row.id);
      }
    }
    const tombstones = buildPromptEntryTombstoneStatements(
      db,
      namespace,
      tombstoneIds,
      serverNow,
      nextRevision,
    );
    statements.push(...tombstones.statements);
    byteSizes.push(...tombstones.byteSizes);
    appliedCount += tombstoneIds.length;

    const upserts = prepareUpsertEntriesMultiRow(
      db,
      namespace,
      normalized,
      nextRevision,
    );
    statements.push(...upserts.statements);
    byteSizes.push(...upserts.byteSizes);
    appliedCount += normalized.length;
  } else {
    const existingTs = await fetchExistingTimestamps(
      db,
      namespace,
      normalized.map((e) => e.id),
    );

    const winningEntries = [];
    for (const e of normalized) {
      const incomingMs = parseTimestampMs(e.deletedAt || e.updatedAt) ?? 0;
      const existingMs = existingTs.get(e.id);
      if (existingMs !== undefined && incomingMs < existingMs) {
        continue;
      }
      winningEntries.push(e);
    }
    const upserts = prepareUpsertEntriesMultiRow(
      db,
      namespace,
      winningEntries,
      nextRevision,
    );
    statements.push(...upserts.statements);
    byteSizes.push(...upserts.byteSizes);
    appliedCount += winningEntries.length;
  }

  await executeBatches(db, statements, byteSizes);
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

  // 阶段 1：跨作用域合并分配 revision + 预读时间戳/现存键
  const stage1Statements = [];
  let promptPlan = null;
  if (validatedPromptEntries !== null) {
    const revIdx = stage1Statements.length;
    stage1Statements.push(
      prepareAllocateNamespaceRevision(env.DB, namespace, serverNow),
    );
    const readStart = stage1Statements.length;
    if (mode === 'replace') {
      stage1Statements.push(
        env.DB.prepare(
          'SELECT id FROM sync_entries WHERE namespace = ? AND deleted_at IS NULL',
        ).bind(namespace),
      );
    } else {
      stage1Statements.push(
        ...prepareFetchExistingTimestampsStatements(
          env.DB,
          namespace,
          validatedPromptEntries.map((e) => e.id),
        ),
      );
    }
    promptPlan = {
      entries: validatedPromptEntries,
      revIdx,
      readStart,
      readEnd: stage1Statements.length,
    };
  }

  const docPlans = [];
  for (const { scope, docs } of validatedDocScopes) {
    const revIdx = stage1Statements.length;
    stage1Statements.push(
      prepareAllocateScopeRevision(env.DB, namespace, scope, serverNow),
    );
    const readStart = stage1Statements.length;
    if (mode === 'replace') {
      stage1Statements.push(
        env.DB.prepare(
          'SELECT doc_key FROM sync_documents WHERE namespace = ? AND scope = ? AND deleted_at IS NULL',
        ).bind(namespace, scope),
      );
    } else {
      stage1Statements.push(
        ...prepareFetchExistingDocumentTimestampsStatements(
          env.DB,
          namespace,
          scope,
          docs.map((d) => d.docKey),
        ),
      );
    }
    docPlans.push({
      scope,
      docs,
      revIdx,
      readStart,
      readEnd: stage1Statements.length,
    });
  }

  const stage1Results =
    stage1Statements.length > 0
      ? await executeBatches(env.DB, stage1Statements)
      : [];

  // 阶段 2：内存中冲突裁决 + 跨作用域打包多行 upsert 与 tombstone 写入语句
  const writeStatements = [];
  const writeByteSizes = [];

  if (promptPlan !== null) {
    const nextRevision = Number(
      stage1Results[promptPlan.revIdx]?.results?.[0]?.revision ?? 1,
    );
    const readSlice = stage1Results.slice(
      promptPlan.readStart,
      promptPlan.readEnd,
    );
    let appliedCount = 0;

    if (mode === 'replace') {
      const existingRows = readSlice[0]?.results || [];
      const incomingActiveIds = new Set(
        promptPlan.entries.filter((e) => e.deletedAt === null).map((e) => e.id),
      );
      const tombstoneIds = [];
      for (const row of existingRows) {
        if (!incomingActiveIds.has(row.id)) {
          tombstoneIds.push(row.id);
        }
      }
      const tombstones = buildPromptEntryTombstoneStatements(
        env.DB,
        namespace,
        tombstoneIds,
        serverNow,
        nextRevision,
      );
      writeStatements.push(...tombstones.statements);
      writeByteSizes.push(...tombstones.byteSizes);
      appliedCount += tombstoneIds.length;

      const upserts = prepareUpsertEntriesMultiRow(
        env.DB,
        namespace,
        promptPlan.entries,
        nextRevision,
      );
      writeStatements.push(...upserts.statements);
      writeByteSizes.push(...upserts.byteSizes);
      appliedCount += promptPlan.entries.length;
    } else {
      const existingTs = parseTimestampMapFromBatchResults(readSlice, 'id');
      const winningEntries = [];
      for (const e of promptPlan.entries) {
        const incomingMs = parseTimestampMs(e.deletedAt || e.updatedAt) ?? 0;
        const existingMs = existingTs.get(e.id);
        if (existingMs !== undefined && incomingMs < existingMs) {
          continue;
        }
        winningEntries.push(e);
      }
      const upserts = prepareUpsertEntriesMultiRow(
        env.DB,
        namespace,
        winningEntries,
        nextRevision,
      );
      writeStatements.push(...upserts.statements);
      writeByteSizes.push(...upserts.byteSizes);
      appliedCount += winningEntries.length;
    }

    scopeResults.prompt_library = { revision: nextRevision, appliedCount };
  }

  for (const plan of docPlans) {
    const nextRevision = Number(
      stage1Results[plan.revIdx]?.results?.[0]?.revision ?? 1,
    );
    const readSlice = stage1Results.slice(plan.readStart, plan.readEnd);
    let appliedCount = 0;

    if (mode === 'replace') {
      const existingRows = readSlice[0]?.results || [];
      const incomingActiveKeys = new Set(
        plan.docs.filter((d) => d.deletedAt === null).map((d) => d.docKey),
      );
      const tombstoneKeys = [];
      for (const row of existingRows) {
        if (!incomingActiveKeys.has(row.doc_key)) {
          tombstoneKeys.push(row.doc_key);
        }
      }
      const tombstones = buildDocumentTombstoneStatements(
        env.DB,
        namespace,
        plan.scope,
        tombstoneKeys,
        serverNow,
        nextRevision,
      );
      writeStatements.push(...tombstones.statements);
      writeByteSizes.push(...tombstones.byteSizes);
      appliedCount += tombstoneKeys.length;

      const upserts = prepareUpsertDocumentsMultiRow(
        env.DB,
        namespace,
        plan.scope,
        plan.docs,
        nextRevision,
      );
      writeStatements.push(...upserts.statements);
      writeByteSizes.push(...upserts.byteSizes);
      appliedCount += plan.docs.length;
    } else {
      const existingTs = parseTimestampMapFromBatchResults(
        readSlice,
        'doc_key',
      );
      const winningDocs = [];
      for (const doc of plan.docs) {
        const incomingMs =
          parseTimestampMs(doc.deletedAt || doc.updatedAt) ?? 0;
        const existingMs = existingTs.get(doc.docKey);
        if (existingMs !== undefined && incomingMs < existingMs) {
          continue;
        }
        winningDocs.push(doc);
      }
      const upserts = prepareUpsertDocumentsMultiRow(
        env.DB,
        namespace,
        plan.scope,
        winningDocs,
        nextRevision,
      );
      writeStatements.push(...upserts.statements);
      writeByteSizes.push(...upserts.byteSizes);
      appliedCount += winningDocs.length;
    }

    scopeResults[plan.scope] = { revision: nextRevision, appliedCount };
  }

  // 阶段 3：跨作用域统一提交所有写入批次
  if (writeStatements.length > 0) {
    await executeBatches(env.DB, writeStatements, writeByteSizes);
  }

  return jsonResponse({
    ok: true,
    protocolVersion: PROTOCOL_VERSION,
    namespace,
    mode,
    scopes: scopeResults,
    serverTime: serverNow,
  });
}

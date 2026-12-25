import { DOCUMENT_SCOPES, PROTOCOL_VERSION } from './constants.js';
import {
  ensureSchema,
  executeBatches,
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
  readJsonBody,
} from './http.js';
import {
  validateAndNormalizeDocuments,
  validateAndNormalizePromptEntries,
} from './sanitizers.js';
import {
  buildDocumentTombstoneStatements,
  buildPromptEntryTombstoneStatements,
  buildPushWritePlan,
} from './sync_push_plan.js';

function validateV2PushPromptLibrary(body, mode, serverNow) {
  if (body?.prompt_library === undefined || body?.prompt_library === null) {
    return { error: null, validatedPromptEntries: null };
  }
  const rawEntries = Array.isArray(body.prompt_library?.entries)
    ? body.prompt_library.entries
    : null;
  if (!rawEntries) {
    return {
      error: errorResponse(
        'prompt_library.entries 必须是数组',
        400,
        'INVALID_ENTRIES',
      ),
    };
  }
  if (mode !== 'replace' && rawEntries.length === 0) {
    return { error: null, validatedPromptEntries: null };
  }
  const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
  if (checked.error) {
    return { error: errorResponse(checked.error, 400, 'INVALID_ENTRY') };
  }
  return { error: null, validatedPromptEntries: checked.entries };
}

function validateV2PushDocuments(body, mode, serverNow) {
  const rawDocumentsMap =
    body?.documents &&
    typeof body.documents === 'object' &&
    !Array.isArray(body.documents)
      ? body.documents
      : {};

  const validatedDocScopes = [];
  for (const [scope, rawDocs] of Object.entries(rawDocumentsMap)) {
    if (!DOCUMENT_SCOPES.has(scope)) {
      return {
        error: errorResponse(
          `不支持的文档作用域: ${scope}`,
          400,
          'INVALID_SCOPE',
        ),
      };
    }
    if (!Array.isArray(rawDocs)) {
      return {
        error: errorResponse(
          `documents.${scope} 必须是数组`,
          400,
          'INVALID_DOCUMENTS',
        ),
      };
    }
    if (mode !== 'replace' && rawDocs.length === 0) {
      continue;
    }
    const checked = validateAndNormalizeDocuments(rawDocs, serverNow, scope);
    if (checked.error) {
      return { error: errorResponse(checked.error, 400, 'INVALID_DOCUMENT') };
    }
    validatedDocScopes.push({ scope, docs: checked.docs });
  }

  return { error: null, validatedDocScopes };
}

function parseV2PushRequest(body, serverNow) {
  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return {
      error: errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE'),
    };
  }

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const promptCheck = validateV2PushPromptLibrary(body, mode, serverNow);
  if (promptCheck.error) return { error: promptCheck.error };

  const docsCheck = validateV2PushDocuments(body, mode, serverNow);
  if (docsCheck.error) return { error: docsCheck.error };

  return {
    error: null,
    namespace,
    mode,
    validatedPromptEntries: promptCheck.validatedPromptEntries,
    validatedDocScopes: docsCheck.validatedDocScopes,
  };
}

function appendPromptStage1Statements(
  stage1Statements,
  db,
  namespace,
  mode,
  serverNow,
  entries,
) {
  const revIdx = stage1Statements.length;
  stage1Statements.push(
    prepareAllocateNamespaceRevision(db, namespace, serverNow),
  );
  const readStart = stage1Statements.length;
  if (mode === 'replace') {
    stage1Statements.push(
      db
        .prepare(
          'SELECT id FROM sync_entries WHERE namespace = ? AND deleted_at IS NULL',
        )
        .bind(namespace),
    );
  } else {
    stage1Statements.push(
      ...prepareFetchExistingTimestampsStatements(
        db,
        namespace,
        entries.map((e) => e.id),
      ),
    );
  }
  return { entries, revIdx, readStart, readEnd: stage1Statements.length };
}

function appendDocumentStage1Statements(
  stage1Statements,
  db,
  namespace,
  scope,
  mode,
  serverNow,
  docs,
) {
  const revIdx = stage1Statements.length;
  stage1Statements.push(
    prepareAllocateScopeRevision(db, namespace, scope, serverNow),
  );
  const readStart = stage1Statements.length;
  if (mode === 'replace') {
    stage1Statements.push(
      db
        .prepare(
          'SELECT doc_key FROM sync_documents WHERE namespace = ? AND scope = ? AND deleted_at IS NULL',
        )
        .bind(namespace, scope),
    );
  } else {
    stage1Statements.push(
      ...prepareFetchExistingDocumentTimestampsStatements(
        db,
        namespace,
        scope,
        docs.map((d) => d.docKey),
      ),
    );
  }
  return { scope, docs, revIdx, readStart, readEnd: stage1Statements.length };
}

function buildV2PushStage1Plan(
  db,
  namespace,
  mode,
  serverNow,
  validatedPromptEntries,
  validatedDocScopes,
) {
  const stage1Statements = [];
  const promptPlan =
    validatedPromptEntries !== null
      ? appendPromptStage1Statements(
          stage1Statements,
          db,
          namespace,
          mode,
          serverNow,
          validatedPromptEntries,
        )
      : null;

  const docPlans = validatedDocScopes.map(({ scope, docs }) =>
    appendDocumentStage1Statements(
      stage1Statements,
      db,
      namespace,
      scope,
      mode,
      serverNow,
      docs,
    ),
  );

  return { stage1Statements, promptPlan, docPlans };
}

function buildPromptScopeWritePlan(
  db,
  namespace,
  mode,
  serverNow,
  promptPlan,
  stage1Results,
) {
  const nextRevision = Number(
    stage1Results[promptPlan.revIdx]?.results?.[0]?.revision ?? 1,
  );
  const readSlice = stage1Results.slice(
    promptPlan.readStart,
    promptPlan.readEnd,
  );
  const writePlan = buildPushWritePlan({
    mode,
    items: promptPlan.entries,
    getKey: (e) => e.id,
    existingRows: mode === 'replace' ? readSlice[0]?.results || [] : [],
    existingRowKey: 'id',
    existingTimestamps:
      mode === 'replace'
        ? null
        : parseTimestampMapFromBatchResults(readSlice, 'id'),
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
  return { nextRevision, writePlan };
}

function buildDocumentScopeWritePlan(
  db,
  namespace,
  mode,
  serverNow,
  plan,
  stage1Results,
) {
  const nextRevision = Number(
    stage1Results[plan.revIdx]?.results?.[0]?.revision ?? 1,
  );
  const readSlice = stage1Results.slice(plan.readStart, plan.readEnd);
  const writePlan = buildPushWritePlan({
    mode,
    items: plan.docs,
    getKey: (d) => d.docKey,
    existingRows: mode === 'replace' ? readSlice[0]?.results || [] : [],
    existingRowKey: 'doc_key',
    existingTimestamps:
      mode === 'replace'
        ? null
        : parseTimestampMapFromBatchResults(readSlice, 'doc_key'),
    buildTombstoneStatements: (tombstoneKeys) =>
      buildDocumentTombstoneStatements(
        db,
        namespace,
        plan.scope,
        tombstoneKeys,
        serverNow,
        nextRevision,
      ),
    buildUpsertStatements: (docs) =>
      prepareUpsertDocumentsMultiRow(
        db,
        namespace,
        plan.scope,
        docs,
        nextRevision,
      ),
  });
  return { nextRevision, writePlan };
}

function buildV2PushWriteBatch(
  db,
  namespace,
  mode,
  serverNow,
  promptPlan,
  docPlans,
  stage1Results,
) {
  const scopeResults = {};
  const writeStatements = [];
  const writeByteSizes = [];

  if (promptPlan !== null) {
    const { nextRevision, writePlan } = buildPromptScopeWritePlan(
      db,
      namespace,
      mode,
      serverNow,
      promptPlan,
      stage1Results,
    );
    writeStatements.push(...writePlan.statements);
    writeByteSizes.push(...writePlan.byteSizes);
    scopeResults.prompt_library = {
      revision: nextRevision,
      appliedCount: writePlan.appliedCount,
    };
  }

  for (const plan of docPlans) {
    const { nextRevision, writePlan } = buildDocumentScopeWritePlan(
      db,
      namespace,
      mode,
      serverNow,
      plan,
      stage1Results,
    );
    writeStatements.push(...writePlan.statements);
    writeByteSizes.push(...writePlan.byteSizes);
    scopeResults[plan.scope] = {
      revision: nextRevision,
      appliedCount: writePlan.appliedCount,
    };
  }

  return { scopeResults, writeStatements, writeByteSizes };
}

export async function handleV2Push(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const serverNow = new Date().toISOString();
  const parsed = parseV2PushRequest(body, serverNow);
  if (parsed.error) return parsed.error;

  const { namespace, mode, validatedPromptEntries, validatedDocScopes } =
    parsed;
  await ensureSchema(env.DB);

  // 阶段 1：跨作用域合并分配 revision + 预读时间戳/现存键
  const { stage1Statements, promptPlan, docPlans } = buildV2PushStage1Plan(
    env.DB,
    namespace,
    mode,
    serverNow,
    validatedPromptEntries,
    validatedDocScopes,
  );
  const stage1Results =
    stage1Statements.length > 0
      ? await executeBatches(env.DB, stage1Statements)
      : [];

  // 阶段 2：内存中冲突裁决 + 跨作用域打包多行 upsert 与 tombstone 写入语句
  const { scopeResults, writeStatements, writeByteSizes } =
    buildV2PushWriteBatch(
      env.DB,
      namespace,
      mode,
      serverNow,
      promptPlan,
      docPlans,
      stage1Results,
    );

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

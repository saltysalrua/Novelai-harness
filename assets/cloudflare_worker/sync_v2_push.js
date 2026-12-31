import {
  DOCUMENT_SCOPES,
  PROTOCOL_VERSION,
  WORKER_CAPABILITIES,
} from './constants.js';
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

/**
 * @typedef {import('./http.js').D1Database} D1Database
 * @typedef {import('./http.js').D1PreparedStatement} D1PreparedStatement
 * @typedef {import('./http.js').D1Result} D1Result
 * @typedef {import('./http.js').WorkerEnv} WorkerEnv
 * @typedef {import('./sanitizers.js').NormalizedPromptEntry} NormalizedPromptEntry
 * @typedef {import('./sanitizers.js').NormalizedSyncDocument} NormalizedSyncDocument
 * @typedef {import('./sync_push_plan.js').PushWritePlan} PushWritePlan
 */

/**
 * @typedef {Object} ValidatedDocScope
 * @property {string} scope
 * @property {NormalizedSyncDocument[]} docs
 */

/**
 * @typedef {Object} PromptStage1Plan
 * @property {NormalizedPromptEntry[]} entries
 * @property {number} revIdx
 * @property {number} readStart
 * @property {number} readEnd
 */

/**
 * @typedef {Object} DocStage1Plan
 * @property {string} scope
 * @property {NormalizedSyncDocument[]} docs
 * @property {number} revIdx
 * @property {number} readStart
 * @property {number} readEnd
 */

/**
 * Validates the optional `prompt_library` section of a v2 push payload.
 * @param {Record<string, unknown>} body
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @returns {{ error: Response } | { error: null, validatedPromptEntries: NormalizedPromptEntry[] | null }}
 */
function validateV2PushPromptLibrary(body, mode, serverNow) {
  if (body.prompt_library === undefined || body.prompt_library === null) {
    return { error: null, validatedPromptEntries: null };
  }
  const promptLibObj =
    typeof body.prompt_library === 'object' &&
    !Array.isArray(body.prompt_library)
      ? /** @type {Record<string, unknown>} */ (body.prompt_library)
      : null;
  const rawEntries = Array.isArray(promptLibObj?.entries)
    ? promptLibObj.entries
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
  if (checked.error !== null) {
    return { error: errorResponse(checked.error, 400, 'INVALID_ENTRY') };
  }
  return { error: null, validatedPromptEntries: checked.entries };
}

/**
 * Validates the optional `documents` map of a v2 push payload.
 * @param {Record<string, unknown>} body
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @returns {{ error: Response } | { error: null, validatedDocScopes: ValidatedDocScope[] }}
 */
function validateV2PushDocuments(body, mode, serverNow) {
  const rawDocumentsMap =
    body.documents &&
    typeof body.documents === 'object' &&
    !Array.isArray(body.documents)
      ? /** @type {Record<string, unknown>} */ (body.documents)
      : {};

  /** @type {ValidatedDocScope[]} */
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
    if (checked.error !== null) {
      return { error: errorResponse(checked.error, 400, 'INVALID_DOCUMENT') };
    }
    validatedDocScopes.push({ scope, docs: checked.docs });
  }

  return { error: null, validatedDocScopes };
}

/**
 * Parses and validates a `POST /api/v2/sync/push` request body.
 * @param {Record<string, unknown>} body
 * @param {string} serverNow
 * @returns {{ error: Response } | {
 *   error: null,
 *   namespace: string,
 *   mode: 'merge' | 'replace',
 *   validatedPromptEntries: NormalizedPromptEntry[] | null,
 *   validatedDocScopes: ValidatedDocScope[],
 * }}
 */
function parseV2PushRequest(body, serverNow) {
  const namespace = normalizeNamespace(body.namespace);
  if (!namespace) {
    return {
      error: errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE'),
    };
  }

  const mode = body.mode === 'replace' ? 'replace' : 'merge';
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

/**
 * Appends Stage-1 revision allocation and pre-read statements for `prompt_library`.
 * @param {D1PreparedStatement[]} stage1Statements
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {NormalizedPromptEntry[]} entries
 * @returns {PromptStage1Plan}
 */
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

/**
 * Appends Stage-1 revision allocation and pre-read statements for one document scope.
 * @param {D1PreparedStatement[]} stage1Statements
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {NormalizedSyncDocument[]} docs
 * @returns {DocStage1Plan}
 */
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

/**
 * Builds the combined Stage-1 D1 read and revision-allocation plan across all pushed scopes.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {NormalizedPromptEntry[] | null} validatedPromptEntries
 * @param {readonly ValidatedDocScope[]} validatedDocScopes
 * @returns {{ stage1Statements: D1PreparedStatement[], promptPlan: PromptStage1Plan | null, docPlans: DocStage1Plan[] }}
 */
function buildV2PushStage1Plan(
  db,
  namespace,
  mode,
  serverNow,
  validatedPromptEntries,
  validatedDocScopes,
) {
  /** @type {D1PreparedStatement[]} */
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

/**
 * Resolves conflicts and builds write statements for `prompt_library`.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {PromptStage1Plan} promptPlan
 * @param {readonly D1Result[]} stage1Results
 * @returns {{ nextRevision: number, writePlan: PushWritePlan }}
 */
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

/**
 * Resolves conflicts and builds write statements for one document scope.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {DocStage1Plan} plan
 * @param {readonly D1Result[]} stage1Results
 * @returns {{ nextRevision: number, writePlan: PushWritePlan }}
 */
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

/**
 * Combines write statements across all pushed scopes into a unified D1 batch plan.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {'merge' | 'replace'} mode
 * @param {string} serverNow
 * @param {PromptStage1Plan | null} promptPlan
 * @param {readonly DocStage1Plan[]} docPlans
 * @param {readonly D1Result[]} stage1Results
 * @returns {{
 *   scopeResults: Record<string, { revision: number, appliedCount: number }>,
 *   writeStatements: D1PreparedStatement[],
 *   writeByteSizes: number[],
 * }}
 */
function buildV2PushWriteBatch(
  db,
  namespace,
  mode,
  serverNow,
  promptPlan,
  docPlans,
  stage1Results,
) {
  /** @type {Record<string, { revision: number, appliedCount: number }>} */
  const scopeResults = {};
  /** @type {D1PreparedStatement[]} */
  const writeStatements = [];
  /** @type {number[]} */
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

/**
 * Handles `POST /api/v2/sync/push` multi-scope batched writes with timestamp conflict resolution.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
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
    capabilities: WORKER_CAPABILITIES,
    namespace,
    mode,
    scopes: scopeResults,
    serverTime: serverNow,
  });
}

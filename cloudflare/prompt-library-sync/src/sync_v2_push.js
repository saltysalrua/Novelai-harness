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

function validateV2PushPayload(body, mode, serverNow) {
  let validatedPromptEntries = null;
  if (body?.prompt_library !== undefined && body?.prompt_library !== null) {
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
    if (mode === 'replace' || rawEntries.length > 0) {
      const checked = validateAndNormalizePromptEntries(rawEntries, serverNow);
      if (checked.error) {
        return { error: errorResponse(checked.error, 400, 'INVALID_ENTRY') };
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

  return { error: null, validatedPromptEntries, validatedDocScopes };
}

export async function handleV2Push(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const namespace = normalizeNamespace(body?.namespace);
  if (!namespace) {
    return errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE');
  }

  const mode = body?.mode === 'replace' ? 'replace' : 'merge';
  const serverNow = new Date().toISOString();
  const validated = validateV2PushPayload(body, mode, serverNow);
  if (validated.error) return validated.error;

  const { validatedPromptEntries, validatedDocScopes } = validated;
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
  const scopeResults = {};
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
          env.DB,
          namespace,
          tombstoneIds,
          serverNow,
          nextRevision,
        ),
      buildUpsertStatements: (entries) =>
        prepareUpsertEntriesMultiRow(env.DB, namespace, entries, nextRevision),
    });
    writeStatements.push(...writePlan.statements);
    writeByteSizes.push(...writePlan.byteSizes);
    scopeResults.prompt_library = {
      revision: nextRevision,
      appliedCount: writePlan.appliedCount,
    };
  }

  for (const plan of docPlans) {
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
          env.DB,
          namespace,
          plan.scope,
          tombstoneKeys,
          serverNow,
          nextRevision,
        ),
      buildUpsertStatements: (docs) =>
        prepareUpsertDocumentsMultiRow(
          env.DB,
          namespace,
          plan.scope,
          docs,
          nextRevision,
        ),
    });
    writeStatements.push(...writePlan.statements);
    writeByteSizes.push(...writePlan.byteSizes);
    scopeResults[plan.scope] = {
      revision: nextRevision,
      appliedCount: writePlan.appliedCount,
    };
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

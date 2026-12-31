import {
  ALL_SCOPES,
  DEFAULT_PULL_PAGE_LIMIT,
  DOCUMENT_SCOPES,
  MAX_PULL_PAGE_LIMIT,
  MAX_PULL_RESPONSE_BYTES,
  PROTOCOL_VERSION,
  WORKER_CAPABILITIES,
} from './constants.js';
import {
  ensureSchema,
  executeBatches,
  serializeDocumentRowToJson,
  serializeEntryRowToJson,
} from './db.js';
import {
  errorResponse,
  normalizeNamespace,
  rawJsonResponse,
  readJsonBody,
} from './http.js';

/**
 * @typedef {import('./http.js').D1Database} D1Database
 * @typedef {import('./http.js').D1PreparedStatement} D1PreparedStatement
 * @typedef {import('./http.js').D1Result} D1Result
 * @typedef {import('./http.js').WorkerEnv} WorkerEnv
 */

/**
 * @typedef {Object} PullPageCursor
 * @property {number} revision
 * @property {string} key
 */

/**
 * @typedef {Object} ParsedV2PullRequest
 * @property {null} error
 * @property {string} namespace
 * @property {string[]} requestedScopes
 * @property {Set<string>} seen
 * @property {Record<string, unknown>} cursors
 * @property {Set<string>} fullSet
 * @property {boolean} isPaginated
 * @property {number | null} pageLimit
 * @property {Record<string, PullPageCursor>} pageCursors
 */

/**
 * @typedef {Object} PullScopeQueryMeta
 * @property {string} scope
 * @property {number} currentRev
 * @property {boolean} isPromptLibrary
 */

const ENTRY_PULL_SELECT =
  'SELECT *, json_valid(style_params_json) AS _style_params_valid, json_valid(tags_json) AS _tags_valid, json_valid(characters_json) AS _characters_valid, json_valid(linked_ids_json) AS _linked_ids_valid, json_valid(references_json) AS _references_valid, json_valid(vibes_json) AS _vibes_valid FROM sync_entries';

const DOC_PULL_SELECT =
  'SELECT *, json_valid(payload_json) AS _payload_valid, json_valid(blob_hashes_json) AS _blob_hashes_valid FROM sync_documents';

/**
 * Parses and validates optional `pageLimit` and `pageCursors` fields on a v2 pull request.
 * @param {Record<string, unknown>} body
 * @returns {{ error: Response } | { error: null, isPaginated: boolean, pageLimit: number | null, pageCursors: Record<string, PullPageCursor> }}
 */
function parsePaginationParams(body) {
  let pageLimit = null;
  if (body.pageLimit !== undefined && body.pageLimit !== null) {
    if (
      typeof body.pageLimit !== 'number' ||
      !Number.isInteger(body.pageLimit) ||
      body.pageLimit < 1
    ) {
      return {
        error: errorResponse(
          'pageLimit 必须是大于 0 的整数',
          400,
          'INVALID_PAGE_LIMIT',
        ),
      };
    }
    pageLimit = Math.min(body.pageLimit, MAX_PULL_PAGE_LIMIT);
  }

  /** @type {Record<string, PullPageCursor>} */
  const pageCursors = {};
  if (body.pageCursors !== undefined && body.pageCursors !== null) {
    if (
      typeof body.pageCursors !== 'object' ||
      Array.isArray(body.pageCursors)
    ) {
      return {
        error: errorResponse(
          'pageCursors 必须是对象',
          400,
          'INVALID_PAGE_CURSOR',
        ),
      };
    }
    for (const [scope, rawCursor] of Object.entries(
      /** @type {Record<string, unknown>} */ (body.pageCursors),
    )) {
      if (!ALL_SCOPES.has(scope)) {
        return {
          error: errorResponse(
            `pageCursors 包含不支持的同步作用域: ${scope}`,
            400,
            'INVALID_PAGE_CURSOR',
          ),
        };
      }
      if (
        !rawCursor ||
        typeof rawCursor !== 'object' ||
        Array.isArray(rawCursor)
      ) {
        return {
          error: errorResponse(
            `pageCursors.${scope} 必须是包含 revision 和 key 的对象`,
            400,
            'INVALID_PAGE_CURSOR',
          ),
        };
      }
      const cursorObj = /** @type {Record<string, unknown>} */ (rawCursor);
      if (
        typeof cursorObj.revision !== 'number' ||
        !Number.isInteger(cursorObj.revision) ||
        cursorObj.revision < 0 ||
        typeof cursorObj.key !== 'string' ||
        cursorObj.key.length === 0
      ) {
        return {
          error: errorResponse(
            `pageCursors.${scope} 格式无效`,
            400,
            'INVALID_PAGE_CURSOR',
          ),
        };
      }
      pageCursors[scope] = {
        revision: cursorObj.revision,
        key: cursorObj.key,
      };
    }
  }

  const hasPageCursors = Object.keys(pageCursors).length > 0;
  const isPaginated = pageLimit !== null || hasPageCursors;
  const effectivePageLimit = isPaginated
    ? (pageLimit ?? DEFAULT_PULL_PAGE_LIMIT)
    : null;

  return {
    error: null,
    isPaginated,
    pageLimit: effectivePageLimit,
    pageCursors,
  };
}

/**
 * Validates and normalizes a `POST /api/v2/sync/pull` request payload.
 * @param {Record<string, unknown>} body
 * @returns {{ error: Response } | ParsedV2PullRequest}
 */
function parseV2PullRequest(body) {
  const namespace = normalizeNamespace(body.namespace);
  if (!namespace) {
    return {
      error: errorResponse('namespace 格式无效', 400, 'INVALID_NAMESPACE'),
    };
  }

  const rawScopes = Array.isArray(body.scopes) ? body.scopes : [];
  /** @type {string[]} */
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
    body.cursors &&
    typeof body.cursors === 'object' &&
    !Array.isArray(body.cursors)
      ? /** @type {Record<string, unknown>} */ (body.cursors)
      : {};
  const fullSet = new Set(
    Array.isArray(body.fullScopes) ? body.fullScopes.map((s) => String(s)) : [],
  );

  const pagination = parsePaginationParams(body);
  if (pagination.error) {
    return { error: pagination.error };
  }

  return {
    error: null,
    namespace,
    requestedScopes,
    seen,
    cursors,
    fullSet,
    isPaginated: pagination.isPaginated,
    pageLimit: pagination.pageLimit,
    pageCursors: pagination.pageCursors,
  };
}

/**
 * Fetches lightweight revision metadata for requested scopes in a single D1 batch.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly string[]} requestedScopes
 * @param {ReadonlySet<string>} seen
 * @returns {Promise<{ promptMetaRow: Record<string, unknown> | null, docRevMap: Map<string, number> }>}
 */
async function fetchV2PullMeta(db, namespace, requestedScopes, seen) {
  const needPromptMeta = seen.has('prompt_library');
  const needDocMeta = requestedScopes.some((s) => DOCUMENT_SCOPES.has(s));

  /** @type {D1PreparedStatement[]} */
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

  /** @type {Map<string, number>} */
  const docRevMap = new Map();
  for (const row of scopeMetaRows?.results || []) {
    docRevMap.set(String(row.scope), Number(row.revision ?? 0));
  }

  return { promptMetaRow, docRevMap };
}

/**
 * Builds the D1 SELECT statement for one scope, applying keyset pagination and `LIMIT` when requested.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {string} scope
 * @param {number | null} parsedCursor
 * @param {PullPageCursor | null} pageCursor
 * @param {number | null} pageLimit
 * @returns {D1PreparedStatement}
 */
function buildPullScopeStatement(
  db,
  namespace,
  scope,
  parsedCursor,
  pageCursor,
  pageLimit,
) {
  const hasCursor = parsedCursor !== null && parsedCursor >= 0;
  const limitClause = pageLimit !== null ? ' LIMIT ?' : '';
  const fetchLimit = pageLimit !== null ? pageLimit + 1 : null;

  if (scope === 'prompt_library') {
    if (pageCursor !== null) {
      const sql = `${ENTRY_PULL_SELECT} WHERE namespace = ? AND revision >= ? AND (revision > ? OR (revision = ? AND id > ?)) ORDER BY revision ASC, id ASC${limitClause}`;
      return fetchLimit !== null
        ? db
            .prepare(sql)
            .bind(
              namespace,
              pageCursor.revision,
              pageCursor.revision,
              pageCursor.revision,
              pageCursor.key,
              fetchLimit,
            )
        : db
            .prepare(sql)
            .bind(
              namespace,
              pageCursor.revision,
              pageCursor.revision,
              pageCursor.revision,
              pageCursor.key,
            );
    }
    if (hasCursor) {
      const sql = `${ENTRY_PULL_SELECT} WHERE namespace = ? AND revision > ? ORDER BY revision ASC, id ASC${limitClause}`;
      return fetchLimit !== null
        ? db.prepare(sql).bind(namespace, parsedCursor, fetchLimit)
        : db.prepare(sql).bind(namespace, parsedCursor);
    }
    const sql = `${ENTRY_PULL_SELECT} WHERE namespace = ? ORDER BY revision ASC, id ASC${limitClause}`;
    return fetchLimit !== null
      ? db.prepare(sql).bind(namespace, fetchLimit)
      : db.prepare(sql).bind(namespace);
  }

  if (pageCursor !== null) {
    const sql = `${DOC_PULL_SELECT} WHERE namespace = ? AND scope = ? AND revision >= ? AND (revision > ? OR (revision = ? AND doc_key > ?)) ORDER BY revision ASC, doc_key ASC${limitClause}`;
    return fetchLimit !== null
      ? db
          .prepare(sql)
          .bind(
            namespace,
            scope,
            pageCursor.revision,
            pageCursor.revision,
            pageCursor.revision,
            pageCursor.key,
            fetchLimit,
          )
      : db
          .prepare(sql)
          .bind(
            namespace,
            scope,
            pageCursor.revision,
            pageCursor.revision,
            pageCursor.revision,
            pageCursor.key,
          );
  }
  if (hasCursor) {
    const sql = `${DOC_PULL_SELECT} WHERE namespace = ? AND scope = ? AND revision > ? ORDER BY revision ASC, doc_key ASC${limitClause}`;
    return fetchLimit !== null
      ? db.prepare(sql).bind(namespace, scope, parsedCursor, fetchLimit)
      : db.prepare(sql).bind(namespace, scope, parsedCursor);
  }
  const sql = `${DOC_PULL_SELECT} WHERE namespace = ? AND scope = ? ORDER BY revision ASC, doc_key ASC${limitClause}`;
  return fetchLimit !== null
    ? db.prepare(sql).bind(namespace, scope, fetchLimit)
    : db.prepare(sql).bind(namespace, scope);
}

/**
 * Plans unchanged scope short-circuits and D1 data queries for changed scopes.
 * @param {D1Database} db
 * @param {string} namespace
 * @param {readonly string[]} requestedScopes
 * @param {Record<string, unknown>} cursors
 * @param {ReadonlySet<string>} fullSet
 * @param {Record<string, unknown> | null} promptMetaRow
 * @param {ReadonlyMap<string, number>} docRevMap
 * @param {boolean} isPaginated
 * @param {number | null} pageLimit
 * @param {Record<string, PullPageCursor>} pageCursors
 * @returns {{ responseScopesJson: Record<string, string>, dataStmts: D1PreparedStatement[], dataMeta: PullScopeQueryMeta[] }}
 */
function planV2PullDataQueries(
  db,
  namespace,
  requestedScopes,
  cursors,
  fullSet,
  promptMetaRow,
  docRevMap,
  isPaginated,
  pageLimit,
  pageCursors,
) {
  /** @type {Record<string, string>} */
  const responseScopesJson = {};
  /** @type {D1PreparedStatement[]} */
  const dataStmts = [];
  /** @type {PullScopeQueryMeta[]} */
  const dataMeta = [];

  for (const scope of requestedScopes) {
    const isPromptLibrary = scope === 'prompt_library';
    const currentRev = isPromptLibrary
      ? Number(promptMetaRow?.revision ?? 0)
      : (docRevMap.get(scope) ?? 0);
    const forceFull = fullSet.has(scope);
    const pageCursor = pageCursors[scope] ?? null;
    const rawCursor = cursors[scope];
    const parsedCursor =
      !forceFull &&
      rawCursor !== null &&
      rawCursor !== undefined &&
      Number.isFinite(Number(rawCursor))
        ? Math.floor(Number(rawCursor))
        : null;

    if (
      pageCursor === null &&
      parsedCursor !== null &&
      parsedCursor >= 0 &&
      currentRev <= parsedCursor
    ) {
      const hasMoreField = isPaginated ? ',"hasMore":false' : '';
      responseScopesJson[scope] = isPromptLibrary
        ? `{"revision":${currentRev},"unchanged":true,"entries":[]${hasMoreField}}`
        : `{"revision":${currentRev},"unchanged":true,"documents":[]${hasMoreField}}`;
      continue;
    }

    dataStmts.push(
      buildPullScopeStatement(
        db,
        namespace,
        scope,
        parsedCursor,
        pageCursor,
        pageLimit,
      ),
    );
    dataMeta.push({ scope, currentRev, isPromptLibrary });
  }

  return { responseScopesJson, dataStmts, dataMeta };
}

const BASE_HAS_MORE_FALSE_FIELD = ',"hasMore":false';
const BASE_HAS_MORE_FALSE_BYTES = BASE_HAS_MORE_FALSE_FIELD.length;

/**
 * Computes the exact UTF-8 encoded byte length of a JS string without allocating a buffer.
 * @param {string} value
 * @returns {number}
 */
function utf8ByteLength(value) {
  let bytes = 0;
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code <= 0x7f) {
      bytes += 1;
    } else if (code <= 0x7ff) {
      bytes += 2;
    } else if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 < value.length) {
        const next = value.charCodeAt(i + 1);
        if (next >= 0xdc00 && next <= 0xdfff) {
          bytes += 4;
          i++;
          continue;
        }
      }
      bytes += 3;
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

/**
 * Formats the pagination suffix (`hasMore` and optional `nextPageCursor`) for one scope.
 * @param {PullScopeQueryMeta} meta
 * @param {boolean} hasMore
 * @param {Record<string, unknown> | null} lastIncludedRow
 * @param {PullPageCursor | null} incomingPageCursor
 * @returns {string}
 */
function buildPaginationFields(
  meta,
  hasMore,
  lastIncludedRow,
  incomingPageCursor,
) {
  if (!hasMore) return BASE_HAS_MORE_FALSE_FIELD;
  if (lastIncludedRow !== null) {
    const cursorKey = meta.isPromptLibrary
      ? String(lastIncludedRow.id ?? '')
      : String(lastIncludedRow.doc_key ?? '');
    const cursorRev = Number(lastIncludedRow.revision ?? 0);
    return `,"hasMore":true,"nextPageCursor":{"revision":${Number.isFinite(cursorRev) ? cursorRev : 0},"key":${JSON.stringify(cursorKey)}}`;
  }
  if (incomingPageCursor !== null) {
    return `,"hasMore":true,"nextPageCursor":{"revision":${incomingPageCursor.revision},"key":${JSON.stringify(incomingPageCursor.key)}}`;
  }
  return ',"hasMore":true';
}

/**
 * Assembles raw JSON fragments for each queried scope while enforcing row limits and exact UTF-8 byte budgets.
 * @param {Record<string, string>} responseScopesJson
 * @param {readonly PullScopeQueryMeta[]} dataMeta
 * @param {readonly D1Result[]} dataResults
 * @param {boolean} isPaginated
 * @param {number | null} pageLimit
 * @param {Record<string, PullPageCursor>} pageCursors
 * @param {number} initialResponseBytes
 * @returns {void}
 */
function populateV2PullScopeJson(
  responseScopesJson,
  dataMeta,
  dataResults,
  isPaginated,
  pageLimit,
  pageCursors,
  initialResponseBytes,
) {
  /** @type {number[]} */
  const reservedPaginationBytes = [];
  let responseBytes = initialResponseBytes;

  for (let i = 0; i < dataMeta.length; i++) {
    const meta = dataMeta[i];
    const itemsField = meta.isPromptLibrary ? 'entries' : 'documents';
    const scopePrefix = `${JSON.stringify(meta.scope)}:{"revision":${meta.currentRev},"unchanged":false,"${itemsField}":[`;
    const pageCursor = pageCursors[meta.scope] ?? null;
    const deferredPaginationBytes = isPaginated
      ? utf8ByteLength(buildPaginationFields(meta, true, null, pageCursor))
      : 0;
    const reservedPagination = isPaginated
      ? Math.max(BASE_HAS_MORE_FALSE_BYTES, deferredPaginationBytes)
      : 0;
    reservedPaginationBytes.push(reservedPagination);
    // Reserve wrapper bytes for every queried scope up front (prefix + ']' + pagination + '}')
    responseBytes += utf8ByteLength(scopePrefix) + 2 + reservedPagination;
  }

  let totalIncludedItems = 0;

  for (let i = 0; i < dataMeta.length; i++) {
    const meta = dataMeta[i];
    const rows = dataResults[i]?.results || [];
    const pageCursor = pageCursors[meta.scope] ?? null;
    const maxRows =
      isPaginated && pageLimit !== null
        ? Math.min(rows.length, pageLimit)
        : rows.length;
    let hasMore = isPaginated && pageLimit !== null && rows.length > pageLimit;

    /** @type {string[]} */
    const serializedItems = [];
    /** @type {Record<string, unknown> | null} */
    let lastIncludedRow = null;
    let scopeItemsBytes = 0;

    for (let j = 0; j < maxRows; j++) {
      const row = rows[j];
      const itemJson = meta.isPromptLibrary
        ? serializeEntryRowToJson(row)
        : serializeDocumentRowToJson(row);
      const itemBytes = utf8ByteLength(itemJson);
      const commaBytes = serializedItems.length > 0 ? 1 : 0;

      if (isPaginated) {
        const hasRemainingRows = j + 1 < rows.length;
        const projectedPaginationBytes = utf8ByteLength(
          buildPaginationFields(meta, hasRemainingRows, row, pageCursor),
        );
        const extraPaginationBytes = Math.max(
          0,
          projectedPaginationBytes - reservedPaginationBytes[i],
        );
        if (
          totalIncludedItems > 0 &&
          responseBytes +
            scopeItemsBytes +
            commaBytes +
            itemBytes +
            extraPaginationBytes >
            MAX_PULL_RESPONSE_BYTES
        ) {
          hasMore = true;
          break;
        }
      }

      serializedItems.push(itemJson);
      scopeItemsBytes += commaBytes + itemBytes;
      lastIncludedRow = row;
      totalIncludedItems++;
    }

    const paginationFields = isPaginated
      ? buildPaginationFields(meta, hasMore, lastIncludedRow, pageCursor)
      : '';
    const actualPaginationBytes = utf8ByteLength(paginationFields);
    responseBytes +=
      scopeItemsBytes + (actualPaginationBytes - reservedPaginationBytes[i]);

    const itemsField = meta.isPromptLibrary ? 'entries' : 'documents';
    responseScopesJson[meta.scope] =
      `{"revision":${meta.currentRev},"unchanged":false,"${itemsField}":[${serializedItems.join(',')}]${paginationFields}}`;
  }
}

/**
 * Handles `POST /api/v2/sync/pull` with lightweight metadata short-circuiting,
 * keyset pagination, byte-budget caps, and raw JSON response assembly.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleV2Pull(request, env) {
  const { body, error } = await readJsonBody(request);
  if (error) return error;

  const parsed = parseV2PullRequest(body);
  if (parsed.error) return parsed.error;

  const {
    namespace,
    requestedScopes,
    seen,
    cursors,
    fullSet,
    isPaginated,
    pageLimit,
    pageCursors,
  } = parsed;
  await ensureSchema(env.DB);

  // 第一步：将最多 2 条轻量元数据查询合并进 1 次 D1 batch，零读跳过未变动模块
  const { promptMetaRow, docRevMap } = await fetchV2PullMeta(
    env.DB,
    namespace,
    requestedScopes,
    seen,
  );

  const { responseScopesJson, dataStmts, dataMeta } = planV2PullDataQueries(
    env.DB,
    namespace,
    requestedScopes,
    cursors,
    fullSet,
    promptMetaRow,
    docRevMap,
    isPaginated,
    pageLimit,
    pageCursors,
  );

  const serverTime = new Date().toISOString();
  const envelopePrefix =
    `{"ok":true,"protocolVersion":${PROTOCOL_VERSION},"capabilities":${JSON.stringify(WORKER_CAPABILITIES)},"namespace":${JSON.stringify(namespace)}` +
    `,"scopes":{`;
  const envelopeSuffix = `},"serverTime":${JSON.stringify(serverTime)}}`;

  let baseResponseBytes =
    utf8ByteLength(envelopePrefix) +
    utf8ByteLength(envelopeSuffix) +
    Math.max(0, requestedScopes.length - 1);
  for (const scope of requestedScopes) {
    const existingScopeJson = responseScopesJson[scope];
    if (existingScopeJson !== undefined) {
      baseResponseBytes += utf8ByteLength(
        `${JSON.stringify(scope)}:${existingScopeJson}`,
      );
    }
  }

  if (dataStmts.length > 0) {
    const dataResults = await executeBatches(env.DB, dataStmts);
    populateV2PullScopeJson(
      responseScopesJson,
      dataMeta,
      dataResults,
      isPaginated,
      pageLimit,
      pageCursors,
      baseResponseBytes,
    );
  }

  /** @type {string[]} */
  const scopeEntries = [];
  for (const scope of requestedScopes) {
    const scopeJson = responseScopesJson[scope];
    if (scopeJson !== undefined) {
      scopeEntries.push(`${JSON.stringify(scope)}:${scopeJson}`);
    }
  }

  const responseJson = `${envelopePrefix}${scopeEntries.join(',')}${envelopeSuffix}`;

  return rawJsonResponse(responseJson, 200);
}

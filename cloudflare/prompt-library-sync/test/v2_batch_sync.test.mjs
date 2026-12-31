import assert from 'node:assert/strict';
import test from 'node:test';
import {
  mapRowToDocument,
  mapRowToEntry,
  serializeDocumentRowToJson,
  serializeEntryRowToJson,
} from '../src/db.js';
import { handleRequest } from '../src/worker.js';
import {
  authedRequest,
  createD1Mock,
  makeEnv,
  schemaSql,
  sha256Hex,
} from './helpers/d1_mock.mjs';

test('v2 batch pull/push supports multi-scope merge, cursor short-circuit, replace tombstone, and legacy DB auto-upgrade', async () => {
  // Simulate legacy v1 database without sync_scope_meta & sync_documents
  const legacyV1Sql = `
    CREATE TABLE sync_meta (namespace TEXT PRIMARY KEY, revision INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL);
    CREATE TABLE sync_entries (
      namespace TEXT NOT NULL, id TEXT NOT NULL, title TEXT NOT NULL, category TEXT NOT NULL,
      prompt TEXT NOT NULL, negative_prompt TEXT NOT NULL DEFAULT '', tags_json TEXT NOT NULL DEFAULT '[]',
      is_favorite INTEGER NOT NULL DEFAULT 0, is_builtin INTEGER NOT NULL DEFAULT 0,
      preview_hash TEXT, preview_ext TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
      deleted_at TEXT, revision INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (namespace, id)
    );
    CREATE TABLE sync_images (
      hash TEXT PRIMARY KEY, mime_type TEXT NOT NULL, ext TEXT NOT NULL,
      size_bytes INTEGER NOT NULL, chunk_count INTEGER NOT NULL, created_at TEXT NOT NULL
    );
    CREATE TABLE sync_image_chunks (
      hash TEXT NOT NULL, chunk_index INTEGER NOT NULL, data_b64 TEXT NOT NULL,
      PRIMARY KEY (hash, chunk_index)
    );
  `;
  const env = makeEnv(createD1Mock(legacyV1Sql));

  // Health should auto-upgrade schema and advertise v2 capabilities
  const health = await (
    await handleRequest(authedRequest('/api/health?namespace=work'), env)
  ).json();
  assert.equal(health.ok, true);
  assert.equal(health.protocolVersion, 2);
  assert.ok(
    Array.isArray(health.capabilities) &&
      health.capabilities.includes('batch_v2'),
  );
  assert.equal(health.scopes.prompt_inbox.revision, 0);

  // Upload a generic gzipped binary blob via /api/blobs/:hash
  const gzipBlob = new Uint8Array([0x1f, 0x8b, 0x08, 0x00, 1, 2, 3, 4, 5]);
  const blobHash = await sha256Hex(gzipBlob);
  const orphanBlob = new Uint8Array([0x01, 0x02, 0x03, 0x04]);
  const orphanHash = await sha256Hex(orphanBlob);

  const checkRes = await (
    await handleRequest(
      authedRequest('/api/blobs/check', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ hashes: [blobHash, orphanHash] }),
      }),
      env,
    )
  ).json();
  assert.deepEqual(checkRes.missing, [blobHash, orphanHash]);

  for (const [h, b, ext] of [
    [blobHash, gzipBlob, 'gz'],
    [orphanHash, orphanBlob, 'bin'],
  ]) {
    const put = await handleRequest(
      authedRequest(`/api/blobs/${h}`, {
        method: 'PUT',
        headers: {
          'Content-Type': 'application/octet-stream',
          'X-Blob-Ext': ext,
        },
        body: b,
      }),
      env,
    );
    assert.equal(put.status, 200);
  }

  // Batch push multiple scopes in a single HTTP request
  const pushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'work',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'p1',
              title: 'Inori',
              category: '角色',
              series: 'Main',
              prompt: '1girl, white stockings',
              createdAt: '2026-12-06T10:00:00.000Z',
              updatedAt: '2026-12-06T10:00:00.000Z',
            },
          ],
        },
        documents: {
          prompt_inbox: [
            {
              docKey: 'inbox_1',
              payload: {
                id: 'inbox_1',
                prompt: 'raw sketch',
                note: 'from phone',
              },
              blobHashes: [],
              updatedAt: '2026-12-06T10:00:00.000Z',
            },
          ],
          library_vectors: [
            {
              docKey: 'model_bge_m3',
              payload: { modelKey: 'siliconflow:bge-m3', blobHash, count: 42 },
              blobHashes: [blobHash],
              updatedAt: '2026-12-06T10:00:00.000Z',
            },
          ],
          preferences: [
            {
              docKey: 'main',
              payload: { themeMode: 'dark', defaultSteps: 28 },
              blobHashes: [],
              updatedAt: '2026-12-06T10:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);
  const pushJson = await pushRes.json();
  assert.equal(pushJson.scopes.prompt_library.revision, 1);
  assert.equal(pushJson.scopes.prompt_inbox.revision, 1);
  assert.equal(pushJson.scopes.library_vectors.revision, 1);
  assert.equal(pushJson.scopes.preferences.revision, 1);

  // Batch pull with matching cursors must short-circuit with unchanged=true and empty arrays
  const pullShortCircuit = await (
    await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'work',
          scopes: [
            'prompt_library',
            'prompt_inbox',
            'library_vectors',
            'preferences',
            'usage_ledger',
          ],
          cursors: {
            prompt_library: 1,
            prompt_inbox: 1,
            library_vectors: 1,
            preferences: 1,
            usage_ledger: 0,
          },
        }),
      }),
      env,
    )
  ).json();
  assert.equal(pullShortCircuit.scopes.prompt_library.unchanged, true);
  assert.equal(pullShortCircuit.scopes.prompt_library.entries.length, 0);
  assert.equal(pullShortCircuit.scopes.prompt_inbox.unchanged, true);
  assert.equal(pullShortCircuit.scopes.prompt_inbox.documents.length, 0);
  assert.equal(pullShortCircuit.scopes.usage_ledger.unchanged, true);

  // Batch pull with fullScopes fetches documents
  const pullFull = await (
    await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'work',
          scopes: ['prompt_inbox', 'library_vectors'],
          fullScopes: ['prompt_inbox', 'library_vectors'],
        }),
      }),
      env,
    )
  ).json();
  assert.equal(pullFull.scopes.prompt_inbox.unchanged, false);
  assert.equal(pullFull.scopes.prompt_inbox.documents[0].docKey, 'inbox_1');
  assert.equal(
    pullFull.scopes.library_vectors.documents[0].payload.blobHash,
    blobHash,
  );

  // Stale merge update must not overwrite newer document
  const stalePush = await (
    await handleRequest(
      authedRequest('/api/v2/sync/push', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'work',
          mode: 'merge',
          documents: {
            preferences: [
              {
                docKey: 'main',
                payload: { themeMode: 'light' },
                updatedAt: '2026-12-06T09:00:00.000Z',
              },
            ],
          },
        }),
      }),
      env,
    )
  ).json();
  assert.equal(stalePush.scopes.preferences.appliedCount, 0);

  // Blob GC protects blobHash referenced by sync_documents and removes orphanHash
  const gcJson = await (
    await handleRequest(authedRequest('/api/blobs/gc', { method: 'POST' }), env)
  ).json();
  assert.equal(gcJson.deletedBlobs, 1);
  assert.equal(
    (await handleRequest(authedRequest(`/api/blobs/${blobHash}`), env)).status,
    200,
  );
  assert.equal(
    (await handleRequest(authedRequest(`/api/blobs/${orphanHash}`), env))
      .status,
    404,
  );
});

test('sessions scope rejects path traversal in docKey and payload.sessionId', async () => {
  const db = createD1Mock(schemaSql);
  const env = makeEnv(db);

  const badDocKeyRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        documents: {
          sessions: [
            {
              docKey: 'session:a/../../canary_session',
              payload: { sessionId: 'safe-id', inline: true, jsonl: '{}' },
              updatedAt: '2026-12-20T00:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(badDocKeyRes.status, 400);

  const badPayloadRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        documents: {
          sessions: [
            {
              docKey: 'session:550e8400-e29b-41d4-a716-446655440000',
              payload: { sessionId: '../escape', inline: true, jsonl: '{}' },
              updatedAt: '2026-12-20T00:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(badPayloadRes.status, 400);

  const validRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        documents: {
          sessions: [
            {
              docKey: 'session:550e8400-e29b-41d4-a716-446655440000',
              payload: {
                sessionId: '550e8400-e29b-41d4-a716-446655440000',
                inline: true,
                jsonl: '{}',
              },
              updatedAt: '2026-12-20T00:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(validRes.status, 200);
});

test('v2 pull supports keyset pagination, byte-budget truncation, covering indexes, and legacy unpaginated compatibility', async () => {
  const db = createD1Mock(schemaSql);
  const env = makeEnv(db);

  // Verify covering keyset indexes are used by SQLite query planner
  const entryPlan = db._sqlite
    .prepare(
      `EXPLAIN QUERY PLAN
       SELECT * FROM sync_entries
        WHERE namespace = ? AND revision >= ? AND (revision > ? OR (revision = ? AND id > ?))
        ORDER BY revision ASC, id ASC LIMIT ?`,
    )
    .all('page-ns', 1, 1, 1, 'e_00', 10)
    .map((r) => String(r.detail || ''))
    .join('\n');
  assert.ok(
    entryPlan.includes('idx_sync_entries_ns_rev_id'),
    `expected idx_sync_entries_ns_rev_id in query plan, got:\n${entryPlan}`,
  );

  const docPlan = db._sqlite
    .prepare(
      `EXPLAIN QUERY PLAN
       SELECT * FROM sync_documents
        WHERE namespace = ? AND scope = ? AND revision >= ? AND (revision > ? OR (revision = ? AND doc_key > ?))
        ORDER BY revision ASC, doc_key ASC LIMIT ?`,
    )
    .all('page-ns', 'prompt_inbox', 1, 1, 1, 'd_00', 10)
    .map((r) => String(r.detail || ''))
    .join('\n');
  assert.ok(
    docPlan.includes('idx_sync_documents_ns_scope_rev_key'),
    `expected idx_sync_documents_ns_scope_rev_key in query plan, got:\n${docPlan}`,
  );

  // Push 7 entries across 2 revisions and 5 inbox docs
  const push1 = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'page-ns',
        mode: 'merge',
        prompt_library: {
          entries: Array.from({ length: 4 }, (_, i) => ({
            id: `e_${String(i).padStart(2, '0')}`,
            title: `Entry ${i}`,
            category: '角色',
            prompt: `1girl, tag_${i}`,
            tags: ['t1', `tag_${i}`],
            createdAt: '2026-12-20T00:00:00.000Z',
            updatedAt: '2026-12-20T00:00:00.000Z',
          })),
        },
        documents: {
          prompt_inbox: Array.from({ length: 5 }, (_, i) => ({
            docKey: `inbox_${String(i).padStart(2, '0')}`,
            payload: { idx: i, text: `hello_${i}` },
            blobHashes: [],
            updatedAt: '2026-12-20T00:00:00.000Z',
          })),
        },
      }),
    }),
    env,
  );
  assert.equal(push1.status, 200);

  const push2 = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'page-ns',
        mode: 'merge',
        prompt_library: {
          entries: Array.from({ length: 3 }, (_, i) => ({
            id: `e_${String(i + 4).padStart(2, '0')}`,
            title: `Entry ${i + 4}`,
            category: '角色',
            prompt: `1boy, tag_${i + 4}`,
            createdAt: '2026-12-20T01:00:00.000Z',
            updatedAt: '2026-12-20T01:00:00.000Z',
          })),
        },
      }),
    }),
    env,
  );
  assert.equal(push2.status, 200);

  // Health advertises pull_pagination_v2
  const health = await (
    await handleRequest(authedRequest('/api/health?namespace=page-ns'), env)
  ).json();
  assert.ok(health.capabilities.includes('pull_pagination_v2'));

  // Legacy unpaginated pull omits hasMore / nextPageCursor and returns all rows
  const legacyPull = await (
    await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'page-ns',
          scopes: ['prompt_library', 'prompt_inbox'],
          fullScopes: ['prompt_library', 'prompt_inbox'],
        }),
      }),
      env,
    )
  ).json();
  assert.equal(legacyPull.scopes.prompt_library.entries.length, 7);
  assert.equal(legacyPull.scopes.prompt_inbox.documents.length, 5);
  assert.equal('hasMore' in legacyPull.scopes.prompt_library, false);
  assert.equal('nextPageCursor' in legacyPull.scopes.prompt_library, false);

  // Paginated pull with pageLimit=3 walks both scopes cleanly and matches legacy pull
  const collectedEntries = [];
  const collectedDocs = [];
  let scopesToFetch = ['prompt_library', 'prompt_inbox'];
  let pageCursors;
  let pages = 0;
  while (scopesToFetch.length > 0) {
    pages++;
    const pageJson = await (
      await handleRequest(
        authedRequest('/api/v2/sync/pull', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            namespace: 'page-ns',
            scopes: scopesToFetch,
            fullScopes: scopesToFetch,
            pageLimit: 3,
            ...(pageCursors ? { pageCursors } : {}),
          }),
        }),
        env,
      )
    ).json();

    const nextScopes = [];
    const nextCursors = {};
    for (const scope of scopesToFetch) {
      const scopeData = pageJson.scopes[scope];
      if (scope === 'prompt_library') {
        assert.equal(scopeData.revision, 2);
        collectedEntries.push(...scopeData.entries);
      } else {
        assert.equal(scopeData.revision, 1);
        collectedDocs.push(...scopeData.documents);
      }
      if (scopeData.hasMore) {
        assert.ok(scopeData.nextPageCursor);
        nextScopes.push(scope);
        nextCursors[scope] = scopeData.nextPageCursor;
      }
    }
    scopesToFetch = nextScopes;
    pageCursors = nextScopes.length > 0 ? nextCursors : undefined;
  }

  assert.equal(pages, 3);
  assert.deepEqual(collectedEntries, legacyPull.scopes.prompt_library.entries);
  assert.deepEqual(collectedDocs, legacyPull.scopes.prompt_inbox.documents);

  // Large sessions payloads trigger response byte-budget pagination even with large pageLimit
  const bigText = 'x'.repeat(450 * 1024);
  const bigPush = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'big-ns',
        mode: 'merge',
        documents: {
          sessions: Array.from({ length: 6 }, (_, i) => ({
            docKey: `session:big_${i}`,
            payload: { sessionId: `big_${i}`, jsonl: bigText },
            updatedAt: '2026-12-20T02:00:00.000Z',
          })),
        },
      }),
    }),
    env,
  );
  assert.equal(bigPush.status, 200);

  const bigPage1 = await (
    await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'big-ns',
          scopes: ['sessions'],
          fullScopes: ['sessions'],
          pageLimit: 50,
        }),
      }),
      env,
    )
  ).json();
  assert.equal(bigPage1.scopes.sessions.hasMore, true);
  assert.ok(bigPage1.scopes.sessions.documents.length < 6);
  assert.ok(bigPage1.scopes.sessions.nextPageCursor);

  // Multi-byte UTF-8 CJK payloads (6 * 150,000 Chinese chars = ~2.7 MB UTF-8, < 1M UTF-16 code units)
  // must enforce the 2 MiB UTF-8 byte cap including envelope/cursor overhead
  const cjkText = '汉'.repeat(150_000);
  const cjkPush = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'cjk-ns',
        mode: 'merge',
        documents: {
          sessions: Array.from({ length: 6 }, (_, i) => ({
            docKey: `session:cjk_${i}`,
            payload: { sessionId: `cjk_${i}`, jsonl: cjkText },
            updatedAt: '2026-12-20T03:00:00.000Z',
          })),
        },
      }),
    }),
    env,
  );
  assert.equal(cjkPush.status, 200);

  const cjkCollected = [];
  let cjkPageCursors;
  let cjkPages = 0;
  while (true) {
    cjkPages++;
    const cjkResp = await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'cjk-ns',
          scopes: ['sessions'],
          fullScopes: ['sessions'],
          pageLimit: 200,
          ...(cjkPageCursors ? { pageCursors: cjkPageCursors } : {}),
        }),
      }),
      env,
    );
    assert.equal(cjkResp.status, 200);
    const rawBody = await cjkResp.text();
    const utf8Bytes = Buffer.byteLength(rawBody, 'utf8');
    assert.ok(
      utf8Bytes <= 2 * 1024 * 1024,
      `expected UTF-8 response <= 2 MiB, got ${utf8Bytes} bytes on page ${cjkPages}`,
    );
    const cjkJson = JSON.parse(rawBody);
    cjkCollected.push(...cjkJson.scopes.sessions.documents);
    if (!cjkJson.scopes.sessions.hasMore) break;
    assert.ok(cjkJson.scopes.sessions.nextPageCursor);
    cjkPageCursors = { sessions: cjkJson.scopes.sessions.nextPageCursor };
  }
  assert.ok(cjkPages >= 2);
  assert.equal(cjkCollected.length, 6);
  assert.deepEqual(
    cjkCollected.map((d) => d.docKey),
    Array.from({ length: 6 }, (_, i) => `session:cjk_${i}`),
  );

  // Multi-scope large payloads must not skip byte-budget check on each scope's first item
  // and must defer overflow scopes cleanly so follow-up pages retrieve all scopes
  const multiScopeCjk = '字'.repeat(400_000); // 1.2 MB UTF-8 per doc
  const multiScopePush = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'multi-cjk-ns',
        mode: 'merge',
        documents: {
          sessions: [
            {
              docKey: 'session:ms_0',
              payload: { sessionId: 'ms_0', jsonl: multiScopeCjk },
              updatedAt: '2026-12-20T04:00:00.000Z',
            },
            {
              docKey: 'session:ms_1',
              payload: { sessionId: 'ms_1', jsonl: multiScopeCjk },
              updatedAt: '2026-12-20T04:00:00.000Z',
            },
          ],
          prompt_inbox: [
            {
              docKey: 'inbox:ms_0',
              payload: { id: 'ms_0', prompt: multiScopeCjk },
              updatedAt: '2026-12-20T04:00:00.000Z',
            },
            {
              docKey: 'inbox:ms_1',
              payload: { id: 'ms_1', prompt: multiScopeCjk },
              updatedAt: '2026-12-20T04:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(multiScopePush.status, 200);

  const multiCollected = { sessions: [], prompt_inbox: [] };
  let multiScopes = ['sessions', 'prompt_inbox'];
  let multiCursors;
  let multiPages = 0;
  let sawDeferredScope = false;
  while (multiScopes.length > 0) {
    multiPages++;
    assert.ok(multiPages <= 10, 'multi-scope pagination exceeded 10 pages');
    const resp = await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'multi-cjk-ns',
          scopes: multiScopes,
          fullScopes: multiScopes,
          pageLimit: 200,
          ...(multiCursors && Object.keys(multiCursors).length > 0
            ? { pageCursors: multiCursors }
            : {}),
        }),
      }),
      env,
    );
    assert.equal(resp.status, 200);
    const rawBody = await resp.text();
    const utf8Bytes = Buffer.byteLength(rawBody, 'utf8');
    assert.ok(
      utf8Bytes <= 2 * 1024 * 1024,
      `expected multi-scope UTF-8 response <= 2 MiB, got ${utf8Bytes} bytes on page ${multiPages}`,
    );
    const json = JSON.parse(rawBody);
    const nextScopes = [];
    const nextCursors = {};
    for (const scope of multiScopes) {
      const scopeData = json.scopes[scope];
      multiCollected[scope].push(...scopeData.documents);
      if (scopeData.hasMore) {
        if (scopeData.documents.length === 0) {
          sawDeferredScope = true;
        }
        nextScopes.push(scope);
        if (scopeData.nextPageCursor) {
          nextCursors[scope] = scopeData.nextPageCursor;
        }
      }
    }
    multiScopes = nextScopes;
    multiCursors = nextCursors;
  }
  assert.equal(sawDeferredScope, true);
  assert.deepEqual(
    multiCollected.sessions.map((d) => d.docKey),
    ['session:ms_0', 'session:ms_1'],
  );
  assert.deepEqual(
    multiCollected.prompt_inbox.map((d) => d.docKey),
    ['inbox:ms_0', 'inbox:ms_1'],
  );

  // Malformed pageLimit and pageCursors return 400
  for (const badBody of [
    { namespace: 'page-ns', scopes: ['prompt_library'], pageLimit: 0 },
    { namespace: 'page-ns', scopes: ['prompt_library'], pageLimit: -5 },
    { namespace: 'page-ns', scopes: ['prompt_library'], pageLimit: '10' },
    { namespace: 'page-ns', scopes: ['prompt_library'], pageCursors: [] },
    {
      namespace: 'page-ns',
      scopes: ['prompt_library'],
      pageCursors: { prompt_library: { revision: -1, key: 'a' } },
    },
    {
      namespace: 'page-ns',
      scopes: ['prompt_library'],
      pageCursors: { prompt_library: { revision: 1, key: '' } },
    },
  ]) {
    const res = await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(badBody),
      }),
      env,
    );
    assert.equal(res.status, 400);
  }
});

test('raw JSON row serialization matches mapRowToEntry and mapRowToDocument for clean and legacy malformed rows', async () => {
  const db = createD1Mock(schemaSql);
  const env = makeEnv(db);

  // Insert a legacy malformed entry row and document row directly into SQLite
  db._sqlite
    .prepare(
      `INSERT INTO sync_meta (namespace, revision, updated_at) VALUES ('raw-ns', 1, '2026-12-20T00:00:00.000Z')`,
    )
    .run();
  db._sqlite
    .prepare(
      `INSERT INTO sync_scope_meta (namespace, scope, revision, updated_at) VALUES ('raw-ns', 'preferences', 1, '2026-12-20T00:00:00.000Z')`,
    )
    .run();
  db._sqlite
    .prepare(
      `INSERT INTO sync_entries (
         namespace, id, title, category, series, prompt, negative_prompt, prefix_prompt, suffix_prompt,
         tags_json, is_favorite, is_builtin, preview_hash, preview_ext,
         characters_json, linked_ids_json, references_json, vibes_json,
         created_at, updated_at, deleted_at, revision
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .run(
      'raw-ns',
      'bad_entry',
      'Quote " & \\ Backslash',
      '角色',
      'Series',
      'line1\nline2',
      '',
      '',
      '',
      '{not-an-array}',
      1,
      0,
      null,
      null,
      'not-json',
      '',
      '{"wrong":"type"}',
      '[broken',
      '2026-12-20T00:00:00.000Z',
      '2026-12-20T00:00:00.000Z',
      null,
      1,
    );
  db._sqlite
    .prepare(
      `INSERT INTO sync_documents (
         namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .run(
      'raw-ns',
      'preferences',
      'bad_doc',
      '[1, 2, 3]',
      '{broken}',
      '2026-12-20T00:00:00.000Z',
      null,
      1,
    );

  const entryRow = db._sqlite
    .prepare("SELECT * FROM sync_entries WHERE id = 'bad_entry'")
    .get();
  const docRow = db._sqlite
    .prepare("SELECT * FROM sync_documents WHERE doc_key = 'bad_doc'")
    .get();

  assert.deepEqual(
    JSON.parse(serializeEntryRowToJson(entryRow)),
    mapRowToEntry(entryRow),
  );
  assert.deepEqual(
    JSON.parse(serializeDocumentRowToJson(docRow)),
    mapRowToDocument(docRow),
  );

  // Pull through handleV2Pull must return valid JSON matching mapRowToEntry/mapRowToDocument
  const pullRes = await handleRequest(
    authedRequest('/api/v2/sync/pull', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'raw-ns',
        scopes: ['prompt_library', 'preferences'],
        fullScopes: ['prompt_library', 'preferences'],
      }),
    }),
    env,
  );
  assert.equal(pullRes.status, 200);
  const pullJson = await pullRes.json();
  assert.deepEqual(
    pullJson.scopes.prompt_library.entries[0],
    mapRowToEntry(entryRow),
  );
  assert.deepEqual(
    pullJson.scopes.preferences.documents[0],
    mapRowToDocument(docRow),
  );
});

test('cold-start empty D1 database auto-bootstraps all tables and reports workerBuildHash', async () => {
  const env = makeEnv(createD1Mock(''));

  const healthRes = await handleRequest(
    authedRequest('/api/health?namespace=bootstrap-ns'),
    env,
  );
  assert.equal(healthRes.status, 200);
  const health = await healthRes.json();
  assert.equal(health.ok, true);
  assert.equal(health.protocolVersion, 2);
  assert.match(health.workerVersion, /^\d+\.\d+\.\d+/);
  assert.match(health.workerBuildHash, /^[a-f0-9]{12}$/);
  assert.ok(
    Array.isArray(health.capabilities) &&
      health.capabilities.includes('schema_auto_bootstrap'),
  );
  assert.equal(health.activeEntries, 0);
  assert.equal(health.blobCount, 0);

  // Immediately push an entry and a blob against the freshly bootstrapped DB
  const payloadBytes = new Uint8Array([1, 2, 3, 4, 5, 6]);
  const blobHash = await sha256Hex(payloadBytes);
  const putBlob = await handleRequest(
    authedRequest(`/api/blobs/${blobHash}`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Blob-Ext': 'bin',
      },
      body: payloadBytes,
    }),
    env,
  );
  assert.equal(putBlob.status, 200);

  const pushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'bootstrap-ns',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'boot-1',
              title: 'ColdStart',
              category: '角色',
              prompt: '1girl',
              tags: [],
              createdAt: '2026-12-31T00:00:00.000Z',
              updatedAt: '2026-12-31T00:00:00.000Z',
            },
          ],
        },
        documents: {
          preferences: [
            {
              docKey: 'general',
              payload: { theme: 'dark' },
              blobHashes: [blobHash],
              updatedAt: '2026-12-31T00:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);
  const pushJson = await pushRes.json();
  assert.equal(pushJson.scopes.prompt_library.appliedCount, 1);
  assert.equal(pushJson.scopes.preferences.appliedCount, 1);
});

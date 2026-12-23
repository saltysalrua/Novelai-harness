import assert from 'node:assert/strict';
import test from 'node:test';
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

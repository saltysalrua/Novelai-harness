import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import worker, { handleRequest } from '../src/worker.js';

const schemaSql = fs.readFileSync(
  path.resolve(import.meta.dirname, '../schema.sql'),
  'utf8',
);

function createD1Mock(sql = schemaSql) {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec(sql);

  function returnsRows(querySql) {
    return (
      /^\s*(SELECT|PRAGMA|WITH)\b/i.test(querySql) ||
      /\bRETURNING\b/i.test(querySql)
    );
  }

  function execStatementSync(querySql, params) {
    const stmt = sqlite.prepare(querySql);
    if (returnsRows(querySql)) {
      const results = stmt.all(...params);
      return { success: true, results };
    }
    const info = stmt.run(...params);
    return { success: true, results: [], meta: info };
  }

  class BoundStmt {
    constructor(sql, params) {
      this.sql = sql;
      this.params = params;
    }

    async first() {
      const stmt = sqlite.prepare(this.sql);
      const row = stmt.get(...this.params);
      return row ?? null;
    }

    async all() {
      const stmt = sqlite.prepare(this.sql);
      const results = stmt.all(...this.params);
      return { results };
    }

    async run() {
      const stmt = sqlite.prepare(this.sql);
      const info = stmt.run(...this.params);
      return { success: true, meta: info };
    }
  }

  return {
    _sqlite: sqlite,
    prepare(sql) {
      return {
        bind(...params) {
          return new BoundStmt(sql, params);
        },
        first() {
          return new BoundStmt(sql, []).first();
        },
        all() {
          return new BoundStmt(sql, []).all();
        },
        run() {
          return new BoundStmt(sql, []).run();
        },
      };
    },
    async batch(statements) {
      if (!statements || statements.length === 0) return [];
      const results = [];
      sqlite.exec('BEGIN');
      try {
        for (const s of statements) {
          results.push(execStatementSync(s.sql, s.params));
        }
        sqlite.exec('COMMIT');
      } catch (err) {
        sqlite.exec('ROLLBACK');
        throw err;
      }
      return results;
    },
  };
}

async function sha256Hex(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

const TEST_TOKEN = 'unit-test-sync-token-value';

function makeEnv(db) {
  return {
    DB: db,
    SYNC_TOKEN: TEST_TOKEN,
  };
}

function authedRequest(urlPath, init = {}) {
  const headers = new Headers(init.headers || {});
  headers.set('Authorization', `Bearer ${TEST_TOKEN}`);
  return new Request(`https://sync.example.com${urlPath}`, {
    ...init,
    headers,
  });
}

test('rejects unauthenticated requests and missing server token', async () => {
  const db = createD1Mock();
  const resNoConfig = await handleRequest(
    new Request('https://sync.example.com/api/health'),
    { DB: db, SYNC_TOKEN: '' },
  );
  assert.equal(resNoConfig.status, 500);

  const resUnauth = await handleRequest(
    new Request('https://sync.example.com/api/health'),
    makeEnv(db),
  );
  assert.equal(resUnauth.status, 401);

  const resBadToken = await handleRequest(
    new Request('https://sync.example.com/api/health', {
      headers: { Authorization: 'Bearer wrong-token' },
    }),
    makeEnv(db),
  );
  assert.equal(resBadToken.status, 401);
});

test('health, push merge, timestamp guard, tombstone and replace mode', async () => {
  const env = makeEnv(createD1Mock());

  const health0 = await (
    await handleRequest(authedRequest('/api/health'), env)
  ).json();
  assert.equal(health0.ok, true);
  assert.equal(health0.activeEntries, 0);
  assert.equal(health0.revision, 0);

  // Push two entries
  const pushRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        entries: [
          {
            id: 'c1',
            title: 'Miku',
            category: '角色',
            prompt: '1girl, hatsune miku',
            negativePrompt: 'bad hands',
            tags: ['vocaloid'],
            isFavorite: true,
            isBuiltin: false,
            createdAt: '2026-11-18T10:00:00.000Z',
            updatedAt: '2026-11-18T10:00:00.000Z',
          },
          {
            id: 'c2',
            title: 'Watercolor',
            category: '风格',
            prompt: '',
            prefixPrompt: 'watercolor style',
            suffixPrompt: 'very aesthetic',
            negativePrompt: '3d, photorealistic',
            tags: [],
            createdAt: '2026-11-18T10:00:00.000Z',
            updatedAt: '2026-11-18T10:00:00.000Z',
          },
          {
            id: 'c3',
            title: 'Kimono',
            category: '服装',
            prompt: 'kimono',
            prefixPrompt: 'ignored prefix',
            suffixPrompt: 'ignored suffix',
            negativePrompt: 'ignored for non-char-or-style',
            tags: [],
            createdAt: '2026-11-18T10:00:00.000Z',
            updatedAt: '2026-11-18T10:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);
  const pushJson = await pushRes.json();
  assert.equal(pushJson.revision, 1);
  assert.equal(pushJson.appliedCount, 3);

  // Stale merge update must NOT overwrite newer server entry
  const staleRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        entries: [
          {
            id: 'c1',
            title: 'Old Miku',
            category: '角色',
            prompt: 'stale prompt',
            createdAt: '2026-11-18T09:00:00.000Z',
            updatedAt: '2026-11-18T09:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  const staleJson = await staleRes.json();
  assert.equal(staleJson.appliedCount, 0);

  const syncAfterStale = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  assert.equal(syncAfterStale.entries.find((e) => e.id === 'c1').title, 'Miku');
  const c2Synced = syncAfterStale.entries.find((e) => e.id === 'c2');
  assert.equal(c2Synced.prefixPrompt, 'watercolor style');
  assert.equal(c2Synced.suffixPrompt, 'very aesthetic');
  assert.equal(c2Synced.negativePrompt, '3d, photorealistic');
  const c3Synced = syncAfterStale.entries.find((e) => e.id === 'c3');
  assert.equal(c3Synced.prefixPrompt, '');
  assert.equal(c3Synced.suffixPrompt, '');
  assert.equal(c3Synced.negativePrompt, '');

  // Replace mode marks missing active entry as tombstone
  const replaceRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'replace',
        entries: [
          {
            id: 'c1',
            title: 'Miku Replaced',
            category: '角色',
            prompt: '1girl, hatsune miku, v5',
            createdAt: '2026-11-18T10:00:00.000Z',
            updatedAt: '2026-11-18T11:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(replaceRes.status, 200);

  const syncAfterReplace = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  const c1 = syncAfterReplace.entries.find((e) => e.id === 'c1');
  const c2 = syncAfterReplace.entries.find((e) => e.id === 'c2');
  assert.equal(c1.title, 'Miku Replaced');
  assert.equal(c1.deletedAt, null);
  assert.ok(c2.deletedAt);
});

test('chunked image upload, deduplication, download, and GC', async () => {
  const env = makeEnv(createD1Mock());

  // Build > 256 KiB synthetic PNG payload (triggers multi-chunk D1 storage!)
  const payload = new Uint8Array(300 * 1024);
  payload.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], 0);
  for (let i = 8; i < payload.length; i++) {
    payload[i] = i % 251;
  }
  const hash = await sha256Hex(payload);

  // Check missing
  const check1 = await (
    await handleRequest(
      authedRequest('/api/images/check', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ hashes: [hash] }),
      }),
      env,
    )
  ).json();
  assert.deepEqual(check1.missing, [hash]);
  assert.deepEqual(check1.existing, []);

  // Reject hash mismatch
  const mismatch = await handleRequest(
    authedRequest(`/api/images/${'0'.repeat(64)}`, {
      method: 'PUT',
      body: payload,
    }),
    env,
  );
  assert.equal(mismatch.status, 400);

  // Upload valid chunked image
  const putRes = await handleRequest(
    authedRequest(`/api/images/${hash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'image/png', 'X-Image-Ext': 'png' },
      body: payload,
    }),
    env,
  );
  assert.equal(putRes.status, 200);
  const putJson = await putRes.json();
  assert.equal(putJson.chunkCount, 2);
  assert.equal(putJson.deduplicated, false);

  // Deduplicated second upload
  const putDup = await (
    await handleRequest(
      authedRequest(`/api/images/${hash}`, {
        method: 'PUT',
        body: payload,
      }),
      env,
    )
  ).json();
  assert.equal(putDup.deduplicated, true);

  // Download and verify exact bytes
  const getRes = await handleRequest(authedRequest(`/api/images/${hash}`), env);
  assert.equal(getRes.status, 200);
  assert.equal(getRes.headers.get('Content-Type'), 'image/png');
  const downloaded = new Uint8Array(await getRes.arrayBuffer());
  assert.equal(downloaded.length, payload.length);
  assert.deepEqual(downloaded, payload);

  // GC deletes unreferenced image
  const gcRes = await (
    await handleRequest(
      authedRequest('/api/images/gc', { method: 'POST' }),
      env,
    )
  ).json();
  assert.equal(gcRes.deletedImages, 1);

  const afterGc = await handleRequest(
    authedRequest(`/api/images/${hash}`),
    env,
  );
  assert.equal(afterGc.status, 404);
});

test('auto-migrates legacy sync_entries table missing style affix columns', async () => {
  const legacySchema = schemaSql
    .replace(/\s*prefix_prompt TEXT NOT NULL DEFAULT '',?\n/, '\n')
    .replace(/\s*suffix_prompt TEXT NOT NULL DEFAULT '',?\n/, '\n');
  const env = makeEnv(createD1Mock(legacySchema));

  const pushRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        entries: [
          {
            id: 'legacy_style_1',
            title: 'Legacy Style',
            category: '风格',
            prompt: '',
            prefixPrompt: 'artist:legacy',
            suffixPrompt: 'best quality',
            negativePrompt: 'blurry',
            createdAt: '2026-11-18T10:00:00.000Z',
            updatedAt: '2026-11-18T10:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);

  const syncJson = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  assert.equal(syncJson.entries.length, 1);
  assert.equal(syncJson.entries[0].prefixPrompt, 'artist:legacy');
  assert.equal(syncJson.entries[0].suffixPrompt, 'best quality');
  assert.equal(syncJson.entries[0].negativePrompt, 'blurry');
});

test('syncs preciseReferences & vibeReferences (incl. reference-only entries), migrates legacy schema, and protects images in GC', async () => {
  const legacySchema = schemaSql
    .replace(/\s*references_json TEXT NOT NULL DEFAULT '\[\]',?\n/, '\n')
    .replace(/\s*vibes_json TEXT NOT NULL DEFAULT '\[\]',?\n/, '\n');
  const env = makeEnv(createD1Mock(legacySchema));

  const refBytes = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4,
  ]);
  const vibeBytes = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 5, 6, 7, 8,
  ]);
  const orphanBytes = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 9, 9, 9, 9,
  ]);
  const refHash = await sha256Hex(refBytes);
  const vibeHash = await sha256Hex(vibeBytes);
  const orphanHash = await sha256Hex(orphanBytes);

  for (const [h, b] of [
    [refHash, refBytes],
    [vibeHash, vibeBytes],
    [orphanHash, orphanBytes],
  ]) {
    const put = await handleRequest(
      authedRequest(`/api/images/${h}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'image/png', 'X-Image-Ext': 'png' },
        body: b,
      }),
      env,
    );
    assert.equal(put.status, 200);
  }

  // Push a reference-only entry (empty prompt!) carrying both Precise Ref & Vibe with cached encoding
  const pushRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        entries: [
          {
            id: 'ref_only_1',
            title: 'Inori Reference Sheet',
            category: '角色',
            prompt: '',
            preciseReferences: [
              {
                id: 'p1',
                imageHash: refHash,
                imageExt: 'png',
                fileName: 'inori_sheet.png',
                type: 'character',
                preferSameOutfit: true,
                strength: 1.5,
                fidelity: 1.0,
                informationExtracted: 1.0,
                enabled: true,
              },
            ],
            vibeReferences: [
              {
                id: 'v1',
                displayName: 'Soft Pastel Vibe',
                sourceType: 'naiv4vibe',
                rawImageHash: vibeHash,
                rawImageExt: 'png',
                encodingsByModel: {
                  'nai-diffusion-4-5-full': 'BASE64_ENC_VECTOR',
                },
                encodedInfoExtractedByModel: { 'nai-diffusion-4-5-full': 0.85 },
                strength: 0.7,
                informationExtracted: 0.85,
                enabled: true,
              },
            ],
            createdAt: '2026-11-25T10:00:00.000Z',
            updatedAt: '2026-11-25T10:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);

  const syncJson = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  assert.equal(syncJson.entries.length, 1);
  const synced = syncJson.entries[0];
  assert.equal(synced.preciseReferences.length, 1);
  assert.equal(synced.preciseReferences[0].imageHash, refHash);
  assert.equal(synced.preciseReferences[0].preferSameOutfit, true);
  assert.equal(synced.preciseReferences[0].strength, 1.5);
  assert.equal(synced.vibeReferences.length, 1);
  assert.equal(synced.vibeReferences[0].rawImageHash, vibeHash);
  assert.equal(
    synced.vibeReferences[0].encodingsByModel['nai-diffusion-4-5-full'],
    'BASE64_ENC_VECTOR',
  );

  // GC must delete ONLY orphanHash and keep refHash & vibeHash alive
  const gcJson = await (
    await handleRequest(
      authedRequest('/api/images/gc', { method: 'POST' }),
      env,
    )
  ).json();
  assert.equal(gcJson.deletedImages, 1);
  assert.equal(
    (await handleRequest(authedRequest(`/api/images/${refHash}`), env)).status,
    200,
  );
  assert.equal(
    (await handleRequest(authedRequest(`/api/images/${vibeHash}`), env)).status,
    200,
  );
  assert.equal(
    (await handleRequest(authedRequest(`/api/images/${orphanHash}`), env))
      .status,
    404,
  );
});

test('syncs characterPrompts, linkedEntryIds, and series and auto-migrates legacy D1 schema', async () => {
  // Legacy D1 schema without characters_json / linked_ids_json / series
  const legacySql = schemaSql
    .replace("  characters_json TEXT NOT NULL DEFAULT '[]',\n", '')
    .replace("  linked_ids_json TEXT NOT NULL DEFAULT '[]',\n", '')
    .replace("  series TEXT NOT NULL DEFAULT '',\n", '');
  const db = createD1Mock(legacySql);
  const env = makeEnv(db);

  const pushRes = await handleRequest(
    authedRequest('/api/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        entries: [
          {
            id: 'scene_char_link',
            title: '窗边联动构图',
            category: '构图',
            series: '祈酱系列',
            prompt: '2girls, sunlit window',
            characterPrompts: [
              {
                name: '祈酱',
                prompt: 'black hair, white stockings',
                negativePrompt: 'bad hands',
              },
            ],
            linkedEntryIds: ['char_inori', 'attire_maid'],
            createdAt: '2026-11-26T10:00:00.000Z',
            updatedAt: '2026-11-26T10:00:00.000Z',
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);

  const syncJson = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  assert.equal(syncJson.entries.length, 1);
  const synced = syncJson.entries[0];
  assert.equal(synced.series, '祈酱系列');
  assert.equal(synced.characterPrompts.length, 1);
  assert.equal(synced.characterPrompts[0].name, '祈酱');
  assert.equal(
    synced.characterPrompts[0].prompt,
    'black hair, white stockings',
  );
  assert.equal(synced.characterPrompts[0].negativePrompt, 'bad hands');
  assert.deepEqual(synced.linkedEntryIds, ['char_inori', 'attire_maid']);
});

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

test('enforces blob MIME allowlist and hardened download headers on write, read, and legacy D1 rows', async () => {
  const db = createD1Mock();
  const env = makeEnv(db);

  // 1. Inert HTML blob uploaded with Content-Type: text/html must be stored & served safely
  const htmlBody = new TextEncoder().encode(
    '<!doctype html><html><body><div data-canary="blob-mime-check">inert</div></body></html>',
  );
  const htmlHash = await sha256Hex(htmlBody);
  const htmlPutRes = await worker.fetch(
    authedRequest(`/api/blobs/${htmlHash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'text/html', 'X-Blob-Ext': 'html' },
      body: htmlBody,
    }),
    env,
  );
  assert.equal(htmlPutRes.status, 200);
  const htmlPutJson = await htmlPutRes.json();
  assert.equal(htmlPutJson.mimeType, 'application/octet-stream');

  const htmlGetRes = await worker.fetch(
    authedRequest(`/api/blobs/${htmlHash}`),
    env,
  );
  assert.equal(htmlGetRes.status, 200);
  assert.equal(
    htmlGetRes.headers.get('Content-Type'),
    'application/octet-stream',
  );
  assert.equal(htmlGetRes.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.ok(
    (htmlGetRes.headers.get('Content-Disposition') || '').includes(
      'attachment',
    ),
  );
  assert.equal(
    htmlGetRes.headers.get('Cache-Control'),
    'private, max-age=31536000, immutable',
  );
  assert.ok(
    !(htmlGetRes.headers.get('Cache-Control') || '').includes('public'),
  );

  // 2. Inert SVG blob uploaded with Content-Type: image/svg+xml must also fall back to octet-stream
  const svgBody = new TextEncoder().encode(
    '<svg xmlns="http://www.w3.org/2000/svg"></svg>',
  );
  const svgHash = await sha256Hex(svgBody);
  const svgPutRes = await worker.fetch(
    authedRequest(`/api/blobs/${svgHash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'image/svg+xml', 'X-Blob-Ext': 'svg' },
      body: svgBody,
    }),
    env,
  );
  assert.equal(svgPutRes.status, 200);
  assert.equal((await svgPutRes.json()).mimeType, 'application/octet-stream');

  const svgGetRes = await worker.fetch(
    authedRequest(`/api/blobs/${svgHash}`),
    env,
  );
  assert.equal(svgGetRes.status, 200);
  assert.equal(
    svgGetRes.headers.get('Content-Type'),
    'application/octet-stream',
  );
  assert.equal(svgGetRes.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.ok(
    (svgGetRes.headers.get('Content-Disposition') || '').includes('attachment'),
  );
  assert.equal(
    svgGetRes.headers.get('Cache-Control'),
    'private, max-age=31536000, immutable',
  );

  // 3. Legacy D1 row with unvalidated mime_type stored directly must still be sanitized on read
  const legacyBody = new TextEncoder().encode('<html>legacy</html>');
  const legacyHash = await sha256Hex(legacyBody);
  const legacyB64 = Buffer.from(legacyBody).toString('base64');
  db._sqlite
    .prepare(
      'INSERT INTO sync_images (hash, mime_type, ext, size_bytes, chunk_count, created_at) VALUES (?, ?, ?, ?, ?, ?)',
    )
    .run(
      legacyHash,
      'text/html',
      'html',
      legacyBody.length,
      1,
      '2026-12-01T00:00:00.000Z',
    );
  db._sqlite
    .prepare(
      'INSERT INTO sync_image_chunks (hash, chunk_index, data_b64) VALUES (?, ?, ?)',
    )
    .run(legacyHash, 0, legacyB64);

  const legacyGetRes = await worker.fetch(
    authedRequest(`/api/blobs/${legacyHash}`),
    env,
  );
  assert.equal(legacyGetRes.status, 200);
  assert.equal(
    legacyGetRes.headers.get('Content-Type'),
    'application/octet-stream',
  );
  assert.equal(legacyGetRes.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.ok(
    (legacyGetRes.headers.get('Content-Disposition') || '').includes(
      'attachment',
    ),
  );
  assert.equal(
    legacyGetRes.headers.get('Cache-Control'),
    'private, max-age=31536000, immutable',
  );

  // 4. Safe inline image keeps inline display with nosniff and private caching
  const pngBody = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4,
  ]);
  const pngHash = await sha256Hex(pngBody);
  await worker.fetch(
    authedRequest(`/api/blobs/${pngHash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'image/png', 'X-Blob-Ext': 'png' },
      body: pngBody,
    }),
    env,
  );
  const pngGetRes = await worker.fetch(
    authedRequest(`/api/blobs/${pngHash}`),
    env,
  );
  assert.equal(pngGetRes.status, 200);
  assert.equal(pngGetRes.headers.get('Content-Type'), 'image/png');
  assert.equal(pngGetRes.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.equal(pngGetRes.headers.get('Content-Disposition'), null);
  assert.equal(
    pngGetRes.headers.get('Cache-Control'),
    'private, max-age=31536000, immutable',
  );

  // 5. Allowed non-image types preserve MIME type while enforcing nosniff, attachment, and private caching
  const jsonBody = new TextEncoder().encode('{"ok":true}');
  const jsonHash = await sha256Hex(jsonBody);
  await worker.fetch(
    authedRequest(`/api/blobs/${jsonHash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json', 'X-Blob-Ext': 'json' },
      body: jsonBody,
    }),
    env,
  );
  const jsonGetRes = await worker.fetch(
    authedRequest(`/api/blobs/${jsonHash}`),
    env,
  );
  assert.equal(jsonGetRes.status, 200);
  assert.equal(jsonGetRes.headers.get('Content-Type'), 'application/json');
  assert.equal(jsonGetRes.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.ok(
    (jsonGetRes.headers.get('Content-Disposition') || '').includes(
      'attachment',
    ),
  );
  assert.equal(
    jsonGetRes.headers.get('Cache-Control'),
    'private, max-age=31536000, immutable',
  );
});

function createInstrumentedD1(baseDb) {
  const stats = {
    totalRoundTrips: 0,
    batchCalls: 0,
    batchSizes: [],
    singleCalls: 0,
    inFlight: 0,
    maxConcurrent: 0,
    reset() {
      this.totalRoundTrips = 0;
      this.batchCalls = 0;
      this.batchSizes = [];
      this.singleCalls = 0;
      this.inFlight = 0;
      this.maxConcurrent = 0;
    },
  };

  async function track(kind, fn) {
    stats.totalRoundTrips++;
    if (kind === 'batch') stats.batchCalls++;
    else stats.singleCalls++;
    stats.inFlight++;
    if (stats.inFlight > stats.maxConcurrent) {
      stats.maxConcurrent = stats.inFlight;
    }
    try {
      await new Promise((resolve) => setImmediate(resolve));
      return await fn();
    } finally {
      stats.inFlight--;
    }
  }

  function wrapBoundStmt(rawStmt) {
    return {
      _raw: rawStmt,
      first: () => track('single', () => rawStmt.first()),
      all: () => track('single', () => rawStmt.all()),
      run: () => track('single', () => rawStmt.run()),
    };
  }

  const db = {
    _sqlite: baseDb._sqlite,
    prepare(sql) {
      const prepared = baseDb.prepare(sql);
      return {
        bind(...params) {
          return wrapBoundStmt(prepared.bind(...params));
        },
        first: () => track('single', () => prepared.first()),
        all: () => track('single', () => prepared.all()),
        run: () => track('single', () => prepared.run()),
      };
    },
    batch(statements) {
      stats.batchSizes.push(statements.length);
      const rawStatements = statements.map((s) => (s && s._raw ? s._raw : s));
      return track('batch', () => baseDb.batch(rawStatements));
    },
  };

  return { db, stats };
}

test('batches D1 lookups, allocates revisions atomically, parallelizes v2 push scopes, and validates upfront', async () => {
  const baseDb = createD1Mock();
  const { db, stats } = createInstrumentedD1(baseDb);
  const env = makeEnv(db);

  // Warm up schema migration once so steady-state round-trips are measured cleanly
  const healthRes = await handleRequest(
    authedRequest('/api/health?namespace=perf'),
    env,
  );
  assert.equal(healthRes.status, 200);

  // 1. Upfront validation in /api/v2/sync/push must reject invalid scope/doc before mutating any scope
  const invalidPushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'perf',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'should_not_be_written',
              title: 'Valid Entry',
              category: '角色',
              prompt: '1girl',
              createdAt: '2026-12-10T00:00:00.000Z',
              updatedAt: '2026-12-10T00:00:00.000Z',
            },
          ],
        },
        documents: {
          preferences: [{ docKey: '', payload: { theme: 'dark' } }],
        },
      }),
    }),
    env,
  );
  assert.equal(invalidPushRes.status, 400);
  const afterInvalidHealth = await (
    await handleRequest(authedRequest('/api/health?namespace=perf'), env)
  ).json();
  assert.equal(afterInvalidHealth.revision, 0);
  assert.equal(afterInvalidHealth.activeEntries, 0);

  // 2. 4-scope push with 150 items per scope -> 5 critical-path round-trips (20 total / 4 parallel scopes)
  const makeEntries = (count, ts) =>
    Array.from({ length: count }, (_, i) => ({
      id: `entry_${i}`,
      title: `Entry ${i}`,
      category: '角色',
      prompt: `prompt_${i}`,
      createdAt: ts,
      updatedAt: ts,
    }));
  const makeDocs = (prefix, count, ts) =>
    Array.from({ length: count }, (_, i) => ({
      docKey: `${prefix}_${i}`,
      payload: { idx: i },
      blobHashes: [],
      updatedAt: ts,
    }));

  stats.reset();
  const push4Res = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'perf',
        mode: 'merge',
        prompt_library: {
          entries: makeEntries(150, '2026-12-10T01:00:00.000Z'),
        },
        documents: {
          prompt_inbox: makeDocs('inbox', 150, '2026-12-10T01:00:00.000Z'),
          sessions: makeDocs('sess', 150, '2026-12-10T01:00:00.000Z'),
          usage_ledger: makeDocs('usage', 150, '2026-12-10T01:00:00.000Z'),
        },
      }),
    }),
    env,
  );
  assert.equal(push4Res.status, 200);
  const push4Json = await push4Res.json();
  assert.equal(push4Json.scopes.prompt_library.revision, 1);
  assert.equal(push4Json.scopes.prompt_library.appliedCount, 150);
  assert.equal(push4Json.scopes.prompt_inbox.revision, 1);
  assert.equal(push4Json.scopes.prompt_inbox.appliedCount, 150);
  assert.equal(push4Json.scopes.sessions.revision, 1);
  assert.equal(push4Json.scopes.sessions.appliedCount, 150);
  assert.equal(push4Json.scopes.usage_ledger.revision, 1);
  assert.equal(push4Json.scopes.usage_ledger.appliedCount, 150);

  // Cross-scope batched pipeline:
  // Stage 1: 1 batch (4 revision allocations + 12 IN-50 timestamp lookups = 16 statements)
  // Stage 3: 2 multi-row upsert batches (38 entry statements + 39 doc statements = 77 statements -> 50 + 27)
  assert.equal(stats.totalRoundTrips, 3);
  assert.equal(stats.singleCalls, 0);
  assert.equal(stats.batchCalls, 3);

  // Second push verifies atomic revision increment (1 -> 2) on existing namespace & scopes
  const pushIncRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'perf',
        mode: 'merge',
        prompt_library: { entries: makeEntries(1, '2026-12-10T02:00:00.000Z') },
        documents: {
          prompt_inbox: makeDocs('inbox', 1, '2026-12-10T02:00:00.000Z'),
        },
      }),
    }),
    env,
  );
  assert.equal(pushIncRes.status, 200);
  const pushIncJson = await pushIncRes.json();
  assert.equal(pushIncJson.scopes.prompt_library.revision, 2);
  assert.equal(pushIncJson.scopes.prompt_inbox.revision, 2);

  // 3. 200-hash POST /api/blobs/check -> 1 db.batch() round-trip (and 0 for empty list)
  const blobPayload = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 7, 8, 9,
  ]);
  const existingBlobHash = await sha256Hex(blobPayload);
  await handleRequest(
    authedRequest(`/api/blobs/${existingBlobHash}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'image/png' },
      body: blobPayload,
    }),
    env,
  );

  const hashes200 = [
    existingBlobHash,
    ...Array.from({ length: 199 }, (_, i) => i.toString(16).padStart(64, '0')),
  ];
  stats.reset();
  const check200Res = await handleRequest(
    authedRequest('/api/blobs/check', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ hashes: hashes200 }),
    }),
    env,
  );
  assert.equal(check200Res.status, 200);
  const check200Json = await check200Res.json();
  assert.deepEqual(check200Json.existing, [existingBlobHash]);
  assert.equal(check200Json.missing.length, 199);
  assert.equal(stats.totalRoundTrips, 1);
  assert.equal(stats.batchCalls, 1);

  stats.reset();
  const checkEmptyRes = await handleRequest(
    authedRequest('/api/blobs/check', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ hashes: [] }),
    }),
    env,
  );
  assert.equal(checkEmptyRes.status, 200);
  assert.equal(stats.totalRoundTrips, 0);

  // 4. GET /api/blobs/:hash -> 1 db.batch() round-trip, preserving 404 NOT_FOUND and 500 CORRUPT_BLOB
  stats.reset();
  const getBlobRes = await handleRequest(
    authedRequest(`/api/blobs/${existingBlobHash}`),
    env,
  );
  assert.equal(getBlobRes.status, 200);
  assert.equal(stats.totalRoundTrips, 1);
  assert.equal(stats.batchCalls, 1);

  stats.reset();
  const missingBlobRes = await handleRequest(
    authedRequest(`/api/blobs/${'b'.repeat(64)}`),
    env,
  );
  assert.equal(missingBlobRes.status, 404);
  assert.equal((await missingBlobRes.json()).code, 'NOT_FOUND');
  assert.equal(stats.totalRoundTrips, 1);
  assert.equal(stats.batchCalls, 1);

  const corruptHash = 'c'.repeat(64);
  db._sqlite
    .prepare(
      'INSERT INTO sync_images (hash, mime_type, ext, size_bytes, chunk_count, created_at) VALUES (?, ?, ?, ?, ?, ?)',
    )
    .run(
      corruptHash,
      'application/octet-stream',
      'bin',
      16,
      2,
      '2026-12-10T00:00:00.000Z',
    );
  stats.reset();
  const corruptBlobRes = await handleRequest(
    authedRequest(`/api/blobs/${corruptHash}`),
    env,
  );
  assert.equal(corruptBlobRes.status, 500);
  assert.equal((await corruptBlobRes.json()).code, 'CORRUPT_BLOB');
  assert.equal(stats.totalRoundTrips, 1);
  assert.equal(stats.batchCalls, 1);
});

test('chunks read-side db.batch calls against D1_BATCH_STATEMENTS (50) for >2,500 IDs/hashes', async () => {
  const baseDb = createD1Mock();
  const { db, stats } = createInstrumentedD1(baseDb);
  const env = makeEnv(db);

  // Warm up schema migration once
  assert.equal(
    (await handleRequest(authedRequest('/api/health?namespace=large'), env))
      .status,
    200,
  );

  // 1. POST /api/blobs/check with 2,550 hashes -> 51 SELECT ... IN (...) statements chunked into [50, 1]
  const blobA = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 11, 22, 33,
  ]);
  const blobB = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 44, 55, 66,
  ]);
  const hashA = await sha256Hex(blobA);
  const hashB = await sha256Hex(blobB);
  for (const [h, b] of [
    [hashA, blobA],
    [hashB, blobB],
  ]) {
    const put = await handleRequest(
      authedRequest(`/api/blobs/${h}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'image/png' },
        body: b,
      }),
      env,
    );
    assert.equal(put.status, 200);
  }

  const hashes2550 = [
    hashA,
    ...Array.from({ length: 2548 }, (_, i) =>
      (i + 1).toString(16).padStart(64, '0'),
    ),
    hashB,
  ];
  stats.reset();
  const checkRes = await handleRequest(
    authedRequest('/api/blobs/check', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ hashes: hashes2550 }),
    }),
    env,
  );
  assert.equal(checkRes.status, 200);
  const checkJson = await checkRes.json();
  assert.deepEqual(checkJson.existing, [hashA, hashB]);
  assert.equal(checkJson.missing.length, 2548);
  assert.equal(stats.batchCalls, 2);
  assert.deepEqual(stats.batchSizes, [50, 1]);

  // 2. fetchExistingTimestamps & fetchExistingDocumentTimestamps with 2,550 items each
  // Seed item #2549 (which falls in the 51st SQL_IN_BATCH_SIZE chunk) with a newer timestamp
  const seedPush = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'large',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'entry_2549',
              title: 'Newer Entry',
              category: '角色',
              prompt: 'newer_prompt',
              createdAt: '2026-12-10T10:00:00.000Z',
              updatedAt: '2026-12-10T10:00:00.000Z',
            },
          ],
        },
        documents: {
          prompt_inbox: [
            {
              docKey: 'doc_2549',
              payload: { v: 'newer' },
              blobHashes: [],
              updatedAt: '2026-12-10T10:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(seedPush.status, 200);

  // Push 2,550 items with an older timestamp: item #2549 in the 51st read chunk must be skipped as stale
  const staleEntries = Array.from({ length: 2550 }, (_, i) => ({
    id: `entry_${i}`,
    title: `Entry ${i}`,
    category: '角色',
    prompt: `prompt_${i}`,
    createdAt: '2026-12-10T01:00:00.000Z',
    updatedAt: '2026-12-10T01:00:00.000Z',
  }));
  const staleDocs = Array.from({ length: 2550 }, (_, i) => ({
    docKey: `doc_${i}`,
    payload: { idx: i },
    blobHashes: [],
    updatedAt: '2026-12-10T01:00:00.000Z',
  }));

  stats.reset();
  const largePushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'large',
        mode: 'merge',
        prompt_library: { entries: staleEntries },
        documents: { prompt_inbox: staleDocs },
      }),
    }),
    env,
  );
  assert.equal(largePushRes.status, 200);
  const largePushJson = await largePushRes.json();
  assert.equal(largePushJson.scopes.prompt_library.appliedCount, 2549);
  assert.equal(largePushJson.scopes.prompt_inbox.appliedCount, 2549);
  assert.ok(
    stats.batchSizes.every((size) => size > 0 && size <= 50),
    `expected all db.batch calls to be <= 50 statements, got max ${Math.max(...stats.batchSizes)}`,
  );
});

test('batches cross-scope D1 round-trips for handleV2Push, handleV2Pull, and handleHealth', async () => {
  const baseDb = createD1Mock();
  const { db, stats } = createInstrumentedD1(baseDb);
  const env = makeEnv(db);

  // Warm up schema migration once
  assert.equal(
    (await handleRequest(authedRequest('/api/health?namespace=bench'), env))
      .status,
    200,
  );

  // 1. GET /api/health must execute in 1 D1 batch round-trip (down from 5)
  stats.reset();
  const healthRes = await handleRequest(
    authedRequest('/api/health?namespace=bench'),
    env,
  );
  assert.equal(healthRes.status, 200);
  const healthJson = await healthRes.json();
  assert.equal(healthJson.ok, true);
  assert.equal(
    stats.totalRoundTrips,
    1,
    `expected handleHealth to use 1 D1 round-trip, got ${stats.totalRoundTrips}`,
  );
  assert.equal(stats.batchCalls, 1);

  // 2. POST /api/v2/sync/push across 4 scopes × 150 items (merge mode) must use <= 8 D1 round-trips (expected 3)
  const makeEntries = (prefix, count, ts) =>
    Array.from({ length: count }, (_, i) => ({
      id: `${prefix}_${i}`,
      title: `Title ${i}`,
      category: '角色',
      prompt: `1girl, solo, tag_${i}`,
      createdAt: ts,
      updatedAt: ts,
    }));
  const makeDocs = (prefix, count, ts) =>
    Array.from({ length: count }, (_, i) => ({
      docKey: `${prefix}_${i}`,
      payload: { idx: i, note: `doc_${i}` },
      blobHashes: [],
      updatedAt: ts,
    }));

  stats.reset();
  const pushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'bench',
        mode: 'merge',
        prompt_library: {
          entries: makeEntries('e', 150, '2026-12-12T10:00:00.000Z'),
        },
        documents: {
          prompt_inbox: makeDocs('inbox', 150, '2026-12-12T10:00:00.000Z'),
          sessions: makeDocs('session:s', 150, '2026-12-12T10:00:00.000Z'),
          usage_ledger: makeDocs('usage', 150, '2026-12-12T10:00:00.000Z'),
        },
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);
  const pushJson = await pushRes.json();
  assert.equal(pushJson.scopes.prompt_library.appliedCount, 150);
  assert.equal(pushJson.scopes.prompt_inbox.appliedCount, 150);
  assert.equal(pushJson.scopes.sessions.appliedCount, 150);
  assert.equal(pushJson.scopes.usage_ledger.appliedCount, 150);
  assert.ok(
    stats.totalRoundTrips <= 8,
    `expected 4-scope 150-item v2 push to use <= 8 D1 round-trips, got ${stats.totalRoundTrips}`,
  );
  assert.ok(
    stats.batchSizes.every((size) => size > 0 && size <= 50),
    `expected all db.batch calls <= 50 statements`,
  );

  // 3. POST /api/v2/sync/pull across 4 changed scopes must use <= 2 D1 round-trips (1 meta batch + 1 data batch)
  stats.reset();
  const pullRes = await handleRequest(
    authedRequest('/api/v2/sync/pull', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'bench',
        scopes: ['prompt_library', 'prompt_inbox', 'sessions', 'usage_ledger'],
        cursors: {
          prompt_library: 0,
          prompt_inbox: 0,
          sessions: 0,
          usage_ledger: 0,
        },
      }),
    }),
    env,
  );
  assert.equal(pullRes.status, 200);
  const pullJson = await pullRes.json();
  assert.equal(pullJson.scopes.prompt_library.entries.length, 150);
  assert.equal(pullJson.scopes.prompt_inbox.documents.length, 150);
  assert.equal(pullJson.scopes.sessions.documents.length, 150);
  assert.equal(pullJson.scopes.usage_ledger.documents.length, 150);
  assert.equal(
    stats.totalRoundTrips,
    2,
    `expected handleV2Pull with changed scopes to use 2 D1 round-trips, got ${stats.totalRoundTrips}`,
  );

  // 4. POST /api/v2/sync/pull when all scopes are unchanged must use 1 D1 round-trip
  stats.reset();
  const pullUnchangedRes = await handleRequest(
    authedRequest('/api/v2/sync/pull', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'bench',
        scopes: ['prompt_library', 'prompt_inbox', 'sessions', 'usage_ledger'],
        cursors: {
          prompt_library: 1,
          prompt_inbox: 1,
          sessions: 1,
          usage_ledger: 1,
        },
      }),
    }),
    env,
  );
  assert.equal(pullUnchangedRes.status, 200);
  assert.equal(stats.totalRoundTrips, 1);

  // 5. POST /api/v2/sync/push in replace mode across multiple scopes tombstones removed items in batched round-trips
  stats.reset();
  const replaceRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'bench',
        mode: 'replace',
        prompt_library: {
          entries: makeEntries('e', 2, '2026-12-12T11:00:00.000Z'),
        },
        documents: {
          prompt_inbox: makeDocs('inbox', 2, '2026-12-12T11:00:00.000Z'),
        },
      }),
    }),
    env,
  );
  assert.equal(replaceRes.status, 200);
  const replaceJson = await replaceRes.json();
  assert.equal(replaceJson.scopes.prompt_library.appliedCount, 150);
  assert.equal(replaceJson.scopes.prompt_inbox.appliedCount, 150);
  assert.ok(
    stats.totalRoundTrips <= 4,
    `expected replace push to use <= 4 D1 round-trips, got ${stats.totalRoundTrips}`,
  );
});

test('multi-row upsert byte estimation uses UTF-8 bytes for Chinese payloads', async () => {
  const { prepareUpsertDocumentsMultiRow, prepareUpsertEntriesMultiRow } =
    await import('../src/db.js');
  const db = createD1Mock();

  // Each CJK char is 1 UTF-16 code unit but 3 UTF-8 bytes.
  // 100,000 CJK chars = 100,000 UTF-16 length (< 512 KiB / 2), but 300,000 UTF-8 bytes (> 512 KiB / 2).
  // Two such docs total 600,000 UTF-8 bytes (> 512 KiB MAX_DOC_PAYLOAD_BYTES), so they must split into 2 statements.
  const cjkPayload = JSON.stringify({ text: '中'.repeat(100_000) });
  const docs = [
    {
      docKey: 'doc-1',
      payloadJson: cjkPayload,
      blobHashesJson: '[]',
      updatedAt: '2026-12-12T10:00:00.000Z',
      deletedAt: null,
    },
    {
      docKey: 'doc-2',
      payloadJson: cjkPayload,
      blobHashesJson: '[]',
      updatedAt: '2026-12-12T10:00:00.000Z',
      deletedAt: null,
    },
  ];
  const docResult = prepareUpsertDocumentsMultiRow(
    db,
    'ns',
    'sessions',
    docs,
    1,
  );
  assert.equal(docResult.statements.length, 2);
  assert.ok(docResult.byteSizes[0] > 300_000);

  // Entry with CJK category/series/prompt exceeding MAX_DOC_PAYLOAD_BYTES across 2 rows
  const cjkField = '词'.repeat(50_000); // 150,000 UTF-8 bytes each
  const entries = [
    {
      id: 'e1',
      title: '标题',
      category: cjkField,
      series: cjkField,
      prompt: '',
      negativePrompt: '',
      prefixPrompt: '',
      suffixPrompt: '',
      tagsJson: '[]',
      isFavorite: 0,
      isBuiltin: 0,
      previewHash: 'a'.repeat(64),
      previewExt: '.webp',
      charactersJson: '[]',
      linkedIdsJson: '[]',
      referencesJson: '[]',
      vibesJson: '[]',
      createdAt: '2026-12-12T10:00:00.000Z',
      updatedAt: '2026-12-12T10:00:00.000Z',
      deletedAt: null,
    },
    {
      id: 'e2',
      title: '标题2',
      category: cjkField,
      series: cjkField,
      prompt: '',
      negativePrompt: '',
      prefixPrompt: '',
      suffixPrompt: '',
      tagsJson: '[]',
      isFavorite: 0,
      isBuiltin: 0,
      previewHash: 'b'.repeat(64),
      previewExt: '.webp',
      charactersJson: '[]',
      linkedIdsJson: '[]',
      referencesJson: '[]',
      vibesJson: '[]',
      createdAt: '2026-12-12T10:00:00.000Z',
      updatedAt: '2026-12-12T10:00:00.000Z',
      deletedAt: null,
    },
  ];
  const entryResult = prepareUpsertEntriesMultiRow(db, 'ns', entries, 1);
  assert.equal(entryResult.statements.length, 2);
  assert.ok(entryResult.byteSizes[0] > 300_000);
});

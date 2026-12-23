import assert from 'node:assert/strict';
import test from 'node:test';
import { D1_BATCH_MAX_BYTES } from '../src/constants.js';
import { handleRequest } from '../src/worker.js';
import {
  authedRequest,
  createD1Mock,
  createInstrumentedD1,
  makeEnv,
  sha256Hex,
} from './helpers/d1_mock.mjs';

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

test('splits multi-megabyte blob PUT writes across D1 batches within D1_BATCH_MAX_BYTES and commits sync_images last', async () => {
  const baseDb = createD1Mock();
  const { db, stats } = createInstrumentedD1(baseDb);
  const env = makeEnv(db);

  // 2.5 MiB payload -> 10 chunks of 256 KiB (~349.5 KiB Base64 each) + 1 sync_images metadata insert
  const payload = new Uint8Array(2560 * 1024);
  for (let i = 0; i < payload.length; i++) {
    payload[i] = (i * 31 + 17) & 0xff;
  }
  const hash = await sha256Hex(payload);

  stats.reset();
  const putRes = await handleRequest(
    authedRequest(`/api/blobs/${hash}`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Blob-Ext': 'bin',
      },
      body: payload,
    }),
    env,
  );
  assert.equal(putRes.status, 200);
  const putJson = await putRes.json();
  assert.equal(putJson.chunkCount, 10);
  assert.equal(putJson.sizeBytes, payload.length);

  // Must split across multiple db.batch calls, each strictly within D1_BATCH_MAX_BYTES (1 MiB)
  assert.ok(
    stats.batchCalls >= 5,
    `expected >= 5 db.batch calls for 2.5 MiB blob, got ${stats.batchCalls}`,
  );
  assert.ok(
    stats.batchParamBytes.every((bytes) => bytes <= D1_BATCH_MAX_BYTES),
    `expected every db.batch call <= ${D1_BATCH_MAX_BYTES} bytes, got ${stats.batchParamBytes.join(', ')}`,
  );

  // sync_images metadata insert must run as the very last statement of the final batch
  const flattenedSqls = stats.batchSqls.flat();
  assert.equal(flattenedSqls.length, 11);
  assert.ok(
    flattenedSqls
      .slice(0, -1)
      .every((sql) => sql.includes('INTO sync_image_chunks')),
  );
  assert.ok(flattenedSqls.at(-1).includes('INTO sync_images'));

  // GET /api/blobs/:hash must reconstruct exact bytes
  const getRes = await handleRequest(authedRequest(`/api/blobs/${hash}`), env);
  assert.equal(getRes.status, 200);
  const downloaded = new Uint8Array(await getRes.arrayBuffer());
  assert.deepEqual(downloaded, payload);
});

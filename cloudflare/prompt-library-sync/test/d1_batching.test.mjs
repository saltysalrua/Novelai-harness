import assert from 'node:assert/strict';
import test from 'node:test';
import { handleRequest } from '../src/worker.js';
import {
  authedRequest,
  createD1Mock,
  createInstrumentedD1,
  makeEnv,
  sha256Hex,
} from './helpers/d1_mock.mjs';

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

  // 2. prepareFetchExistingTimestampsStatements & prepareFetchExistingDocumentTimestampsStatements with 2,550 items each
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

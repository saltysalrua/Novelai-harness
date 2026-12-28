import assert from 'node:assert/strict';
import test from 'node:test';
import { MAX_BLOB_BYTES, ORPHAN_CHUNK_GRACE_MS } from '../src/constants.js';
import {
  base64ToBytes,
  base64ToBytesFallback,
  bytesToBase64,
  bytesToBase64Fallback,
} from '../src/http.js';
import worker, { handleRequest } from '../src/worker.js';
import {
  authedRequest,
  createD1Mock,
  makeEnv,
  schemaSql,
  sha256Hex,
} from './helpers/d1_mock.mjs';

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

test('GC respects orphan chunk grace period and reclaims expired or legacy orphan chunks', async () => {
  const db = createD1Mock();
  const env = makeEnv(db);

  const freshHash = 'a'.repeat(64);
  const expiredHash = 'b'.repeat(64);
  const legacyHash = 'c'.repeat(64);
  const nowIso = new Date().toISOString();
  const expiredIso = new Date(
    Date.now() - ORPHAN_CHUNK_GRACE_MS - 60_000,
  ).toISOString();

  const insertChunk = db._sqlite.prepare(
    'INSERT INTO sync_image_chunks (hash, chunk_index, data_b64, created_at) VALUES (?, ?, ?, ?)',
  );
  // In-flight upload within grace period
  insertChunk.run(freshHash, 0, 'AAAA', nowIso);
  insertChunk.run(freshHash, 1, 'BBBB', nowIso);
  // Interrupted upload past grace period
  insertChunk.run(expiredHash, 0, 'CCCC', expiredIso);
  insertChunk.run(expiredHash, 1, 'DDDD', expiredIso);
  // Legacy orphan chunk with empty created_at default
  insertChunk.run(legacyHash, 0, 'EEEE', '');

  const gcRes = await (
    await handleRequest(authedRequest('/api/blobs/gc', { method: 'POST' }), env)
  ).json();
  assert.equal(gcRes.ok, true);
  assert.equal(gcRes.deletedImages, 0);

  const countFor = (h) =>
    Number(
      db._sqlite
        .prepare('SELECT COUNT(*) AS cnt FROM sync_image_chunks WHERE hash = ?')
        .get(h).cnt,
    );
  assert.equal(countFor(freshHash), 2);
  assert.equal(countFor(expiredHash), 0);
  assert.equal(countFor(legacyHash), 0);
});

test('multi-batch blob PUT survives concurrent GC and rejects incomplete commit with 409 UPLOAD_INTERRUPTED', async () => {
  // 1. Concurrent GC right after Batch 1 must NOT corrupt an in-flight multi-MiB upload
  const baseDb1 = createD1Mock();
  let batchIndex1 = 0;
  const wrappedDb1 = {
    _sqlite: baseDb1._sqlite,
    prepare: (sql) => baseDb1.prepare(sql),
    async batch(statements) {
      const result = await baseDb1.batch(statements);
      batchIndex1++;
      if (batchIndex1 === 1) {
        const gcRes = await handleRequest(
          authedRequest('/api/blobs/gc', { method: 'POST' }),
          makeEnv(baseDb1),
        );
        assert.equal(gcRes.status, 200);
      }
      return result;
    },
  };
  const env1 = makeEnv(wrappedDb1);

  const payload = new Uint8Array(2560 * 1024); // 2.5 MiB -> 10 chunks across multiple batches
  for (let i = 0; i < payload.length; i++) {
    payload[i] = (i * 29 + 7) & 0xff;
  }
  const hash = await sha256Hex(payload);

  const putRes1 = await handleRequest(
    authedRequest(`/api/blobs/${hash}`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Blob-Ext': 'bin',
      },
      body: payload,
    }),
    env1,
  );
  assert.equal(putRes1.status, 200);
  assert.ok(batchIndex1 >= 2, 'expected multi-batch upload');

  const getRes1 = await handleRequest(
    authedRequest(`/api/blobs/${hash}`),
    makeEnv(baseDb1),
  );
  assert.equal(getRes1.status, 200);
  assert.deepEqual(new Uint8Array(await getRes1.arrayBuffer()), payload);

  // 2. If earlier chunks disappeared before the final batch (e.g. stalled > 15m then GC'd),
  //    handleBlobPut must NOT commit sync_images and must return retryable 409 UPLOAD_INTERRUPTED
  const baseDb2 = createD1Mock();
  let batchIndex2 = 0;
  const wrappedDb2 = {
    _sqlite: baseDb2._sqlite,
    prepare: (sql) => baseDb2.prepare(sql),
    async batch(statements) {
      const result = await baseDb2.batch(statements);
      batchIndex2++;
      if (batchIndex2 === 1) {
        baseDb2._sqlite
          .prepare('DELETE FROM sync_image_chunks WHERE hash = ?')
          .run(hash);
      }
      return result;
    },
  };
  const env2 = makeEnv(wrappedDb2);

  const putRes2 = await handleRequest(
    authedRequest(`/api/blobs/${hash}`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Blob-Ext': 'bin',
      },
      body: payload,
    }),
    env2,
  );
  assert.equal(putRes2.status, 409);
  assert.equal((await putRes2.json()).code, 'UPLOAD_INTERRUPTED');

  // Verify sync_images was NOT committed, check still reports missing, and GET returns 404 (not 500 CORRUPT_BLOB)
  const checkRes = await (
    await handleRequest(
      authedRequest('/api/blobs/check', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ hashes: [hash] }),
      }),
      makeEnv(baseDb2),
    )
  ).json();
  assert.deepEqual(checkRes.existing, []);
  assert.deepEqual(checkRes.missing, [hash]);

  const getRes2 = await handleRequest(
    authedRequest(`/api/blobs/${hash}`),
    makeEnv(baseDb2),
  );
  assert.equal(getRes2.status, 404);
});

test('ensureSchema auto-migrates legacy sync_image_chunks tables missing created_at and covering index', async () => {
  const legacySchemaSql = schemaSql
    .replace("  created_at TEXT NOT NULL DEFAULT '',\n", '')
    .replace(
      /\nCREATE INDEX IF NOT EXISTS idx_sync_image_chunks_created_at_hash\n\s+ON sync_image_chunks \(created_at, hash\);\n?/,
      '\n',
    );
  assert.ok(
    !legacySchemaSql.includes("created_at TEXT NOT NULL DEFAULT ''"),
    'expected legacy schema fixture without sync_image_chunks.created_at',
  );
  assert.ok(
    !legacySchemaSql.includes('idx_sync_image_chunks_created_at_hash'),
    'expected legacy schema fixture without idx_sync_image_chunks_created_at_hash',
  );
  const db = createD1Mock(legacySchemaSql);
  const env = makeEnv(db);

  const payload = new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8]);
  const hash = await sha256Hex(payload);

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

  const row = db._sqlite
    .prepare(
      'SELECT created_at FROM sync_image_chunks WHERE hash = ? AND chunk_index = 0',
    )
    .get(hash);
  assert.ok(typeof row?.created_at === 'string' && row.created_at.length > 0);

  const indexes = db._sqlite
    .prepare('PRAGMA index_list(sync_image_chunks)')
    .all();
  assert.ok(
    indexes.some((idx) => idx.name === 'idx_sync_image_chunks_created_at_hash'),
    'expected ensureSchema to create idx_sync_image_chunks_created_at_hash',
  );
});

test('GC orphan chunk DELETE uses covering index and filtered GC skips non-blob rows while keeping referenced blobs', async () => {
  const db = createD1Mock();
  const env = makeEnv(db);

  const planRows = db._sqlite
    .prepare(
      `EXPLAIN QUERY PLAN
       DELETE FROM sync_image_chunks
        WHERE created_at < ?
          AND NOT EXISTS (
            SELECT 1 FROM sync_images WHERE sync_images.hash = sync_image_chunks.hash
          )`,
    )
    .all('2026-01-01T00:00:00.000Z');
  const planText = planRows.map((r) => String(r.detail || '')).join('\n');
  assert.ok(
    planText.includes(
      'USING COVERING INDEX idx_sync_image_chunks_created_at_hash',
    ),
    `expected covering index in EXPLAIN QUERY PLAN, got:\n${planText}`,
  );

  // Upload 3 blobs: one referenced by an entry, one referenced by a document, one unreferenced
  const entryBlob = new Uint8Array([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 10, 20,
  ]);
  const docBlob = new TextEncoder().encode('{"doc":"blob"}');
  const orphanBlob = new TextEncoder().encode('orphan-blob');
  const entryHash = await sha256Hex(entryBlob);
  const docHash = await sha256Hex(docBlob);
  const orphanHash = await sha256Hex(orphanBlob);

  for (const [hash, body, contentType] of [
    [entryHash, entryBlob, 'image/png'],
    [docHash, docBlob, 'application/json'],
    [orphanHash, orphanBlob, 'application/octet-stream'],
  ]) {
    const res = await handleRequest(
      authedRequest(`/api/blobs/${hash}`, {
        method: 'PUT',
        headers: { 'Content-Type': contentType },
        body,
      }),
      env,
    );
    assert.equal(res.status, 200);
  }

  // Push both blob-bearing and non-blob entries/documents
  const pushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'gc-filter',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'entry_with_blob',
              title: 'With Preview',
              category: '角色',
              prompt: '1girl',
              previewHash: entryHash,
              previewExt: 'png',
              createdAt: '2026-12-10T00:00:00.000Z',
              updatedAt: '2026-12-10T00:00:00.000Z',
            },
            {
              id: 'entry_without_blob',
              title: 'No Blob',
              category: '角色',
              prompt: '1boy',
              createdAt: '2026-12-10T00:00:00.000Z',
              updatedAt: '2026-12-10T00:00:00.000Z',
            },
          ],
        },
        documents: {
          preferences: [
            {
              docKey: 'doc_with_blob',
              payload: { ok: true },
              blobHashes: [docHash],
              updatedAt: '2026-12-10T00:00:00.000Z',
            },
            {
              docKey: 'doc_without_blob',
              payload: { ok: true },
              blobHashes: [],
              updatedAt: '2026-12-10T00:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);

  // Also insert a legacy document row with empty blob_hashes_json
  db._sqlite
    .prepare(
      `INSERT INTO sync_documents (namespace, scope, doc_key, payload_json, blob_hashes_json, updated_at, deleted_at, revision)
       VALUES (?, ?, ?, ?, ?, ?, NULL, 1)`,
    )
    .run(
      'gc-filter',
      'preferences',
      'doc_empty_blob_json',
      '{}',
      '',
      '2026-12-10T00:00:00.000Z',
    );

  const gcRes = await (
    await handleRequest(authedRequest('/api/blobs/gc', { method: 'POST' }), env)
  ).json();
  assert.equal(gcRes.ok, true);
  assert.equal(gcRes.deletedBlobs, 1);

  assert.equal(
    (await handleRequest(authedRequest(`/api/blobs/${entryHash}`), env)).status,
    200,
  );
  assert.equal(
    (await handleRequest(authedRequest(`/api/blobs/${docHash}`), env)).status,
    200,
  );
  assert.equal(
    (await handleRequest(authedRequest(`/api/blobs/${orphanHash}`), env))
      .status,
    404,
  );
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

test('streams multi-window blob GET (>4 chunks), validates Content-Length, rejects corrupt blobs with 500, and rejects oversized Content-Length early with 413', async () => {
  const db = createD1Mock();
  const env = makeEnv(db);

  // 1. Early 413 rejection via numeric Content-Length header
  const fakeHash = 'f'.repeat(64);
  const earlyReject = await handleRequest(
    authedRequest(`/api/blobs/${fakeHash}`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/octet-stream',
        'Content-Length': String(MAX_BLOB_BYTES + 1),
      },
      body: new Uint8Array([1, 2, 3]),
    }),
    env,
  );
  assert.equal(earlyReject.status, 413);
  assert.equal((await earlyReject.json()).code, 'BLOB_TOO_LARGE');

  // 2. Upload 1.5 MiB (6 chunks -> spans 2 chunk windows of 4 + 2 on GET)
  const payload = new Uint8Array(1536 * 1024 + 17);
  for (let i = 0; i < payload.length; i++) {
    payload[i] = (i * 41 + 13) & 0xff;
  }
  const hash = await sha256Hex(payload);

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
  assert.equal(putJson.chunkCount, 7);

  // Streamed GET preserves exact bytes and Content-Length
  const getRes = await handleRequest(authedRequest(`/api/blobs/${hash}`), env);
  assert.equal(getRes.status, 200);
  assert.equal(getRes.headers.get('Content-Length'), String(payload.length));
  const downloaded = new Uint8Array(await getRes.arrayBuffer());
  assert.deepEqual(downloaded, payload);

  // 3. Delete one chunk -> GET must return 500 CORRUPT_BLOB before streaming
  db._sqlite
    .prepare('DELETE FROM sync_image_chunks WHERE hash = ? AND chunk_index = ?')
    .run(hash, 5);
  const corruptRes = await handleRequest(
    authedRequest(`/api/blobs/${hash}`),
    env,
  );
  assert.equal(corruptRes.status, 500);
  assert.equal((await corruptRes.json()).code, 'CORRUPT_BLOB');
});

test('Base64 codecs and table-driven fallbacks round-trip 0, 1, 2, 3-byte remainders and 256 KiB buffers', () => {
  for (const len of [0, 1, 2, 3, 4, 5, 6, 17, 1024, 256 * 1024]) {
    const input = new Uint8Array(len);
    for (let i = 0; i < len; i++) {
      input[i] = (i * 73 + 19) & 0xff;
    }
    const expectedB64 = Buffer.from(input).toString('base64');
    assert.equal(bytesToBase64(input), expectedB64);
    assert.equal(bytesToBase64Fallback(input), expectedB64);
    assert.deepEqual(base64ToBytes(expectedB64), input);
    assert.deepEqual(base64ToBytesFallback(expectedB64), input);
  }
});

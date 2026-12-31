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

test('syncs styleParams across v1/v2 and auto-migrates legacy sync_entries without style_params_json', async () => {
  // 构造缺少 style_params_json 列的旧版 sync_entries 表，验证 ensureSchema 零停机补列
  const legacySql = schemaSql.replace(
    "  style_params_json TEXT NOT NULL DEFAULT '{}',\n",
    '',
  );
  const env = makeEnv(createD1Mock(legacySql));

  const pushRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'style_params_only',
              title: 'V5 清透预设',
              category: '风格',
              prompt: '',
              styleParams: {
                ucPresetKey: 'Light',
                qualityPreset: 'Light',
                model: 'nai-diffusion-5-full',
                effort: 'high',
                sampler: 'k_euler_ancestral',
                noiseSchedule: 'karras',
                steps: 28,
                scale: 6.5,
                cfgRescale: 0.2,
              },
              createdAt: '2026-12-30T10:00:00.000Z',
              updatedAt: '2026-12-30T10:00:00.000Z',
            },
            {
              id: 'non_style_strip',
              title: '非风格忽略参数',
              category: '角色',
              prompt: '1girl',
              styleParams: {
                ucPresetKey: 'Heavy',
                steps: 28,
              },
              createdAt: '2026-12-30T10:00:00.000Z',
              updatedAt: '2026-12-30T10:00:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(pushRes.status, 200);

  const pullV2 = await (
    await handleRequest(
      authedRequest('/api/v2/sync/pull', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          namespace: 'default',
          scopes: ['prompt_library'],
        }),
      }),
      env,
    )
  ).json();
  const v2Entries = new Map(
    pullV2.scopes.prompt_library.entries.map((e) => [e.id, e]),
  );
  assert.deepEqual(v2Entries.get('style_params_only').styleParams, {
    ucPresetKey: 'Light',
    qualityPreset: 'Light',
    model: 'nai-diffusion-5-full',
    effort: 'high',
    sampler: 'k_euler_ancestral',
    noiseSchedule: 'karras',
    steps: 28,
    scale: 6.5,
    cfgRescale: 0.2,
  });
  assert.equal(v2Entries.get('non_style_strip').styleParams, undefined);

  const pullV1 = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  const v1Style = pullV1.entries.find((e) => e.id === 'style_params_only');
  assert.equal(v1Style.styleParams.ucPresetKey, 'Light');
  assert.equal(v1Style.styleParams.steps, 28);
  assert.ok(pullV2.capabilities.includes('prompt_style_params'));
  assert.ok(pullV1.capabilities.includes('prompt_style_params'));

  // Legacy client omitting `styleParams` key must NOT wipe existing cloud styleParams
  const legacyEditRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'style_params_only',
              title: '纯参数画风 v2',
              category: '风格',
              prompt: '',
              prefixPrompt: 'artist:test',
              tags: [],
              createdAt: '2026-12-30T10:00:00.000Z',
              updatedAt: '2026-12-30T10:05:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(legacyEditRes.status, 200);
  const afterLegacy = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  const preserved = afterLegacy.entries.find(
    (e) => e.id === 'style_params_only',
  );
  assert.equal(preserved.title, '纯参数画风 v2');
  assert.equal(preserved.styleParams.ucPresetKey, 'Light');
  assert.equal(preserved.styleParams.steps, 28);

  // Modern client explicitly sending empty `styleParams: {}` clears stored styleParams
  const explicitClearRes = await handleRequest(
    authedRequest('/api/v2/sync/push', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        namespace: 'default',
        mode: 'merge',
        prompt_library: {
          entries: [
            {
              id: 'style_params_only',
              title: '纯参数画风 v3',
              category: '风格',
              prompt: '',
              prefixPrompt: 'artist:test',
              styleParams: {},
              tags: [],
              createdAt: '2026-12-30T10:00:00.000Z',
              updatedAt: '2026-12-30T10:10:00.000Z',
            },
          ],
        },
      }),
    }),
    env,
  );
  assert.equal(explicitClearRes.status, 200);
  const afterClear = await (
    await handleRequest(authedRequest('/api/sync'), env)
  ).json();
  const cleared = afterClear.entries.find((e) => e.id === 'style_params_only');
  assert.equal(cleared.title, '纯参数画风 v3');
  assert.equal(cleared.styleParams, undefined);
});

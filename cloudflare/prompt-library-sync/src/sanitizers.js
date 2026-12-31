import {
  MAX_DOC_PAYLOAD_BYTES,
  SAFE_BLOB_MIME_TYPES,
  SAFE_SESSION_ID_PATTERN,
} from './constants.js';
import { isValidSha256, normalizeIsoString } from './http.js';

/**
 * @typedef {Object} BlobFormatResult
 * @property {string} mimeType
 * @property {string} ext
 */

/**
 * @typedef {Object} NormalizedPromptEntry
 * @property {string} id
 * @property {string} title
 * @property {string} category
 * @property {string} series
 * @property {string} prompt
 * @property {string} negativePrompt
 * @property {string} prefixPrompt
 * @property {string} suffixPrompt
 * @property {string} styleParamsJson
 * @property {boolean} preserveExistingStyleParams
 * @property {string} tagsJson
 * @property {number} isFavorite
 * @property {number} isBuiltin
 * @property {string | null} previewHash
 * @property {string | null} previewExt
 * @property {string} charactersJson
 * @property {string} linkedIdsJson
 * @property {string} referencesJson
 * @property {string} vibesJson
 * @property {string} createdAt
 * @property {string} updatedAt
 * @property {string | null} deletedAt
 */

/**
 * @typedef {Object} NormalizedSyncDocument
 * @property {string} docKey
 * @property {string} payloadJson
 * @property {string} blobHashesJson
 * @property {string} updatedAt
 * @property {string | null} deletedAt
 */

/**
 * Sanitizes a stored or supplied MIME type against the safe blob MIME allowlist.
 * @param {unknown} rawMimeType
 * @returns {string}
 */
export function sanitizeBlobMimeType(rawMimeType) {
  if (typeof rawMimeType !== 'string') return 'application/octet-stream';
  const trimmed = rawMimeType.trim().toLowerCase();
  if (SAFE_BLOB_MIME_TYPES.has(trimmed)) {
    return trimmed;
  }
  const base = trimmed.split(';')[0].trim();
  if (base === 'text/plain') {
    return 'text/plain; charset=utf-8';
  }
  if (SAFE_BLOB_MIME_TYPES.has(base)) {
    return base;
  }
  return 'application/octet-stream';
}

/**
 * Detects a safe MIME type and file extension from magic bytes, extension hint, and Content-Type header.
 * @param {Uint8Array} bytes
 * @param {string | null | undefined} extHint
 * @param {string | null | undefined} contentTypeHint
 * @param {{ isImageEndpoint?: boolean }} [options]
 * @returns {BlobFormatResult}
 */
export function detectBlobFormat(
  bytes,
  extHint,
  contentTypeHint,
  { isImageEndpoint = false } = {},
) {
  if (
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47 &&
    bytes[4] === 0x0d &&
    bytes[5] === 0x0a &&
    bytes[6] === 0x1a &&
    bytes[7] === 0x0a
  ) {
    return { mimeType: 'image/png', ext: 'png' };
  }
  if (
    bytes.length >= 3 &&
    bytes[0] === 0xff &&
    bytes[1] === 0xd8 &&
    bytes[2] === 0xff
  ) {
    return { mimeType: 'image/jpeg', ext: 'jpg' };
  }
  if (
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  ) {
    return { mimeType: 'image/webp', ext: 'webp' };
  }
  if (
    bytes.length >= 4 &&
    bytes[0] === 0x47 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x38
  ) {
    return { mimeType: 'image/gif', ext: 'gif' };
  }
  if (
    !isImageEndpoint &&
    bytes.length >= 2 &&
    bytes[0] === 0x1f &&
    bytes[1] === 0x8b
  ) {
    return { mimeType: 'application/gzip', ext: 'gz' };
  }

  const cleanExt = (extHint || '')
    .trim()
    .toLowerCase()
    .replace(/^\./, '')
    .replace(/[^a-z0-9_-]/g, '')
    .slice(0, 16);
  if (cleanExt === 'jpg' || cleanExt === 'jpeg') {
    return { mimeType: 'image/jpeg', ext: 'jpg' };
  }
  if (cleanExt === 'webp') {
    return { mimeType: 'image/webp', ext: 'webp' };
  }
  if (cleanExt === 'gif') {
    return { mimeType: 'image/gif', ext: 'gif' };
  }
  if (cleanExt === 'png') {
    return { mimeType: 'image/png', ext: 'png' };
  }

  const ct = (contentTypeHint || '').split(';')[0].trim().toLowerCase();
  if (ct === 'image/jpeg') return { mimeType: 'image/jpeg', ext: 'jpg' };
  if (ct === 'image/webp') return { mimeType: 'image/webp', ext: 'webp' };
  if (ct === 'image/gif') return { mimeType: 'image/gif', ext: 'gif' };
  if (ct === 'image/png') return { mimeType: 'image/png', ext: 'png' };

  if (isImageEndpoint) {
    return { mimeType: 'image/png', ext: 'png' };
  }

  if (cleanExt === 'json' || ct === 'application/json') {
    return { mimeType: 'application/json', ext: cleanExt || 'json' };
  }
  if (
    cleanExt === 'md' ||
    cleanExt === 'txt' ||
    cleanExt === 'yaml' ||
    cleanExt === 'yml' ||
    ct === 'text/plain'
  ) {
    return { mimeType: 'text/plain; charset=utf-8', ext: cleanExt || 'txt' };
  }
  if (cleanExt === 'gz' || ct === 'application/gzip') {
    return { mimeType: 'application/gzip', ext: 'gz' };
  }
  return {
    mimeType: 'application/octet-stream',
    ext: cleanExt || 'bin',
  };
}

/**
 * Checks whether a value is a non-null, non-array plain object.
 * @param {unknown} value
 * @returns {value is Record<string, unknown>}
 */
function isPlainObject(value) {
  return Boolean(value && typeof value === 'object' && !Array.isArray(value));
}

/**
 * Trims and clamps a string value, falling back to `fallback` when empty or non-string.
 * @param {unknown} raw
 * @param {{ maxLength?: number, fallback?: string }} [options]
 * @returns {string}
 */
function sanitizeTrimmedString(
  raw,
  { maxLength = Number.POSITIVE_INFINITY, fallback = '' } = {},
) {
  if (typeof raw !== 'string') return fallback;
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, maxLength) : fallback;
}

/**
 * Trims and clamps an optional string value, returning `null` when empty or non-string.
 * @param {unknown} raw
 * @param {number} [maxLength=Infinity]
 * @returns {string | null}
 */
function sanitizeOptionalString(raw, maxLength = Number.POSITIVE_INFINITY) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, maxLength) : null;
}

/**
 * Coerces a value to a finite number with optional clamping.
 * @param {unknown} raw
 * @param {number} fallback
 * @param {{ min?: number, max?: number }} [bounds]
 * @returns {number}
 */
function sanitizeFiniteNumber(raw, fallback, { min, max } = {}) {
  const num = Number(raw);
  if (!Number.isFinite(num)) return fallback;
  let clamped = num;
  if (min !== undefined) clamped = Math.max(min, clamped);
  if (max !== undefined) clamped = Math.min(max, clamped);
  return clamped;
}

/**
 * Normalizes an optional tombstone timestamp or returns `null`.
 * @param {unknown} raw
 * @param {string} fallbackIso
 * @returns {string | null}
 */
function sanitizeOptionalDeletedAt(raw, fallbackIso) {
  if (raw === null || raw === undefined || String(raw).trim() === '') {
    return null;
  }
  return normalizeIsoString(raw, fallbackIso);
}

/**
 * Normalizes and deduplicates an array of strings up to `maxItems`.
 * @param {unknown} rawList
 * @param {{ maxItems: number, normalize: (item: unknown) => string | null }} options
 * @returns {string[]}
 */
function sanitizeDeduplicatedList(rawList, { maxItems, normalize }) {
  if (!Array.isArray(rawList)) return [];
  /** @type {string[]} */
  const out = [];
  const seen = new Set();
  for (let i = 0; i < rawList.length && out.length < maxItems; i++) {
    const value = normalize(rawList[i]);
    if (value && !seen.has(value)) {
      seen.add(value);
      out.push(value);
    }
  }
  return out;
}

/**
 * Sanitizes a string-keyed record using `normalizeValue`, omitting null entries.
 * @template T
 * @param {unknown} rawObj
 * @param {(value: unknown) => T | null} normalizeValue
 * @returns {Record<string, T>}
 */
function sanitizeRecord(rawObj, normalizeValue) {
  /** @type {Record<string, T>} */
  const out = {};
  if (!isPlainObject(rawObj)) return out;
  for (const [k, v] of Object.entries(rawObj)) {
    const key = String(k).trim();
    if (!key) continue;
    const value = normalizeValue(v);
    if (value !== null) {
      out[key] = value;
    }
  }
  return out;
}

/**
 * Validates and deduplicates incoming push items by key (last item wins).
 * @template T
 * @param {unknown[]} rawItems
 * @param {{ validate: (item: unknown) => { error: string } | { error: null, value: T }, getKey: (item: T) => string }} options
 * @returns {{ error: string } | { error: null, items: T[] }}
 */
function validateAndDeduplicateItems(rawItems, { validate, getKey }) {
  /** @type {Map<string, T>} */
  const dedupByKey = new Map();
  for (const item of rawItems) {
    const checked = validate(item);
    if (checked.error !== null) {
      return { error: checked.error };
    }
    dedupByKey.set(getKey(checked.value), checked.value);
  }
  return { error: null, items: Array.from(dedupByKey.values()) };
}

/**
 * Parses a stored JSON array string column, falling back to `[]` on null/empty/malformed input.
 * @param {unknown} raw
 * @returns {unknown[]}
 */
export function parseJsonArrayField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

/**
 * Parses a stored JSON object string column, falling back to `{}` on null/empty/malformed input.
 * @param {unknown} raw
 * @returns {Record<string, unknown>}
 */
export function parseJsonObjectField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return {};
  try {
    const parsed = JSON.parse(raw);
    return isPlainObject(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

/**
 * Normalizes an optional SHA-256 hex hash string, returning `null` if invalid.
 * @param {unknown} raw
 * @returns {string | null}
 */
function sanitizeOptionalHash(raw) {
  if (typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase();
  return isValidSha256(clean) ? clean : null;
}

/**
 * Normalizes an optional file extension when a companion hash is present.
 * @param {unknown} raw
 * @param {boolean} hasHash
 * @returns {string | null}
 */
function sanitizeOptionalExt(raw, hasHash) {
  if (!hasHash || typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase().replace(/^\./, '');
  return clean ? clean.slice(0, 16) : null;
}

/**
 * Strictly validates, trims, lowercases, and deduplicates a list of SHA-256 hashes.
 * Returns the first invalid entry if any element fails validation.
 * @param {unknown[]} rawHashes
 * @returns {{ hashes: string[], invalidHash: null } | { hashes: null, invalidHash: unknown }}
 */
export function normalizeStrictSha256List(rawHashes) {
  /** @type {string[]} */
  const hashes = [];
  const seen = new Set();
  for (const raw of rawHashes) {
    const clean = sanitizeOptionalHash(raw);
    if (!clean) {
      return { hashes: null, invalidHash: raw };
    }
    if (!seen.has(clean)) {
      seen.add(clean);
      hashes.push(clean);
    }
  }
  return { hashes, invalidHash: null };
}

/**
 * Sanitizes a document's referenced blob hash list.
 * @param {unknown} rawList
 * @returns {string[]}
 */
function sanitizeBlobHashes(rawList) {
  return sanitizeDeduplicatedList(rawList, {
    maxItems: 512,
    normalize: sanitizeOptionalHash,
  });
}

/**
 * Sanitizes an entry's precise reference list.
 * @param {unknown} rawList
 * @returns {Array<Record<string, unknown>>}
 */
function sanitizePreciseReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedTypes = new Set([
    'character',
    'character&style',
    'style',
    'costume',
    'outfit',
  ]);
  /** @type {Array<Record<string, unknown>>} */
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!isPlainObject(item)) continue;
    const imageHash = sanitizeOptionalHash(item.imageHash);
    if (!imageHash) continue;
    const imageExt = sanitizeOptionalExt(item.imageExt, true) || 'png';
    const rawType = sanitizeTrimmedString(item.type, {
      fallback: 'character&style',
    });
    const type =
      rawType === 'outfit'
        ? 'costume'
        : allowedTypes.has(rawType)
          ? rawType
          : 'character&style';
    const id = sanitizeTrimmedString(item.id, {
      maxLength: 128,
      fallback: `ref_${i}`,
    });
    const fileName = sanitizeOptionalString(item.fileName, 200);
    out.push({
      id,
      imageHash,
      imageExt,
      ...(fileName ? { fileName } : {}),
      type,
      preferSameOutfit:
        typeof item.preferSameOutfit === 'boolean'
          ? item.preferSameOutfit
          : type === 'character&style',
      strength: sanitizeFiniteNumber(item.strength, 1.0),
      fidelity: sanitizeFiniteNumber(item.fidelity, 1.0),
      informationExtracted: sanitizeFiniteNumber(
        item.informationExtracted,
        1.0,
      ),
      enabled: typeof item.enabled === 'boolean' ? item.enabled : true,
    });
  }
  return out;
}

/**
 * Sanitizes an entry's vibe reference list.
 * @param {unknown} rawList
 * @returns {Array<Record<string, unknown>>}
 */
function sanitizeVibeReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedSources = new Set([
    'rawImage',
    'naiv4vibe',
    'naiv4vibebundle',
    'pngEmbedded',
  ]);
  /** @type {Array<Record<string, unknown>>} */
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!isPlainObject(item)) continue;
    const rawImageHash = sanitizeOptionalHash(item.rawImageHash);
    const rawImageExt = sanitizeOptionalExt(
      item.rawImageExt,
      Boolean(rawImageHash),
    );
    const thumbnailHash = sanitizeOptionalHash(item.thumbnailHash);
    const thumbnailExt = sanitizeOptionalExt(
      item.thumbnailExt,
      Boolean(thumbnailHash),
    );
    const encodingsByModel = sanitizeRecord(item.encodingsByModel, (v) =>
      sanitizeOptionalString(v),
    );
    const encodedInfoExtractedByModel = sanitizeRecord(
      item.encodedInfoExtractedByModel,
      (v) => {
        const num = Number(v);
        return Number.isFinite(num) ? num : null;
      },
    );
    if (!rawImageHash && Object.keys(encodingsByModel).length === 0) continue;
    const rawSource = sanitizeTrimmedString(item.sourceType, {
      fallback: 'rawImage',
    });
    const sourceType = allowedSources.has(rawSource) ? rawSource : 'rawImage';
    out.push({
      id: sanitizeTrimmedString(item.id, {
        maxLength: 128,
        fallback: `vibe_${i}`,
      }),
      displayName: sanitizeTrimmedString(item.displayName, {
        maxLength: 200,
        fallback: 'Vibe',
      }),
      sourceType,
      ...(rawImageHash
        ? { rawImageHash, rawImageExt: rawImageExt || 'png' }
        : {}),
      ...(thumbnailHash
        ? { thumbnailHash, thumbnailExt: thumbnailExt || 'png' }
        : {}),
      ...(Object.keys(encodingsByModel).length > 0 ? { encodingsByModel } : {}),
      ...(Object.keys(encodedInfoExtractedByModel).length > 0
        ? { encodedInfoExtractedByModel }
        : {}),
      strength: sanitizeFiniteNumber(item.strength, 0.6),
      informationExtracted: sanitizeFiniteNumber(
        item.informationExtracted,
        1.0,
        { min: 0.01, max: 1.0 },
      ),
      enabled: typeof item.enabled === 'boolean' ? item.enabled : true,
    });
  }
  return out;
}

/**
 * Sanitizes an entry's character prompts array.
 * @param {unknown} rawList
 * @returns {Array<Record<string, string>>}
 */
function sanitizeCharacterPrompts(rawList) {
  if (!Array.isArray(rawList)) return [];
  /** @type {Array<Record<string, string>>} */
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 24; i++) {
    const item = rawList[i];
    if (!isPlainObject(item)) continue;
    const prompt = sanitizeTrimmedString(item.prompt);
    if (!prompt) continue;
    const name = sanitizeTrimmedString(item.name, { maxLength: 120 });
    const negativePrompt = sanitizeTrimmedString(item.negativePrompt);
    out.push({
      ...(name ? { name } : {}),
      prompt,
      ...(negativePrompt ? { negativePrompt } : {}),
    });
  }
  return out;
}

/**
 * Sanitizes an entry's linked entry IDs.
 * @param {unknown} rawList
 * @returns {string[]}
 */
function sanitizeLinkedEntryIds(rawList) {
  return sanitizeDeduplicatedList(rawList, {
    maxItems: 64,
    normalize: (raw) => sanitizeOptionalString(raw, 200),
  });
}

/**
 * Sanitizes an entry's optional style model parameters & official presets object.
 * @param {unknown} rawObj
 * @returns {Record<string, string | number>}
 */
function sanitizeStyleParams(rawObj) {
  if (!isPlainObject(rawObj)) return {};
  /** @type {Record<string, string | number>} */
  const out = {};

  const ucMap = new Map([
    ['heavy', 'Heavy'],
    ['light', 'Light'],
    ['human', 'Human Focus'],
    ['human focus', 'Human Focus'],
    ['human_focus', 'Human Focus'],
    ['furry', 'Furry Focus'],
    ['furry focus', 'Furry Focus'],
    ['furry_focus', 'Furry Focus'],
    ['none', 'None'],
    ['off', 'None'],
  ]);
  const qualityMap = new Map([
    ['standard', 'Standard'],
    ['light', 'Light'],
    ['none', 'None'],
    ['off', 'None'],
  ]);
  const allowedModels = new Set([
    'nai-diffusion-5-full',
    'nai-diffusion-5-curated',
    'nai-diffusion-4-5-full',
    'nai-diffusion-4-5-curated',
    'nai-diffusion-4-full',
    'nai-diffusion-4-curated',
    'nai-diffusion-3',
    'nai-diffusion-furry-3',
  ]);
  const allowedEfforts = new Set(['high', 'medium']);
  const allowedSamplers = new Set([
    'k_euler',
    'k_euler_ancestral',
    'k_dpmpp_2m',
    'k_dpmpp_2s_ancestral',
    'k_dpmpp_sde',
    'ddim',
    'k_dpm_2',
    'k_dpm_2_ancestral',
    'k_dpm_adaptive',
  ]);
  const allowedSchedules = new Set([
    'karras',
    'exponential',
    'polyexponential',
    'native',
    'linear',
  ]);

  const ucRaw = sanitizeOptionalString(
    rawObj.ucPresetKey ?? rawObj.uc_preset_key ?? rawObj.uc_preset,
    64,
  );
  if (ucRaw) {
    const mapped = ucMap.get(ucRaw.toLowerCase());
    if (mapped) out.ucPresetKey = mapped;
  }

  const modelRaw = sanitizeOptionalString(rawObj.model, 64);
  if (modelRaw && allowedModels.has(modelRaw)) {
    out.model = modelRaw;
  }

  const qualityRaw = sanitizeOptionalString(
    rawObj.qualityPreset ?? rawObj.quality_preset,
    64,
  );
  if (qualityRaw) {
    let mapped = qualityMap.get(qualityRaw.toLowerCase());
    if (
      mapped === 'Light' &&
      typeof out.model === 'string' &&
      !out.model.startsWith('nai-diffusion-5')
    ) {
      mapped = 'Standard';
    }
    if (mapped) out.qualityPreset = mapped;
  }

  const effortRaw = sanitizeOptionalString(rawObj.effort, 32);
  if (
    effortRaw &&
    allowedEfforts.has(effortRaw.toLowerCase()) &&
    (out.model === undefined || out.model === 'nai-diffusion-5-full')
  ) {
    out.effort = effortRaw.toLowerCase();
  }

  const samplerRaw = sanitizeOptionalString(rawObj.sampler, 64);
  if (samplerRaw && allowedSamplers.has(samplerRaw)) {
    out.sampler = samplerRaw;
  }

  const scheduleRaw = sanitizeOptionalString(
    rawObj.noiseSchedule ?? rawObj.noise_schedule,
    64,
  );
  if (scheduleRaw && allowedSchedules.has(scheduleRaw)) {
    out.noiseSchedule = scheduleRaw;
  }

  if (typeof rawObj.steps === 'number' && Number.isFinite(rawObj.steps)) {
    out.steps = Math.round(Math.min(50, Math.max(1, rawObj.steps)));
  }

  const scaleVal = rawObj.scale ?? rawObj.cfg;
  if (typeof scaleVal === 'number' && Number.isFinite(scaleVal)) {
    out.scale = Math.round(Math.min(15, Math.max(1, scaleVal)) * 10) / 10;
  }

  const rescaleVal = rawObj.cfgRescale ?? rawObj.cfg_rescale;
  if (typeof rescaleVal === 'number' && Number.isFinite(rescaleVal)) {
    out.cfgRescale =
      Math.round(Math.min(1, Math.max(0, rescaleVal)) * 100) / 100;
  }

  return out;
}

/**
 * Validates and normalizes a single prompt library push entry.
 * @param {unknown} raw
 * @param {string} fallbackIso
 * @returns {{ error: string } | { error: null, entry: NormalizedPromptEntry }}
 */
function validatePushEntry(raw, fallbackIso) {
  if (!isPlainObject(raw)) {
    return { error: '条目必须是 JSON 对象' };
  }
  const id = sanitizeTrimmedString(raw.id);
  if (!id || id.length > 200) {
    return { error: '条目 id 无效' };
  }
  const deletedAt = sanitizeOptionalDeletedAt(raw.deletedAt, fallbackIso);

  const title = typeof raw.title === 'string' ? raw.title : '';
  const category = sanitizeTrimmedString(raw.category, { fallback: '其他' });
  const series =
    deletedAt === null
      ? sanitizeTrimmedString(raw.series, { maxLength: 120 })
      : '';
  const prompt = typeof raw.prompt === 'string' ? raw.prompt : '';

  const catLower = category.trim().toLowerCase();
  const isChar = catLower === '角色' || catLower === 'character';
  const isStyle =
    catLower === '风格' || catLower === '画风' || catLower === 'style';

  const negativePrompt =
    (isChar || isStyle) && typeof raw.negativePrompt === 'string'
      ? raw.negativePrompt
      : '';
  const prefixPrompt =
    isStyle && typeof raw.prefixPrompt === 'string' ? raw.prefixPrompt : '';
  const suffixPrompt =
    isStyle && typeof raw.suffixPrompt === 'string' ? raw.suffixPrompt : '';
  const hasStyleParamsField = Object.hasOwn(raw, 'styleParams');
  const styleParams =
    isStyle && deletedAt === null ? sanitizeStyleParams(raw.styleParams) : {};
  const preserveExistingStyleParams =
    isStyle && deletedAt === null && !hasStyleParamsField;

  const characterPrompts =
    deletedAt === null ? sanitizeCharacterPrompts(raw.characterPrompts) : [];
  const linkedEntryIds =
    deletedAt === null ? sanitizeLinkedEntryIds(raw.linkedEntryIds) : [];
  const preciseReferences =
    deletedAt === null ? sanitizePreciseReferences(raw.preciseReferences) : [];
  const vibeReferences =
    deletedAt === null ? sanitizeVibeReferences(raw.vibeReferences) : [];

  const hasPromptContent =
    characterPrompts.length > 0 ||
    (isStyle
      ? Boolean(
          prompt.trim() ||
            prefixPrompt.trim() ||
            suffixPrompt.trim() ||
            negativePrompt.trim() ||
            Object.keys(styleParams).length > 0,
        )
      : Boolean(prompt.trim()));
  const hasContent =
    hasPromptContent ||
    preciseReferences.length > 0 ||
    vibeReferences.length > 0;

  if (deletedAt === null && (!title.trim() || !hasContent)) {
    return { error: `条目 ${id} 缺少 title 或 prompt` };
  }

  const tags = Array.isArray(raw.tags) ? raw.tags.map((t) => String(t)) : [];
  const previewHash = sanitizeOptionalHash(raw.previewHash);
  const previewExt = sanitizeOptionalExt(raw.previewExt, Boolean(previewHash));

  const createdAt = normalizeIsoString(raw.createdAt, fallbackIso);
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);

  return {
    error: null,
    entry: {
      id,
      title,
      category,
      series,
      prompt,
      negativePrompt,
      prefixPrompt,
      suffixPrompt,
      styleParamsJson: JSON.stringify(styleParams),
      preserveExistingStyleParams,
      tagsJson: JSON.stringify(tags),
      isFavorite: raw.isFavorite ? 1 : 0,
      isBuiltin: raw.isBuiltin ? 1 : 0,
      previewHash,
      previewExt,
      charactersJson: JSON.stringify(characterPrompts),
      linkedIdsJson: JSON.stringify(linkedEntryIds),
      referencesJson: JSON.stringify(preciseReferences),
      vibesJson: JSON.stringify(vibeReferences),
      createdAt,
      updatedAt,
      deletedAt,
    },
  };
}

/**
 * Checks that a session identifier contains no path traversal or unsafe characters.
 * @param {unknown} value
 * @returns {boolean}
 */
function isSafeSessionId(value) {
  if (typeof value !== 'string') return false;
  if (!value || value === '.' || value === '..') return false;
  if (value.includes('..') || value.includes('/') || value.includes('\\')) {
    return false;
  }
  return SAFE_SESSION_ID_PATTERN.test(value);
}

/**
 * Validates and normalizes a single generic sync document.
 * @param {unknown} raw
 * @param {string} fallbackIso
 * @param {string} [scope='']
 * @returns {{ error: string } | { error: null, doc: NormalizedSyncDocument }}
 */
function validatePushDocument(raw, fallbackIso, scope = '') {
  if (!isPlainObject(raw)) {
    return { error: '文档条目必须是 JSON 对象' };
  }
  const docKey = sanitizeTrimmedString(raw.docKey);
  if (!docKey || docKey.length > 200) {
    return { error: '文档 docKey 无效' };
  }
  const deletedAt = sanitizeOptionalDeletedAt(raw.deletedAt, fallbackIso);
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);
  const payloadObj =
    deletedAt === null && isPlainObject(raw.payload) ? raw.payload : {};
  if (scope === 'sessions') {
    const keySessionId = docKey.startsWith('session:')
      ? docKey.slice('session:'.length)
      : docKey;
    if (!isSafeSessionId(keySessionId)) {
      return { error: '会话文档 docKey 包含非法路径字符' };
    }
    if (
      payloadObj.sessionId !== undefined &&
      payloadObj.sessionId !== null &&
      !isSafeSessionId(String(payloadObj.sessionId).trim())
    ) {
      return { error: '会话文档 sessionId 包含非法路径字符' };
    }
  }
  const payloadJson = JSON.stringify(payloadObj);
  if (payloadJson.length > MAX_DOC_PAYLOAD_BYTES) {
    return {
      error: `文档 ${docKey} 超过 ${MAX_DOC_PAYLOAD_BYTES / 1024} KiB 上限，请改用 Blob 存储`,
    };
  }
  const blobHashes =
    deletedAt === null ? sanitizeBlobHashes(raw.blobHashes) : [];
  return {
    error: null,
    doc: {
      docKey,
      payloadJson,
      blobHashesJson: JSON.stringify(blobHashes),
      updatedAt,
      deletedAt,
    },
  };
}

/**
 * Validates, normalizes, and deduplicates an array of prompt library entries.
 * @param {unknown[]} rawEntries
 * @param {string} serverNow
 * @returns {{ error: string } | { error: null, entries: NormalizedPromptEntry[] }}
 */
export function validateAndNormalizePromptEntries(rawEntries, serverNow) {
  /** @type {(item: unknown) => { error: string } | { error: null, value: NormalizedPromptEntry }} */
  const validate = (item) => {
    const checked = validatePushEntry(item, serverNow);
    if (checked.error !== null) {
      return { error: checked.error };
    }
    return { error: null, value: checked.entry };
  };
  const result = validateAndDeduplicateItems(rawEntries, {
    validate,
    getKey: (entry) => entry.id,
  });
  if (result.error !== null) {
    return { error: result.error };
  }
  return { error: null, entries: result.items };
}

/**
 * Validates, normalizes, and deduplicates an array of generic sync documents.
 * @param {unknown[]} rawDocs
 * @param {string} serverNow
 * @param {string} [scope='']
 * @returns {{ error: string } | { error: null, docs: NormalizedSyncDocument[] }}
 */
export function validateAndNormalizeDocuments(rawDocs, serverNow, scope = '') {
  /** @type {(item: unknown) => { error: string } | { error: null, value: NormalizedSyncDocument }} */
  const validate = (item) => {
    const checked = validatePushDocument(item, serverNow, scope);
    if (checked.error !== null) {
      return { error: checked.error };
    }
    return { error: null, value: checked.doc };
  };
  const result = validateAndDeduplicateItems(rawDocs, {
    validate,
    getKey: (doc) => doc.docKey,
  });
  if (result.error !== null) {
    return { error: result.error };
  }
  return { error: null, docs: result.items };
}

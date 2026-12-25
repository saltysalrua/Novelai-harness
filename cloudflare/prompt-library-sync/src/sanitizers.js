import {
  MAX_DOC_PAYLOAD_BYTES,
  SAFE_BLOB_MIME_TYPES,
  SAFE_SESSION_ID_PATTERN,
} from './constants.js';
import { isValidSha256, normalizeIsoString } from './http.js';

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

function isPlainObject(value) {
  return Boolean(value && typeof value === 'object' && !Array.isArray(value));
}

function sanitizeTrimmedString(
  raw,
  { maxLength = Infinity, fallback = '' } = {},
) {
  if (typeof raw !== 'string') return fallback;
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, maxLength) : fallback;
}

function sanitizeOptionalString(raw, maxLength = Infinity) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, maxLength) : null;
}

function sanitizeFiniteNumber(raw, fallback, { min, max } = {}) {
  const num = Number(raw);
  if (!Number.isFinite(num)) return fallback;
  let clamped = num;
  if (min !== undefined) clamped = Math.max(min, clamped);
  if (max !== undefined) clamped = Math.min(max, clamped);
  return clamped;
}

function sanitizeOptionalDeletedAt(raw, fallbackIso) {
  if (raw === null || raw === undefined || String(raw).trim() === '') {
    return null;
  }
  return normalizeIsoString(raw, fallbackIso);
}

function sanitizeDeduplicatedList(rawList, { maxItems, normalize }) {
  if (!Array.isArray(rawList)) return [];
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

function sanitizeRecord(rawObj, normalizeValue) {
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

function validateAndDeduplicateItems(rawItems, { validate, getKey }) {
  const dedupByKey = new Map();
  for (const item of rawItems) {
    const checked = validate(item);
    if (checked.error) {
      return { error: checked.error };
    }
    dedupByKey.set(getKey(checked.value), checked.value);
  }
  return { items: Array.from(dedupByKey.values()) };
}

export function parseJsonArrayField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function parseJsonObjectField(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return {};
  try {
    const parsed = JSON.parse(raw);
    return isPlainObject(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

export function sanitizeOptionalHash(raw) {
  if (typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase();
  return isValidSha256(clean) ? clean : null;
}

export function sanitizeOptionalExt(raw, hasHash) {
  if (!hasHash || typeof raw !== 'string') return null;
  const clean = raw.trim().toLowerCase().replace(/^\./, '');
  return clean ? clean.slice(0, 16) : null;
}

export function sanitizeBlobHashes(rawList) {
  return sanitizeDeduplicatedList(rawList, {
    maxItems: 512,
    normalize: sanitizeOptionalHash,
  });
}

export function sanitizePreciseReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedTypes = new Set([
    'character',
    'character&style',
    'style',
    'costume',
    'outfit',
  ]);
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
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

export function sanitizeVibeReferences(rawList) {
  if (!Array.isArray(rawList)) return [];
  const allowedSources = new Set([
    'rawImage',
    'naiv4vibe',
    'naiv4vibebundle',
    'pngEmbedded',
  ]);
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 32; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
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

export function sanitizeCharacterPrompts(rawList) {
  if (!Array.isArray(rawList)) return [];
  const out = [];
  for (let i = 0; i < rawList.length && out.length < 24; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object') continue;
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

export function sanitizeLinkedEntryIds(rawList) {
  return sanitizeDeduplicatedList(rawList, {
    maxItems: 64,
    normalize: (raw) => sanitizeOptionalString(raw, 200),
  });
}

export function validatePushEntry(raw, fallbackIso) {
  if (!raw || typeof raw !== 'object') {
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
            negativePrompt.trim(),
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
  const previewHash =
    raw.previewHash && isValidSha256(String(raw.previewHash).toLowerCase())
      ? String(raw.previewHash).toLowerCase()
      : null;
  const previewExt =
    previewHash && typeof raw.previewExt === 'string' && raw.previewExt.trim()
      ? raw.previewExt.trim().toLowerCase().replace(/^\./, '')
      : null;

  const createdAt = normalizeIsoString(raw.createdAt, fallbackIso);
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);

  return {
    entry: {
      id,
      title,
      category,
      series,
      prompt,
      negativePrompt,
      prefixPrompt,
      suffixPrompt,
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

export function isSafeSessionId(value) {
  if (typeof value !== 'string') return false;
  if (!value || value === '.' || value === '..') return false;
  if (value.includes('..') || value.includes('/') || value.includes('\\')) {
    return false;
  }
  return SAFE_SESSION_ID_PATTERN.test(value);
}

export function validatePushDocument(raw, fallbackIso, scope = '') {
  if (!raw || typeof raw !== 'object') {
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
    doc: {
      docKey,
      payloadJson,
      blobHashesJson: JSON.stringify(blobHashes),
      updatedAt,
      deletedAt,
    },
  };
}

export function validateAndNormalizePromptEntries(rawEntries, serverNow) {
  const result = validateAndDeduplicateItems(rawEntries, {
    validate: (item) => {
      const checked = validatePushEntry(item, serverNow);
      return checked.error
        ? { error: checked.error }
        : { value: checked.entry };
    },
    getKey: (entry) => entry.id,
  });
  return result.error ? { error: result.error } : { entries: result.items };
}

export function validateAndNormalizeDocuments(rawDocs, serverNow, scope = '') {
  const result = validateAndDeduplicateItems(rawDocs, {
    validate: (item) => {
      const checked = validatePushDocument(item, serverNow, scope);
      return checked.error ? { error: checked.error } : { value: checked.doc };
    },
    getKey: (doc) => doc.docKey,
  });
  return result.error ? { error: result.error } : { docs: result.items };
}

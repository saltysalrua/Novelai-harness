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
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed)
      ? parsed
      : {};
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
  if (!Array.isArray(rawList)) return [];
  const out = [];
  const seen = new Set();
  for (let i = 0; i < rawList.length && out.length < 512; i++) {
    const h = sanitizeOptionalHash(rawList[i]);
    if (h && !seen.has(h)) {
      seen.add(h);
      out.push(h);
    }
  }
  return out;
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
    const rawType =
      typeof item.type === 'string' ? item.type.trim() : 'character&style';
    const type =
      rawType === 'outfit'
        ? 'costume'
        : allowedTypes.has(rawType)
          ? rawType
          : 'character&style';
    const id =
      typeof item.id === 'string' && item.id.trim()
        ? item.id.trim().slice(0, 128)
        : `ref_${i}`;
    const fileName =
      typeof item.fileName === 'string' && item.fileName.trim()
        ? item.fileName.trim().slice(0, 200)
        : null;
    const strength = Number.isFinite(Number(item.strength))
      ? Number(item.strength)
      : 1.0;
    const fidelity = Number.isFinite(Number(item.fidelity))
      ? Number(item.fidelity)
      : 1.0;
    const informationExtracted = Number.isFinite(
      Number(item.informationExtracted),
    )
      ? Number(item.informationExtracted)
      : 1.0;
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
      strength,
      fidelity,
      informationExtracted,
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
    const encodingsByModel = {};
    if (
      item.encodingsByModel &&
      typeof item.encodingsByModel === 'object' &&
      !Array.isArray(item.encodingsByModel)
    ) {
      for (const [k, v] of Object.entries(item.encodingsByModel)) {
        const key = String(k).trim();
        const val = typeof v === 'string' ? v.trim() : '';
        if (key && val) {
          encodingsByModel[key] = val;
        }
      }
    }
    const encodedInfoExtractedByModel = {};
    if (
      item.encodedInfoExtractedByModel &&
      typeof item.encodedInfoExtractedByModel === 'object' &&
      !Array.isArray(item.encodedInfoExtractedByModel)
    ) {
      for (const [k, v] of Object.entries(item.encodedInfoExtractedByModel)) {
        const key = String(k).trim();
        const num = Number(v);
        if (key && Number.isFinite(num)) {
          encodedInfoExtractedByModel[key] = num;
        }
      }
    }
    if (!rawImageHash && Object.keys(encodingsByModel).length === 0) continue;
    const id =
      typeof item.id === 'string' && item.id.trim()
        ? item.id.trim().slice(0, 128)
        : `vibe_${i}`;
    const displayName =
      typeof item.displayName === 'string' && item.displayName.trim()
        ? item.displayName.trim().slice(0, 200)
        : 'Vibe';
    const rawSource =
      typeof item.sourceType === 'string' ? item.sourceType.trim() : 'rawImage';
    const sourceType = allowedSources.has(rawSource) ? rawSource : 'rawImage';
    const strength = Number.isFinite(Number(item.strength))
      ? Number(item.strength)
      : 0.6;
    const rawInfo = Number(item.informationExtracted);
    const informationExtracted = Number.isFinite(rawInfo)
      ? Math.min(1.0, Math.max(0.01, rawInfo))
      : 1.0;
    out.push({
      id,
      displayName,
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
      strength,
      informationExtracted,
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
    const prompt = typeof item.prompt === 'string' ? item.prompt.trim() : '';
    if (!prompt) continue;
    const name =
      typeof item.name === 'string' ? item.name.trim().slice(0, 120) : '';
    const negativePrompt =
      typeof item.negativePrompt === 'string' ? item.negativePrompt.trim() : '';
    out.push({
      ...(name ? { name } : {}),
      prompt,
      ...(negativePrompt ? { negativePrompt } : {}),
    });
  }
  return out;
}

export function sanitizeLinkedEntryIds(rawList) {
  if (!Array.isArray(rawList)) return [];
  const out = [];
  const seen = new Set();
  for (let i = 0; i < rawList.length && out.length < 64; i++) {
    const raw = rawList[i];
    if (typeof raw !== 'string') continue;
    const id = raw.trim().slice(0, 200);
    if (id && !seen.has(id)) {
      seen.add(id);
      out.push(id);
    }
  }
  return out;
}

export function validatePushEntry(raw, fallbackIso) {
  if (!raw || typeof raw !== 'object') {
    return { error: '条目必须是 JSON 对象' };
  }
  const id = typeof raw.id === 'string' ? raw.id.trim() : '';
  if (!id || id.length > 200) {
    return { error: '条目 id 无效' };
  }
  const deletedAt =
    raw.deletedAt !== null &&
    raw.deletedAt !== undefined &&
    String(raw.deletedAt).trim() !== ''
      ? normalizeIsoString(raw.deletedAt, fallbackIso)
      : null;

  const title = typeof raw.title === 'string' ? raw.title : '';
  const category =
    typeof raw.category === 'string' && raw.category.trim()
      ? raw.category.trim()
      : '其他';
  const series =
    deletedAt === null && typeof raw.series === 'string'
      ? raw.series.trim().slice(0, 120)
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
  const docKey = typeof raw.docKey === 'string' ? raw.docKey.trim() : '';
  if (!docKey || docKey.length > 200) {
    return { error: '文档 docKey 无效' };
  }
  const deletedAt =
    raw.deletedAt !== null &&
    raw.deletedAt !== undefined &&
    String(raw.deletedAt).trim() !== ''
      ? normalizeIsoString(raw.deletedAt, fallbackIso)
      : null;
  const updatedAt = normalizeIsoString(raw.updatedAt, fallbackIso);
  const payloadObj =
    deletedAt === null &&
    raw.payload &&
    typeof raw.payload === 'object' &&
    !Array.isArray(raw.payload)
      ? raw.payload
      : {};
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
  const dedupById = new Map();
  for (const item of rawEntries) {
    const checked = validatePushEntry(item, serverNow);
    if (checked.error) {
      return { error: checked.error };
    }
    dedupById.set(checked.entry.id, checked.entry);
  }
  return { entries: Array.from(dedupById.values()) };
}

export function validateAndNormalizeDocuments(rawDocs, serverNow, scope = '') {
  const dedupByKey = new Map();
  for (const item of rawDocs) {
    const checked = validatePushDocument(item, serverNow, scope);
    if (checked.error) {
      return { error: checked.error };
    }
    dedupByKey.set(checked.doc.docKey, checked.doc);
  }
  return { docs: Array.from(dedupByKey.values()) };
}

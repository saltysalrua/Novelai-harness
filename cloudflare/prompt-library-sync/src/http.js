import { CORS_HEADERS } from './constants.js';

export function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...CORS_HEADERS,
    },
  });
}

export function errorResponse(message, status = 400, code = 'BAD_REQUEST') {
  return jsonResponse({ ok: false, error: message, code }, status);
}

export async function readJsonBody(request) {
  try {
    return { body: await request.json(), error: null };
  } catch {
    return {
      body: null,
      error: errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON'),
    };
  }
}

export function isValidSha256(value) {
  return typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
}

export function normalizeNamespace(raw) {
  const value = (typeof raw === 'string' ? raw : '').trim();
  if (!value) return 'default';
  if (value.length > 64 || !/^[a-zA-Z0-9._-]+$/.test(value)) {
    return null;
  }
  return value;
}

export function parseTimestampMs(iso) {
  if (typeof iso !== 'string' || !iso.trim()) return null;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? ms : null;
}

export function normalizeIsoString(raw, fallbackIso) {
  const ms = parseTimestampMs(raw);
  if (ms === null) return fallbackIso;
  return new Date(ms).toISOString();
}

export async function timingSafeTokenEqual(expected, actual) {
  const encoder = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    crypto.subtle.digest('SHA-256', encoder.encode(actual)),
  ]);
  const bytesA = new Uint8Array(hashA);
  const bytesB = new Uint8Array(hashB);
  let diff = expected.length ^ actual.length;
  for (let i = 0; i < bytesA.length; i++) {
    diff |= bytesA[i] ^ bytesB[i];
  }
  return diff === 0;
}

export async function authorize(request, env) {
  const configuredToken =
    typeof env.SYNC_TOKEN === 'string' ? env.SYNC_TOKEN.trim() : '';
  if (!configuredToken) {
    return errorResponse(
      'Worker 未配置 SYNC_TOKEN Secret，请先执行 wrangler secret put SYNC_TOKEN',
      500,
      'SERVER_NOT_CONFIGURED',
    );
  }
  const authHeader = request.headers.get('Authorization') || '';
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    return errorResponse('缺少有效的 Bearer Token', 401, 'UNAUTHORIZED');
  }
  const incomingToken = match[1].trim();
  const ok = await timingSafeTokenEqual(configuredToken, incomingToken);
  if (!ok) {
    return errorResponse('同步密钥验证失败', 401, 'UNAUTHORIZED');
  }
  return null;
}

export async function sha256Hex(buffer) {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  const bytes = new Uint8Array(digest);
  let hex = '';
  for (let i = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex;
}

export function bytesToBase64(bytes) {
  let binary = '';
  const sliceSize = 0x8000;
  for (let i = 0; i < bytes.length; i += sliceSize) {
    const slice = bytes.subarray(i, i + sliceSize);
    binary += String.fromCharCode(...slice);
  }
  return btoa(binary);
}

export function base64ToBytes(b64) {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

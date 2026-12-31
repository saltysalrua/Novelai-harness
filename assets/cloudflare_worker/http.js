import { CORS_HEADERS } from './constants.js';

/**
 * @typedef {Object} D1Result
 * @property {Array<Record<string, unknown>>} [results]
 * @property {boolean} [success]
 * @property {Record<string, unknown>} [meta]
 */

/**
 * @typedef {Object} D1PreparedStatement
 * @property {(...values: unknown[]) => D1PreparedStatement} bind
 * @property {() => Promise<Record<string, unknown> | null>} first
 * @property {() => Promise<D1Result>} all
 * @property {() => Promise<D1Result>} run
 */

/**
 * @typedef {Object} D1Database
 * @property {(query: string) => D1PreparedStatement} prepare
 * @property {(statements: D1PreparedStatement[]) => Promise<D1Result[]>} batch
 */

/**
 * @typedef {Object} WorkerEnv
 * @property {D1Database} DB
 * @property {string} [SYNC_TOKEN]
 */

/**
 * @typedef {Object} NodeBufferLike
 * @property {(input: ArrayBufferLike, byteOffset?: number, length?: number) => { toString: (encoding: string) => string }} from
 */

/**
 * @typedef {Uint8Array & { toBase64?: () => string }} NativeBase64Uint8Array
 */

/**
 * @typedef {Uint8ArrayConstructor & { fromBase64?: (input: string) => Uint8Array }} NativeBase64Uint8ArrayCtor
 */

const BASE64_ALPHABET =
  'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** @type {Int16Array} */
const BASE64_DECODE_TABLE = (() => {
  const table = new Int16Array(128).fill(-1);
  for (let i = 0; i < BASE64_ALPHABET.length; i++) {
    table[BASE64_ALPHABET.charCodeAt(i)] = i;
  }
  return table;
})();

/**
 * Builds a JSON HTTP response from a pre-serialized JSON string.
 * @param {string} jsonBody
 * @param {number} [status=200]
 * @returns {Response}
 */
export function rawJsonResponse(jsonBody, status = 200) {
  return new Response(jsonBody, {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...CORS_HEADERS,
    },
  });
}

/**
 * Builds a JSON HTTP response by serializing `data`.
 * @param {unknown} data
 * @param {number} [status=200]
 * @returns {Response}
 */
export function jsonResponse(data, status = 200) {
  return rawJsonResponse(JSON.stringify(data), status);
}

/**
 * Builds a standardized JSON error response.
 * @param {string} message
 * @param {number} [status=400]
 * @param {string} [code='BAD_REQUEST']
 * @returns {Response}
 */
export function errorResponse(message, status = 400, code = 'BAD_REQUEST') {
  return jsonResponse({ ok: false, error: message, code }, status);
}

/**
 * Parses a JSON request body or returns a 400 INVALID_JSON error response.
 * @param {Request} request
 * @returns {Promise<{ body: Record<string, unknown>, error: null } | { body: null, error: Response }>}
 */
export async function readJsonBody(request) {
  try {
    const parsed = /** @type {unknown} */ (await request.json());
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return {
        body: null,
        error: errorResponse('请求体必须是合法 JSON 对象', 400, 'INVALID_JSON'),
      };
    }
    return {
      body: /** @type {Record<string, unknown>} */ (parsed),
      error: null,
    };
  } catch {
    return {
      body: null,
      error: errorResponse('请求体必须是合法 JSON', 400, 'INVALID_JSON'),
    };
  }
}

/**
 * Checks whether a value is a lowercase 64-character SHA-256 hex digest.
 * @param {unknown} value
 * @returns {value is string}
 */
export function isValidSha256(value) {
  return typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
}

/**
 * Validates and normalizes a sync namespace (defaults to `'default'`).
 * @param {unknown} raw
 * @returns {string | null}
 */
export function normalizeNamespace(raw) {
  const value = (typeof raw === 'string' ? raw : '').trim();
  if (!value) return 'default';
  if (value.length > 64 || !/^[a-zA-Z0-9._-]+$/.test(value)) {
    return null;
  }
  return value;
}

/**
 * Parses an ISO-8601 timestamp string into epoch milliseconds.
 * @param {unknown} iso
 * @returns {number | null}
 */
export function parseTimestampMs(iso) {
  if (typeof iso !== 'string' || !iso.trim()) return null;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? ms : null;
}

/**
 * Normalizes a timestamp into canonical UTC ISO-8601 format, falling back to `fallbackIso`.
 * @param {unknown} raw
 * @param {string} fallbackIso
 * @returns {string}
 */
export function normalizeIsoString(raw, fallbackIso) {
  const ms = parseTimestampMs(raw);
  if (ms === null) return fallbackIso;
  return new Date(ms).toISOString();
}

/**
 * Constant-time SHA-256 comparison for bearer tokens.
 * @param {string} expected
 * @param {string} actual
 * @returns {Promise<boolean>}
 */
async function timingSafeTokenEqual(expected, actual) {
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

/**
 * Validates the `Authorization: Bearer <token>` header against `env.SYNC_TOKEN`.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response | null>}
 */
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

/**
 * Computes the lowercase hexadecimal SHA-256 digest of a binary buffer.
 * @param {BufferSource} buffer
 * @returns {Promise<string>}
 */
export async function sha256Hex(buffer) {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  const bytes = new Uint8Array(digest);
  let hex = '';
  for (let i = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex;
}

/**
 * Table-driven pure JS Base64 encoder fallback without spread or `String.fromCharCode` per byte.
 * @param {Uint8Array} bytes
 * @returns {string}
 */
export function bytesToBase64Fallback(bytes) {
  const len = bytes.length;
  if (len === 0) return '';
  const fullTriplets = len - (len % 3);
  const chunkSize = 16383; // multiple of 3 for chunked string building
  /** @type {string[]} */
  const parts = [];

  for (let offset = 0; offset < fullTriplets; offset += chunkSize) {
    const end = Math.min(offset + chunkSize, fullTriplets);
    let chunk = '';
    for (let i = offset; i < end; i += 3) {
      const n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
      chunk +=
        BASE64_ALPHABET[(n >>> 18) & 63] +
        BASE64_ALPHABET[(n >>> 12) & 63] +
        BASE64_ALPHABET[(n >>> 6) & 63] +
        BASE64_ALPHABET[n & 63];
    }
    parts.push(chunk);
  }

  const rem = len - fullTriplets;
  if (rem === 1) {
    const n = bytes[fullTriplets] << 16;
    parts.push(
      `${BASE64_ALPHABET[(n >>> 18) & 63]}${BASE64_ALPHABET[(n >>> 12) & 63]}==`,
    );
  } else if (rem === 2) {
    const n = (bytes[fullTriplets] << 16) | (bytes[fullTriplets + 1] << 8);
    parts.push(
      `${BASE64_ALPHABET[(n >>> 18) & 63]}${BASE64_ALPHABET[(n >>> 12) & 63]}${BASE64_ALPHABET[(n >>> 6) & 63]}=`,
    );
  }

  return parts.length === 1 ? parts[0] : parts.join('');
}

/**
 * Table-driven pure JS Base64 decoder fallback without `atob`/`charCodeAt` binary strings.
 * @param {string} b64
 * @returns {Uint8Array<ArrayBuffer>}
 */
export function base64ToBytesFallback(b64) {
  const len = b64.length;
  if (len === 0) return new Uint8Array(0);

  let padding = 0;
  if (b64.charCodeAt(len - 1) === 61) padding++;
  if (len >= 2 && b64.charCodeAt(len - 2) === 61) padding++;

  const validLen = len - padding;
  const outLen = Math.floor((len * 3) / 4) - padding;
  const out = new Uint8Array(Math.max(0, outLen));

  let outIdx = 0;
  let i = 0;
  const fullGroups = validLen - (validLen % 4);
  for (; i < fullGroups; i += 4) {
    const a = BASE64_DECODE_TABLE[b64.charCodeAt(i) & 127];
    const b = BASE64_DECODE_TABLE[b64.charCodeAt(i + 1) & 127];
    const c = BASE64_DECODE_TABLE[b64.charCodeAt(i + 2) & 127];
    const d = BASE64_DECODE_TABLE[b64.charCodeAt(i + 3) & 127];
    const n = (a << 18) | (b << 12) | (c << 6) | d;
    out[outIdx++] = (n >>> 16) & 255;
    out[outIdx++] = (n >>> 8) & 255;
    out[outIdx++] = n & 255;
  }

  const rem = validLen - fullGroups;
  if (rem === 2) {
    const a = BASE64_DECODE_TABLE[b64.charCodeAt(i) & 127];
    const b = BASE64_DECODE_TABLE[b64.charCodeAt(i + 1) & 127];
    out[outIdx++] = ((a << 2) | (b >>> 4)) & 255;
  } else if (rem === 3) {
    const a = BASE64_DECODE_TABLE[b64.charCodeAt(i) & 127];
    const b = BASE64_DECODE_TABLE[b64.charCodeAt(i + 1) & 127];
    const c = BASE64_DECODE_TABLE[b64.charCodeAt(i + 2) & 127];
    const n = (a << 18) | (b << 12) | (c << 6);
    out[outIdx++] = (n >>> 16) & 255;
    out[outIdx++] = (n >>> 8) & 255;
  }

  return out;
}

/**
 * Encodes a `Uint8Array` into standard Base64, preferring native V8 `Uint8Array.prototype.toBase64`
 * and `Buffer.from` before falling back to the table-driven encoder.
 * @param {Uint8Array} bytes
 * @returns {string}
 */
export function bytesToBase64(bytes) {
  const nativeBytes = /** @type {NativeBase64Uint8Array} */ (bytes);
  if (typeof nativeBytes.toBase64 === 'function') {
    return nativeBytes.toBase64();
  }
  const nodeBuffer = /** @type {{ Buffer?: NodeBufferLike }} */ (globalThis)
    .Buffer;
  if (nodeBuffer && typeof nodeBuffer.from === 'function') {
    return nodeBuffer
      .from(bytes.buffer, bytes.byteOffset, bytes.byteLength)
      .toString('base64');
  }
  return bytesToBase64Fallback(bytes);
}

/**
 * Decodes a standard Base64 string into a `Uint8Array`, preferring native V8 `Uint8Array.fromBase64`
 * and `Buffer.from` before falling back to the table-driven decoder.
 * @param {string} b64
 * @returns {Uint8Array<ArrayBuffer>}
 */
export function base64ToBytes(b64) {
  const nativeCtor = /** @type {NativeBase64Uint8ArrayCtor} */ (Uint8Array);
  if (typeof nativeCtor.fromBase64 === 'function') {
    return /** @type {Uint8Array<ArrayBuffer>} */ (nativeCtor.fromBase64(b64));
  }
  const nodeBuffer =
    /** @type {{ Buffer?: { from: (input: string, encoding: string) => Uint8Array<ArrayBuffer> } }} */ (
      globalThis
    ).Buffer;
  if (nodeBuffer && typeof nodeBuffer.from === 'function') {
    const buf = nodeBuffer.from(b64, 'base64');
    return new Uint8Array(buf.buffer, buf.byteOffset, buf.byteLength);
  }
  return base64ToBytesFallback(b64);
}

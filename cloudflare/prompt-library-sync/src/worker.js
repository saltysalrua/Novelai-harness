/**
 * NovelAI Harness 全域云同步 Cloudflare Worker (Free Tier + D1, Protocol v2)
 *
 * 特性：
 * - 零绑卡免费方案：仅依赖 Cloudflare Workers (100k req/天) + D1 SQLite (5GB 免费空间)
 * - 极致省额度批量协议：POST /api/v2/sync/pull 与 /api/v2/sync/push 单次请求覆盖全部已选模块，
 *   按 sync_scope_meta revision 零读短路，无变更时全模块检查仅耗 1 次 Worker 请求与极少 D1 行读
 * - 通用 SHA-256 内容寻址去重块存储（每块 256 KiB），同时承载预览图、参考图、技能包文件、
 *   水印图、会话图片与 gzip 向量包，并统一参与孤儿 GC
 * - 100% 向后兼容 v1 词库接口 (/api/sync, /api/sync/push, /api/images/*) 与自动表结构迁移
 * - Bearer Token 鉴权 (常量时间 SHA-256 比较，未配置 SYNC_TOKEN 时拒绝服务)
 */

import {
  handleBlobCheck,
  handleBlobGc,
  handleBlobGet,
  handleBlobPut,
} from './blobs.js';
import { CORS_HEADERS } from './constants.js';
import { authorize, errorResponse } from './http.js';
import {
  handleGetSync,
  handleHealth,
  handlePushSync,
} from './sync_v1_handlers.js';
import { handleV2Pull } from './sync_v2_pull.js';
import { handleV2Push } from './sync_v2_push.js';

/**
 * @typedef {import('./http.js').WorkerEnv} WorkerEnv
 */

/**
 * Routes an authenticated HTTP request to the matching v1, v2, or blob handler.
 * @param {Request} request
 * @param {WorkerEnv} env
 * @returns {Promise<Response>}
 */
export async function handleRequest(request, env) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  const authError = await authorize(request, env);
  if (authError) return authError;

  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';

  if (request.method === 'GET' && path === '/api/health') {
    return handleHealth(url, env);
  }
  if (request.method === 'GET' && path === '/api/sync') {
    return handleGetSync(url, env);
  }
  if (request.method === 'POST' && path === '/api/sync/push') {
    return handlePushSync(request, env);
  }
  if (request.method === 'POST' && path === '/api/v2/sync/pull') {
    return handleV2Pull(request, env);
  }
  if (request.method === 'POST' && path === '/api/v2/sync/push') {
    return handleV2Push(request, env);
  }
  if (
    request.method === 'POST' &&
    (path === '/api/images/check' || path === '/api/blobs/check')
  ) {
    return handleBlobCheck(request, env);
  }
  if (
    request.method === 'POST' &&
    (path === '/api/images/gc' || path === '/api/blobs/gc')
  ) {
    return handleBlobGc(env);
  }

  const blobRouteMatch = path.match(
    /^\/api\/(images|blobs)\/([a-fA-F0-9]{64})$/,
  );
  if (blobRouteMatch) {
    const isImageEndpoint = blobRouteMatch[1] === 'images';
    const hash = blobRouteMatch[2];
    if (request.method === 'PUT') {
      return handleBlobPut(hash, request, env, { isImageEndpoint });
    }
    if (request.method === 'GET') {
      return handleBlobGet(hash, env);
    }
  }

  return errorResponse('未找到对应接口', 404, 'NOT_FOUND');
}

/** @type {{ fetch: (request: Request, env: WorkerEnv) => Promise<Response> }} */
export default {
  async fetch(request, env) {
    try {
      return await handleRequest(request, env);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      return errorResponse(`服务器内部错误: ${message}`, 500, 'INTERNAL_ERROR');
    }
  },
};

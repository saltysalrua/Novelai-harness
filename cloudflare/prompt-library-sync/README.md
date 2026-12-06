# NovelAI Harness 全域云同步后端 (Cloudflare Workers + D1, Protocol v2)

完全基于 Cloudflare **免费额度（无需绑卡）** 构建：
- **Workers Free**：每天 100,000 次免费请求
- **D1 Free**：5 GB 免费 SQLite 存储空间（承载词库、待整理区、预设/工具/技能包、通用偏好、月度账单、供应商档案、会话历史、语义向量缓存以及 SHA-256 去重分块文件）

---

## 省额度设计亮点

- **批量接口**：`POST /api/v2/sync/pull` 与 `POST /api/v2/sync/push` 单次 HTTP 请求即可处理全部已勾选模块，彻底杜绝 N+1 轮询。
- **零读短路**：拉取时仅读取 `sync_meta` / `sync_scope_meta` 版本号，未变更模块直接跳过业务表查询，无变动检查仅消耗 **1 次 Worker 请求**。
- **紧凑分桶**：偏好/档案整包 1 行、账单按 `YYYY-MM` 月份分桶、词库向量按 `model_key` gzip 打包成 1 个去重 Blob，极大降低 D1 读写行数。
- **零手动迁移**：线上旧版 v1 数据库只需重新执行 `npm run deploy`，Worker 首次请求时会自动补齐 `sync_entries` 新列并创建 `sync_scope_meta` / `sync_documents` 表。

---

## 快速部署 / 升级

```bash
cd cloudflare/prompt-library-sync
npm install
npx wrangler login
# 首次部署需先创建 D1 并初始化表结构：
# npx wrangler d1 create prompt_library_sync
# npm run db:init:remote
# npx wrangler secret put SYNC_TOKEN
npm run deploy
```

> 如果是从旧版 v1 升级，直接执行 `npm run deploy` 即可，无需手动改表。

---

## API 一览

所有 `/api/*` 请求均需携带 `Authorization: Bearer <SYNC_TOKEN>`：

| 方法与路径 | 用途 |
|---|---|
| `GET /api/health?namespace=default` | 健康检查、v2 协议版本与能力声明、各模块统计与存储占用 |
| `POST /api/v2/sync/pull` | 多模块批量增量拉取（按 `cursors` 零读短路未变化模块） |
| `POST /api/v2/sync/push` | 多模块批量增量合并 (`merge`) 或覆盖 (`replace`) |
| `POST /api/blobs/check` | 批量检查 SHA-256 二进制/图片哈希是否已存在于云端（兼容 `/api/images/check`） |
| `PUT /api/blobs/:hash` | 上传缺失文件（校验 SHA-256，256 KiB 分块入库，兼容 `/api/images/:hash`） |
| `GET /api/blobs/:hash` | 下载文件原始字节流（带不可变缓存头，兼容 `/api/images/:hash`） |
| `POST /api/blobs/gc` | 统一清理未被任何有效词条或文档引用的孤儿块（兼容 `/api/images/gc`） |
| `GET /api/sync` / `POST /api/sync/push` | v1 词库接口（100% 向后兼容） |

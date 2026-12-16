# NovelAI Harness 云同步后端（Cloudflare Workers + D1，v2）

基于 Cloudflare 免费套餐（无需绑卡）即可部署：
- **Workers Free**：每天 100,000 次请求
- **D1 Free**：5 GB SQLite 存储空间（用于存储词库、待整理区、预设/工具/技能包、通用偏好、月度账单、供应商档案、会话历史、语义向量缓存及 SHA-256 去重分块文件）

## 存储与请求设计

- **批量同步**：`POST /api/v2/sync/pull` 与 `POST /api/v2/sync/push` 单次请求处理全部勾选模块，避免按模块拆分多次轮询。
- **版本号短路**：拉取时先查 `sync_meta` / `sync_scope_meta`，未变更的模块直接跳过业务表读取，无更新检查只消耗 1 次请求。
- **分桶打包**：偏好与档案按整包存储、账单按 `YYYY-MM` 分桶、词库向量按 `model_key` gzip 打包为单个去重 Blob，减少 D1 读写行数。
- **自动建表升级**：从旧版 v1 升级只需重新执行 `npm run deploy`，Worker 首次请求时会自动补齐 `sync_entries` 新列并创建 `sync_scope_meta` / `sync_documents`。

## 部署与升级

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

> 从旧版 v1 升级直接运行 `npm run deploy` 即可，无需手动改表。

## 接口列表

所有 `/api/*` 请求均需携带 `Authorization: Bearer <SYNC_TOKEN>`：

| 方法与路径 | 用途 |
| :--- | :--- |
| `GET /api/health?namespace=default` | 健康检查、v2 协议版本与能力声明、各模块统计与存储占用 |
| `POST /api/v2/sync/pull` | 多模块批量增量拉取（按 `cursors` 跳过未变更模块） |
| `POST /api/v2/sync/push` | 多模块批量增量合并（`merge`）或覆盖（`replace`） |
| `POST /api/blobs/check` | 批量检查 SHA-256 文件哈希是否已存在（兼容 `/api/images/check`） |
| `PUT /api/blobs/:hash` | 上传缺失文件（校验 SHA-256，256 KiB 分块入库，兼容 `/api/images/:hash`） |
| `GET /api/blobs/:hash` | 下载原始字节流（带不可变缓存头，兼容 `/api/images/:hash`） |
| `POST /api/blobs/gc` | 清理不再被引用的孤儿分块（兼容 `/api/images/gc`） |
| `GET /api/sync` / `POST /api/sync/push` | v1 词库接口（向后兼容） |

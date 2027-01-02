# SaltToast — 系统架构设计

本文档作为 **SaltToast** 的架构单一事实源，记录系统分层、模块边界、核心子系统数据流与工程不变量（Invariants）。LLM Prompt Cache 细则见独立文档 [LLM_CACHING.md](./LLM_CACHING.md)。

---

## 1. 系统分层架构 (Layered Architecture)

项目采用 **Core Harness**、**Data Layer** 与 **UI Presentation Layer** 三层架构，依赖严格单向（`UI → Core`、`UI → Data`），`lib/core/` 零 `lib/data/`、`package:flutter/` 与 `dart:ui` 依赖：

```mermaid
graph TD
    subgraph UI ["表现层 (UI Layer - MVVM)"]
        StudioView["StudioView (宽屏三栏 / 窄屏双舞台)"]
        Settings["SettingsDialog (十栏设置中枢 + SettingsController)"]
        DesignSys["视觉与触觉体系 (AppTheme / AppTokens / AppOpacity / AppMotion / AppHaptics)"]
        VM["StudioViewModel (薄协调器 + 10 Scoped 领域控制器 + 底层状态总线)"]
    end

    subgraph Core ["核心运行时 (Core Harness Layer)"]
        Harness["AgentHarness (事件流调度 / 并发工具 / 队列纠偏 / 溢出重试)"]
        Compaction["Context Compaction (后台单飞压缩 + ContextMemory)"]
        Providers["LlmProviderFactory (OpenAI Chat / Responses / Anthropic / Gemini Interactions)"]
        Tools["Agent Tools & CodeMode (按需展开 Schema + 管道编排)"]
        Skills["Skills System (SKILL.md 渐进式披露)"]
        MCP["MCP 子系统 (Streamable HTTP / Stdio)"]
        VisionCodec["vision_image_codec (compressVisionImage / 最长边 1024 JPEG 85)"]
    end

    subgraph Data ["数据与服务层 (Data Layer)"]
        NovelAi["NovelAiRepository & NovelAiService (并发锁 / 计费 / 缓存 / 管线)"]
        Inpaint["InpaintService (1MP 潜空间超采样 / 量化蒙版 / 无损回贴)"]
        Export["WatermarkService & 存储服务 (可见水印 / 元数据 / DCT 盲水印 / MediaStore)"]
        TagDict["TagDictionaryService (SQLite + FTS5 离线词库 + 分词器)"]
        Vector["语义检索与 Rerank (Danbooru .nhvec / 词库 Int8 SQLite / RRF)"]
        CloudSync["CloudSyncService & CloudSyncCrypto (Cloudflare Workers + D1 v2 / E2EE)"]
        External["外部集成 (ComfyUI Bridge / AnySearch / AI 整图编辑 / Windows RTX VSR)"]
        Storage["ConfigService / SessionLogService / UsageLedgerService"]
    end

    UI --> Core
    UI --> Data
```

---

## 2. 模块边界与目录职责

代码库采用按层级与业务域切分的目录结构（只维护目录与关键入口边界，避免逐文件清单失真）：

| 层级 / 子域 | 目录 / 入口 | 核心入口类或文件 | 职责与边界 |
| :--- | :--- | :--- | :--- |
| **应用入口与原生桥** | `lib/main.dart`<br>`windows/runner/`<br>`android/` | `main.dart`<br>`rtx_upscale.cpp`<br>`MainActivity` | 跨平台初始化、桌面窗口托管与根主题装配；Windows 原生 RTX VSR 独立进程；Android MediaStore / SAF / 剪贴板平台通道 |
| **静态资产与本地化** | `assets/`<br>`assets/cloudflare_worker/`<br>`lib/l10n/` | `danbooru.tsv.gz`<br>`assets/tokenizers/`<br>`assets/cloudflare_worker/`<br>`AppLocalizations` | Gzip 压缩离线 Danbooru 词表、T5 SentencePiece 与 Qwen3.5 BPE 词表、内置 Cloudflare Worker 同步打包资产、多语言 ARB 资源 |
| **云同步后端** | `cloudflare/prompt-library-sync/` | `src/worker.js`<br>`src/sync_push_plan.js`<br>`src/sync_v1_handlers.js`<br>`src/sync_v2_pull.js`<br>`src/sync_v2_push.js`<br>`src/blobs.js` | Cloudflare Workers + D1 SQLite 后端；提供 v2 批量拉推、revision 短路与 SHA-256 分块 Blob 去重存储（兼容 v1） |
| **Core: Agent 运行时与网络** | `lib/core/harness/`<br>`lib/core/network/` | `AgentHarness`<br>`HarnessToolExecutor`<br>`HarnessInputQueue`<br>`HarnessRetryPolicy`<br>`HttpProxyResolver` | 纯 Dart 事件流驱动调度器与 HTTP 代理探测解析（`http_proxy_resolver.dart`）；包含单飞后台压缩（`agent_compaction.dart`）、上下文记忆（`ContextMemory`）、中段缓存锚点（`HarnessMidConversationAnchor`）与会话落盘抽象 |
| **Core: 多协议 LLM** | `lib/core/harness/providers/` | `LlmProviderFactory`<br>`OpenAiCompatibleProvider`<br>`GoogleInteractionsProvider` | 统一装配 OpenAI Chat、OpenAI Responses、Anthropic Messages 与 Google Gemini Interactions 四协议；含 `ProviderHttpTransport`、跨模型清洗 `message_transformer.dart`、溢出检测 `context_overflow.dart`、`PromptToolCodec` 与 `EndpointCapabilityCache` |
| **Core: 工具 / 技能 / 预设** | `lib/core/harness/tools/`<br>`.../skills/`, `.../presets/` | `ToolRegistry`<br>`SkillRegistry`<br>`AgentPreset` | 20+ 内置绘图/修复/批注/词库/搜索/CodeMode 编排工具、`compressVisionImage`（`VisionImagePayload`）、标准技能包注册与预设权限白名单 |
| **Core: MCP 扩展** | `lib/core/harness/mcp/` | `McpManager`<br>`HttpMcpClient`<br>`StdioMcpClient`<br>`LocalMcpServer` | 跨平台 Streamable HTTP/SSE 与桌面端 Stdio MCP 客户端、本地回环 MCP 服务端（`local_mcp_server.dart`）、多服务连接生命周期及 `McpAgentTool` 适配 |
| **Data: 领域模型与仓储** | `lib/data/models/`<br>`lib/data/repositories/` | `AppConfig`<br>`NaiGenerationParams`<br>`harness_ui_models.dart`<br>`NovelAiRepository`<br>`BoardLayoutStore` | 强类型不可变领域模型与 UI 安全消费的 Harness 纯数据出口；图片历史索引、原图 LRU 缓存、缩略图与生成/修复/超分仓储管线；大画布布局独立持久化 |
| **Data: 生图 / 修复 / 导出** | `lib/data/services/` | `NovelAiService`<br>`AnlasCalculator`<br>`InpaintService`<br>`WatermarkService`<br>`ImageFileStore` | 官方 HTTP 通信与全局并发锁、计费单一事实源、精准参考与 Vibe 预处理、潜空间修复合成、导出管道、命名宏与无覆盖落盘、Android 存储探测与 MediaStore |
| **Data: 词库 / 分词 / 向量** | `lib/data/services/`<br>`.../tokenizers/` | `TagDictionaryService`<br>`PromptAstEngine`<br>`PromptTokenCounterService`<br>`DanbooruVectorIndexService`<br>`PromptLibraryVectorService` | SQLite + FTS5 离线词库、提示词 AST 与真分词计数、本地量化语义向量（`.nhvec` 与 SQLite Int8）、`EmbeddingService`、`RerankService` 与 `VectorQuantizer` |
| **Data: 云同步与配置账本** | `lib/data/services/cloud_sync/`<br>`.../config/`, `.../prompt_library/` | `CloudSyncService`<br>`CloudSyncCrypto`<br>`CloudflareWorkerDeployService`<br>`ConfigService`<br>`SessionLogService`<br>`UsageLedgerService` | 全域云同步 v2 两阶段计划/应用、E2EE 加解密与 Cloudflare Worker 一键部署/升级服务；全局配置串行写队列与密钥边界 `SecretStore`；Pi JSONL 会话日志（id/parentId 树形分支：编辑/回溯只移动叶子不删条目，版本按最近消息祖先分组，可从任意消息分叉为新会话，叶子指针与分支检查点随 `.context.json` 持久化）与 Token 用量账本 |
| **Data: 工作区沙箱与媒体桥** | `lib/data/services/workspace/`<br>`lib/data/tools/workspace/` | `WorkspaceSandboxService`<br>`WorkspaceMediaService`<br>`WorkspaceFilesTool`<br>`WorkspaceExecTool` | 工作区路径边界校验与跨平台文件/命令执行、桌面端 ffmpeg 与 Android 原生通道视频抽帧与音频转码桥接 |
| **Data: 外部集成服务** | `lib/data/services/` | `ComfyUiService`<br>`AnySearchService`<br>`ImageEditService`<br>`RtxUpscaleService` | ComfyUI PromptToolkit Bridge、AnySearch 联网搜索、外部多模态整图重绘、Windows RTX VSR 本地放大与技能包托管 `SkillPackageService` |
| **UI Core: 设计系统与原子件** | `lib/ui/core/theme/`<br>`lib/ui/core/widgets/`<br>`lib/ui/core/locale/` | `AppTheme`, `AppTokens`<br>`AppOpacity`, `ThemeContextX`<br>`AppMotion`, `AppHaptics`<br>`AppAccentController`<br>`AppPageStack`, `AppIconLabel`, `AppTooltip` | MD3 动态强调色、亮暗主题、UI 缩放、帧率与语言控制器；无业务状态的原子组件库、统一过渡动效与二维/捏合手势区域（禁止依赖 `lib/ui/shared/` 与 `lib/ui/features/`） |
| **UI Shared: 跨特性共享与契约** | `lib/ui/shared/widgets/`<br>`lib/ui/shared/contracts/` | `cloud_sync/`<br>`prompt_organizer_category_selector.dart`<br>`SettingsStudioHost`, `SettingsLauncher` | 跨 `studio` / `settings` / `onboarding` 共享的业务组件与跨特性解耦契约；仅依赖 `lib/ui/core/` 与领域模型，禁止反向依赖 `lib/ui/features/` |
| **UI Features: 首次引导域** | `lib/ui/features/onboarding/` | `OnboardingView`<br>`OnboardingController` | 全屏分步首次使用引导（外观语言 / 云同步恢复与一键部署 / 绘图引擎 / AI 助手模型），与 `studio`、`settings` 保持特性隔离 |
| **UI Features: 设置域** | `lib/ui/features/settings/` | `SettingsDialog`<br>`SettingsController` | 十栏全局设置整页壳（绘图 / 词库与搜索 / 模型 / 助手 / 工作区 / 扩展 / 外观 / 账单 / 云同步 / 关于，索引 0–9，其中工作区 `WorkspaceSettingsTab` 位于索引 4）+ 草稿隔离与悬浮保存坞；业务服务调用统一收口于 `SettingsController` |
| **UI Features: 工作台域** | `lib/ui/features/studio/`<br>`.../widgets/tour/` | `StudioView`<br>`StudioNarrowLayout`<br>`StudioViewModel`<br>`StudioTourOverlay` | 宽屏三栏与窄屏双舞台壳层、10 个独立 Scoped 领域控制器、底层总线、交互式新手引导覆盖层（`widgets/tour/`）与全部画布/修复/大画布/词库/对话视图组件 |
| **UI Developer: 开发者画板** | `lib/ui/developer/` | `DeveloperShowcaseBoardPage`<br>`DevStory`<br>`generated_story_registry.g.dart` | 顶层只读组件与动效画板宿主，通过 `stories/` 下的 `@DevStory` 注解与 `tool/gen_dev_stories.dart` 自动注册真实生产组件（禁止导入 `view_models/`、`data/services/`、`data/repositories/` 与 `dart:io`） |

---

## 3. 核心子系统与关键不变量

### 3.1 AI Harness 运行时、多协议适配与上下文管理

`AgentHarness` 基于事件流驱动多轮 Agent 循环，将流式传输、重试分类、工具执行、输入队列与提示构建拆分为独立纯 Dart 协作者：

```mermaid
sequenceDiagram
    participant User as 用户 / UI
    participant VM as StudioViewModel / ChatSessionController
    participant Harness as AgentHarness
    participant Compaction as 上下文压缩器
    participant Provider as LlmProvider (多协议统一抽象)
    participant Executor as HarnessToolExecutor

    User->>VM: 发送消息 / 运行中追加 steering 或 followUp
    VM->>Harness: send(prompt, images)
    loop Harness 循环 (最多 maxTurns 轮)
        Harness->>Compaction: 估算上下文用量 (锚点 + 增量)
        opt 超过安全窗口 70%
            Harness->>Compaction: 启动单飞后台快照压缩 (不阻塞主请求)
            Compaction->>Provider: 经 LlmProviderFactory 走指定压缩模型分批摘要
            Compaction-->>Harness: 版本校验后原子提交摘要与窗口起点
        end
        Harness->>Provider: transformMessagesForTarget 清洗后发起流式/非流式请求
        Provider-->>Harness: 流式推送思考链、正文与 ToolCall
        alt 上下文溢出 (显式或静默截断)
            Harness->>Compaction: HarnessRetryPolicy 触发强制压缩后重试
        else 发起工具调用
            Harness->>Executor: executeBatch (按 ToolExecutionMode 串行或并行)
            Executor-->>Harness: 按原始调用顺序产出 ToolResultEvent
        else 纯文本回答完成
            Provider-->>Harness: MessageDoneEvent
        end
        opt 队列存在 steering / followUp
            Harness->>Harness: 消费中途纠偏或顺延追问进入下一轮
        end
    end
    Harness-->>VM: TurnCompleteEvent / Pi JSONL 会话落盘
```

- **多协议统一工厂 (`LlmProviderFactory`)**：
  - 主模型与独立压缩模型均统一经 `LlmProviderFactory.create()` 装配，原生支持 **OpenAI Chat Completions**、**OpenAI Responses (`/v1/responses`)**、**Anthropic Messages (`/v1/messages`)** 与 **Google Gemini Interactions (`/interactions`)** 四类协议，共享 `ProviderHttpTransport` 传输与 `EndpointCapabilityCache`（按端点 + 模型实例隔离能力降级缓存）。
  - `message_transformer.dart` 在请求前执行统一跨模型清洗：剥离异源模型的推理元数据与思考签名、在纯文本模型下将视觉附件降级为固定占位符、修复中断产生的孤儿 `tool_call`，并在 Anthropic 协议下将报错工具结果中的图片安全迁移至后续 `user` 消息。
  - `HarnessMidConversationAnchor` 追踪 Interactions API 的中段系统提示与工具集合增量变更，避免破坏前缀缓存。
- **工具执行、协议兼容与输入队列**：
  - `HarnessToolExecutor` 依据工具声明的 `ToolExecutionMode` 决定本轮工具批是串行执行还是 `Future.wait` 并行执行，并按原始调用顺序落盘消息与产出事件；若模型输出因触及最大 Token 上限被截断，整组调用熔断拒执行。
  - 凡按 ID/条目操作集合的 Agent 工具均遵守**单复数批量约定**，批量写入前整体校验规格、一次性落盘，部分失败作提示、全量失败才报错。
  - `tool_call_ids.dart` 在请求侧规范化空/非法/重复工具 ID 并按顺序配对结果，确保严格上游的 ID 唯一性而不篡改磁盘历史。
  - 供应商级 `promptToolUse` 开关启用 `PromptToolCodec`，以 Hermes 风格 `<tool_call>` / `<tool_response>` 在纯聊天渠道承载白名单工具调用，不发送原生 `tools` 字段；解析仅作用于正文独立块，完整流结束后整组校验提交。
  - `HarnessInputQueue` 支持运行中插入 **steering（中途纠偏）** 与 **followUp（顺延追问）** 队列。
- **上下文压缩、溢出恢复与会话记忆**：
  - 安全窗口 = 模型窗口 − 预留（预留最多占窗口 1/4）；默认 70% 触发单飞后台快照压缩，临近上限才同步等待，超窗明确报错。切点不拆散工具调用与结果；小窗口压缩模型采用分批迭代摘要，压缩用量独立计入实际压缩模型账单。
  - `context_overflow.dart` 识别多供应商显式溢出报错与 0 输出静默截断，由 `HarnessRetryPolicy` 触发强制压缩重试（不消耗常规瞬态重试次数）。
  - `ContextMemory`（`context_memory` 工具）与 `AgentMessage.replyNumber`（`[回复 #N]`）支持会话笔记、按编号释放旧回复与原文回读；原始消息在 UI 与 Pi JSONL 中完整保留，上下文检查点伴随 `.jsonl.context.json` 原子写入并校验消息 ID 前缀。
- **视觉图片生命周期与 Prompt Cache**：
  - `compressVisionImage`（`vision_image_codec.dart`，返回 `VisionImagePayload`）统一将视觉图片等比缩放至最长边 ≤ 1024px（`kVisionImageMaxSide = 1024`）并合成白底重编码为 JPEG（`kVisionImageJpegQuality = 85`，原图未超分辨率且更小时直接透传）；需要微观细节时可显式以 `full_resolution: true` 请求原图。画板审查工具经 `NovelAiRepository.loadHistoryImageBytes` 按需懒加载原图，绝不误用缩略图或带水印导出图。
  - 图片发送受三级策略约束：默认 `imageEpoch` **单次展示**（跨轮折叠为固定占位符）；可选滑动保留窗口 `agentRetainedHistoryImages`（超滞后高水位批量折叠最旧图片）；单次 `send()` 内的活跃工具图窗口上限 `maxActiveToolImagesPerSend`（默认 4，防止连续看图撑爆请求体）；显式开启 `agentPersistentImages` 时保留全量历史图。
  - Prompt Cache 策略、前缀稳定性与用量口径详见 [LLM_CACHING.md](./LLM_CACHING.md)。
- **标准技能包与渐进式披露 (`SkillPackageService` + `load_skill`)**：
  - 支持导入文件夹、`.zip` / `.skill` 或单文件 `SKILL.md`；预览态不落盘，确认后复制到应用托管目录 `skill_packages/pkg_<key>/` 脱离原路径运行，二进制资源不进入 SharedPreferences。
  - 解压与读取强制校验包体上限、路径穿越、符号链接与托管目录边界；`load_skill` 默认仅返回指令与首屏资源清单，按需分页读取文本或视觉图片；脚本只读不执行，且严格受当前预设白名单约束。

---

### 3.2 MCP 协议扩展子系统 (`lib/core/harness/mcp/`)

应用通过标准 Model Context Protocol 接入外部工具生态，由 `McpManager` 统一管理连接、工具发现与热重载：

- **双传输实现 (`mcp_client.dart`)**：
  - `HttpMcpClient`：跨平台 Streamable HTTP / SSE 客户端，支持自定义请求头与 `Mcp-Session-Id` 会话维持。
  - `StdioMcpClient`：桌面端（Windows / macOS / Linux）本地命令行子进程客户端，基于换行分隔 JSON-RPC 2.0 通信，移动端明确拒绝并引导使用 HTTP MCP。
- **CodeMode 二级表面隔离 (`McpAgentTool`)**：
  - 所有发现的 MCP 工具自动以 `<serverSlug>_<toolName>` 命名去重，强制标记 `preferCompactSurface: true` 收纳进 CodeMode 二级索引，由模型按需通过 `describe_tools` 展开 Schema 并执行，避免大量外部工具定义挤占常驻系统提示词。
  - MCP 返回的图像内容在多模态模型下自动流经 `compressVisionImage` 压缩并纳入 `imageEpoch` 生命周期。

---

### 3.3 NovelAI 服务管线、点数保护与本地 RTX 放大

```mermaid
graph LR
    Req["生图 / 官方超分请求"] --> Lock["全局并发锁 (AsyncLock.runExclusive)"]
    Lock --> Cost["AnlasCalculator (Opus 免费 / 额度 / 计费)"]
    Cost --> HTTP["NovelAiService (image.novelai.net)"]
    HTTP -->|HTTP 429| Backoff["退避 2500ms 单次重试"]
    Backoff --> HTTP
    HTTP -->|200 OK| Zip["纯内存 ZIP 解包"]
    Zip --> Export["WatermarkService 导出管道"]
    Export --> Store["ImageFileStore (cache/ + 正式目录)"]
```

- **硬约束**：
  - **并发数恒为 1**：所有官方绘图（`/ai/generate-image`）与超分（`/ai/upscale`）请求必须经 `AsyncLock.runExclusive()` 串行执行，严禁并发调用。
  - **单一计费事实源 (`AnlasCalculator`)**：统一承载现代全系像素/步数计费公式、Opus 免费档判定（像素 ≤ 1,048,576 且步数 ≤ 28 且单张）、精准参考/Vibe 叠加、V5 体力池状态与超分计费，UI 与 Agent 确认弹窗均不得旁路自算。
  - **官方超分协议**：走 Multipart 表单 `/ai/upscale`，由模型固定倍率输出，物理尺寸直接从返回字节解码获取。
- **Windows RTX 本地放大 (`RtxUpscaleService` + `windows/runner/rtx_upscale.cpp`)**：
  - 独立编译为同目录 `rtx_upscale.exe` 进程执行，避免阻塞 UI 线程；支持 2× / 4× 倍率，零网络与零点数消耗。
  - 原生管线：WIC 解码 BGRA → D3D11 视频处理器转 NV12 → 显式选定 NVIDIA 适配器开启 PPE VSR 扩展 → BGRA 回读 → WIC PNG 输出（保留独立 Alpha 通道；扩展不可用时明确报错，不静默退化为普通插值）。
  - 执行期禁止重入、带超时强杀与取消清理，输出复用统一历史缓存与导出管道（不覆盖原图）。

---

### 3.4 局部修复、焦点特写与自由大画布

#### 局部修复管线 (`InpaintService` + `inpaint/inpaint_result_compositor.dart`)

```mermaid
graph TD
    Input["选区 / 画笔描边 / 批注选区"] --> Mask["构建蒙版 (正向 > 选区，橡皮擦穿透)"]
    Mask --> Branch{"修复模式"}
    Branch -->|焦点特写 Focus| Focus["外延 padding → 1MP 潜空间等比上采样 (64px 对齐)"]
    Branch -->|常规修复 Standard| Std["原图 64px 网格对齐"]
    Focus --> Quant["quantizeMaskToLatentGrid (8px 潜空间量化)"]
    Std --> Quant
    Quant --> Api["官方 Infill API"]
    Api --> Feather["蒙版 4 格膨胀 + O(1) 双重盒式模糊羽化"]
    Feather --> Comp["缩小无损 Alpha 回贴原图"]
```

- **区域与提示词解耦不变量**：从大画布 `annotation_id` 引入修复时，批注仅提供几何选区/锚点；修复提示词留空默认复用当前工作台提示词，严禁将批注便签中的修改说明文本盲目当作生图提示词。
- 裁剪、双三次缩放、画笔栅格化与量化均在后台 Isolate 执行；执行中的中间预览帧仅更新 `inpaint.previewNotifier`，不触发全局重建。

#### 自由大画布 (`BoardController` + `BoardLiveOverrides`)

- 独立 `ChangeNotifier` 承载图片节点、便利贴、矩形/图钉批注与多对多连线，持久化至 `canvas_board.json` 与 `board_refs/`。
- 拖拽、选区缩放与视口变换全程由 `ValueNotifier<BoardLiveOverrides>` 与视口矩阵驱动，连线层 `BoardWirePainter`（位于前景）与网格层（位于背景）独立重绘，**严禁在手势帧循环中调用 `notifyListeners()`**。
- 视口裁剪仅挂载可见及预取边界内的图片节点，按缩放分档选择解码尺寸；灯箱与修复按需读取原图字节，经共享 `AppBoundedImage` 按平台纹理上限（桌面端 4096px / 移动端 2048px）与滞回缩放档位解码，新帧落地或退出时经 `ImageProvider.evict()` 回收旧纹理。

---

### 3.5 图像导出管道、命名归档与跨平台持久化

- **导出管道固定次序 (`WatermarkService.processExportImage`)**：
  $$\text{原始原图} \xrightarrow{1} \text{可见水印合成} \xrightarrow{2} \text{元数据脱敏/嵌入} \xrightarrow{3} \text{Koch-Zhao DCT 盲水印嵌入} \xrightarrow{} \text{最终导出图}$$
  - 三步在后台 Isolate 复用同一份 RGBA 像素缓冲、最终仅执行一次 PNG 编码（纯脱敏且无 Alpha 隐写时直接操作 PNG Chunk，跳过像素解码）；可见水印支持背景亮度自适应对比度与 Sobel 梯度积分图智能选位。**严禁颠倒上述三步次序**。
- **命名宏与无覆盖落盘 (`ImageSavePathService` + `ImageFileStore`)**：
  - 所有出图来源（NovelAI 生图/修复、AI 整图编辑、官方/RTX 超分、ComfyUI 与手动保存）共用统一落盘入口；宏值取自图片的不可变生成快照（模型、种子、分辨率、生成时间等）。
  - 模板与展开路径严格执行相对路径限制、目录穿越防护、保留目录保护（禁占 `cache` / `board_refs`）与跨平台文件名净化；落盘采用独占占位（`exclusive: true`），同名自动递增 `_2`/`_3`，成品与 `_raw` 原图副本成对选号，失败仅回收本次占位。
- **安卓持久化与系统导出 (`ImageStorageDirectoryService` + `MediaStoreService`)**：
  - 启动及配置变更时通过临时探针校验本地目录的 `dart:io` 读写能力；安卓不可写或非法路径自动修复并回退至应用文档目录 `NovelAI_Output`，内部缓存、历史索引与画布统一复用同一仓储。
  - 系统导出经原生平台通道 `novelai_harness/media_store` 分级回退：用户持久化授权的 SAF 树目录 → `MediaStore.Images` 公共图库 `Pictures/NovelAI/` → SAF 单文件保存；图片剪贴板复制经私有缓存与 `FileProvider` `content://` URI 写入系统剪贴板。

---

### 3.6 状态管理架构 (`StudioViewModel` 与 Scoped 领域控制器)

`StudioViewModel` 已从早期多 Mixin 单体演进为**薄协调器 + 10 个独立 Scoped `ChangeNotifier` 控制器 + 零依赖底层总线**，实现按业务域隔离 UI 重建、消除控制器间循环依赖：

```mermaid
classDiagram
    class StudioViewModel {
        <<Coordinator>>
        +init()
        +updateConfig()
        +flushPendingSaves()
        +dispose()
    }
    class _StudioCore {
        <<Mixin>>
    }
    class _StudioHarnessMixin {
        <<Mixin>>
    }
    class _StudioGenerationMixin {
        <<Mixin>>
    }
    class _StudioSlashMixin {
        <<Mixin>>
    }

    class CanvasModeController {
        <<ZeroDepBus>>
    }
    class SyncChangeBus {
        <<ZeroDepBus>>
    }

    class LayoutController
    class WorkbenchController
    class CanvasGalleryController
    class InpaintController
    class BoardController
    class ChatSessionController
    class PromptLibraryController
    class InboxOrganizerController
    class CloudSyncController
    class ComfyUiController

    StudioViewModel ..|> _StudioCore
    StudioViewModel ..|> _StudioHarnessMixin
    StudioViewModel ..|> _StudioGenerationMixin
    StudioViewModel ..|> _StudioSlashMixin

    StudioViewModel *-- CanvasModeController
    StudioViewModel *-- SyncChangeBus
    StudioViewModel *-- LayoutController
    StudioViewModel *-- WorkbenchController
    StudioViewModel *-- CanvasGalleryController
    StudioViewModel *-- InpaintController
    StudioViewModel *-- BoardController
    StudioViewModel *-- ChatSessionController
    StudioViewModel *-- PromptLibraryController
    StudioViewModel *-- InboxOrganizerController
    StudioViewModel *-- CloudSyncController
    StudioViewModel *-- ComfyUiController
```

- **解耦机制**：
  - `CanvasModeController` 位于最底层，维护 `view` / `watermarkPosition` / `characterPosition` / `boardAnnotation` 四态互斥状态机，彻底消除 `canvas` / `board` / `workbench` / `inpaint` 间的互锁调用环。
  - `SyncChangeBus` 为单向事件总线，配置、词库与会话控制器仅发布脏信号（`config` / `library` / `sessions`），`CloudSyncController` 作为纯下游订阅者消费并在应用远端变更时抑制回声。
  - 工具装配、斜杠指令分发与标签检索分别外置为无状态/轻量协作者：`StudioToolAssembler`、`SlashCommandDispatcher` 与 `TagSearchController`；设置页同理独立收敛为 `SettingsController`。
- **参数持久化与优雅退出**：
  - 工作台参数与可复用修复设置以 300ms 防抖串行写入 `ConfigService`（不保存单图选区/笔迹）；`ConfigService.saveConfig()` 按顺序串行提交且仅写变化字段。
  - `WindowStateService` 拦截桌面关闭请求，执行 `beforeClose`（等待 `StudioViewModel.flushPendingSaves()` 冲刷参数、布局、配置、会话与异步账本写队列）→ 采集窗口状态 → `beforeDestroy` 释放资源。

---

### 3.7 离线词库检索与本地语义向量 / Rerank

#### 离线标签词库管线 (`TagDictionaryService` + `tag_dictionary/tag_dictionary_search_worker.dart`)

```mermaid
graph TD
    Asset["assets/danbooru.tsv.gz / 在线热更新 TSV"] -->|后台事务建库 + 原子替换| DB["SQLite danbooru_dict.db (tags / tags_fts / tag_short_grams)"]
    Query["查询词"] --> Worker["短生命周期只读 SQLite Isolate"]
    DB --> Worker
    Worker -->|B-Tree 前缀 / FTS5 trigram / 短词查表| Cand["候选词条打分"]
    Special["nai_special_tags.dart (等效热度加权 + 改名别名优先)"] --> Cand
    Query --> Year["年代标签动态合成 (year XXXX)"]
    Query --> Combo["PromptLibraryService 词组合"]
    Cand --> Dedup["同名去重合并 (官方词条优先)"]
    Year --> Dedup
    Combo --> Dedup
    Dedup --> Cache["查询结果缓存 (256) + 点查 LRU (1024)"]
```

- **零全表常驻内存**：摒弃早期内存全表扫描，底表持久化于应用支持目录的 `danbooru_dict.db`。检索按查询长度自动分流至 B-Tree 前缀、FTS5 trigram 全文索引与 1–2 字 CJK `tag_short_grams` 预排序索引；`_DictEntry` 仅用于候选打分与数十条官方专属词。
- **多源公平排序与热替换协调**：官方专属词条与 Danbooru 同构打分（加权 `_kNaiSpecialBoost = 92`，改名旧写法优先走别名档位）并在高亮反查表中覆盖同名释义；热更新建库前通过 `addBeforeDbReplaceHook` 通知其他只读持有 `danbooru_dict.db` 的后台 Worker 先行释放句柄，再原子替换。

#### 本地语义向量检索与 Rerank

- **统一向量与重排客户端**：
  - `EmbeddingService` 支持 OpenAI (`/v1/embeddings`)、Google Gemini (`:embedContent`) 与 Cohere (`/v2/embed`) 三协议，内置 200 条 Query 向量 LRU 缓存。
  - `RerankService` 兼容标准 Cohere Rerank 协议 (`/v1/rerank` / `/v2/rerank`)，内置 128 条结果缓存。
  - `VectorQuantizer` 提供纯 Dart 类型化数组（`Float32List` / `Int8List` / `Uint8List`）的 L2 归一化、Int8 / Int4 / Binary 量化打分与 RRF（Reciprocal Rank Fusion）多路融合。
- **双向量引擎**：
  - **Danbooru 量化底包 (`DanbooruVectorIndexService`)**：按需下载/导入 `.nhvec` / `.nhvec.gz` 离线向量索引，后台 Worker Isolate 执行本地量化扫描 + 可选 Rerank，闲置 3 分钟自动释放大数组内存。
  - **个人词库增量向量 (`PromptLibraryVectorService`)**：独立 SQLite（`prompt_library_vectors.sqlite`）按 `(entry_id, model_key)` 存储 Int8 量化向量；基于内容 SHA-1 与词典 `revision` 增量同步，后台 Worker 承担读写与打分，闲置 3 分钟自动释放缓存；检索走「词法 + Int8 向量 → RRF 融合 → 可选在线 Rerank」，任一在线环节失败静默降级至本地检索。

---

### 3.8 全域云同步 v2 与端到端加密 (Cloud Sync & E2EE)

基于零绑卡 **Cloudflare Workers + D1 SQLite** 构建多端增量同步体系：

```mermaid
sequenceDiagram
    participant Bus as SyncChangeBus
    participant Ctrl as CloudSyncController
    participant Svc as CloudSyncService
    participant Crypto as CloudSyncCrypto (E2EE)
    participant Worker as Cloudflare Worker + D1

    Bus-->>Ctrl: 业务域变更脏信号 (防抖 + 每日请求预算检查)
    Ctrl->>Svc: 阶段 1: previewSync()
    Svc->>Worker: POST /api/v2/sync/pull (单次批量拉取 + revision 短路)
    Worker-->>Svc: 变更作用域快照
    Svc->>Crypto: 解密远端密钥信封 (如启用 E2EE)
    Svc-->>Ctrl: 输出零副作用 CloudSyncPlan (3-way Diff 与冲突列表)
    Ctrl->>Svc: 阶段 2: applySyncPlan(plan, resolutions)
    Svc->>Worker: /api/blobs/check & PUT/GET /api/blobs/<sha256> (去重分块)
    Svc->>Crypto: 加密变更密钥槽位
    Svc->>Worker: POST /api/v2/sync/push (单次批量提交)
    Svc-->>Ctrl: 本地落盘并抑制回声
```

- **两阶段省额度协议**：
  - `previewSync` 仅发起 1 次批量 pull 执行 3-way 合并分析，零本地副作用；`applySyncPlan` 复用预览计划执行 SHA-256 去重 Blob（256 KiB 分块）传输与单次批量 push，不重复拉取。
  - Worker 按 `sync_scope_meta` 的 `revision` 执行零读短路，并受客户端每日请求预算软上限熔断保护；后端同时向后兼容 v1 词库路由，Bearer Token 采用常量时间 SHA-256 校验。
- **8 大同步作用域 (`CloudSyncScope`)**：
  - 默认勾选 6 个轻量域：`promptLibrary`、`promptInbox`、`agentBundle`、`preferences`、`usageLedger`、`providerProfiles`；重度域 `sessions` 与 `libraryVectors` 默认关闭按需开启。
  - `providerProfiles` 按单供应商 / 单 HTTP MCP / 语义档案细粒度合并，E2EE 密钥按单槽位（NovelAI / AnySearch / 各 LLM / 各 MCP）双向合并与冲突检测，**空远端值绝不擦除本地已有密钥**。
- **纯 Dart 认证加密 (`CloudSyncCrypto`)**：
  - 密钥派生采用 PBKDF2-HMAC-SHA256（默认 100,000 轮派生 32B 加密密钥 + 32B MAC 密钥），流加密采用 ChaCha20（RFC 8439），认证采用 Encrypt-then-MAC（HMAC-SHA256 覆盖 `version || iterations || salt || nonce || ciphertext`）。

---

### 3.9 外部生态集成：ComfyUI Bridge 与 AnySearch

#### ComfyUI 模式 (`ComfyUiController` + `ComfyUiService`)

```mermaid
graph LR
    Ctrl["ComfyUiController"] --> Probe["fetchBridgeState (节点注册表探测)"]
    Probe --> Catalog["fetchOptionCatalog (/object_info 采样器/调度器)"]
    Ctrl --> Push["推送参数至 PromptPanel / ResolutionMasterPT / ParamsPanelPT"]
    Ctrl --> Queue["POST /pt/ai/queue (前端排队)"]
    Queue --> Poll["轮询 /pt/ai/image/latest (基线时间戳过滤)"]
    Poll --> Fetch["/pt/ai/image/raw 拉全分辨率字节"]
    Fetch --> Record["NovelAiRepository 统一落图管线"]
```

- 采样器与调度器选项实时拉取自 ComfyUI `/object_info/ParamsPanelPT`（兼容回退 `/object_info/KSampler`），首项「跟随工作流」表示不下发对应字段。
- **旁路不变量**：ComfyUI 模式下质量词/UC 预设拼接与官方 Token 计数全部旁路，Anlas 恒为 0；成品复用统一原图缓存、命名模板与导出水印管道。

#### 网络搜索与正文提取 (`AnySearchService` + `anysearch_tools.dart`)

- 提供 `web_search`（支持 1–5 条并行查询）、`get_search_domains` 与 `web_extract` 三件套工具，纳入 `PresetToolKeys`。
- 支持 Bearer Key 与匿名双模式，密钥通过同步 getter 实时读取；统一解析 `{code, message, data}` 信封，匿名自动注册新 Key 仅透传展示，绝不自动落盘。
- 17 个垂直领域搜索须先经 `get_search_domains` 获取路由键与参数；`web_extract` 超长正文截断并在首行附加「不可信内容」提示以防范页面提示词注入。

---

### 3.10 窄屏双舞台布局、视觉与触觉系统

#### 窄屏 3-Shape 双舞台架构 (`StudioNarrowLayout` + `studio_view_mobile_chrome.dart`)

- **唯一断点**：可用宽度 `< 900px`（`StudioView.wideLayoutMinWidth`）时，自动从宽屏三栏工作台切换为双舞台全出血架构（Windows/Linux 窄窗顶部保留自适应底色的 `CustomTitleBar`，移动端 100% 全出血）：
  - **底层双舞台 `PageView`**：**Stage A**（全出血画布瀑布流 + 顶部无背景毛玻璃悬浮胶囊 `_MobileStageATopBar`：左侧状态胶囊 + 右侧词库/通知/云同步/设置/历史）↔ **Stage B**（全出血 `AgentChatCard`），底部居中显示 `_MobileStageIndicator` 双圆点指示器（软键盘弹出或进入覆盖层时自动让出）。
  - **三个保活全屏覆盖层**：均通过 `AppPanelReveal` 挂载且不卸载底层 `PageView`：
    1. **全屏创作页**（首次打开后保活）：`_MobileComposerHeader` + `ParameterCard(compact: true)` 承载提示词 / 参数 / 参考三子页签；
    2. **独立局部修复沉浸页**：`MobileUnifiedInpaintWorkspace`（全出血修复画板 + 悬浮工具坞 + 参数抽屉）；
    3. **全屏词库管理器**：`_MobileLibraryOverlayHeader` + `PromptLibraryView(compact: true)`。
- **保活与二维/捏合手势隔离**：
  - 双舞台页面均由 `AppKeepAlivePage` 包裹（`AutomaticKeepAliveClientMixin` 保活滚动与输入状态 + 离屏自动关闭 `TickerMode`）。
  - 处于全屏覆盖层、大画布批注、角色/水印定位编辑、画布历史浮岛、对话覆盖层或对话文本选区期间，自动锁定外层 `PageView` 水平滑页。
  - `AppPanGestureRegion`（对齐单轴阈值、支持 `PointerCancel` 取消回滚）与 `AppScaleGestureRegion`（第二触点建立基准、支持 `multitouchOnly` 防单指编辑冲突）统一承载分辨率板、锚点、水印、灯箱与大画布手势，拖动期间仅更新局部预览、松手一次性提交。

#### 视觉、动效与触觉设计系统 (`lib/ui/core/theme/` & `widgets/`)

- **主题与动态强调色**：`AppTheme` + `AppColorsExtension`（语义色彩令牌）+ `ThemeContextX`（`context.colors` / `context.isDarkMode` / `context.shadowSubtle` 等快捷读取）+ `AppAccentController` + `M3AccentTokens` / `buildM3AccentTokens`（8 种 MD3 `DynamicScheme`，支持默认蓝 / 跟随当前图片主色盘 `PaletteService` / 手动种子色），深色模式卡片与缩略图禁止叠加彩色扩散发光阴影。
- **统一令牌与触感反馈**：
  - 间距、圆角与透明度收口至 `AppTokens`（`AppSpacing` 含半步令牌 `xsSm` / `smMd` / `mdLg`、`AppRadius`、`AppOpacity`），时长与曲线收口至 `AppMotion`（支持系统减少动画降级）。
  - `AppHaptics` 提供 4 级移动端触感反馈（`selection` / `light` / `medium` / `heavy`，桌面端静默降级）；`AppTactilePressable` 与 `AppTactileSurface` 提供 L1–L4 按压深度、3D 倾斜与弹簧回正。
  - 单行图标与文字对齐统一使用 `AppIconLabel`（基于 `TextPainter` 光学中轴对齐，禁用硬编码位移）；悬浮提示统一使用 `AppTooltip`；多视图切换优先使用 `AppPageStack` 单向入场，避免交叉淡入淡出造成文字叠影。

---

### 3.11 性能与资源生命周期不变量

- **原图缓存预算统一**：`NovelAiRepository` 严格按 **5 张且 64 MiB** 上限淘汰全分辨率原图缓存（单张超预算允许独占），历史与画布记录仅保留轻量元信息，查看/修复/超分/灯箱/视觉工具均按需懒加载；并发同 ID 读图自动合并，目录切换或清理使晚到提交失效。
- **渐进缩略图管线**：历史恢复先返回元信息再异步加载缩略图，不阻塞冷启动；缩略图存于 `<saveDir>/cache/thumbnails/`，由 Impeller / Flutter 引擎直接按最长边 240px 解码，来源变更或删图时同步清理缓存。
- **后台计算与内存回收**：离线词库与双向量索引均通过后台 Isolate 执行重计算，主线程零全表滞留；向量服务闲置 3 分钟自动释放大数组缓存；图像导出在后台 Isolate 单次 RGBA 完成并通过 `Isolate.exit` 移交字节；文件写入统一异步原子落盘。
- **异步会话与账本**：`SessionLogService.listSessions()` 按文件大小与修改时间缓存元数据，仅变化文件交由 Isolate 解码；会话切换/加载使用代次（generation）拒绝晚到结果；`UsageLedgerService.record()` 立即更新内存、后台单飞合并快照并异步原子写盘，退出时经 `flush()` 收尾。

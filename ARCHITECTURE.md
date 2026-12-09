# NovelAI Harness — 系统架构设计与技术文档

本文档详细记录 **NovelAI Harness** 的系统架构设计、工程分层、模块职责划分与核心业务管线设计，作为系统结构与设计的单一事实源。

---

## 1. 系统分层架构 (Layered Architecture)

项目采用标准的清晰分层架构，分为 **Core Harness**、**Data Layer** 与 **UI Presentation Layer**，遵循高内聚、低耦合原则：

```mermaid
graph TD
    subgraph UI ["表现层 (UI Layer - MVVM)"]
        StudioView["StudioView (三卡片自适应工作台)"]
        Sidebar["StudioSidebar (侧栏导航)"]
        ParamPage["Parameters / Prompts / Inpaint / Library"]
        CanvasView["ImageCanvas / InpaintCanvas / BoardView"]
        ChatView["AgentChatCard (对话流 / 思考链 / 附件)"]
        Settings["SettingsDialog (五维设置中枢)"]
        VM["StudioViewModel (薄协调器 + 10 个独立 Scoped 领域控制器)"]
    end

    subgraph Core ["核心运行时 (Core Harness Layer)"]
        Harness["AgentHarness (事件驱动多轮调度循环 / 瞬态重试 / 耗尽收尾)"]
        Compaction["Context Compaction (上下文自适应动态压缩)"]
        Providers["LLM Providers (OpenAI 兼容协议 / SSE / 思考解析)"]
        Tools["Agent Tools (生图 / 修复 / 批注 / 词库 / 画板审查)"]
        Skills["Skills System (SKILL.md 渐进式披露)"]
        VisionCodec["VisionImageCodec (最长边 1024 压缩 / MIME 嗅探)"]
    end

    subgraph Data ["数据与服务层 (Data Layer)"]
        NovelAiRepo["NovelAiRepository (存储 / 历史 / 缓存 / 业务管线聚合)"]
        NovelAiSvc["NovelAiService (官方 HTTP 通信 / 并发锁 / ZIP 解包)"]
        InpaintSvc["InpaintService (1MP 潜空间网格超采样 / 量化蒙版 / 无损回贴)"]
        WatermarkSvc["WatermarkService (可见水印 / 智能选位 / DCT 盲水印)"]
        ImageEditSvc["ImageEditService (外部绘图模型 OpenAI 兼容整图重绘)"]
        TagDictSvc["TagDictionaryService (32万+ Danbooru 词库 / Isolate 检索)"]
        PromptAstEng["PromptAstEngine (提示词 AST 分词 / 权重增减 / SD 转换)"]
        LedgerSvc["UsageLedgerService / SessionLogService (账本 / Pi JSONL 会话)"]
        ConfigSvc["ConfigService (配置持久化 / 预设自动同步)"]
    end

    UI --> Core
    UI --> Data
    Core --> Data
```

- **Core Harness Layer (`lib/core/`)**：轻量级 AI Agent 运行时。完全不含 `package:flutter/` 依赖，通过事件流（Event Stream）驱动，负责对话生命周期、瞬态错误退避重试、Token 驱动的自适应上下文压缩、工具注册与执行、以及技能动态加载。
- **Data Layer (`lib/data/`)**：负责外部 API 通信、数据持久化、复杂数学/图像处理与底层服务。包含 NovelAI 协议适配、焦点重绘几何算法、DCT 盲水印管道、32万+ Danbooru 离线字典检索等核心服务。
- **UI Presentation Layer (`lib/ui/`)**：纯声明式 Flutter 界面，严格践行 MVVM 模式。视图（View）只负责布局、用户手势与视觉渲染，所有业务状态与事件分发完全由 `StudioViewModel`（通过 Mixin 分部组合）集中调度。

---

## 2. 目录结构与完整模块清单

```text
Novelai-harness/
├── .github/workflows/
│   ├── ci.yml                                  # 日常 PR/Push CI (analyze / flutter test / worker test / gitleaks)
│   └── release.yml                             # 三端构建与 GitHub Release 自动发布流水线
├── cloudflare/prompt-library-sync/             # 词库云同步后端 (Cloudflare Workers + D1 SQLite)
│   ├── src/worker.js                           # 增量合并/分块图床/鉴权路由实现
│   └── test/worker.test.mjs                    # Node 内置测试 (node:sqlite D1 Mock)
├── lib/
│   ├── main.dart                               # 跨平台初始化、桌面窗口托管、启动容错降级与根主题装配
│   │
│   ├── core/                                   # 极简 AI Harness 运行时
│   │   └── harness/
│   │       ├── types.dart                      # 消息、事件流、角色、工具调用与附件数据模型
│   │       ├── agent_harness.dart              # 核心 Agent 调度器 (上下文裁剪/摘要分部见 agent_harness_context_helpers.dart)
│   │       ├── agent_context.dart              # 请求上下文生命周期、回复编号与会话笔记状态
│   │       ├── agent_compaction.dart           # 单飞后台压缩快照、分批摘要与版本校验提交
│   │       ├── context_memory.dart             # 会话笔记/请求侧释放与上下文用量快照
│   │       ├── reply_marker.dart               # `[回复 #N]` 标记剥离单一事实源
│   │       ├── session_recorder.dart           # 会话记录器抽象接口 (Pi 格式落盘钩子)
│   │       ├── presets/
│   │       │   └── agent_preset.dart           # Agent 预设模型 (系统提示词/可用Skills/工具与参数权限白名单)
│   │       ├── providers/
│   │       │   ├── llm_provider.dart           # LLM 提供商通用接口抽象
│   │       │   ├── llm_provider_factory.dart   # 多协议客户端统一装配工厂 (/interactions 与 OpenAI 兼容直出分发)
│   │       │   ├── openai_provider.dart        # OpenAI Chat 兼容协议与多协议编排入口 (非流式分部见 openai_provider_non_streaming.dart)
│   │       │   ├── endpoint_capability_cache.dart # 按端点+模型实例隔离的能力降级缓存 (消除全局可变静态集)
│   │       │   ├── provider_http_transport.dart # 跨协议共享 HTTP/SSE 流式传输、工具 ID 规范化与重试状态机
│   │       │   ├── protocol_stream_executors.dart # Anthropic Messages 与 OpenAI Responses 独立流式执行器
│   │       │   ├── openai_responses.dart       # OpenAI Responses API (`/v1/responses`) 编解码 (流式解析分部见 openai_responses_stream_parser.dart)
│   │       │   ├── anthropic_messages.dart     # Anthropic Messages API (`/v1/messages`) 编解码与思考回放
│   │       │   ├── google_interactions_provider.dart # Google Gemini Interactions API 客户端 (流式/响应解析分部见 google_interactions_parser.dart)
│   │       │   ├── prompt_cache_policy.dart    # Prompt Cache 键与保留策略
│   │       │   ├── prompt_tool_codec.dart      # 纯聊天渠道提示词工具调用编解码与流式解析
│   │       │   └── tool_call_ids.dart          # 工具调用 ID 规范化与去重
│   │       ├── tools/
│   │       │   ├── agent_tool.dart             # 工具抽象基类、执行上下文与工具注册中心
│   │       │   ├── annotation_tools.dart       # 画板批注五件套工具 (读写分部见 annotation_write_tools.dart，覆盖层渲染经回调注入)
│   │       │   ├── anysearch_tools.dart       # AnySearch 网络搜索三件套工具 (web_search / get_search_domains / web_extract)
│   │       │   ├── ask_user_tool.dart          # 向用户提出结构化单选/多选/填空问题 (ask_user)
│   │       │   ├── context_memory_tool.dart    # 会话笔记与请求侧释放 (context_memory)
│   │       │   ├── canvas_view_tool.dart       # 画板历史图片查看工具 (view_canvas_image，覆盖层渲染经回调注入)
│   │       │   ├── character_prompt_tools.dart  # 多角色提示词增删改查四件套工具
│   │       │   ├── danbooru_search_tools.dart  # Danbooru 离线/在线语义搜索与 NPMI 画师推荐工具
│   │       │   ├── describe_tools_tool.dart    # 精简工具表面按需展开 Schema (describe_tools)
│   │       │   ├── load_skill_tool.dart        # 技能指令、资源清单与包内文件按需加载 (load_skill)
│   │       │   ├── novelai_tools.dart          # 生图、新版超分、官方标签联想与账号查询工具
│   │       │   ├── novelai_inpaint_tool.dart   # 局部修复与焦点特写工具 (novelai_inpaint / get_inpaint_geometry)
│   │       │   ├── ai_edit_image_tool.dart    # AI 整图编辑工具 (ai_edit_image，外部多模态模型整图重绘)
│   │       │   ├── pipeline_tool.dart          # 双轨 CodeMode 批量编排工具 (run_pipeline)
│   │       │   ├── prompt_library_tools.dart   # 词组合预设库工具入口 (分部位于 prompt_library/: crud / preview / unified)
│   │       │   ├── reference_guide_tools.dart  # 工作台精准参考与 Vibe Transfer 统一管理工具 (list/画板/词库/调参/清理)
│   │       │   ├── studio_params_tool.dart     # 工作台生图参数查询与批量同步修改工具
│   │       │   └── vision_image_codec.dart     # 视觉附件压缩 (最长边 1024 等比缩小 PNG) 与 MIME 嗅探
│   │       └── skills/
│   │           ├── skill_format_exception.dart # 技能包导入/解析结构化异常
│   │           └── skills.dart                 # 内置技能库与 SkillRegistry
│   │
│   ├── data/                                   # 数据与服务层
│   │   ├── models/
│   │   │   ├── app_config.dart                 # 全局配置模型 AppConfig 与主题/语言/强调色/背景色偏好枚举
│   │   │   ├── novelai_models.dart             # 聚合导出 barrel 文件 (保持模块引用解耦)
│   │   │   ├── anysearch_models.dart           # AnySearch 协议实体 (搜索结果/子域目录/正文提取/异常)
│   │   │   ├── banned_word_sanitizer.dart      # 禁词过滤与规范化引擎
│   │   │   ├── danbooru_search_models.dart     # 在线 Danbooru 搜索与关联推荐模型
│   │   │   ├── image_palette.dart              # 图片主色盘模型 (ImagePalette/PaletteColor) 与种子色文本互转
│   │   │   ├── inpaint_models.dart             # 局部修复与焦点特写模型 (InpaintMode/Geometry/BrushStroke/Params)
│   │   │   ├── llm_cache_config.dart           # LLM 缓存策略配置模型
│   │   │   ├── nai_catalog.dart                # NaiModel/采样器/噪声调度/分辨率预设枚举 (含 inpaintModelId 与精准参考能力位)
│   │   │   ├── nai_character_prompt.dart       # 多角色提示词模型、位置布局与坐标量化
│   │   │   ├── nai_precise_reference.dart      # 精准参考模型 (V5 角色/风格/服装与倾向相同服装 + V4.5 保真度映射)
│   │   │   ├── nai_vibe_reference.dart         # Vibe Transfer 参考模型 (多模型编码缓存 / 信息提取度 / 强度归一化)
│   │   │   ├── nai_generation_params.dart      # 生图参数实体与官方 Payload 构建 (含 toInfillApiPayload、精准参考与 Vibe Transfer)
│   │   │   ├── nai_image_result.dart           # 图片生成结果、流式进度帧与导出标记 (含角标文案)
│   │   │   ├── nai_account_info.dart           # 账号等级、V5 体力池余量与官方 Tag 联想模型
│   │   │   ├── nai_prompt_presets.dart         # 质量词/UC 预设与提示词文本后处理
│   │   │   ├── prompt_library_models.dart      # 词组合预设分类常量与 PromptComboEntry 实体
│   │   │   ├── prompt_library_sync_models.dart # 词库云同步配置与状态结果模型
│   │   │   ├── skill_package.dart              # 技能包导入预览快照 (Skill + 相对路径文件字节)
│   │   │   ├── llm_models.dart                 # LLM 供应商、模型卡片、思考参数格式与图像输出能力
│   │   │   ├── tag_models.dart                 # Danbooru 标签分类、联想条目与 NovelAI Token 结构
│   │   │   ├── nai_special_tags.dart           # NovelAI 官方专属标签事实源 (画质/美学/复杂度/数据集/透明通道/改名/其他 + 年代样例)
│   │   │   ├── image_annotation.dart           # 图像批注模型 (rect 选区/point 图钉/global，归一化坐标+调色板)
│   │   │   ├── canvas_board_models.dart        # 自由大画布节点模型 (图片卡/便利贴/连线/视口矩阵，含 JSON 序列化)
│   │   │   ├── image_metadata_models.dart      # 图像元数据模型与水印配置实体 (WatermarkConfig)
│   │   │   └── comfyui_models.dart             # ComfyUI 模式实体 (Bridge 状态快照/参数补丁/实时选项清单/图片条目)
│   │   ├── services/
│   │   │   ├── novelai_service.dart            # NovelAI 官方 HTTP 通信、并发锁与纯内存 ZIP 解包
│   │   │   ├── anysearch_service.dart          # AnySearch 官方 REST 客户端 (搜索/子域目录/正文提取，信封解析与 Bearer/匿名双模式)
│   │   │   ├── anlas_calculator.dart           # 现代 Anlas 消耗计算单一事实源 (Opus 免费档/精准参考叠加/分档超分计费)
│   │   │   ├── precise_reference_image_service.dart # 精准参考图后台 Isolate 预处理 (V5 97 档 1MP 桶裁切 / V4.5 三档黑底居中)
│   │   │   ├── vibe_transfer_service.dart      # Vibe Transfer 文件解析 (.naiv4vibe/.naiv4vibebundle/PNG iTXt) 与 V3 448x448 预处理
│   │   │   ├── inpaint_service.dart            # 焦点特写几何计算与量化蒙版 (无损回贴合成器分部见 inpaint_compositor.dart)
│   │   │   ├── watermark_service.dart          # 图像导出管道单一事实源 (Koch-Zhao DCT 盲水印分部见 watermark_blind_dct.dart)
│   │   │   ├── image_save_path_service.dart    # 图片命名宏、生成快照、相对目录模板校验与安全净化
│   │   │   ├── image_file_store.dart           # 递归目录、独占占位、防覆盖编号与配对原图副本异步写入
│   │   │   ├── image_thumbnail_service.dart    # Skia 按目标尺寸解码、缩略图持久缓存与失效清理
│   │   │   ├── image_storage_directory_service.dart # 安卓存储目录读写探测、旧配置修复与应用文档目录回退
│   │   │   ├── image_edit_service.dart         # 外部绘图模型整图编辑服务 (OpenAI/Interactions 双协议，响应解析分部见 image_edit_response_parser.dart)
│   │   │   ├── rtx_upscale_service.dart        # Windows NVIDIA 驱动 VSR 子进程、取消/超时与临时文件清理
│   │   │   ├── comfyui_service.dart            # ComfyUI PromptToolkit AI Bridge 客户端 (注册表探测/参数下发/采样器选项实时拉取)
│   │   │   ├── danbooru_search_service.dart    # Danbooru 在线标签语义与共现检索客户端
│   │   │   ├── danbooru_vector_index_service.dart # 本地量化语义向量索引检索与下载 (编解码分部见 danbooru_vector_codec.dart)
│   │   │   ├── image_metadata_service.dart     # PNG/WebUI/ComfyUI 元数据解析 (Chunk 编解码与脱敏分部见 image_metadata_png_codec.dart)
│   │   │   ├── media_store_service.dart        # Android MediaStore / SAF 树目录导出与系统剪贴板通道
│   │   │   ├── notification_history_service.dart # 应用内通知中心持久化记录
│   │   │   ├── palette_service.dart            # 图片主色盘提取 (MD3 Celebi 量化+Score 打分，后台 Isolate，LRU 缓存)
│   │   │   ├── preset_transfer_service.dart    # Agent 预设安全 JSON 导入导出服务
│   │   │   ├── tag_dictionary_service.dart     # 32万+ Danbooru 离线词库检索与缓存服务 (后台 Isolate 分部见 tag_dictionary_worker.dart)
│   │   │   ├── tag_dictionary_update_service.dart # Danbooru 词库在线热更新检查与校验
│   │   │   ├── prompt_ast_engine.dart          # NovelAI 提示词 AST 分词、权重增减、注释禁用与 SD 语法转换引擎
│   │   │   ├── prompt_token_counter_service.dart # 提示词 Token 计数单一事实源 (T5/Qwen 真分词、V3 CLIP 启发式、黄/红双档阈值)
│   │   │   ├── tokenizers/                     # 分词器实现 (T5 SentencePiece / Qwen3.5 BPE，词表资产 assets/tokenizers/)
│   │   │   ├── prompt_library_service.dart     # 词组合预设库本地持久化、检索与 JSON 导入导出
│   │   │   ├── prompt_library_sync_service.dart # 词库云同步 v1 兼容客户端 (共用传输/哈希底座见 cloud_sync/cloud_sync_transport.dart)
│   │   │   ├── cloud_sync_service.dart         # 全域云同步 v2 核心服务 (作用域预览/应用/传输分部位于 cloud_sync/)
│   │   │   ├── cloud_sync_codecs.dart          # 全域云同步编解码、脱敏与 Diff 入口 (供应商/会话/Diff 分部位于 cloud_sync/)
│   │   │   ├── skill_package_service.dart      # 技能目录/ZIP 安全导入、应用托管存储、资源读取与整包导出
│   │   │   ├── annotation_overlay_renderer.dart # 批注与角色锚点覆盖层 Flutter 离屏绘制服务
│   │   │   ├── secret_store.dart             # API 密钥/云同步令牌存储边界抽象 (SecretStore / SharedPreferencesSecretStore)
│   │   │   ├── config_service.dart             # 全局协调配置与统一串行写队列 (工作台/布局/窗口偏好分部见 config_service_studio_prefs.dart)
│   │   │   ├── session_log_service.dart        # Pi 官方标准 JSONL 会话记录与外置附件存储 (解析与附件编解码分部见 session_log_codec.dart)
│   │   │   ├── usage_ledger_service.dart       # Token 增量账本记录、去重与多维聚合统计
│   │   │   ├── llm_model_fetcher.dart          # 在线拉取远程 LLM 模型列表与能力元数据自动解析
│   │   │   ├── models_dev_catalog.dart         # models.dev 在线模型能力目录拉取与模糊匹配
│   │   │   └── window_state_service.dart       # 桌面端窗口尺寸、坐标与最大化状态监听与防抖持久化
│   │   └── repositories/
│   │       ├── board_layout_store.dart         # 自由大画布布局 canvas_board.json 与 board_refs/ 独立持久化存储服务
│   │       ├── novelai_repository.dart         # 图片历史索引、LRU 缓存、缩略图与生成管线中枢
│   │       ├── novelai_repository_inpaint.dart # 局部修复 / 焦点特写 / AI 整图编辑仓储管线分部
│   │       └── novelai_repository_upscale.dart # 超分放大 (官方/RTX)、手动保存、外部导入与历史清理分部
│   │
│   └── ui/                                     # 表现层 (Flutter Widgets & MVVM)
│       ├── core/
│       │   ├── theme/
│       │   │   ├── app_theme.dart              # 工作台主题体系与 Notion 风格调色板 (支持 MD3 种子注入强调色)
│       │   │   ├── app_colors_extension.dart    # 语义色彩设计令牌 ThemeExtension (可被 MD3 令牌覆盖强调色族)
│       │   │   ├── app_accent_controller.dart   # 主题强调色全局单一事实源 (默认蓝/跟随图片/手动种子 + MD3 方案)
│       │   │   ├── md3_accent.dart              # MD3 DynamicScheme 取色令牌 (8 种方案，Dislike 修正+tonal palette 映射)
│       │   │   └── theme_mode_controller.dart   # 主题模式控制器 (system/light/dark → MaterialApp.themeMode)
│       │   └── widgets/
│       │       ├── app_transitions.dart        # 通用动效库入口 (分部位于 transitions/: content / feedback / motion / routes)
│       │       ├── resizable_split_view.dart   # 可自由拖动分割线的三栏自适应布局容器
│       │       ├── custom_title_bar.dart       # 顶部沉浸式自定义标题栏 (窗口拖拽与最小化/最大化/关闭)
│       │       ├── context_menu.dart           # Notion 风格右键菜单 (图标、快捷键与分隔线)
│       │       ├── app_color_picker_dialog.dart   # 通用 HSV 取色器弹窗 (渐变滑杆/预设色板/十六进制输入)
│       │   └── smooth_scroll_controller.dart # 平滑滚轮控制器 (重写 pointerScroll 为 160ms 平滑滑动)
│       └── features/
│           ├── settings/                       # 全局配置管理中枢
│           │   ├── views/
│           │   │   └── settings_dialog.dart    # 全局设置整页壳 (七栏导航 + 悬浮保存坞，布局分部见 settings_dialog_layout.dart)
│           │   └── widgets/
│           │       ├── settings_shared.dart    # 设置域共享件 (卡片/可选卡外框/响应网格/切换胶囊/密钥框/输入装饰)
│           │       ├── skill_settings_actions.dart # 预设页与扩展页共用的技能 CRUD/导入导出/恢复默认操作封装
│           │       ├── general_settings_tab.dart # 常规页 (次级区块分部位于 general/general_settings_sections.dart)
│           │       ├── image_save_template_settings.dart # 图片路径模板表单 (宏插入/示例/预览/校验提示)
│           │       ├── models_settings_tab.dart # 模型页 (草稿与网格/绘图区块分部位于 models/)
│           │       ├── presets_settings_tab.dart # 预设页 (草稿与操作/筛选分部位于 presets/)
│           │       ├── extensions_settings_tab.dart # 扩展页：技能库与 MCP 服务管理 (卡片/批量导入弹窗分部位于 extensions/)
│           │       ├── cloud_sync_settings_tab.dart # 云同步页：v2 多域开关、E2EE 密钥、差异预览与同步历史
│           │       ├── defaults_settings_tab.dart # 默认页：出厂默认生图参数与 Agent 轮数限制
│           │       ├── bill_settings_tab.dart  # 账单页：Token 用量多维账本与明细表格
│           │       ├── model_card.dart         # 模型小卡片 (选中态/能力胶囊/参数配置)
│           │       ├── model_profile_dialog.dart # 单模型档案弹窗 (上下文长度/思考格式/图像输出能力配置)
│           │       ├── skill_card.dart          # 技能卡片 (复用 SettingsSelectableItemCard)
│           │       ├── skill_editor_dialog.dart  # 技能文档编辑、包内资源清单与保存校验
│           │       ├── tool_card.dart           # 工具卡片 (复用 SettingsSelectableItemCard)
│           │       └── tool_editor_dialog.dart  # 自定义模板工具编辑弹窗
│           └── studio/                         # 核心工作台功能区
│               ├── view_models/                # Studio 状态管理中枢 (薄协调器 + 10 个独立 Scoped 领域控制器)
│               │   ├── studio_view_model.dart  # 状态协调中枢：init/updateConfig/flush/dispose (共享底座见 studio_vm_core.dart)
│               │   ├── studio_vm_hosts.dart    # 各独立领域控制器的最小宿主适配器集合
│               │   ├── chat/chat_session_controller.dart # 对话流/会话管理/消息树回溯/草稿/提问卡片独立控制器
│               │   ├── canvas/canvas_gallery_controller.dart # 主画板选图/历史图库/自适应取色/水印导出独立控制器
│               │   ├── workbench/workbench_controller.dart # 工作台参数/多角色/精准参考/Vibe/图生图独立控制器 (隔离三栏重建)
│               │   ├── library/prompt_library_controller.dart # 词库 CRUD/待整理区独立控制器 (云同步与向量检索分部见 prompt_library_sync_vectors.dart)
│               │   ├── library/inbox_organizer_controller.dart # 待整理区后台整理 Agent 独立控制器
│               │   ├── sync/cloud_sync_controller.dart # 全域云同步 v2 独立控制器 (Cloudflare Workers + D1)
│               │   ├── inpaint/inpaint_controller.dart # 局部修复/蒙版撤销栈/AI 整图编辑独立控制器
│               │   ├── board/board_controller.dart # 自由大画布独立领域控制器 (批注/便签/连线操作分部见 board_controller_actions.dart)
│               │   ├── comfyui/comfyui_controller.dart # ComfyUI Bridge 连接探测/选项清单/排队出图独立控制器
│               │   ├── layout/layout_controller.dart # 布局持久化独立控制器 (分割线/页签/高度/UI 缩放防抖落盘)
│               │   ├── harness/studio_tool_assembler.dart # Agent 工具与 LLM/压缩 Provider 纯装配器
│               │   ├── studio_vm_harness.dart   # Harness 分部：LLM 切换/思考强度切换/预设技能工具与 MCP CRUD
│               │   ├── studio_vm_generation.dart # 生图分部：生图/新版超分/RTX 放大/实时预览/体力池查询
│               │   ├── studio_vm_slash.dart     # 斜杠分部：实现 _StudioSlashHost 最小适配并委托分发器
│               │   ├── slash_command_dispatcher.dart # 无状态斜杠指令分发器 + SlashCommandHost 最小接口 (解耦环依赖)
│               │   ├── streaming_controllers.dart # 高频瞬态控制器 (StreamingTextController / LiveProgressController)
│               │   ├── chat_checkpoints.dart   # 消息树分支检查点 (回溯视图数据模型)
│               │   ├── param_snapshot_journal.dart # 生图参数快照日志 (记录 Agent 参数修改差异)
│               │   └── slash_command_catalog.dart # 内置斜杠指令目录单一事实源 (自动补全与 /help 共享)
│               ├── views/
│               │   ├── studio_view.dart        # 工作台主界面：三卡片自适应组装与壳层状态路由
│               │   ├── studio_view_shortcuts.dart # 全局快捷键、双击 ESC 回溯与 Ctrl+V 粘贴路由分部
│               │   └── studio_view_mobile_chrome.dart # 窄屏顶栏与底栏提示点组件分部
│               └── widgets/
│                   ├── studio_sidebar.dart      # 最左侧图标导航栏 (参数/提示词/参考/修复/词库五页切换)
│                   ├── parameter_card.dart      # 左侧面板薄壳容器：四页 AppPageStack + 底部生成坞
│                   ├── parameters_page.dart     # 页面一：模型选择/分辨率/采样算法/CFG/高级选项/水印面板
│                   ├── prompts_page.dart        # 页面二：正负提示词双模式与提示词扩展甲板
│                   ├── precise_reference_page.dart # 页面三：精准参考/Vibe/图生图管理 (卡片分部位于 reference/precise_reference_cards.dart)
│                   ├── inpaint_page.dart        # 页面四：Notion 极简修复卡片 (局部修复/焦点特写/AI 整图编辑)
│                   ├── prompt_library_view.dart # 页面五：全屏词组合预设库画廊 (分部位于 prompt_library/: toolbar / toolbar_controls / galleries / card_primitives)
│                   ├── inpaint_canvas_overlay.dart # 独立单图修复画板 (分部位于 inpaint/: controls / painters / gestures / layout)
│                   ├── prompt_extension_deck.dart # 提示词扩展甲板 (多角色 ↔ 固定词缀左右滑动切换)
│                   ├── character_card_item.dart # 单角色编辑卡片 (角色名/启停/位置胶囊/正负词拖拽调高)
│                   ├── character_position_canvas_view.dart # 画板角色位置交互层 (连续锚点拖拽/5x5 网格/悬浮控制)
│                   ├── chat_image_attachment.dart  # 用户对话图片附件 (归一化 ≤1024px PNG 缩略预览)
│                   ├── prompt_editor_card.dart  # 通用提示词编辑卡片 (只读提示/输入框/工具条/快捷操作)
│                   ├── prompt_edit_actions.dart  # 光标标签操作共享工具 (权重增减/禁用/格式化/快捷键共用)
│                   ├── prompt_resize_handle.dart # 高度拖拽手柄 + ResizableTextField 自适应输入框
│                   ├── prompt_combo_card.dart   # 词组合预设画廊卡片 (预览缩略图/追加覆盖/右键菜单)
│                   ├── prompt_combo_edit_dialog.dart # 词组合新建与编辑弹窗 (分部位于 prompt_combo_editor/: drafts / sections / refs / pickers)
│                   ├── rich_prompt_text_controller.dart # NovelAI 富文本语法高亮控制器 (权重/记号淡显/分类着色)
│                   ├── tag_autocomplete_overlay.dart # 标签自动补全悬浮锚点 (光标跟随/键盘导航/防抖检索)
│                   ├── tag_autocomplete_card.dart   # Danbooru 浮动补全建议卡片 (分类色彩/中英双语/热度计数)
│                   ├── tag_suggestion_tile.dart  # 标签分类胶囊与热度计数展示小组件
│                   ├── tag_browser_dialog.dart  # Danbooru 标签灵感库弹窗 (精选分类与高频词速查)
│                   ├── tag_inspiration_presets.dart # 标签灵感库数据源 (官方专属分组置顶 + 内置精选分类)
│                   ├── fixed_affixes_panel.dart # 固定词缀编辑面板 (前缀/后缀独立拖拽调高)
│                   ├── generate_dock.dart       # 底部操作坞：账号等级/体力池状态/免点标识 + 动态主生成按钮
│                   ├── resolution_pad_picker.dart # 2D 可视化分辨率画板与常用比例预设
│                   ├── watermark_pad_picker.dart # 水印设置面板 (可见水印/自动对比度/智能选位/盲水印强度与载荷)
│                   ├── watermark_position_overlay.dart # 水印 2D 交互画板 (拖拽选位/缩放手柄/滚轮微调)
│                   ├── canvas_position_floating_controls.dart # 角色与水印悬浮控制栏 + 滚轮循环切换
│                   ├── metadata_reader_dialog.dart # Notion 极简元数据解析弹窗 (参数网格/角色卡/Raw/一键回填)
│                   ├── clipboard_image_action_dialog.dart # 全局 Ctrl+V 粘贴图片动作选择弹窗 (读元数据/精准参考/Vibe/大画布)
│                   ├── palette_inspector_dialog.dart # 图片调色盘弹窗 (主色网格/MD3 方案亮暗预览/一键设主题强调色)
│                   ├── image_canvas_card.dart  # 中间面板：大图交互画板主壳 (支持拖入带元数据图片自动识别)
│                   ├── image_stream_view.dart  # 流式生图渲染视图 (生图卡片/大图展示分部位于 canvas/image_stream_cards.dart)
│                   ├── image_canvas_actions.dart # 画板右上浮动工具条 (复制脱敏/复制原图/新版超分/打开目录)
│                   ├── canvas_history_sidebar.dart # 画板历史侧栏 (缩略图轮播/多重角标/右键管理)
│                   ├── canvas_overlays.dart     # 画板悬浮覆盖层 (新图到达横幅/未读状态)
│                   ├── freeform_annotation_board.dart # 自由大画布主壳 (无限漫游缩放/节点摆放/连线交互)
│                   ├── board_toolbar.dart      # 大画布顶部浮动工具坞 (漫游/框选/图钉/便签/参考图/适应视口)
│                   ├── board_image_card.dart   # 图片节点卡片 (顶栏拖拽/连线端口/圈选批注/手柄缩放)
│                   ├── board_note_card.dart    # 便利贴节点卡片 (顶栏拖拽/连线端口/Markdown 文本编辑)
│                   ├── board_wire_painter.dart  # 大画布连线与背景网格分层绘制器 + 落点命中测试
│                   ├── annotation_history_strip.dart # 批注模式历史侧栏 (拖拽历史图片作为参考图进画布)
│                   ├── image_lightbox.dart     # 全屏沉浸式灯箱看图组件
│                   ├── agent_chat_card.dart    # 右侧面板：AI 对话主壳 (顶栏与消息列表视图分部位于 chat/agent_chat_card_views.dart)
│                   ├── agent_chat_messages.dart # 对话消息平铺渲染块 (消息行与流式 Markdown 分部位于 chat/)
│                   ├── agent_chat_blocks.dart  # 折叠块、思考链块与工具结果平铺组件
│                   ├── agent_chat_input_bar.dart # 底部多模态输入栏 (联想浮层与模型思考选择分部位于 chat/)
│                   ├── cloud_sync_popover.dart # 全局云同步快捷弹窗 (状态卡/自动同步开关/范围概览/最近记录)
│                   ├── cloud_sync_diff_dialog.dart # 云同步差异预览与同步历史弹窗 (共享状态卡与卡片分部位于 cloud_sync/)
│                   ├── slash_command_overlay.dart # 斜杠指令建议面板与自动补全悬浮窗
│                   ├── agent_rewind_view.dart   # 历史时刻回溯视图 (双击 ESC 唤出)
│                   ├── agent_session_list_view.dart # 会话抽屉列表视图 (管理多会话)
│                   ├── inline_agent_question_card.dart # ask_user 结构化提问内嵌卡片
│                   ├── app_dropdown.dart / app_number_slider.dart / app_segmented_controls.dart (+ app_segmented_cards.dart) / app_toggle_controls.dart # 见 lib/ui/core/widgets/
│                   └── studio_shared.dart       # 共享原子组件 (分组标题/清空按钮/Token 状态条/StudioBadgePopDot)
```

---

## 3. 核心子系统架构与数据流

### 3.1 AI Harness 运行时架构与自适应压缩

`AgentHarness` 是极简 Agent 调度的核心，基于流式事件驱动（Event Stream）：

```mermaid
sequenceDiagram
    participant User as 用户 / UI
    participant VM as StudioViewModel
    participant Harness as AgentHarness
    participant Compaction as 上下文压缩器
    participant LLM as OpenAICompatibleProvider
    participant Tools as AgentToolRegistry

    User->>VM: 发送用户消息 (支持图片附件)
    VM->>Harness: send(prompt, images)
    loop Harness 循环 (最多 maxTurns 轮)
        Harness->>Compaction: 估算当前上下文 Token 用量
        opt 使用量超过安全窗口的 70%
            Harness->>Compaction: 启动单飞后台快照任务 (不阻塞主请求)
            Compaction->>LLM: 用配置的压缩模型分批生成摘要 (默认主模型)
            Compaction-->>Harness: 版本校验后原子提交摘要与窗口起点
        end
        opt 达到安全窗口上限
            Harness->>Compaction: 等待任务完成，仍超窗则报错而非盲发
        end
        Harness->>LLM: 发送请求 (含系统提示词 / 摘要 / 工具定义 / 历史消息)
        LLM-->>Harness: SSE 流式推送 (思考链增量 + 正文增量)
        Harness-->>VM: 40ms 节流分发 ThoughtDelta / ContentDelta
        alt 模型发起工具调用 (ToolCall)
            LLM-->>Harness: ToolCallEvent
            Harness->>Tools: execute(toolCall, context)
            Tools-->>Harness: ToolResult
            Harness-->>VM: ToolResultEvent (更新 UI / 执行生图等)
        else 纯文本回答完成
            LLM-->>Harness: MessageDoneEvent
        end
    end
    Harness-->>VM: TurnCompleteEvent / 落盘 Pi JSONL 会话
```

- **上下文用量与后台压缩**：
  - 聊天输入栏显示当前请求上下文估算、窗口、占比、笔记数量与后台状态，不与累计账单混淆。有效响应的 `usage.total` 为用量锚点，后续消息增量估算；不重复加入系统开销。压缩、模型切换或遗忘后丢弃旧锚点，重新计入系统、工具 Schema、摘要、笔记及折叠图片；非 ASCII 文本保守按每字符一 Token 估算。
  - `agent_compaction.dart`：安全窗口为模型窗口减预留（预留最多占窗口 1/4）；默认在其 70% 启动单飞后台快照压缩，主回复继续运行，临近上限才等待。若仍超窗则明确报错。近期预算默认 20,000，且最多占安全窗口 1/3；切点不拆散工具调用与结果。
  - 设置 → 默认 → 上下文管理可独立开关自动/后台压缩，选择已有供应商及模型，或跟随主模型（选择失效时也回退主模型）。仍复用 OpenAI 兼容协议及供应商思考格式，不引入其他原生协议；压缩用量独立计入实际压缩模型的账单。
  - 小窗口压缩模型采用分批迭代摘要，不再直接截掉超长历史。流闲置超时、错误、空摘要或无压缩收益时保留原上下文。会话切换、回溯、记忆修改、模型配置变化与销毁均使旧快照失效，晚到结果不得跨会话提交。
- **回复编号与会话笔记**：
  - `AgentMessage.replyNumber` 为稳定回复编号，界面显示 `#N`，模型请求携带 `[回复 #N]`，原文不被改写。新回复递增，回溯后不复用已分配编号；旧会话按历史顺序补号。
  - `context_memory.dart` / `agent_context.dart` 管理本会话笔记和请求侧释放状态；`context_memory` 工具支持 `list`、`add_note`、`delete_note`、`forget_reply`、`read_reply`，遵守预设白名单。笔记最多 64 条，每条 2,000 字符；回复列表分页 50 条，原文分页 8,000 字符。所有写操作同时接受单数与复数参数（`text`/`texts`、`id`/`ids`），一次调用即可批量保存、删除或释放复数条目；批量释放逐项处理，不存在的编号只作部分失败提示，全部失败才按错误返回。
  - **批量工具参数约定**：凡以 ID/编号定位多条目集合的 Agent 工具均同时提供单数与复数参数（`id`/`ids`、`annotation`/`annotations`、`title`/`entries`、`skill_name`/`skill_names`、`url`/`urls`），新增与修改同理（`characters`、`updates`）。批量写入前先整体校验规格，再一次性落盘（批注批量新增只写盘一次），部分失败只作提示、全量失败才报错，避免模型为清理复数条目反复往返调用。
  - 释放旧回复时同时省略其工具结果，以固定占位保留编号；原始用户要求不删除，当前轮回复及已进入摘要的回复不能单独释放。必要信息可先存为笔记，之后仍可按编号读取原文；笔记仅为参考数据，不覆盖系统规则。
  - `SessionLogService` 在 JSONL 消息中保留应用消息 ID 和编号，以同目录 `.jsonl.context.json` 原子写入摘要、窗口、笔记、释放集合及编号高水位。恢复先校验消息 ID 前缀，拒绝过期分支检查点；切换/新建会话隔离记忆，删除会话同时删除检查点。原始消息在 UI 与磁盘 JSONL 中**完整保留**。
- **回复收尾与持久化性能**：流结束先通知最终消息与输入栏状态，再刷新会话列表。`SessionLogService.listSessions()` 异步枚举目录，以文件大小和修改时间缓存轻量元数据，仅将变化文件的读取与 JSONL 解码交给 Isolate，避免每轮在 UI 线程重解析所有含图片的历史。`UsageLedgerService.record()` 立即更新内存，后台单飞合并快照、Isolate 编码并异步原子写盘；退出通过 `flush()` 等待最终快照。
- **视觉附件单次展示与 1024 像素降采样**：
  - 视觉模型在多轮对话中如果不断重新读取旧大图，会导致上下文迅速爆满并破坏 Prompt Cache。
  - 系统引入 `imageEpoch` 机制：**图片只给模型看一次**（设置 → 默认 → 上下文管理新增「图片持久发送」开关，开启后历史轮次图片不折叠、每轮原样重发，默认关闭）；旧轮次历史图片自动折叠为固定占位文本，仅当前轮新增附件与画板审查结果发送图片数据；
  - `VisionImageCodec` 统一将视觉图片等比缩放至最长边 ≤ 1024px 并转码为 PNG，显著降低多模态 Token 消耗；模型若需查看微观细节，可显式指定 `full_resolution: true` 请求未压缩原图。

---

### 3.1.0 工具调用协议与渠道兼容

- **原生协议 ID 修复**：`tool_call_ids.dart` 在请求侧规范化空、非法或重复的工具 ID，同步按原 ID/工具名/顺序配对结果，确保 Claude 中转上游要求的全请求 ID 唯一性。新 SSE 调用也与历史 ID 去重；UI 与磁盘历史不被重写，旧会话无需删除。展示层 `AssistantMessageItem` 以消息 ID + 工具 ID + 调用位置作为组件 Key，兼容旧历史中的重复/空 ID，避免撞键并保留各工具块独立折叠状态；回归见 `agent_composer_stop_and_rewind_test.dart`。
- **提示词工具调用**：设置 → 模型 → 供应商配置中的开关默认关闭，`LlmProviderConfig.promptToolUse` 随供应商 JSON 持久化。用于 Claude 等渠道原生工具协议不兼容，也适用于只支持聊天的渠道；不是自动失败重试切换。开启后 `PromptToolCodec` 将白名单内的工具 Schema 注入系统文本，历史调用转换为 Hermes 风格 `<tool_call>` JSON，结果转换为用户消息中的不可信 `<tool_response>` JSON；完全不发送 `tools`、`tool_choice`、`tool_calls`、`tool_call_id` 或 `tool` 角色。
- **解析与执行边界**：仅解析正文里的独立调用块，思考、围栏、引用与行内示例不执行。增量正文保持流式输出，调用需包含严格 JSON 对象与对象类型的 arguments，单块 64 KiB、每条回复最多 32 个调用。完整流结束后才一次性提交；非法/截断/越权调用整组拒绝，格式错误仍消费尾部 usage。实际执行复用 Harness 的串行工具链、预设权限、点数确认、取消及轮数收尾，不执行任意脚本。
- **图片与上下文**：请求转换发生在 imageEpoch 折叠之后。原生模式对齐 `reference/pi`：`tool` 角色只回传文本与调用 ID，连续工具结果全部配对后，再插入携带来源标识与 `image_url` 的 `user` 多模态消息；不把图片放进网关可能丢弃的 `tool.content` 数组。兼容模式的工具结果本就以 `user` 多模态消息回传，提示词明确文本调用协议不关闭视觉输入。已折叠图片不重新发送，直接用户附件路径不变。`llm_tool_image_request_test.dart` 从 Harness 到实际 HTTP 请求验证两种模式的用户/工具附件、单轮多个工具结果连续配对以及跨轮折叠；额外协议文本通过 `LlmRequestOverhead` 纳入无用量锚点时的上下文估算。压缩模型也沿用所属供应商开关，无工具摘要轮只要求直接回答。
- **画板工具原图懒加载**：恢复历史时 `NaiGeneratedImage.bytes` 有意为空，缩略图可见不代表原图已进入内存。`view_canvas_image` 与 `view_image_annotations` 通过宿主注入的 `NovelAiRepository.loadHistoryImageBytes` 按需读取 LRU/磁盘中的原图缓存；不误用缩略图或带水印导出图。原图缺失、空文件或加载异常明确返回工具错误，不再以空 base64 假报“已附图”。批注仅返回文本或模型无视觉能力时不读原图；回归 `canvas_tool_lazy_image_test.dart` 覆盖真实持久化恢复、重复加载、缺失/空图及工具 → Harness → HTTP 的多轮图片请求。
- **参考与回归**：通过 AnySearch 参考 [Qwen Function Calling / Qwen-Agent](https://qwen.readthedocs.io/en/latest/framework/function_call.html)；协议与重复 ID 用 `prompt_tool_use_test.dart` 覆盖，现有思考、缓存与供应商装配行为继续由对应测试验证。提示词协议依赖模型遵守格式，不保证所有渠道表现一致。

### 3.1.1 标准技能包导入与资源按需加载

- **入口与格式**：设置 → 预设 → Available Skills → 导入技能。支持桌面文件夹、`.zip` / `.skill`（ZIP 容器）以及单个 `.md` 或粘贴 SKILL.md。包内须有唯一的 `SKILL.md`，允许外层包装目录；多个技能应分别导入。移动端使用文件导入，不把 SAF 目录 URI 当普通磁盘路径。参考格式：[Agent Skills specification](https://agentskills.io/specification)。
- **元数据**：`Skill.fromSkillMd` 用 `package:yaml` 解析多行、引号、嵌套字段；`extraFrontmatter` 保留 `license`、`compatibility`、`metadata`、`allowed-tools` 等。旧版无包技能 JSON 与无 Frontmatter 文本继续兼容。标准包校验 ID 与 description；`allowed-tools` 仅保存为元数据，不提升工具权限。
- **存储与确认**：`SkillPackage` 仅为内存预览，取消不落盘；确认保存后 `SkillPackageService` 将技能根目录下的文件复制到 `getApplicationSupportDirectory()/skill_packages/pkg_<随机键>/`，不依赖原始导入路径。`Skill.packageId`、`resourcePaths` 与元数据沿用 `agent_custom_skills_json` 持久化，二进制资源不塞进 SharedPreferences。文件写完才提交配置，配置失败回收本次安装；技能写入串行，正常退出等待写队列。删除只清理托管副本，重名导入拒绝静默覆盖。
- **编辑与启用**：编辑保留配套资源和扩展元数据，改 ID 同步预设引用；逻辑 SKILL.md 以配置中的最新 Skill 为准，资源读取/ZIP 导出使用此最新正文。保存失败保持编辑器与草稿，原文模式复制不覆盖未同步的新文本。内置预设保持只读，导入后提示复制预设并启用技能；自定义预设在设置草稿中勾选新技能，保存设置后生效。
- **渐进式披露**：默认 `load_skill(skill_name/skill_names)` 只返回指令与首屏文件清单；`list_resources=true` 配合 `offset` / `limit` 分页列资源（默认 60，最多 100 条）。`skill_name + path/paths` 按技能根目录相对路径读取，最多 8 个文件；文本按字符分页，默认 4,000、单文件最多 12,000、批量正文预算 16,000 字符。单张图片在视觉模型下沿用 `VisionImageCodec` 和 `imageEpoch` 管线；非文本二进制可整包导出。脚本可阅读和导出，**不执行**；读取和列清单均受当前预设技能白名单与 `load_skill` 工具权限约束。
- **导出与边界**：卡片导出保存完整 ZIP（最新 SKILL.md + 资源字节），编辑器仍可单独复制 SKILL.md。包体和解压总量上限 32 MiB、单文件 8 MiB、SKILL.md 256 KiB、512 个文件。ZIP 解压检查实际输出大小与 CRC，拒绝加密、不支持的压缩算法、路径穿越/绝对路径、链接/特殊文件、Windows 设备名/ADS、大小写重名与文件目录冲突；忽略 `.git`、`__MACOSX`、`.DS_Store`。读取时重新校验资源清单及托管目录边界。
- **回归**：`skill_package_test.dart`、`skill_package_view_model_test.dart`、`skill_editor_package_test.dart` 覆盖格式往返、源目录脱离后读取、安全边界、分页权限、持久化回滚、并发重名、编辑保留资源及保存失败；无真实 NovelAI 请求。

---

### 3.2 NovelAI 服务架构与点数保护机制

所有与 NovelAI 官方的交互严格由 `NovelAiService` 与 `NovelAiRepository` 统一封装管理：

```mermaid
graph LR
    Req["生图 / 超分请求"] --> Lock["全局串行并发锁 (AsyncLock)"]
    Lock --> Check["AnlasCalculator (Opus 免费检测 / 计费预估)"]
    Check --> HTTP["HTTP 请求 (image.novelai.net)"]
    HTTP -->|429 频控| Backoff["退避 2500ms 重试"]
    Backoff --> HTTP
    HTTP -->|200 OK| ZipStream["内存 ZIP 数据流 (package:archive)"]
    ZipStream --> Pipe["图像导出管道 (WatermarkService)"]
    Pipe --> Cache["未保存缓存目录 (<saveDir>/cache/)"]
    Pipe --> Root["正式存储目录 (<saveDir>/)"]
```

- **全局并发锁 (`AsyncLock`)**：所有发送至官方端点的绘图（`/ai/generate-image`）与新版超分（`/ai/upscale`）请求必须通过 `AsyncLock.runExclusive()` 执行，确保全局并发恒为 1，杜绝并发封号或频控惩罚。
- **429 速率限制退避**：遭遇 HTTP 429 时，内部自动退避 2500ms 并执行单次安全重试。
- **内存 ZIP 解包**：完全基于纯内存字节解压，无须落盘临时中间文件。
- **Opus 免点数保护与 Anlas 计费算法 (`AnlasCalculator`)**：
  - 现代全系计费公式：`ceil(2.951823174884865e-6 × 像素数 + 5.753298233447344e-7 × 像素数 × 步数) × 模型倍率`；
  - 严谨的 Opus 免费档判定：`像素 ≤ 1,048,576` 且 `采样步数 ≤ 28` 且 `nSamples == 1`；同时监控 V5 专属体力池透支状态。
- **新版超分协议 (2026-08 官方换代)**：
  - 切换至 `https://image.novelai.net/ai/upscale` Multipart 表单端点；新超分模型固定倍率输出，不再传递 `scale` 参数；输出物理尺寸直接从返回图像字节解码获取。

---

### 3.2.1 Windows RTX 本地放大

- **入口与依赖**：Windows 图片右键菜单只提供一个「RTX 放大」入口；设置 → 常规 → RTX 放大可选 2× / 4×，默认 2×，以 `AppConfig.rtxUpscaleScale` / `novelai_rtx_upscale_scale` 持久化。执行时冻结倍率及其余配置，不受处理期间改设置影响。不访问 NovelAI、不使用点数或 API Key，也不依赖 ComfyUI/Python/额外模型包。需要支持 RTX VSR 的 NVIDIA RTX 显卡和新版驱动，质量与启用状态由 NVIDIA 的视频超分设置控制。
- **参考实现**：协议参考 [Chromium 的 NVIDIA VSR 扩展](https://chromium.googlesource.com/chromium/src/+/main/ui/gl/swap_chain_presenter.cc) 与 [mpv d3d11vpp](https://github.com/mpv-player/mpv/blob/master/video/filter/vf_d3d11vpp.c)，而不是调用 ComfyUI 节点。`windows/runner/rtx_upscale.cpp` 经 CMake 编译为与主程序同目录的 `rtx_upscale.exe`，随 Windows 构建安装；GPU 与 PNG 编解码均在独立进程，避免堵塞 Flutter UI。
- **原生管线**：WIC 解码 BGRA → D3D11 视频处理器转换 NV12 → NVIDIA PPE 扩展 (`version=1, method=2, enable=1`) 开启 VSR → BGRA 回读 → WIC PNG 输出。显式选择 NVIDIA 适配器，扩展失败明确报错，不自行回退普通插值；奇数宽高补边后按原尺寸裁切，透明通道独立重采样保留。输入边长 ≤4096，输出边长 ≤8192 且总面积 ≤32 Mi 像素。
- **生命周期与落图**：`RtxUpscaleService` 使用私有临时目录与非 Shell 参数调用，禁止重复启动，2 分钟超时杀进程，取消与退出亦终止运行并清理临时文件。`StudioViewModel.upscaleRtx` 捕获右键目标及配置快照；仓储取消代次覆盖原图懒加载和解码阶段，落盘开始后视为提交。原图缺失/空图/输出不可解码不登记成功，结果以实际尺寸重新嵌入参数，复用 `_persistImageFiles` 的历史、原图缓存、自动保存、元数据与水印顺序；`{prefix}=rtx_upscaled`、`{type}=upscale`，原图片不被覆盖。
- **验证**：`rtx_upscale_test.dart` 覆盖懒加载、尺寸/透明通道、历史恢复、脱敏导出、命名、缺图/损坏输出、无密钥调用、重入与 ComfyUI 模式下的取消。设置环境变量 `RTX_UPSCALE_EXE` 为构建出的 worker 绝对路径可额外启用真实 RTX 2×/4×测试；无 RTX CI 默认跳过该硬件测试。

---

### 3.3 局部修复与焦点特写管线 (Inpaint Pipeline)

局部修复体系彻底将常规修复与焦点特写在几何、潜空间与渲染层面进行了无缝统一：

```mermaid
graph TD
    UserSelection["用户操作 (选区框选 / 画笔描边 / 批注选区)"] --> MaskGen["构建蒙版 (正向描边 > 选区，橡皮擦穿透)"]
    MaskGen --> ModeBranch{"修复模式"}
    
    ModeBranch -->|焦点特写 Focus| Geometry["resolveGeometry (按上下文外延扩展)"]
    Geometry --> LatentScale["等比上采样至 1MP 潜空间 (64 网格对齐)"]
    LatentScale --> Quantize["quantizeMaskToLatentGrid (8px 潜空间网格量化)"]
    
    ModeBranch -->|常规修复 Standard| StdGeom["resolveStandardRequestSize (原图 64 网格对齐)"]
    StdGeom --> Quantize
    
    Quantize --> API["调用官方 Infill API"]
    API --> Dilate["合成蒙版网格膨胀 4 格 + 前缀和盒式模糊羽化 (20px)"]
    Dilate --> Composite["缩小后 BlendMode.alpha 无缝回贴原图"]
    Composite --> Result["产出无缝高质量修复大图"]
```

- **潜空间量化与无缝回贴**：
  - 焦点模式将局部重绘区域外延 padding 后，等比拉伸至 1MP 潜空间以激发模型最佳细节表现；
  - 蒙版上传前严格按 8px 潜空间网格（Latent Grid）进行中心采样与量化，与官方服务端计算网格完全对齐；
  - 生成结果返回后，回贴算法对量化蒙版执行 4 格膨胀，并采用 \(O(1)\) 时间复杂度的双重盒式模糊进行平滑羽化，彻底消除回贴硬接缝与色环。
- **批注与修复智能联动**：
  - 允许通过 `annotation_id` 将画板上的矩形选区或图钉锚点一键带入修复模式；
  - 严格遵循**区域与提示词解耦**原则：批注仅提供修复几何区域，提示词默认复用当前工作台提示词，严禁盲目复制用户在批注便签中记录的修改抱怨文本。

---

### 3.4 图像导出管道与水印系统 (Watermark & Export Pipeline)

所有落盘存储或剪贴板导出的图片，均流经 `WatermarkService.processExportImage` 单一管道：

$$\text{原始原图} \xrightarrow{\text{步骤 1}} \text{可见水印合成} \xrightarrow{\text{步骤 2}} \text{元数据脱敏/嵌入} \xrightarrow{\text{步骤 3}} \text{Koch-Zhao DCT 盲水印嵌入} \xrightarrow{} \text{最终导出图}$$

1. **可见水印合成**：支持 2D 归一化位置、缩放与透明度；
   - **自动对比度 (`autoContrast`)**：智能采样水印覆盖区域背景亮度，自适应调整水印亮暗色彩；
   - **智能选位 (`autoPosition`)**：下采样后计算图像 Sobel 梯度能量积分图，通过滑窗迅速寻找画面细节最少、视觉干扰最低的平坦区域放置水印。
2. **元数据处理**：根据设置保留、更新或彻底脱敏抹除 PNG 的 `Title`/`Software`/`Comment` 等私有文本块。
3. **Koch-Zhao DCT 盲水印隐写**：
   - 采用 DCT 中频系数对能量差隐写算法，通过伪随机序列打乱，将载荷（魔数 + 长度 + CRC16 + 文本）循环冗余嵌入图像 8×8 频域块；
   - 提取时通过多数投票机制还原文本，具备优异的抗轻微重编码与抗截断鲁棒性。

---

### 3.4.1 图片命名宏与目录归档

- **设置入口**：设置 → 常规 → 图片命名模板。`AppConfig.imageSaveTemplate` 以 `novelai_image_save_template` 持久化；空串使用 `{prefix}_{date}_{time}_{seed}`。模板相对于本地存储目录，`/` 或反斜杠用于分目录，文件末尾自动补 `.png`（已写 `.png` 时不重复）。修改模板只影响之后的导出，不搬动已有文件。
- **宏清单**：`{prefix}` 来源前缀、`{type}` (`generate` / `inpaint` / `ai_edit` / `upscale` / `comfyui`)、`{date}` (`yyyyMMdd`)、`{time}` (`HHmmss`)、`{year}` / `{month}` / `{day}`、`{seed}`、`{model}`、`{width}` / `{height}` / `{resolution}`、`{steps}` / `{cfg}` / `{sampler}` / `{scheduler}`、`{prompt}`（基础提示词，会暴露在文件名中）。支持 `{date:yyyy-MM-dd}` / `{date:HHmmss_SSS}` 等格式；格式字符仅允许 `y M d H m s S` 与点、下划线、空格、短横线，不允许在格式内部生成目录。
- **示例**：`{date:yyyy-MM}/{model}/{seed}_{time}` → `2026-09/nai-diffusion-5-full/42_030405.png`；`{type}/{date:yyyy-MM-dd}/{resolution}_{seed}` 按来源与日期分目录。
- **命名单一事实源**：`ImageSavePathService` 负责校验、宏展开与净化；`GeneralSettingsDraft` 生成预览和校验状态，表单仅展示。宏读取成品的参数、种子、生成时间快照，隔天手动保存仍使用图片原日期。`NaiGeneratedImage.outputModel` 为外部编辑模型保留真实 ID；ComfyUI Bridge 不提供 checkpoint 名时固定为 `comfyui`，超分继承源图模型。ComfyUI 采样参数宏是工作台快照，不保证等于未下发字段的工作流实际参数。
- **覆盖范围**：NovelAI 普通/流式生图、普通/流式修复、AI 编辑、超分、ComfyUI 与手动保存共用 `_persistImageFiles`。ComfyUI 成品也落原图缓存并按自动保存开关导出，尺寸取返回字节的实际解码值。Agent 工具同步透传模板及全局水印/脱敏/原图保留设置。
- **安全与冲突**：不允许绝对路径、`..`、空目录或占用根下的 `cache` / `board_refs`；宏值先净化，提示词中的斜杠不会生成目录。Windows 设备名、尾随点空格、控制字符被净化，Unicode 按 UTF-8 字节截短；模板最长 512 字符、最多 7 层子目录，展开相对路径预算 180 字节（冲突编号另计）。无效模板在设置中阻止保存，外部损坏配置在导出时回退默认模板。
- **无覆盖落盘**：`ImageFileStore` 检查子目录链接逃逸，以 `File.createSync(exclusive: true)` 占位，已有同名文件/目录自动递增 `_2`、`_3`。成品与 `_raw` 副本作为配对路径共同选取编号，写入异常清理本次占位，不触碰旧文件。
- **缓存隔离**：`cache/` 原图仍使用内部平铺命名，且同样不覆盖；命名模板不改变历史索引、画布布局或缓存清理语义。正式导出失败时保留缓存和未保存状态，支持修改目录或模板后重试。导出处理顺序仍为可见水印 → 元数据 → 盲水印。

---

### 3.4.2 安卓图片持久化与系统导出

- **目录能力分离**：安卓 `FilePicker.getDirectoryPath()` 返回的公共目录即使存在、已获 SAF 授权，也不等于 `dart:io` 能写 PNG、JSON 与子目录。`ImageStorageDirectoryService` 在启动及目录配置变更时验证普通绝对路径，通过独占临时子目录与 JSON 读写探针检查持久化能力；仅清理自身探针，不修改已有文件。
- **旧配置修复**：保留仍可读写的旧目录；空串、相对路径、`content://` URI 或不可写目录回退 `getApplicationDocumentsDirectory()/NovelAI_Output`，修正后写回 `novelai_save_dir`。安卓应用目录也失败时显式抛错，不再退成空串导致仅存内存；桌面自定义目录语义不变。
- **界面入口**：安卓设置页目录只读，不再提供公共目录选择器。内部图片缓存、正式导出、历史索引与画布沿用同一仓储和持久目录，自动保存关闭时也可重启恢复未保存图片。应用私有图片会随卸载/清除应用数据删除，设置页明确提示。
- **MediaStore 公共图库导出 (2026-12)**：安卓成品导出不再依赖 SAF 单文件写入，改经 `MainActivity` 原生平台通道 (`novelai_harness/media_store`) 写入系统媒体库：
  - **手动导出** (长按图片 → 保存到文件夹)：优先写入用户自选 SAF 导出目录 (含命名模板子目录)；未选择或授权失效时回退 `MediaStore.Images` `RELATIVE_PATH` 写入公共 `Pictures/NovelAI/<命名模板子目录>`，再失败回退 `FilePicker.saveFile(bytes:)` SAF 单文件导出 (iOS 维持 SAF 不变)。
  - **自选导出目录 (2026-12)**：设置页 → 常规 → 导出文件夹 (仅 Android) 提供 SAF 目录选择器 (`ACTION_OPEN_DOCUMENT_TREE`)，选中后原生侧 `takePersistableUriPermission` 持久化读写授权 (重启仍生效)；`AppConfig.androidExportTreeUri` 落盘 content:// 树 URI。成品经 `DocumentsContract.createDocument` 逐段写入 (子目录按需创建，同名自动改名不覆盖)；写入前原生校验持久授权 (`persistedUriPermissions`)，失效则回退默认图库。设置页启动时经 `getTreeInfo` 校验授权与显示名，被撤销则清空展示。
  - **自动保存联动**：`AppConfig.androidGalleryExport` (默认开，设置页 → 常规 → 同步导出到系统图库) 开启时，`StudioViewModel._syncGalleryExportHook` 向 `NovelAiRepository.galleryExportFn` 注入导出钩子：自选目录存在时写入该目录树，否则写系统图库 `Pictures/NovelAI/<模板子目录>`；钩子抛错被仓储吞掉不阻塞落图，未保存缓存与关闭开关时不触发。手动导出与自动联动均复用 `MediaStoreService` (Dart 侧封装，含平台判定与通道注入，`MediaStoreException` 携带原生错误码)。
  - **剪贴板复制**：安卓 `Pasteboard` 插件不支持写入，复制图像改走同通道 `copyImage` —— 字节写入应用缓存 `clipboard/` 子目录 (仅保留最近 8 个)，经 `FileProvider` 转为 `content://` URI 后 `ClipData.newUri` 放入系统剪贴板；完整 PNG 字节含元数据，聊天/编辑类应用可直接粘贴。清单注册 `WRITE_EXTERNAL_STORAGE` (maxSdk 28) 与 FileProvider paths。
  - **回归覆盖**：`media_store_export_test.dart` 覆盖通道参数透传、异常映射 (`PERMISSION_DENIED` 判定)、空字节/非安卓拒绝、仓储钩子的成品字节一致性、抛错不阻塞主流程与未保存不触发；Kotlin 侧经 `:app:compileDebugKotlin` 编译门禁。
- **回归覆盖**：`android_image_persistence_test.dart` 覆盖目录回退、保留旧数据、探针清理、配置修复落盘、运行时变更以及自动/手动保存下新 ViewModel 重启恢复和懒加载原图；所有绘图请求均 Mock。

---

### 3.5 自由大画布与动态连线架构 (Freeform Canvas Board)

自由大画布支持无限漫游、多图参考、矩形/图钉批注与便利贴动态连线：

- **局部通知与覆盖重绘架构 (`BoardController` + `BoardLiveOverrides`)**：
  - 画板内部节点、便签、连线与批注变更仅经 `BoardController` 自身 `ChangeNotifier` 触发 `FreeformAnnotationBoard` 局部 `ListenableBuilder` 重建，不引发外层工作台全局重建；仅批注模式开关切换或历史选中图批注同步时触发宿主壳全局广播。
  - 卡片拖拽、选区调节与手柄拉伸期间，完全通过 `ValueNotifier<BoardLiveOverrides>` 局部驱动，连线层 `BoardWirePainter` 仅重绘连线 CustomPaint，绝不在拖拽过程中频繁触发 `notifyListeners()`，确保 60fps 满帧丝滑交互。
- **分层绘制与命中测试**：
  - 背景网格位于卡片底层（`painter`），动态连线位于卡片顶层（`foregroundPainter`），节点卡片位于中间；
  - 连线端口支持一对多关系，参考图与便利贴连线自动进行锚点边缘回缩，避免遮挡编号徽章。

---

### 3.6 StudioViewModel MVVM 分部组合与领域控制器架构

为了避免单一 ViewModel 文件膨胀为千行上帝类，`StudioViewModel` 采用 Dart `part` + `Mixin` 分部组合，并试点将高内聚的自由大画布状态迁出为独立控制器 `BoardController`（经 `BoardControllerHost` 最小接口与宿主通信）：

```mermaid
classDiagram
    class StudioViewModel {
        +init()
        +updateConfig()
        +selectModel()
        +board: BoardController
    }
    class _StudioCore {
        <<Fields>>
        +appConfig
        +activeTab
        +historyImages
        +currentImage
    }
    class _StudioLayoutMixin
    class _StudioHarnessMixin
    class _StudioGenerationMixin
    class _StudioInpaintMixin
    class _StudioChatMixin
    class _StudioSessionsMixin
    class _StudioCharactersMixin
    class _StudioSlashMixin
    class _StudioLibraryMixin
    class _StudioComfyMixin
    class BoardController

    StudioViewModel --|> _StudioCore
    StudioViewModel ..> _StudioLayoutMixin
    StudioViewModel ..> _StudioHarnessMixin
    StudioViewModel ..> _StudioGenerationMixin
    StudioViewModel ..> _StudioInpaintMixin
    StudioViewModel ..> _StudioChatMixin
    StudioViewModel ..> _StudioSessionsMixin
    StudioViewModel ..> _StudioCharactersMixin
    StudioViewModel ..> _StudioSlashMixin
    StudioViewModel ..> _StudioLibraryMixin
    StudioViewModel ..> _StudioComfyMixin
    StudioViewModel *-- BoardController
```

- **`_StudioCore`**：统一定义所有私有核心状态字段与数据访问契约；
- **各领域 Mixin 与控制器**：将布局、Harness 调度、生图流水线、修复处理、对话与流式节流、会话分支、角色管理、词库、ComfyUI 桥接等逻辑拆分到独立分部；斜杠指令收口至无状态 `SlashCommandDispatcher` + `SlashCommandHost` 契约以解耦 `chat/sessions` 环依赖，自由大画布批注域独立为 `BoardController`。

---

### 3.6.1 工作台参数持久化

- **完整快照**：`ConfigService.saveStudioParameters` 将 `NaiGenerationParams.toJson()` 与可复用修复设置合写到 SharedPreferences 的 `novelai_studio_parameters`。覆盖模型、宽高、Prompt Guidance / CFG、CFG Rescale、步数、采样器、噪声调度、种子数值/模式/时机、张数、质量词开关/档位、UC 档位、透明背景、正负提示词、固定词缀以及角色提示词/坐标/定位模式；修复保存模式、强度、噪声、外延、画笔大小、独立提示词/模型/采样覆盖项及 AI 编辑比例/分辨率。选区、笔迹、蒙版包围盒不保存，也不从损坏或旧快照恢复，避免套用到另一张图。
- **恢复与默认值**：启动优先读完整快照；缺失字段或无快照时兼容旧版提示词/角色/种子散项及设置页默认值。工作台调整不反写默认设置；用户显式修改默认设置时，仅将改动项应用到工作台，不因保存主题等无关设置重置现有参数。损坏 JSON/类型回退，不阻塞启动。
- **保存时机**：`_StudioCore._scheduleParameterSave()` 统一 300ms 防抖，写入按调用顺序串行，防止慢旧快照覆盖新值。UI、Agent、元数据回填、回溯及普通/ComfyUI 生图自动变更种子均沿用此入口。
- **正常退出**：`WindowStateService` 拦截系统关闭请求，标题栏也走同一 `closeWindow()`；通过宿主注入的 `beforeClose` 回调等待 `StudioViewModel.flushPendingSaves()`（参数、待保存布局、全局配置、会话与异步账本写队列），再采集一次最终窗口状态并销毁窗口。`ConfigService.saveConfig()` 按调用顺序串行提交，只写变化字段；UI 缩放和窗口状态也跳过未变化值，避免 Windows 每个 setter 都重写偏好文件的开销。失败字段标记为未确认，重试不受 SharedPreferences 乐观缓存影响。重复关闭合并，参数保存失败则保留窗口以便重试。启动尚未恢复本地参数时关闭不写空默认值，也不等待账号网络查询。强制终止进程不属于此保证范围。

---

### 3.7 标签补全多源合并管线 (Tag Suggestion Pipeline)

标签自动补全、标签灵感库、提示词高亮与 Agent 离线标签检索均汇聚到 `TagDictionaryService.search()` 单一漏斗，内部按四个数据源公平打分合并：

```mermaid
graph TD
    Query["查询词 (光标前活跃片段)"] --> Scan["_scanEntries (后台常驻 Isolate 线性扫描)"]
    Scan --> Danbooru["① Danbooru 离线词库 32万+ 条<br/>assets/danbooru.tsv (count<10 已过滤)"]
    Scan --> Special["② NovelAI 官方专属词条<br/>nai_special_tags.dart (与 Danbooru 同构)"]
    Query --> Year["③ 年代标签动态合成<br/>year XXXX (主线程，任意年份)"]
    Query --> Combo["④ 词组合预设库<br/>PromptLibraryService (category==null 时)"]
    Query --> Online["⑤ 在线语义检索 (可选注入)<br/>DanbooruSearchService"]
    Danbooru --> Dedup["_dedupeSuggestions 同名去重<br/>(官方词条胜出 + 热度/别名合并)"]
    Special --> Dedup
    Year --> Dedup
    Combo --> Dedup
    Dedup --> Sort["总分降序 + take(limit)"]
    Online --> Merge["UI 层二次归并"]
    Sort --> Merge
    Merge --> LRU["查询结果 LRU 缓存 (500 条上限整表清空)"]
```

- **官方专属词条同构合并**：`nai_special_tags.dart` 按官方文档 (docs.novelai.net/en/image/tags) 分节维护 Quality / Aesthetic / Complexity / Dataset / Alpha / Renamed / Other 七组词条 (含中文释义、模型可用范围、改名标签旧写法别名)，在解析层转成与 Danbooru 同构的 `_DictEntry` 参与**同一次扫描**。因此词条恒定可用：词库未加载、资产缺失或热替换为空时依然能补全官方专属词。
- **等效热度加权 (`_kNaiSpecialBoost = 92`)**：专属词条没有 Danbooru 热度计数 (`postCount = 0`)，若不加权会被任何有热度的同档位词条挤到末尾 (输入 `best` 时 `best quality` 排在 `bestiality` 之后)。按「等效 10 万热度」(`log(1e5) × 8 ≈ 92`) 加权后：胜过冷门 Danbooru 词条，但仍让位于 `long hair` (616 万) 这类超高频词——加权只影响总分，不影响展示计数，短前缀查询的热度排序不被破坏。
- **改名标签别名优先**：官方因 `|` 是提示词混合分隔符而改名的词条 (`tachi-e` → `character image`、`eyepatch bikini` → `square bikini`、`v` → `peace sign` 等)，旧写法走 `aliases`；专属词条的别名匹配**先于**中文释义包含匹配判定，使旧语法以别名档位 (800) 而非中文包含档位 (300) 命中新词条，同时保留 `matchedAlias` 供补全卡展示「别名: tachi-e」。Danbooru 侧打分顺序保持原样不变。
- **年代标签动态合成**：官方 `year XXXX` 可填任意年份，词典无法穷举，故不入静态清单，由主线程按查询前缀实时合成 (当前年份倒序至 1900)；四位完整年份走精确档、部分前缀走前缀档，不越级抬高。`translationOf` / `categoryOf` 对年代标签按需还原，因此提示词高亮无需词条落表。
- **同名去重与字段合并**：`transparent background`、`alpha transparency`、`visual novel cg` 等词条 Danbooru 与官方两侧都存在，去重时保留携带官方分组胶囊 (`NAI·画质` 等) 与模型可用范围说明的专属词条，并合并 Danbooru 侧的热度计数、别名与更高分值。
- **反查表覆盖**：专属词条在词库加载与热替换后写入 `_tagToZh` / `_tagToCat` 并覆盖同名 Danbooru 释义，使 `rich_prompt_text_controller` 的分类着色与中文释义对官方专属词同样生效；服务构造时先行播种，保证词库加载前也能高亮。
- **UI 分组呈现**：标签灵感库 (`tag_inspiration_presets.dart`) 以 `kTagInspirationGroups` 将官方专属词条按文档分节置顶 (`NAI·画质` / `NAI·美学` / … / `NAI·年代`)，其后才是人工维护的通用灵感分类；灵感库无别名胶囊，故改用 `galleryZh` 补齐改名标签的旧写法说明，补全卡则用 `displayZh` 避免与别名胶囊重复。

---

### 3.8 ComfyUI 模式与 AI Bridge 驱动管线 (ComfyUI Mode)

工作台支持把生图后端从 NovelAI 官方接口切换为本地/局域网 ComfyUI，经 PromptToolkit 插件的 AI Bridge (`/pt/ai/*` HTTP 路由) 驱动：

```mermaid
graph LR
    VM["_StudioComfyMixin"] --> Probe["fetchBridgeState (注册表探测)"]
    Probe --> Catalog["fetchOptionCatalog (/object_info)"]
    VM --> Push["推送参数"]
    Push --> P1["PromptPanel (正向词)"]
    Push --> P2["ResolutionMasterPT (宽高)"]
    Push --> P3["ParamsPanelPT (负向词/steps/cfg/seed/denoise/sampler/scheduler)"]
    VM --> Queue["POST /pt/ai/queue (前端排队)"]
    Queue --> Poll["轮询 /pt/ai/image/latest"]
    Poll --> Fetch["/pt/ai/image/raw 拉全分辨率字节"]
    Fetch --> Record["recordComfyUiImage 统一落图管线"]
```

- **采样器与调度器实时获取**：ParamsPanelPT 节点新增 `sampler_name` / `scheduler` 组合 widget (选项实时取自 ComfyUI 采样器注册表 `comfy.samplers.KSampler.SAMPLERS/SCHEDULERS`，自定义节点注册的扩展采样器自动出现)；工作台连接成功后经标准 `/object_info/ParamsPanelPT` 端点拉取可选值 (旧版插件无该字段时回退 `/object_info/KSampler`)，参数页以两栏下拉呈现，首项「跟随工作流」表示不下发该字段、保留画布节点自身设置。
- **配置持久化**：`AppConfig` 的 `comfyUiEnabled` / `comfyUiBaseUrl` / 三个目标节点 id 覆盖与 `comfyUiSampler` / `comfyUiScheduler` 全部经 SharedPreferences 落盘 (`novelai_comfyui_*` keys)。
- **旁路语义**：ComfyUI 模式下质量词/UC 预设拼接与 Token 上限计数全部旁路 (UI 层隐藏入口)，Anlas 恒为 0；生图流程为 探测 → 解析目标节点 (显式配置优先，缺省取注册表第一个) → 推送参数 → 排队 → 轮询新图 (基线时间戳之后才算，15 分钟超时) → 拉字节登记历史。
- **协议事实源**：`reference/PromptToolkit` 的 `nodes/ai_bridge.py` (注册表 + 路由) 与 `web/ai_bridge.js` (widget 双向同步，1.5s 推送节流)；Bridge 图片注册表仅保留最新 50 张并自动清理过期文件。

### 3.9 网络搜索与正文提取 (AnySearch)

Agent 对话可联网检索：AnySearch (`https://api.anysearch.com`) 三端点经 `AnySearchService` 统一封装，工具层提供 `web_search` / `get_search_domains` / `web_extract` 三件套：

- **鉴权双模式**：`AppConfig.anySearchApiKey` (设置页 → 常规 → 网络搜索) 存在时携带 `Authorization: Bearer`；否则匿名访问 (限流较低)。密钥经工具构造注入的同步 getter 实时读取，修改后无需重启。
- **统一信封解析**：响应 `{code, message, data}`；`code != 0` 或 HTTP >= 400 抛 `AnySearchException` (含 `request_id`)；匿名额度耗尽时响应可能携带 `auto_registered` 新 Key——仅透传给用户去设置页手动配置，绝不自动落盘。
- **垂直领域约束**：17 个领域 (finance/academic/legal/code 等) 的搜索必须先 `get_search_domains` 查目录获取 `sub_domain` 路由键与必填参数，再在 `web_search` 的 `sub_domain`/`params` 中传入；`WebGetDomainsTool` 在本地校验领域合法性后才发请求。
- **批量与截断**：`web_search` 支持 `queries` 1~5 条并行检索；`web_extract` 正文超过 12000 字符截断并标注，防止超长页面撑爆上下文；提取结果首行固定附加「不可信内容」警示，防范页面注入。
- **工具权限**：三件套均纳入 `PresetToolKeys`，内置预设全部默认开放。
- **协议事实源**：AnySearch 官方 Skill (github.com/anysearch-ai/anysearch-skill) 的 `doc_spec.md` 与 `constants.json`。

### 3.10 窄屏布局与二维拖动

- **紧凑布局（方案 A：底部主导航 + 顶部语境子导航）**：窄屏（`width < 900`）`StudioView` 的三卡片仍由横向 `PageView` 承载（`生图` / `画板` / `助手`），词库与设置以不卸载 `PageView` 的覆盖层挂载。**底部主导航**收敛为 4 个一级入口（`生图` `segmented_pill_0`、`画板` `segmented_pill_1`、`助手` `segmented_pill_2`、`词库` `mobile_nav_library`），均复用 `AppNavTile(axis: Axis.vertical)`（统一选中底色/边框，支持图标右上状态圆点指示）。**顶部语境子导航**（`_MobileTopBar`）：移动端总高 44 逻辑像素（桌面窄窗仍复用 32px 标题栏样式并保留窗口按键）；生图页左侧渲染 `参数` / `提示词` / `修复` 二级胶囊切换，画板页展示当前画布模式/状态徽章及快捷修图按钮，右侧常驻全局`设置`入口（`mobile_nav_settings`）；位于词库或设置覆盖层时点击底部一级入口会直接退出覆盖层并切至目标页。软键盘弹出时隐藏底部快捷栏，换页时释放输入焦点，草稿保留在 ViewModel。
- **手机局部修复一体化工作区**：在窄屏工作台切入「局部修复」页时，`ParameterCard(compact: true)` 内置渲染一体化工作区（上方 `InpaintRepairCanvas` 蒙版画板 + 中部 `mobile_inpaint_params_toggle` 可折叠 `InpaintPage` 参数抽屉（`Visibility(maintainState: true)`，发起执行时自动折叠）+ 底部 `GenerateDock`），工具坞窄屏横向自适应滚动不溢出；`ImageCanvasCard(compact: true)` 在第 2 页保持专注作品流浏览，不再跨页被修复蒙版劫持。
- **跨页自动跳转、手势隔离与批注历史选图**：在工作台（非修复页）点击生成自动跳往画板页，启动角色位置编辑自动跳往画板页并在完成后返回来源页，在画板点选修复自动切回工作台「局部修复」，进入批注模式自动前往画板页、发送批注给 AI 后跳往助手页；批注期间第 3 页仍保持 `AgentChatCard` 与常规助手对话可达。为消除触摸手势冲突：局部修复页、批注模式与画板角色位置编辑期间外层 `PageView` 切为 `NeverScrollableScrollPhysics()` 锁定横向滑页；`PromptExtensionDeck` 在窄屏限定仅顶部 44px 标题栏响应左右滑动切栏；`FreeformAnnotationBoard` + `BoardAnnotationToolbar` 在窄屏新增「历史记录」（`board_pick_history_ref_button`）底部网格选图弹窗，补足无桌面拖放时的参考图添加能力。
- **手机画板底部统一操作栏与 ActionSheet**：`ImageCanvasCard(compact: true)` 移除原本会碰撞遮挡的左下参数角标与右下悬浮保存键，改用单行 `MobileCanvasActionBar`（左侧分辨率与可点复制 Seed，右侧一键修图、批注、生成后可选保存、更多 `⋯`），并为流式卡片留足底部避让边距；点按`⋯` 或长按卡片均呼出 `showMobileImageActionSheet`（与桌面右键菜单复用 `buildImageContextMenuActions` 与 `saveOrExportSelectedCanvasImage`）。
- **生成与对话操作区**：`ParameterCard → GenerateDock`、`AgentChatCard → AgentChatInputBar` 透传 `compact`，仅窄屏开启，桌面维持原布局。窄屏触屏控件统一到 48 逻辑像素：账号徽章 + 点数 + 完整 V5 体力条保留原信息密度，刷新与附件/发送/思考/模型选择均改由原子按钮与 `AppDropdown` 的 `pill` 变体承载（不改变桌面尺寸）。
- **手机对话框分层**：`AgentChatInputBar` 与桌面共用同一编辑器、控制器与按键链，仅重排布局：正文输入保持整行宽度（3 行后内部滚动），卡片内工具栏为「附件 → 模型选择 → 发送」，两者均无外框。思考档位与上下文用量收进输入框**上方的辅助抽屉**（`chat_aux_drawer_toggle`，默认折叠，仅一行「思考 … · 上下文 N%」摘要，展开后才渲染选择器与用量块）。`ChatContextStatus` 是唯一的上下文用量展示组件：桌面为悬停提示，手机为 48 像素可点区域，点按弹出底部抽屉展示模型、估算口径、会话累计用量与压缩状态，不再依赖悬停；流式输出期间发送键切换为停止键，补足手机无 Esc 的终止入口。
- **手势单一入口**：`lib/ui/core/widgets/app_pan_gesture_region.dart` 的 `AppPanGestureRegion` 不含业务状态，给分辨率画板、角色锚点、水印移动与缩放提供二维拖动。Flutter 默认 Pan 的触摸阈值高于单轴滚动，故按同一 `MediaQuery.gestureSettings` 将 Pan 接受阈值对齐单轴 Drag，使操作面先于祖先翻页/滚动识别；不在按下时独占事件，也不禁用外围滚动。已接受手势收到 `PointerCancel` 时转取消回调，不误走松手提交。
- **全屏大图与批注双指手势**：`AppScaleGestureRegion` 在第二触点落下、Scale 基准重建后接受手势，避免默认 span 阈值吞掉手机短距离捏合。大图保留单指平移、双击、居中滚轮动画与触控板；批注节点外层使用 `multitouchOnly`，单指仍用于节点编辑，空白背景独立保留单指漫游及加指捏合，竞技场保证不重复写矩阵。不会抢夺已经开始的单指节点编辑；节点上双指结束后剩余一指也不会误建批注。漫游工具在第二指落下时停止原始指针平移，缩放不丢弃微小增量，视口平移统一使用未受画板矩阵变换的局部坐标；矩阵仍由 ValueNotifier 驱动，不逐帧全局通知。批注顶部工具坞在窄屏横向滚动，末尾操作可达。`app_scale_gesture_region_test.dart`、`image_lightbox_test.dart` 与 `board_interaction_test.dart` 覆盖手机弹窗路由短捏合、编辑竞争、取消、慢速缩放与 UI 缩放下的精确漫游；图片瀑布流本身不启用卡内缩放。
- **切页保活**：窄屏三卡片由 `PageView` 承载，视口默认 `cacheExtent = 0`，离开视口的页面整个 Element 树会被卸载，切页往返会丢滚动位置、折叠状态与输入框高度。三张卡片统一套 `lib/ui/core/widgets/app_keep_alive_page.dart` 的 `AppKeepAlivePage`（`AutomaticKeepAliveClientMixin` 常驻保活 + 隐藏页 `TickerMode` 暂停离屏动画），行为与桌面三栏常驻页 `AppPageStack` 对齐；词库覆盖层用 `Visibility(maintainSize)` 承载，不卸载 `PageView`。
- **预览与提交**：分辨率、角色和水印拖动期间只更新局部预览，松手一次性提交 ViewModel，取消不写参数。水印缩放手柄完整放在父盒有效命中范围内，避免可见却点不到。`mobile_pan_gesture_test.dart` 逐帧验证横/纵/斜拖不移动外层 PageView/ListView、不逐帧全局通知，并覆盖松手、取消与外围正常滚动。


### 3.11 性能与资源生命周期

- **词库单份工作集**：后台模式就绪后，主线程释放完整 `_DictEntry` 列表，仅保留高亮/翻译索引及条数；首次加载与热替换串行。worker 的监听闭包不捕获 `_SearchInit`，只持有可替换的当前词条和 reply port，避免旧词库滞留。可变对象图经 SendPort 发送仍会复制，不能称作零拷贝；测试或 worker 不可用时保留本地搜索回退。
- **原图缓存统一**：`NovelAiRepository` 同时按 5 张和 64 MiB 淘汰大图，单张超预算图片允许独占缓存；`imageBytesNotifier` 只发布该缓存，不另存永久 Map。磁盘已有原图的历史/画布记录清空 `bytes`，当前选图与修复源按需固定驻留。没有磁盘副本的纯内存图片不能盲目清空。并发读取同一 ID 合并，目录切换/清理使晚到缓存提交失效；关闭时等待所有已启动读图和缩略图任务。AI 编辑、修复、超分、视觉工具及灯箱均显式懒加载原图。
- **缩略图先索引后加载**：历史恢复先返回轻量元信息，再渐进填充缩略图，不阻塞初始化；缩略图位于 `<saveDir>/cache/thumbnails/`，以规范化来源路径、文件大小/修改时间和版本辨别缓存。Skia 直接按最长边 240 解码，不先创建完整尺寸 Dart 像素图。缺失/截断缓存重建，来源变更清理旧版本，删图同步清理。缩略图不是导出文件，原图及水印语义不变。
- **修复与画布局部更新**：裁剪、双三次缩放、画笔蒙版栅格化及量化在 isolate 执行；修复预览仅更新 `inpaintPreviewNotifier`，不逐帧通知工作台。批注图片节点只挂载视口及预取边界内的卡片，拖动中保留活动节点；缩放按分档选择显示解码尺寸，连线仍使用完整模型，灯箱/修复继续加载全分辨率原图。
- **导出与写盘**：可见水印合成、Alpha LSB 脱敏和 DCT 盲水印复用一份 RGBA，在后台按原顺序处理，最后仅编码一次；无 Alpha 隐写的 PNG 脱敏直接处理 chunks，不无谓解码。DCT/IDCT 复用块级 scratch。`TransferableTypedData.fromList` 创建时仍复制一次，一次性 compute 的字节返回利用 `Isolate.exit` 直接移交，不再套第二层传输副本。成品/原图/cache 的独占路径占位语义不变，实际文件写入与 flush 改为异步，失败只清理本次占位。
- **会话恢复**：UI 使用 `loadSessionAsync` 后台读文件、解析消息树、解码附件和读取上下文检查点；异步重命名/回溯写入保留父链。会话导航和服务加载各自用代次拒绝晚到结果，切换、新建或删除不让旧恢复覆盖新会话；同步恢复 API 仅为旧调用兼容保留。
- **验证**：资源边界与缓存生命周期见 `performance_resource_regression_test.dart`；画布裁剪、异步会话父链及原图懒加载沿用对应回归。可单独执行 `flutter test tool/benchmarks/image_pipeline_benchmark_test.dart`，它使用合成 PNG 对比旧/新脱敏和冷/热缩略图，不属于默认测试发现范围，也不设易波动的时间门禁。一次同进程测试环境测得脱敏 832×1216 为 252→51 ms、3328×4864 为 2394→823 ms；20 张缩略图旧路径 1606 ms，新冷缓存 473 ms、热缓存 27 ms。不是 Release 或实际画布 FPS 结论，进程总内存与 GPU 帧耗时仍需实机 Profile 复测。

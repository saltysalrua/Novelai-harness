# AGENTS.md

## 项目概要
project:
  type: Flutter 跨平台应用 (Dart 3.14+ / Impeller 全平台渲染引擎 / Windows, macOS, Linux, Android)
  architecture: 三层架构 (Core Harness / Data / UI) + MVVM (StudioViewModel 薄协调器 + 10 个 Scoped 领域控制器 + CanvasModeController / SyncChangeBus；设置域收敛于 SettingsController)
  ui_style: Material 3 + 亮/暗/跟随系统主题 + MD3 动态强调色 (AppTheme / AppAccentController) + 统一设计令牌 (AppTokens / AppOpacity / ThemeContextX / AppMotion / AppHaptics / AppTooltip) + MiSans 字体 + 宽屏三栏/窄屏双舞台 (< 900px) + 中英多语言 (lib/l10n/ ARB)
  extras: Cloudflare Workers + D1 全域云同步 v2 (E2EE)、Windows RTX VSR 本地放大、多协议 LLM (OpenAI Chat/Responses、Anthropic、Gemini Interactions) + CodeMode + MCP (HTTP/Stdio)、本地量化语义向量/Rerank、ComfyUI Bridge、AnySearch
  details: 完整目录与架构见 ARCHITECTURE.md；LLM Prompt Cache 细则见 LLM_CACHING.md

## 常用命令
commands:
  run: flutter run -d windows # 或 macos / linux / android
  l10n: flutter gen-l10n      # 修改 lib/l10n/app_zh.arb 或 app_en.arb 后重新生成 AppLocalizations
  format: dart format lib test tool # 格式化 Dart 代码 (Worker 代码在 cloudflare/prompt-library-sync 执行 npm run format)
  format_check: dart run tool/gates.dart format # 格式与 lint 门禁 (dart format + cloudflare worker npm run check，含 Biome 与 tsc -p jsconfig.json；首次需先在 cloudflare/prompt-library-sync 执行 npm ci)
  analyze: dart run tool/gates.dart analyze # 19 合 1 静态门禁 (gates self-check 词法与配置自检 + dart analyze 0 阻断诊断 + empty catch 基线棘轮 + MVVM 分层/全特性隔离/零循环依赖门禁 + AppRadius / AppSpacing / AppOpacity / AppMotion / monospace / l10n / debugPrint / 裸 Color / UI shadow & brightness / UI haptics & tooltip / 裸集合强转 / lib/data/ 数值强转 / About 版本号同步 / Cloudflare Worker 资产同步 / 开发者画板 @DevStory 注册表同步门禁)
  dev_stories: dart run tool/gen_dev_stories.dart # 扫描 lib/ui/developer/stories/ 下的 @DevStory 注解并生成 lib/ui/developer/generated_story_registry.g.dart (满足 Gate 19/19 同步门禁)
  self_check: dart run tool/gates.dart self-check # 单独运行 tool/gates/ 词法器、规则与 .gitleaks.toml 配置自检 (已内嵌于 analyze / pre-commit / CI)
  test_target: dart run tool/gates.dart test test/<target_test>.dart # 跑改动相关的单测 (隔绝本机凭据可加 --dart-define=HARNESS_AUTO_IMPORT_CREDENTIALS=false；复现 CI 分片可传 --total-shards=4 --shard-index=0)
  test_all: dart run tool/gates.dart test # 全量 Flutter 测试 (仅核心架构改动或发布前跑；支持 --total-shards=<N> --shard-index=<I>)
  build_linux: flutter build linux --release # Linux 桌面端发布构建冒烟检查 (与 CI build-linux-smoke 一致；需先启用 linux desktop 并安装 GTK/libsecret 依赖)
  build_android: flutter build apk --release --target-platform android-arm64 # Android arm64 发布 APK 构建冒烟检查 (与 CI build-android-smoke 一致；无需正式签名密钥时设置 ORG_GRADLE_PROJECT_requireReleaseSigning=false)
  android_lint: ORG_GRADLE_PROJECT_requireReleaseSigning=false gradle -p android -Ptarget-platform=android-arm64 :app:lintRelease # Android Lint 与 Kotlin 告警阻断检查 (与 CI android-lint 一致；需先执行 flutter pub get 生成 android/local.properties，并安装与 android/gradle/wrapper/gradle-wrapper.properties 匹配的 Gradle 9.9.4)
  cloudflare: dart run tool/gates.dart cloudflare # Cloudflare Worker 云同步门禁 (npm run bundle:check 干跑打包 + node --test 单测，与 CI 一致)
  cloudflare_bundle: npm --prefix cloudflare/prompt-library-sync run bundle:check # Cloudflare Worker Wrangler 打包与配置离线干跑检查 (wrangler deploy --dry-run，与 CI 一致)
  cloudflare_sync: dart run tool/sync_cloudflare_worker_assets.dart # 同步 Cloudflare Worker 源码与 wrangler.toml 到 assets/cloudflare_worker/ 与 lib/data/models/cloud_sync/cloudflare_worker_bundle.dart (满足 Gate 18/19 资产同步门禁)
  workflow_lint: dart run tool/gates.dart workflow-lint # GitHub Actions 工作流、Shell 钩子、Python 脚本与 composite actions 静态检查 (actionlint + shellcheck + py_compile + unittest tool/test_*.py + tool/workflow_lint.py，与 CI workflow-lint 一致；缺本地工具时默认 fail-closed 阻断，本地临时跳过缺失工具并仅运行已安装子检查需显式设置 GATES_ALLOW_MISSING_WORKFLOW_LINT=1，GATES_REQUIRE_WORKFLOW_LINT=1 优先级更高)
  secret_scan: gitleaks git --config .gitleaks.toml --no-banner --redact && gitleaks dir --config .gitleaks.toml --no-banner --redact . # 本地密钥扫描 (与 CI secret-scan 一致；pre-commit / pre-push 要求 PATH 中存在 gitleaks，缺失默认 fail-closed，本地临时跳过需显式设置 GATES_ALLOW_MISSING_GITLEAKS=1)
  install_hooks: dart run tool/gates.dart install-hooks # 一次性安装受版本控制的本地 Git hooks (core.hooksPath = .githooks)
  gates: dart run tool/gates.dart # 跨进程互斥的串行全量门禁 (format + analyze + flutter test + cloudflare [含 bundle:check] + workflow-lint)

## 什么时候做 (When)
when_to_do:
  before_coding:
    - 首次克隆启用钩子: 执行 dart run tool/gates.dart install-hooks 启用 .githooks/，后续 git commit 自动在隔离的暂存区快照 (git checkout-index) 上串行跑 format + analyze，并跑 staged gitleaks (受 .dart_tool/gates.lock 保护)，git push 按需在待推送提交快照上跑 cloudflare (check + bundle:check + test)、workflow-lint (.github/、.githooks/ 或 tool/*.py 变动时) 与 gitleaks 扫描；缺少 gitleaks 或 workflow-lint 工具均默认 fail-closed 阻断（本地临时跳过需显式设置 GATES_ALLOW_MISSING_GITLEAKS=1 或 GATES_ALLOW_MISSING_WORKFLOW_LINT=1，对应的 GATES_REQUIRE_GITLEAKS=1 / GATES_REQUIRE_WORKFLOW_LINT=1 优先级更高）
    - 查既有代码: 先搜索定位相关模块与实现，不要凭空臆造 API 或重复写逻辑
    - 查既有组件与令牌: 动笔写 UI 前先查 lib/ui/core/widgets/、lib/ui/shared/widgets/、lib/ui/core/theme/ (AppTokens / AppMotion / AppHaptics)、studio_shared.dart、settings_shared.dart，优先复用
  during_coding:
    - 分层实现: View 纯写布局和事件传递；业务状态收敛在 StudioViewModel / Scoped 领域控制器 / SettingsController；底层计算与数据收敛在 lib/data/ Service 与 Repository
    - 遵守架构硬边界: lib/core/ 零容忍不依赖 data/、ui/、package:flutter/ 与 dart:ui；view_models/ 不依赖 widgets/；非控制器 lib/ui/ 不直接依赖 core/harness/、data/services/ 或 data/repositories/（纯数据模型经 lib/data/models/harness_ui_models.dart 出口消费）；lib/ui/core/ 不依赖 lib/ui/shared/ 或 lib/ui/features/；lib/ui/shared/ 不依赖 lib/ui/features/；lib/ui/developer/ 作为顶层只读聚合宿主仅可单向导入纯展示组件（禁止导入 view_models/、data/services/、data/repositories/ 与 dart:io），且除 lib/main.dart 外任何业务模块禁止反向导入 lib/ui/developer/；全量 lib/ui/features/<feature>/ 目录（含 onboarding、settings、studio 及未来特性）保持严格零跨特性依赖（经 lib/ui/shared/contracts/ 单向契约交互），禁止新增任何跨层或跨特性依赖，保持零循环依赖
    - 核心业务调用单一服务:
        点数与免费判定: AnlasCalculator
        局部修复与几何回贴: InpaintService
        图片导出与水印管道: WatermarkService
        命名宏与无覆盖落盘: ImageSavePathService + ImageFileStore
        离线标签检索: TagDictionaryService
        配置串行写与密钥边界: ConfigService + SecretStore
    - 高频交互优化: 分割线拖拽、画布漫游、大画布节点拖拽 (BoardLiveOverrides)、修复画笔 (inpaint.previewNotifier) 与微调必须用 ValueNotifier 或图层隔离，不逐帧触发 notifyListeners()
    - 拆分大组件: 提炼为无状态、参数驱动的原子组件放 lib/ui/core/widgets/，不要按行数硬切，不复制代码
    - 开发者画板真实复用 (禁止山寨镜像): 开发者画板位于顶层 lib/ui/developer/，通过 lib/ui/developer/stories/ 下的 @DevStory 注解与 dart run tool/gen_dev_stories.dart 自动发现注册；新增原子组件、动效或需要隔离调试的纯展示业务组件时，按需在对应子域新增小而独立的 Story 文件并直接挂载真实生产 Widget，**严禁用基础原语手工仿画业务 UI 镜像**
    - 界面文案与本地化: 一律用官方大白话 (生成图片、开始修复、Opus 免费、需点数)，不加营销修饰后缀；**非必要不加说明性文字** (自解释标题/开关/控件不附加引导副标题或内部机制科普，仅保留必要动态状态、计费提示与破坏性确认)；新增用户可见文案须同步更新 lib/l10n/app_zh.arb 与 app_en.arb、执行 flutter gen-l10n，通过 context.l10n (原子件容错用 context.maybeL10n) 读取
  after_coding:
    - 格式检查: 执行 dart format lib test tool (改了 Worker 同步在 cloudflare/prompt-library-sync 执行 npm run format)，并运行 dart run tool/gates.dart format 确保格式门禁通过
    - 静态与架构门禁: 执行 dart run tool/gates.dart analyze，必须 19 项全绿 (0 自检失败、0 阻断诊断、0 空 catch 违规/陈旧基线、0 分层与跨特性/循环依赖违规、0 裸数字圆角违规、0 AppSpacing 标尺/存量基线违规、0 AppOpacity 标尺/存量基线违规、0 AppMotion 裸时长/运行期 .flipped 违规、0 裸 monospace 字面量违规、0 l10n 键对称与未使用违规、0 未受控 debugPrint 违规、0 裸 Color 字面量违规、0 UI 阴影与亮度硬编码违规、0 UI 触感与 Tooltip 违规、0 裸集合强转违规、0 lib/data/ 内联 as num 强转违规、0 About 版本号同步违规、0 Cloudflare Worker 资产同步违规、0 开发者画板 @DevStory 注册表同步违规)
    - 针对性验证: 若改动涉及既有测试或 Cloudflare Worker，跑对应的门禁确保绿灯即可，不强求每次全量跑

## 怎么做 (How)
how_to_do:
  dart_syntax:
    - 严格静态类型: analysis_options.yaml 已启用 strict-casts / strict-inference / strict-raw-types，严禁无理由 dynamic 或隐式强转 (仅外部原始 JSON 边界除外)
    - 遵守项目 Lint: 统一使用 package:novelai_harness/... 导入 (always_use_package_imports，零相对路径 export)，并满足 always_declare_return_types、avoid_dynamic_calls、avoid_void_async、cancel_subscriptions、close_sinks、directives_ordering、discarded_futures、only_throw_errors、prefer_const_declarations、prefer_final_locals、prefer_single_quotes、unawaited_futures、unnecessary_breaks、unnecessary_lambdas、unnecessary_parenthesis、use_colored_box、use_decorated_box、use_super_parameters
    - 条件分流优先使用 Pattern Matching 与 switch 表达式；私有变量与内部方法严格以 _ 开头，命名清晰直接
    - 错误处理与诊断: 禁止新增静默空 catch (...) {}，统一通过 DiagnosticLogger.logError(...) 记录错误、DiagnosticLogger.logInfo(...) 记录结构化运行信息（禁止在 DiagnosticLogger.setSink / setInfoSink 之外直接调用 debugPrint）；若删减了既有存量命中，须同步收紧 tool/gates/baselines.dart 中对应的 9 张对称精确棘轮基线表 (kEmptyCatchBaseline / kEmptyOnClauseBaseline / kEmptyCatchErrorBaseline / kDataToFlutterUiBaseline / kUiToCoreHarnessBaseline / kSettingsStudioCrossFeatureBaseline / kRawSpacingBaseline / kRawOpacityBaseline / kRawMotionDurationBaseline)
    - 杜绝废弃 API: 统一使用 withValues(alpha: ...) 替代 withOpacity；使用 CardThemeData 替代 CardTheme
  ui_components:
    - 原子组件保持纯粹: 无业务状态，不耦合 StudioViewModel / SettingsController，纯靠参数与事件回调驱动
    - 统一设计令牌: 圆角强制使用 AppRadius (静态门禁拦截裸数字 BorderRadius.circular(...))；间距用 AppSpacing (含半步令牌 xsSm / smMd / mdLg)；透明度用 AppOpacity；阴影与毛玻璃用 AppShadows / AppGlass；语义色彩与亮度/阴影快捷访问经 ThemeContextX (context.colors / context.isDarkMode / context.shadowSubtle 等) 读取；悬浮提示统一使用 AppTooltip
    - 动效与触感规范: 时长/曲线/位移使用 AppMotionDurations / AppMotionCurves / AppMotionDistances，并经 AppMotion.resolveDuration / resolveCurve / scrollTo 适配减弱动态效果；过冲曲线 (bounce / bounceStrong / digitPop / toggleBounce / tactileBounce / segmentSnap) 仅限几何变换，严禁用于透明度、颜色或模糊半径；触感与按压材质复用 AppHaptics、AppTactilePressable / AppTactileSurface
    - 统一样式与交互控件: 按钮、输入框、滑块、分组标题、胶囊选择器一律使用既有原子组件；模态浮窗复用 AppDialogScaffold(minimalChrome: true) + AppActionButton；底部弹层复用 showAppBottomSheet；二维/捏合手势复用 AppPanGestureRegion / AppScaleGestureRegion
    - 图标与文字视觉对齐: 单行「图标 + 文字」优先使用 AppIconLabel (底层通过 TextPainter 实测字体 PlaceholderAlignment.middle 中轴偏移并保留独立 Text 节点)，按字体真实光学中轴原生对齐，严禁用魔法数字 Transform.translate 偏移凑居中
    - 深色模式与切页动效: 深色模式卡片与缩略图禁止叠加彩色外发光或 spreadRadius 扩散阴影；多视图/双模式切换优先使用 AppPageStack 单向入场，避免 AnimatedSwitcher 交叉淡入淡出导致文字叠影残留
    - 开发者画板故事规范: lib/ui/developer/stories/ 下的每个 Story 保持单一子域与小文件体积，直接挂载真实生产组件（必要时先将耦合 ViewModel 的业务组件拆为纯展示 Widget + 薄绑定壳）并响应 DevStoryContext.triggerAllEpoch 全局重播；改动 Story 注解后运行 dart run tool/gen_dev_stories.dart 同步生成注册表

## 测试策略 (Testing)
testing:
  principle: 禁止“AI 自写实现 + 自写测试 + 自证通过”的形式主义测试；默认不新增测试
  default_rule:
    - 默认禁止新建 *_test.dart 文件
    - 冻结 Widget 测试: 禁止新增 UI 布局、样式调整、回调胶水类的 testWidgets 用例；UI 改动通过 dart run tool/gates.dart analyze + 受影响的既有核心测试 + 实际运行手验完成
  whitelist_only:
    - 仅当改动命中以下客观事实源领域时，才允许补充或更新纯 Dart 单元测试:
        1. 计费与额度公式 (AnlasCalculator)
        2. 外部协议编解码、加解密与状态机 (LLM 多协议、MCP Client、NovelAI API、ComfyUI Bridge、AnySearch、Cloudflare Sync v2 与 CloudSyncCrypto)
        3. 图像/修复/水印/元数据算法 (InpaintService、WatermarkService、ImageMetadataService、RTX worker 边界)
        4. 解析器、分词器与本地语义检索 (PromptAstEngine、PromptTokenCounterService、Skill YAML/ZIP、TagDictionaryService、VectorQuantizer、DanbooruVectorIndexService、PromptLibraryVectorService)
        5. 持久化安全边界、路径净化、账本与并发锁 (AsyncLock、ImageSavePathService、ImageFileStore、ConfigService、SecretStore、BoardLayoutStore、SessionLogService、UsageLedgerService)
  anti_tautology_rules:
    - 打破同源盲区: 修 Bug 时先依据真实报错日志、API 样本或复现输入写出“未修前必红 (Red)”的最小纯数据复现用例，再改业务代码
    - 严禁自证断言: 不准直接在测试中手动调用 widget.onChanged(...) 后断言本地临时变量，不准断言控件内部实现结构 (如 SliverChildListDelegate 或特定 Widget 实例身份)
    - 禁止按改动碎片建文件: 严禁新建 *_v2_test.dart、*_fix_test.dart、*_updates_test.dart；命中白名单的补充用例一律合入对应模块的既有测试文件
  run_scope: 改了哪里跑对应测试，正常改动不频繁全量跑 flutter test

## 什么不该做 (Never)
never:
  - 严禁为普通 UI 微调、开关渲染或无业务逻辑的胶水代码新建任何测试
  - 严禁并发调用 NovelAI 绘图或超分接口 (必须通过 AsyncLock.runExclusive() 串行执行，并发数恒为 1)
  - 严禁在高频拖拽、画布漫游或手势帧循环中调用 notifyListeners() 重建全局
  - 严禁绕过 AnlasCalculator 臆造生图或超分计费逻辑
  - 严禁颠倒图像导出处理次序 (固定顺序: 可见水印合成 -> 元数据脱敏/嵌入 -> DCT 盲水印嵌入)
  - 严禁每轮向多模态模型重复发送历史图片 (遵守 imageEpoch / 保留窗口规则与 <= 1024px 等比压缩)
  - 严禁在局部修复中把便签批注文本盲目当做生图提示词 (区域与提示词解耦，留空默认复用工作台提示词)
  - 严禁在 lib/ui/core/theme/ 之外写裸数字 BorderRadius.circular(...) (统一使用 AppRadius)
  - 严禁新增静默空 catch (...) {} 或遗留未收紧的 kEmptyCatchBaseline
  - 严禁引入循环依赖、相对路径 import/export 或突破 MVVM 分层边界 (如非控制器 UI 导入 data/services/ 或 data/repositories/、view_models/ 导入 widgets/、lib/core/ 导入 data/ 或 ui/ 或 package:flutter/ 或 dart:ui、ui/core/ 导入 ui/shared/ 或 ui/features/、ui/shared/ 导入 ui/features/)
  - 严禁将 AppMotionCurves 过冲曲线用于透明度、颜色插值或模糊半径
  - 严禁使用废弃的 Flutter API (如 withOpacity)
  - 严禁新建与既有原子组件功能重复的 UI 组件
  - 严禁在代码中硬编码任何 API Key、Token 或敏感私钥
  - 严禁提交未通过 dart run tool/gates.dart analyze 或破坏既有相关测试的代码

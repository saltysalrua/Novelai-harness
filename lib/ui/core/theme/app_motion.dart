import 'package:flutter/widgets.dart';
import 'package:novelai_harness/data/models/app_config.dart';

/// 全局动效时长令牌 (Motion Duration Tokens)
///
/// 映射自 `transitions.dev` `_root.css` 语义化时间刻度，统一应用内的入场、
/// 退场、微交互与循环动效节拍，避免孤立的硬编码毫秒数。
abstract final class AppMotionDurations {
  /// 40ms - 逐项交错延迟步长 (`--duration-stagger`)
  static const Duration stagger = Duration(milliseconds: 40);

  /// 45ms - 方案 C 物理按压直压到底时长
  static const Duration tactilePress = Duration(milliseconds: 45);

  /// 50ms - 思考状态切换间隙 / Tooltip 退场 (`--think-gap`, `--tt-out-dur`)
  static const Duration gap = Duration(milliseconds: 50);

  /// 60ms - 晃动恢复段 / 流式逐词间隔 (`--shake-dur-b`, `--stream-gap`)
  static const Duration shakeLegB = Duration(milliseconds: 60);

  /// 70ms - 数字跳入尾数交错延迟 (`--digit-stagger`)
  static const Duration numberStagger = Duration(milliseconds: 70);

  /// 80ms - 极微延迟、Tooltip 触发延迟、成功勾选路径延迟 (`--duration-micro`)
  static const Duration micro = Duration(milliseconds: 80);

  /// 150ms - 快速切换 (弹窗/下拉关闭、文本状态切换、Tooltip 入场) (`--duration-quick`)
  static const Duration quick = Duration(milliseconds: 150);

  /// 200ms - 交错文本静默淡出 (`--stagger` exit)
  static const Duration staggerExit = Duration(milliseconds: 200);

  /// 250ms - 标准轻快过渡 (图标切换、弹窗/下拉打开、标签滑动、页面侧滑) (`--duration-fast`)
  static const Duration fast = Duration(milliseconds: 250);

  /// 280ms - 条件控件显隐宽缩时长 (如移动端底栏下载键、标签退场)
  static const Duration morphVisibility = Duration(milliseconds: 280);

  /// 300ms - 卡片尺寸自适应 (`--resize-dur`)
  static const Duration cardResize = Duration(milliseconds: 300);

  /// 320ms - 头像/标签悬停抬升 (`--avatar-dur`)
  static const Duration avatarHover = Duration(milliseconds: 320);

  /// 320ms - SF Symbols 风格图标语义微动时长
  static const Duration iconMicro = Duration(milliseconds: 320);

  /// 340ms - 方案 E 滑块 / 二维选中框滑移时长
  static const Duration segmentGlide = Duration(milliseconds: 340);

  /// 400ms - 双弹簧果冻滑块物理模拟采样窗口（前沿快追 + 后沿收拢）
  static const Duration elasticPillGlide = Duration(milliseconds: 400);

  /// 350ms - 中等过渡 (面板关闭、Toast 打开、流式淡入) (`--duration-medium`)
  static const Duration medium = Duration(milliseconds: 350);

  /// 360ms - 方案 C 松手弹性回正时长
  static const Duration tactileRelease = Duration(milliseconds: 360);

  /// 400ms - 较慢过渡 (面板打开、骨架屏揭示、悬浮倾斜跟随) (`--duration-slow`)
  static const Duration slow = Duration(milliseconds: 400);

  /// 500ms - 强调时刻 (数字弹出、成功勾选、文本交错揭示) (`--duration-very-slow`)
  static const Duration verySlow = Duration(milliseconds: 500);

  /// 1000ms - 骨架屏单次脉冲 / 卡片倾斜回正 (`--pulse-dur`, `--tilt-return`)
  static const Duration hoverTiltReturn = Duration(milliseconds: 1000);

  /// 1200ms - 4x4 矩阵点阵加载器周期 (`--matrix-cycle`)
  static const Duration matrixCycle = Duration(milliseconds: 1200);

  /// 2000ms - 文字流光循环 / 思考状态停留时长 (`--shimmer-dur`, `--think-hold`)
  static const Duration shimmer = Duration(milliseconds: 2000);

  // --- 语义别名 (便于按组件场景直觉引用) ---

  /// 250ms - 模态框打开 (`--modal-open-dur`)
  static const Duration modalOpen = fast;

  /// 150ms - 模态框关闭 (`--modal-close-dur`)
  static const Duration modalClose = quick;

  /// 250ms - 下拉菜单打开 (`--dropdown-open-dur`)
  static const Duration dropdownOpen = fast;

  /// 150ms - 下拉菜单关闭 (`--dropdown-close-dur`)
  static const Duration dropdownClose = quick;

  /// 400ms - 面板展开 (`--panel-open-dur`)
  static const Duration panelOpen = slow;

  /// 350ms - 面板收起 (`--panel-close-dur`)
  static const Duration panelClose = medium;

  /// 350ms - Toast 弹入 (`--toast-open`)
  static const Duration toastOpen = medium;

  /// 250ms - Toast 收起 (`--toast-close`)
  static const Duration toastClose = fast;

  /// 150ms - 思考状态文本切换 (`--think-swap`)
  static const Duration thinkSwap = quick;

  /// 50ms - Tooltip 退场 (`--tt-out-dur`)
  static const Duration tooltipOut = gap;

  /// 80ms - Tooltip 悬停延迟 (`--tt-delay`)
  static const Duration tooltipDelay = micro;

  /// 200ms - 点击触发 Tooltip 延迟 (如表格角标说明)
  static const Duration tooltipTapDelay = staggerExit;

  /// 600ms - 窗口壳层/分割线 Tooltip 悬停延迟
  static const Duration tooltipChromeDelay = Duration(milliseconds: 600);

  /// 80ms - 错误晃动主摆幅段 (`--shake-dur-a`)
  static const Duration shakeLegA = micro;

  /// 500ms - 数字弹出动画 (`--digit-dur`)
  static const Duration numberPopIn = verySlow;

  /// 1000ms - 骨架屏脉冲 (`--pulse-dur`)
  static const Duration skeletonPulse = hoverTiltReturn;

  /// 400ms - 骨架屏内容揭示 (`--reveal-dur`)
  static const Duration skeletonReveal = slow;

  /// 90ms - 紧凑悬浮操作按钮 / 收起侧栏浮条急速淡出
  static const Duration compactButtonHide = Duration(milliseconds: 90);

  /// 110ms - 移动端底栏触发器按压缩放反馈
  static const Duration mobileDockPressScale = Duration(milliseconds: 110);

  /// 140ms - 轻量状态切换 (图钉徽章、分类筛选胶囊、底栏触发器高亮)
  static const Duration compactState = Duration(milliseconds: 140);

  /// 160ms - 桌面端鼠标滚轮平滑滑行 / 滚动条显现淡出 / 轻量微动反馈
  static const Duration scrollGlide = Duration(milliseconds: 160);

  /// 180ms - 问答卡片选中后自动翻页过渡延迟
  static const Duration questionAutoAdvance = Duration(milliseconds: 180);

  /// 220ms - 滚动条轨道点击翻页跳转时长
  static const Duration scrollbarTrackJump = Duration(milliseconds: 220);

  /// 240ms - 复选框勾选路径绘制 / 轻量图标微动时长
  static const Duration checkboxDraw = Duration(milliseconds: 240);

  /// 420ms - 语义图标微动：刷新旋转时长
  static const Duration iconSemanticRefresh = Duration(milliseconds: 420);

  /// 700ms - 搜索框一键清空文本消散动画总时长
  static const Duration searchClearDissolve = Duration(milliseconds: 700);

  /// 150ms - 统一搜索框防抖延迟 (`AppSearchField.debounceDuration`)
  static const Duration searchDebounce = quick;

  /// 120ms - 标签补全失焦延迟收起窗口
  static const Duration tagFocusDismissDelay = Duration(milliseconds: 120);

  /// 450ms - 语义检索输入防抖延迟
  static const Duration semanticSearchDebounce = Duration(milliseconds: 450);

  /// 1600ms - 轻量操作成功态 / Tooltip 停留展示时长
  static const Duration feedbackHold = Duration(milliseconds: 1600);

  /// 1250ms - 新手引导自动弹出延迟
  static const Duration tourAutoOpenDelay = Duration(milliseconds: 1250);

  /// 220ms - 新手引导切页后锚点稳定延迟
  static const Duration tourSettle = scrollbarTrackJump;

  /// 1200ms - 新手引导高亮脉冲周期
  static const Duration tourPulse = matrixCycle;

  /// 24ms - 折叠面板退场动画完成后的延迟卸载缓冲
  static const Duration unmountGrace = Duration(milliseconds: 24);

  /// 140ms - 悬浮毛玻璃运动暂停后静止恢复防抖延迟
  static const Duration blurSettleDelay = compactState;

  /// 250ms - 通用搜索框默认防抖延迟 (`AppSearchField.debounceDuration`)
  static const Duration searchInputDebounce = fast;

  /// 400ms - Tooltip 关闭后维持 Warm 态的冷却窗口时长
  static const Duration tooltipWarmCooldown = slow;

  /// 450ms - Tooltip 首次悬停防误触等待时长
  static const Duration tooltipHoverWait = semanticSearchDebounce;

  /// 600ms - 悬停暂停恢复后 Toast / Banner 最短剩余展示宽限时长
  static const Duration toastResumeGrace = tooltipChromeDelay;

  /// 900ms - 滚动条停止滚动后自动淡出延迟
  static const Duration scrollbarFadeDelay = Duration(milliseconds: 900);

  /// 1400ms - Toast 简短即时确认反馈停留时长 (`AppToastDurations.brief`)
  static const Duration toastBrief = Duration(milliseconds: 1400);
}

/// 全局动效缓动曲线令牌 (Motion Curve Tokens)
///
/// 映射自 `transitions.dev` `_root.css` 曲线集合。
abstract final class AppMotionCurves {
  /// 平滑减速度曲线 (`cubic-bezier(0.22, 1.0, 0.36, 1.0)`)
  ///
  /// 适用于弹窗、下拉、面板展开收起、页面侧滑与尺寸变化。
  static const Curve smoothOut = Cubic(0.22, 1.0, 0.36, 1.0);

  /// 对称缓入缓出 (`ease-in-out`)
  ///
  /// 适用于图标切换、文本原地切换、骨架屏揭示与点阵呼吸。
  static const Curve inOut = Curves.easeInOut;

  /// 标准缓出 (`ease-out`)
  ///
  /// 适用于 Tooltip 出现与消失、边框颜色渐退与退场分段淡出；
  /// 无过冲，可安全用于透明度 (Opacity)、颜色插值与模糊半径。
  static const Curve out = Curves.easeOut;

  /// 加速缓入 (`ease-in`)
  ///
  /// 适用于退场/关闭阶段的收尾加速淡出；
  /// 无过冲，可安全用于透明度 (Opacity)、颜色插值与模糊半径。
  static const Curve inEase = Curves.easeIn;

  /// 强减速滑行 (`ease-out-cubic`)
  ///
  /// 适用于滚轮平滑滑行、滚动条轨道跳转、灯箱缩放与触控按压反馈；
  /// 无过冲，可安全用于透明度 (Opacity)、颜色插值与模糊半径。
  static const Curve decelerate = Curves.easeOutCubic;

  /// 线性匀速 (`linear`)
  ///
  /// 适用于流光扫掠、骨架脉冲、加载循环。
  static const Curve linear = Curves.linear;

  /// 轻微回弹曲线 (`cubic-bezier(0.34, 1.36, 0.64, 1.0)`)
  ///
  /// **警告：该曲线在收尾阶段会过冲大于 1.0。仅限空间位移、缩放等几何变换使用，**
  /// **严禁用于透明度 (Opacity)、颜色插值或模糊半径 (Blur sigma)，否则会触发越界断言或视觉闪烁。**
  static const Curve bounce = Cubic(0.34, 1.36, 0.64, 1.0);

  /// 强力弹簧回弹曲线 (`cubic-bezier(0.34, 3.85, 0.64, 1.0)`)
  ///
  /// **警告：该曲线会产生大幅度过冲 (> 1.0)。仅限空间位移、缩放等几何变换 (如悬停回弹) 使用，**
  /// **严禁用于透明度 (Opacity)、颜色插值或模糊半径 (Blur sigma)。**
  static const Curve bounceStrong = Cubic(0.34, 3.85, 0.64, 1.0);

  /// 数字弹出过冲曲线 (`cubic-bezier(0.34, 1.45, 0.64, 1.0)`)
  ///
  /// **警告：仅限空间位移、缩放等几何变换使用，严禁用于透明度或模糊半径。**
  static const Curve digitPop = Cubic(0.34, 1.45, 0.64, 1.0);

  /// 开关与勾选微弹跳曲线 (`cubic-bezier(0.34, 1.35, 0.64, 1.0)`)
  ///
  /// **警告：仅限空间位移、缩放等几何变换使用，严禁用于透明度或模糊半径。**
  static const Curve toggleBounce = Cubic(0.34, 1.35, 0.64, 1.0);

  /// 退场加速曲线 (`cubic-bezier(0.4, 0.0, 0.2, 1.0)`)
  static const Curve closeEase = Cubic(0.4, 0.0, 0.2, 1.0);

  /// 方案 C 按下直达目标深度 (零迟滞)
  static const Curve tactilePress = Curves.linear;

  /// 方案 C 松手回弹与图标语义弹跳 (`cubic-bezier(0.34, 1.48, 0.64, 1.0)`)
  ///
  /// **警告：仅限空间位移、缩放、旋转等几何变换使用，严禁用于透明度 (Opacity) 或模糊半径。**
  static const Curve tactileBounce = Cubic(0.34, 1.48, 0.64, 1.0);

  /// 方案 E 滑块磁吸落位与下拉菜单弹出 (`cubic-bezier(0.22, 1.24, 0.36, 1.0)`)
  ///
  /// **警告：仅限空间位移、缩放等几何变换使用，严禁用于透明度 (Opacity) 或模糊半径。**
  static const Curve segmentSnap = Cubic(0.22, 1.24, 0.36, 1.0);

  /// 宽缩收起与手风琴高度平滑过渡 (`cubic-bezier(0.20, 0.90, 0.30, 1.0)`)
  static const Curve morphOut = Cubic(0.20, 0.90, 0.30, 1.0);

  /// 桌面端大面积空间形变曲线 (`cubic-bezier(0.32, 0.72, 0.0, 1.0)`)
  ///
  /// 对齐 macOS / iPadOS 原生导航形变节奏，用于设置页宽屏侧栏/卡片同步形变。
  static const Curve desktopMorph = Cubic(0.32, 0.72, 0.0, 1.0);

  /// 次级路由同构退让/归位缓动曲线 (`cubic-bezier(0.32, 0.72, 0.0, 1.0)`)
  ///
  /// 无过冲，可安全用于透明度与空间平移联动。
  static const Curve routeMorph = Cubic(0.32, 0.72, 0.0, 1.0);

  // --- 反向退场翻转曲线令牌 (Compile-time FlippedCurve Tokens) ---

  /// [smoothOut] 的翻转退场曲线；用于反向播放时立即启动退场，避免开局停滞。
  static const Curve smoothOutReverse = FlippedCurve(smoothOut);

  /// [closeEase] 的翻转退场曲线；用于弹窗、菜单与历史浮岛的反向缩放/淡出。
  static const Curve closeEaseReverse = FlippedCurve(closeEase);

  /// [morphOut] 的翻转退场曲线；用于宽缩与手风琴收起过渡。
  static const Curve morphOutReverse = FlippedCurve(morphOut);

  /// [desktopMorph] 的翻转退场曲线；用于设置页宽屏关闭回弹。
  static const Curve desktopMorphReverse = FlippedCurve(desktopMorph);

  /// [routeMorph] 的翻转退场曲线；用于次级路由返回归位。
  static const Curve routeMorphReverse = FlippedCurve(routeMorph);

  /// [toggleBounce] 的翻转退场曲线；用于开关/勾选反向收起。
  static const Curve toggleBounceReverse = FlippedCurve(toggleBounce);
}

/// 全局动效位移动距令牌 (Motion Distance Tokens, 逻辑像素 dp)
abstract final class AppMotionDistances {
  /// 4.0 - 微位移 (文本原地切换 `--distance-micro` / 错误晃动回弹 `--shake-overshoot`)
  static const double micro = 4.0;

  /// 6.0 - 小位移 (错误晃动主摆幅 `--distance-small`)
  static const double small = 6.0;

  /// 8.0 - 基础位移 (数字弹出、页面侧滑、思考状态切换 `--distance-base`)
  static const double base = 8.0;

  /// 12.0 - 中位移 (交错文本揭示 `--distance-medium`)
  static const double medium = 12.0;

  /// 16.0 - Toast 升起位移 (`--toast-distance`)
  static const double toast = 16.0;

  /// 18.0 - 窄屏路由水平滑入位移 (设置页等窄屏整页过渡)
  static const double narrowSlide = 18.0;

  /// 30.0 - 强调大位移 (`--distance-large`)
  static const double large = 30.0;

  /// 100.0 - 展开面板位移参考 (`--panel-translate-y`)
  static const double panel = 100.0;

  /// 4.0 - 错误晃动二次回弹幅度 (`--shake-overshoot`)
  static const double shakeOvershoot = 4.0;

  /// -4.0 - 悬停向上抬升偏移 (`--avatar-lift`)
  static const double avatarLift = -4.0;
}

/// 全局动效缩放系数令牌 (Motion Scale Tokens)
abstract final class AppMotionScales {
  /// 0.96 - 模态对话框入场/退场缩放 (`--scale-large` / `--modal-scale`)
  static const double modal = 0.96;

  /// 0.97 - 下拉菜单/Toast 入场缩放 (`--scale-medium` / `--dropdown-pre-scale`)
  static const double dropdown = 0.97;

  /// 0.98 - Tooltip 入场缩放 (`--scale-small` / `--tt-scale`)
  static const double tooltip = 0.98;

  /// 0.99 - 下拉菜单退场缩放 (`--scale-tiny` / `--dropdown-closing-scale`)
  static const double dropdownClose = 0.99;

  /// 0.94 - 分段滑块按住拖拽时的向内压缩系数（贴合按压手感且绝不溢出轨道）
  static const double pillDragCompress = 0.94;

  /// 0.25 - 图标切换起始缩微比例 (`--icon-swap-start-scale`)
  static const double iconSwapStart = 0.25;

  /// 1.05 - 悬停元素强调放大比例 (`--avatar-scale`)
  static const double avatarHover = 1.05;

  /// L1 微型/圆形按钮按压缩放 (24–44dp)
  static const double tactileL1 = 0.86;

  /// L2 标准按钮/胶囊按压缩放
  static const double tactileL2 = 0.93;

  /// L3 卡片/网格项/下拉触发器按压缩放
  static const double tactileL3 = 0.955;

  /// L4 整行列表/标题栏按压缩放
  static const double tactileL4 = 0.985;
}

/// 方案 C 3D 方向倾斜角度与透视令牌
abstract final class AppMotionTilts {
  /// 透视系数 (等效 CSS perspective(520px))
  static const double perspective = 0.0019;

  /// L1 微型/圆形按钮最大倾角 (度)
  static const double l1 = 12.0;

  /// L2 标准按钮/胶囊最大倾角 (度)
  static const double l2 = 8.0;

  /// L3 卡片/网格项最大倾角 (度)
  static const double l3 = 7.0;

  /// L4 整行列表/标题栏最大倾角 (度，整行控件禁用 3D 倾斜，仅保留按压微缩反馈)
  static const double l4 = 0.0;

  /// 宽扁长条自动禁用 3D 倾斜的最小宽度阈值 (dp)
  static const double wideBarDisableWidth = 220.0;

  /// 宽扁长条自动禁用 3D 倾斜的最小宽高比阈值 (width / height)
  static const double wideBarDisableAspectRatio = 4.5;

  /// 超宽整行卡片自动禁用 3D 倾斜的最小宽度阈值 (dp)
  static const double ultraWideDisableWidth = 420.0;

  /// 超宽整行卡片自动禁用 3D 倾斜的最小宽高比阈值 (width / height)
  static const double ultraWideDisableAspectRatio = 2.5;

  /// 单边 3D 倾斜最大 Z 轴沉降深度上限 (dp)，防止中大尺寸卡片透视过度畸变
  static const double maxEdgeDepthDp = 14.0;
}

/// 通用交互物理弹簧预设（全部独立于玻璃材质开关，仅受「减少动画」偏好控制）
abstract final class AppExpressiveSprings {
  /// 短点按最小完成进度阈值（松手前至少完成 75% 按压，避免快点被半路截断）
  static const double pressReleaseThreshold = 0.75;

  /// 选中胶囊滑块前沿弹簧（更硬更快，带动胶囊向前拉伸）
  static final SpringDescription pillLeading =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 700.0,
        ratio: 0.70,
      );

  /// 选中胶囊滑块后沿弹簧（更软稍慢，随后沿追击收拢）
  static final SpringDescription pillTrailing =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 300.0,
        ratio: 0.80,
      );
}

/// 全局动效高斯模糊半径令牌 (Motion Blur Sigma Tokens)
abstract final class AppMotionBlurs {
  /// 2.0 - 轻量模糊 (图标切换、文本切换、面板揭示、数字弹出 `--blur-small`)
  static const double small = 2.0;

  /// 3.0 - 中等模糊 (页面侧滑、交错文本揭示 `--blur-medium`)
  static const double medium = 3.0;

  /// 8.0 - 强模糊 (强调入场 `--blur-large`)
  static const double large = 8.0;
}

/// 全局减少动画偏好控制器（与应用设置「减少动画」开关双向对齐）。
///
/// - 驱动 `main.dart` 在 `MaterialApp` 根节点注入 `MediaQuery.disableAnimations`，
///   使全应用所有 [AppMotion.shouldReduceMotion]、路由过渡与 Material 内置动效同步停用；
/// - 同时镜像到 [AppMotion.reduceMotionOverride]，保证在 `MediaQuery` 未覆写的边界场景也即时生效。
class AppMotionController {
  AppMotionController._();

  /// 全局唯一实例 (应用生命周期级别，永不 dispose)
  static final AppMotionController instance = AppMotionController._();

  /// 应用内「减少动画」开关当前状态
  final ValueNotifier<bool> reduceMotion = ValueNotifier<bool>(false);

  /// 配置保存/加载后同步；仅值变化时通知。
  void syncFromConfig(AppConfig config) {
    final target = config.reduceMotion;
    AppMotion.reduceMotionOverride = target;
    if (reduceMotion.value != target) {
      reduceMotion.value = target;
    }
  }

  /// 测试辅助：复位为关闭状态。
  @visibleForTesting
  void resetForTest() {
    AppMotion.debugReduceMotionOverride = null;
    AppMotion.reduceMotionOverride = false;
    reduceMotion.value = false;
  }
}

/// 动效辅助工具与无障碍减弱动画判定
abstract final class AppMotion {
  /// 开发者运行时调试的三态「减少动画」覆盖开关（`null` 跟随应用/系统设置，`true`/`false` 强制覆盖）
  static bool? debugReduceMotionOverride;

  /// 应用内「减少动画」覆盖开关（由 [AppMotionController.syncFromConfig] 同步）
  static bool reduceMotionOverride = false;

  /// 无上下文路由回退使用的有效「减少动画」状态（开发者运行时覆盖优先于持久化配置）
  static bool get effectiveReduceMotionOverride =>
      debugReduceMotionOverride ?? reduceMotionOverride;

  /// 检测系统或应用内设置是否开启了「减弱动态效果」(prefers-reduced-motion)
  static bool shouldReduceMotion(BuildContext context) {
    final debugOverride = debugReduceMotionOverride;
    if (debugOverride != null) return debugOverride;
    return reduceMotionOverride || MediaQuery.disableAnimationsOf(context);
  }

  /// 在减弱动态效果开启时将时长归零，否则返回原始 [duration]
  static Duration resolveDuration(BuildContext context, Duration duration) {
    return shouldReduceMotion(context) ? Duration.zero : duration;
  }

  /// 在减弱动态效果开启时退回线性曲线，否则返回原始 [curve]
  static Curve resolveCurve(BuildContext context, Curve curve) {
    return shouldReduceMotion(context) ? Curves.linear : curve;
  }

  /// 按动画播放方向评估缓动曲线进度，在反向退场时自动应用翻转后的 [exitCurve]。
  ///
  /// 当 [isClosing] 为 true 时，对 [exitCurve]（缺省复用 [forwardCurve]）应用
  /// 翻转极性（若已传入 [FlippedCurve] 则直接评估，避免二次翻转），
  /// 确保不对称缓出曲线在值从 `1.0 -> 0.0` 递减时立刻启动退场而不停滞。
  static double evaluateDirectionalCurve(
    double value, {
    required bool isClosing,
    required Curve forwardCurve,
    Curve? exitCurve,
  }) {
    if (!isClosing) {
      return forwardCurve.transform(value);
    }
    final resolvedExit = exitCurve ?? forwardCurve;
    final effectiveExit = resolvedExit is FlippedCurve
        ? resolvedExit
        : resolvedExit.flipped;
    return effectiveExit.transform(value);
  }

  /// 创建默认带翻转退场曲线的 [CurvedAnimation]，防止调用方遗漏 `reverseCurve` 极性翻转。
  ///
  /// 未显式传入 [reverseCurve] 时自动使用 `curve.flipped`；调用方仍需在生命周期结束时
  /// 调用 `dispose()` 释放监听器。
  static CurvedAnimation curvedAnimation({
    required Animation<double> parent,
    required Curve curve,
    Curve? reverseCurve,
  }) {
    return CurvedAnimation(
      parent: parent,
      curve: curve,
      reverseCurve: reverseCurve ?? curve.flipped,
    );
  }

  /// 返回动态 [curve] 的对称翻转曲线，避免在业务组件中直接调用运行期 `.flipped`。
  static Curve reverseCurve(Curve curve) => curve.flipped;

  /// 根据减弱动态效果偏好滚动到目标偏移量 [offset]。
  ///
  /// 开启减弱动态效果或 [duration] 为 [Duration.zero] 时，直接调用
  /// [ScrollController.jumpTo] 并返回已完成的 [Future]；否则委托给
  /// [ScrollController.animateTo]。
  /// 未显式提供 [context] 且 [controller] 已挂载时，从
  /// `controller.position.context.storageContext` 读取减弱动态效果偏好。
  static Future<void> scrollTo(
    ScrollController controller,
    double offset, {
    BuildContext? context,
    Duration duration = AppMotionDurations.fast,
    Curve curve = AppMotionCurves.smoothOut,
  }) {
    if (!controller.hasClients) {
      return Future<void>.value();
    }
    final resolvedContext =
        context ??
        (controller.positions.length == 1
            ? controller.position.context.storageContext
            : controller.positions.first.context.storageContext);
    if (shouldReduceMotion(resolvedContext) || duration == Duration.zero) {
      controller.jumpTo(offset);
      return Future<void>.value();
    }
    return controller.animateTo(offset, duration: duration, curve: curve);
  }
}

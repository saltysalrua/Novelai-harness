import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show BuildContext, Locale, ThemeMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';

typedef DeveloperPageLauncher =
    Future<void> Function(
      BuildContext context, {
      Future<void> Function()? onCloseWindow,
    });

/// Corner anchor options for the floating developer [AppViewportHud].
enum AppViewportHudCorner {
  topLeft,
  topRight,
  bottomRight,
  bottomLeft;

  AppViewportHudCorner get next =>
      AppViewportHudCorner.values[(index + 1) %
          AppViewportHudCorner.values.length];
}

/// Ephemeral runtime developer debug controller (never persisted to AppConfig).
///
/// Holds in-memory toggles for performance overlay, floating viewport HUD,
/// `kDebugMode`-guarded rendering debug flags, and ephemeral motion / shadow /
/// theme / locale / text-scale overrides so engineers can inspect live screens
/// without mutating `SettingsDialog._appearanceDraft` or saved user preferences.
class AppDeveloperDebugController {
  AppDeveloperDebugController._() {
    debugRepaintRainbow.addListener(_syncRenderingDebugFlags);
    debugPaintSize.addListener(_syncRenderingDebugFlags);
  }

  static final AppDeveloperDebugController instance =
      AppDeveloperDebugController._();

  final ValueNotifier<bool> showPerformanceOverlay = ValueNotifier<bool>(false);
  final ValueNotifier<bool> showViewportHud = ValueNotifier<bool>(false);
  final ValueNotifier<AppViewportHudCorner> viewportHudCorner =
      ValueNotifier<AppViewportHudCorner>(AppViewportHudCorner.bottomLeft);
  final ValueNotifier<bool> viewportHudCollapsed = ValueNotifier<bool>(false);
  final ValueNotifier<bool> debugRepaintRainbow = ValueNotifier<bool>(false);
  final ValueNotifier<bool> debugPaintSize = ValueNotifier<bool>(false);

  /// `null` = follow app/system setting; `true`/`false` = ephemeral override.
  final ValueNotifier<bool?> reduceMotionOverride = ValueNotifier<bool?>(null);

  /// Ephemeral reduced-motion preview toggled from Developer Showcase Board.
  final ValueNotifier<bool> boardReduceMotionPreview = ValueNotifier<bool>(
    false,
  );

  /// `null` = follow app setting; `0.0` / `1.0` / `1.75` = ephemeral override.
  final ValueNotifier<double?> shadowScaleOverride = ValueNotifier<double?>(
    null,
  );

  /// `null` = follow app setting; `true`/`false` = ephemeral surface border override.
  final ValueNotifier<bool?> surfaceBordersOverride = ValueNotifier<bool?>(
    null,
  );

  /// `null` = follow app setting; `true`/`false` = ephemeral glass effect override.
  final ValueNotifier<bool?> glassEffectOverride = ValueNotifier<bool?>(null);

  // 调试缩放不写全局缩放通知器，避免设置草稿跟随预览落盘。
  final ValueNotifier<double?> uiZoomOverride = ValueNotifier<double?>(null);

  /// Ephemeral ThemeMode / Locale / TextScaler overrides (isolated from AppConfig).
  final ValueNotifier<ThemeMode?> themeModeOverride = ValueNotifier<ThemeMode?>(
    null,
  );
  final ValueNotifier<Locale?> localeOverride = ValueNotifier<Locale?>(null);
  final ValueNotifier<double?> textScaleOverride = ValueNotifier<double?>(null);

  double get effectiveUiZoom =>
      uiZoomOverride.value ?? AppUiZoomController.instance.zoom.value;

  // HardwareKeyboard 会调用所有处理器，画板打开时由画板独占缩放键。
  int _activeBoards = 0;
  int _boardSessionEpoch = 0;
  DeveloperPageLauncher? _showcaseBoardLauncher;
  DeveloperPageLauncher? _designTokenInspectorLauncher;

  /// 由应用根入口（`lib/main.dart`）注入顶层开发者工具页面启动器，
  /// 使 `settings` 特性零依赖 `lib/ui/developer/`。
  void registerDeveloperPages({
    required DeveloperPageLauncher openShowcaseBoard,
    required DeveloperPageLauncher openDesignTokenInspector,
  }) {
    _showcaseBoardLauncher = openShowcaseBoard;
    _designTokenInspectorLauncher = openDesignTokenInspector;
  }

  Future<void> openShowcaseBoard(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    final launcher = _showcaseBoardLauncher;
    if (launcher == null) return Future<void>.value();
    return launcher(context, onCloseWindow: onCloseWindow);
  }

  Future<void> openDesignTokenInspector(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    final launcher = _designTokenInspectorLauncher;
    if (launcher == null) return Future<void>.value();
    return launcher(context, onCloseWindow: onCloseWindow);
  }

  bool get boardHandlesZoom => _activeBoards > 0;
  void enterBoard() {
    _activeBoards++;
    _boardSessionEpoch++;
  }

  void leaveBoard() {
    if (_activeBoards > 0) {
      _activeBoards--;
    }
    if (_activeBoards == 0 && boardReduceMotionPreview.value) {
      final expectedEpoch = _boardSessionEpoch;
      final scheduler = SchedulerBinding.instance;
      scheduler.addPostFrameCallback((_) {
        if (_activeBoards == 0 &&
            _boardSessionEpoch == expectedEpoch &&
            boardReduceMotionPreview.value) {
          boardReduceMotionPreview.value = false;
        }
      });
      scheduler.ensureVisualUpdate();
    }
  }

  void cycleViewportHudCorner() {
    viewportHudCorner.value = viewportHudCorner.value.next;
  }

  void toggleViewportHudCollapsed() {
    viewportHudCollapsed.value = !viewportHudCollapsed.value;
  }

  late final Listenable viewportHudListenable = Listenable.merge([
    viewportHudCorner,
    viewportHudCollapsed,
  ]);

  late final Listenable listenable = Listenable.merge([
    showPerformanceOverlay,
    showViewportHud,
    debugRepaintRainbow,
    debugPaintSize,
    reduceMotionOverride,
    boardReduceMotionPreview,
    shadowScaleOverride,
    surfaceBordersOverride,
    glassEffectOverride,
    uiZoomOverride,
    themeModeOverride,
    localeOverride,
    textScaleOverride,
  ]);

  bool get hasAnyOverride =>
      showPerformanceOverlay.value ||
      showViewportHud.value ||
      debugRepaintRainbow.value ||
      debugPaintSize.value ||
      reduceMotionOverride.value != null ||
      boardReduceMotionPreview.value ||
      shadowScaleOverride.value != null ||
      surfaceBordersOverride.value != null ||
      glassEffectOverride.value != null ||
      uiZoomOverride.value != null ||
      themeModeOverride.value != null ||
      localeOverride.value != null ||
      textScaleOverride.value != null;

  void _syncRenderingDebugFlags() {
    if (!kDebugMode) return;
    debugRepaintRainbowEnabled = debugRepaintRainbow.value;
    debugPaintSizeEnabled = debugPaintSize.value;
    _markAllRenderObjectsNeedsPaint();
  }

  void _markAllRenderObjectsNeedsPaint() {
    void visit(RenderObject object) {
      object.markNeedsPaint();
      object.visitChildren(visit);
    }

    for (final view in RendererBinding.instance.renderViews) {
      visit(view);
    }
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Restores all ephemeral debug flags and overrides to default values.
  void resetAll() {
    showPerformanceOverlay.value = false;
    showViewportHud.value = false;
    viewportHudCorner.value = AppViewportHudCorner.bottomLeft;
    viewportHudCollapsed.value = false;
    debugRepaintRainbow.value = false;
    debugPaintSize.value = false;
    reduceMotionOverride.value = null;
    boardReduceMotionPreview.value = false;
    shadowScaleOverride.value = null;
    surfaceBordersOverride.value = null;
    glassEffectOverride.value = null;
    uiZoomOverride.value = null;
    themeModeOverride.value = null;
    localeOverride.value = null;
    textScaleOverride.value = null;
    _syncRenderingDebugFlags();
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';

/// Ephemeral runtime developer debug controller (never persisted to AppConfig).
///
/// Holds in-memory toggles for performance overlay, floating viewport HUD,
/// `kDebugMode`-guarded rendering debug flags, and ephemeral motion / shadow
/// overrides so engineers can inspect live screens without mutating
/// `SettingsDialog._appearanceDraft` or saved user preferences.
class AppDeveloperDebugController {
  AppDeveloperDebugController._() {
    debugRepaintRainbow.addListener(_syncRenderingDebugFlags);
    debugPaintSize.addListener(_syncRenderingDebugFlags);
  }

  static final AppDeveloperDebugController instance =
      AppDeveloperDebugController._();

  final ValueNotifier<bool> showPerformanceOverlay = ValueNotifier<bool>(false);
  final ValueNotifier<bool> showViewportHud = ValueNotifier<bool>(false);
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

  // 调试缩放不写全局缩放通知器，避免设置草稿跟随预览落盘。
  final ValueNotifier<double?> uiZoomOverride = ValueNotifier<double?>(null);
  double get effectiveUiZoom =>
      uiZoomOverride.value ?? AppUiZoomController.instance.zoom.value;

  // HardwareKeyboard 会调用所有处理器，画板打开时由画板独占缩放键。
  int _activeBoards = 0;
  int _boardSessionEpoch = 0;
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

  late final Listenable listenable = Listenable.merge([
    showPerformanceOverlay,
    showViewportHud,
    debugRepaintRainbow,
    debugPaintSize,
    reduceMotionOverride,
    boardReduceMotionPreview,
    shadowScaleOverride,
    uiZoomOverride,
  ]);

  bool get hasAnyOverride =>
      showPerformanceOverlay.value ||
      showViewportHud.value ||
      debugRepaintRainbow.value ||
      debugPaintSize.value ||
      reduceMotionOverride.value != null ||
      shadowScaleOverride.value != null ||
      uiZoomOverride.value != null;

  void _syncRenderingDebugFlags() {
    if (!kDebugMode) return;
    debugRepaintRainbowEnabled = debugRepaintRainbow.value;
    debugPaintSizeEnabled = debugPaintSize.value;
  }

  /// Restores all ephemeral debug flags and overrides to default values.
  void resetAll() {
    showPerformanceOverlay.value = false;
    showViewportHud.value = false;
    debugRepaintRainbow.value = false;
    debugPaintSize.value = false;
    reduceMotionOverride.value = null;
    boardReduceMotionPreview.value = false;
    shadowScaleOverride.value = null;
    uiZoomOverride.value = null;
    _syncRenderingDebugFlags();
  }
}

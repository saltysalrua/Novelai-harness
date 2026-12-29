import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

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

  /// `null` = follow app setting; `0.0` / `1.0` / `1.75` = ephemeral override.
  final ValueNotifier<double?> shadowScaleOverride = ValueNotifier<double?>(
    null,
  );

  late final Listenable listenable = Listenable.merge([
    showPerformanceOverlay,
    showViewportHud,
    debugRepaintRainbow,
    debugPaintSize,
    reduceMotionOverride,
    shadowScaleOverride,
  ]);

  bool get hasAnyOverride =>
      showPerformanceOverlay.value ||
      showViewportHud.value ||
      debugRepaintRainbow.value ||
      debugPaintSize.value ||
      reduceMotionOverride.value != null ||
      shadowScaleOverride.value != null;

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
    shadowScaleOverride.value = null;
    _syncRenderingDebugFlags();
  }
}

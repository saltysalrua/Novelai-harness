import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';

/// 跨平台系统强调色原生桥接通道 (`novelai_harness/system_accent`)。
///
/// - Windows: 读取 DWM `AccentColor` / `ColorizationColor`，并接收
///   `WM_DWMCOLORIZATIONCOLORCHANGED` / `ImmersiveColorSet` 变更推送；
/// - Android: Android 12+ 读取 Material You `system_accent1_500`，低版本兜底 `colorAccent`；
/// - macOS: 读取 `NSColor.controlAccentColor` 并监听 `systemColorsDidChangeNotification`；
/// - Linux: 读取 GTK 主题 `theme_selected_bg_color` / `accent_bg_color`。
///
/// 无原生通道（如 Web 或单测环境）时安全返回 `null`，由调用方回退至默认种子色。
abstract final class SystemAccentColorChannel {
  static const MethodChannel _channel = MethodChannel(
    'novelai_harness/system_accent',
  );

  static bool _handlerRegistered = false;
  static void Function(Color color)? _onAccentColorChanged;

  /// 将原生侧传回的整数 ARGB 归一化为不透明 [Color]。
  static Color? parseArgb(Object? raw) {
    if (raw is! int) return null;
    return Color(0xFF000000 | (raw & 0x00FFFFFF));
  }

  /// 注册原生侧系统强调色变更推送回调。
  static void setListener(void Function(Color color)? listener) {
    _onAccentColorChanged = listener;
    if (kIsWeb || _handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAccentColorChanged') {
        final color = parseArgb(call.arguments);
        if (color != null) {
          _onAccentColorChanged?.call(color);
        }
      }
    });
  }

  /// 主动向原生侧查询当前系统强调色；不支持或失败时安全返回 `null`。
  static Future<Color?> fetchAccentColor() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMethod<Object?>('getAccentColor');
      return parseArgb(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SystemAccentColorChannel',
        operation: 'fetchAccentColor',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SystemAccentColorChannel',
        operation: 'fetchAccentColor',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}

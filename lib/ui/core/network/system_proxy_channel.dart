import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';

/// 跨平台系统代理原生桥接通道 (`novelai_harness/system_proxy`)。
///
/// - Windows: 读取 `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`
///   并监听 `WM_SETTINGCHANGE` 主动推送变更；
/// - macOS: 读取 `CFNetworkCopySystemProxySettings`；
/// - Linux: 安全探测 GNOME `org.gnome.system.proxy` GSettings（非 GNOME 回退环境变量）；
/// - Android: 读取 `ConnectivityManager.defaultProxy` / JVM proxy properties，
///   并监听 `Proxy.PROXY_CHANGE_ACTION` 广播推送变更。
///
/// 无原生通道（如 Web 或单测环境）时安全返回 `null`。
abstract final class SystemProxyChannel {
  static const MethodChannel _channel = MethodChannel(
    'novelai_harness/system_proxy',
  );

  static bool _handlerRegistered = false;
  static void Function(SystemProxySnapshot snapshot)? _onSystemProxyChanged;

  /// 将原生侧返回的原始映射解析为 [SystemProxySnapshot]。
  static SystemProxySnapshot? parsePayload(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    return SystemProxySnapshot.fromPlatformMap(raw);
  }

  /// 注册原生侧系统代理变更推送回调。
  static void setListener(
    void Function(SystemProxySnapshot snapshot)? listener,
  ) {
    _onSystemProxyChanged = listener;
    if (kIsWeb || _handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSystemProxyChanged') {
        final snapshot = parsePayload(call.arguments);
        if (snapshot != null) {
          _onSystemProxyChanged?.call(snapshot);
        }
      }
    });
  }

  /// 主动向原生侧查询当前系统代理设置；不支持或失败时安全返回 `null`。
  static Future<SystemProxySnapshot?> fetchSystemProxy() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMethod<Object?>('getSystemProxy');
      return parsePayload(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SystemProxyChannel',
        operation: 'fetchSystemProxy',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SystemProxyChannel',
        operation: 'fetchSystemProxy',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}

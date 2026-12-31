import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';
import 'package:novelai_harness/ui/core/network/windows_system_proxy_ffi.dart';

const int _maxPacBytes = 512 * 1024;
const Duration _pacFetchTimeout = Duration(seconds: 2);

class _AppNetworkHttpOverrides extends HttpOverrides {
  _AppNetworkHttpOverrides({
    required this.resolveProxy,
    required this.lookupCredentialsEndpoint,
    required this.onProxyLookupActivity,
  });

  final HttpProxyResolution Function(Uri uri) resolveProxy;
  final HttpProxyEndpoint? Function(String host, int port)
  lookupCredentialsEndpoint;
  final void Function() onProxyLookupActivity;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    final attemptedRealms = <String>{};

    client.findProxy = (Uri uri) {
      onProxyLookupActivity();
      return resolveProxy(uri).directive;
    };

    client.authenticateProxy =
        (String host, int port, String scheme, String? realm) async {
          final endpoint = lookupCredentialsEndpoint(host, port);
          if (endpoint == null || !endpoint.hasCredentials) {
            return false;
          }
          final key = '$host:$port:${realm ?? ''}';
          if (!attemptedRealms.add(key)) {
            return false;
          }
          client.addProxyCredentials(
            host,
            port,
            realm ?? '',
            HttpClientBasicCredentials(
              endpoint.username ?? '',
              endpoint.password ?? '',
            ),
          );
          return true;
        };

    return client;
  }
}

/// 安装全局 [HttpOverrides]，使所有经 `package:http` / `dart:io` 创建的
/// `HttpClient` 动态读取最新系统代理或自定义代理配置。
void installAppHttpOverrides({
  required HttpProxyResolution Function(Uri uri) resolveProxy,
  required HttpProxyEndpoint? Function(String host, int port)
  lookupCredentialsEndpoint,
  required void Function() onProxyLookupActivity,
}) {
  HttpOverrides.global = _AppNetworkHttpOverrides(
    resolveProxy: resolveProxy,
    lookupCredentialsEndpoint: lookupCredentialsEndpoint,
    onProxyLookupActivity: onProxyLookupActivity,
  );
}

/// 读取当前进程环境变量中的代理配置作为兜底快照。
SystemProxySnapshot readEnvironmentProxySnapshot() =>
    SystemProxySnapshot.fromEnvironment(Platform.environment);

/// 在支持同步读取的平台（Windows 注册表）直接读取当前系统代理快照；其他平台返回 `null`。
SystemProxySnapshot? readPlatformSystemProxySync() =>
    Platform.isWindows ? WindowsSystemProxyFfi.readSystemProxySync() : null;

/// 使用强制直连 (`DIRECT`) 的临时 [HttpClient] 下载系统 PAC 脚本内容。
Future<String?> fetchPacScriptDirect(String pacUrl) async {
  final uri = Uri.tryParse(pacUrl.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return null;
  }

  final client = HttpClient()
    ..connectionTimeout = _pacFetchTimeout
    ..findProxy = (_) => 'DIRECT';
  try {
    final request = await client.getUrl(uri).timeout(_pacFetchTimeout);
    final response = await request.close().timeout(_pacFetchTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(_pacFetchTimeout)) {
      if (bytes.length + chunk.length > _maxPacBytes) {
        final remaining = _maxPacBytes - bytes.length;
        if (remaining > 0) {
          bytes.addAll(chunk.sublist(0, remaining));
        }
        break;
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  } catch (error, stackTrace) {
    DiagnosticLogger.logError(
      scope: 'AppNetworkProxyController',
      operation: 'fetchPacScriptDirect',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  } finally {
    client.close(force: true);
  }
}

import 'package:novelai_harness/core/network/http_proxy_resolver.dart';

/// Web 平台桩实现：浏览器网络栈自带系统代理处理，无需安装 `HttpOverrides`。
void installAppHttpOverrides({
  required HttpProxyResolution Function(Uri uri) resolveProxy,
  required HttpProxyEndpoint? Function(String host, int port)
  lookupCredentialsEndpoint,
  required void Function() onProxyLookupActivity,
}) {}

SystemProxySnapshot readEnvironmentProxySnapshot() => SystemProxySnapshot.none;

SystemProxySnapshot? readPlatformSystemProxySync() => null;

Future<String?> fetchPacScriptDirect(String pacUrl) async => null;

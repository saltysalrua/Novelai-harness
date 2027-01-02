/// 跨平台 HTTP 代理配置解析、绕过规则匹配与 `HttpClient.findProxy` 路由决策核心。
///
/// 纯 Dart 实现（零 Flutter / `dart:io` 依赖），统一处理：
/// - Windows 注册表 `ProxyServer`（裸 `host:port` 与分协议 `http=...;https=...;socks=...`）与 `ProxyOverride`；
/// - macOS `CFNetworkCopySystemProxySettings`（HTTP/HTTPS/SOCKS、ExceptionsList、CIDR、ExcludeSimpleHostnames）；
/// - Android `ConnectivityManager.defaultProxy` / JVM proxy properties；
/// - Linux GNOME GSettings 与标准环境变量 (`http_proxy` / `https_proxy` / `all_proxy` / `no_proxy`)；
/// - 本地 PAC 自动配置脚本的轻量化静态代理指令提取。
library;

/// 代理地址解析失败原因（供 UI 给出精确校验提示）。
enum ProxyEndpointError { empty, unsupportedScheme, invalidFormat, invalidPort }

/// 合法的 HTTP/HTTPS 代理终点。
class HttpProxyEndpoint {
  const HttpProxyEndpoint({
    required this.host,
    required this.port,
    this.scheme = 'http',
    this.username,
    this.password,
  });

  /// 干净主机名或 IP（IPv6 不含方括号）。
  final String host;

  /// 代理端口 (`1..65535`)。
  final int port;

  /// 协议（`http` 或 `https`）。
  final String scheme;

  /// 可选代理鉴权用户名。
  final String? username;

  /// 可选代理鉴权密码。
  final String? password;

  bool get hasCredentials =>
      (username != null && username!.isNotEmpty) ||
      (password != null && password!.isNotEmpty);

  /// IPv6 自动包裹方括号的 `host:port` 权威段。
  String get authority {
    final formattedHost = host.contains(':') && !host.startsWith('[')
        ? '[$host]'
        : host;
    return '$formattedHost:$port';
  }

  /// Dart `HttpClient.findProxy` 要求的 PAC 指令格式 (`PROXY host:port`)。
  String get pacDirective => 'PROXY $authority';

  /// 不含账号密码的安全展示地址。
  String get displayAddress => authority;

  @override
  bool operator ==(Object other) =>
      other is HttpProxyEndpoint &&
      other.host == host &&
      other.port == port &&
      other.scheme == scheme &&
      other.username == username &&
      other.password == password;

  @override
  int get hashCode => Object.hash(host, port, scheme, username, password);

  @override
  String toString() => 'HttpProxyEndpoint($scheme://$authority)';
}

/// 自定义代理字符串解析结果。
class HttpProxyParseResult {
  const HttpProxyParseResult.valid(this.endpoint) : error = null;

  const HttpProxyParseResult.invalid(this.error) : endpoint = null;

  final HttpProxyEndpoint? endpoint;
  final ProxyEndpointError? error;

  bool get isValid => endpoint != null;
}

/// 解析用户输入的代理地址或系统代理单项字符串。
///
/// 支持：
/// - `127.0.0.1:7897`、`localhost:7890`、`[::1]:7897`
/// - `http://127.0.0.1:7897`、`https://proxy.example.com:8443`
/// - `http://user:pass@127.0.0.1:7897`
///
/// 对 `socks://` / `socks4://` / `socks5://` / `socks5h://` 显式返回
/// [ProxyEndpointError.unsupportedScheme]（Dart `HttpClient.findProxy` 仅支持 HTTP 代理隧道）。
HttpProxyParseResult parseHttpProxyEndpoint(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.empty);
  }
  if (trimmed.contains(RegExp(r'\s'))) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.invalidFormat);
  }

  final hasScheme = trimmed.contains('://');
  final normalized = hasScheme ? trimmed : 'http://$trimmed';
  final uri = Uri.tryParse(normalized);
  if (uri == null || uri.host.isEmpty) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.invalidFormat);
  }

  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'socks' ||
      scheme == 'socks4' ||
      scheme == 'socks4a' ||
      scheme == 'socks5' ||
      scheme == 'socks5h') {
    return const HttpProxyParseResult.invalid(
      ProxyEndpointError.unsupportedScheme,
    );
  }
  if (scheme != 'http' && scheme != 'https') {
    return const HttpProxyParseResult.invalid(
      ProxyEndpointError.unsupportedScheme,
    );
  }

  // 不允许携带非根路径或查询参数，避免把普通网页 URL 误当作代理地址。
  if ((uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.invalidFormat);
  }

  if (!uri.hasPort || uri.port < 1 || uri.port > 65535) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.invalidPort);
  }

  String? username;
  String? password;
  if (uri.userInfo.isNotEmpty) {
    final sep = uri.userInfo.indexOf(':');
    if (sep < 0) {
      username = _tryDecodeComponent(uri.userInfo);
    } else {
      username = _tryDecodeComponent(uri.userInfo.substring(0, sep));
      password = _tryDecodeComponent(uri.userInfo.substring(sep + 1));
    }
  }

  final cleanHost = _stripIpv6Brackets(uri.host);
  if (cleanHost.isEmpty) {
    return const HttpProxyParseResult.invalid(ProxyEndpointError.invalidFormat);
  }

  return HttpProxyParseResult.valid(
    HttpProxyEndpoint(
      host: cleanHost,
      port: uri.port,
      scheme: scheme,
      username: username,
      password: password,
    ),
  );
}

String _tryDecodeComponent(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return value;
  }
}

String _stripIpv6Brackets(String host) {
  if (host.startsWith('[') && host.endsWith(']') && host.length > 2) {
    return host.substring(1, host.length - 1);
  }
  return host;
}

/// 操作系统或环境变量当前激活的代理快照。
class SystemProxySnapshot {
  const SystemProxySnapshot({
    this.enabled = false,
    this.httpProxy,
    this.httpsProxy,
    this.socksProxy,
    this.pacUrl,
    this.pacResolvedProxy,
    this.bypassList = const <String>[],
    this.excludeSimpleHostnames = false,
  });

  static const SystemProxySnapshot none = SystemProxySnapshot();

  final bool enabled;
  final HttpProxyEndpoint? httpProxy;
  final HttpProxyEndpoint? httpsProxy;

  /// 仅记录检测到的 SOCKS 代理地址 (`host:port`)，便于在无 HTTP 代理时提示用户。
  final String? socksProxy;

  /// 若系统采用 PAC 自动配置模式，记录 PAC 脚本 URL。
  final String? pacUrl;

  /// 从本地 PAC 脚本提取到的兜底 HTTP 代理终点。
  final HttpProxyEndpoint? pacResolvedProxy;

  /// 绕过代理的主机/通配符/CIDR 列表。
  final List<String> bypassList;

  /// 是否跳过无点号简单主机名（等同 Windows `<local>` 与 macOS `ExcludeSimpleHostnames`）。
  final bool excludeSimpleHostnames;

  /// 是否存在可用于 `HttpClient.findProxy` 的有效 HTTP 代理。
  bool get hasUsableHttpProxy =>
      enabled &&
      (httpsProxy != null || httpProxy != null || pacResolvedProxy != null);

  /// 未配置 HTTP 代理但检测到了 SOCKS 代理（用于 UI 状态提示）。
  bool get hasOnlySocksProxy =>
      enabled &&
      !hasUsableHttpProxy &&
      socksProxy != null &&
      socksProxy!.trim().isNotEmpty;

  /// 用于 UI 简洁展示的当前代理地址。
  String? get displayAddress {
    final primary = httpsProxy ?? httpProxy ?? pacResolvedProxy;
    return primary?.displayAddress;
  }

  /// 为给定目标 [uri] 选择 HTTP 代理终点（未启用或命中绕过规则返回 `null`）。
  HttpProxyEndpoint? selectForUri(Uri uri) {
    if (!hasUsableHttpProxy) return null;
    if (shouldBypassProxy(
      uri,
      bypassList,
      excludeSimpleHostnames: excludeSimpleHostnames,
    )) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https' || scheme == 'wss') {
      return httpsProxy ?? httpProxy ?? pacResolvedProxy;
    }
    return httpProxy ?? httpsProxy ?? pacResolvedProxy;
  }

  SystemProxySnapshot withPacResolvedProxy(
    HttpProxyEndpoint? resolved, {
    String? socksFallback,
  }) {
    return SystemProxySnapshot(
      enabled: enabled || resolved != null,
      httpProxy: httpProxy,
      httpsProxy: httpsProxy,
      socksProxy: socksProxy ?? socksFallback,
      pacUrl: pacUrl,
      pacResolvedProxy: resolved,
      bypassList: bypassList,
      excludeSimpleHostnames: excludeSimpleHostnames,
    );
  }

  /// 从原生平台 MethodChannel 返回的原始映射解析系统代理快照。
  factory SystemProxySnapshot.fromPlatformMap(Map<Object?, Object?>? raw) {
    if (raw == null || raw.isEmpty) return SystemProxySnapshot.none;

    final enabledFlag = raw['enabled'] == true;
    final rawProxyServer = _readTrimmedString(raw['proxyServer']);
    final rawHttpProxy = _readTrimmedString(raw['httpProxy']);
    final rawHttpsProxy = _readTrimmedString(raw['httpsProxy']);
    final rawSocksProxy = _readTrimmedString(raw['socksProxy']);
    final rawPacUrl = _readTrimmedString(raw['pacUrl']);
    final rawBypass = _readTrimmedString(raw['bypass']);
    final excludeSimple = raw['excludeSimpleHostnames'] == true;

    final bypassEntries = <String>[];
    if (rawBypass != null) {
      bypassEntries.addAll(splitBypassRules(rawBypass));
    }
    final rawBypassList = raw['bypassList'];
    if (rawBypassList is List) {
      for (final item in rawBypassList) {
        if (item is String) {
          bypassEntries.addAll(splitBypassRules(item));
        }
      }
    }

    HttpProxyEndpoint? httpProxy;
    HttpProxyEndpoint? httpsProxy;
    String? socksProxy = _normalizeSocksDisplay(rawSocksProxy);

    if (rawProxyServer != null && enabledFlag) {
      final parsed = parseWindowsProxyServer(rawProxyServer);
      httpProxy = parsed.httpProxy;
      httpsProxy = parsed.httpsProxy;
      socksProxy ??= parsed.socksProxy;
    }

    if (httpProxy == null && rawHttpProxy != null) {
      httpProxy = parseHttpProxyEndpoint(rawHttpProxy).endpoint;
    }
    if (httpsProxy == null && rawHttpsProxy != null) {
      httpsProxy = parseHttpProxyEndpoint(rawHttpsProxy).endpoint;
    }

    final effectiveEnabled =
        enabledFlag ||
        httpProxy != null ||
        httpsProxy != null ||
        (rawPacUrl != null && rawPacUrl.isNotEmpty);

    return SystemProxySnapshot(
      enabled: effectiveEnabled,
      httpProxy: httpProxy,
      httpsProxy: httpsProxy,
      socksProxy: socksProxy,
      pacUrl: rawPacUrl,
      bypassList: List<String>.unmodifiable(bypassEntries),
      excludeSimpleHostnames: excludeSimple,
    );
  }

  /// 从进程环境变量 (`http_proxy` / `https_proxy` / `all_proxy` / `no_proxy`) 构造兜底快照。
  factory SystemProxySnapshot.fromEnvironment(Map<String, String> env) {
    String? readEnv(String lower, String upper) {
      final v = env[lower] ?? env[upper];
      if (v == null) return null;
      final trimmed = v.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    final rawHttp = readEnv('http_proxy', 'HTTP_PROXY');
    final rawHttps = readEnv('https_proxy', 'HTTPS_PROXY');
    final rawAll = readEnv('all_proxy', 'ALL_PROXY');
    final rawNoProxy = readEnv('no_proxy', 'NO_PROXY');

    HttpProxyEndpoint? httpProxy;
    HttpProxyEndpoint? httpsProxy;
    String? socksProxy;

    void classify(String? raw, {required bool isHttp, required bool isHttps}) {
      if (raw == null) return;
      final parsed = parseHttpProxyEndpoint(raw);
      if (parsed.isValid) {
        if (isHttp) httpProxy ??= parsed.endpoint;
        if (isHttps) httpsProxy ??= parsed.endpoint;
      } else if (parsed.error == ProxyEndpointError.unsupportedScheme) {
        socksProxy ??= _normalizeSocksDisplay(raw);
      }
    }

    classify(rawHttp, isHttp: true, isHttps: false);
    classify(rawHttps, isHttp: false, isHttps: true);
    classify(rawAll, isHttp: true, isHttps: true);

    final hasAny =
        httpProxy != null || httpsProxy != null || socksProxy != null;
    if (!hasAny) return SystemProxySnapshot.none;

    return SystemProxySnapshot(
      enabled: true,
      httpProxy: httpProxy,
      httpsProxy: httpsProxy,
      socksProxy: socksProxy,
      bypassList: rawNoProxy == null
          ? const <String>[]
          : List<String>.unmodifiable(splitBypassRules(rawNoProxy)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SystemProxySnapshot &&
      other.enabled == enabled &&
      other.httpProxy == httpProxy &&
      other.httpsProxy == httpsProxy &&
      other.socksProxy == socksProxy &&
      other.pacUrl == pacUrl &&
      other.pacResolvedProxy == pacResolvedProxy &&
      other.excludeSimpleHostnames == excludeSimpleHostnames &&
      _stringListsEqual(other.bypassList, bypassList);

  @override
  int get hashCode => Object.hash(
    enabled,
    httpProxy,
    httpsProxy,
    socksProxy,
    pacUrl,
    pacResolvedProxy,
    excludeSimpleHostnames,
    Object.hashAll(bypassList),
  );
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String? _readTrimmedString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _normalizeSocksDisplay(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'socks5://$trimmed',
  );
  if (uri == null || uri.host.isEmpty || !uri.hasPort || uri.port <= 0) {
    return null;
  }
  final host = _stripIpv6Brackets(uri.host);
  final formatted = host.contains(':') ? '[$host]' : host;
  return '$formatted:${uri.port}';
}

/// 解析 Windows 注册表 `Internet Settings\ProxyServer` 字段。
///
/// 兼容：
/// - 裸混合端口：`127.0.0.1:7897` 或 `http://127.0.0.1:7897`
/// - 分协议列表：`http=127.0.0.1:10809;https=127.0.0.1:10809;socks=127.0.0.1:10808`
({
  HttpProxyEndpoint? httpProxy,
  HttpProxyEndpoint? httpsProxy,
  String? socksProxy,
})
parseWindowsProxyServer(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (httpProxy: null, httpsProxy: null, socksProxy: null);
  }

  // 不含 `=` 和 `;` 时直接作为通用 HTTP/HTTPS 代理（Clash / Mihomo 默认格式）。
  if (!trimmed.contains('=') && !trimmed.contains(';')) {
    final parsed = parseHttpProxyEndpoint(trimmed);
    if (parsed.isValid) {
      return (
        httpProxy: parsed.endpoint,
        httpsProxy: parsed.endpoint,
        socksProxy: null,
      );
    }
    if (parsed.error == ProxyEndpointError.unsupportedScheme) {
      return (
        httpProxy: null,
        httpsProxy: null,
        socksProxy: _normalizeSocksDisplay(trimmed),
      );
    }
    return (httpProxy: null, httpsProxy: null, socksProxy: null);
  }

  HttpProxyEndpoint? httpProxy;
  HttpProxyEndpoint? httpsProxy;
  HttpProxyEndpoint? fallbackProxy;
  String? socksProxy;

  for (final segment in trimmed.split(';')) {
    final entry = segment.trim();
    if (entry.isEmpty) continue;
    final eqIndex = entry.indexOf('=');
    if (eqIndex < 0) {
      final parsed = parseHttpProxyEndpoint(entry);
      if (parsed.isValid) {
        fallbackProxy ??= parsed.endpoint;
      } else if (parsed.error == ProxyEndpointError.unsupportedScheme) {
        socksProxy ??= _normalizeSocksDisplay(entry);
      }
      continue;
    }
    final key = entry.substring(0, eqIndex).trim().toLowerCase();
    final value = entry.substring(eqIndex + 1).trim();
    if (value.isEmpty) continue;
    switch (key) {
      case 'http':
        httpProxy ??= parseHttpProxyEndpoint(value).endpoint;
      case 'https':
        httpsProxy ??= parseHttpProxyEndpoint(value).endpoint;
      case 'socks' || 'socks4' || 'socks5':
        socksProxy ??= _normalizeSocksDisplay(value);
      default:
        break;
    }
  }

  return (
    httpProxy: httpProxy ?? fallbackProxy,
    httpsProxy: httpsProxy ?? fallbackProxy,
    socksProxy: socksProxy,
  );
}

/// 从简单 PAC 脚本（如 Clash / v2rayN 本地 PAC）静态提取第一个 HTTP/HTTPS 代理指令。
///
/// 不执行任意 JS，仅在引号字面量中匹配 `PROXY host:port` / `HTTPS host:port` /
/// `SOCKS5 host:port`，安全零依赖。
({HttpProxyEndpoint? httpProxy, String? socksProxy}) extractProxyFromPacScript(
  String script,
) {
  if (script.isEmpty) return (httpProxy: null, socksProxy: null);

  final quotedLiteralPattern = RegExp(
    r'''(?:"([^"\\]*(?:\\.[^"\\]*)*)"|'([^'\\]*(?:\\.[^'\\]*)*)')''',
  );
  final directivePattern = RegExp(
    r'\b(PROXY|HTTPS|HTTP|SOCKS5|SOCKS4|SOCKS)\s+([A-Za-z0-9.\-:\[\]]+:\d{1,5})\b',
    caseSensitive: false,
  );

  HttpProxyEndpoint? httpProxy;
  String? socksProxy;

  for (final quoteMatch in quotedLiteralPattern.allMatches(script)) {
    final content = quoteMatch.group(1) ?? quoteMatch.group(2);
    if (content == null || content.isEmpty) continue;
    for (final match in directivePattern.allMatches(content)) {
      final keyword = match.group(1)!.toUpperCase();
      final target = match.group(2)!;
      if (keyword == 'PROXY' || keyword == 'HTTP' || keyword == 'HTTPS') {
        final schemePrefix = keyword == 'HTTPS' ? 'https://' : 'http://';
        final parsed = parseHttpProxyEndpoint('$schemePrefix$target');
        if (parsed.isValid) {
          httpProxy ??= parsed.endpoint;
          return (httpProxy: httpProxy, socksProxy: socksProxy);
        }
      } else {
        socksProxy ??= _normalizeSocksDisplay(target);
      }
    }
  }

  return (httpProxy: httpProxy, socksProxy: socksProxy);
}

/// 将分号、逗号或空白分隔的绕过规则字符串拆为规范化条目标记列表。
List<String> splitBypassRules(String raw) {
  if (raw.trim().isEmpty) return const <String>[];
  return raw
      .split(RegExp(r'[;,\s]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

/// 判断目标请求 [uri] 是否应绕过代理直接连接。
///
/// 始终放行本地回环地址 (`localhost` / `127.0.0.0/8` / `::1` / `0.0.0.0`)，
/// 避免把本机 ComfyUI、Ollama 或本地 MCP 服务错误转发至外部代理。
bool shouldBypassProxy(
  Uri uri,
  List<String> bypassRules, {
  bool excludeSimpleHostnames = false,
}) {
  final rawHost = uri.host.trim().toLowerCase();
  if (rawHost.isEmpty) return true;

  final host = _stripZoneId(_stripIpv6Brackets(rawHost));
  if (_isLoopbackHost(host)) return true;

  final isSimpleHostname = !host.contains('.') && !host.contains(':');
  if (excludeSimpleHostnames && isSimpleHostname) return true;

  final port = uri.hasPort
      ? uri.port
      : switch (uri.scheme.toLowerCase()) {
          'https' || 'wss' => 443,
          'http' || 'ws' => 80,
          _ => null,
        };

  for (final rawRule in bypassRules) {
    final rule = rawRule.trim().toLowerCase();
    if (rule.isEmpty) continue;
    if (rule == '*') return true;
    if (rule == '<local>') {
      if (isSimpleHostname) return true;
      continue;
    }
    if (_matchesBypassRule(host, port, rule)) return true;
  }
  return false;
}

String _stripZoneId(String host) {
  final pct = host.indexOf('%');
  return pct < 0 ? host : host.substring(0, pct);
}

bool _isLoopbackHost(String host) {
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host == '::1' ||
      host == '0:0:0:0:0:0:0:1' ||
      host == '0.0.0.0') {
    return true;
  }
  final ipv4 = _parseIpv4(host);
  if (ipv4 != null) {
    // 127.0.0.0/8 整个网段均为本机回环。
    return ((ipv4 >> 24) & 0xFF) == 127;
  }
  return false;
}

bool _matchesBypassRule(String host, int? port, String rawRule) {
  // 去掉可选协议前缀（部分 Windows 注册表条目可能带 http://）。
  var rule = rawRule;
  final schemeIdx = rule.indexOf('://');
  if (schemeIdx >= 0) {
    rule = rule.substring(schemeIdx + 3);
  }
  // 去掉可选尾斜杠。
  final slashIdx = rule.indexOf('/');
  if (slashIdx >= 0 && _isCidrRule(rule)) {
    return _matchesCidr(host, rule);
  }
  if (slashIdx >= 0) {
    rule = rule.substring(0, slashIdx);
  }

  // 解析可选端口（注意区分裸 IPv6 与 host:port）。
  String ruleHost = rule;
  String? rulePort;
  if (rule.startsWith('[')) {
    final closeIdx = rule.indexOf(']');
    if (closeIdx > 1) {
      ruleHost = rule.substring(1, closeIdx);
      if (closeIdx + 1 < rule.length && rule[closeIdx + 1] == ':') {
        rulePort = rule.substring(closeIdx + 2);
      }
    }
  } else {
    final firstColon = rule.indexOf(':');
    final lastColon = rule.lastIndexOf(':');
    if (firstColon > 0 && firstColon == lastColon) {
      ruleHost = rule.substring(0, firstColon);
      rulePort = rule.substring(firstColon + 1);
    }
  }

  if (rulePort != null && rulePort.isNotEmpty && rulePort != '*') {
    final expectedPort = int.tryParse(rulePort);
    if (expectedPort != null && port != expectedPort) {
      return false;
    }
  }

  if (ruleHost.isEmpty) return false;
  if (ruleHost == host) return true;

  // 通配符规则（如 192.168.*、*.local、127.*）
  if (ruleHost.contains('*') || ruleHost.contains('?')) {
    final escaped = RegExp.escape(ruleHost)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp('^$escaped\$').hasMatch(host);
  }

  // 前导点号（.example.com）或标准域名后缀匹配（no_proxy=example.com 匹配 sub.example.com）
  final bareDomain = ruleHost.startsWith('.')
      ? ruleHost.substring(1)
      : ruleHost;
  if (bareDomain.isEmpty) return false;
  if (host == bareDomain) return true;
  if (_parseIpv4(bareDomain) == null && !bareDomain.contains(':')) {
    return host.endsWith('.$bareDomain');
  }
  return false;
}

bool _isCidrRule(String rule) {
  final parts = rule.split('/');
  if (parts.length != 2) return false;
  final prefixLen = int.tryParse(parts[1]);
  if (prefixLen == null || prefixLen < 0) return false;
  final addr = _stripIpv6Brackets(parts[0]);
  return _parseIpv4(addr) != null || _parseIpv6(addr) != null;
}

bool _matchesCidr(String host, String cidr) {
  final parts = cidr.split('/');
  if (parts.length != 2) return false;
  final prefixLen = int.tryParse(parts[1]);
  if (prefixLen == null || prefixLen < 0) return false;
  final networkAddr = _stripIpv6Brackets(parts[0]);

  final hostV4 = _parseIpv4(host);
  final netV4 = _parseIpv4(networkAddr);
  if (hostV4 != null && netV4 != null) {
    if (prefixLen > 32) return false;
    if (prefixLen == 0) return true;
    final mask = (0xFFFFFFFF << (32 - prefixLen)) & 0xFFFFFFFF;
    return (hostV4 & mask) == (netV4 & mask);
  }

  final hostV6 = _parseIpv6(host);
  final netV6 = _parseIpv6(networkAddr);
  if (hostV6 != null && netV6 != null) {
    if (prefixLen > 128) return false;
    var remaining = prefixLen;
    for (var i = 0; i < 8 && remaining > 0; i++) {
      if (remaining >= 16) {
        if (hostV6[i] != netV6[i]) return false;
        remaining -= 16;
      } else {
        final mask = (0xFFFF << (16 - remaining)) & 0xFFFF;
        if ((hostV6[i] & mask) != (netV6[i] & mask)) return false;
        remaining = 0;
      }
    }
    return true;
  }
  return false;
}

int? _parseIpv4(String text) {
  final parts = text.split('.');
  if (parts.length != 4) return null;
  var result = 0;
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return null;
    final octet = int.tryParse(part);
    if (octet == null || octet < 0 || octet > 255) return null;
    result = (result << 8) | octet;
  }
  return result;
}

List<int>? _parseIpv6(String text) {
  if (!text.contains(':')) return null;
  final clean = _stripZoneId(_stripIpv6Brackets(text));
  final doubleColon = clean.indexOf('::');
  if (doubleColon != clean.lastIndexOf('::')) return null;

  List<int>? parseGroups(String segment) {
    if (segment.isEmpty) return <int>[];
    final tokens = segment.split(':');
    final groups = <int>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.contains('.') && i == tokens.length - 1) {
        final v4 = _parseIpv4(token);
        if (v4 == null) return null;
        groups.add((v4 >> 16) & 0xFFFF);
        groups.add(v4 & 0xFFFF);
      } else {
        if (token.isEmpty || token.length > 4) return null;
        final value = int.tryParse(token, radix: 16);
        if (value == null || value < 0 || value > 0xFFFF) return null;
        groups.add(value);
      }
    }
    return groups;
  }

  if (doubleColon < 0) {
    final groups = parseGroups(clean);
    if (groups == null || groups.length != 8) return null;
    return groups;
  }

  final left = parseGroups(clean.substring(0, doubleColon));
  final right = parseGroups(clean.substring(doubleColon + 2));
  if (left == null || right == null) return null;
  final missing = 8 - left.length - right.length;
  if (missing < 1) return null;
  return <int>[...left, ...List<int>.filled(missing, 0), ...right];
}

/// 单次请求的最终代理解析结果。
class HttpProxyResolution {
  const HttpProxyResolution.direct() : directive = 'DIRECT', endpoint = null;

  HttpProxyResolution.proxy(HttpProxyEndpoint this.endpoint)
    : directive = endpoint.pacDirective;

  /// 直接返回给 `HttpClient.findProxy` 的字符串（`'DIRECT'` 或 `'PROXY host:port'`）。
  final String directive;

  /// 命中的 HTTP 代理终点（直连时为 `null`）。
  final HttpProxyEndpoint? endpoint;

  bool get isDirect => endpoint == null;
}

/// 按当前生效模式、自定义代理、系统代理快照与环境变量快照，解析 [uri] 的代理路由。
///
/// - `modeName`: `'system'` / `'direct'` / `'custom'`（与 `AppProxyMode` 存储名一致，
///   保持 `lib/core/` 不依赖 `lib/data/`）。
HttpProxyResolution resolveHttpProxy({
  required Uri uri,
  required String modeName,
  required String customProxyUrl,
  required SystemProxySnapshot systemSnapshot,
  required SystemProxySnapshot envSnapshot,
}) {
  switch (modeName) {
    case 'direct':
      return const HttpProxyResolution.direct();
    case 'custom':
      if (shouldBypassProxy(uri, const <String>[])) {
        return const HttpProxyResolution.direct();
      }
      final parsed = parseHttpProxyEndpoint(customProxyUrl);
      if (parsed.isValid) {
        return HttpProxyResolution.proxy(parsed.endpoint!);
      }
      return const HttpProxyResolution.direct();
    case 'system':
    default:
      if (systemSnapshot.hasUsableHttpProxy) {
        final selected = systemSnapshot.selectForUri(uri);
        if (selected != null) {
          return HttpProxyResolution.proxy(selected);
        }
        return const HttpProxyResolution.direct();
      }
      if (envSnapshot.hasUsableHttpProxy) {
        final selected = envSnapshot.selectForUri(uri);
        if (selected != null) {
          return HttpProxyResolution.proxy(selected);
        }
      }
      return const HttpProxyResolution.direct();
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/ui/core/network/http_overrides_installer.dart';
import 'package:novelai_harness/ui/core/network/system_proxy_channel.dart';

/// 应用网络代理实时状态快照（供设置页只读展示当前系统代理探测结果）。
@immutable
class NetworkProxyStatus {
  const NetworkProxyStatus({
    this.mode = AppProxyMode.system,
    this.customProxyUrl = '',
    this.systemSnapshot = SystemProxySnapshot.none,
    this.envSnapshot = SystemProxySnapshot.none,
  });

  final AppProxyMode mode;
  final String customProxyUrl;
  final SystemProxySnapshot systemSnapshot;
  final SystemProxySnapshot envSnapshot;

  /// 当前在「跟随系统」模式下生效的 HTTP 代理地址（未检测到返回 `null`）。
  String? get activeSystemAddress =>
      systemSnapshot.displayAddress ?? envSnapshot.displayAddress;

  /// 是否已检测到可用的系统 HTTP 代理（含环境变量与 PAC 解析结果）。
  bool get hasActiveSystemProxy => activeSystemAddress != null;

  /// 是否仅检测到 SOCKS 代理而无可用 HTTP 代理。
  bool get hasOnlySocksProxy =>
      !hasActiveSystemProxy &&
      (systemSnapshot.hasOnlySocksProxy || envSnapshot.hasOnlySocksProxy);

  /// 仅 SOCKS 场景下用于提示用户的 SOCKS 代理地址。
  String? get socksOnlyAddress =>
      systemSnapshot.socksProxy ?? envSnapshot.socksProxy;

  /// 诊断导出只使用不含身份信息的展示地址，保留 IPv6 主机的方括号。
  DiagnosticProxySummary get diagnosticSummary {
    switch (mode) {
      case AppProxyMode.direct:
        return const DiagnosticProxySummary(mode: 'direct');
      case AppProxyMode.system:
        final address = activeSystemAddress;
        return DiagnosticProxySummary(
          mode: 'system',
          displayAddress: address == null
              ? null
              : DiagnosticLogger.sanitize(address),
          hasOnlySocksProxy: hasOnlySocksProxy,
        );
      case AppProxyMode.custom:
        final endpoint = parseHttpProxyEndpoint(customProxyUrl).endpoint;
        return DiagnosticProxySummary(
          mode: 'custom',
          displayAddress: endpoint == null
              ? (customProxyUrl.trim().isEmpty ? null : '(invalid)')
              : DiagnosticLogger.sanitize(
                  '${endpoint.scheme}://${endpoint.displayAddress}',
                ),
        );
    }
  }

  NetworkProxyStatus copyWith({
    AppProxyMode? mode,
    String? customProxyUrl,
    SystemProxySnapshot? systemSnapshot,
    SystemProxySnapshot? envSnapshot,
  }) => NetworkProxyStatus(
    mode: mode ?? this.mode,
    customProxyUrl: customProxyUrl ?? this.customProxyUrl,
    systemSnapshot: systemSnapshot ?? this.systemSnapshot,
    envSnapshot: envSnapshot ?? this.envSnapshot,
  );

  @override
  bool operator ==(Object other) =>
      other is NetworkProxyStatus &&
      other.mode == mode &&
      other.customProxyUrl == customProxyUrl &&
      other.systemSnapshot == systemSnapshot &&
      other.envSnapshot == envSnapshot;

  @override
  int get hashCode =>
      Object.hash(mode, customProxyUrl, systemSnapshot, envSnapshot);
}

/// 应用级网络代理控制器（全局单一事实源，生命周期与进程一致）。
///
/// 职责：
/// - 在 `main()` 最早阶段挂载 `HttpOverrides.global`，让全部 `package:http` / `dart:io`
///   请求在无需开启 TUN 虚拟网卡的情况下自动兼容 Clash / Mihomo / v2rayN 等系统代理模式；
/// - 响应操作系统代理变更广播与窗口切回前台 (`AppLifecycleState.resumed`) 自动刷新；
/// - 在 `AppProxyMode.system` / `direct` / `custom` 之间热切换，无需重启应用。
class AppNetworkProxyController {
  AppNetworkProxyController._();

  static final AppNetworkProxyController instance =
      AppNetworkProxyController._();

  static const Duration _backgroundRefreshThrottle = Duration(seconds: 3);
  static const Duration _syncReadThrottle = Duration(seconds: 1);

  final ValueNotifier<NetworkProxyStatus> status =
      ValueNotifier<NetworkProxyStatus>(const NetworkProxyStatus());

  bool _overridesInstalled = false;
  bool _initialized = false;
  bool _refreshInFlight = false;
  DateTime? _lastRefreshAt;
  DateTime? _lastSyncReadAt;
  SystemProxySnapshot _latestSystemSnapshot = SystemProxySnapshot.none;
  AppLifecycleListener? _lifecycleListener;

  String? _cachedPacUrl;
  ({HttpProxyEndpoint? httpProxy, String? socksProxy})? _cachedPacResult;

  /// 在任何 `http.Client()` 创建前安装全局 `HttpOverrides`。
  void installHttpOverrides() {
    if (_overridesInstalled) return;
    _overridesInstalled = true;
    final env = readEnvironmentProxySnapshot();
    final syncSystem = readPlatformSystemProxySync();
    if (syncSystem != null) {
      _lastSyncReadAt = DateTime.now();
      _latestSystemSnapshot = syncSystem;
    }
    status.value = status.value.copyWith(
      envSnapshot: env,
      systemSnapshot: syncSystem ?? status.value.systemSnapshot,
    );
    installAppHttpOverrides(
      resolveProxy: resolveForUri,
      lookupCredentialsEndpoint: _lookupCredentialsEndpoint,
      onProxyLookupActivity: _onProxyLookupActivity,
    );
  }

  /// 启动初始化：注册原生代理变更监听、生命周期前台恢复刷新，并同步拉取一次系统代理。
  Future<void> initialize() async {
    installHttpOverrides();
    if (!_initialized) {
      _initialized = true;
      SystemProxyChannel.setListener((snapshot) {
        unawaited(_applySystemSnapshot(snapshot));
      });
      _lifecycleListener = AppLifecycleListener(
        onResume: () {
          unawaited(refreshSystemProxy(force: true));
        },
      );
    }
    await refreshSystemProxy(force: true);
  }

  /// 同步用户保存的配置（由 `syncAppControllersFromConfig` 统一调用）。
  void syncFromConfig(AppConfig config) {
    final trimmedUrl = config.customProxyUrl.trim();
    final current = status.value;
    if (current.mode == config.proxyMode &&
        current.customProxyUrl == trimmedUrl) {
      return;
    }
    status.value = current.copyWith(
      mode: config.proxyMode,
      customProxyUrl: trimmedUrl,
    );
    if (config.proxyMode == AppProxyMode.system && _initialized) {
      unawaited(refreshSystemProxy(force: true));
    }
  }

  /// 主动向原生通道刷新系统代理状态。
  Future<void> refreshSystemProxy({bool force = false}) async {
    if (_refreshInFlight) return;
    final now = DateTime.now();
    if (!force &&
        _lastRefreshAt != null &&
        now.difference(_lastRefreshAt!) < _backgroundRefreshThrottle) {
      return;
    }
    if (force) {
      _cachedPacUrl = null;
      _cachedPacResult = null;
    }
    _refreshInFlight = true;
    try {
      final snapshot =
          await SystemProxyChannel.fetchSystemProxy() ??
          readPlatformSystemProxySync();
      if (snapshot != null) {
        _lastRefreshAt = now;
        await _applySystemSnapshot(snapshot);
      }
    } finally {
      _refreshInFlight = false;
    }
  }

  Future<void> _applySystemSnapshot(SystemProxySnapshot rawSnapshot) async {
    var effective = rawSnapshot;
    final pacUrl = rawSnapshot.pacUrl;
    if (rawSnapshot.enabled &&
        !rawSnapshot.hasUsableHttpProxy &&
        pacUrl != null &&
        pacUrl.isNotEmpty) {
      final pacResult = await _resolvePacUrl(pacUrl);
      if (pacResult.httpProxy != null || pacResult.socksProxy != null) {
        effective = rawSnapshot.withPacResolvedProxy(
          pacResult.httpProxy,
          socksFallback: pacResult.socksProxy,
        );
      }
    } else if (pacUrl == null || pacUrl.isEmpty) {
      _cachedPacUrl = null;
      _cachedPacResult = null;
    }

    _latestSystemSnapshot = effective;
    final current = status.value;
    if (current.systemSnapshot != effective) {
      status.value = current.copyWith(systemSnapshot: effective);
    }
  }

  Future<({HttpProxyEndpoint? httpProxy, String? socksProxy})> _resolvePacUrl(
    String pacUrl,
  ) async {
    if (_cachedPacUrl == pacUrl && _cachedPacResult != null) {
      return _cachedPacResult!;
    }
    final script = await fetchPacScriptDirect(pacUrl);
    if (script == null) {
      return (httpProxy: null, socksProxy: null);
    }
    final result = extractProxyFromPacScript(script);
    _cachedPacUrl = pacUrl;
    _cachedPacResult = result;
    return result;
  }

  void _onProxyLookupActivity() {
    if (status.value.mode != AppProxyMode.system) return;
    final now = DateTime.now();
    if (_lastSyncReadAt == null ||
        now.difference(_lastSyncReadAt!) >= _syncReadThrottle) {
      final syncSnapshot = readPlatformSystemProxySync();
      if (syncSnapshot != null) {
        _lastSyncReadAt = now;
        if (syncSnapshot.hasUsableHttpProxy ||
            syncSnapshot.pacUrl == null ||
            syncSnapshot.pacUrl!.isEmpty) {
          _latestSystemSnapshot = syncSnapshot;
          if (status.value.systemSnapshot != syncSnapshot) {
            scheduleMicrotask(() {
              final current = status.value;
              if (current.systemSnapshot != _latestSystemSnapshot) {
                status.value = current.copyWith(
                  systemSnapshot: _latestSystemSnapshot,
                );
              }
            });
          }
          return;
        }
        // 同步读到 PAC 模式时，交由异步分支拉取 PAC 脚本解析。
        unawaited(_applySystemSnapshot(syncSnapshot));
        return;
      }
    }
    if (!_initialized) return;
    unawaited(refreshSystemProxy());
  }

  /// 同步解析给定请求 [uri] 应采用的代理策略（供 `HttpClient.findProxy` 直接调用）。
  HttpProxyResolution resolveForUri(Uri uri) {
    final current = status.value;
    return resolveHttpProxy(
      uri: uri,
      modeName: proxyModeStorage(current.mode),
      customProxyUrl: current.customProxyUrl,
      systemSnapshot: _latestSystemSnapshot,
      envSnapshot: current.envSnapshot,
    );
  }

  HttpProxyEndpoint? _lookupCredentialsEndpoint(String host, int port) {
    final current = status.value;
    final candidates = <HttpProxyEndpoint?>[
      if (current.mode == AppProxyMode.custom)
        parseHttpProxyEndpoint(current.customProxyUrl).endpoint,
      if (current.mode == AppProxyMode.system) ...[
        current.systemSnapshot.httpsProxy,
        current.systemSnapshot.httpProxy,
        current.systemSnapshot.pacResolvedProxy,
        current.envSnapshot.httpsProxy,
        current.envSnapshot.httpProxy,
      ],
    ];
    final normalizedHost = host.toLowerCase();
    for (final candidate in candidates) {
      if (candidate == null || !candidate.hasCredentials) continue;
      if (candidate.port == port &&
          candidate.host.toLowerCase() == normalizedHost) {
        return candidate;
      }
    }
    return null;
  }

  /// 释放生命周期监听器（通常仅用于测试清理）。
  @visibleForTesting
  void disposeLifecycleListenerForTest() {
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
  }
}

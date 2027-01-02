import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';

import 'package:novelai_harness/core/harness/presets/agent_preset.dart';

/// 本机 MCP Server 面对收费生图/超分请求时的点数保护策略。
enum LocalMcpPaidPolicy {
  /// 触发非零点数消耗时，复用应用内确认弹窗征求用户同意（默认）。
  ask,

  /// 仅允许免费操作，自动拦截所有需消耗 Anlas 点数的生图/超分/修复请求。
  freeOnly,

  /// 免确认自动放行收费操作（适合全自动无人值守的外部 Agent 流程）。
  allowPaid,
}

LocalMcpPaidPolicy parseLocalMcpPaidPolicy(String? raw) => switch (raw) {
  'free_only' => LocalMcpPaidPolicy.freeOnly,
  'allow_paid' => LocalMcpPaidPolicy.allowPaid,
  _ => LocalMcpPaidPolicy.ask,
};

String localMcpPaidPolicyStorage(LocalMcpPaidPolicy policy) => switch (policy) {
  LocalMcpPaidPolicy.ask => 'ask',
  LocalMcpPaidPolicy.freeOnly => 'free_only',
  LocalMcpPaidPolicy.allowPaid => 'allow_paid',
};

/// 允许对外通过本机 MCP Server 暴露的应用内置工具白名单目录。
///
/// 刻意排除内部聊天专属工具（`ask_user` / `context_memory` / `send_chat_image` /
/// `describe_tools` / `run_pipeline`）、高危宿主机终端/文件工具（`workspace_*`）
/// 以及已接入的外部 MCP 工具（防止递归套娃）。
abstract final class LocalMcpToolCatalog {
  static const List<String> allExposableTools = [
    PresetToolKeys.generate,
    PresetToolKeys.upscale,
    PresetToolKeys.inpaint,
    PresetToolKeys.aiEditImage,
    PresetToolKeys.accountInfo,
    PresetToolKeys.getParams,
    PresetToolKeys.updateParams,
    PresetToolKeys.characterPrompts,
    PresetToolKeys.referenceGuides,
    PresetToolKeys.imageAnnotations,
    PresetToolKeys.promptLibrary,
    PresetToolKeys.danbooruTags,
    PresetToolKeys.viewCanvasImage,
    PresetToolKeys.webResearch,
    PresetToolKeys.loadSkill,
  ];

  static const Set<String> _exposableSet = {
    PresetToolKeys.generate,
    PresetToolKeys.upscale,
    PresetToolKeys.inpaint,
    PresetToolKeys.aiEditImage,
    PresetToolKeys.accountInfo,
    PresetToolKeys.getParams,
    PresetToolKeys.updateParams,
    PresetToolKeys.characterPrompts,
    PresetToolKeys.referenceGuides,
    PresetToolKeys.imageAnnotations,
    PresetToolKeys.promptLibrary,
    PresetToolKeys.danbooruTags,
    PresetToolKeys.viewCanvasImage,
    PresetToolKeys.webResearch,
    PresetToolKeys.loadSkill,
  };

  static bool isExposable(String toolName) => _exposableSet.contains(toolName);

  /// 规范化工具开关列表：过滤非法或不可暴露键，并按目录顺序去重。
  /// 当 [raw] 为 `null` 时返回默认全量目录；传入空集合时保留为空。
  static List<String> normalizeEnabledTools(Iterable<String>? raw) {
    if (raw == null) return allExposableTools;
    final selected = raw.where(_exposableSet.contains).toSet();
    return List<String>.unmodifiable(
      allExposableTools.where(selected.contains),
    );
  }
}

/// 应用内置本机 MCP Server 配置（供外部 Agent 通过 Streamable HTTP 调用本应用能力）。
///
/// 属于单机本地网络监听配置，不随云同步跨设备覆盖；`authToken` 独立存入 `SecretStore`。
@immutable
class LocalMcpServerConfig {
  static const int defaultPort = 17621;
  static const int minPort = 1024;
  static const int maxPort = 65535;

  final bool enabled;
  final int port;
  final String authToken;
  final LocalMcpPaidPolicy paidPolicy;
  final List<String> enabledTools;

  const LocalMcpServerConfig({
    this.enabled = false,
    this.port = defaultPort,
    this.authToken = '',
    this.paidPolicy = LocalMcpPaidPolicy.ask,
    this.enabledTools = LocalMcpToolCatalog.allExposableTools,
  });

  static int normalizePort(int value, {bool allowEphemeralZero = false}) {
    if (allowEphemeralZero && value == 0) return 0;
    if (value < minPort || value > maxPort) return defaultPort;
    return value;
  }

  /// 生成 256-bit 加密随机 Bearer Token（Base64URL 无填充，带应用前缀）。
  static String generateAuthToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final encoded = base64UrlEncode(bytes).replaceAll('=', '');
    return 'st_mcp_$encoded';
  }

  String endpointUrlForPort([int? activePort]) {
    final resolvedPort = activePort ?? port;
    return 'http://127.0.0.1:$resolvedPort/mcp';
  }

  String get endpointUrl => endpointUrlForPort();

  /// 生成标准 `mcpServers` JSON 配置片段，供外部 Agent（Claude Code / Cursor / Antigravity 等）一键粘贴。
  String buildClientConfigJson({
    String serverName = 'salttoast',
    int? activePort,
  }) {
    final entry = <String, Object?>{
      'url': endpointUrlForPort(activePort),
      if (authToken.trim().isNotEmpty)
        'headers': <String, String>{
          'Authorization': 'Bearer ${authToken.trim()}',
        },
    };
    return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
      'mcpServers': <String, Object?>{serverName: entry},
    });
  }

  LocalMcpServerConfig copyWith({
    bool? enabled,
    int? port,
    String? authToken,
    LocalMcpPaidPolicy? paidPolicy,
    List<String>? enabledTools,
  }) {
    return LocalMcpServerConfig(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      authToken: authToken ?? this.authToken,
      paidPolicy: paidPolicy ?? this.paidPolicy,
      enabledTools: enabledTools != null
          ? LocalMcpToolCatalog.normalizeEnabledTools(enabledTools)
          : this.enabledTools,
    );
  }

  /// 仅序列化非敏感元数据；`authToken` 独立存入 `SecretStore`。
  Map<String, dynamic> toPublicJson() => {
    'enabled': enabled,
    'port': normalizePort(port),
    'paidPolicy': localMcpPaidPolicyStorage(paidPolicy),
    'enabledTools': LocalMcpToolCatalog.normalizeEnabledTools(enabledTools),
  };

  factory LocalMcpServerConfig.fromPublicJson(
    Map<String, dynamic>? json, {
    String authToken = '',
  }) {
    if (json == null) {
      return LocalMcpServerConfig(authToken: authToken.trim());
    }
    final rawPort = json['port'];
    final parsedPort = rawPort is num
        ? normalizePort(rawPort.toInt())
        : defaultPort;
    List<String>? rawEnabledTools;
    if (json['enabledTools'] case final List<Object?> items) {
      rawEnabledTools = items.map((e) => e.toString().trim()).toList();
    }
    return LocalMcpServerConfig(
      enabled: json['enabled'] == true,
      port: parsedPort,
      authToken: authToken.trim(),
      paidPolicy: parseLocalMcpPaidPolicy(json['paidPolicy']?.toString()),
      enabledTools: LocalMcpToolCatalog.normalizeEnabledTools(rawEnabledTools),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LocalMcpServerConfig) return false;
    if (enabled != other.enabled ||
        port != other.port ||
        authToken != other.authToken ||
        paidPolicy != other.paidPolicy ||
        enabledTools.length != other.enabledTools.length) {
      return false;
    }
    for (var i = 0; i < enabledTools.length; i++) {
      if (enabledTools[i] != other.enabledTools[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    port,
    authToken,
    paidPolicy,
    Object.hashAll(enabledTools),
  );
}

/// 本机 MCP Server 运行态枚举。
enum LocalMcpServerStatus { stopped, starting, running, error }

/// 本机 MCP Server 运行态快照（供设置页实时展示连接端点、暴露工具数与调用统计）。
@immutable
class LocalMcpServerRuntimeState {
  final LocalMcpServerStatus status;
  final int? boundPort;
  final int activeSessions;
  final int exposedToolCount;
  final int totalRequests;
  final String? lastToolCallName;
  final DateTime? lastToolCallAt;
  final String? errorMessage;

  const LocalMcpServerRuntimeState({
    this.status = LocalMcpServerStatus.stopped,
    this.boundPort,
    this.activeSessions = 0,
    this.exposedToolCount = 0,
    this.totalRequests = 0,
    this.lastToolCallName,
    this.lastToolCallAt,
    this.errorMessage,
  });

  String? get endpointUrl =>
      boundPort != null ? 'http://127.0.0.1:$boundPort/mcp' : null;

  LocalMcpServerRuntimeState copyWith({
    LocalMcpServerStatus? status,
    int? boundPort,
    bool clearBoundPort = false,
    int? activeSessions,
    int? exposedToolCount,
    int? totalRequests,
    String? lastToolCallName,
    DateTime? lastToolCallAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LocalMcpServerRuntimeState(
      status: status ?? this.status,
      boundPort: clearBoundPort ? null : (boundPort ?? this.boundPort),
      activeSessions: activeSessions ?? this.activeSessions,
      exposedToolCount: exposedToolCount ?? this.exposedToolCount,
      totalRequests: totalRequests ?? this.totalRequests,
      lastToolCallName: lastToolCallName ?? this.lastToolCallName,
      lastToolCallAt: lastToolCallAt ?? this.lastToolCallAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

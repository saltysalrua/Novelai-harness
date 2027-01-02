import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show Listenable, ValueListenable, immutable;
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/harness_story_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';

/// 外部 MCP 服务连接状态（Settings <-> Studio 解耦契约）。
enum SettingsMcpConnectionStatus { disconnected, connecting, connected, error }

/// 外部 MCP 已发现工具的精简只读快照。
@immutable
class SettingsMcpToolSnapshot {
  final String exposedName;
  final String description;

  const SettingsMcpToolSnapshot({
    required this.exposedName,
    required this.description,
  });
}

/// 单台外部 MCP 服务的运行态快照（Settings <-> Studio 解耦契约）。
@immutable
class SettingsMcpServerState {
  final String serverId;
  final SettingsMcpConnectionStatus status;
  final List<SettingsMcpToolSnapshot> tools;
  final String? errorMessage;

  const SettingsMcpServerState({
    required this.serverId,
    this.status = SettingsMcpConnectionStatus.disconnected,
    this.tools = const [],
    this.errorMessage,
  });
}

/// 新增或更新外部 MCP 服务时的跨特性输入载荷。
@immutable
class SettingsMcpServerInput {
  final String id;
  final String name;
  final String transportId;
  final bool enabled;
  final String url;
  final Map<String, String> headers;
  final String command;
  final List<String> args;
  final Map<String, String> env;
  final int timeoutSeconds;

  const SettingsMcpServerInput({
    required this.id,
    required this.name,
    required this.transportId,
    required this.enabled,
    required this.url,
    required this.headers,
    required this.command,
    required this.args,
    required this.env,
    required this.timeoutSeconds,
  });
}

/// 本机 MCP Server 运行态枚举（Settings <-> Studio 解耦契约）。
enum SettingsLocalMcpStatus { stopped, starting, running, error }

/// 本机 MCP Server 运行态快照（Settings <-> Studio 解耦契约）。
@immutable
class SettingsLocalMcpState {
  final SettingsLocalMcpStatus status;
  final int? boundPort;
  final int totalRequests;
  final String? lastToolCallName;
  final String? errorMessage;

  const SettingsLocalMcpState({
    this.status = SettingsLocalMcpStatus.stopped,
    this.boundPort,
    this.totalRequests = 0,
    this.lastToolCallName,
    this.errorMessage,
  });
}

/// 设置域访问全域云同步控制器的最小抽象契约。
abstract interface class SettingsCloudSyncHost {
  bool get isSyncing;
  bool get isTesting;
  bool get isCleaningUp;
  int get lastWorkerProtocolVersion;
  String? get syncStage;
  DateTime? get lastSyncAt;
  CloudSyncResult? get lastSyncResult;
  int get dailyRequestsUsed;
  int get pendingConflictCount;
  bool get isAutoPausedByFailures;
  String? get lastSyncError;
  CloudSyncWorkerVersionCheck get workerVersionCheck;
  int get remoteConfigApplyEpoch;
  List<CloudSyncHistoryRecord> get history;

  Future<List<CloudSyncHistoryRecord>> loadHistory();
  Future<void> saveConfig(CloudSyncConfig config);
  Future<CloudSyncHealth> testConnection([CloudSyncConfig? overrideConfig]);
  Future<int> runGarbageCollection([CloudSyncConfig? overrideConfig]);
  Future<CloudSyncPlan> previewSync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  });
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  });
  ({String? scriptName, String? subdomain}) inferWorkerFromEndpoint(
    String endpoint,
  );
  String generateWorkerSyncToken();
  Future<CloudflareDeployProfile> loadDeployProfile();
  Future<void> saveDeployProfile(CloudflareDeployProfile profile);
  Future<void> clearSavedDeployToken();
  Future<List<CloudflareAccountInfo>> fetchCloudflareAccounts(String apiToken);
  Future<CloudflareAccountOverview> inspectCloudflareAccount({
    required String apiToken,
    required String accountId,
  });
  Future<CloudflareWorkerDeployResult> upgradeCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    CloudSyncConfig? currentSyncConfig,
    bool allowDowngrade = false,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  });
  Future<CloudflareWorkerDeployResult> bootstrapCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    required String databaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    String namespace = 'default',
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  });
}

/// 设置域 (`lib/ui/features/settings/`) 与主工作台宿主 (`StudioViewModel`) 之间的共享契约。
///
/// 保持 `settings` 与 `studio` 零跨特性互相导入，仅通过 `lib/ui/shared/contracts/` 单向交互。
abstract interface class SettingsStudioHost implements Listenable {
  // ------------------------- 全局配置 / 布局 / 窗口 -------------------------
  AppConfig get config;
  bool get isLeftSidebarCollapsed;

  Future<void> updateConfig(AppConfig newConfig);
  Future<void> closeWindow();
  Future<void> persistLlmProviders(
    List<LlmProviderConfig> providers,
    String activeProviderId,
  );
  Future<bool> persistWorkspaceActiveProject(
    String projectName, {
    required String expectedWorkspaceDirectory,
  });

  // ------------------------- 词库向量索引 -------------------------
  Future<PromptLibraryVectorStats> getLibraryVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  });
  Future<PromptLibraryVectorSyncResult> syncLibraryVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    bool forceRebuild = false,
    void Function(int completed, int total)? onProgress,
  });

  // ------------------------- 全域云同步 -------------------------
  Listenable get cloudSyncNotifier;
  SettingsCloudSyncHost get settingsCloudSync;

  // ------------------------- 账单统计 -------------------------
  BillSummary buildBillSummary(BillPeriod period);
  BillImageSummary buildImageBillSummary(BillPeriod period);

  // ------------------------- 技能 / 自定义工具 / 本地文件 -------------------------
  List<Skill> get availableSkills;
  List<AgentTool> get availableTools;
  List<String> get skillCategories;

  bool isBuiltinSkillOverridden(String skillId);
  Future<void> resetBuiltinSkill(String skillId);
  Future<Skill> importSkillPackage(SkillPackage package, Skill edited);
  Future<void> saveCustomSkill(
    Skill skill, {
    String? originalId,
    bool requireNew = false,
  });
  Future<void> deleteCustomSkill(String skillId);
  Future<int> deleteCustomSkills(Iterable<String> skillIds);
  Future<int> updateSkillsCategory(Iterable<String> skillIds, String category);
  Future<List<SkillPackage>> readSkillImportFileAll(
    String path, {
    String? filename,
  });
  Future<List<SkillPackage>> readSkillImportBytesAll(
    Uint8List bytes,
    String filename,
  );
  Future<List<SkillPackage>> readSkillImportDirectoryAll(String path);
  Future<List<SkillPackage>> readSkillImportPathAll(String path);
  Future<Uint8List> readSkillResource(Skill skill, String path);
  Future<Uint8List> exportSkillPackage(Skill skill);
  Future<void> saveCustomTool(CustomAgentTool tool);
  Future<void> deleteCustomTool(String toolName);
  Future<PickedFilePayload?> pickLocalFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  });
  Future<String?> pickLocalDirectory({String? dialogTitle});
  Future<String?> saveLocalFileBytes({
    required String fileName,
    required Uint8List bytes,
    List<String>? allowedExtensions,
    String? dialogTitle,
  });

  // ------------------------- 外部 MCP 与本机 MCP Server -------------------------
  ValueListenable<int> get mcpStateNotifier;
  ValueListenable<int> get localMcpServerStateNotifier;
  int get discoveredMcpToolCount;
  bool get isLocalMcpServerRunning;
  List<AgentTool> get localMcpExposableTools;
  SettingsLocalMcpState get settingsLocalMcpServerState;

  SettingsMcpServerState settingsMcpServerState(String serverId);
  Future<void> saveMcpServerInput(
    SettingsMcpServerInput server, {
    String? originalId,
  });
  Future<int> importMcpServerInputs(List<SettingsMcpServerInput> incoming);
  Future<void> toggleMcpServer(String serverId, bool enabled);
  Future<void> deleteMcpServer(String serverId);
  Future<void> reconnectMcpServer(String serverId);
  Future<void> reconnectAllMcpServers();
  Future<void> setLocalMcpServerEnabled(bool enabled);
  Future<void> regenerateLocalMcpServerToken();
  Future<void> restartLocalMcpServer();
  Future<void> updateLocalMcpServerPatch({
    int? port,
    String? paidPolicyStorage,
    List<String>? enabledTools,
  });
}

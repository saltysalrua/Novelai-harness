import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';

/// 设置页访问全域云同步控制器的窄接口（隔离 `settings` 与 `studio` 特性边界）。
abstract interface class SettingsCloudSyncHost {
  int get remoteConfigApplyEpoch;
  bool get isSyncing;
  bool get isTesting;
  bool get isCleaningUp;
  String? get syncStage;
  DateTime? get lastSyncAt;
  CloudSyncResult? get lastSyncResult;
  String? get lastSyncError;
  int get dailyRequestsUsed;
  int get lastWorkerProtocolVersion;
  int get pendingConflictCount;
  bool get isAutoPausedByFailures;

  Future<CloudSyncHealth> testConnection([CloudSyncConfig? overrideConfig]);
  Future<void> saveConfig(CloudSyncConfig config);
  Future<CloudSyncPlan> previewSync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  });
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  });
  Future<List<CloudSyncHistoryRecord>> loadHistory();
  Future<int> runGarbageCollection([CloudSyncConfig? overrideConfig]);
}

/// 设置模块访问工作台状态与领域操作的窄宿主接口。
///
/// 位于 `lib/ui/core/controllers/`，由 `StudioViewModel` 通过 `_StudioSettingsHost` 实现，
/// 彻底消除 `lib/ui/features/settings/` 对 `lib/ui/features/studio/` 的跨特性依赖。
abstract interface class SettingsHost {
  AppConfig get config;
  Future<void> updateConfig(AppConfig newConfig);
  Future<void> closeWindow();

  /// 工作台左侧导航栏当前是否折叠（用于设置页同构形变起始左缘对齐）。
  bool get isStudioLeftSidebarCollapsed;

  Future<PromptLibraryVectorStats> getLibraryVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  });

  Future<PromptLibraryVectorSyncResult> syncLibraryVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    void Function(int completed, int total)? onProgress,
  });

  SettingsCloudSyncHost get cloudSync;
  Listenable get cloudSyncNotifier;

  Future<void> persistLlmProviders(
    List<LlmProviderConfig> providers,
    String activeProviderId,
  );

  BillSummary buildBillSummary(BillPeriod period);
  BillImageSummary buildImageBillSummary(BillPeriod period);

  List<Skill> get availableSkills;
  List<AgentTool> get availableTools;
  bool isBuiltinSkillOverridden(String skillId);
  Future<void> resetBuiltinSkill(String skillId);
  Future<Skill> importSkillPackage(SkillPackage package, Skill edited);
  Future<void> saveCustomSkill(
    Skill skill, {
    String? originalId,
    bool requireNew = false,
  });
  Future<void> deleteCustomSkill(String skillId);

  Future<SkillPackage> readSkillImportFile(String path, {String? filename});
  Future<List<SkillPackage>> readSkillImportFileAll(
    String path, {
    String? filename,
  });
  Future<SkillPackage> readSkillImportBytes(Uint8List bytes, String filename);
  Future<List<SkillPackage>> readSkillImportBytesAll(
    Uint8List bytes,
    String filename,
  );
  Future<SkillPackage> readSkillImportDirectory(String path);
  Future<List<SkillPackage>> readSkillImportDirectoryAll(String path);
  Future<List<SkillPackage>> readSkillImportPathAll(String path);
  Future<Uint8List> readSkillResource(Skill skill, String path);
  Future<Uint8List> exportSkillPackage(Skill skill);
  Future<void> writeSkillExportFile(String path, Uint8List bytes);

  Future<void> saveCustomTool(CustomAgentTool tool);
  Future<void> deleteCustomTool(String toolName);

  Future<PickedFilePayload?> pickLocalFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  });
  Future<String?> pickLocalDirectory({String? dialogTitle});

  List<McpServerConfig> get mcpServers;
  McpServerRuntimeState mcpServerState(String serverId);
  List<McpToolDescriptor> get discoveredMcpTools;
  ValueListenable<int> get mcpStateNotifier;
  Future<void> saveMcpServer(McpServerConfig server, {String? originalId});
  Future<int> importMcpServers(List<McpServerConfig> incoming);
  Future<void> toggleMcpServer(String serverId, bool enabled);
  Future<void> deleteMcpServer(String serverId);
  Future<McpServerRuntimeState> reconnectMcpServer(String serverId);
  Future<void> reconnectAllMcpServers();
}

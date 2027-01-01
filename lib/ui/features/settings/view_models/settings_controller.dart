import 'dart:convert';
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/app_diagnostics_service.dart';
import 'package:novelai_harness/data/services/danbooru_vector_index_service.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';
import 'package:novelai_harness/data/services/local_file_picker_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart';
import 'package:novelai_harness/data/services/models_dev_catalog.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/preset_transfer_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_update_service.dart';
import 'package:novelai_harness/data/services/workspace/android_proot_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_project_service.dart';
import 'package:path/path.dart' as p;

/// 设置域独立领域控制器：收敛设置页及其子弹窗涉及的全部数据层服务调用，
/// 使 `lib/ui/features/settings/` 下的视图与组件保持纯声明式与回调驱动。
class SettingsController {
  SettingsController({
    DanbooruVectorIndexService? danbooruVectorIndexService,
    EmbeddingService? embeddingService,
    RerankService? rerankService,
    LlmModelFetcher? modelFetcher,
    ModelsDevCatalog? modelsDevCatalog,
    MediaStoreService? mediaStoreService,
    NovelAiService? novelAiService,
    TagDictionaryService? tagDictionaryService,
    TagDictionaryUpdateService? tagDictionaryUpdateService,
    LocalFilePickerService? filePickerService,
    AppDiagnosticsService? diagnosticsService,
    AndroidProotService? androidProotService,
  }) : _danbooruVectorIndexService =
           danbooruVectorIndexService ?? DanbooruVectorIndexService.instance,
       _embeddingService = embeddingService ?? EmbeddingService.instance,
       _rerankService = rerankService ?? RerankService.instance,
       _modelFetcher = modelFetcher ?? LlmModelFetcher(),
       _ownsModelFetcher = modelFetcher == null,
       _modelsDevCatalog = modelsDevCatalog ?? ModelsDevCatalog.instance,
       _mediaStoreService = mediaStoreService ?? MediaStoreService.instance,
       _novelAiService = novelAiService ?? NovelAiService(),
       _ownsNovelAiService = novelAiService == null,
       _tagDictionaryService =
           tagDictionaryService ?? TagDictionaryService.instance,
       _tagDictionaryUpdateService =
           tagDictionaryUpdateService ?? TagDictionaryUpdateService.instance,
       _filePickerService =
           filePickerService ?? LocalFilePickerService.instance,
       _diagnosticsService =
           diagnosticsService ?? AppDiagnosticsService.instance,
       _androidProotService =
           androidProotService ?? AndroidProotService.instance;

  final DanbooruVectorIndexService _danbooruVectorIndexService;
  final EmbeddingService _embeddingService;
  final RerankService _rerankService;
  final LlmModelFetcher _modelFetcher;
  final bool _ownsModelFetcher;
  final ModelsDevCatalog _modelsDevCatalog;
  final MediaStoreService _mediaStoreService;
  final NovelAiService _novelAiService;
  final bool _ownsNovelAiService;
  final TagDictionaryService _tagDictionaryService;
  final TagDictionaryUpdateService _tagDictionaryUpdateService;
  final LocalFilePickerService _filePickerService;
  final AppDiagnosticsService _diagnosticsService;
  final AndroidProotService _androidProotService;

  // ---------------------------------------------------------------------------
  // Danbooru 向量底包
  // ---------------------------------------------------------------------------

  Future<DanbooruVectorIndexInfo?> getInstalledDanbooruVectorInfo() =>
      _danbooruVectorIndexService.getInstalledInfo();

  Future<DanbooruVectorIndexInfo> installDanbooruVectorFromLocalFile(
    String filePath,
  ) => _danbooruVectorIndexService.installFromLocalFile(filePath);

  Future<void> deleteInstalledDanbooruVectorIndex() =>
      _danbooruVectorIndexService.deleteInstalledIndex();

  Future<List<DanbooruVectorPackOption>> fetchAvailableDanbooruVectorPacks() =>
      _danbooruVectorIndexService.fetchAvailablePacks();

  Future<DanbooruVectorIndexInfo> installDanbooruVectorFromUrl(
    String url, {
    String? expectedSha256,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) => _danbooruVectorIndexService.installFromUrl(
    url,
    expectedSha256: expectedSha256,
    onProgress: onProgress,
  );

  // ---------------------------------------------------------------------------
  // 语义检索连通性测试 (Embedding / Rerank)
  // ---------------------------------------------------------------------------

  Future<int> testEmbeddingConnection(SemanticSearchConfig config) =>
      _embeddingService.testConnection(config);

  Future<double> testRerankConnection(SemanticSearchConfig config) =>
      _rerankService.testConnection(config);

  // ---------------------------------------------------------------------------
  // 远程 LLM 模型拉取与 models.dev 目录
  // ---------------------------------------------------------------------------

  Future<RemoteModelFetchResult> fetchRemoteModels({
    required String baseUrl,
    required LlmProtocol protocol,
    required String apiKey,
    List<LlmModelConfig> existingModels = const [],
    LlmCacheConfig defaultCacheConfig = const LlmCacheConfig(),
  }) => _modelFetcher.fetchRemoteModels(
    baseUrl: baseUrl,
    protocol: protocol,
    apiKey: apiKey,
    existingModels: existingModels,
    defaultCacheConfig: defaultCacheConfig,
  );

  bool get isModelsDevCatalogLoaded => _modelsDevCatalog.isLoaded;

  Future<bool> ensureModelsDevCatalogLoaded() =>
      _modelsDevCatalog.ensureLoaded();

  // ---------------------------------------------------------------------------
  // Android MediaStore / SAF 导出目录
  // ---------------------------------------------------------------------------

  bool get isMediaStoreSupported => _mediaStoreService.isSupported;

  Future<SafDirectoryInfo?> verifyExportDirectory(String uri) =>
      _mediaStoreService.verifyExportDirectory(uri);

  Future<SafDirectoryInfo?> pickExportDirectory() =>
      _mediaStoreService.pickExportDirectory();

  // ---------------------------------------------------------------------------
  // 离线 Danbooru 标签词典与热更新
  // ---------------------------------------------------------------------------

  int get tagDictionaryCount => _tagDictionaryService.count;

  Future<TagDictMeta?> loadTagDictionaryMeta() =>
      _tagDictionaryUpdateService.loadMeta();

  Future<TagDictUpdateResult> updateTagDictionaryNow({
    void Function(String stage)? onStatus,
  }) => _tagDictionaryUpdateService.updateNow(onStatus: onStatus);

  // ---------------------------------------------------------------------------
  // NovelAI 账号点数与体力查询
  // ---------------------------------------------------------------------------

  Future<NaiAccountInfo> fetchNovelAiAccountInfo(String apiKey) =>
      _novelAiService.fetchAccountInfo(apiKey: apiKey);

  // ---------------------------------------------------------------------------
  // Agent 预设 JSON 导入/导出
  // ---------------------------------------------------------------------------

  List<AgentPreset> decodePresets(
    String source, {
    required Iterable<AgentPreset> existing,
    required Iterable<String> availableToolNames,
  }) => PresetTransferService.decode(
    source,
    existing: existing,
    availableToolNames: availableToolNames,
  );

  String encodePreset(AgentPreset preset) =>
      PresetTransferService.encode(preset);

  // ---------------------------------------------------------------------------
  // 本地文件选择与读写网关
  // ---------------------------------------------------------------------------

  Future<PickedFilePayload?> pickLocalFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  }) => _filePickerService.pickFile(
    type: type,
    allowedExtensions: allowedExtensions,
    loadBytes: loadBytes,
  );

  Future<String?> pickLocalDirectory({String? dialogTitle}) =>
      _filePickerService.pickDirectory(dialogTitle: dialogTitle);

  Future<String?> saveLocalFileBytes({
    required String fileName,
    required Uint8List bytes,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) => _filePickerService.saveFileBytes(
    fileName: fileName,
    bytes: bytes,
    allowedExtensions: allowedExtensions,
    dialogTitle: dialogTitle,
  );

  Future<String?> readLocalFileString(String path) =>
      _filePickerService.readFileString(path);

  // ---------------------------------------------------------------------------
  // 脱敏诊断快照与日志导出
  // ---------------------------------------------------------------------------

  Future<AppDiagnosticsSnapshot> loadDiagnosticsSnapshot({
    String configuredImageDir = '',
    String configuredWorkspaceDir = '',
    AndroidLinuxDistro androidLinuxDistro = AndroidLinuxDistro.ubuntu,
    DiagnosticProxySummary? proxySummary,
  }) => _diagnosticsService.captureSnapshot(
    configuredImageDir: configuredImageDir,
    configuredWorkspaceDir: configuredWorkspaceDir,
    androidLinuxDistro: androidLinuxDistro,
    proxySummary: proxySummary,
  );

  String formatDiagnosticsText({
    required Map<String, String> runtimeMetadata,
    required AppDiagnosticsSnapshot? snapshot,
    List<DiagnosticLogEntry>? logs,
  }) => _diagnosticsService.formatPlainText(
    runtimeMetadata: runtimeMetadata,
    snapshot: snapshot,
    logs: logs ?? DiagnosticLogger.entries,
  );

  String formatDiagnosticsJson({
    required Map<String, String> runtimeMetadata,
    required AppDiagnosticsSnapshot? snapshot,
    List<DiagnosticLogEntry>? logs,
  }) => _diagnosticsService.formatJson(
    runtimeMetadata: runtimeMetadata,
    snapshot: snapshot,
    logs: logs ?? DiagnosticLogger.entries,
  );

  Future<String?> exportDiagnosticsFile({
    required DiagnosticExportFormat format,
    required Map<String, String> runtimeMetadata,
    required AppDiagnosticsSnapshot? snapshot,
    List<DiagnosticLogEntry>? logs,
    String? dialogTitle,
  }) {
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final ext = format == DiagnosticExportFormat.json ? 'json' : 'txt';
    final content = format == DiagnosticExportFormat.json
        ? formatDiagnosticsJson(
            runtimeMetadata: runtimeMetadata,
            snapshot: snapshot,
            logs: logs,
          )
        : formatDiagnosticsText(
            runtimeMetadata: runtimeMetadata,
            snapshot: snapshot,
            logs: logs,
          );
    return saveLocalFileBytes(
      fileName: 'salttoast-diagnostics-$timestamp.$ext',
      bytes: Uint8List.fromList(utf8.encode(content)),
      allowedExtensions: [ext],
      dialogTitle: dialogTitle,
    );
  }

  // ---------------------------------------------------------------------------
  // 编程工作区与安卓 PRoot 微型 Linux
  // ---------------------------------------------------------------------------

  Future<String> resolveDefaultWorkspaceDirectory() async {
    final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot(
      createIfMissing: false,
    );
    return dir.path;
  }

  Future<String> resolveWorkspaceBaseDirectory(
    String configuredDirectory, {
    bool createIfMissing = true,
  }) => WorkspacePathGuard.resolveWorkspaceRoot(
    configuredDirectory: configuredDirectory,
    createIfMissing: createIfMissing,
  );

  bool isValidWorkspaceProjectName(String raw) =>
      WorkspaceProjectService.isValidProjectName(raw);

  Future<List<WorkspaceProjectInfo>> listWorkspaceProjects({
    required String workspaceDirectory,
    required String activeProject,
    bool createIfMissing = false,
  }) => WorkspaceProjectService.instance.listProjects(
    workspaceDirectory: workspaceDirectory,
    activeProject: activeProject,
    createIfMissing: createIfMissing,
  );

  Future<String> createWorkspaceProject({
    required String workspaceDirectory,
    required String name,
  }) => WorkspaceProjectService.instance.createProject(
    workspaceDirectory: workspaceDirectory,
    name: name,
  );

  Future<void> deleteWorkspaceProject({
    required String workspaceDirectory,
    required String name,
  }) => WorkspaceProjectService.instance.deleteProject(
    workspaceDirectory: workspaceDirectory,
    name: name,
  );

  Future<WorkspaceCleanupResult> clearWorkspaceProject({
    required String workspaceDirectory,
    required String name,
  }) => WorkspaceProjectService.instance.clearProjectContents(
    workspaceDirectory: workspaceDirectory,
    name: name,
  );

  Future<WorkspaceCleanupResult> cleanWorkspaceProjectTemp({
    required String workspaceDirectory,
    required String name,
  }) => WorkspaceProjectService.instance.cleanTempJunk(
    workspaceDirectory: workspaceDirectory,
    name: name,
  );

  Future<bool> workspaceProjectDirExists({
    required String workspaceDirectory,
    required String projectName,
    String relativeDir = '.',
  }) => WorkspaceProjectService.instance.projectDirExists(
    workspaceDirectory: workspaceDirectory,
    projectName: projectName,
    relativeDir: relativeDir,
  );

  Future<List<WorkspaceEntryInfo>> listWorkspaceProjectEntries({
    required String workspaceDirectory,
    required String projectName,
    String relativeDir = '.',
  }) => WorkspaceProjectService.instance.listProjectEntries(
    workspaceDirectory: workspaceDirectory,
    projectName: projectName,
    relativeDir: relativeDir,
  );

  Future<void> deleteWorkspaceProjectEntry({
    required String workspaceDirectory,
    required String projectName,
    required String relativePath,
  }) => WorkspaceProjectService.instance.deleteProjectEntry(
    workspaceDirectory: workspaceDirectory,
    projectName: projectName,
    relativePath: relativePath,
  );

  /// 打开工作区项目内的文件：视频调内置原生播放器（Android）或系统播放器（桌面），其他文件由系统应用打开。
  Future<bool> openWorkspaceProjectFile({
    required String workspaceDirectory,
    required String projectName,
    required String relativePath,
  }) async {
    final filePath = await WorkspaceProjectService.instance
        .resolveProjectFilePath(
          workspaceDirectory: workspaceDirectory,
          projectName: projectName,
          relativePath: relativePath,
        );
    if (filePath == null || filePath.isEmpty) return false;
    if (_mediaStoreService.isSupported) {
      if (WorkspaceMediaService.isVideoPath(filePath)) {
        return _mediaStoreService.openVideoPlayer(
          filePath,
          title: p.basename(filePath),
        );
      }
      return _mediaStoreService.openFileExternal(filePath);
    }
    return _filePickerService.openLocalFileInSystemApp(filePath);
  }

  /// 导出工作区项目内的单个文件（保留真实扩展名与 MIME：Android 写入媒体库/Downloads，桌面端另存为）。
  Future<String?> exportWorkspaceProjectFile({
    required String workspaceDirectory,
    required String projectName,
    required String relativePath,
  }) async {
    final filePath = await WorkspaceProjectService.instance
        .resolveProjectFilePath(
          workspaceDirectory: workspaceDirectory,
          projectName: projectName,
          relativePath: relativePath,
        );
    if (filePath == null || filePath.isEmpty) return null;
    final fileName = p.basename(filePath);
    if (_mediaStoreService.isSupported) {
      return _mediaStoreService.saveMediaFile(
        sourcePath: filePath,
        fileName: fileName,
        subDir: 'NovelAI',
      );
    }
    final bytes = await _filePickerService.readFileBytes(filePath);
    if (bytes == null || bytes.isEmpty) return null;
    final ext = p.extension(fileName).replaceFirst('.', '');
    return _filePickerService.saveFileBytes(
      fileName: fileName,
      bytes: bytes,
      allowedExtensions: ext.isNotEmpty ? [ext] : null,
    );
  }

  Future<bool> openDirectoryInExplorer(String directoryPath) =>
      WorkspaceProjectService.instance.openDirectoryInSystemExplorer(
        directoryPath,
      );

  bool isAndroidLinuxBusy(AndroidLinuxDistro distro) =>
      _androidProotService.isDistroBusy(distro);

  Future<AndroidLinuxStatus> getAndroidLinuxStatus(AndroidLinuxDistro distro) =>
      _androidProotService.getStatus(distro);

  Future<AndroidLinuxStatus> setupAndroidLinuxRootfs(
    AndroidLinuxDistro distro,
  ) => _androidProotService.setupRootfs(distro);

  Future<AndroidLinuxStatus> resetAndroidLinuxRootfs(
    AndroidLinuxDistro distro,
  ) => _androidProotService.resetRootfs(distro);

  void dispose() {
    if (_ownsModelFetcher) {
      _modelFetcher.close();
    }
    if (_ownsNovelAiService) {
      _novelAiService.close();
    }
  }
}

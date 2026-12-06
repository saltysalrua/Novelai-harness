import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../../../core/harness/tools/prompt_library_tools.dart'
    show downscalePreviewBytes;
import '../../../../../data/models/novelai_models.dart';
import '../../../../../data/models/prompt_library_models.dart';
import '../../../../../data/models/prompt_library_sync_models.dart';
import '../../../../../data/services/config_service.dart';
import '../../../../../data/services/image_metadata_service.dart';
import '../../../../../data/services/prompt_library_service.dart';
import '../../../../../data/services/prompt_library_sync_service.dart';
import '../../../../../data/services/prompt_library_vector_service.dart';
import '../../../../../data/services/tag_dictionary_service.dart';
import '../../../../../l10n/app_localizations.dart';
import '../sync/sync_change_bus.dart';

/// 词库领域控制器的宿主最小接口：仅暴露必要的共享底座与工作台写入口，
/// 避免控制器耦合 StudioViewModel 全貌。
abstract interface class PromptLibraryHost {
  AppConfig get config;
  NaiGenerationParams get params;
  AppLocalizations get l10n;
  NaiGeneratedImage? get selectedImage;
  Uint8List? get livePreviewBytes;

  Uint8List? getImageBytes(NaiGeneratedImage image);
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image);
  void updateParams(NaiGenerationParams newParams);
  void setCharacterPrompts(List<NaiCharacterPrompt> characters);
  void mountPreciseReferences(
    List<NaiPreciseReference> refs, {
    bool replace = false,
    bool switchToTab = false,
  });
  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  });
  Future<void> updateConfig(AppConfig newConfig);
}

/// 词组合预设库领域控制器 (Prompt Combo Library)：
/// 独立持有词库条目、待整理区 Inbox、排序模式与云同步调度状态，
/// 作为独立 [ChangeNotifier] 仅触发词库相关 UI 局部刷新，不触发全工作台重建。
class PromptLibraryController extends ChangeNotifier {
  PromptLibraryController({
    required this._host,
    required this._configService,
    required this._libraryService,
    required this._syncService,
    this._syncChangeBus,
    this.delegateAutoSyncToHost = false,
  });

  final PromptLibraryHost _host;
  final ConfigService _configService;
  final PromptLibraryService _libraryService;
  final PromptLibrarySyncService _syncService;
  final SyncChangeBus? _syncChangeBus;
  final bool delegateAutoSyncToHost;

  List<PromptComboEntry> _entries = const [];
  PromptLibrarySortMode _sortMode = PromptLibrarySortMode.newest;
  List<PromptInboxItem> _inboxItems = const [];

  bool _isSyncing = false;
  String? _syncStage;
  DateTime? _lastSyncAt;
  PromptLibrarySyncResult? _lastSyncResult;
  String? _lastSyncError;
  Timer? _autoSyncDebounceTimer;
  Timer? _autoSyncPeriodicTimer;
  Timer? _vectorSyncDebounceTimer;
  bool _pendingAutoSync = false;
  int _autoSyncSuppressionCount = 0;
  Duration _autoSyncDebounceDelay = const Duration(seconds: 5);
  bool _alive = true;

  bool get isAutoSyncSuppressed => _autoSyncSuppressionCount > 0;

  /// 外部批量作业（如后台待整理区整理）开始前暂停自动云同步，结束后合并触发一次。
  void beginAutoSyncSuppression() {
    _autoSyncSuppressionCount++;
  }

  /// 外部批量作业结束后解除自动云同步抑制，若有挂起变更则立刻派发。
  void endAutoSyncSuppression() {
    if (_autoSyncSuppressionCount > 0) {
      _autoSyncSuppressionCount--;
    }
    if (_autoSyncSuppressionCount == 0) {
      flushDeferredAutoSyncAfterOrganizer();
    }
  }

  void _broadcast() {
    if (!_alive) return;
    super.notifyListeners();
  }

  /// 供外部子控制器（如后台整理器）通知词库视图同步刷新状态。
  void notifyExternalChange() => _broadcast();

  /// 当前词组合条目列表 (返回已冻结快照，避免每次读取分配新列表)
  List<PromptComboEntry> get entries => _entries;

  /// 当前词库待整理区条目列表 (返回已冻结快照)
  List<PromptInboxItem> get inboxItems => _inboxItems;

  /// 当前词库画廊排序模式
  PromptLibrarySortMode get sortMode => _sortMode;

  /// 云同步状态与配置
  bool get isSyncing => _isSyncing;
  String? get syncStage => _syncStage;
  DateTime? get lastSyncAt => _lastSyncAt;
  PromptLibrarySyncResult? get lastSyncResult => _lastSyncResult;
  String? get lastSyncError => _lastSyncError;
  bool get isAutoSyncEnabled => _host.config.promptSyncAutoEnabled;
  int get autoSyncIntervalMinutes =>
      syncConfig.normalizedAutoSyncIntervalMinutes;

  PromptLibrarySyncConfig get syncConfig {
    final cfg = _host.config;
    return PromptLibrarySyncConfig(
      endpoint: cfg.promptSyncEndpoint,
      token: cfg.promptSyncToken,
      namespace: cfg.promptSyncNamespace,
      autoSyncEnabled: cfg.promptSyncAutoEnabled,
      autoSyncIntervalMinutes: cfg.promptSyncAutoIntervalMinutes,
    );
  }

  void setAutoSyncDebounceDelay(Duration delay) {
    _autoSyncDebounceDelay = delay;
  }

  /// 切换词库排序模式并持久化
  Future<void> setSortMode(PromptLibrarySortMode mode) async {
    if (_sortMode == mode) return;
    _sortMode = mode;
    _broadcast();
    await _configService.savePromptLibrarySortMode(mode.id);
  }

  /// 加载词组合列表与待整理区列表 (并行读取磁盘 JSON，避免启动串行等待)
  Future<void> load() async {
    try {
      final results = await Future.wait<Object>([
        _libraryService.loadEntries(),
        _libraryService.loadInboxItems(),
        _libraryService.loadSyncState(),
        _configService.loadPromptLibrarySortMode(),
      ]);
      if (!_alive) return;
      final entries = results[0] as List<PromptComboEntry>;
      final inboxItems = results[1] as List<PromptInboxItem>;
      final syncState = results[2] as PromptLibrarySyncState;
      final savedSortId = results[3] as String;
      _entries = List.unmodifiable(entries);
      _inboxItems = List.unmodifiable(inboxItems);
      _lastSyncAt = syncState.lastSyncAt;
      _sortMode = PromptLibrarySortMode.fromId(savedSortId);
      _broadcast();
      scheduleVectorSync();
    } catch (_) {}
  }

  Future<List<PromptComboEntry>> _reloadEntries() async {
    final entries = await _libraryService.loadEntries();
    if (!_alive) return _entries;
    _entries = List.unmodifiable(entries);
    // 词组合会注入标签自动补全建议，清掉查询缓存避免陈旧条目残留
    TagDictionaryService.instance.clearQueryCache();
    _broadcast();
    scheduleVectorSync();
    return _entries;
  }

  Future<List<PromptInboxItem>> _reloadInbox() async {
    final items = await _libraryService.loadInboxItems();
    if (!_alive) return _inboxItems;
    _inboxItems = List.unmodifiable(items);
    _broadcast();
    return _inboxItems;
  }

  /// 全域云同步完成后，从磁盘重新加载正式词库与待整理区（不再次触发自动同步）
  Future<void> reloadFromDisk() async {
    await _reloadEntries();
    await _reloadInbox();
  }

  /// 添加新词组合条目
  Future<PromptComboEntry> addEntry(PromptComboEntry entry) async {
    final created = await _libraryService.addEntry(entry);
    await _reloadEntries();
    scheduleAutoSync();
    return created;
  }

  /// 更新词组合条目
  Future<void> updateEntry(PromptComboEntry entry) async {
    await _libraryService.updateEntry(entry);
    await _reloadEntries();
    scheduleAutoSync();
  }

  /// 删除词组合条目
  Future<void> deleteEntry(String id) async {
    await _libraryService.deleteEntry(id);
    await _reloadEntries();
    scheduleAutoSync();
  }

  /// 批量将多个词条收录到指定系列（传空字符串可移出系列）
  Future<int> assignEntriesToSeries(
    Iterable<String> entryIds,
    String seriesName,
  ) async {
    final changed = await _libraryService.assignEntriesToSeries(
      entryIds,
      seriesName,
    );
    if (changed > 0) {
      await _reloadEntries();
      scheduleAutoSync();
    }
    return changed;
  }

  /// 重命名或解散指定系列（[newSeriesName] 为空时仅移出系列，不删除词条）
  Future<int> renameSeries(String oldSeriesName, String newSeriesName) async {
    final changed = await _libraryService.renameSeries(
      oldSeriesName,
      newSeriesName,
    );
    if (changed > 0) {
      await _reloadEntries();
      scheduleAutoSync();
    }
    return changed;
  }

  // ------------------------- 待整理区 (Inbox) -------------------------

  /// 将画板/历史图片及其提示词（含主提示词与角色提示词，不含固定词缀）保存到词库待整理区
  Future<PromptInboxItem?> saveImageToInbox(NaiGeneratedImage image) async {
    final bytes = await _host.ensureImageLoaded(image) ?? image.bytes;
    if (!_alive) return null;
    String? savedImagePath;
    if (bytes.isNotEmpty) {
      final scaled = await downscalePreviewBytes(bytes);
      if (!_alive) return null;
      savedImagePath = await _libraryService.savePreviewImageBytes(
        scaled,
        extension: 'png',
        prefix: 'inbox',
      );
      if (!_alive) return null;
    }

    var baseParams = image.params;
    // 外部导入图若仅有占位 prompt，尝试从原图 PNG 元数据中提取主提示词与角色提示词
    if (image.isImportedReference &&
        bytes.isNotEmpty &&
        (baseParams.prompt.trim().isEmpty ||
            baseParams.prompt.trim() == '导入参考图' ||
            baseParams.prompt.trim() == '参考图')) {
      try {
        final parsed = await ImageMetadataService.parseMetadataAsync(bytes);
        if (!_alive) return null;
        if (parsed != null && parsed.hasData) {
          final parsedChars = <NaiCharacterPrompt>[];
          for (var i = 0; i < parsed.characterPrompts.length; i++) {
            final pText = parsed.characterPrompts[i].trim();
            if (pText.isEmpty) continue;
            final ucText = i < parsed.characterNegativePrompts.length
                ? parsed.characterNegativePrompts[i].trim()
                : '';
            parsedChars.add(
              NaiCharacterPrompt(
                id: 'inbox_char_${i + 1}',
                name: _host.l10n.vmCharacterDefaultName(i + 1),
                prompt: pText,
                negativePrompt: ucText,
              ),
            );
          }
          baseParams = baseParams.copyWith(
            prompt: parsed.prompt.trim(),
            negativePrompt: parsed.negativePrompt.trim(),
            characterPrompts: parsedChars,
          );
        }
      } catch (_) {}
    }

    // 显式排除固定词缀：PromptInboxItem.fromGenerationParams 只取 params.prompt / negativePrompt / enabledCharacterPrompts
    final item = PromptInboxItem.fromGenerationParams(
      baseParams,
      imagePath: savedImagePath,
    );
    if (!item.hasContent) return null;

    final created = await _libraryService.addInboxItem(item);
    await _reloadInbox();
    scheduleAutoSync();
    return created;
  }

  /// 更新待整理区条目（用于详情弹窗内手动编辑主/角色提示词）
  Future<void> updateInboxItem(PromptInboxItem item) async {
    await _libraryService.updateInboxItem(item);
    await _reloadInbox();
    scheduleAutoSync();
  }

  /// 删除单条待整理区条目
  Future<void> deleteInboxItem(String id) async {
    await deleteInboxItems([id]);
  }

  /// 批量删除待整理区条目
  Future<int> deleteInboxItems(Iterable<String> ids) async {
    final removed = await _libraryService.deleteInboxItems(ids);
    if (removed > 0) {
      await _reloadInbox();
      scheduleAutoSync();
    }
    return removed;
  }

  /// 清空待整理区
  Future<void> clearInbox() async {
    await _libraryService.clearInboxItems();
    await _reloadInbox();
    scheduleAutoSync();
  }

  // ------------------------- 预览图与参考快照 -------------------------

  /// 保存本地预览/参考图片并返回路径
  Future<String?> savePreviewFromBytes(
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'preview',
  }) {
    return _libraryService.savePreviewImageBytes(
      bytes,
      extension: extension,
      prefix: prefix,
    );
  }

  /// 从本地路径复制预览图片并返回持久化路径
  Future<String?> savePreviewFromPath(String path) {
    return _libraryService.copyPreviewImageFromPath(path);
  }

  /// 获取当前画板图片字节用于预览图 (若存在)
  Uint8List? getCurrentCanvasImageBytes() {
    final img = _host.selectedImage;
    if (img != null) {
      final b = _host.getImageBytes(img);
      if (b != null && b.isNotEmpty) return b;
    }
    return _host.livePreviewBytes;
  }

  static String _appendCommaSeparated(String base, String addition) {
    final trimmedAdd = addition.trim();
    if (trimmedAdd.isEmpty) return base;
    final trimmedBase = base.trim();
    if (trimmedBase.isEmpty) return trimmedAdd;
    return trimmedBase.endsWith(',') || trimmedBase.endsWith('，')
        ? '$trimmedBase $trimmedAdd'
        : '$trimmedBase, $trimmedAdd';
  }

  /// 将词组合应用到工作台
  void applyCombo(
    PromptComboEntry combo, {
    bool replace = false,
    bool asCharacter = false,
    bool asStyle = false,
  }) {
    final params = _host.params;

    // 1. 若选择作为独立多角色添加 (仅角色分类有效)
    if (asCharacter && combo.isCharacter) {
      final currentList = List<NaiCharacterPrompt>.from(
        params.characterPrompts,
      );
      currentList.add(
        NaiCharacterPrompt.create(
          name: combo.title.trim().isNotEmpty
              ? combo.title.trim()
              : _host.l10n.vmNewCharacterName,
          prompt: combo.prompt.trim(),
          negativePrompt: combo.negativePrompt.trim(),
        ),
      );
      _host.setCharacterPrompts(currentList);
      return;
    }

    // 2. 若选择作为画风应用到固定词缀与负面词 (仅风格分类有效)
    if (asStyle && combo.isStyle) {
      final incomingPrefix = combo.effectiveStylePrefix;
      final incomingSuffix = combo.suffixPrompt.trim();
      final incomingNegative = combo.negativePrompt.trim();

      var nextPrefix = params.prefixPrompt ?? '';
      var nextSuffix = params.suffixPrompt ?? '';
      var nextApplyFixed = params.applyFixedPrompts;
      var nextNegative = params.negativePrompt;

      if (incomingPrefix.isNotEmpty || incomingSuffix.isNotEmpty) {
        if (replace) {
          nextPrefix = incomingPrefix;
          nextSuffix = incomingSuffix;
        } else {
          if (incomingPrefix.isNotEmpty) {
            nextPrefix = _appendCommaSeparated(nextPrefix, incomingPrefix);
          }
          if (incomingSuffix.isNotEmpty) {
            nextSuffix = _appendCommaSeparated(nextSuffix, incomingSuffix);
          }
        }
        nextApplyFixed = true;
      }

      if (incomingNegative.isNotEmpty) {
        nextNegative = replace
            ? incomingNegative
            : _appendCommaSeparated(nextNegative, incomingNegative);
      }

      _host.updateParams(
        params.copyWith(
          prefixPrompt: nextPrefix,
          suffixPrompt: nextSuffix,
          applyFixedPrompts: nextApplyFixed,
          negativePrompt: nextNegative,
        ),
      );
      return;
    }

    var nextPrompt = params.prompt;
    var nextNegativePrompt = params.negativePrompt;

    // 3. 正向提示词应用 (风格条目未填写主提示词时合并前后缀)
    final incomingPrompt = combo.prompt.trim().isNotEmpty
        ? combo.prompt.trim()
        : (combo.isStyle
              ? [
                  combo.prefixPrompt.trim(),
                  combo.suffixPrompt.trim(),
                ].where((s) => s.isNotEmpty).join(', ')
              : '');
    if (incomingPrompt.isNotEmpty) {
      nextPrompt = replace
          ? incomingPrompt
          : _appendCommaSeparated(nextPrompt, incomingPrompt);
    }

    // 4. 负面提示词应用 (角色或风格分类且负面词不为空时生效)
    if (combo.supportsNegative && combo.negativePrompt.trim().isNotEmpty) {
      final incomingUc = combo.negativePrompt.trim();
      nextNegativePrompt = replace
          ? incomingUc
          : _appendCommaSeparated(nextNegativePrompt, incomingUc);
    }

    // 5. 多角色提示词应用 (同时带主提示词与角色提示词的条目一并写入角色卡)
    List<NaiCharacterPrompt>? nextCharacters;
    if (combo.characterPrompts.isNotEmpty) {
      final incomingChars = combo.characterPrompts
          .map(
            (c) => NaiCharacterPrompt.create(
              name: c.name.trim().isNotEmpty
                  ? c.name.trim()
                  : _host.l10n.vmNewCharacterName,
              prompt: c.prompt.trim(),
              negativePrompt: c.negativePrompt.trim(),
            ),
          )
          .toList(growable: false);
      nextCharacters = replace
          ? incomingChars
          : [...params.characterPrompts, ...incomingChars];
    }

    _host.updateParams(
      params.copyWith(
        prompt: nextPrompt,
        negativePrompt: nextNegativePrompt,
        characterPrompts: nextCharacters,
      ),
    );
  }

  /// 将当前工作台挂载的精准参考图落盘为词库托管条目列表
  Future<List<PromptLibraryPreciseRef>> snapshotWorkspacePreciseReferences() async {
    final result = <PromptLibraryPreciseRef>[];
    var seq = 0;
    for (final ref in _host.params.preciseReferences) {
      if (ref.imageBytes.isEmpty) continue;
      final savedPath = await _libraryService.savePreviewImageBytes(
        ref.imageBytes,
        extension: _detectRefImageExt(ref.imageBytes, ref.fileName),
        prefix: 'ref',
      );
      if (!_alive) return result;
      if (savedPath == null || savedPath.isEmpty) continue;
      result.add(
        PromptLibraryPreciseRef(
          id: 'lib_pref_${DateTime.now().microsecondsSinceEpoch}_${++seq}',
          imagePath: savedPath,
          fileName: ref.fileName,
          type: ref.type,
          preferSameOutfit: ref.preferSameOutfit,
          strength: ref.strength,
          fidelity: ref.fidelity,
          informationExtracted: ref.informationExtracted,
          enabled: ref.enabled,
        ),
      );
    }
    return result;
  }

  /// 将当前工作台挂载的 Vibe Transfer 落盘为词库托管条目列表（完整保留编码缓存）
  Future<List<PromptLibraryVibeRef>> snapshotWorkspaceVibeReferences() async {
    final result = <PromptLibraryVibeRef>[];
    var seq = 0;
    for (final vibe in _host.params.vibeReferences) {
      String? rawPath;
      if (vibe.rawImageBytes != null && vibe.rawImageBytes!.isNotEmpty) {
        rawPath = await _libraryService.savePreviewImageBytes(
          vibe.rawImageBytes!,
          extension: _detectRefImageExt(vibe.rawImageBytes!, vibe.displayName),
          prefix: 'vibe',
        );
        if (!_alive) return result;
      }
      String? thumbPath;
      if (vibe.thumbnailBytes != null &&
          vibe.thumbnailBytes!.isNotEmpty &&
          !identical(vibe.thumbnailBytes, vibe.rawImageBytes)) {
        thumbPath = await _libraryService.savePreviewImageBytes(
          vibe.thumbnailBytes!,
          extension: _detectRefImageExt(vibe.thumbnailBytes!, null),
          prefix: 'vthumb',
        );
        if (!_alive) return result;
      }
      if ((rawPath == null || rawPath.isEmpty) &&
          vibe.encodingsByModel.isEmpty) {
        continue;
      }
      result.add(
        PromptLibraryVibeRef(
          id: 'lib_vibe_${DateTime.now().microsecondsSinceEpoch}_${++seq}',
          displayName: vibe.displayName,
          sourceType: vibe.sourceType,
          rawImagePath: rawPath,
          thumbnailPath: thumbPath,
          encodingsByModel: Map<String, String>.from(vibe.encodingsByModel),
          encodedInfoExtractedByModel: Map<String, double>.from(
            vibe.encodedInfoExtractedByModel,
          ),
          strength: vibe.strength,
          informationExtracted: vibe.informationExtracted,
          enabled: vibe.enabled,
        ),
      );
    }
    return result;
  }

  String _detectRefImageExt(Uint8List bytes, String? fileName) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (fileName != null) {
      final ext = p.extension(fileName).replaceAll('.', '').toLowerCase();
      if (ext == 'jpeg') return 'jpg';
      if (ext == 'png' || ext == 'jpg' || ext == 'webp') return ext;
    }
    return 'png';
  }

  /// 选择性将词库条目的提示词、精准参考图与 Vibe Transfer 应用到工作台
  Future<({bool appliedPrompt, int appliedPreciseCount, int appliedVibeCount})>
  applyComboSelective(
    PromptComboEntry combo, {
    bool applyPrompt = true,
    bool replacePrompt = false,
    bool asCharacter = false,
    bool asStyle = false,
    bool applyPreciseReferences = false,
    bool applyVibeReferences = false,
    bool replaceReferences = false,
    Set<String>? selectedPreciseRefIds,
    Set<String>? selectedVibeRefIds,
    bool switchToReferenceTab = false,
  }) async {
    var didApplyPrompt = false;
    if (applyPrompt && combo.hasPromptText) {
      applyCombo(
        combo,
        replace: replacePrompt,
        asCharacter: asCharacter,
        asStyle: asStyle,
      );
      didApplyPrompt = true;
    }

    var appliedPreciseCount = 0;
    if (applyPreciseReferences && combo.preciseReferences.isNotEmpty) {
      final mounted = <NaiPreciseReference>[];
      for (final ref in combo.preciseReferences) {
        if (selectedPreciseRefIds != null &&
            !selectedPreciseRefIds.contains(ref.id)) {
          continue;
        }
        final path = ref.imagePath.trim();
        if (path.isEmpty) continue;
        final file = File(path);
        if (!file.existsSync()) continue;
        try {
          final bytes = await file.readAsBytes();
          if (!_alive) {
            return (
              appliedPrompt: didApplyPrompt,
              appliedPreciseCount: appliedPreciseCount,
              appliedVibeCount: 0,
            );
          }
          if (bytes.isEmpty) continue;
          mounted.add(
            NaiPreciseReference(
              id: ref.id,
              imageBytes: bytes,
              fileName: ref.fileName ?? p.basename(path),
              type: ref.type,
              preferSameOutfit: ref.preferSameOutfit,
              strength: ref.strength,
              fidelity: ref.fidelity,
              informationExtracted: ref.informationExtracted,
              enabled: ref.enabled,
            ),
          );
        } catch (_) {}
      }
      if (mounted.isNotEmpty) {
        _host.mountPreciseReferences(
          mounted,
          replace: replaceReferences,
          switchToTab: switchToReferenceTab && !applyVibeReferences,
        );
        appliedPreciseCount = mounted.length;
      }
    }

    var appliedVibeCount = 0;
    if (applyVibeReferences && combo.vibeReferences.isNotEmpty) {
      final mounted = <NaiVibeReference>[];
      for (final vibe in combo.vibeReferences) {
        if (selectedVibeRefIds != null &&
            !selectedVibeRefIds.contains(vibe.id)) {
          continue;
        }
        Uint8List? rawBytes;
        final rawPath = vibe.rawImagePath?.trim();
        if (rawPath != null && rawPath.isNotEmpty) {
          final file = File(rawPath);
          if (file.existsSync()) {
            try {
              final data = await file.readAsBytes();
              if (!_alive) {
                return (
                  appliedPrompt: didApplyPrompt,
                  appliedPreciseCount: appliedPreciseCount,
                  appliedVibeCount: appliedVibeCount,
                );
              }
              if (data.isNotEmpty) rawBytes = data;
            } catch (_) {}
          }
        }
        Uint8List? thumbBytes;
        final thumbPath = vibe.thumbnailPath?.trim();
        if (thumbPath != null && thumbPath.isNotEmpty) {
          final file = File(thumbPath);
          if (file.existsSync()) {
            try {
              final data = await file.readAsBytes();
              if (!_alive) {
                return (
                  appliedPrompt: didApplyPrompt,
                  appliedPreciseCount: appliedPreciseCount,
                  appliedVibeCount: appliedVibeCount,
                );
              }
              if (data.isNotEmpty) thumbBytes = data;
            } catch (_) {}
          }
        }
        if ((rawBytes == null || rawBytes.isEmpty) &&
            vibe.encodingsByModel.isEmpty) {
          continue;
        }
        mounted.add(
          NaiVibeReference(
            id: vibe.id,
            displayName: vibe.displayName,
            sourceType: vibe.sourceType,
            rawImageBytes: rawBytes,
            thumbnailBytes: thumbBytes,
            encodingsByModel: Map<String, String>.from(vibe.encodingsByModel),
            encodedInfoExtractedByModel: Map<String, double>.from(
              vibe.encodedInfoExtractedByModel,
            ),
            strength: vibe.strength,
            informationExtracted: vibe.informationExtracted,
            enabled: vibe.enabled,
          ),
        );
      }
      if (mounted.isNotEmpty) {
        _host.mountVibeReferences(
          mounted,
          replace: replaceReferences,
          switchToTab: switchToReferenceTab && appliedPreciseCount == 0,
        );
        appliedVibeCount = mounted.length;
      }
    }

    return (
      appliedPrompt: didApplyPrompt,
      appliedPreciseCount: appliedPreciseCount,
      appliedVibeCount: appliedVibeCount,
    );
  }

  // ------------------------- 导入导出与云同步 -------------------------

  /// 导出全部词组合为 JSON
  Future<String> exportJson() => _libraryService.exportToJson();

  /// 从 JSON 导入词组合
  Future<int> importJson(String jsonStr, {bool replaceAll = false}) async {
    final count = await _libraryService.importFromJson(
      jsonStr,
      replaceAll: replaceAll,
    );
    await _reloadEntries();
    if (count > 0) {
      scheduleAutoSync();
    }
    return count;
  }

  /// 保存词库云同步配置
  Future<void> saveSyncConfig(PromptLibrarySyncConfig config) async {
    final nextNs = config.normalizedNamespace;
    await _host.updateConfig(
      _host.config.copyWith(
        promptSyncEndpoint: config.endpoint.trim(),
        promptSyncToken: config.token.trim(),
        promptSyncNamespace: nextNs,
        promptSyncAutoEnabled: config.autoSyncEnabled,
        promptSyncAutoIntervalMinutes: config.normalizedAutoSyncIntervalMinutes,
      ),
    );
    _broadcast();
  }

  bool get canRunAutoSync {
    final cfg = syncConfig;
    return cfg.autoSyncEnabled &&
        cfg.isConfigured &&
        cfg.resolveApiUri('/api/health') != null;
  }

  void reconfigureAutoSync({bool triggerImmediateIfEnabled = false}) {
    _autoSyncPeriodicTimer?.cancel();
    _autoSyncPeriodicTimer = null;

    if (!canRunAutoSync) {
      _autoSyncDebounceTimer?.cancel();
      _autoSyncDebounceTimer = null;
      _pendingAutoSync = false;
      return;
    }

    final intervalMin = syncConfig.normalizedAutoSyncIntervalMinutes;
    if (intervalMin > 0) {
      _autoSyncPeriodicTimer = Timer.periodic(
        Duration(minutes: intervalMin),
        (_) => unawaited(_runAutoSync()),
      );
    }

    if (triggerImmediateIfEnabled) {
      unawaited(_runAutoSync());
    }
  }

  void scheduleAutoSync() {
    if (!_alive) return;
    if (delegateAutoSyncToHost) {
      if (isAutoSyncSuppressed) {
        _pendingAutoSync = true;
        return;
      }
      _syncChangeBus?.markDirty(SyncChangeSource.library);
      return;
    }
    if (!canRunAutoSync) return;
    if (isAutoSyncSuppressed || _isSyncing) {
      // 后台整理或已有同步进行中：合并为结束后的一次同步，避免反复触发云同步
      _pendingAutoSync = true;
      return;
    }
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = Timer(_autoSyncDebounceDelay, () {
      _autoSyncDebounceTimer = null;
      unawaited(_runAutoSync());
    });
  }

  /// 后台整理结束后调用：若期间有挂起同步则立刻触发防抖同步。
  void flushDeferredAutoSyncAfterOrganizer() {
    if (!_alive) return;
    if (_pendingAutoSync) {
      _pendingAutoSync = false;
      if (delegateAutoSyncToHost) {
        _syncChangeBus?.markDirty(SyncChangeSource.library);
      } else if (canRunAutoSync) {
        scheduleAutoSync();
      }
    }
  }

  Future<void> _runAutoSync() async {
    if (!_alive || !canRunAutoSync) return;
    if (isAutoSyncSuppressed || _isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    try {
      await sync(mode: PromptLibrarySyncMode.merge);
    } catch (_) {
      // 后台自动同步失败静默记录到 lastSyncError，不弹阻塞提示打断创作
    }
  }

  /// 测试 Cloudflare 词库云同步连接
  Future<PromptLibrarySyncHealth> testSyncConnection([
    PromptLibrarySyncConfig? overrideConfig,
  ]) {
    return _syncService.testConnection(overrideConfig ?? syncConfig);
  }

  /// 执行词库云同步 (支持双向增量合并 / 强制上传覆盖 / 强制拉取覆盖)
  Future<PromptLibrarySyncResult> sync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    PromptLibrarySyncConfig? overrideConfig,
  }) async {
    final targetConfig = overrideConfig ?? syncConfig;
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = null;
    _isSyncing = true;
    _syncStage = null;
    _broadcast();

    try {
      final result = await _syncService.sync(
        targetConfig,
        mode: mode,
        onStatus: (stage) {
          if (!_alive) return;
          _syncStage = stage;
          _broadcast();
        },
      );
      if (!_alive) return result;
      _lastSyncAt = result.syncedAt;
      _lastSyncResult = result;
      _lastSyncError = null;
      await _reloadEntries();
      return result;
    } catch (e) {
      _lastSyncError = e.toString();
      rethrow;
    } finally {
      if (_alive) {
        _isSyncing = false;
        _syncStage = null;
        _broadcast();
        if (_pendingAutoSync) {
          _pendingAutoSync = false;
          scheduleAutoSync();
        }
      }
    }
  }

  /// 词库三段式混合检索（本地词法 + Int8 向量召回 + 可选 Rerank 精排）
  Future<PromptLibraryHybridSearchResult> searchEntriesHybrid(
    String query, {
    String category = '',
    String series = '',
    bool allowRerank = true,
  }) {
    return PromptLibraryVectorService.instance.searchHybrid(
      _entries,
      query: query,
      config: _host.config.semanticSearch,
      category: category,
      series: series,
      allowRerank: allowRerank,
    );
  }

  /// 立即执行个人词库向量索引同步（供设置页手动触发）
  Future<PromptLibraryVectorSyncResult> syncVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    bool forceRebuild = false,
    void Function(int completed, int total)? onProgress,
  }) {
    return PromptLibraryVectorService.instance.syncEntries(
      _entries,
      overrideConfig ?? _host.config.semanticSearch,
      forceRebuild: forceRebuild,
      onProgress: onProgress,
    );
  }

  /// 查询当前个人词库向量索引覆盖状态
  Future<PromptLibraryVectorStats> getVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  }) {
    return PromptLibraryVectorService.instance.getIndexStats(
      _entries,
      overrideConfig ?? _host.config.semanticSearch,
    );
  }

  /// 防抖安排后台静默增量向量同步（仅在已启用 Embedding 且有条目时触发）
  void scheduleVectorSync() {
    _vectorSyncDebounceTimer?.cancel();
    if (!_alive || _entries.isEmpty) return;
    final cfg = _host.config.semanticSearch;
    if (!cfg.isEmbeddingReady) return;
    _vectorSyncDebounceTimer = Timer(const Duration(seconds: 2), () {
      if (!_alive) return;
      final latestCfg = _host.config.semanticSearch;
      if (!latestCfg.isEmbeddingReady || _entries.isEmpty) return;
      unawaited(
        PromptLibraryVectorService.instance
            .syncEntries(_entries, latestCfg)
            .catchError(
              (_) => PromptLibraryVectorSyncResult(
                totalEntries: _entries.length,
                indexedEntries: 0,
                updatedCount: 0,
                removedCount: 0,
              ),
            ),
      );
    });
  }

  @override
  void dispose() {
    _alive = false;
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = null;
    _autoSyncPeriodicTimer?.cancel();
    _autoSyncPeriodicTimer = null;
    _vectorSyncDebounceTimer?.cancel();
    _vectorSyncDebounceTimer = null;
    PromptLibraryVectorService.instance.releaseMemoryCache();
    super.dispose();
  }
}

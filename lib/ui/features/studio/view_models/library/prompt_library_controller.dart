import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart'
    show downscalePreviewBytes;
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/prompt_library_search.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/auto_sync_timer_helper.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';
import 'package:path/path.dart' as p;

part 'prompt_library_sync_vectors.dart';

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
abstract class _PromptLibraryControllerBase extends ChangeNotifier
    with SafeChangeNotifierMixin {
  _PromptLibraryControllerBase({
    required this._host,
    required this._configService,
    required this._libraryService,
    required this._syncService,
    this._syncChangeBus,
    this.delegateAutoSyncToHost = false,
    TagDictionaryService? tagDictionaryService,
    PromptLibraryVectorService? vectorService,
  }) : _tagDictionaryService =
           tagDictionaryService ?? TagDictionaryService.instance,
       _vectorService = vectorService ?? PromptLibraryVectorService.instance;

  void scheduleAutoSync();
  void scheduleVectorSync();
  void flushDeferredAutoSyncAfterOrganizer();

  final PromptLibraryHost _host;
  final ConfigService _configService;
  final PromptLibraryService _libraryService;
  final PromptLibrarySyncService _syncService;
  final SyncChangeBus? _syncChangeBus;
  final bool delegateAutoSyncToHost;
  final TagDictionaryService _tagDictionaryService;
  final PromptLibraryVectorService _vectorService;
  final AsyncRequestGuard _entriesReloadGuard = AsyncRequestGuard();
  final AsyncRequestGuard _inboxReloadGuard = AsyncRequestGuard();

  List<PromptComboEntry> _entries = const [];
  PromptLibraryMentionIndex _mentionIndex = PromptLibraryMentionIndex.empty;
  PromptLibrarySortMode _sortMode = PromptLibrarySortMode.newest;
  List<PromptInboxItem> _inboxItems = const [];
  final Set<String> _softDeletedEntryIds = <String>{};
  final Set<String> _softDeletedInboxIds = <String>{};

  bool _isSyncing = false;
  String? _syncStage;
  DateTime? _lastSyncAt;
  PromptLibrarySyncResult? _lastSyncResult;
  String? _lastSyncError;
  late final DebouncedAction _autoSyncDebounce = DebouncedAction(
    delay: const Duration(seconds: 5),
    isAlive: () => isAlive,
  );
  Timer? _autoSyncPeriodicTimer;
  late final DebouncedAction _vectorSyncDebounce = DebouncedAction(
    delay: const Duration(seconds: 2),
    isAlive: () => isAlive,
  );
  bool _pendingAutoSync = false;
  int _autoSyncSuppressionCount = 0;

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

  /// 在本地持久化变更期间暂缓自动云同步，避免前一次变更的防抖定时器在落盘中途触发竞争。
  Future<T> _runWithAutoSyncSuppressed<T>(Future<T> Function() action) async {
    beginAutoSyncSuppression();
    try {
      return await action();
    } finally {
      endAutoSyncSuppression();
    }
  }

  /// 供外部子控制器（如后台整理器）通知词库视图同步刷新状态。
  void notifyExternalChange() => notifyListeners();

  /// 当前词组合条目列表 (过滤软删项后返回不可变视图)
  List<PromptComboEntry> get entries => _softDeletedEntryIds.isEmpty
      ? _entries
      : _entries
            .where((e) => !_softDeletedEntryIds.contains(e.id))
            .toList(growable: false);

  /// 当前词库 `@` 提及与隐式匹配只读索引快照（仅在词库条目快照变更时重建）
  PromptLibraryMentionIndex get mentionIndex => _mentionIndex;

  /// 当前词库待整理区条目列表 (过滤软删项后返回不可变视图)
  List<PromptInboxItem> get inboxItems => _softDeletedInboxIds.isEmpty
      ? _inboxItems
      : _inboxItems
            .where((e) => !_softDeletedInboxIds.contains(e.id))
            .toList(growable: false);

  bool softDeleteEntry(String id) {
    if (!_entries.any((e) => e.id == id) || _softDeletedEntryIds.contains(id)) {
      return false;
    }
    _softDeletedEntryIds.add(id);
    notifyListeners();
    return true;
  }

  void restoreSoftDeletedEntry(String id) {
    if (_softDeletedEntryIds.remove(id)) {
      notifyListeners();
    }
  }

  Future<void> commitSoftDeletedEntry(String id) async {
    if (!_softDeletedEntryIds.remove(id)) return;
    await deleteEntry(id);
  }

  bool softDeleteInboxItem(String id) {
    if (!_inboxItems.any((e) => e.id == id) ||
        _softDeletedInboxIds.contains(id)) {
      return false;
    }
    _softDeletedInboxIds.add(id);
    notifyListeners();
    return true;
  }

  void restoreSoftDeletedInboxItem(String id) {
    if (_softDeletedInboxIds.remove(id)) {
      notifyListeners();
    }
  }

  Future<void> commitSoftDeletedInboxItem(String id) async {
    if (!_softDeletedInboxIds.remove(id)) return;
    await deleteInboxItem(id);
  }

  /// 当前词库画廊排序模式
  PromptLibrarySortMode get sortMode => _sortMode;

  List<PromptLibrarySearchHit> searchEntries(
    List<PromptComboEntry> entries, {
    String query = '',
    String category = '',
    String series = '',
  }) => PromptLibrarySearchService.searchEntries(
    entries,
    query: query,
    category: category,
    series: series,
  );

  List<PromptComboEntry> sortEntries(
    List<PromptComboEntry> entries,
    PromptLibrarySortMode mode,
  ) => PromptLibrarySearchService.sortEntries(entries, mode);

  int categorySortRank(String category) =>
      PromptLibrarySearchService.categorySortRank(category);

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
    _autoSyncDebounce.delay = delay;
  }

  /// 切换词库排序模式并持久化
  Future<void> setSortMode(PromptLibrarySortMode mode) async {
    if (_sortMode == mode) return;
    _sortMode = mode;
    notifyListeners();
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
      if (!isAlive) return;
      final entries = results[0] as List<PromptComboEntry>;
      final inboxItems = results[1] as List<PromptInboxItem>;
      final syncState = results[2] as PromptLibrarySyncState;
      final savedSortId = results[3] as String;
      _entries = List.unmodifiable(entries);
      _mentionIndex = PromptLibraryMentionIndex(_entries);
      _inboxItems = List.unmodifiable(inboxItems);
      _lastSyncAt = syncState.lastSyncAt;
      _sortMode = PromptLibrarySortMode.fromId(savedSortId);
      notifyListeners();
      scheduleVectorSync();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryController',
        operation: 'init',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _adoptEntriesSnapshot(List<PromptComboEntry> entries) {
    if (!isAlive) return;
    _entriesReloadGuard.next();
    _entries = List.unmodifiable(entries);
    _mentionIndex = PromptLibraryMentionIndex(_entries);
    // 词组合会注入标签自动补全建议，清掉查询缓存避免陈旧条目残留
    _tagDictionaryService.clearQueryCache();
    notifyListeners();
    scheduleVectorSync();
  }

  void _adoptInboxSnapshot(List<PromptInboxItem> items) {
    if (!isAlive) return;
    _inboxReloadGuard.next();
    _inboxItems = List.unmodifiable(items);
    notifyListeners();
  }

  Future<List<PromptComboEntry>> _reloadEntries() async {
    final token = _entriesReloadGuard.next();
    final entries = await _libraryService.loadEntries();
    if (!isAlive || !_entriesReloadGuard.isCurrent(token)) return _entries;
    _entries = List.unmodifiable(entries);
    _mentionIndex = PromptLibraryMentionIndex(_entries);
    // 词组合会注入标签自动补全建议，清掉查询缓存避免陈旧条目残留
    _tagDictionaryService.clearQueryCache();
    notifyListeners();
    scheduleVectorSync();
    return _entries;
  }

  Future<List<PromptInboxItem>> _reloadInbox() async {
    final token = _inboxReloadGuard.next();
    final items = await _libraryService.loadInboxItems();
    if (!isAlive || !_inboxReloadGuard.isCurrent(token)) return _inboxItems;
    _inboxItems = List.unmodifiable(items);
    notifyListeners();
    return _inboxItems;
  }

  /// 全域云同步完成后，从磁盘重新加载正式词库与待整理区（不再次触发自动同步）
  Future<void> reloadFromDisk() async {
    await _reloadEntries();
    await _reloadInbox();
  }

  /// 添加新词组合条目
  Future<PromptComboEntry> addEntry(PromptComboEntry entry) =>
      _runWithAutoSyncSuppressed(() async {
        final created = await _libraryService.addEntry(entry);
        _adoptEntriesSnapshot(_libraryService.cachedEntries);
        scheduleAutoSync();
        return created;
      });

  /// 批量添加新词组合条目（单次落盘与索引重建）
  Future<List<PromptComboEntry>> addEntries(List<PromptComboEntry> entries) {
    if (entries.isEmpty) return Future.value(const []);
    return _runWithAutoSyncSuppressed(() async {
      final created = await _libraryService.addEntries(entries);
      _adoptEntriesSnapshot(_libraryService.cachedEntries);
      scheduleAutoSync();
      return created;
    });
  }

  /// 更新词组合条目
  Future<void> updateEntry(PromptComboEntry entry) =>
      _runWithAutoSyncSuppressed(() async {
        await _libraryService.updateEntry(entry);
        _adoptEntriesSnapshot(_libraryService.cachedEntries);
        scheduleAutoSync();
      });

  /// 批量更新词组合条目（单次落盘与索引重建）
  Future<void> updateEntries(List<PromptComboEntry> entries) {
    if (entries.isEmpty) return Future.value();
    return _runWithAutoSyncSuppressed(() async {
      await _libraryService.updateEntries(entries);
      _adoptEntriesSnapshot(_libraryService.cachedEntries);
      scheduleAutoSync();
    });
  }

  /// 删除词组合条目
  Future<void> deleteEntry(String id) => _runWithAutoSyncSuppressed(() async {
    await _libraryService.deleteEntry(id);
    _adoptEntriesSnapshot(_libraryService.cachedEntries);
    scheduleAutoSync();
  });

  /// 批量删除词组合条目（单次落盘与索引重建）
  Future<int> deleteEntries(Iterable<String> ids) =>
      _runWithAutoSyncSuppressed(() async {
        final removed = await _libraryService.deleteEntries(ids);
        if (removed > 0) {
          _adoptEntriesSnapshot(_libraryService.cachedEntries);
          scheduleAutoSync();
        }
        return removed;
      });

  /// 批量将多个词条收录到指定系列（传空字符串可移出系列）
  Future<int> assignEntriesToSeries(
    Iterable<String> entryIds,
    String seriesName,
  ) => _runWithAutoSyncSuppressed(() async {
    final changed = await _libraryService.assignEntriesToSeries(
      entryIds,
      seriesName,
    );
    if (changed > 0) {
      _adoptEntriesSnapshot(_libraryService.cachedEntries);
      scheduleAutoSync();
    }
    return changed;
  });

  /// 重命名或解散指定系列（[newSeriesName] 为空时仅移出系列，不删除词条）
  Future<int> renameSeries(String oldSeriesName, String newSeriesName) =>
      _runWithAutoSyncSuppressed(() async {
        final changed = await _libraryService.renameSeries(
          oldSeriesName,
          newSeriesName,
        );
        if (changed > 0) {
          _adoptEntriesSnapshot(_libraryService.cachedEntries);
          scheduleAutoSync();
        }
        return changed;
      });

  // ------------------------- 待整理区 (Inbox) -------------------------

  /// 将画板/历史图片及其提示词（含主提示词与角色提示词，不含固定词缀）保存到词库待整理区
  Future<PromptInboxItem?> saveImageToInbox(NaiGeneratedImage image) async {
    final bytes = await _host.ensureImageLoaded(image) ?? image.bytes;
    if (!isAlive) return null;
    String? savedImagePath;
    if (bytes.isNotEmpty) {
      final scaled = await downscalePreviewBytes(bytes);
      if (!isAlive) return null;
      savedImagePath = await _libraryService.savePreviewImageBytes(
        scaled,
        extension: 'png',
        prefix: 'inbox',
      );
      if (!isAlive) return null;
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
        if (!isAlive) return null;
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
                name: _host.l10n.charPromptDefaultName(i + 1),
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
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'PromptLibraryController',
          operation: 'parseImportedReferenceMetadata',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // 显式排除固定词缀：PromptInboxItem.fromGenerationParams 只取 params.prompt / negativePrompt / enabledCharacterPrompts
    final item = PromptInboxItem.fromGenerationParams(
      baseParams,
      imagePath: savedImagePath,
    );
    if (!item.hasContent) return null;

    final created = await _libraryService.addInboxItem(item);
    _adoptInboxSnapshot(_libraryService.cachedInboxItems);
    scheduleAutoSync();
    return created;
  }

  /// 更新待整理区条目（用于详情弹窗内手动编辑主/角色提示词）
  Future<void> updateInboxItem(PromptInboxItem item) =>
      _runWithAutoSyncSuppressed(() async {
        await _libraryService.updateInboxItem(item);
        _adoptInboxSnapshot(_libraryService.cachedInboxItems);
        scheduleAutoSync();
      });

  /// 删除单条待整理区条目
  Future<void> deleteInboxItem(String id) async {
    await deleteInboxItems([id]);
  }

  /// 批量删除待整理区条目
  Future<int> deleteInboxItems(Iterable<String> ids) =>
      _runWithAutoSyncSuppressed(() async {
        final removed = await _libraryService.deleteInboxItems(ids);
        if (removed > 0) {
          _adoptInboxSnapshot(_libraryService.cachedInboxItems);
          scheduleAutoSync();
        }
        return removed;
      });

  /// 清空待整理区
  Future<void> clearInbox() => _runWithAutoSyncSuppressed(() async {
    await _libraryService.clearInboxItems();
    _adoptInboxSnapshot(_libraryService.cachedInboxItems);
    scheduleAutoSync();
  });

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
    bool applyStyleParams = true,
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

    // 2. 若选择作为画风应用到固定词缀、负面词与可选模型参数/预设 (仅风格分类有效)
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

      var nextParams = params.copyWith(
        prefixPrompt: nextPrefix,
        suffixPrompt: nextSuffix,
        applyFixedPrompts: nextApplyFixed,
        negativePrompt: nextNegative,
      );
      if (applyStyleParams && combo.hasStyleParams) {
        nextParams = combo.styleParams!.applyTo(nextParams);
      }
      _host.updateParams(nextParams);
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

    final resetCharacterAiPosition =
        nextCharacters != null && (replace || params.characterPrompts.isEmpty);

    _host.updateParams(
      params.copyWith(
        prompt: nextPrompt,
        negativePrompt: nextNegativePrompt,
        characterPrompts: nextCharacters,
        characterAiPosition: resetCharacterAiPosition ? true : null,
      ),
    );
  }

  /// 将当前工作台挂载的精准参考图落盘为词库托管条目列表
  Future<List<PromptLibraryPreciseRef>>
  snapshotWorkspacePreciseReferences() async {
    final result = <PromptLibraryPreciseRef>[];
    var seq = 0;
    for (final ref in _host.params.preciseReferences) {
      if (ref.imageBytes.isEmpty) continue;
      final savedPath = await _libraryService.savePreviewImageBytes(
        ref.imageBytes,
        extension: _detectRefImageExt(ref.imageBytes, ref.fileName),
        prefix: 'ref',
      );
      if (!isAlive) return result;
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
        if (!isAlive) return result;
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
        if (!isAlive) return result;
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

  String _detectRefImageExt(Uint8List bytes, String? fileName) =>
      CloudSyncTransport.detectExt(bytes, fileName);

  /// 选择性将词库条目的提示词、画风模型参数/预设、精准参考图与 Vibe Transfer 应用到工作台
  Future<
    ({
      bool appliedPrompt,
      bool appliedStyleParams,
      int appliedPreciseCount,
      int appliedVibeCount,
    })
  >
  applyComboSelective(
    PromptComboEntry combo, {
    bool applyPrompt = true,
    bool replacePrompt = false,
    bool asCharacter = false,
    bool asStyle = false,
    bool applyStyleParams = false,
    bool applyPreciseReferences = false,
    bool applyVibeReferences = false,
    bool replaceReferences = false,
    Set<String>? selectedPreciseRefIds,
    Set<String>? selectedVibeRefIds,
    bool switchToReferenceTab = false,
  }) async {
    var didApplyPrompt = false;
    var didApplyStyleParams = false;
    final canApplyStyleParams = applyStyleParams && combo.hasStyleParams;
    if (applyPrompt && combo.hasPromptText) {
      applyCombo(
        combo,
        replace: replacePrompt,
        asCharacter: asCharacter,
        asStyle: asStyle,
        applyStyleParams: canApplyStyleParams && asStyle,
      );
      didApplyPrompt = true;
      if (canApplyStyleParams && asStyle) {
        didApplyStyleParams = true;
      }
    }
    if (canApplyStyleParams && !didApplyStyleParams) {
      _host.updateParams(combo.styleParams!.applyTo(_host.params));
      didApplyStyleParams = true;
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
          if (!isAlive) {
            return (
              appliedPrompt: didApplyPrompt,
              appliedStyleParams: didApplyStyleParams,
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
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'PromptLibraryController',
            operation: 'loadPreciseReferenceBytes',
            error: error,
            stackTrace: stackTrace,
          );
        }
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
              if (!isAlive) {
                return (
                  appliedPrompt: didApplyPrompt,
                  appliedStyleParams: didApplyStyleParams,
                  appliedPreciseCount: appliedPreciseCount,
                  appliedVibeCount: appliedVibeCount,
                );
              }
              if (data.isNotEmpty) rawBytes = data;
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'PromptLibraryController',
                operation: 'loadVibeRawImageBytes',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
        }
        Uint8List? thumbBytes;
        final thumbPath = vibe.thumbnailPath?.trim();
        if (thumbPath != null && thumbPath.isNotEmpty) {
          final file = File(thumbPath);
          if (file.existsSync()) {
            try {
              final data = await file.readAsBytes();
              if (!isAlive) {
                return (
                  appliedPrompt: didApplyPrompt,
                  appliedStyleParams: didApplyStyleParams,
                  appliedPreciseCount: appliedPreciseCount,
                  appliedVibeCount: appliedVibeCount,
                );
              }
              if (data.isNotEmpty) thumbBytes = data;
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'PromptLibraryController',
                operation: 'loadVibeThumbnailBytes',
                error: error,
                stackTrace: stackTrace,
              );
            }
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
      appliedStyleParams: didApplyStyleParams,
      appliedPreciseCount: appliedPreciseCount,
      appliedVibeCount: appliedVibeCount,
    );
  }

  @override
  void dispose() {
    markDisposed();
    _autoSyncDebounce.dispose();
    _autoSyncPeriodicTimer?.cancel();
    _autoSyncPeriodicTimer = null;
    _vectorSyncDebounce.dispose();
    _entriesReloadGuard.invalidate();
    _inboxReloadGuard.invalidate();
    _vectorService.releaseMemoryCache();
    super.dispose();
  }
}

class PromptLibraryController extends _PromptLibraryControllerBase
    with _PromptLibrarySyncAndVectorsMixin {
  PromptLibraryController({
    required super.host,
    required super.configService,
    required super.libraryService,
    required super.syncService,
    super.syncChangeBus,
    super.delegateAutoSyncToHost = false,
    super.tagDictionaryService,
    super.vectorService,
  });
}

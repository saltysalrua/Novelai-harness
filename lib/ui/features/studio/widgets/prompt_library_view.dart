import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_layout_size_reporter.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_apply_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_edit_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_detail_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_organizer_log_panel.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_sync_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_series_widgets.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_anchor.dart';

part 'prompt_library/prompt_library_galleries.dart';

/// 词库全屏沉浸式管理器视图：
/// 单一开放画布 + 顶部内联分类筛选 + 原始比例瀑布流，彻底消除冗余框与分割线。

part 'prompt_library/prompt_library_toolbar.dart';
part 'prompt_library/prompt_library_toolbar_controls.dart';

class PromptLibraryView extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onClose;
  final VoidCallback? onSentToChat;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenCloudSyncSettings;
  final bool connectedLeft;
  final VoidCallback? onExpandSidebar;

  /// 窄屏移动端紧凑模式：贴边全屏画布、合并顶部工具条并与双列高密度瀑布流协同。
  final bool compact;

  /// 外部悬浮顶栏预留的顶部内容空间（独立挂载且自带外部顶栏时使用）。
  final double topHeaderInset;

  const PromptLibraryView({
    super.key,
    required this.viewModel,
    this.onClose,
    this.onSentToChat,
    this.onOpenSettings,
    this.onOpenCloudSyncSettings,
    this.connectedLeft = false,
    this.onExpandSidebar,
    this.compact = false,
    this.topHeaderInset = 0,
  });

  @override
  State<PromptLibraryView> createState() => _PromptLibraryViewState();
}

class _PromptLibraryViewState extends State<PromptLibraryView> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  final TextEditingController _searchController = TextEditingController();
  late final SmoothWheelScrollController _gridScrollController;
  final ValueNotifier<int> _scrollBucket = ValueNotifier<int>(0);

  String _selectedCategory = PromptComboCategories.allSentinel;
  String _searchQuery = '';
  bool _showOrganizerLogs = false;
  bool _groupBySeries = true;
  String? _activeSeriesFilter;
  String? _lastSeriesBannerName;
  int _lastSeriesBannerCount = 0;

  bool get _isInboxSelected =>
      _selectedCategory == PromptComboCategories.inboxSentinel;

  // 派生状态缓存：避免每次 build 对全量词库重复统计与过滤
  List<PromptComboEntry>? _cachedSourceEntries;
  String? _cachedCategoryFilter;
  String? _cachedQueryFilter;
  String? _cachedSeriesFilter;
  PromptLibrarySortMode? _cachedSortMode;
  List<String> _cachedCategories = const [];
  Map<String, int> _cachedCategoryCounts = const {};
  List<PromptComboEntry> _cachedFilteredEntries = const [];
  Map<String, PromptComboEntry> _cachedEntryById = const {};

  // 画廊分组与关联词条映射缓存
  List<PromptComboEntry>? _cachedGalleryFilteredRef;
  Map<String, PromptComboEntry>? _cachedGalleryEntryByIdRef;
  bool? _cachedGroupBySeries;
  String? _cachedGalleryActiveSeries;
  PromptLibrarySortMode? _cachedGallerySortMode;
  String? _cachedGallerySearchQuery;
  List<_GalleryCardItem> _cachedGalleryItems = const [];
  Map<String, List<PromptComboEntry>> _cachedLinkedEntriesById = const {};

  // 待整理区过滤缓存
  List<PromptInboxItem>? _cachedInboxSourceRef;
  String? _cachedInboxQuery;
  List<PromptInboxItem> _cachedFilteredInbox = const [];

  // 瀑布流分列几何缓存与实测卡片高度表
  bool _isVirtualizationActive = false;
  final _MasonryLayoutCache<_GalleryCardItem> _galleryLayoutCache =
      _MasonryLayoutCache<_GalleryCardItem>();
  final _MasonryLayoutCache<PromptInboxItem> _inboxLayoutCache =
      _MasonryLayoutCache<PromptInboxItem>();
  double _measuredColumnWidth = -1.0;
  final Map<String, _MeasuredCardHeightEntry> _measuredCardHeights =
      <String, _MeasuredCardHeightEntry>{};
  final ValueNotifier<int> _masonryHeightVersion = ValueNotifier<int>(0);
  late final Listenable _virtualizedGridListenable = Listenable.merge([
    _scrollBucket,
    _masonryHeightVersion,
  ]);
  bool _masonryRelayoutScheduled = false;

  // 语义+重排防抖异步增强状态（先立即展示本地词法命中，停顿后平滑升级排序）
  Timer? _semanticDebounceTimer;
  int _semanticSearchEpoch = 0;
  String? _semanticMatchedQuery;
  String? _semanticMatchedCategory;
  String? _semanticMatchedSeries;
  List<PromptComboEntry>? _semanticEntries;

  @override
  void initState() {
    super.initState();
    _gridScrollController = SmoothWheelScrollController()
      ..addListener(_onGridScrolled);
  }

  void _onGridScrolled() {
    if (!_isVirtualizationActive || !_gridScrollController.hasClients) return;
    final nextBucket = (_gridScrollController.offset / 320.0).floor();
    if (nextBucket != _scrollBucket.value) {
      _scrollBucket.value = nextBucket;
    }
  }

  void _resetSemanticSearchState() {
    _semanticDebounceTimer?.cancel();
    _semanticSearchEpoch++;
    _semanticEntries = null;
    _semanticMatchedQuery = null;
  }

  void _clearSearchQueryState() {
    _resetSemanticSearchState();
    _searchQuery = '';
  }

  void _applySearchQuery(String raw) {
    final q = raw.trim();
    if (q != _searchQuery) {
      _resetSemanticSearchState();
      setState(() => _searchQuery = q);
      _scheduleSemanticSearch(q);
    }
  }

  void _scheduleSemanticSearch(String query) {
    _semanticDebounceTimer?.cancel();
    final q = query.trim();
    if (q.length < 2) return;
    final cfg = widget.viewModel.config.semanticSearch;
    if (!cfg.isEmbeddingReady && !cfg.isRerankReady) return;
    final epoch = ++_semanticSearchEpoch;
    final category = _selectedCategory == PromptComboCategories.allSentinel
        ? ''
        : _selectedCategory;
    final series = _activeSeriesFilter?.trim() ?? '';
    _semanticDebounceTimer = Timer(
      AppMotionDurations.semanticSearchDebounce,
      () async {
        if (!mounted || epoch != _semanticSearchEpoch) return;
        try {
          final result = await widget.viewModel.library.searchEntriesHybrid(
            q,
            category: category,
            series: series,
            allowRerank: true,
          );
          if (!mounted || epoch != _semanticSearchEpoch) return;
          if (!result.usedVector && !result.usedRerank) return;
          setState(() {
            _semanticMatchedQuery = q;
            _semanticMatchedCategory = category;
            _semanticMatchedSeries = series;
            _semanticEntries = result.hits
                .map((h) => h.entry)
                .toList(growable: false);
            _cachedQueryFilter = null;
          });
        } catch (e, st) {
          DiagnosticLogger.logError(
            scope: 'PromptLibraryView',
            operation: 'hybridSemanticSearchRefresh',
            error: e,
            stackTrace: st,
          );
        }
      },
    );
  }

  @override
  void dispose() {
    _semanticDebounceTimer?.cancel();
    _gridScrollController.removeListener(_onGridScrolled);
    _gridScrollController.dispose();
    _scrollBucket.dispose();
    _masonryHeightVersion.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _ensureDerivedData(List<PromptComboEntry> entries) {
    final entriesChanged = !identical(_cachedSourceEntries, entries);
    if (entriesChanged) {
      final counts = <String, int>{
        PromptComboCategories.allSentinel: entries.length,
      };
      final catSet = <String>{
        PromptComboCategories.allSentinel,
        ...PromptComboCategories.defaults,
      };
      for (final entry in entries) {
        final cat = entry.category.trim();
        if (cat.isNotEmpty) {
          catSet.add(cat);
          counts[cat] = (counts[cat] ?? 0) + 1;
        }
      }
      _cachedCategories = catSet.toList(growable: false);
      _cachedCategoryCounts = counts;
      _cachedEntryById = <String, PromptComboEntry>{
        for (final e in entries)
          if (e.id.isNotEmpty) e.id: e,
      };
      _pruneDeletedComboMeasuredHeights();
    }

    final sortMode = widget.viewModel.library.sortMode;
    if (entriesChanged ||
        _cachedCategoryFilter != _selectedCategory ||
        _cachedQueryFilter != _searchQuery ||
        _cachedSeriesFilter != _activeSeriesFilter ||
        _cachedSortMode != sortMode) {
      final q = _searchQuery.trim();
      final filterByCategory =
          _selectedCategory != PromptComboCategories.allSentinel;
      final filterByQuery = q.isNotEmpty;
      final filterBySeries =
          _activeSeriesFilter != null && _activeSeriesFilter!.trim().isNotEmpty;

      List<PromptComboEntry> filtered;
      final currentCat = filterByCategory ? _selectedCategory : '';
      final currentSeries = filterBySeries ? _activeSeriesFilter!.trim() : '';
      final hasMatchingSemantic =
          filterByQuery &&
          _semanticEntries != null &&
          _semanticMatchedQuery == q &&
          _semanticMatchedCategory == currentCat &&
          _semanticMatchedSeries == currentSeries;

      if (!filterByCategory && !filterByQuery && !filterBySeries) {
        filtered = entries;
      } else if (hasMatchingSemantic) {
        final liveById = {for (final e in entries) e.id: e};
        filtered = [
          for (final item in _semanticEntries!)
            if (liveById.containsKey(item.id)) liveById[item.id]!,
        ];
      } else {
        filtered = widget.viewModel.library
            .searchEntries(
              entries,
              query: q,
              category: currentCat,
              series: currentSeries,
            )
            .map((hit) => hit.entry)
            .toList(growable: false);
      }

      // 搜索词非空且处于默认排序时保留相关性排位；其余情况按用户选定排序方式重排
      final keepSearchRelevance =
          filterByQuery && sortMode == PromptLibrarySortMode.newest;
      _cachedFilteredEntries = keepSearchRelevance
          ? filtered
          : widget.viewModel.library.sortEntries(filtered, sortMode);

      _cachedSourceEntries = entries;
      _cachedCategoryFilter = _selectedCategory;
      _cachedQueryFilter = _searchQuery;
      _cachedSeriesFilter = _activeSeriesFilter;
      _cachedSortMode = sortMode;
    }
  }

  Future<void> _handleExport() async {
    final l10n = context.l10n;
    try {
      final jsonStr = await widget.viewModel.library.exportJson();
      await Clipboard.setData(ClipboardData(text: jsonStr));
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryExportCopied,
        tone: AppToastTone.success,
        duration: AppToastDurations.short,
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryExportFailed(e.toString()),
        tone: AppToastTone.error,
        duration: AppToastDurations.short,
      );
    }
  }

  Future<void> _handleImport() async {
    final l10n = context.l10n;
    final count = await AppDialogScaffold.show<int>(
      context: context,
      builder: (ctx) => _PromptLibraryImportDialog(
        onImport: widget.viewModel.library.importJson,
      ),
    );
    if (count != null && mounted) {
      showAppToast(
        context,
        message: l10n.libraryImportSuccess(count),
        tone: AppToastTone.success,
        duration: AppToastDurations.short,
      );
    }
  }

  void _applyCombo(
    PromptComboEntry combo, {
    bool replace = false,
    bool asCharacter = false,
  }) {
    final l10n = context.l10n;
    widget.viewModel.library.applyCombo(
      combo,
      replace: replace,
      asCharacter: asCharacter,
    );

    String message;
    if (asCharacter) {
      message = l10n.libraryApplyAsCharacter(combo.title);
    } else if (replace) {
      message = l10n.libraryApplyReplace(combo.title);
    } else {
      message = combo.isCharacter && combo.negativePrompt.isNotEmpty
          ? l10n.libraryApplyAppendBoth(combo.title)
          : l10n.libraryApplyAppendPrompt(combo.title);
    }

    showAppToast(
      context,
      message: message,
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  void _applyStyleCombo(PromptComboEntry combo, {required bool replace}) {
    final l10n = context.l10n;
    widget.viewModel.library.applyCombo(combo, replace: replace, asStyle: true);
    showAppToast(
      context,
      message: l10n.affixAppliedStyleNotice(combo.title),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  Future<void> _handleSelectiveApply(
    PromptComboEntry combo, {
    bool initialAsCharacter = false,
  }) async {
    final l10n = context.l10n;
    // 若仅含单类单张参考且无提示词，无需多弹一步，直接一键载入
    final totalParts =
        (combo.hasPromptText ? 1 : 0) +
        (combo.hasStyleParams ? 1 : 0) +
        combo.preciseReferences.length +
        combo.vibeReferences.length;
    if (!combo.hasPromptText && !combo.hasStyleParams && totalParts == 1) {
      await _applyReferencesOnly(
        combo,
        precise: combo.hasPreciseReferences,
        vibe: combo.hasVibeReferences,
      );
      return;
    }

    final selection = await PromptComboApplyDialog.show(
      context,
      combo: combo,
      initialAsCharacter: initialAsCharacter,
    );
    if (selection == null || !selection.hasAnySelection || !mounted) return;

    final outcome = await widget.viewModel.library.applyComboSelective(
      combo,
      applyPrompt: selection.applyPrompt,
      replacePrompt: selection.replacePrompt,
      asCharacter: selection.asCharacter,
      asStyle: selection.asStyle,
      applyStyleParams: selection.applyStyleParams,
      applyPreciseReferences: selection.selectedPreciseRefIds.isNotEmpty,
      applyVibeReferences: selection.selectedVibeRefIds.isNotEmpty,
      replaceReferences: selection.replaceReferences,
      selectedPreciseRefIds: selection.selectedPreciseRefIds,
      selectedVibeRefIds: selection.selectedVibeRefIds,
    );
    if (!mounted) return;

    final parts = <String>[
      if (outcome.appliedPrompt) l10n.librarySelectiveApplyPromptSection,
      if (outcome.appliedStyleParams)
        l10n.librarySelectiveApplyStyleParamsSection,
      if (outcome.appliedPreciseCount > 0)
        l10n.libraryCardPreciseRefBadge(outcome.appliedPreciseCount),
      if (outcome.appliedVibeCount > 0)
        l10n.libraryCardVibeBadge(outcome.appliedVibeCount),
    ];
    if (parts.isEmpty) return;

    showAppToast(
      context,
      message: l10n.librarySelectiveApplySuccess(
        combo.title,
        parts.join(' + '),
      ),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  Future<void> _applyReferencesOnly(
    PromptComboEntry combo, {
    required bool precise,
    required bool vibe,
  }) async {
    final l10n = context.l10n;
    final outcome = await widget.viewModel.library.applyComboSelective(
      combo,
      applyPrompt: false,
      applyPreciseReferences: precise,
      applyVibeReferences: vibe,
    );
    if (!mounted) return;
    final parts = <String>[
      if (outcome.appliedPreciseCount > 0)
        l10n.libraryCardPreciseRefBadge(outcome.appliedPreciseCount),
      if (outcome.appliedVibeCount > 0)
        l10n.libraryCardVibeBadge(outcome.appliedVibeCount),
    ];
    if (parts.isEmpty) {
      showAppToast(
        context,
        message: l10n.libraryApplyRefMissingFiles,
        tone: AppToastTone.warning,
        duration: AppToastDurations.brief,
      );
      return;
    }
    showAppToast(
      context,
      message: l10n.librarySelectiveApplySuccess(
        combo.title,
        parts.join(' + '),
      ),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  Future<void> _applyStyleParamsOnly(PromptComboEntry combo) async {
    final l10n = context.l10n;
    final outcome = await widget.viewModel.library.applyComboSelective(
      combo,
      applyPrompt: false,
      applyStyleParams: true,
    );
    if (!mounted || !outcome.appliedStyleParams) return;
    showAppToast(
      context,
      message: l10n.librarySelectiveApplySuccess(
        combo.title,
        l10n.librarySelectiveApplyStyleParamsSection,
      ),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  void _sendComboToAgent(PromptComboEntry combo) {
    final l10n = context.l10n;
    widget.viewModel.chat.insertComboToChatInput(combo);
    showAppToast(
      context,
      message: l10n.librarySentComboToAgent(combo.title),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
    (widget.onSentToChat ?? widget.onClose)?.call();
  }

  void _sendSeriesToAgent(String seriesName) {
    final clean = seriesName.trim();
    if (clean.isEmpty) return;
    final l10n = context.l10n;
    widget.viewModel.chat.insertSeriesToChatInput(clean);
    showAppToast(
      context,
      message: l10n.librarySentSeriesToAgent(clean),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
    (widget.onSentToChat ?? widget.onClose)?.call();
  }

  void _openSeries(String seriesName) {
    final clean = seriesName.trim();
    if (clean.isEmpty) return;
    setState(() {
      _activeSeriesFilter = clean;
      if (_isInboxSelected) {
        _selectedCategory = PromptComboCategories.allSentinel;
      }
    });
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  Future<void> _assignSingleEntryToSeries(PromptComboEntry combo) async {
    final l10n = context.l10n;
    final result = await PromptSeriesAssignDialog.show(
      context,
      allEntries: widget.viewModel.library.entries,
      initialSeriesName: combo.series,
      initialSelectedIds: {combo.id},
      singleEntryMode: true,
    );
    if (result == null || !mounted) return;
    if (result.seriesName.isEmpty) {
      await widget.viewModel.library.assignEntriesToSeries([combo.id], '');
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.librarySeriesRemovedToast,
        tone: AppToastTone.info,
        duration: AppToastDurations.brief,
      );
      return;
    }
    await widget.viewModel.library.assignEntriesToSeries([
      combo.id,
    ], result.seriesName);
    if (!mounted) return;
    showAppToast(
      context,
      message: l10n.librarySeriesUpdatedToast(result.seriesName),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  Future<void> _manageSeriesMembers({String initialSeriesName = ''}) async {
    final l10n = context.l10n;
    final allEntries = widget.viewModel.library.entries;
    final trimmed = initialSeriesName.trim();
    final initialSelected = trimmed.isEmpty
        ? const <String>{}
        : resolveSeriesEntries(trimmed, allEntries).map((e) => e.id).toSet();
    final result = await PromptSeriesAssignDialog.show(
      context,
      allEntries: allEntries,
      initialSeriesName: trimmed,
      initialSelectedIds: initialSelected,
      singleEntryMode: false,
    );
    if (result == null || !mounted) return;
    if (result.removedIds.isNotEmpty) {
      await widget.viewModel.library.assignEntriesToSeries(
        result.removedIds,
        '',
      );
    }
    if (result.selectedIds.isNotEmpty && result.seriesName.isNotEmpty) {
      await widget.viewModel.library.assignEntriesToSeries(
        result.selectedIds,
        result.seriesName,
      );
    }
    if (!mounted) return;
    if (_activeSeriesFilter != null &&
        _activeSeriesFilter!.toLowerCase() == trimmed.toLowerCase() &&
        result.seriesName.isNotEmpty) {
      setState(() => _activeSeriesFilter = result.seriesName);
    }
    showAppToast(
      context,
      message: l10n.librarySeriesUpdatedToast(result.seriesName),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  Future<void> _renameSeries(String oldName) async {
    final l10n = context.l10n;
    final nextName = await showAppPromptDialog(
      context,
      title: l10n.libraryMenuRenameSeries,
      initialValue: oldName,
      hintText: l10n.librarySeriesNameHint,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
    );
    if (nextName == null || nextName.isEmpty || nextName == oldName) return;
    await widget.viewModel.library.renameSeries(oldName, nextName);
    if (!mounted) return;
    if (_activeSeriesFilter?.toLowerCase() == oldName.toLowerCase()) {
      setState(() => _activeSeriesFilter = nextName);
    }
    showAppToast(
      context,
      message: l10n.librarySeriesUpdatedToast(nextName),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  Future<void> _confirmDissolveSeries(String seriesName) async {
    final l10n = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: l10n.libraryMenuDissolveSeries,
      message: l10n.librarySeriesDissolveConfirmMessage(seriesName),
      confirmLabel: l10n.libraryMenuDissolveSeries,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (ok == true) {
      await widget.viewModel.library.renameSeries(seriesName, '');
      if (!mounted) return;
      if (_activeSeriesFilter?.toLowerCase() == seriesName.toLowerCase()) {
        setState(() => _activeSeriesFilter = null);
      }
      showAppToast(
        context,
        message: l10n.librarySeriesDissolvedToast(seriesName),
        tone: AppToastTone.info,
        duration: AppToastDurations.brief,
      );
    }
  }

  void _openCloudSyncSettings() {
    final openCloudSyncSettings = widget.onOpenCloudSyncSettings;
    if (openCloudSyncSettings != null) {
      openCloudSyncSettings();
      return;
    }
    unawaited(
      PromptLibrarySyncDialog.show(context, viewModel: widget.viewModel),
    );
  }

  Future<void> _handleSync(PromptLibrarySyncMode mode) async {
    final vm = widget.viewModel;
    if (!vm.library.syncConfig.isConfigured) {
      _openCloudSyncSettings();
      return;
    }
    if (vm.library.isSyncing) return;

    final confirmed = await confirmPromptLibrarySyncMode(context, mode);
    if (!confirmed || !mounted) return;

    final l10n = context.l10n;
    try {
      final result = await vm.library.sync(mode: mode);
      if (!mounted) return;
      showAppToast(
        context,
        message: formatPromptLibrarySyncSummary(l10n, result),
        tone: AppToastTone.success,
        duration: AppToastDurations.standard,
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.librarySyncFailed(e.toString()),
        tone: AppToastTone.error,
        duration: AppToastDurations.standard,
      );
    }
  }

  void _confirmDelete(PromptComboEntry combo) {
    final l10n = context.l10n;
    final lib = widget.viewModel.library;
    if (!lib.softDeleteEntry(combo.id)) return;
    showUndoToast(
      context,
      message: l10n.libraryDeletedCombo(combo.title),
      onUndo: () => lib.restoreSoftDeletedEntry(combo.id),
      onCommit: () => lib.commitSoftDeletedEntry(combo.id),
    );
  }

  void _askAgentToOrganizeInbox({PromptInboxItem? item}) {
    final vm = widget.viewModel;
    if (vm.inboxOrganizer.isOrganizing) {
      setState(() => _showOrganizerLogs = true);
      return;
    }
    setState(() => _showOrganizerLogs = true);
    unawaited(vm.inboxOrganizer.start(inboxItemId: item?.id));
  }

  void _inspectInboxItem(PromptInboxItem item) {
    unawaited(
      PromptInboxDetailDialog.show(
        context,
        controller: widget.viewModel.library,
        item: item,
        onOrganizeWithAgent: () => _askAgentToOrganizeInbox(item: item),
        onManualConvert: _manualConvertInboxItem,
      ),
    );
  }

  void _manualConvertInboxItem(PromptInboxItem item) {
    unawaited(
      PromptComboEditDialog.show(
        context,
        viewModel: widget.viewModel,
        initialEntry: PromptComboEntry(
          id: '',
          title: '',
          category: PromptComboCategories.other,
          prompt: item.prompt,
          negativePrompt: item.negativePrompt,
          characterPrompts: item.characterPrompts,
          previewImagePath: item.imagePath,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
        ),
      ),
    );
  }

  void _deleteInboxItem(PromptInboxItem item) {
    final lib = widget.viewModel.library;
    if (!lib.softDeleteInboxItem(item.id)) return;
    showUndoToast(
      context,
      message: context.l10n.libraryInboxDeleted,
      onUndo: () => lib.restoreSoftDeletedInboxItem(item.id),
      onCommit: () => lib.commitSoftDeletedInboxItem(item.id),
    );
  }

  Future<void> _confirmClearInbox(int count) async {
    final l10n = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: l10n.libraryInboxClearConfirmTitle,
      message: l10n.libraryInboxClearConfirmMessage(count),
      confirmLabel: l10n.clear,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (ok == true) {
      await widget.viewModel.library.clearInbox();
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryInboxCleared,
        tone: AppToastTone.info,
        duration: AppToastDurations.brief,
      );
    }
  }

  List<PromptInboxItem> _filterInboxItems(List<PromptInboxItem> items) {
    final sourceChanged = !identical(_cachedInboxSourceRef, items);
    if (!sourceChanged && _cachedInboxQuery == _searchQuery) {
      return _cachedFilteredInbox;
    }
    if (sourceChanged) {
      _pruneInboxMeasuredHeights(items);
    }
    final q = _searchQuery.toLowerCase();
    final filtered = q.isEmpty
        ? items
        : items
              .where((item) {
                if (item.prompt.toLowerCase().contains(q)) return true;
                if (item.negativePrompt.toLowerCase().contains(q)) return true;
                if (item.note?.toLowerCase().contains(q) == true) return true;
                return item.characterPrompts.any(
                  (c) =>
                      c.name.toLowerCase().contains(q) ||
                      c.prompt.toLowerCase().contains(q) ||
                      c.negativePrompt.toLowerCase().contains(q),
                );
              })
              .toList(growable: false);
    _cachedInboxSourceRef = items;
    _cachedInboxQuery = _searchQuery;
    _cachedFilteredInbox = filtered;
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TickerMode.valuesOf(context).enabled
          ? widget.viewModel.promptLibraryNotifier
          : _emptyListenable,
      builder: (context, _) {
        final colors = context.colors;
        final allEntries = widget.viewModel.library.entries;
        final allInboxItems = widget.viewModel.library.inboxItems;
        _ensureDerivedData(allEntries);
        final categories = _cachedCategories;
        final counts = _cachedCategoryCounts;
        final filtered = _cachedFilteredEntries;
        final filteredInbox = _isInboxSelected
            ? _filterInboxItems(allInboxItems)
            : const <PromptInboxItem>[];
        final showSeriesBanner =
            !_isInboxSelected && _activeSeriesFilter != null;
        if (showSeriesBanner) {
          _lastSeriesBannerName = _activeSeriesFilter!;
          _lastSeriesBannerCount = resolveSeriesEntries(
            _activeSeriesFilter!,
            allEntries,
          ).length;
        }

        final libraryBody = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.topHeaderInset > 0)
              SizedBox(height: widget.topHeaderInset),
            // 1. 开放式顶栏与内联分类筛选 (同一画布，零分隔线、零套壳)
            _buildHeader(context, allEntries.length),
            _buildCategoryBar(
              context,
              categories,
              counts,
              inboxCount: allInboxItems.length,
            ),
            AppPanelReveal(
              visible: showSeriesBanner,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: _lastSeriesBannerName != null
                  ? _buildActiveSeriesBanner(
                      context,
                      _lastSeriesBannerName!,
                      _lastSeriesBannerCount,
                    )
                  : const SizedBox.shrink(),
            ),
            AppPanelReveal(
              visible: _isInboxSelected,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: _buildInboxToolbar(context, allInboxItems.length),
            ),
            _buildOrganizerStatusOrLogs(context),

            // 搜索与分类栏固定，画廊在实际滚动边缘渐隐。
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _isInboxSelected
                      ? (filteredInbox.isEmpty
                            ? () {
                                _isVirtualizationActive = false;
                                return _buildInboxEmptyState(
                                  context,
                                  allInboxItems.isEmpty,
                                );
                              }()
                            : _buildInboxMasonryGallery(filteredInbox))
                      : (filtered.isEmpty
                            ? () {
                                _isVirtualizationActive = false;
                                return _buildEmptyState(
                                  context,
                                  allEntries.isEmpty,
                                );
                              }()
                            : _buildMasonryGallery(filtered)),
                  if (widget.compact || widget.topHeaderInset > 0)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AppEdgeScrim.smooth(
                        side: AppEdgeScrimSide.top,
                        height: AppEdgeScrim.heightXs,
                        scrimColor: colors.canvasBackground,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );

        if (widget.compact) {
          return ColoredBox(color: colors.canvasBackground, child: libraryBody);
        }

        return Padding(
          padding: widget.connectedLeft
              ? const EdgeInsets.fromLTRB(
                  0,
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.sm,
                )
              : const EdgeInsets.all(AppSpacing.sm),
          child: StudioWorkspacePanel(
            roundLeft: !widget.connectedLeft,
            child: libraryBody,
          ),
        );
      },
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);
}

/// 词库 JSON 导入弹窗：弹窗内校验并执行导入，格式出错时保留输入内容便于直接修正。
class _PromptLibraryImportDialog extends StatefulWidget {
  final Future<int> Function(String rawJson) onImport;

  const _PromptLibraryImportDialog({required this.onImport});

  @override
  State<_PromptLibraryImportDialog> createState() =>
      _PromptLibraryImportDialogState();
}

class _PromptLibraryImportDialogState
    extends State<_PromptLibraryImportDialog> {
  final TextEditingController _controller = TextEditingController();
  final AppErrorShakeController _shakeController = AppErrorShakeController();
  bool _importing = false;
  String? _errorText;

  @override
  void dispose() {
    _shakeController.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_importing) return;
    final l10n = context.l10n;
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _errorText = l10n.commonRequiredInput);
      _shakeController.shake();
      return;
    }
    setState(() {
      _importing = true;
      _errorText = null;
    });
    try {
      final count = await widget.onImport(text);
      if (!mounted) return;
      Navigator.of(context).pop(count);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _errorText = l10n.libraryImportFailed(e.toString());
      });
      _shakeController.shake();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return AppDialogScaffold(
      title: l10n.libraryImportDialogTitle,
      width: 500,
      minimalChrome: true,
      barrierDismissible: !_importing,
      onClose: _importing ? null : () => Navigator.of(context).pop(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.mdLg,
        ),
        child: AppErrorShake(
          controller: _shakeController,
          child: AppTextField(
            controller: _controller,
            enabled: !_importing,
            minLines: 5,
            maxLines: 10,
            monospace: true,
            hintText: '[{"title": "...", "prompt": "..."}]',
            errorText: _errorText,
            errorMaxLines: 3,
            contentPadding: const EdgeInsets.all(AppSpacing.md),
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
          ),
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          variant: AppActionButtonVariant.ghost,
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.import,
          variant: AppActionButtonVariant.primary,
          isLoading: _importing,
          onPressed: _importing ? null : _submit,
        ),
      ],
    );
  }
}

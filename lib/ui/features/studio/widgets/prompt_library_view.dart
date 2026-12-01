import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../data/models/prompt_library_models.dart';
import '../../../../data/models/prompt_library_sync_models.dart';
import '../../../../data/services/prompt_image_probe.dart';
import '../../../../data/services/prompt_library_mention.dart';
import '../../../../data/services/prompt_library_search.dart';
import '../../../core/context_l10n.dart';
import '../../../core/l10n/model_label_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_dialog_scaffold.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_search_field.dart';
import '../../../core/widgets/app_segmented_controls.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/context_menu.dart';
import '../../../core/widgets/smooth_scroll_controller.dart';
import '../../settings/widgets/settings_shared.dart';
import '../view_models/studio_view_model.dart';
import 'prompt_combo_apply_dialog.dart';
import 'prompt_combo_card.dart';
import 'prompt_combo_edit_dialog.dart';
import 'prompt_inbox_card.dart';
import 'prompt_inbox_detail_dialog.dart';
import 'prompt_inbox_organizer_panel.dart';
import 'prompt_library_sync_dialog.dart';
import 'prompt_series_widgets.dart';
import 'studio_shared.dart';

/// 词库全屏沉浸式管理器视图：
/// 单一开放画布 + 顶部内联分类筛选 + 原始比例瀑布流，彻底消除冗余框与分割线。
class PromptLibraryView extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onClose;
  final VoidCallback? onSentToChat;
  final bool connectedLeft;
  final VoidCallback? onExpandSidebar;

  /// 窄屏移动端紧凑模式：贴边全屏画布、合并顶部工具条并与双列高密度瀑布流协同。
  final bool compact;

  const PromptLibraryView({
    super.key,
    required this.viewModel,
    this.onClose,
    this.onSentToChat,
    this.connectedLeft = false,
    this.onExpandSidebar,
    this.compact = false,
  });

  @override
  State<PromptLibraryView> createState() => _PromptLibraryViewState();
}

class _PromptLibraryViewState extends State<PromptLibraryView> {
  static const String _inboxCategorySentinel = '__inbox__';

  final TextEditingController _searchController = TextEditingController();
  late final SmoothWheelScrollController _gridScrollController;
  final ValueNotifier<int> _scrollBucket = ValueNotifier<int>(0);

  String _selectedCategory = '全部';
  String _searchQuery = '';
  bool _showOrganizerLogs = false;
  bool _groupBySeries = true;
  String? _activeSeriesFilter;

  bool get _isInboxSelected => _selectedCategory == _inboxCategorySentinel;

  // 派生状态缓存：避免每次 build 对全量词库重复统计与过滤
  List<PromptComboEntry>? _cachedSourceEntries;
  String? _cachedCategoryFilter;
  String? _cachedQueryFilter;
  String? _cachedSeriesFilter;
  PromptLibrarySortMode? _cachedSortMode;
  List<String> _cachedCategories = const [];
  Map<String, int> _cachedCategoryCounts = const {};
  List<PromptComboEntry> _cachedFilteredEntries = const [];

  @override
  void initState() {
    super.initState();
    _gridScrollController = SmoothWheelScrollController()
      ..addListener(_onGridScrolled);
    _searchController.addListener(_onSearchControllerChanged);
  }

  void _onGridScrolled() {
    if (!_gridScrollController.hasClients) return;
    final nextBucket = (_gridScrollController.offset / 320.0).floor();
    if (nextBucket != _scrollBucket.value) {
      _scrollBucket.value = nextBucket;
    }
  }

  void _onSearchControllerChanged() {
    final q = _searchController.text.trim();
    if (q != _searchQuery) {
      setState(() => _searchQuery = q);
    }
  }

  @override
  void dispose() {
    _gridScrollController.removeListener(_onGridScrolled);
    _gridScrollController.dispose();
    _scrollBucket.dispose();
    _searchController.removeListener(_onSearchControllerChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _ensureDerivedData(List<PromptComboEntry> entries) {
    final entriesChanged = !identical(_cachedSourceEntries, entries);
    if (entriesChanged) {
      final counts = <String, int>{'全部': entries.length};
      final catSet = <String>{'全部', ...PromptComboCategories.defaults};
      for (final entry in entries) {
        final cat = entry.category.trim();
        if (cat.isNotEmpty) {
          catSet.add(cat);
          counts[cat] = (counts[cat] ?? 0) + 1;
        }
      }
      _cachedCategories = catSet.toList(growable: false);
      _cachedCategoryCounts = counts;
    }

    final sortMode = widget.viewModel.promptLibrarySortMode;
    if (entriesChanged ||
        _cachedCategoryFilter != _selectedCategory ||
        _cachedQueryFilter != _searchQuery ||
        _cachedSeriesFilter != _activeSeriesFilter ||
        _cachedSortMode != sortMode) {
      final q = _searchQuery.trim();
      final filterByCategory = _selectedCategory != '全部';
      final filterByQuery = q.isNotEmpty;
      final filterBySeries =
          _activeSeriesFilter != null && _activeSeriesFilter!.trim().isNotEmpty;

      List<PromptComboEntry> filtered;
      if (!filterByCategory && !filterByQuery && !filterBySeries) {
        filtered = entries;
      } else {
        filtered = PromptLibrarySearchService.searchEntries(
          entries,
          query: q,
          category: filterByCategory ? _selectedCategory : '',
          series: filterBySeries ? _activeSeriesFilter! : '',
        ).map((hit) => hit.entry).toList(growable: false);
      }

      // 搜索词非空且处于默认排序时保留相关性排位；其余情况按用户选定排序方式重排
      final keepSearchRelevance =
          filterByQuery && sortMode == PromptLibrarySortMode.newest;
      _cachedFilteredEntries = keepSearchRelevance
          ? filtered
          : PromptLibrarySearchService.sortEntries(filtered, sortMode);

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
      final jsonStr = await widget.viewModel.exportPromptLibraryJson();
      await Clipboard.setData(ClipboardData(text: jsonStr));
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryExportCopied,
        tone: AppToastTone.success,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryExportFailed(e.toString()),
        tone: AppToastTone.error,
        duration: const Duration(seconds: 2),
      );
    }
  }

  Future<void> _handleImport() async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    try {
      final result = await AppDialogScaffold.show<bool>(
        context: context,
        builder: (ctx) => AppDialogScaffold(
          title: l10n.libraryImportDialogTitle,
          width: 480,
          minimalChrome: true,
          body: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
            child: TextField(
              controller: controller,
              maxLines: 6,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: ctx.colors.textPrimary,
              ),
              decoration: settingsSoftInputDecoration(
                ctx,
                hintText: '[{"title": "...", "prompt": "..."}]',
                contentPadding: const EdgeInsets.all(12),
              ),
            ),
          ),
          actions: [
            AppActionButton(
              label: l10n.cancel,
              variant: AppActionButtonVariant.ghost,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            const SizedBox(width: 8),
            AppActionButton(
              label: l10n.import,
              variant: AppActionButtonVariant.primary,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );

      final text = controller.text.trim();
      if (result == true && text.isNotEmpty) {
        try {
          final count = await widget.viewModel.importPromptLibraryJson(text);
          if (!mounted) return;
          showAppToast(
            context,
            message: l10n.libraryImportSuccess(count),
            tone: AppToastTone.success,
            duration: const Duration(seconds: 2),
          );
        } catch (e) {
          if (!mounted) return;
          showAppToast(
            context,
            message: l10n.libraryImportFailed(e.toString()),
            tone: AppToastTone.error,
            duration: const Duration(seconds: 2),
          );
        }
      }
    } finally {
      controller.dispose();
    }
  }

  void _applyCombo(
    PromptComboEntry combo, {
    bool replace = false,
    bool asCharacter = false,
  }) {
    final l10n = context.l10n;
    widget.viewModel.applyPromptCombo(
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
      duration: const Duration(milliseconds: 1400),
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  void _applyStyleCombo(PromptComboEntry combo, {required bool replace}) {
    final l10n = context.l10n;
    widget.viewModel.applyPromptCombo(
      combo,
      replace: replace,
      asStyle: true,
    );
    showAppToast(
      context,
      message: l10n.libraryApplyStyleSuccess(combo.title),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1400),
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
        combo.preciseReferences.length +
        combo.vibeReferences.length;
    if (!combo.hasPromptText && totalParts == 1) {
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

    final outcome = await widget.viewModel.applyPromptComboSelective(
      combo,
      applyPrompt: selection.applyPrompt,
      replacePrompt: selection.replacePrompt,
      asCharacter: selection.asCharacter,
      asStyle: selection.asStyle,
      applyPreciseReferences: selection.selectedPreciseRefIds.isNotEmpty,
      applyVibeReferences: selection.selectedVibeRefIds.isNotEmpty,
      replaceReferences: selection.replaceReferences,
      selectedPreciseRefIds: selection.selectedPreciseRefIds,
      selectedVibeRefIds: selection.selectedVibeRefIds,
    );
    if (!mounted) return;

    final parts = <String>[
      if (outcome.appliedPrompt) l10n.librarySelectiveApplyPromptSection,
      if (outcome.appliedPreciseCount > 0)
        l10n.libraryCardPreciseRefBadge(outcome.appliedPreciseCount),
      if (outcome.appliedVibeCount > 0)
        l10n.libraryCardVibeBadge(outcome.appliedVibeCount),
    ];
    if (parts.isEmpty) return;

    showAppToast(
      context,
      message: l10n.librarySelectiveApplySuccess(combo.title, parts.join(' + ')),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1600),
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
    final outcome = await widget.viewModel.applyPromptComboSelective(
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
        duration: const Duration(milliseconds: 1600),
      );
      return;
    }
    showAppToast(
      context,
      message: l10n.librarySelectiveApplySuccess(combo.title, parts.join(' + ')),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1600),
      actionLabel: widget.onClose != null
          ? l10n.libraryReturnToWorkbench
          : null,
      onAction: widget.onClose,
    );
  }

  void _sendComboToAgent(PromptComboEntry combo) {
    final l10n = context.l10n;
    widget.viewModel.insertComboToChatInput(combo);
    showAppToast(
      context,
      message: l10n.librarySentComboToAgent(combo.title),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1400),
    );
    (widget.onSentToChat ?? widget.onClose)?.call();
  }

  void _sendSeriesToAgent(String seriesName) {
    final clean = seriesName.trim();
    if (clean.isEmpty) return;
    final l10n = context.l10n;
    widget.viewModel.insertSeriesToChatInput(clean);
    showAppToast(
      context,
      message: l10n.librarySentSeriesToAgent(clean),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1400),
    );
    (widget.onSentToChat ?? widget.onClose)?.call();
  }

  void _openSeries(String seriesName) {
    final clean = seriesName.trim();
    if (clean.isEmpty) return;
    setState(() {
      _activeSeriesFilter = clean;
      if (_isInboxSelected) _selectedCategory = '全部';
    });
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  Future<void> _assignSingleEntryToSeries(PromptComboEntry combo) async {
    final l10n = context.l10n;
    final result = await PromptSeriesAssignDialog.show(
      context,
      allEntries: widget.viewModel.promptLibraryEntries,
      initialSeriesName: combo.series,
      initialSelectedIds: {combo.id},
      singleEntryMode: true,
    );
    if (result == null || !mounted) return;
    if (result.seriesName.isEmpty) {
      await widget.viewModel.assignPromptCombosToSeries([combo.id], '');
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.librarySeriesRemovedToast,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }
    await widget.viewModel.assignPromptCombosToSeries([combo.id], result.seriesName);
    if (!mounted) return;
    showAppToast(
      context,
      message: l10n.librarySeriesUpdatedToast(result.seriesName),
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1400),
    );
  }

  Future<void> _manageSeriesMembers({String initialSeriesName = ''}) async {
    final l10n = context.l10n;
    final allEntries = widget.viewModel.promptLibraryEntries;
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
      await widget.viewModel.assignPromptCombosToSeries(result.removedIds, '');
    }
    if (result.selectedIds.isNotEmpty && result.seriesName.isNotEmpty) {
      await widget.viewModel.assignPromptCombosToSeries(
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
      duration: const Duration(milliseconds: 1400),
    );
  }

  Future<void> _renameSeries(String oldName) async {
    final l10n = context.l10n;
    final controller = TextEditingController(text: oldName);
    try {
      final confirmed = await AppDialogScaffold.show<bool>(
        context: context,
        builder: (ctx) => AppDialogScaffold(
          title: l10n.libraryMenuRenameSeries,
          width: 400,
          minimalChrome: true,
          body: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
            child: TextField(
              controller: controller,
              autofocus: true,
              style: TextStyle(fontSize: 13, color: ctx.colors.textPrimary),
              decoration: settingsSoftInputDecoration(
                ctx,
                hintText: l10n.librarySeriesNameHint,
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(true),
            ),
          ),
          actions: [
            AppActionButton(
              label: l10n.cancel,
              variant: AppActionButtonVariant.ghost,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            const SizedBox(width: 8),
            AppActionButton(
              label: l10n.save,
              variant: AppActionButtonVariant.primary,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      final nextName = controller.text.trim();
      if (confirmed == true && nextName.isNotEmpty && nextName != oldName) {
        await widget.viewModel.renamePromptLibrarySeries(oldName, nextName);
        if (!mounted) return;
        if (_activeSeriesFilter?.toLowerCase() == oldName.toLowerCase()) {
          setState(() => _activeSeriesFilter = nextName);
        }
        showAppToast(
          context,
          message: l10n.librarySeriesUpdatedToast(nextName),
          tone: AppToastTone.success,
          duration: const Duration(milliseconds: 1400),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _confirmDissolveSeries(String seriesName) async {
    final l10n = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: l10n.librarySeriesDissolveConfirmTitle,
      message: l10n.librarySeriesDissolveConfirmMessage(seriesName),
      confirmLabel: l10n.libraryMenuDissolveSeries,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (ok == true) {
      await widget.viewModel.renamePromptLibrarySeries(seriesName, '');
      if (!mounted) return;
      if (_activeSeriesFilter?.toLowerCase() == seriesName.toLowerCase()) {
        setState(() => _activeSeriesFilter = null);
      }
      showAppToast(
        context,
        message: l10n.librarySeriesDissolvedToast(seriesName),
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1400),
      );
    }
  }

  Future<void> _handleSync(PromptLibrarySyncMode mode) async {
    final vm = widget.viewModel;
    if (!vm.promptLibrarySyncConfig.isConfigured) {
      await PromptLibrarySyncDialog.show(context, viewModel: vm);
      return;
    }
    if (vm.isSyncingPromptLibrary) return;

    final confirmed = await confirmPromptLibrarySyncMode(context, mode);
    if (!confirmed || !mounted) return;

    final l10n = context.l10n;
    try {
      final result = await vm.syncPromptLibrary(mode: mode);
      if (!mounted) return;
      showAppToast(
        context,
        message: formatPromptLibrarySyncSummary(l10n, result),
        tone: AppToastTone.success,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.librarySyncFailed(e.toString()),
        tone: AppToastTone.error,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> _confirmDelete(PromptComboEntry combo) async {
    final l10n = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: l10n.libraryDeleteDialogTitle,
      message: l10n.libraryDeleteDialogMessage(combo.title),
      confirmLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );

    if (ok == true) {
      await widget.viewModel.deletePromptCombo(combo.id);
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryDeletedCombo(combo.title),
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1200),
      );
    }
  }

  void _askAgentToOrganizeInbox({PromptInboxItem? item}) {
    final vm = widget.viewModel;
    if (vm.isOrganizingInbox) {
      setState(() => _showOrganizerLogs = true);
      return;
    }
    setState(() => _showOrganizerLogs = true);
    vm.startBackgroundInboxOrganizer(inboxItemId: item?.id);
  }

  void _inspectInboxItem(PromptInboxItem item) {
    PromptInboxDetailDialog.show(
      context,
      viewModel: widget.viewModel,
      item: item,
      onOrganizeWithAgent: () => _askAgentToOrganizeInbox(item: item),
      onManualConvert: _manualConvertInboxItem,
    );
  }

  void _manualConvertInboxItem(PromptInboxItem item) {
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
    );
  }

  Future<void> _deleteInboxItem(PromptInboxItem item) async {
    await widget.viewModel.deletePromptInboxItem(item.id);
    if (!mounted) return;
    showAppToast(
      context,
      message: context.l10n.libraryInboxDeleted,
      tone: AppToastTone.info,
      duration: const Duration(milliseconds: 1200),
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
      await widget.viewModel.clearPromptInbox();
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.libraryInboxCleared,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1400),
      );
    }
  }

  List<PromptInboxItem> _filterInboxItems(List<PromptInboxItem> items) {
    final q = _searchQuery.toLowerCase();
    if (q.isEmpty) return items;
    return items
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
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (TickerMode.valuesOf(context).enabled)
          widget.viewModel.promptLibraryNotifier,
      ]),
      builder: (context, _) {
        final colors = context.colors;
        final allEntries = widget.viewModel.promptLibraryEntries;
        final allInboxItems = widget.viewModel.promptInboxItems;
        _ensureDerivedData(allEntries);
        final categories = _cachedCategories;
        final counts = _cachedCategoryCounts;
        final filtered = _cachedFilteredEntries;
        final filteredInbox = _isInboxSelected
            ? _filterInboxItems(allInboxItems)
            : const <PromptInboxItem>[];

        return Container(
          margin: widget.compact
              ? EdgeInsets.zero
              : (widget.connectedLeft
                    ? const EdgeInsets.fromLTRB(0, 8, 8, 8)
                    : const EdgeInsets.all(8)),
          decoration: widget.compact
              ? BoxDecoration(color: colors.canvasBackground)
              : ShapeDecoration(
                  color: colors.canvasBackground,
                  shape: StudioPanelShapeBorder(
                    outerSide: BorderSide(color: colors.borderDefault),
                    radius: AppRadius.lg,
                    roundLeft: !widget.connectedLeft,
                    roundRight: true,
                  ),
                ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 开放式顶栏与内联分类筛选 (同一画布，零分隔线、零套壳)
              _buildHeader(context, allEntries.length),
              _buildCategoryBar(
                context,
                categories,
                counts,
                inboxCount: allInboxItems.length,
              ),
              if (!_isInboxSelected && _activeSeriesFilter != null)
                _buildActiveSeriesBanner(
                  context,
                  _activeSeriesFilter!,
                  resolveSeriesEntries(_activeSeriesFilter!, allEntries).length,
                ),
              if (_isInboxSelected)
                _buildInboxToolbar(context, allInboxItems.length),
              _buildOrganizerStatusOrLogs(context),

              // 2. 瀑布流画廊主体
              Expanded(
                child: _isInboxSelected
                    ? (filteredInbox.isEmpty
                          ? _buildInboxEmptyState(
                              context,
                              allInboxItems.isEmpty,
                            )
                          : _buildInboxMasonryGallery(filteredInbox))
                    : (filtered.isEmpty
                          ? _buildEmptyState(context, allEntries.isEmpty)
                          : _buildMasonryGallery(filtered, allEntries)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, int totalCount) {
    final colors = context.colors;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;

        final title = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onExpandSidebar != null) ...[
              AppIconButton(
                key: const Key('library_expand_sidebar_button'),
                icon: Icons.keyboard_double_arrow_right_rounded,
                size: 30,
                iconSize: 17,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.sidebarExpandTooltip,
                onPressed: widget.onExpandSidebar,
              ),
              const SizedBox(width: 2),
            ],
            if (widget.onClose != null) ...[
              _buildCloseButton(context, compact: isNarrow),
              const SizedBox(width: 4),
            ],
            Icon(
              Icons.collections_bookmark_outlined,
              size: 18,
              color: colors.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l10n.tabLibrary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$totalCount',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.textMuted,
              ),
            ),
          ],
        );

        final searchField = AppSearchField(
          controller: _searchController,
          hintText: l10n.librarySearchHint,
          debounceDuration: const Duration(milliseconds: 150),
          onChanged: (val) {
            final q = val.trim();
            if (q != _searchQuery) {
              setState(() => _searchQuery = q);
            }
          },
          onClear: () {
            setState(() => _searchQuery = '');
          },
        );

        // 移动端紧凑壳层：顶部栏已展示「词库」标题，此处合并为单行搜索+操作条释放纵向空间
        if (widget.compact) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              children: [
                if (widget.onExpandSidebar != null) ...[
                  AppIconButton(
                    key: const Key('library_expand_sidebar_button'),
                    icon: Icons.keyboard_double_arrow_right_rounded,
                    size: 30,
                    iconSize: 17,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.sidebarExpandTooltip,
                    onPressed: widget.onExpandSidebar,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(child: SizedBox(height: 34, child: searchField)),
                const SizedBox(width: 6),
                _buildSortControl(context, compact: true),
                _buildGroupSeriesToggleButton(context, compact: true),
                _buildOrganizerLogToggleButton(context, compact: true),
                _buildSyncButton(context, compact: true),
                const SizedBox(width: 6),
                _buildManageMenu(context, compact: true),
                const SizedBox(width: 6),
                _buildNewComboButton(context, compact: true),
              ],
            ),
          );
        }

        if (isNarrow) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: title),
                    _buildSortControl(context, compact: true),
                    _buildGroupSeriesToggleButton(context, compact: true),
                    _buildOrganizerLogToggleButton(context, compact: true),
                    _buildSyncButton(context, compact: true),
                    const SizedBox(width: 6),
                    _buildManageMenu(context, compact: true),
                    const SizedBox(width: 6),
                    _buildNewComboButton(context, compact: true),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(height: 34, child: searchField),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Row(
            children: [
              Expanded(child: title),
              const SizedBox(width: 16),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: SizedBox(height: 34, child: searchField),
                ),
              ),
              const SizedBox(width: 10),
              _buildSortControl(context, compact: false),
              _buildGroupSeriesToggleButton(context, compact: false),
              _buildOrganizerLogToggleButton(context, compact: false),
              _buildSyncButton(context, compact: false),
              const SizedBox(width: 8),
              _buildManageMenu(context, compact: false),
              const SizedBox(width: 8),
              _buildNewComboButton(context, compact: false),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCategoryBar(
    BuildContext context,
    List<String> categories,
    Map<String, int> counts, {
    required int inboxCount,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return Padding(
          padding: isNarrow
              ? const EdgeInsets.fromLTRB(10, 0, 10, 6)
              : const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: AppSegmentedPillBar<String>(
            scrollable: true,
            variant: AppPillVariant.soft,
            spacing: isNarrow ? 4.0 : 6.0,
            itemPadding: isNarrow
                ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            selectedValue: _selectedCategory,
            onValueChanged: (cat) {
              setState(() {
                _selectedCategory = cat;
                if (cat == _inboxCategorySentinel) {
                  _activeSeriesFilter = null;
                }
              });
              if (_gridScrollController.hasClients) {
                _gridScrollController.jumpTo(0);
              }
            },
            items: [
              if (categories.isNotEmpty)
                AppSegmentedItem<String>(
                  value: categories.first,
                  label: comboCategoryLabelOf(l10n, categories.first),
                  tooltip: comboCategoryLabelOf(l10n, categories.first),
                  icon: _getCategoryIcon(categories.first),
                  badgeLabel: '${counts[categories.first] ?? 0}',
                ),
              AppSegmentedItem<String>(
                value: _inboxCategorySentinel,
                label: l10n.libraryCategoryInbox,
                tooltip: l10n.libraryCategoryInbox,
                icon: Icons.inbox_outlined,
                activeColor: colors.warning,
                badgeLabel: '$inboxCount',
              ),
              for (final cat in categories.skip(1))
                AppSegmentedItem<String>(
                  value: cat,
                  label: comboCategoryLabelOf(l10n, cat),
                  tooltip: comboCategoryLabelOf(l10n, cat),
                  icon: _getCategoryIcon(cat),
                  activeColor: PromptComboEntry.isCharacterCategory(cat)
                      ? colors.error
                      : null,
                  badgeLabel: '${counts[cat] ?? 0}',
                ),
            ],
          ),
        );
      },
    );
  }

  /// 进入某系列钻取后的顶部面包屑与快捷操作条
  Widget _buildActiveSeriesBanner(
    BuildContext context,
    String seriesName,
    int memberCount,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return Container(
          margin: isNarrow
              ? const EdgeInsets.fromLTRB(10, 0, 10, 8)
              : const EdgeInsets.fromLTRB(20, 0, 20, 10),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppActionButton(
                    icon: Icons.arrow_back_rounded,
                    iconSize: 14,
                    label: l10n.librarySeriesAllBack,
                    variant: AppActionButtonVariant.ghost,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onPressed: () {
                      setState(() => _activeSeriesFilter = null);
                      if (_gridScrollController.hasClients) {
                        _gridScrollController.jumpTo(0);
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.layers_outlined, size: 15, color: colors.primary),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      seriesName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.librarySeriesCountBadge(memberCount),
                    style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  AppActionButton(
                    icon: Icons.chat_bubble_outline_rounded,
                    iconSize: 14,
                    label: l10n.libraryMenuSendToAgent,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    onPressed: () => _sendSeriesToAgent(seriesName),
                  ),
                  AppActionButton(
                    icon: Icons.playlist_add_rounded,
                    iconSize: 15,
                    label: l10n.librarySeriesAddMembers,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    onPressed: () =>
                        _manageSeriesMembers(initialSeriesName: seriesName),
                  ),
                  AppIconButton(
                    icon: Icons.drive_file_rename_outline_rounded,
                    size: 28,
                    iconSize: 15,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.libraryMenuRenameSeries,
                    onPressed: () => _renameSeries(seriesName),
                  ),
                  AppIconButton(
                    icon: Icons.link_off_rounded,
                    size: 28,
                    iconSize: 15,
                    iconColor: colors.error,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.libraryMenuDissolveSeries,
                    onPressed: () => _confirmDissolveSeries(seriesName),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  String _sortModeLabel(BuildContext context, PromptLibrarySortMode mode) {
    final l10n = context.l10n;
    return switch (mode) {
      PromptLibrarySortMode.newest => l10n.librarySortNewest,
      PromptLibrarySortMode.oldest => l10n.librarySortOldest,
      PromptLibrarySortMode.recentlyUpdated => l10n.librarySortRecentlyUpdated,
      PromptLibrarySortMode.favoriteFirst => l10n.librarySortFavoriteFirst,
      PromptLibrarySortMode.titleAsc => l10n.librarySortTitleAsc,
      PromptLibrarySortMode.titleDesc => l10n.librarySortTitleDesc,
      PromptLibrarySortMode.category => l10n.librarySortCategory,
    };
  }

  IconData _sortModeIcon(PromptLibrarySortMode mode) {
    return switch (mode) {
      PromptLibrarySortMode.newest => Icons.schedule_rounded,
      PromptLibrarySortMode.oldest => Icons.history_rounded,
      PromptLibrarySortMode.recentlyUpdated => Icons.update_rounded,
      PromptLibrarySortMode.favoriteFirst => Icons.star_outline_rounded,
      PromptLibrarySortMode.titleAsc => Icons.sort_by_alpha_rounded,
      PromptLibrarySortMode.titleDesc => Icons.sort_by_alpha_rounded,
      PromptLibrarySortMode.category => Icons.category_outlined,
    };
  }

  void _selectSortMode(PromptLibrarySortMode mode) {
    widget.viewModel.setPromptLibrarySortMode(mode);
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  /// 词库排序选择器（宽屏下拉选择器，窄屏紧凑图标按钮弹出菜单）
  Widget _buildSortControl(BuildContext context, {required bool compact}) {
    if (_isInboxSelected) return const SizedBox.shrink();
    final l10n = context.l10n;
    final current = widget.viewModel.promptLibrarySortMode;

    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Builder(
          builder: (btnContext) {
            return AppIconButton(
              key: const Key('library_sort_button'),
              icon: Icons.swap_vert_rounded,
              size: 34,
              iconSize: 18,
              variant: current != PromptLibrarySortMode.newest
                  ? AppIconButtonVariant.primary
                  : AppIconButtonVariant.outlined,
              tooltip:
                  '${l10n.librarySortTooltip}：${_sortModeLabel(context, current)}',
              onPressed: () {
                final renderObj = btnContext.findRenderObject();
                if (renderObj is! RenderBox) return;
                final pos = renderObj.localToGlobal(
                  Offset(0, renderObj.size.height + 6),
                );
                showStudioContextMenu(
                  btnContext,
                  position: pos,
                  actions: [
                    for (final mode in PromptLibrarySortMode.values)
                      ContextMenuItem(
                        icon: mode == current
                            ? Icons.check_rounded
                            : _sortModeIcon(mode),
                        label: _sortModeLabel(context, mode),
                        onTap: () => _selectSortMode(mode),
                      ),
                  ],
                );
              },
            );
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: l10n.librarySortTooltip,
        child: SizedBox(
          height: 34,
          child: AppDropdown<PromptLibrarySortMode>(
            key: const Key('library_sort_dropdown'),
            value: current,
            variant: AppDropdownVariant.compact,
            isExpanded: false,
            searchable: false,
            menuWidth: 168,
            items: [
              for (final mode in PromptLibrarySortMode.values)
                AppDropdownItem<PromptLibrarySortMode>(
                  value: mode,
                  icon: _sortModeIcon(mode),
                  label: _sortModeLabel(context, mode),
                ),
            ],
            onChanged: _selectSortMode,
          ),
        ),
      ),
    );
  }

  /// 按系列收纳开关按钮
  Widget _buildGroupSeriesToggleButton(
    BuildContext context, {
    required bool compact,
  }) {
    if (_isInboxSelected) return const SizedBox.shrink();
    final l10n = context.l10n;
    final active = _groupBySeries && _activeSeriesFilter == null;
    return Padding(
      padding: EdgeInsets.only(right: compact ? 6 : 8),
      child: AppIconButton(
        key: const Key('library_group_series_toggle_button'),
        icon: Icons.layers_outlined,
        size: 34,
        iconSize: 17,
        variant: active
            ? AppIconButtonVariant.primary
            : AppIconButtonVariant.outlined,
        tooltip: l10n.libraryGroupBySeriesTooltip,
        onPressed: () {
          setState(() {
            if (_activeSeriesFilter != null) {
              _activeSeriesFilter = null;
              _groupBySeries = true;
            } else {
              _groupBySeries = !_groupBySeries;
            }
          });
        },
      ),
    );
  }

  Widget _buildOrganizerStatusOrLogs(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final colors = context.colors;
        final l10n = context.l10n;
        if (_showOrganizerLogs) {
          return PromptInboxOrganizerLogPanel(
            viewModel: vm,
            onClose: () => setState(() => _showOrganizerLogs = false),
          );
        }
        if (!vm.isOrganizingInbox) {
          return const SizedBox.shrink();
        }
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: colors.primaryTint.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  vm.inboxOrganizerStatus ?? l10n.libraryInboxRunningBanner,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppActionButton(
                icon: Icons.terminal_rounded,
                label: l10n.libraryInboxViewLogs,
                variant: AppActionButtonVariant.outlined,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                onPressed: () => setState(() => _showOrganizerLogs = true),
              ),
              const SizedBox(width: 6),
              AppActionButton(
                icon: Icons.stop_rounded,
                label: l10n.libraryInboxStopOrganizing,
                variant: AppActionButtonVariant.danger,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                onPressed: () => vm.abortInboxOrganizer(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInboxToolbar(BuildContext context, int inboxCount) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.isOrganizingInbox;
        final hasLogs = vm.hasInboxOrganizerLogs;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 600;
            return Padding(
              padding: isNarrow
                  ? const EdgeInsets.fromLTRB(10, 0, 10, 8)
                  : const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (running)
                    AppActionButton(
                      key: const Key('library_inbox_stop_button'),
                      icon: Icons.stop_rounded,
                      iconSize: 15,
                      label: l10n.libraryInboxStopOrganizing,
                      variant: AppActionButtonVariant.danger,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      onPressed: () => vm.abortInboxOrganizer(),
                    )
                  else
                    AppActionButton(
                      key: const Key('library_inbox_organize_all_button'),
                      icon: Icons.auto_awesome_outlined,
                      iconSize: 15,
                      label: l10n.libraryInboxAskAgentAll,
                      variant: AppActionButtonVariant.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      onPressed: inboxCount > 0
                          ? () => _askAgentToOrganizeInbox()
                          : null,
                    ),
                  AppActionButton(
                    key: const Key('library_inbox_organizer_settings_button'),
                    icon: Icons.tune_rounded,
                    iconSize: 15,
                    label: l10n.libraryInboxOrganizerSettings,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    onPressed: () => PromptInboxOrganizerSettingsDialog.show(
                      context,
                      viewModel: vm,
                    ),
                  ),
                  if (hasLogs || running)
                    AppActionButton(
                      key: const Key('library_inbox_toggle_logs_button'),
                      icon: Icons.terminal_rounded,
                      iconSize: 15,
                      label: _showOrganizerLogs
                          ? l10n.libraryInboxHideLogs
                          : l10n.libraryInboxViewLogs,
                      variant: AppActionButtonVariant.outlined,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      onPressed: () => setState(
                        () => _showOrganizerLogs = !_showOrganizerLogs,
                      ),
                    ),
                  if (inboxCount > 0)
                    AppActionButton(
                      key: const Key('library_inbox_clear_all_button'),
                      icon: Icons.delete_sweep_outlined,
                      iconSize: 15,
                      label: l10n.libraryInboxClearAll,
                      variant: AppActionButtonVariant.ghost,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      onPressed: running
                          ? null
                          : () => _confirmClearInbox(inboxCount),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 顶部全局整理日志开关（任意分类页均可收起或重开日志栏，不必切回待整理区）
  Widget _buildOrganizerLogToggleButton(
    BuildContext context, {
    required bool compact,
  }) {
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.isOrganizingInbox;
        final hasLogs = vm.hasInboxOrganizerLogs;
        if (!running && !hasLogs && !_showOrganizerLogs) {
          return const SizedBox.shrink();
        }
        final l10n = context.l10n;
        final label = _showOrganizerLogs
            ? l10n.libraryInboxHideLogs
            : l10n.libraryInboxViewLogs;

        if (compact) {
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: AppIconButton(
              key: const Key('library_header_toggle_logs_button'),
              icon: _showOrganizerLogs
                  ? Icons.expand_less_rounded
                  : Icons.terminal_rounded,
              size: 34,
              iconSize: 17,
              variant: _showOrganizerLogs
                  ? AppIconButtonVariant.primary
                  : AppIconButtonVariant.outlined,
              tooltip: label,
              onPressed: () =>
                  setState(() => _showOrganizerLogs = !_showOrganizerLogs),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SizedBox(
            height: 34,
            child: AppActionButton(
              key: const Key('library_header_toggle_logs_button'),
              icon: _showOrganizerLogs
                  ? Icons.expand_less_rounded
                  : Icons.terminal_rounded,
              iconSize: 15,
              label: label,
              variant: AppActionButtonVariant.outlined,
              isLoading: running && !_showOrganizerLogs,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              onPressed: () =>
                  setState(() => _showOrganizerLogs = !_showOrganizerLogs),
            ),
          ),
        );
      },
    );
  }

  /// 快捷云同步按钮 (已配置则触发双向合并，未配置则打开设置弹窗)
  Widget _buildSyncButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    final vm = widget.viewModel;
    final syncing = vm.isSyncingPromptLibrary;
    final stage = vm.promptSyncStage;
    final autoOn =
        vm.isPromptAutoSyncEnabled && vm.promptLibrarySyncConfig.isConfigured;
    final syncErr = vm.lastPromptSyncError;
    final tooltip = syncing
        ? (stage ?? l10n.librarySyncingLabel)
        : syncErr != null
        ? l10n.librarySyncFailed(syncErr)
        : autoOn
        ? '${l10n.librarySyncButton} (${l10n.librarySyncAutoBadge})'
        : l10n.librarySyncButton;

    if (compact) {
      return AppIconButton(
        key: const Key('library_cloud_sync_button'),
        icon: syncing ? Icons.sync_rounded : Icons.cloud_sync_outlined,
        size: 34,
        iconSize: 17,
        variant: AppIconButtonVariant.outlined,
        tooltip: tooltip,
        onPressed: syncing
            ? null
            : () => _handleSync(PromptLibrarySyncMode.merge),
      );
    }

    return Tooltip(
      message: tooltip,
      child: SizedBox(
        height: 34,
        child: AppActionButton(
          key: const Key('library_cloud_sync_button'),
          icon: Icons.cloud_sync_outlined,
          iconSize: 15,
          label: syncing ? l10n.librarySyncingLabel : l10n.librarySyncButton,
          variant: AppActionButtonVariant.outlined,
          isLoading: syncing,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
          onPressed: syncing
              ? null
              : () => _handleSync(PromptLibrarySyncMode.merge),
        ),
      ),
    );
  }

  /// 统一 Notion 风格管理弹出菜单 (导出 / 导入 / 云同步设置与恢复)
  Widget _buildManageMenu(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;

    void openMenu(BuildContext btnContext) {
      final renderObj = btnContext.findRenderObject();
      if (renderObj is! RenderBox) return;
      final bottomLeft = renderObj.localToGlobal(
        Offset(0, renderObj.size.height + 6),
      );
      showStudioContextMenu(
        btnContext,
        position: bottomLeft,
        actions: [
          ContextMenuItem(
            icon: Icons.layers_outlined,
            label: l10n.libraryMenuCreateSeries,
            onTap: () => _manageSeriesMembers(
              initialSeriesName: _activeSeriesFilter ?? '',
            ),
          ),
          const ContextMenuDivider(),
          ContextMenuItem(
            icon: Icons.tune_outlined,
            label: l10n.librarySyncSettingsMenu,
            onTap: () => PromptLibrarySyncDialog.show(
              context,
              viewModel: widget.viewModel,
            ),
          ),
          const ContextMenuDivider(),
          ContextMenuItem(
            icon: Icons.file_download_outlined,
            label: l10n.libraryExportJson,
            onTap: _handleExport,
          ),
          ContextMenuItem(
            icon: Icons.file_upload_outlined,
            label: l10n.libraryImportJson,
            onTap: _handleImport,
          ),
        ],
      );
    }

    return Builder(
      builder: (btnContext) {
        if (compact) {
          return AppIconButton(
            key: const Key('library_manage_menu_button'),
            icon: Icons.more_horiz_rounded,
            size: 34,
            iconSize: 18,
            variant: AppIconButtonVariant.outlined,
            tooltip: l10n.libraryDataManagement,
            onPressed: () => openMenu(btnContext),
          );
        }
        return Tooltip(
          message: l10n.libraryDataManagement,
          child: SizedBox(
            height: 34,
            child: AppActionButton(
              key: const Key('library_manage_menu_button'),
              icon: Icons.more_horiz_rounded,
              iconSize: 16,
              label: l10n.libraryManageButton,
              variant: AppActionButtonVariant.outlined,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
              onPressed: () => openMenu(btnContext),
            ),
          ),
        );
      },
    );
  }

  /// + 新建词组合
  Widget _buildNewComboButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    void openCreateDialog() => PromptComboEditDialog.show(
      context,
      viewModel: widget.viewModel,
      initialCategory:
          _selectedCategory != '全部' && !_isInboxSelected
          ? _selectedCategory
          : null,
      initialSeries: _activeSeriesFilter,
    );

    if (compact) {
      return AppIconButton(
        icon: Icons.add_rounded,
        size: 34,
        iconSize: 18,
        variant: AppIconButtonVariant.primary,
        tooltip: l10n.libraryNewCombo,
        onPressed: openCreateDialog,
      );
    }
    return SizedBox(
      height: 34,
      child: AppActionButton(
        icon: Icons.add_rounded,
        iconSize: 16,
        label: l10n.libraryNewCombo,
        variant: AppActionButtonVariant.primary,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 0),
        onPressed: openCreateDialog,
      ),
    );
  }

  /// 返回工作台
  Widget _buildCloseButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    if (compact) {
      return AppIconButton(
        key: const Key('library_close_button'),
        icon: Icons.arrow_back_rounded,
        size: 30,
        iconSize: 17,
        variant: AppIconButtonVariant.ghost,
        tooltip: l10n.libraryReturnToWorkbench,
        onPressed: widget.onClose,
      );
    }
    return Tooltip(
      message: l10n.libraryReturnToWorkbench,
      child: AppActionButton(
        key: const Key('library_close_button'),
        icon: Icons.arrow_back_rounded,
        iconSize: 15,
        label: l10n.libraryReturn,
        variant: AppActionButtonVariant.ghost,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        onPressed: widget.onClose,
      ),
    );
  }

  IconData _getCategoryIcon(String cat) {
    return switch (cat.trim().toLowerCase()) {
      '全部' || 'all' => Icons.apps_outlined,
      '角色' || 'character' => Icons.person_outline,
      '风格' || 'style' => Icons.palette_outlined,
      '服装' || 'attire' || 'clothing' => Icons.checkroom_outlined,
      '构图' || 'composition' => Icons.crop_free_outlined,
      '环境' || 'environment' || 'background' => Icons.landscape_outlined,
      '特效' || 'effect' || 'effects' => Icons.auto_awesome_outlined,
      _ => Icons.label_outline,
    };
  }

  int _resolveColumnCount(double usableWidth, {required bool isNarrow}) {
    if (!isNarrow) {
      return (usableWidth / 264.0).floor().clamp(1, 8);
    }
    if (usableWidth >= 480) return 3;
    if (usableWidth >= 280) return 2;
    return 1;
  }

  List<_GalleryCardItem> _buildGalleryItems(List<PromptComboEntry> entries) {
    if (!_groupBySeries || _activeSeriesFilter != null) {
      return [for (final e in entries) _GalleryCardItem.entry(e)];
    }

    // 统计当前过滤集内各系列的成员列表，2 项及以上的系列自动折叠为堆叠卡片，
    // 保留首次出现位置以维持用户的自然浏览顺序。
    final seriesBuckets = <String, List<PromptComboEntry>>{};
    final seriesNames = <String, String>{};
    for (final e in entries) {
      final raw = e.series.trim();
      if (raw.isEmpty) continue;
      final key = raw.toLowerCase();
      seriesNames.putIfAbsent(key, () => raw);
      seriesBuckets.putIfAbsent(key, () => <PromptComboEntry>[]).add(e);
    }

    final emittedSeries = <String>{};
    final items = <_GalleryCardItem>[];
    for (final e in entries) {
      final raw = e.series.trim();
      final key = raw.toLowerCase();
      final bucket = raw.isNotEmpty ? seriesBuckets[key] : null;
      if (bucket != null && bucket.length >= 2) {
        if (emittedSeries.add(key)) {
          items.add(
            _GalleryCardItem.series(
              PromptLibrarySeriesGroup(
                name: seriesNames[key]!,
                entries: List<PromptComboEntry>.unmodifiable(bucket),
              ),
            ),
          );
        }
      } else {
        items.add(_GalleryCardItem.entry(e));
      }
    }

    final sortMode = widget.viewModel.promptLibrarySortMode;
    final keepSearchRelevance =
        _searchQuery.trim().isNotEmpty &&
        sortMode == PromptLibrarySortMode.newest;
    if (!keepSearchRelevance && items.length > 1) {
      DateTime maxCreated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.createdAt)
                .reduce((a, b) => a.isAfter(b) ? a : b)
          : item.entry!.createdAt;
      DateTime minCreated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.createdAt)
                .reduce((a, b) => a.isBefore(b) ? a : b)
          : item.entry!.createdAt;
      DateTime maxUpdated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.updatedAt)
                .reduce((a, b) => a.isAfter(b) ? a : b)
          : item.entry!.updatedAt;
      bool hasFav(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries.any((e) => e.isFavorite)
          : item.entry!.isFavorite;
      String sortName(_GalleryCardItem item) =>
          (item.isSeries ? item.series!.name : item.entry!.title)
              .trim()
              .toLowerCase();
      int catRank(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => PromptLibrarySearchService.categorySortRank(e.category))
                .reduce((a, b) => a < b ? a : b)
          : PromptLibrarySearchService.categorySortRank(item.entry!.category);

      items.sort((a, b) {
        return switch (sortMode) {
          PromptLibrarySortMode.newest => maxCreated(b).compareTo(maxCreated(a)),
          PromptLibrarySortMode.oldest => minCreated(a).compareTo(minCreated(b)),
          PromptLibrarySortMode.recentlyUpdated =>
            maxUpdated(b).compareTo(maxUpdated(a)),
          PromptLibrarySortMode.favoriteFirst => () {
            final fa = hasFav(a);
            final fb = hasFav(b);
            if (fa != fb) return fa ? -1 : 1;
            return maxCreated(b).compareTo(maxCreated(a));
          }(),
          PromptLibrarySortMode.titleAsc => sortName(a).compareTo(sortName(b)),
          PromptLibrarySortMode.titleDesc => sortName(b).compareTo(sortName(a)),
          PromptLibrarySortMode.category => () {
            final ra = catRank(a);
            final rb = catRank(b);
            if (ra != rb) return ra.compareTo(rb);
            return maxCreated(b).compareTo(maxCreated(a));
          }(),
        };
      });
    }
    return items;
  }

  Widget _buildMasonryGallery(
    List<PromptComboEntry> entries,
    List<PromptComboEntry> allEntries,
  ) {
    final galleryItems = _buildGalleryItems(entries);
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = _resolveColumnCount(usableWidth, isNarrow: isNarrow);
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;

        // 按估算高度贪心分列，使瀑布流各列高度保持均衡
        final columns = List.generate(
          columnCount,
          (_) => <_MasonrySlot>[],
          growable: false,
        );
        final colHeights = List<double>.filled(columnCount, 0.0);

        for (final item in galleryItems) {
          var targetCol = 0;
          for (var c = 1; c < columnCount; c++) {
            if (colHeights[c] < colHeights[targetCol]) {
              targetCol = c;
            }
          }
          final topY = colHeights[targetCol];
          final estHeight = item.isSeries
              ? _estimateSeriesCardHeight(
                  item.series!,
                  columnWidth,
                  compact: isCompactCard,
                )
              : _estimateCardHeight(
                  item.entry!,
                  columnWidth,
                  compact: isCompactCard,
                );
          columns[targetCol].add(
            _MasonrySlot(
              item: item,
              topY: topY,
              bottomY: topY + estHeight,
            ),
          );
          colHeights[targetCol] = topY + estHeight + spacing;
        }

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;

        return SingleChildScrollView(
          controller: _gridScrollController,
          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20),
          child: ValueListenableBuilder<int>(
            valueListenable: _scrollBucket,
            builder: (context, bucket, _) {
              final approxOffset = bucket * 320.0;
              final visibleTop = approxOffset - 900.0;
              final visibleBottom = approxOffset + viewportH + 900.0;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c < columnCount; c++) ...[
                    if (c > 0) SizedBox(width: spacing),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < columns[c].length; i++) ...[
                            if (i > 0) SizedBox(height: spacing),
                            Builder(
                              builder: (context) {
                                final slot = columns[c][i];
                                final loadImage =
                                    slot.bottomY >= visibleTop &&
                                    slot.topY <= visibleBottom;
                                if (slot.item.isSeries) {
                                  final group = slot.item.series!;
                                  return RepaintBoundary(
                                    key: ValueKey('series_${group.name}'),
                                    child: PromptSeriesCard(
                                      group: group,
                                      compact: isCompactCard,
                                      loadImage: loadImage,
                                      onOpen: () => _openSeries(group.name),
                                      onSendToAgent: () =>
                                          _sendSeriesToAgent(group.name),
                                      onManageMembers: () =>
                                          _manageSeriesMembers(
                                            initialSeriesName: group.name,
                                          ),
                                      onRename: () => _renameSeries(group.name),
                                      onDissolve: () =>
                                          _confirmDissolveSeries(group.name),
                                    ),
                                  );
                                }
                                final entry = slot.item.entry!;
                                return RepaintBoundary(
                                  key: ValueKey(entry.id),
                                  child: PromptComboCard(
                                    combo: entry,
                                    linkedEntries: resolveLinkedLibraryEntries(
                                      entry,
                                      allEntries,
                                    ),
                                    onTapLinkedEntry: (linked) {
                                      PromptComboEditDialog.show(
                                        context,
                                        viewModel: widget.viewModel,
                                        initialEntry: linked,
                                      );
                                    },
                                    onTapSeries: entry.hasSeries
                                        ? () => _openSeries(entry.series)
                                        : null,
                                    onAssignSeries: () =>
                                        _assignSingleEntryToSeries(entry),
                                    compact: isCompactCard,
                                    loadImage: loadImage,
                                    onApply: (replace, asChar) => _applyCombo(
                                      entry,
                                      replace: replace,
                                      asCharacter: asChar,
                                    ),
                                    onApplyStyle: entry.isStyle
                                        ? (replace) => _applyStyleCombo(
                                            entry,
                                            replace: replace,
                                          )
                                        : null,
                                    onSelectiveApply: entry.hasReferenceGuides
                                        ? () => _handleSelectiveApply(entry)
                                        : null,
                                    onAddCharacterSelective:
                                        entry.isCharacter &&
                                            entry.hasReferenceGuides
                                        ? () => _handleSelectiveApply(
                                            entry,
                                            initialAsCharacter: true,
                                          )
                                        : null,
                                    onApplyPreciseRefsOnly:
                                        entry.hasPreciseReferences
                                        ? () => _applyReferencesOnly(
                                            entry,
                                            precise: true,
                                            vibe: false,
                                          )
                                        : null,
                                    onApplyVibesOnly: entry.hasVibeReferences
                                        ? () => _applyReferencesOnly(
                                            entry,
                                            precise: false,
                                            vibe: true,
                                          )
                                        : null,
                                    onSendToAgent: () =>
                                        _sendComboToAgent(entry),
                                    onEdit: () {
                                      PromptComboEditDialog.show(
                                        context,
                                        viewModel: widget.viewModel,
                                        initialEntry: entry,
                                      );
                                    },
                                    onDelete: () => _confirmDelete(entry),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  double _estimateSeriesCardHeight(
    PromptLibrarySeriesGroup group,
    double columnWidth, {
    required bool compact,
  }) {
    final hasPreview = group.previewImagePaths.any(
      (p) => !PromptImageProbe.isKnownMissing(p),
    );
    final textHeight = compact ? 116.0 : 112.0;
    return hasPreview ? (columnWidth * 0.75 + textHeight) : textHeight;
  }

  double _estimateCardHeight(
    PromptComboEntry entry,
    double columnWidth, {
    required bool compact,
  }) {
    final path = entry.previewImagePath?.trim();
    final refBonus =
        (entry.hasReferenceGuides || entry.hasSeries || entry.hasLinkedEntries)
        ? 22.0
        : 0.0;
    final textSectionHeight = (compact ? 108.0 : 96.0) + refBonus;
    if (path == null || path.isEmpty || PromptImageProbe.isKnownMissing(path)) {
      return textSectionHeight;
    }
    final ratio = (PromptImageProbe.getCachedAspectRatio(path) ?? 1.0).clamp(
      0.45,
      2.2,
    );
    return columnWidth / ratio + textSectionHeight;
  }

  Widget _buildInboxMasonryGallery(List<PromptInboxItem> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = _resolveColumnCount(usableWidth, isNarrow: isNarrow);
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;

        final columns = List.generate(
          columnCount,
          (_) => <_InboxMasonrySlot>[],
          growable: false,
        );
        final colHeights = List<double>.filled(columnCount, 0.0);

        for (final item in items) {
          var targetCol = 0;
          for (var c = 1; c < columnCount; c++) {
            if (colHeights[c] < colHeights[targetCol]) {
              targetCol = c;
            }
          }
          final topY = colHeights[targetCol];
          final estHeight = _estimateInboxCardHeight(
            item,
            columnWidth,
            compact: isCompactCard,
          );
          columns[targetCol].add(
            _InboxMasonrySlot(
              item: item,
              topY: topY,
              bottomY: topY + estHeight,
            ),
          );
          colHeights[targetCol] = topY + estHeight + spacing;
        }

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;

        return SingleChildScrollView(
          controller: _gridScrollController,
          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20),
          child: ValueListenableBuilder<int>(
            valueListenable: _scrollBucket,
            builder: (context, bucket, _) {
              final approxOffset = bucket * 320.0;
              final visibleTop = approxOffset - 900.0;
              final visibleBottom = approxOffset + viewportH + 900.0;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c < columnCount; c++) ...[
                    if (c > 0) SizedBox(width: spacing),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < columns[c].length; i++) ...[
                            if (i > 0) SizedBox(height: spacing),
                            RepaintBoundary(
                              key: ValueKey(columns[c][i].item.id),
                              child: PromptInboxCard(
                                item: columns[c][i].item,
                                compact: isCompactCard,
                                loadImage:
                                    columns[c][i].bottomY >= visibleTop &&
                                    columns[c][i].topY <= visibleBottom,
                                onInspect: () =>
                                    _inspectInboxItem(columns[c][i].item),
                                onOrganizeWithAgent: () =>
                                    _askAgentToOrganizeInbox(
                                      item: columns[c][i].item,
                                    ),
                                onManualConvert: () => _manualConvertInboxItem(
                                  columns[c][i].item,
                                ),
                                onDelete: () =>
                                    _deleteInboxItem(columns[c][i].item),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  double _estimateInboxCardHeight(
    PromptInboxItem item,
    double columnWidth, {
    required bool compact,
  }) {
    final path = item.imagePath?.trim();
    final charBonus = item.hasCharacters ? 20.0 : 0.0;
    final textSectionHeight = (compact ? 112.0 : 104.0) + charBonus;
    if (path == null || path.isEmpty || PromptImageProbe.isKnownMissing(path)) {
      return textSectionHeight;
    }
    final ratio = (PromptImageProbe.getCachedAspectRatio(path) ?? 1.0).clamp(
      0.45,
      2.2,
    );
    return columnWidth / ratio + textSectionHeight;
  }

  Widget _buildInboxEmptyState(BuildContext context, bool isCompletelyEmpty) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.inbox_outlined,
      title: isCompletelyEmpty
          ? l10n.libraryInboxEmptyTitle
          : l10n.libraryNoMatchingTitle,
      description: isCompletelyEmpty
          ? l10n.libraryInboxEmptyDescription
          : l10n.libraryNoMatchingDescription,
      actionLabel: isCompletelyEmpty ? null : l10n.libraryResetFilter,
      actionIcon: isCompletelyEmpty ? null : Icons.refresh,
      onActionPressed: isCompletelyEmpty
          ? null
          : () {
              setState(() {
                _searchController.clear();
              });
            },
    );
  }

  Widget _buildEmptyState(BuildContext context, bool isCompletelyEmpty) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.collections_bookmark_outlined,
      title: isCompletelyEmpty
          ? l10n.libraryEmptyTitle
          : l10n.libraryNoMatchingTitle,
      description: isCompletelyEmpty
          ? l10n.libraryEmptyDescription
          : l10n.libraryNoMatchingDescription,
      actionLabel: isCompletelyEmpty
          ? l10n.libraryNewCombo
          : l10n.libraryResetFilter,
      actionIcon: isCompletelyEmpty ? Icons.add : Icons.refresh,
      onActionPressed: () {
        if (isCompletelyEmpty) {
          PromptComboEditDialog.show(context, viewModel: widget.viewModel);
        } else {
          setState(() {
            _searchController.clear();
            _selectedCategory = '全部';
            _activeSeriesFilter = null;
          });
        }
      },
    );
  }
}

class _GalleryCardItem {
  final PromptComboEntry? entry;
  final PromptLibrarySeriesGroup? series;

  const _GalleryCardItem.entry(PromptComboEntry this.entry) : series = null;
  const _GalleryCardItem.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  bool get isSeries => series != null;
}

class _MasonrySlot {
  final _GalleryCardItem item;
  final double topY;
  final double bottomY;

  const _MasonrySlot({
    required this.item,
    required this.topY,
    required this.bottomY,
  });
}

class _InboxMasonrySlot {
  final PromptInboxItem item;
  final double topY;
  final double bottomY;

  const _InboxMasonrySlot({
    required this.item,
    required this.topY,
    required this.bottomY,
  });
}

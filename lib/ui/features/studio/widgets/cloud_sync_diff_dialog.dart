import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync/cloud_sync_shared.dart';

part 'cloud_sync/cloud_sync_diff_cards.dart';
part 'cloud_sync/cloud_sync_history_dialog.dart';

/// 交互式两阶段云同步入口（供云同步设置页与快捷浮窗共用）：
/// 1. 拉取预览计划（零写入、1 次请求）
/// 2. 无变更直接完成；有变更或冲突弹出 [CloudSyncDiffDialog] 展示上传/下载/删除/冲突明细并由用户逐项选择保留哪边
/// 3. 用户取消返回 null；用户确认后按裁决结果提交，不重复 pull
Future<CloudSyncResult?> runInteractiveCloudSync(
  BuildContext context, {
  required StudioViewModel viewModel,
  PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
  CloudSyncConfig? overrideConfig,
}) async {
  final plan = await viewModel.cloudSync.previewSync(
    mode: mode,
    overrideConfig: overrideConfig,
  );
  if (!context.mounted) return null;

  if (plan.skippedByBudget || !plan.hasChanges) {
    return viewModel.cloudSync.applySyncPlan(plan);
  }

  final resolutions = await CloudSyncDiffDialog.show(context, plan: plan);
  if (resolutions == null || !context.mounted) {
    return null;
  }

  return viewModel.cloudSync.applySyncPlan(plan, resolutions: resolutions);
}

enum _DiffFilter { all, conflict, upload, download, delete, skipped }

bool _itemHasDetails(CloudSyncDiffItem item) =>
    item.fieldDiffs.isNotEmpty ||
    (item.localSummary != null && item.remoteSummary != null);

bool _itemMatchesQuery(CloudSyncDiffItem item, String query) {
  if (query.isEmpty) return true;
  final q = query.toLowerCase();
  if (item.title.toLowerCase().contains(q) ||
      item.subtitle.toLowerCase().contains(q) ||
      item.itemKey.toLowerCase().contains(q)) {
    return true;
  }
  for (final d in item.fieldDiffs) {
    if (d.field.toLowerCase().contains(q) ||
        (d.localValue?.toLowerCase().contains(q) ?? false) ||
        (d.remoteValue?.toLowerCase().contains(q) ?? false)) {
      return true;
    }
  }
  return false;
}

/// 同步变更预览与冲突裁决弹窗
class CloudSyncDiffDialog extends StatefulWidget {
  final CloudSyncPlan plan;

  const CloudSyncDiffDialog({super.key, required this.plan});

  static Future<Map<String, CloudSyncResolution>?> show(
    BuildContext context, {
    required CloudSyncPlan plan,
  }) {
    return AppDialogScaffold.show<Map<String, CloudSyncResolution>>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CloudSyncDiffDialog(plan: plan),
    );
  }

  @override
  State<CloudSyncDiffDialog> createState() => _CloudSyncDiffDialogState();
}

class _CloudSyncDiffDialogState extends State<CloudSyncDiffDialog> {
  late final Map<String, CloudSyncResolution> _resolutions;
  late final Set<String> _expandedIds;
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final TextEditingController _searchController = TextEditingController();
  _DiffFilter _filter = _DiffFilter.all;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _resolutions = {
      for (final item in widget.plan.items) item.id: item.defaultResolution,
    };
    // 冲突项默认展开字段级 Diff，方便直接对比两边差异
    _expandedIds = {
      for (final item in widget.plan.items)
        if (item.isConflict && _itemHasDetails(item)) item.id,
    };
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _setAllConflicts(CloudSyncResolution choice) {
    setState(() {
      for (final item in widget.plan.items) {
        if (item.isConflict) {
          _resolutions[item.id] = choice;
        }
      }
    });
  }

  void _toggleExpandAll(List<CloudSyncDiffItem> expandable, bool allExpanded) {
    setState(() {
      if (allExpanded) {
        for (final item in expandable) {
          _expandedIds.remove(item.id);
        }
      } else {
        for (final item in expandable) {
          _expandedIds.add(item.id);
        }
      }
    });
  }

  ({int upload, int download, int delete, int skip}) _computeEffectiveCounts() {
    var upload = 0;
    var download = 0;
    var delete = 0;
    var skip = 0;
    for (final item in widget.plan.items) {
      final res = _resolutions[item.id] ?? item.defaultResolution;
      if (res == CloudSyncResolution.skip) {
        skip++;
      } else if (res == CloudSyncResolution.keepLocal) {
        if (item.action == CloudSyncDiffAction.deleteRemote ||
            item.localSummary == '本地已删除') {
          delete++;
        } else {
          upload++;
        }
      } else {
        if (item.action == CloudSyncDiffAction.deleteLocal ||
            item.remoteSummary == '云端已删除') {
          delete++;
        } else {
          download++;
        }
      }
    }
    return (upload: upload, download: download, delete: delete, skip: skip);
  }

  List<CloudSyncDiffItem> _filteredItems() {
    return widget.plan.items
        .where((item) {
          if (!_itemMatchesQuery(item, _searchQuery)) return false;
          return switch (_filter) {
            _DiffFilter.all => true,
            _DiffFilter.conflict => item.isConflict,
            _DiffFilter.upload => item.action == CloudSyncDiffAction.upload,
            _DiffFilter.download => item.action == CloudSyncDiffAction.download,
            _DiffFilter.delete =>
              item.action == CloudSyncDiffAction.deleteLocal ||
                  item.action == CloudSyncDiffAction.deleteRemote,
            _DiffFilter.skipped =>
              _resolutions[item.id] == CloudSyncResolution.skip,
          };
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final items = widget.plan.items;
    final conflictCount = widget.plan.conflictCount;
    final uploadCount = widget.plan.uploadCount;
    final downloadCount = widget.plan.downloadCount;
    final deleteCount =
        widget.plan.deleteLocalCount + widget.plan.deleteRemoteCount;
    final effective = _computeEffectiveCounts();
    final activeCount =
        effective.upload + effective.download + effective.delete;
    final visible = _filteredItems();
    final expandableVisible = [
      for (final item in visible)
        if (_itemHasDetails(item)) item,
    ];
    final allExpanded =
        expandableVisible.isNotEmpty &&
        expandableVisible.every((i) => _expandedIds.contains(i.id));

    final filterItems = <AppSegmentedItem<_DiffFilter>>[
      AppSegmentedItem(
        value: _DiffFilter.all,
        label: l10n.cloudSyncDiffFilterAll(items.length),
      ),
      if (conflictCount > 0 || _filter == _DiffFilter.conflict)
        AppSegmentedItem(
          value: _DiffFilter.conflict,
          label: l10n.cloudSyncDiffFilterConflict(conflictCount),
          icon: Icons.warning_amber_rounded,
          activeColor: colors.warning,
        ),
      if (uploadCount > 0 || _filter == _DiffFilter.upload)
        AppSegmentedItem(
          value: _DiffFilter.upload,
          label: l10n.cloudSyncDiffFilterUpload(uploadCount),
          icon: Icons.cloud_upload_outlined,
        ),
      if (downloadCount > 0 || _filter == _DiffFilter.download)
        AppSegmentedItem(
          value: _DiffFilter.download,
          label: l10n.cloudSyncDiffFilterDownload(downloadCount),
          icon: Icons.cloud_download_outlined,
          activeColor: colors.success,
        ),
      if (deleteCount > 0 || _filter == _DiffFilter.delete)
        AppSegmentedItem(
          value: _DiffFilter.delete,
          label: l10n.cloudSyncDiffFilterDelete(deleteCount),
          icon: Icons.delete_outline_rounded,
          activeColor: colors.error,
        ),
      if (effective.skip > 0 || _filter == _DiffFilter.skipped)
        AppSegmentedItem(
          value: _DiffFilter.skipped,
          label: l10n.cloudSyncDiffFilterSkipped(effective.skip),
          icon: Icons.block_rounded,
        ),
    ];

    // 「全部」视图下冲突项置顶单独展示，其余按作用域分组，避免冲突被淹没
    final pinnedConflicts = _filter == _DiffFilter.all
        ? [
            for (final item in visible)
              if (item.isConflict) item,
          ]
        : const <CloudSyncDiffItem>[];
    final regularItems = _filter == _DiffFilter.all
        ? [
            for (final item in visible)
              if (!item.isConflict) item,
          ]
        : visible;

    final grouped = <CloudSyncScope, List<CloudSyncDiffItem>>{};
    for (final item in regularItems) {
      grouped.putIfAbsent(item.scope, () => []).add(item);
    }

    final subtitle = conflictCount > 0
        ? l10n.cloudSyncDiffSubtitleWithConflicts(items.length, conflictCount)
        : l10n.cloudSyncDiffSubtitle(items.length);

    return AppDialogScaffold(
      title: l10n.cloudSyncDiffTitle,
      subtitle: subtitle,
      width: 820,
      maxHeight: 700,
      radius: AppRadius.xl,
      surfaceColor: colors.canvasBackground,
      minimalChrome: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.plan.warnings.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: colors.warning.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: colors.warning,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.plan.warnings.join('\n'),
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (items.length >= 6) ...[
                  AppSearchField(
                    controller: _searchController,
                    hintText: l10n.cloudSyncDiffSearchHint,
                    height: 32,
                    fontSize: 12,
                    debounceDuration: Duration.zero,
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                    onClear: () => setState(() => _searchQuery = ''),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppSegmentedPillBar<_DiffFilter>(
                      scrollable: true,
                      variant: AppPillVariant.soft,
                      selectedValue: _filter,
                      onValueChanged: (v) => setState(() => _filter = v),
                      items: filterItems,
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (expandableVisible.isNotEmpty)
                          AppActionButton(
                            icon: allExpanded
                                ? Icons.unfold_less_rounded
                                : Icons.unfold_more_rounded,
                            label: allExpanded
                                ? l10n.cloudSyncDiffCollapseAll
                                : l10n.cloudSyncDiffExpandAll,
                            variant: AppActionButtonVariant.ghost,
                            height: 28,
                            iconSize: 14,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            onPressed: () => _toggleExpandAll(
                              expandableVisible,
                              allExpanded,
                            ),
                          ),
                        if (conflictCount > 0) ...[
                          AppActionButton(
                            label: l10n.cloudSyncDiffBulkKeepLocal,
                            variant: AppActionButtonVariant.outlined,
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            onPressed: () =>
                                _setAllConflicts(CloudSyncResolution.keepLocal),
                          ),
                          AppActionButton(
                            label: l10n.cloudSyncDiffBulkKeepRemote,
                            variant: AppActionButtonVariant.outlined,
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            onPressed: () => _setAllConflicts(
                              CloudSyncResolution.keepRemote,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(color: colors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: visible.isEmpty
                  ? Center(
                      child: AppEmptyState(
                        icon: Icons.check_circle_outline_rounded,
                        title: l10n.cloudSyncDiffNoMatchingItems,
                      ),
                    )
                  : ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      children: [
                        if (pinnedConflicts.isNotEmpty) ...[
                          _ScopeGroupHeader(
                            title: l10n.cloudSyncDiffActionConflict,
                            icon: Icons.warning_amber_rounded,
                            accentColor: colors.warning,
                            count: pinnedConflicts.length,
                          ),
                          for (final item in pinnedConflicts)
                            _DiffItemCard(
                              item: item,
                              resolution:
                                  _resolutions[item.id] ??
                                  item.defaultResolution,
                              expanded: _expandedIds.contains(item.id),
                              interactive: true,
                              onToggleExpand: () => setState(() {
                                if (!_expandedIds.remove(item.id)) {
                                  _expandedIds.add(item.id);
                                }
                              }),
                              onResolutionChanged: (next) =>
                                  setState(() => _resolutions[item.id] = next),
                            ),
                          const SizedBox(height: 10),
                        ],
                        for (final scope in CloudSyncScope.orderedAll)
                          if (grouped.containsKey(scope)) ...[
                            _ScopeGroupHeader(
                              title: cloudSyncScopeLabel(l10n, scope),
                              icon: cloudSyncScopeIcon(scope),
                              count: grouped[scope]!.length,
                            ),
                            for (final item in grouped[scope]!)
                              _DiffItemCard(
                                item: item,
                                resolution:
                                    _resolutions[item.id] ??
                                    item.defaultResolution,
                                expanded: _expandedIds.contains(item.id),
                                interactive: true,
                                onToggleExpand: () => setState(() {
                                  if (!_expandedIds.remove(item.id)) {
                                    _expandedIds.add(item.id);
                                  }
                                }),
                                onResolutionChanged: (next) => setState(
                                  () => _resolutions[item.id] = next,
                                ),
                              ),
                            const SizedBox(height: 10),
                          ],
                      ],
                    ),
            ),
          ),
        ],
      ),
      footerLeading: Wrap(
        spacing: 10,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (effective.upload > 0)
            CloudSyncDeltaMetric(
              icon: Icons.cloud_upload_outlined,
              label: '${l10n.cloudSyncDiffActionUpload} ${effective.upload}',
              color: colors.primary,
            ),
          if (effective.download > 0)
            CloudSyncDeltaMetric(
              icon: Icons.cloud_download_outlined,
              label:
                  '${l10n.cloudSyncDiffActionDownload} ${effective.download}',
              color: colors.success,
            ),
          if (effective.delete > 0)
            CloudSyncDeltaMetric(
              icon: Icons.delete_outline_rounded,
              label: l10n.cloudSyncDiffFilterDelete(effective.delete),
              color: colors.error,
            ),
          if (effective.skip > 0 || activeCount == 0)
            CloudSyncDeltaMetric(
              icon: Icons.block_rounded,
              label: '${l10n.cloudSyncDiffSkip} ${effective.skip}',
              color: colors.textMuted,
            ),
        ],
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        AppActionButton(
          key: const Key('cloud_sync_diff_confirm_button'),
          icon: Icons.cloud_done_outlined,
          label: activeCount > 0
              ? l10n.cloudSyncDiffConfirmWithCount(activeCount)
              : l10n.cloudSyncDiffConfirmButton,
          variant: AppActionButtonVariant.primary,
          onPressed: activeCount == 0
              ? null
              : () => Navigator.of(
                  context,
                ).pop(Map<String, CloudSyncResolution>.of(_resolutions)),
        ),
      ],
    );
  }
}

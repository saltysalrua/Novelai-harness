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
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';

part 'cloud_sync_diff_cards.dart';
part 'cloud_sync_history_dialog.dart';

/// 交互式两阶段云同步入口（供云同步设置页与轻量浮窗共用）：
/// 1. 拉取预览计划（零写入、1 次请求）
/// 2. 常规 merge 模式若无冲突且未显式要求二次确认，直接提交应用，零弹窗打扰；
///    存在真正冲突、强制覆盖模式或显式开启预览确认时，弹出 [CloudSyncDiffDialog] 供逐项裁决
/// 3. 用户取消返回 null；用户确认后按裁决结果提交，不重复 pull
Future<CloudSyncResult?> runInteractiveCloudSync(
  BuildContext context, {
  required Future<CloudSyncPlan> Function({
    PromptLibrarySyncMode mode,
    CloudSyncConfig? overrideConfig,
  })
  previewSync,
  required Future<CloudSyncResult> Function(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions,
  })
  applySyncPlan,
  PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
  CloudSyncConfig? overrideConfig,
  bool confirmWithoutConflicts = false,
  VoidCallback? onBeforeShowDiffDialog,
}) async {
  final plan = await previewSync(mode: mode, overrideConfig: overrideConfig);
  if (!context.mounted) return null;

  final needsDialog =
      plan.hasChanges &&
      !plan.skippedByBudget &&
      (plan.hasConflicts ||
          mode != PromptLibrarySyncMode.merge ||
          confirmWithoutConflicts);
  if (!needsDialog) {
    return applySyncPlan(plan);
  }

  onBeforeShowDiffDialog?.call();
  if (!context.mounted) return null;

  final resolutions = await CloudSyncDiffDialog.show(context, plan: plan);
  if (resolutions == null || !context.mounted) {
    return null;
  }

  return applySyncPlan(plan, resolutions: resolutions);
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
                if (widget.plan.warnings.isNotEmpty)
                  CloudSyncWarningBanner(
                    warnings: widget.plan.warnings,
                    margin: const EdgeInsets.only(bottom: 8),
                  ),
                if (items.length >= 6) ...[
                  AppSearchField(
                    controller: _searchController,
                    hintText: l10n.cloudSyncDiffSearchHint,
                    height: 32,
                    fontSize: 12,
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
                    CloudSyncDiffFilterBar<_DiffFilter>(
                      selectedValue: _filter,
                      onValueChanged: (v) => setState(() => _filter = v),
                      allValue: _DiffFilter.all,
                      totalCount: items.length,
                      conflictValue: _DiffFilter.conflict,
                      conflictCount: conflictCount,
                      uploadValue: _DiffFilter.upload,
                      uploadCount: uploadCount,
                      downloadValue: _DiffFilter.download,
                      downloadCount: downloadCount,
                      deleteValue: _DiffFilter.delete,
                      deleteCount: deleteCount,
                      skippedValue: _DiffFilter.skipped,
                      skippedCount: effective.skip,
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
                  : CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        const SliverToBoxAdapter(child: SizedBox(height: 10)),
                        if (pinnedConflicts.isNotEmpty) ...[
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverToBoxAdapter(
                              child: _ScopeGroupHeader(
                                key: const ValueKey<String>('group:conflicts'),
                                title: l10n.cloudSyncDiffActionConflict,
                                icon: Icons.warning_amber_rounded,
                                accentColor: colors.warning,
                                count: pinnedConflicts.length,
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList.builder(
                              itemCount: pinnedConflicts.length,
                              itemBuilder: (context, index) {
                                final item = pinnedConflicts[index];
                                return _DiffItemCard(
                                  key: ValueKey<String>('conflict:${item.id}'),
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
                                );
                              },
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 10)),
                        ],
                        for (final scope in CloudSyncScope.orderedAll)
                          if (grouped[scope] case final scopeItems?) ...[
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: _ScopeGroupHeader(
                                  key: ValueKey<String>('group:${scope.name}'),
                                  title: cloudSyncScopeLabel(l10n, scope),
                                  icon: cloudSyncScopeIcon(scope),
                                  count: scopeItems.length,
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              sliver: SliverList.builder(
                                itemCount: scopeItems.length,
                                itemBuilder: (context, index) {
                                  final item = scopeItems[index];
                                  return _DiffItemCard(
                                    key: ValueKey<String>(item.id),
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
                                  );
                                },
                              ),
                            ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 10),
                            ),
                          ],
                        const SliverToBoxAdapter(child: SizedBox(height: 14)),
                      ],
                    ),
            ),
          ),
        ],
      ),
      footerLeading: CloudSyncDeltaSummary(
        pushed: effective.upload,
        pulled: effective.download,
        deleted: effective.delete,
        pushedIcon: Icons.cloud_upload_outlined,
        pulledIcon: Icons.cloud_download_outlined,
        pushedLabel: '${l10n.cloudSyncDiffActionUpload} ${effective.upload}',
        pulledLabel:
            '${l10n.cloudSyncDiffActionDownload} ${effective.download}',
        deletedLabel: l10n.cloudSyncDiffFilterDelete(effective.delete),
        spacing: 10,
        runSpacing: 4,
        trailing: [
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

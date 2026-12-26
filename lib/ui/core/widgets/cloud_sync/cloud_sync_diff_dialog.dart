import 'dart:async';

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

sealed class _DiffListRow {
  final String rowKey;
  const _DiffListRow(this.rowKey);
}

final class _DiffConflictHeaderRow extends _DiffListRow {
  final int count;
  const _DiffConflictHeaderRow(this.count) : super('header:conflict');
}

final class _DiffScopeHeaderRow extends _DiffListRow {
  final CloudSyncScope scope;
  final int count;
  _DiffScopeHeaderRow(this.scope, this.count)
    : super('header:scope:${scope.id}');
}

final class _DiffItemRow extends _DiffListRow {
  final CloudSyncDiffItem item;
  const _DiffItemRow(super.rowKey, this.item);
}

final class _DiffSpacerRow extends _DiffListRow {
  const _DiffSpacerRow(super.rowKey);
}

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
  late Map<String, CloudSyncResolution> _resolutions;
  late Set<String> _expandedIds;
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final TextEditingController _searchController = TextEditingController();
  _DiffFilter _filter = _DiffFilter.all;
  String _searchQuery = '';

  ({int upload, int download, int delete, int skip}) _cachedEffectiveCounts = (
    upload: 0,
    download: 0,
    delete: 0,
    skip: 0,
  );
  List<CloudSyncDiffItem> _cachedVisible = const [];
  List<CloudSyncDiffItem> _cachedExpandableVisible = const [];
  List<_DiffListRow> _cachedRows = const [];

  @override
  void initState() {
    super.initState();
    _initPlanState();
  }

  void _initPlanState() {
    _resolutions = {
      for (final item in widget.plan.items) item.id: item.defaultResolution,
    };
    // 冲突项默认展开字段级 Diff，方便直接对比两边差异
    _expandedIds = {
      for (final item in widget.plan.items)
        if (item.isConflict && _itemHasDetails(item)) item.id,
    };
    _recomputeEffectiveCounts();
    _recomputeRows();
  }

  @override
  void didUpdateWidget(covariant CloudSyncDiffDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan != widget.plan) {
      _initPlanState();
    }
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
      _recomputeEffectiveCounts();
      if (_filter == _DiffFilter.skipped) {
        _recomputeRows();
      }
    });
  }

  void _setResolution(String itemId, CloudSyncResolution next) {
    if (_resolutions[itemId] == next) return;
    setState(() {
      _resolutions[itemId] = next;
      _recomputeEffectiveCounts();
      if (_filter == _DiffFilter.skipped) {
        _recomputeRows();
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

  void _recomputeEffectiveCounts() {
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
    _cachedEffectiveCounts = (
      upload: upload,
      download: download,
      delete: delete,
      skip: skip,
    );
  }

  void _recomputeRows() {
    final visible = widget.plan.items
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

    final expandableVisible = [
      for (final item in visible)
        if (_itemHasDetails(item)) item,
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

    final rows = <_DiffListRow>[];
    if (pinnedConflicts.isNotEmpty) {
      rows.add(_DiffConflictHeaderRow(pinnedConflicts.length));
      for (final item in pinnedConflicts) {
        rows.add(_DiffItemRow('item:${item.id}', item));
      }
      rows.add(const _DiffSpacerRow('spacer:conflict'));
    }
    for (final scope in CloudSyncScope.orderedAll) {
      final scopeItems = grouped[scope];
      if (scopeItems == null || scopeItems.isEmpty) continue;
      rows.add(_DiffScopeHeaderRow(scope, scopeItems.length));
      for (final item in scopeItems) {
        rows.add(_DiffItemRow('item:${item.id}', item));
      }
      rows.add(_DiffSpacerRow('spacer:scope:${scope.id}'));
    }

    _cachedVisible = visible;
    _cachedExpandableVisible = expandableVisible;
    _cachedRows = rows;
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
    final effective = _cachedEffectiveCounts;
    final activeCount =
        effective.upload + effective.download + effective.delete;
    final visible = _cachedVisible;
    final expandableVisible = _cachedExpandableVisible;
    final allExpanded =
        expandableVisible.isNotEmpty &&
        expandableVisible.every((i) => _expandedIds.contains(i.id));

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
            padding: const EdgeInsets.fromLTRB(22, AppSpacing.xs, 22, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.plan.warnings.isNotEmpty)
                  CloudSyncWarningBanner(
                    warnings: widget.plan.warnings,
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                  ),
                if (items.length >= 6) ...[
                  AppSearchField(
                    controller: _searchController,
                    hintText: l10n.cloudSyncDiffSearchHint,
                    height: 32,
                    fontSize: 12,
                    onChanged: (v) {
                      final trimmed = v.trim();
                      if (trimmed == _searchQuery) return;
                      setState(() {
                        _searchQuery = trimmed;
                        _recomputeRows();
                      });
                    },
                    onClear: () {
                      if (_searchQuery.isEmpty) return;
                      setState(() {
                        _searchQuery = '';
                        _recomputeRows();
                      });
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    CloudSyncDiffFilterBar<_DiffFilter>(
                      selectedValue: _filter,
                      onValueChanged: (v) {
                        if (v == _filter) return;
                        setState(() {
                          _filter = v;
                          _recomputeRows();
                        });
                      },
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                            ),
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
              margin: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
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
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        10,
                        AppSpacing.lg,
                        14,
                      ),
                      itemCount: _cachedRows.length,
                      itemBuilder: (context, index) {
                        final row = _cachedRows[index];
                        return switch (row) {
                          _DiffConflictHeaderRow(:final count) =>
                            _ScopeGroupHeader(
                              key: ValueKey<String>(row.rowKey),
                              title: l10n.cloudSyncDiffActionConflict,
                              icon: Icons.warning_amber_rounded,
                              accentColor: colors.warning,
                              count: count,
                            ),
                          _DiffScopeHeaderRow(:final scope, :final count) =>
                            _ScopeGroupHeader(
                              key: ValueKey<String>(row.rowKey),
                              title: cloudSyncScopeLabel(l10n, scope),
                              icon: cloudSyncScopeIcon(scope),
                              count: count,
                            ),
                          _DiffItemRow(:final item) => _DiffItemCard(
                            key: ValueKey<String>(row.rowKey),
                            item: item,
                            resolution:
                                _resolutions[item.id] ?? item.defaultResolution,
                            expanded: _expandedIds.contains(item.id),
                            interactive: true,
                            onToggleExpand: () => setState(() {
                              if (!_expandedIds.remove(item.id)) {
                                _expandedIds.add(item.id);
                              }
                            }),
                            onResolutionChanged: (next) =>
                                _setResolution(item.id, next),
                          ),
                          _DiffSpacerRow() => SizedBox(
                            key: ValueKey<String>(row.rowKey),
                            height: 10,
                          ),
                        };
                      },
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

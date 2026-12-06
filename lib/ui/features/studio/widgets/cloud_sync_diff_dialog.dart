import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/cloud_sync_models.dart';
import '../../../../data/models/prompt_library_sync_models.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_dialog_scaffold.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_icon_label.dart';
import '../../../core/widgets/app_segmented_controls.dart';
import '../../../core/widgets/smooth_scroll_controller.dart';
import '../view_models/studio_view_model.dart';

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

String _scopeDisplayLabel(AppLocalizations l10n, CloudSyncScope scope) =>
    switch (scope) {
      CloudSyncScope.promptLibrary => l10n.cloudSyncScopePromptLibrary,
      CloudSyncScope.promptInbox => l10n.cloudSyncScopePromptInbox,
      CloudSyncScope.agentBundle => l10n.cloudSyncScopeAgentBundle,
      CloudSyncScope.preferences => l10n.cloudSyncScopePreferences,
      CloudSyncScope.usageLedger => l10n.cloudSyncScopeUsageLedger,
      CloudSyncScope.providerProfiles => l10n.cloudSyncScopeProviderProfiles,
      CloudSyncScope.sessions => l10n.cloudSyncScopeSessions,
      CloudSyncScope.libraryVectors => l10n.cloudSyncScopeLibraryVectors,
    };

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
  _DiffFilter _filter = _DiffFilter.all;

  @override
  void initState() {
    super.initState();
    _resolutions = {
      for (final item in widget.plan.items) item.id: item.defaultResolution,
    };
    // 冲突项默认展开字段级 Diff，方便直接对比两边差异
    _expandedIds = {
      for (final item in widget.plan.items)
        if (item.isConflict && item.fieldDiffs.isNotEmpty) item.id,
    };
    if (widget.plan.hasConflicts) {
      _filter = _DiffFilter.all;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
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
    return widget.plan.items.where((item) {
      return switch (_filter) {
        _DiffFilter.all => true,
        _DiffFilter.conflict => item.isConflict,
        _DiffFilter.upload => item.action == CloudSyncDiffAction.upload,
        _DiffFilter.download => item.action == CloudSyncDiffAction.download,
        _DiffFilter.delete =>
          item.action == CloudSyncDiffAction.deleteLocal ||
              item.action == CloudSyncDiffAction.deleteRemote,
        _DiffFilter.skipped => _resolutions[item.id] == CloudSyncResolution.skip,
      };
    }).toList(growable: false);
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

    final filterItems = <AppSegmentedItem<_DiffFilter>>[
      AppSegmentedItem(
        value: _DiffFilter.all,
        label: l10n.cloudSyncDiffFilterAll(items.length),
      ),
      if (conflictCount > 0)
        AppSegmentedItem(
          value: _DiffFilter.conflict,
          label: l10n.cloudSyncDiffFilterConflict(conflictCount),
          icon: Icons.warning_amber_rounded,
        ),
      if (uploadCount > 0)
        AppSegmentedItem(
          value: _DiffFilter.upload,
          label: l10n.cloudSyncDiffFilterUpload(uploadCount),
          icon: Icons.cloud_upload_outlined,
        ),
      if (downloadCount > 0)
        AppSegmentedItem(
          value: _DiffFilter.download,
          label: l10n.cloudSyncDiffFilterDownload(downloadCount),
          icon: Icons.cloud_download_outlined,
        ),
      if (deleteCount > 0)
        AppSegmentedItem(
          value: _DiffFilter.delete,
          label: l10n.cloudSyncDiffFilterDelete(deleteCount),
          icon: Icons.delete_outline_rounded,
        ),
    ];

    final grouped = <CloudSyncScope, List<CloudSyncDiffItem>>{};
    for (final item in visible) {
      grouped.putIfAbsent(item.scope, () => []).add(item);
    }

    return AppDialogScaffold(
      title: l10n.cloudSyncDiffTitle,
      width: 780,
      maxHeight: 680,
      minimalChrome: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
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
                      color: colors.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: colors.warning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      widget.plan.warnings.join('\n'),
                      style: TextStyle(fontSize: 12, color: colors.textPrimary),
                    ),
                  ),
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
                    if (conflictCount > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppActionButton(
                            label: l10n.cloudSyncDiffBulkKeepLocal,
                            variant: AppActionButtonVariant.outlined,
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            onPressed: () =>
                                _setAllConflicts(CloudSyncResolution.keepLocal),
                          ),
                          const SizedBox(width: 6),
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
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: AppEmptyState(
                      icon: Icons.check_circle_outline_rounded,
                      title: l10n.cloudSyncDiffNoMatchingItems,
                    ),
                  )
                : ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                    children: [
                      for (final scope in CloudSyncScope.orderedAll)
                        if (grouped.containsKey(scope)) ...[
                          _ScopeGroupHeader(
                            title: _scopeDisplayLabel(l10n, scope),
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
                          const SizedBox(height: 8),
                        ],
                    ],
                  ),
          ),
        ],
      ),
      footerLeading: Text(
        l10n.cloudSyncDiffFooterSummary(
          effective.upload,
          effective.download,
          effective.delete,
          effective.skip,
        ),
        style: TextStyle(fontSize: 12, color: colors.textSecondary),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        const SizedBox(width: 8),
        AppActionButton(
          key: const Key('cloud_sync_diff_confirm_button'),
          icon: Icons.cloud_done_outlined,
          label: l10n.cloudSyncDiffConfirmButton,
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

/// 同步历史记录与历次 Diff 回看弹窗
class CloudSyncHistoryDialog extends StatefulWidget {
  final List<CloudSyncHistoryRecord> history;

  const CloudSyncHistoryDialog({super.key, required this.history});

  static Future<void> show(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CloudSyncHistoryDialog(history: history),
    );
  }

  @override
  State<CloudSyncHistoryDialog> createState() => _CloudSyncHistoryDialogState();
}

class _CloudSyncHistoryDialogState extends State<CloudSyncHistoryDialog> {
  int _selectedIndex = 0;
  _DiffFilter _filter = _DiffFilter.all;
  final Set<String> _expandedIds = {};
  late final SmoothWheelScrollController _detailScroll =
      SmoothWheelScrollController();

  @override
  void dispose() {
    _detailScroll.dispose();
    super.dispose();
  }

  String _modeLabel(AppLocalizations l10n, CloudSyncHistoryRecord rec) {
    if (rec.isAuto) return l10n.cloudSyncHistoryModeAuto;
    return switch (rec.mode) {
      PromptLibrarySyncMode.forcePush => l10n.cloudSyncHistoryModeForcePush,
      PromptLibrarySyncMode.forcePull => l10n.cloudSyncHistoryModeForcePull,
      PromptLibrarySyncMode.merge => l10n.cloudSyncHistoryModeManual,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final history = widget.history;

    if (history.isEmpty) {
      return AppDialogScaffold(
        title: l10n.cloudSyncHistoryTitle,
        width: 520,
        minimalChrome: true,
        body: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
          child: AppEmptyState(
            icon: Icons.history_rounded,
            title: l10n.cloudSyncHistoryEmpty,
          ),
        ),
        actions: [
          AppActionButton(
            label: l10n.close,
            variant: AppActionButtonVariant.outlined,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    final safeIdx = _selectedIndex.clamp(0, history.length - 1);
    final selected = history[safeIdx];
    final items = selected.items;
    final uploadCount = items
        .where(
          (i) =>
              i.appliedResolution == CloudSyncResolution.keepLocal &&
              i.action != CloudSyncDiffAction.deleteRemote,
        )
        .length;
    final downloadCount = items
        .where(
          (i) =>
              i.appliedResolution == CloudSyncResolution.keepRemote &&
              i.action != CloudSyncDiffAction.deleteLocal,
        )
        .length;
    final deleteCount = items
        .where(
          (i) =>
              (i.appliedResolution == CloudSyncResolution.keepLocal &&
                  i.action == CloudSyncDiffAction.deleteRemote) ||
              (i.appliedResolution == CloudSyncResolution.keepRemote &&
                  i.action == CloudSyncDiffAction.deleteLocal),
        )
        .length;
    final skippedCount = items
        .where((i) => i.appliedResolution == CloudSyncResolution.skip)
        .length;

    final filtered = items.where((item) {
      final res = item.appliedResolution ?? item.defaultResolution;
      return switch (_filter) {
        _DiffFilter.all => true,
        _DiffFilter.conflict => item.isConflict,
        _DiffFilter.upload =>
          res == CloudSyncResolution.keepLocal &&
              item.action != CloudSyncDiffAction.deleteRemote,
        _DiffFilter.download =>
          res == CloudSyncResolution.keepRemote &&
              item.action != CloudSyncDiffAction.deleteLocal,
        _DiffFilter.delete =>
          (res == CloudSyncResolution.keepLocal &&
                  item.action == CloudSyncDiffAction.deleteRemote) ||
              (res == CloudSyncResolution.keepRemote &&
                  item.action == CloudSyncDiffAction.deleteLocal),
        _DiffFilter.skipped => res == CloudSyncResolution.skip,
      };
    }).toList(growable: false);

    final grouped = <CloudSyncScope, List<CloudSyncDiffItem>>{};
    for (final item in filtered) {
      grouped.putIfAbsent(item.scope, () => []).add(item);
    }

    return AppDialogScaffold(
      title: l10n.cloudSyncHistoryTitle,
      width: 820,
      maxHeight: 680,
      minimalChrome: true,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;
          final recordList = _buildRecordSelector(
            context,
            history: history,
            selectedIndex: safeIdx,
            horizontal: isNarrow,
          );
          final detailPane = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppBadge(
                          label: _modeLabel(l10n, selected),
                          variant: selected.isAuto
                              ? AppBadgeVariant.neutral
                              : AppBadgeVariant.primary,
                          shape: AppBadgeShape.pill,
                          animate: false,
                        ),
                        Text(
                          DateFormat(
                            'yyyy-MM-dd HH:mm:ss',
                          ).format(selected.syncedAt.toLocal()),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '↑${selected.pushedCount} · ↓${selected.pulledCount} · ${selected.httpRequests} req',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (items.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      AppSegmentedPillBar<_DiffFilter>(
                        scrollable: true,
                        variant: AppPillVariant.soft,
                        selectedValue: _filter,
                        onValueChanged: (v) => setState(() => _filter = v),
                        items: [
                          AppSegmentedItem(
                            value: _DiffFilter.all,
                            label: l10n.cloudSyncDiffFilterAll(items.length),
                          ),
                          if (uploadCount > 0)
                            AppSegmentedItem(
                              value: _DiffFilter.upload,
                              label: l10n.cloudSyncDiffFilterUpload(
                                uploadCount,
                              ),
                            ),
                          if (downloadCount > 0)
                            AppSegmentedItem(
                              value: _DiffFilter.download,
                              label: l10n.cloudSyncDiffFilterDownload(
                                downloadCount,
                              ),
                            ),
                          if (deleteCount > 0)
                            AppSegmentedItem(
                              value: _DiffFilter.delete,
                              label: l10n.cloudSyncDiffFilterDelete(
                                deleteCount,
                              ),
                            ),
                          if (skippedCount > 0)
                            AppSegmentedItem(
                              value: _DiffFilter.skipped,
                              label: l10n.cloudSyncDiffFilterSkipped(
                                skippedCount,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: AppEmptyState(
                          icon: Icons.check_circle_outline_rounded,
                          title: items.isEmpty
                              ? l10n.cloudSyncSummaryUpToDate(
                                  selected.httpRequests,
                                )
                              : l10n.cloudSyncDiffNoMatchingItems,
                        ),
                      )
                    : ListView(
                        controller: _detailScroll,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        children: [
                          for (final scope in CloudSyncScope.orderedAll)
                            if (grouped.containsKey(scope)) ...[
                              _ScopeGroupHeader(
                                title: _scopeDisplayLabel(l10n, scope),
                                count: grouped[scope]!.length,
                              ),
                              for (final item in grouped[scope]!)
                                _DiffItemCard(
                                  item: item,
                                  resolution:
                                      item.appliedResolution ??
                                      item.defaultResolution,
                                  expanded: _expandedIds.contains(
                                    '${selected.id}:${item.id}',
                                  ),
                                  interactive: false,
                                  onToggleExpand: () => setState(() {
                                    final key = '${selected.id}:${item.id}';
                                    if (!_expandedIds.remove(key)) {
                                      _expandedIds.add(key);
                                    }
                                  }),
                                  onResolutionChanged: (_) {},
                                ),
                              const SizedBox(height: 8),
                            ],
                        ],
                      ),
              ),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 54, child: recordList),
                const SizedBox(height: 6),
                Expanded(child: detailPane),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 210, child: recordList),
              VerticalDivider(width: 1, color: colors.borderSubtle),
              Expanded(child: detailPane),
            ],
          );
        },
      ),
      actions: [
        AppActionButton(
          label: l10n.close,
          variant: AppActionButtonVariant.outlined,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildRecordSelector(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
    required int selectedIndex,
    required bool horizontal,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListView.separated(
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      padding: EdgeInsets.fromLTRB(
        horizontal ? 16 : 12,
        4,
        horizontal ? 16 : 10,
        horizontal ? 4 : 12,
      ),
      itemCount: history.length,
      separatorBuilder: (_, _) =>
          SizedBox(width: horizontal ? 8 : 0, height: horizontal ? 0 : 6),
      itemBuilder: (context, idx) {
        final rec = history[idx];
        final isSel = idx == selectedIndex;
        final timeStr = DateFormat('MM-dd HH:mm').format(rec.syncedAt.toLocal());
        return InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => setState(() {
            _selectedIndex = idx;
            _filter = _DiffFilter.all;
          }),
          child: Container(
            width: horizontal ? 154 : null,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isSel ? colors.primaryTint : colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: isSel
                    ? colors.primary.withValues(alpha: 0.45)
                    : colors.borderSubtle,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        timeStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSel ? FontWeight.w600 : FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      _modeLabel(l10n, rec),
                      style: TextStyle(fontSize: 10, color: colors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '↑${rec.pushedCount}  ↓${rec.pulledCount}${rec.skippedCount > 0 ? '  ⊘${rec.skippedCount}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScopeGroupHeader extends StatelessWidget {
  final String title;
  final int count;

  const _ScopeGroupHeader({required this.title, required this.count});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: 6),
          AppBadge(
            label: '$count',
            variant: AppBadgeVariant.neutral,
            shape: AppBadgeShape.pill,
            animate: false,
            fontSize: 10,
          ),
        ],
      ),
    );
  }
}

class _DiffItemCard extends StatelessWidget {
  final CloudSyncDiffItem item;
  final CloudSyncResolution resolution;
  final bool expanded;
  final bool interactive;
  final VoidCallback onToggleExpand;
  final ValueChanged<CloudSyncResolution> onResolutionChanged;

  const _DiffItemCard({
    required this.item,
    required this.resolution,
    required this.expanded,
    required this.interactive,
    required this.onToggleExpand,
    required this.onResolutionChanged,
  });

  (String, IconData, AppBadgeVariant) _badgeSpec(AppLocalizations l10n) {
    if (!interactive) {
      if (resolution == CloudSyncResolution.skip) {
        return (
          l10n.cloudSyncDiffSkip,
          Icons.block_rounded,
          AppBadgeVariant.neutral,
        );
      }
      if (resolution == CloudSyncResolution.keepLocal) {
        if (item.action == CloudSyncDiffAction.deleteRemote) {
          return (
            l10n.cloudSyncDiffActionDeleteRemote,
            Icons.delete_outline_rounded,
            AppBadgeVariant.error,
          );
        }
        return (
          l10n.cloudSyncDiffActionUpload,
          Icons.cloud_upload_outlined,
          AppBadgeVariant.primary,
        );
      }
      if (item.action == CloudSyncDiffAction.deleteLocal) {
        return (
          l10n.cloudSyncDiffActionDeleteLocal,
          Icons.delete_outline_rounded,
          AppBadgeVariant.error,
        );
      }
      return (
        l10n.cloudSyncDiffActionDownload,
        Icons.cloud_download_outlined,
        AppBadgeVariant.success,
      );
    }

    return switch (item.action) {
      CloudSyncDiffAction.upload => (
        l10n.cloudSyncDiffActionUpload,
        Icons.cloud_upload_outlined,
        AppBadgeVariant.primary,
      ),
      CloudSyncDiffAction.download => (
        l10n.cloudSyncDiffActionDownload,
        Icons.cloud_download_outlined,
        AppBadgeVariant.success,
      ),
      CloudSyncDiffAction.deleteLocal => (
        l10n.cloudSyncDiffActionDeleteLocal,
        Icons.delete_outline_rounded,
        AppBadgeVariant.error,
      ),
      CloudSyncDiffAction.deleteRemote => (
        l10n.cloudSyncDiffActionDeleteRemote,
        Icons.delete_outline_rounded,
        AppBadgeVariant.error,
      ),
      CloudSyncDiffAction.conflict => (
        l10n.cloudSyncDiffActionConflict,
        Icons.warning_amber_rounded,
        AppBadgeVariant.warning,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final (badgeLabel, badgeIcon, badgeVariant) = _badgeSpec(l10n);
    final isSkipped = resolution == CloudSyncResolution.skip;
    final hasDetails =
        item.fieldDiffs.isNotEmpty ||
        (item.localSummary != null && item.remoteSummary != null);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: item.isConflict && interactive && !isSkipped
            ? colors.warning.withValues(alpha: 0.1)
            : colors.mutedBackground.withValues(alpha: isSkipped ? 0.45 : 0.75),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: item.isConflict && interactive && !isSkipped
              ? colors.warning.withValues(alpha: 0.5)
              : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: hasDetails ? onToggleExpand : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stackControls = constraints.maxWidth < 520;
                  final infoBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppBadge(
                            label: badgeLabel,
                            icon: badgeIcon,
                            variant: badgeVariant,
                            shape: AppBadgeShape.pill,
                            animate: false,
                            fontSize: 10.5,
                          ),
                          if (item.isSecret) ...[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 13,
                              color: colors.textMuted,
                            ),
                          ],
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isSkipped
                                    ? colors.textMuted
                                    : colors.textPrimary,
                                decoration: isSkipped
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                          if (hasDetails)
                            Icon(
                              expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 16,
                              color: colors.textMuted,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _buildSubtitleLine(l10n),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  );

                  final controls = interactive
                      ? _buildResolutionControls(context)
                      : null;

                  if (controls == null) return infoBlock;
                  if (stackControls) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        infoBlock,
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: controls,
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: infoBlock),
                      const SizedBox(width: 10),
                      controls,
                    ],
                  );
                },
              ),
            ),
          ),
          if (expanded && hasDetails)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.borderSubtle)),
              ),
              child: _buildFieldDiffTable(context),
            ),
        ],
      ),
    );
  }

  String _buildSubtitleLine(AppLocalizations l10n) {
    final parts = <String>[item.subtitle];
    if (item.localSummary != null) {
      parts.add('${l10n.cloudSyncDiffLocalSide}: ${item.localSummary}');
    }
    if (item.remoteSummary != null) {
      parts.add('${l10n.cloudSyncDiffRemoteSide}: ${item.remoteSummary}');
    }
    return parts.join(' · ');
  }

  Widget _buildResolutionControls(BuildContext context) {
    final l10n = context.l10n;
    if (item.isConflict) {
      return AppSegmentedPillBar<CloudSyncResolution>(
        variant: AppPillVariant.soft,
        selectedValue: resolution,
        onValueChanged: onResolutionChanged,
        items: [
          AppSegmentedItem(
            value: CloudSyncResolution.keepLocal,
            label: l10n.cloudSyncDiffKeepLocal,
          ),
          AppSegmentedItem(
            value: CloudSyncResolution.keepRemote,
            label: l10n.cloudSyncDiffKeepRemote,
          ),
          AppSegmentedItem(
            value: CloudSyncResolution.skip,
            label: l10n.cloudSyncDiffSkip,
          ),
        ],
      );
    }

    final naturalRes = item.defaultResolution == CloudSyncResolution.skip
        ? CloudSyncResolution.keepLocal
        : item.defaultResolution;
    return AppSegmentedPillBar<CloudSyncResolution>(
      variant: AppPillVariant.soft,
      selectedValue: resolution == CloudSyncResolution.skip
          ? CloudSyncResolution.skip
          : naturalRes,
      onValueChanged: onResolutionChanged,
      items: [
        AppSegmentedItem(value: naturalRes, label: l10n.cloudSyncDiffApply),
        AppSegmentedItem(
          value: CloudSyncResolution.skip,
          label: l10n.cloudSyncDiffSkip,
        ),
      ],
    );
  }

  Widget _buildFieldDiffTable(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final diffs = item.fieldDiffs.isNotEmpty
        ? item.fieldDiffs
        : [
            CloudSyncFieldDiff(
              field: item.subtitle,
              localValue: item.localSummary,
              remoteValue: item.remoteSummary,
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.localUpdatedAt != null || item.remoteUpdatedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (item.localUpdatedAt != null)
                  AppIconLabel(
                    leading: Icon(
                      Icons.laptop_mac_rounded,
                      size: 12,
                      color: colors.textMuted,
                    ),
                    label:
                        '${l10n.cloudSyncDiffLocalSide}: ${DateFormat('MM-dd HH:mm:ss').format(item.localUpdatedAt!.toLocal())}',
                    gap: 4,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                if (item.remoteUpdatedAt != null)
                  AppIconLabel(
                    leading: Icon(
                      Icons.cloud_outlined,
                      size: 12,
                      color: colors.textMuted,
                    ),
                    label:
                        '${l10n.cloudSyncDiffRemoteSide}: ${DateFormat('MM-dd HH:mm:ss').format(item.remoteUpdatedAt!.toLocal())}',
                    gap: 4,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
              ],
            ),
          ),
        for (final diff in diffs)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  diff.field,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                LayoutBuilder(
                  builder: (context, c) {
                    final localBox = _DiffValueBox(
                      prefix: '- ${l10n.cloudSyncDiffLocalSide}',
                      value: diff.localValue ?? '(无)',
                      tint: colors.errorSurface.withValues(alpha: 0.65),
                      accent: colors.error,
                    );
                    final remoteBox = _DiffValueBox(
                      prefix: '+ ${l10n.cloudSyncDiffRemoteSide}',
                      value: diff.remoteValue ?? '(无)',
                      tint: colors.success.withValues(alpha: 0.12),
                      accent: colors.success,
                    );
                    if (c.maxWidth < 460) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          localBox,
                          const SizedBox(height: 4),
                          remoteBox,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: localBox),
                        const SizedBox(width: 6),
                        Expanded(child: remoteBox),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DiffValueBox extends StatelessWidget {
  final String prefix;
  final String value;
  final Color tint;
  final Color accent;

  const _DiffValueBox({
    required this.prefix,
    required this.value,
    required this.tint,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            prefix,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 1),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 11.5,
              color: colors.textPrimary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

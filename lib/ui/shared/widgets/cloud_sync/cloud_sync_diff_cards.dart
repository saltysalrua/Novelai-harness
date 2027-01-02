part of 'cloud_sync_diff_dialog.dart';

class _DiffRowListView extends StatelessWidget {
  final ScrollController controller;
  final EdgeInsetsGeometry padding;
  final List<_DiffListRow> rows;
  final bool interactive;
  final CloudSyncResolution Function(CloudSyncDiffItem item) resolutionFor;
  final bool Function(_DiffItemRow row) isExpanded;
  final void Function(_DiffItemRow row) onToggleExpand;
  final void Function(CloudSyncDiffItem item, CloudSyncResolution next)?
  onResolutionChanged;

  const _DiffRowListView({
    required this.controller,
    required this.padding,
    required this.rows,
    required this.interactive,
    required this.resolutionFor,
    required this.isExpanded,
    required this.onToggleExpand,
    this.onResolutionChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListView.builder(
      controller: controller,
      padding: padding,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        return switch (row) {
          _DiffConflictHeaderRow(:final count) => _ScopeGroupHeader(
            key: ValueKey<String>(row.rowKey),
            title: l10n.cloudSyncDiffActionConflict,
            icon: Icons.warning_amber_rounded,
            accentColor: colors.warning,
            count: count,
          ),
          _DiffScopeHeaderRow(:final scope, :final count) => _ScopeGroupHeader(
            key: ValueKey<String>(row.rowKey),
            title: cloudSyncScopeLabel(l10n, scope),
            icon: cloudSyncScopeIcon(scope),
            count: count,
          ),
          _DiffItemRow(:final item) => _DiffItemCard(
            key: ValueKey<String>(row.rowKey),
            item: item,
            resolution: resolutionFor(item),
            expanded: isExpanded(row),
            interactive: interactive,
            onToggleExpand: () => onToggleExpand(row),
            onResolutionChanged: (next) =>
                onResolutionChanged?.call(item, next),
          ),
          _DiffSpacerRow() => SizedBox(
            key: ValueKey<String>(row.rowKey),
            height: AppSpacing.smMd,
          ),
        };
      },
    );
  }
}

class _ScopeGroupHeader extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Color? accentColor;
  final int count;

  const _ScopeGroupHeader({
    super.key,
    required this.title,
    this.icon,
    this.accentColor,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = accentColor ?? colors.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(
        top: AppSpacing.xsSm,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: AppSpacing.xsSm),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
          const SizedBox(width: AppSpacing.xsSm),
          AppBadge(
            label: '$count',
            variant: accentColor == colors.warning
                ? AppBadgeVariant.warning
                : AppBadgeVariant.neutral,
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
    super.key,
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
        l10n.commonDownload,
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
        l10n.commonDownload,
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
    final hasDetails = _itemHasDetails(item);
    final isActiveConflict = item.isConflict && interactive && !isSkipped;

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: isActiveConflict
            ? colors.warning.withValues(alpha: AppOpacity.tintSubtle)
            : (isSkipped
                  ? colors.mutedBackground.withValues(
                      alpha: AppOpacity.disabled,
                    )
                  : colors.elevatedBackground),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: isActiveConflict
              ? colors.warning.withValues(alpha: AppOpacity.disabled)
              : colors.borderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTactileSurface(
            tier: AppTactileTier.row,
            onTap: hasDetails ? onToggleExpand : null,
            hoverColor: colors.mutedBackground.withValues(
              alpha: AppOpacity.disabled,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.smMd,
            ),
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
                          const SizedBox(width: AppSpacing.xsSm),
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 13,
                            color: colors.textMuted,
                          ),
                        ],
                        const SizedBox(width: AppSpacing.sm),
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
                    const SizedBox(height: AppSpacing.xs),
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
                      const SizedBox(height: AppSpacing.sm),
                      Align(alignment: Alignment.centerRight, child: controls),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: infoBlock),
                    const SizedBox(width: AppSpacing.smMd),
                    controls,
                  ],
                );
              },
            ),
          ),
          if (hasDetails)
            _DeferredDiffDetailsPanel(
              expanded: expanded,
              builder: (context) => Container(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.smMd,
                ),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  border: Border(top: BorderSide(color: colors.borderSubtle)),
                ),
                child: _buildFieldDiffTable(context),
              ),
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

    final isLocalWinning = resolution == CloudSyncResolution.keepLocal;
    final isRemoteWinning = resolution == CloudSyncResolution.keepRemote;
    final isLocalDestructive =
        isLocalWinning &&
        (item.action == CloudSyncDiffAction.deleteRemote ||
            item.isLocalDeleted);
    final isRemoteDestructive =
        isRemoteWinning &&
        (item.action == CloudSyncDiffAction.deleteLocal ||
            item.isRemoteDeleted);

    final canQuickPickConflict = interactive && item.isConflict;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.localUpdatedAt != null || item.remoteUpdatedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Wrap(
              spacing: 14,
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
        for (var idx = 0; idx < diffs.length; idx++)
          Padding(
            padding: EdgeInsets.only(
              bottom: idx == diffs.length - 1 ? 0 : AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  diffs[idx].field,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                LayoutBuilder(
                  builder: (context, c) {
                    final localBox = _DiffValueBox(
                      icon: Icons.laptop_mac_rounded,
                      sideLabel: l10n.cloudSyncDiffLocalSide,
                      value:
                          diffs[idx].localValue ?? l10n.chatThinkingEffortNone,
                      isEmpty: diffs[idx].localValue == null,
                      isSelected: isLocalWinning,
                      isDestructive: isLocalDestructive,
                      selectedTag: l10n.cloudSyncDiffWinningTag,
                      onSelectHeader: canQuickPickConflict
                          ? () => onResolutionChanged(
                              CloudSyncResolution.keepLocal,
                            )
                          : null,
                    );
                    final remoteBox = _DiffValueBox(
                      icon: Icons.cloud_outlined,
                      sideLabel: l10n.cloudSyncDiffRemoteSide,
                      value:
                          diffs[idx].remoteValue ?? l10n.chatThinkingEffortNone,
                      isEmpty: diffs[idx].remoteValue == null,
                      isSelected: isRemoteWinning,
                      isDestructive: isRemoteDestructive,
                      selectedTag: l10n.cloudSyncDiffWinningTag,
                      onSelectHeader: canQuickPickConflict
                          ? () => onResolutionChanged(
                              CloudSyncResolution.keepRemote,
                            )
                          : null,
                    );
                    if (c.maxWidth < 460) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          localBox,
                          const SizedBox(height: AppSpacing.xsSm),
                          remoteBox,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: localBox),
                        const SizedBox(width: AppSpacing.sm),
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
  final IconData icon;
  final String sideLabel;
  final String value;
  final bool isEmpty;
  final bool isSelected;
  final bool isDestructive;
  final String selectedTag;
  final VoidCallback? onSelectHeader;

  const _DiffValueBox({
    required this.icon,
    required this.sideLabel,
    required this.value,
    required this.isEmpty,
    required this.isSelected,
    required this.isDestructive,
    required this.selectedTag,
    this.onSelectHeader,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final Color bgColor;
    final Color borderColor;
    final Color accentColor;

    if (isDestructive) {
      bgColor = colors.errorSurface.withValues(
        alpha: AppOpacity.mutedHoverStrong,
      );
      borderColor = colors.error.withValues(alpha: AppOpacity.disabled);
      accentColor = colors.error;
    } else if (isSelected) {
      bgColor = colors.primaryTint.withValues(alpha: AppOpacity.mutedFill);
      borderColor = colors.primary.withValues(alpha: AppOpacity.borderActive);
      accentColor = colors.primary;
    } else {
      bgColor = colors.elevatedBackground;
      borderColor = colors.borderSubtle;
      accentColor = colors.textMuted;
    }

    final header = Row(
      children: [
        Icon(icon, size: 12, color: accentColor),
        const SizedBox(width: AppSpacing.xs),
        Text(
          sideLabel,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: accentColor,
          ),
        ),
        const Spacer(),
        if (isSelected)
          AppIconLabel(
            leading: Icon(
              isDestructive
                  ? Icons.delete_outline_rounded
                  : Icons.check_circle_rounded,
              size: 11.5,
              color: accentColor,
            ),
            label: selectedTag,
            gap: 3,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: accentColor,
            ),
          ),
      ],
    );

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.smMd,
        AppSpacing.xsSm,
        AppSpacing.smMd,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onSelectHeader != null)
            AppTactilePressable(
              tier: AppTactileTier.micro,
              onTap: onSelectHeader,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: header,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: header,
            ),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 11.5,
              fontStyle: isEmpty ? FontStyle.italic : FontStyle.normal,
              color: isEmpty
                  ? colors.textMuted
                  : (isSelected ? colors.textPrimary : colors.textSecondary),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// 延迟挂载明细面板：折叠态不构建字段 Diff 表也不分配 [AppPanelReveal] 动画控制器；
/// 初始即展开的冲突卡直接呈展开态，不重复播放开启动画；收起动画结束后卸载释放控制器。
class _DeferredDiffDetailsPanel extends StatefulWidget {
  final bool expanded;
  final WidgetBuilder builder;

  const _DeferredDiffDetailsPanel({
    required this.expanded,
    required this.builder,
  });

  @override
  State<_DeferredDiffDetailsPanel> createState() =>
      _DeferredDiffDetailsPanelState();
}

class _DeferredDiffDetailsPanelState extends State<_DeferredDiffDetailsPanel> {
  late bool _mounted;
  late bool _revealVisible;
  Timer? _unmountTimer;

  @override
  void initState() {
    super.initState();
    _mounted = widget.expanded;
    _revealVisible = widget.expanded;
  }

  @override
  void didUpdateWidget(covariant _DeferredDiffDetailsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded == widget.expanded) return;
    _unmountTimer?.cancel();
    _unmountTimer = null;

    if (widget.expanded) {
      if (!_mounted) {
        _mounted = true;
        if (AppMotion.shouldReduceMotion(context)) {
          _revealVisible = true;
        } else {
          _revealVisible = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !widget.expanded) return;
            setState(() => _revealVisible = true);
          });
        }
      } else {
        _revealVisible = true;
      }
    } else {
      _revealVisible = false;
      if (AppMotion.shouldReduceMotion(context)) {
        _mounted = false;
      } else {
        final closeDuration = AppMotion.resolveDuration(
          context,
          AppMotionDurations.panelClose,
        );
        _unmountTimer = Timer(
          closeDuration + AppMotionDurations.unmountGrace,
          () {
            if (!mounted || widget.expanded) return;
            setState(() => _mounted = false);
          },
        );
      }
    }
  }

  @override
  void dispose() {
    _unmountTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mounted) return const SizedBox.shrink();
    return AppPanelReveal(
      visible: _revealVisible,
      enableBlur: false,
      child: widget.builder(context),
    );
  }
}

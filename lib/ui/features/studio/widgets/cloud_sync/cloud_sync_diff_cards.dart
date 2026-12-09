part of '../cloud_sync_diff_dialog.dart';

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

part of '../extensions_settings_tab.dart';

class _McpServerCard extends StatelessWidget {
  final McpServerConfig server;
  final McpServerRuntimeState state;
  final ValueChanged<bool> onToggle;
  final VoidCallback onReconnect;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _McpServerCard({
    required this.server,
    required this.state,
    required this.onToggle,
    required this.onReconnect,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isConnecting = state.status == McpConnectionStatus.connecting;
    final hasError =
        state.errorMessage != null && state.errorMessage!.isNotEmpty;

    final (statusLabel, statusColor) = switch (state.status) {
      McpConnectionStatus.connected => (
        '${l10n.commonConnected} · ${l10n.mcpToolsCount(state.tools.length)}',
        colors.success,
      ),
      McpConnectionStatus.connecting => (
        l10n.mcpStatusConnecting,
        colors.primary,
      ),
      McpConnectionStatus.error => (l10n.mcpStatusError, colors.error),
      McpConnectionStatus.disconnected => (
        l10n.mcpStatusDisconnected,
        colors.textMuted,
      ),
    };
    final transportPrefix = server.transport == McpTransportType.http
        ? 'HTTP'
        : 'Stdio';
    final endpointLine = '$transportPrefix · ${server.endpointSummary}';

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      radius: AppRadius.lg,
      backgroundColor: colors.elevatedBackground,
      borderWidth: 0,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 480;
          final statusIndicator = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xsSm),
              Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: statusColor,
                ),
              ),
            ],
          );
          final actionButtons = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppAsyncIconButton(
                isLoading: isConnecting,
                icon: Icons.refresh_rounded,
                size: AppFormMetrics.toolbarHeight,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.mcpReconnect,
                loadingTooltip: l10n.mcpStatusConnecting,
                enabled: server.enabled,
                onPressed: server.enabled && !isConnecting ? onReconnect : null,
              ),
              AppIconButton(
                icon: Icons.edit_outlined,
                size: AppFormMetrics.toolbarHeight,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.mcpDialogEditTitle(server.name),
                onPressed: onEdit,
              ),
              AppIconButton(
                icon: Icons.delete_outline_rounded,
                size: AppFormMetrics.toolbarHeight,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.error,
                tooltip: l10n.delete,
                onPressed: onDelete,
              ),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isNarrow) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        server.name,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    AppSwitch(value: server.enabled, onChanged: onToggle),
                  ],
                ),
                const SizedBox(height: AppSpacing.xsSm),
                statusIndicator,
                const SizedBox(height: AppSpacing.xsSm),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        endpointLine,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: AppTheme.monoFontFamily,
                          fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                          color: colors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    actionButtons,
                  ],
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  server.name,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.smMd),
                              statusIndicator,
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            endpointLine,
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: AppTheme.monoFontFamily,
                              fontFamilyFallback:
                                  AppTheme.monoFontFamilyFallback,
                              color: colors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    actionButtons,
                    const SizedBox(width: AppSpacing.xsSm),
                    AppSwitch(value: server.enabled, onChanged: onToggle),
                  ],
                ),
              AppPanelReveal(
                visible: hasError,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: AppStatusBanner(
                    isSuccess: false,
                    message: state.errorMessage ?? '',
                  ),
                ),
              ),
              if (state.tools.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                AppCollapsibleSection(
                  isCard: true,
                  outlined: false,
                  backgroundColor: colors.cardBackground,
                  radius: AppRadius.md,
                  headerPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  contentPadding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  title: l10n.mcpToolsCount(state.tools.length),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final tool in state.tools)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tool.exposedName,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: AppTheme.monoFontFamily,
                                  fontFamilyFallback:
                                      AppTheme.monoFontFamilyFallback,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary,
                                ),
                              ),
                              if (tool.description.isNotEmpty) ...[
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    tool.description,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.textSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 多技能压缩包批量勾选导入对话框
class _BatchSkillImportDialog extends StatefulWidget {
  final List<SkillPackage> packages;
  final Set<String> existingIdsLower;

  const _BatchSkillImportDialog({
    required this.packages,
    required this.existingIdsLower,
  });

  @override
  State<_BatchSkillImportDialog> createState() =>
      _BatchSkillImportDialogState();
}

class _BatchSkillImportDialogState extends State<_BatchSkillImportDialog> {
  late final Set<int> _selectedIndices;

  @override
  void initState() {
    super.initState();
    _selectedIndices = {
      for (var i = 0; i < widget.packages.length; i++)
        if (!widget.existingIdsLower.contains(
          widget.packages[i].skill.id.toLowerCase(),
        ))
          i,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AppDialogScaffold(
      minimalChrome: true,
      title: l10n.skillBatchImportTitle,
      width: 560,
      height: 480,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.skillBatchImportSubtitle(widget.packages.length),
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.smMd),
            Expanded(
              child: ListView.separated(
                itemCount: widget.packages.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final pkg = widget.packages[index];
                  final skill = pkg.skill;
                  final conflict = widget.existingIdsLower.contains(
                    skill.id.toLowerCase(),
                  );
                  final checked = _selectedIndices.contains(index);
                  return AppCard(
                    isSelected: checked && !conflict,
                    onTap: conflict
                        ? null
                        : () => setState(() {
                            if (checked) {
                              _selectedIndices.remove(index);
                            } else {
                              _selectedIndices.add(index);
                            }
                          }),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.smMd,
                    ),
                    radius: AppRadius.md,
                    backgroundColor: colors.elevatedBackground,
                    selectedBackgroundColor: colors.primaryTint,
                    borderWidth: 0,
                    child: Row(
                      children: [
                        AppCheckbox(
                          value: checked && !conflict,
                          size: 16,
                          onChanged: conflict
                              ? null
                              : (v) => setState(() {
                                  if (v) {
                                    _selectedIndices.add(index);
                                  } else {
                                    _selectedIndices.remove(index);
                                  }
                                }),
                        ),
                        const SizedBox(width: AppSpacing.smMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      skill.name,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: conflict
                                            ? colors.textMuted
                                            : colors.textPrimary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (conflict)
                                    AppBadge(
                                      label: l10n.skillBatchImportConflict,
                                      variant: AppBadgeVariant.error,
                                      fontSize: 10,
                                    )
                                  else if (skill.resourcePaths.isNotEmpty)
                                    Text(
                                      l10n.skillPackageFiles(
                                        skill.resourcePaths.length,
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xxs),
                              Text(
                                skill.id,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: AppTheme.monoFontFamily,
                                  fontFamilyFallback:
                                      AppTheme.monoFontFamilyFallback,
                                  color: colors.textSecondary,
                                ),
                              ),
                              if (skill.description.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  skill.description,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.skillBatchImportButton(_selectedIndices.length),
          stableLabels: <String>[
            l10n.skillBatchImportButton(widget.packages.length),
          ],
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          onPressed: _selectedIndices.isEmpty
              ? null
              : () => Navigator.of(context).pop([
                  for (final i in _selectedIndices.toList()..sort())
                    widget.packages[i],
                ]),
        ),
      ],
    );
  }
}

class _SkillBatchCategoryDialog extends StatefulWidget {
  final int selectedCount;
  final List<String> existingCategories;
  final String initialCategory;

  const _SkillBatchCategoryDialog({
    required this.selectedCount,
    required this.existingCategories,
    this.initialCategory = '',
  });

  @override
  State<_SkillBatchCategoryDialog> createState() =>
      _SkillBatchCategoryDialogState();
}

class _SkillBatchCategoryDialogState extends State<_SkillBatchCategoryDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialCategory);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return AppDialogScaffold(
      minimalChrome: true,
      title: l10n.skillBatchSetCategoryTitle,
      subtitle: l10n.skillBatchSelectedCount(widget.selectedCount),
      width: 440,
      height: null,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppFieldLabel(label: l10n.skillFieldCategory),
            const SizedBox(height: AppSpacing.xsSm),
            AppTextField(
              controller: _controller,
              hintText: l10n.skillFieldCategoryHint,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) =>
                  Navigator.of(context).pop(_controller.text.trim()),
            ),
            if (widget.existingCategories.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.smMd),
              Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xsSm,
                children: [
                  for (final cat in widget.existingCategories)
                    AppTactileSurface(
                      tier: AppTactileTier.button,
                      onTap: () => setState(() {
                        _controller.text = _controller.text.trim() == cat
                            ? ''
                            : cat;
                      }),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      backgroundColor: _controller.text.trim() == cat
                          ? colors.primaryTint
                          : colors.elevatedBackground,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.xs,
                      ),
                      semanticButton: true,
                      semanticSelected: _controller.text.trim() == cat,
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: _controller.text.trim() == cat
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _controller.text.trim() == cat
                              ? colors.primary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.save,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
        ),
      ],
    );
  }
}

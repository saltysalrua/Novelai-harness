part of '../extensions_settings_tab.dart';

/// 设置页「扩展 -> 本机 MCP」管理面板：
/// 将本应用能力以标准 Streamable HTTP MCP Server 暴露给外部 Agent 调用。
class _LocalMcpServerSection extends StatefulWidget {
  final StudioViewModel viewModel;

  const _LocalMcpServerSection({required this.viewModel});

  @override
  State<_LocalMcpServerSection> createState() => _LocalMcpServerSectionState();
}

class _LocalMcpServerSectionState extends State<_LocalMcpServerSection> {
  late final TextEditingController _portController;
  final TextEditingController _toolSearchController = TextEditingController();
  final ValueNotifier<String> _toolSearchQueryNotifier = ValueNotifier<String>(
    '',
  );
  bool _showToken = false;
  bool _busy = false;
  String? _portError;

  @override
  void initState() {
    super.initState();
    _portController = TextEditingController(
      text: '${widget.viewModel.localMcpServerConfig.port}',
    );
  }

  @override
  void dispose() {
    _portController.dispose();
    _toolSearchController.dispose();
    _toolSearchQueryNotifier.dispose();
    super.dispose();
  }

  Future<void> _toggleEnabled(bool enabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.viewModel.setLocalMcpServerEnabled(enabled);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _applyPort() async {
    if (_busy) return;
    final parsed = int.tryParse(_portController.text.trim());
    if (parsed == null ||
        parsed < LocalMcpServerConfig.minPort ||
        parsed > LocalMcpServerConfig.maxPort) {
      setState(() => _portError = context.l10n.localMcpPortInvalid);
      return;
    }
    setState(() {
      _portError = null;
      _busy = true;
    });
    try {
      final current = widget.viewModel.localMcpServerConfig;
      await widget.viewModel.updateLocalMcpServerConfig(
        current.copyWith(port: parsed),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _restartServer() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.viewModel.restartLocalMcpServer();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _regenerateToken() async {
    if (_busy) return;
    final l10n = context.l10n;
    final state = widget.viewModel.localMcpServerState;
    if (state.status == LocalMcpServerStatus.running) {
      final confirmed = await showAppConfirmDialog(
        context,
        title: l10n.localMcpTokenRegenerateTitle,
        message: l10n.localMcpTokenRegenerateConfirm,
        confirmLabel: l10n.localMcpTokenRegenerate,
        isDestructive: true,
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await widget.viewModel.regenerateLocalMcpServerToken();
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.localMcpTokenRegenerated,
        tone: AppToastTone.success,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _updatePaidPolicy(LocalMcpPaidPolicy policy) async {
    final current = widget.viewModel.localMcpServerConfig;
    if (current.paidPolicy == policy) return;
    await widget.viewModel.updateLocalMcpServerConfig(
      current.copyWith(paidPolicy: policy),
    );
  }

  Future<void> _toggleTool(String toolName, bool enabled) async {
    final current = widget.viewModel.localMcpServerConfig;
    final nextSet = current.enabledTools.toSet();
    if (enabled) {
      nextSet.add(toolName);
    } else {
      nextSet.remove(toolName);
    }
    await widget.viewModel.updateLocalMcpServerConfig(
      current.copyWith(enabledTools: nextSet.toList()),
    );
  }

  Future<void> _setAllTools(bool enabled) async {
    final current = widget.viewModel.localMcpServerConfig;
    await widget.viewModel.updateLocalMcpServerConfig(
      current.copyWith(
        enabledTools: enabled
            ? LocalMcpToolCatalog.allExposableTools
            : const <String>[],
      ),
    );
  }

  void _copyText(String text, String toastMessage) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    showAppToast(context, message: toastMessage, tone: AppToastTone.success);
  }

  String _maskToken(String token) {
    if (token.isEmpty) return '';
    if (token.length <= 12) return '••••••••';
    return '${token.substring(0, 8)}••••••••••••${token.substring(token.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.viewModel,
        widget.viewModel.localMcpServerStateNotifier,
      ]),
      builder: (context, _) {
        final config = widget.viewModel.localMcpServerConfig;
        final runtime = widget.viewModel.localMcpServerState;
        final exposableTools = widget.viewModel.localMcpExposableTools;
        final enabledToolSet = config.enabledTools.toSet();
        final activePort = runtime.boundPort ?? config.port;
        final endpointUrl = config.endpointUrlForPort(activePort);
        final token = config.authToken.trim();

        final (
          statusLabel,
          statusVariant,
          statusColor,
        ) = switch (runtime.status) {
          LocalMcpServerStatus.running => (
            l10n.localMcpStatusRunning,
            AppBadgeVariant.success,
            colors.success,
          ),
          LocalMcpServerStatus.starting => (
            l10n.localMcpStatusStarting,
            AppBadgeVariant.primary,
            colors.primary,
          ),
          LocalMcpServerStatus.error => (
            l10n.localMcpStatusError,
            AppBadgeVariant.error,
            colors.error,
          ),
          LocalMcpServerStatus.stopped => (
            l10n.localMcpStatusStopped,
            AppBadgeVariant.neutral,
            colors.textMuted,
          ),
        };

        final hasError =
            runtime.errorMessage != null && runtime.errorMessage!.isNotEmpty;
        final parsedPort = int.tryParse(_portController.text.trim());
        final portDirty = parsedPort != config.port;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSettingGroup(
              children: [
                AppSettingTile(
                  title: l10n.localMcpEnableTitle,
                  isSwitch: true,
                  onTap: _busy
                      ? null
                      : () => unawaited(_toggleEnabled(!config.enabled)),
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppBadge(
                        label: statusLabel,
                        variant: statusVariant,
                        fontSize: 10.5,
                      ),
                      if (config.enabled) ...[
                        const SizedBox(width: AppSpacing.xs),
                        AppIconButton(
                          icon: Icons.refresh_rounded,
                          size: 30,
                          iconSize: 15,
                          variant: AppIconButtonVariant.ghost,
                          tooltip: l10n.localMcpRestart,
                          onPressed: _busy ? null : _restartServer,
                        ),
                      ],
                      const SizedBox(width: AppSpacing.xsSm),
                      AppSwitch(
                        value: config.enabled,
                        onChanged: _busy ? null : _toggleEnabled,
                        semanticLabel: l10n.localMcpEnableTitle,
                      ),
                    ],
                  ),
                ),
                if (hasError)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.smMd,
                    ),
                    child: AppCard(
                      padding: const EdgeInsets.all(AppSpacing.smMd),
                      radius: AppRadius.md,
                      backgroundColor: colors.error.withValues(
                        alpha: AppOpacity.tintSubtle,
                      ),
                      borderColor: colors.error.withValues(
                        alpha: AppOpacity.borderSubtle,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 16,
                            color: colors.error,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              runtime.errorMessage!,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                AppSettingTile(
                  title: l10n.localMcpEndpointLabel,
                  control: Wrap(
                    spacing: AppSpacing.xsSm,
                    runSpacing: AppSpacing.xsSm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.xsSm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.mutedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Row(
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
                            SelectableText(
                              endpointUrl,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: AppTheme.monoFontFamily,
                                fontFamilyFallback:
                                    AppTheme.monoFontFamilyFallback,
                                color: colors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppIconButton(
                        icon: Icons.copy_rounded,
                        size: AppFormMetrics.controlHeight,
                        iconSize: 15,
                        variant: AppIconButtonVariant.outlined,
                        tooltip: l10n.localMcpCopyEndpoint,
                        onPressed: () =>
                            _copyText(endpointUrl, l10n.localMcpEndpointCopied),
                      ),
                      AppActionButton(
                        icon: Icons.data_object_rounded,
                        label: l10n.localMcpCopyClientJson,
                        variant: AppActionButtonVariant.primary,
                        height: AppFormMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                        ),
                        onPressed: () => _copyText(
                          config.buildClientConfigJson(activePort: activePort),
                          l10n.localMcpClientJsonCopied,
                        ),
                      ),
                    ],
                  ),
                ),
                AppSettingTile(
                  title: l10n.localMcpPortLabel,
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppTextField(
                        controller: _portController,
                        width: AppFormMetrics.fieldWidthCompact,
                        monospace: true,
                        errorText: _portError,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(5),
                        ],
                        onChanged: (_) {
                          if (_portError != null) {
                            setState(() => _portError = null);
                          } else {
                            setState(() {});
                          }
                        },
                        onSubmitted: (_) => unawaited(_applyPort()),
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                      AppActionButton(
                        label: l10n.localMcpApplyPort,
                        variant: AppActionButtonVariant.outlined,
                        height: AppFormMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                        ),
                        onPressed: (!_busy && portDirty) ? _applyPort : null,
                      ),
                    ],
                  ),
                ),
                AppSettingTile(
                  title: l10n.localMcpTokenLabel,
                  control: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        constraints: const BoxConstraints(maxWidth: 220),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.xsSm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.mutedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Text(
                          token.isEmpty
                              ? l10n.commonNotConfigured
                              : (_showToken ? token : _maskToken(token)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: AppTheme.monoFontFamily,
                            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                            color: token.isEmpty
                                ? colors.textMuted
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                      if (token.isNotEmpty) ...[
                        AppIconButton(
                          icon: _showToken
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: AppFormMetrics.controlHeight,
                          iconSize: 15,
                          variant: AppIconButtonVariant.outlined,
                          tooltip: _showToken
                              ? l10n.localMcpTokenHide
                              : l10n.localMcpTokenShow,
                          onPressed: () =>
                              setState(() => _showToken = !_showToken),
                        ),
                        AppIconButton(
                          icon: Icons.copy_rounded,
                          size: AppFormMetrics.controlHeight,
                          iconSize: 15,
                          variant: AppIconButtonVariant.outlined,
                          tooltip: l10n.localMcpTokenCopy,
                          onPressed: () =>
                              _copyText(token, l10n.localMcpTokenCopied),
                        ),
                      ],
                      AppIconButton(
                        icon: Icons.autorenew_rounded,
                        size: AppFormMetrics.controlHeight,
                        iconSize: 15,
                        variant: AppIconButtonVariant.outlined,
                        tooltip: l10n.localMcpTokenRegenerate,
                        onPressed: _busy ? null : _regenerateToken,
                      ),
                    ],
                  ),
                ),
                if (runtime.status == LocalMcpServerStatus.running ||
                    runtime.totalRequests > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.xs,
                      AppSpacing.md,
                      AppSpacing.smMd,
                    ),
                    child: Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text(
                          l10n.mcpToolsCount(enabledToolSet.length),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                        Text(
                          l10n.localMcpRuntimeStats(runtime.totalRequests),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                        if (runtime.lastToolCallName != null &&
                            runtime.lastToolCallName!.isNotEmpty)
                          Text(
                            l10n.localMcpLastToolCall(
                              runtime.lastToolCallName!,
                            ),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: AppTheme.monoFontFamily,
                              fontFamilyFallback:
                                  AppTheme.monoFontFamilyFallback,
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppSettingGroup(
              children: [
                AppSettingTile(
                  title: l10n.localMcpPaidPolicyLabel,
                  control: AppSegmentedCardBar<LocalMcpPaidPolicy>(
                    selectedValue: config.paidPolicy,
                    minHeight: AppFormMetrics.toolbarHeight,
                    fontSize: 12,
                    items: [
                      AppSegmentedItem(
                        value: LocalMcpPaidPolicy.ask,
                        label: l10n.localMcpPaidPolicyAsk,
                      ),
                      AppSegmentedItem(
                        value: LocalMcpPaidPolicy.freeOnly,
                        label: l10n.localMcpPaidPolicyFreeOnly,
                      ),
                      AppSegmentedItem(
                        value: LocalMcpPaidPolicy.allowPaid,
                        label: l10n.localMcpPaidPolicyAllowPaid,
                      ),
                    ],
                    onValueChanged: (policy) =>
                        unawaited(_updatePaidPolicy(policy)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l10n.localMcpExposedToolsTitle} (${enabledToolSet.length}/${exposableTools.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  AppActionButton(
                    label: l10n.presetEnableAll,
                    variant: AppActionButtonVariant.ghost,
                    height: AppFormMetrics.toolbarHeight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    onPressed: enabledToolSet.length < exposableTools.length
                        ? () => unawaited(_setAllTools(true))
                        : null,
                  ),
                  AppActionButton(
                    label: l10n.presetDisableAll,
                    variant: AppActionButtonVariant.ghost,
                    height: AppFormMetrics.toolbarHeight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    onPressed: enabledToolSet.isNotEmpty
                        ? () => unawaited(_setAllTools(false))
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppSearchField(
              controller: _toolSearchController,
              hintText: l10n.toolSearchHint,
              height: AppFormMetrics.toolbarHeight,
              fontSize: 12,
              onChanged: (val) => _toolSearchQueryNotifier.value = val,
              onClear: () => _toolSearchQueryNotifier.value = '',
            ),
            const SizedBox(height: AppSpacing.smMd),
            ValueListenableBuilder<String>(
              valueListenable: _toolSearchQueryNotifier,
              builder: (context, rawQuery, _) {
                final query = rawQuery.trim().toLowerCase();
                final filtered = query.isEmpty
                    ? exposableTools
                    : exposableTools
                          .where(
                            (t) =>
                                t.label.toLowerCase().contains(query) ||
                                t.name.toLowerCase().contains(query) ||
                                t.description.toLowerCase().contains(query),
                          )
                          .toList();
                if (filtered.isEmpty) {
                  return AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: l10n.toolNoMatching,
                    isCompact: true,
                  );
                }
                return AppResponsiveGrid(
                  itemCount: filtered.length,
                  itemBuilder: (index, cardWidth) {
                    final tool = filtered[index];
                    return ToolCard(
                      width: cardWidth,
                      tool: tool,
                      isEnabled: enabledToolSet.contains(tool.name),
                      onToggle: (enabled) =>
                          unawaited(_toggleTool(tool.name, enabled)),
                      onInspectSchema: (t) => unawaited(
                        AppDialogScaffold.show<void>(
                          context: context,
                          builder: (_) => ToolEditorDialog(
                            tool: t,
                            isReadOnlySchemaView: true,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }
}

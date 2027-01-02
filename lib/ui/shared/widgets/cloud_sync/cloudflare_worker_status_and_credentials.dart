part of 'cloudflare_worker_manager_dialog.dart';

class _WorkerVersionSummaryCard extends StatelessWidget {
  final CloudSyncWorkerVersionCheck versionCheck;
  final bool canCheckRemoteVersion;
  final bool isBusy;
  final bool isCheckingVersion;
  final VoidCallback? onCheckVersion;

  const _WorkerVersionSummaryCard({
    required this.versionCheck,
    required this.canCheckRemoteVersion,
    required this.isBusy,
    required this.isCheckingVersion,
    required this.onCheckVersion,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    final (
      String badgeText,
      AppBadgeVariant badgeVariant,
    ) = switch (versionCheck.status) {
      CloudSyncWorkerVersionStatus.upToDate => (
        l10n.cloudSyncWorkerVersionUpToDate(versionCheck.bundledVersion),
        AppBadgeVariant.success,
      ),
      CloudSyncWorkerVersionStatus.updateAvailable => (
        l10n.cloudSyncWorkerVersionUpdateAvailable,
        AppBadgeVariant.warning,
      ),
      CloudSyncWorkerVersionStatus.remoteNewer => (
        l10n.cloudSyncWorkerVersionRemoteNewer,
        AppBadgeVariant.primary,
      ),
      CloudSyncWorkerVersionStatus.unknown => (
        l10n.cloudSyncWorkerVersionUnknown,
        AppBadgeVariant.neutral,
      ),
    };

    final remoteLabel =
        versionCheck.status == CloudSyncWorkerVersionStatus.unknown
        ? '—'
        : formatCloudSyncWorkerVersionLabel(
            versionCheck.remoteVersion,
            versionCheck.remoteBuildHash,
          );
    final bundledLabel = formatCloudSyncWorkerVersionLabel(
      versionCheck.bundledVersion,
      versionCheck.bundledBuildHash,
    );

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xsSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _VersionPairLabel(
                    title: l10n.cloudSyncWorkerRemoteVersionLabel,
                    value: remoteLabel,
                  ),
                  _VersionPairLabel(
                    title: l10n.cloudSyncWorkerBundledVersionLabel,
                    value: bundledLabel,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xsSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppBadge(
                    label: badgeText,
                    variant: badgeVariant,
                    shape: AppBadgeShape.pill,
                    animate: false,
                  ),
                  if (canCheckRemoteVersion && onCheckVersion != null)
                    AppActionButton(
                      icon: Icons.refresh_rounded,
                      label: l10n.cloudSyncWorkerCheckVersionButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: isCheckingVersion,
                      onPressed: isBusy ? null : onCheckVersion,
                    ),
                ],
              ),
            ],
          ),
          if (versionCheck.isRemoteNewer) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.cloudSyncWorkerRemoteNewerBanner(remoteLabel, bundledLabel),
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _VersionPairLabel extends StatelessWidget {
  final String title;
  final String value;

  const _VersionPairLabel({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: TextStyle(fontSize: 11, color: colors.textMuted)),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          value,
          style: AppTheme.monoStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _WorkerCredentialsSection extends StatelessWidget {
  final CloudflareWorkerManagerMode mode;
  final TextEditingController apiTokenController;
  final TextEditingController accountIdController;
  final Listenable formListenable;
  final List<CloudflareAccountInfo> accounts;
  final bool saveTokenLocally;
  final bool hasSavedTokenOnDisk;
  final bool isBusy;
  final bool isLoadingAccounts;
  final bool isInspectingAccount;
  final bool Function() hasApiToken;
  final bool Function() hasAccountId;
  final VoidCallback onLoadAccounts;
  final ValueChanged<bool> onSaveTokenLocallyChanged;
  final VoidCallback onClearSavedToken;
  final ValueChanged<String> onAccountSelected;
  final VoidCallback onInspectAccount;

  const _WorkerCredentialsSection({
    required this.mode,
    required this.apiTokenController,
    required this.accountIdController,
    required this.formListenable,
    required this.accounts,
    required this.saveTokenLocally,
    required this.hasSavedTokenOnDisk,
    required this.isBusy,
    required this.isLoadingAccounts,
    required this.isInspectingAccount,
    required this.hasApiToken,
    required this.hasAccountId,
    required this.onLoadAccounts,
    required this.onSaveTokenLocallyChanged,
    required this.onClearSavedToken,
    required this.onAccountSelected,
    required this.onInspectAccount,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final permissionNote = mode == CloudflareWorkerManagerMode.upgrade
        ? l10n.cloudSyncWorkerTokenPermissionUpgrade
        : l10n.cloudSyncWorkerTokenPermissionBootstrap;

    final accountItems = <AppDropdownItem<String>>[
      for (final acc in accounts)
        AppDropdownItem<String>(
          value: acc.id,
          label: acc.name.isNotEmpty ? '${acc.name} (${acc.id})' : acc.id,
        ),
    ];
    final currentAccountId = accountIdController.text.trim();

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerApiTokenLabel,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerApiTokenLabel,
          subtitle: permissionNote,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppKeyField(
                    controller: apiTokenController,
                    hintText: l10n.cloudSyncWorkerApiTokenHint,
                    width: fieldWidth,
                    enabled: !isBusy,
                    fillColor: colors.cardBackground,
                  ),
                  ListenableBuilder(
                    listenable: formListenable,
                    builder: (context, _) => AppActionButton(
                      icon: Icons.cloud_download_outlined,
                      label: l10n.cloudSyncWorkerLoadAccountsButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: isLoadingAccounts,
                      onPressed: (isBusy || !hasApiToken())
                          ? null
                          : onLoadAccounts,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.cloudSyncWorkerSaveTokenLocally,
          value: saveTokenLocally,
          onChanged: isBusy ? null : onSaveTokenLocallyChanged,
        ),
        if (hasSavedTokenOnDisk)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Align(
              alignment: Alignment.centerRight,
              child: AppActionButton(
                icon: Icons.delete_outline_rounded,
                label: l10n.cloudSyncWorkerClearTokenButton,
                variant: AppActionButtonVariant.ghost,
                height: AppFormMetrics.controlHeight,
                onPressed: isBusy ? null : onClearSavedToken,
              ),
            ),
          ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerAccountIdLabel,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (accountItems.isNotEmpty)
                    AppDropdown<String>(
                      value:
                          accountItems.any((e) => e.value == currentAccountId)
                          ? currentAccountId
                          : accountItems.first.value,
                      items: accountItems,
                      width: fieldWidth,
                      enabled: !isBusy,
                      onChanged: onAccountSelected,
                    )
                  else
                    AppTextField(
                      controller: accountIdController,
                      hintText: l10n.cloudSyncWorkerAccountIdHint,
                      maxWidth: fieldWidth,
                      enabled: !isBusy,
                      fillColor: colors.cardBackground,
                    ),
                  ListenableBuilder(
                    listenable: formListenable,
                    builder: (context, _) => AppActionButton(
                      icon: Icons.sync_rounded,
                      label: l10n.cloudSyncWorkerInspectAccountButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: isInspectingAccount,
                      onPressed: (isBusy || !hasApiToken() || !hasAccountId())
                          ? null
                          : onInspectAccount,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WorkerFeedbackBanner extends StatelessWidget {
  final String? message;
  final bool isError;
  final String? deployedEndpoint;

  const _WorkerFeedbackBanner({
    required this.message,
    required this.isError,
    required this.deployedEndpoint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final msg = message;
    final hasMsg = msg != null && msg.isNotEmpty;
    final accent = isError ? colors.error : colors.success;

    return AppPanelReveal(
      visible: hasMsg,
      enableBlur: false,
      child: !hasMsg
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: AppNoticeBanner(
                tone: isError ? AppNoticeTone.error : AppNoticeTone.success,
                message: msg,
                monoDetail: !isError ? deployedEndpoint : null,
                selectable: true,
                padding: const EdgeInsets.all(AppSpacing.smMd),
                iconSize: 16,
                fontSize: 12,
                contentAlignment: CrossAxisAlignment.start,
                borderColor: accent.withValues(alpha: AppOpacity.disabled),
              ),
            ),
    );
  }
}

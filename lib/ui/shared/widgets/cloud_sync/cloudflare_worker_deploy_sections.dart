part of 'cloudflare_worker_manager_dialog.dart';

class _WorkerUpgradeSection extends StatelessWidget {
  final CloudflareAccountOverview? accountOverview;
  final TextEditingController scriptNameController;
  final bool isBusy;
  final ValueChanged<String> onScriptSelected;

  const _WorkerUpgradeSection({
    required this.accountOverview,
    required this.scriptNameController,
    required this.isBusy,
    required this.onScriptSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final scripts =
        accountOverview?.scripts ?? const <CloudflareWorkerScriptInfo>[];
    final currentScript = scriptNameController.text.trim();

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerModeUpgrade,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerScriptNameLabel,
          control: scripts.isNotEmpty
              ? Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppDropdown<String>(
                      value: scripts.any((s) => s.id == currentScript)
                          ? currentScript
                          : scripts.first.id,
                      items: [
                        for (final s in scripts)
                          AppDropdownItem<String>(value: s.id, label: s.id),
                      ],
                      width: AppFormMetrics.fieldWidth,
                      enabled: !isBusy,
                      onChanged: onScriptSelected,
                    ),
                  ],
                )
              : AppTextField(
                  controller: scriptNameController,
                  hintText: l10n.cloudSyncWorkerScriptNameHint,
                  maxWidth: AppFormMetrics.fieldWidth,
                  enabled: !isBusy,
                  fillColor: colors.cardBackground,
                ),
        ),
      ],
    );
  }
}

class _WorkerBootstrapSection extends StatelessWidget {
  final CloudflareAccountOverview? accountOverview;
  final TextEditingController scriptNameController;
  final TextEditingController subdomainController;
  final TextEditingController databaseNameController;
  final TextEditingController syncTokenController;
  final _BootstrapDatabaseMode databaseMode;
  final String? selectedDatabaseId;
  final String defaultDatabaseName;
  final bool isBusy;
  final ValueChanged<_BootstrapDatabaseMode> onDatabaseModeChanged;
  final ValueChanged<String> onSelectedDatabaseChanged;
  final VoidCallback onGenerateSyncToken;

  const _WorkerBootstrapSection({
    required this.accountOverview,
    required this.scriptNameController,
    required this.subdomainController,
    required this.databaseNameController,
    required this.syncTokenController,
    required this.databaseMode,
    required this.selectedDatabaseId,
    required this.defaultDatabaseName,
    required this.isBusy,
    required this.onDatabaseModeChanged,
    required this.onSelectedDatabaseChanged,
    required this.onGenerateSyncToken,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final activeSubdomain = accountOverview?.workersSubdomain;
    final existingDbs =
        accountOverview?.databases ?? const <CloudflareD1DatabaseInfo>[];

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerModeBootstrap,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerScriptNameLabel,
          control: AppTextField(
            controller: scriptNameController,
            hintText: l10n.cloudSyncWorkerScriptNameHint,
            maxWidth: AppFormMetrics.fieldWidth,
            enabled: !isBusy,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerSubdomainLabel,
          control: (activeSubdomain != null && activeSubdomain.isNotEmpty)
              ? AppBadge(
                  label: l10n.cloudSyncWorkerSubdomainReady(activeSubdomain),
                  variant: AppBadgeVariant.success,
                  shape: AppBadgeShape.pill,
                  animate: false,
                )
              : AppTextField(
                  controller: subdomainController,
                  hintText: l10n.cloudSyncWorkerSubdomainHint,
                  maxWidth: AppFormMetrics.fieldWidth,
                  enabled: !isBusy,
                  fillColor: colors.cardBackground,
                ),
        ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerDatabaseModeLabel,
          control: AppSegmentedCardBar<_BootstrapDatabaseMode>(
            scrollable: true,
            enabled: !isBusy,
            items: [
              AppSegmentedItem(
                value: _BootstrapDatabaseMode.createNew,
                label: l10n.cloudSyncWorkerDatabaseModeCreate,
              ),
              if (existingDbs.isNotEmpty)
                AppSegmentedItem(
                  value: _BootstrapDatabaseMode.reuseExisting,
                  label: l10n.cloudSyncWorkerDatabaseModeReuse,
                ),
            ],
            selectedValue: existingDbs.isEmpty
                ? _BootstrapDatabaseMode.createNew
                : databaseMode,
            onValueChanged: (next) {
              if (isBusy) return;
              onDatabaseModeChanged(next);
            },
          ),
        ),
        if (databaseMode == _BootstrapDatabaseMode.reuseExisting &&
            existingDbs.isNotEmpty)
          AppSettingTile(
            title: l10n.cloudSyncWorkerDatabaseSelectLabel,
            control: AppDropdown<String>(
              value: existingDbs.any((d) => d.uuid == selectedDatabaseId)
                  ? selectedDatabaseId!
                  : existingDbs.first.uuid,
              items: [
                for (final db in existingDbs)
                  AppDropdownItem<String>(value: db.uuid, label: db.name),
              ],
              width: AppFormMetrics.fieldWidth,
              enabled: !isBusy,
              onChanged: onSelectedDatabaseChanged,
            ),
          )
        else
          AppSettingTile(
            title: l10n.cloudSyncWorkerDatabaseNameLabel,
            control: AppTextField(
              controller: databaseNameController,
              hintText: defaultDatabaseName,
              maxWidth: AppFormMetrics.fieldWidth,
              enabled: !isBusy,
              fillColor: colors.cardBackground,
            ),
          ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerSyncTokenLabel,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppKeyField(
                    controller: syncTokenController,
                    hintText: l10n.settingsLibrarySyncTokenHint,
                    width: fieldWidth,
                    enabled: !isBusy,
                    fillColor: colors.cardBackground,
                  ),
                  AppActionButton(
                    icon: Icons.casino_outlined,
                    label: l10n.cloudSyncWorkerGenerateTokenButton,
                    height: AppFormMetrics.controlHeight,
                    onPressed: isBusy ? null : onGenerateSyncToken,
                  ),
                  AppIconButton(
                    icon: Icons.copy_rounded,
                    tooltip: l10n.copy,
                    onPressed: () {
                      final text = syncTokenController.text.trim();
                      if (text.isEmpty) return;
                      unawaited(Clipboard.setData(ClipboardData(text: text)));
                      showAppToast(
                        context,
                        message: l10n.commonCopied,
                        tone: AppToastTone.success,
                        duration: AppToastDurations.short,
                      );
                    },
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

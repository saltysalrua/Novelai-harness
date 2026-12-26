part of '../cloud_sync_settings_tab.dart';

/// 同步内容勾选区 (8 个独立模块 + 加密/图片细项)
class _CloudSyncScopesSection extends StatelessWidget {
  final CloudSyncSettingsDraft draft;
  final void Function(VoidCallback) mutateDraft;

  const _CloudSyncScopesSection({
    required this.draft,
    required this.mutateDraft,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.cloudSyncScopesSection,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBadge(
                label: l10n.cloudSyncScopesEnabledCount(
                  draft.enabledScopes.length,
                  CloudSyncScope.orderedAll.length,
                ),
                variant: draft.enabledScopes.isEmpty
                    ? AppBadgeVariant.warning
                    : AppBadgeVariant.neutral,
                shape: AppBadgeShape.pill,
                animate: false,
                fontSize: 10.5,
              ),
              const SizedBox(width: AppSpacing.sm),
              AppActionButton(
                label: l10n.cloudSyncSelectDefaultScopes,
                variant: AppActionButtonVariant.ghost,
                height: SettingsMetrics.toolbarHeight,
                onPressed: () => mutateDraft(
                  () => draft.enabledScopes = Set.of(
                    CloudSyncScope.defaultEnabled,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                label: l10n.cloudSyncSelectAllScopes,
                variant: AppActionButtonVariant.ghost,
                height: SettingsMetrics.toolbarHeight,
                onPressed: () => mutateDraft(
                  () => draft.enabledScopes = Set.of(CloudSyncScope.orderedAll),
                ),
              ),
            ],
          ),
        ),
        for (final scope in CloudSyncScope.orderedAll) ...[
          AppSettingTile.switchTile(
            key: Key('cloud_sync_scope_${scope.id}'),
            title: cloudSyncScopeLabel(l10n, scope),
            value: draft.enabledScopes.contains(scope),
            onChanged: (enabled) => mutateDraft(() {
              final next = Set<CloudSyncScope>.from(draft.enabledScopes);
              if (enabled) {
                next.add(scope);
              } else {
                next.remove(scope);
              }
              draft.enabledScopes = next;
            }),
          ),
          if (scope == CloudSyncScope.providerProfiles)
            _buildE2eeNestedGroup(l10n, colors.cardBackground),
          if (scope == CloudSyncScope.sessions)
            _buildSessionImagesNestedGroup(l10n),
        ],
      ],
    );
  }

  Widget _buildE2eeNestedGroup(AppLocalizations l10n, Color cardBackground) {
    return AppPanelReveal(
      visible: draft.enabledScopes.contains(CloudSyncScope.providerProfiles),
      enableBlur: false,
      child: SettingsNestedGroup(
        child: Column(
          children: [
            AppSettingTile.switchTile(
              key: const Key('cloud_sync_e2ee_switch'),
              title: l10n.cloudSyncSecretsE2eeTitle,
              subtitle: l10n.cloudSyncSecretsE2eeSubtitle,
              value: draft.secretsE2ee,
              onChanged: (val) => mutateDraft(() => draft.secretsE2ee = val),
            ),
            AppPanelReveal(
              visible: draft.secretsE2ee,
              enableBlur: false,
              child: ListenableBuilder(
                listenable: draft.e2eePassphraseController,
                builder: (context, _) => AppSettingTile(
                  title: l10n.cloudSyncE2eePassphraseTitle,
                  subtitle: draft.e2eePassphraseController.text.trim().isEmpty
                      ? l10n.cloudSyncE2eePassphraseRequired
                      : null,
                  control: SettingsKeyField(
                    controller: draft.e2eePassphraseController,
                    hintText: l10n.cloudSyncE2eePassphraseHint,
                    width: SettingsMetrics.fieldWidth,
                    fillColor: cardBackground,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionImagesNestedGroup(AppLocalizations l10n) {
    return AppPanelReveal(
      visible: draft.enabledScopes.contains(CloudSyncScope.sessions),
      enableBlur: false,
      child: SettingsNestedGroup(
        child: AppSettingTile.switchTile(
          key: const Key('cloud_sync_session_images_switch'),
          title: l10n.cloudSyncIncludeSessionImagesTitle,
          value: draft.includeSessionImages,
          onChanged: (val) =>
              mutateDraft(() => draft.includeSessionImages = val),
        ),
      ),
    );
  }
}

part of '../cloud_sync_settings_tab.dart';

/// 同步内容勾选区：按业务域拆分为「创作与内容」「配置与账号」两张 4 项精巧小卡，
/// 宽屏双列对称并排、手机端两张短卡垂直排列，彻底消灭 10+ 行超大列表。
class _CloudSyncScopesSection extends StatelessWidget {
  static const List<CloudSyncScope> _contentScopes = [
    CloudSyncScope.promptLibrary,
    CloudSyncScope.promptInbox,
    CloudSyncScope.sessions,
    CloudSyncScope.libraryVectors,
  ];

  static const List<CloudSyncScope> _configScopes = [
    CloudSyncScope.preferences,
    CloudSyncScope.agentBundle,
    CloudSyncScope.usageLedger,
    CloudSyncScope.providerProfiles,
  ];

  final CloudSyncSettingsDraft draft;
  final void Function(VoidCallback) mutateDraft;

  const _CloudSyncScopesSection({
    required this.draft,
    required this.mutateDraft,
  });

  Widget _buildScopeSwitch(
    BuildContext context,
    AppLocalizations l10n,
    CloudSyncScope scope,
  ) {
    return AppSettingTile.switchTile(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    final contentGroup = AppSettingGroup(
      title: l10n.cloudSyncScopeGroupContent,
      children: [
        for (final scope in _contentScopes) ...[
          _buildScopeSwitch(context, l10n, scope),
          if (scope == CloudSyncScope.sessions)
            _buildSessionImagesNestedGroup(l10n),
        ],
      ],
    );

    final configGroup = AppSettingGroup(
      title: l10n.cloudSyncScopeGroupConfig,
      children: [
        for (final scope in _configScopes) ...[
          _buildScopeSwitch(context, l10n, scope),
          if (scope == CloudSyncScope.providerProfiles)
            _buildE2eeNestedGroup(l10n, colors.cardBackground),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.cloudSyncScopesSection,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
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
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppInlineLink(
                    label: l10n.cloudSyncSelectDefaultScopes,
                    onTap: () => mutateDraft(
                      () => draft.enabledScopes = Set.of(
                        CloudSyncScope.defaultEnabled,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  AppInlineLink(
                    label: l10n.cloudSyncSelectAllScopes,
                    onTap: () => mutateDraft(
                      () => draft.enabledScopes = Set.of(
                        CloudSyncScope.orderedAll,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SettingsResponsiveTwoColumn(left: contentGroup, right: configGroup),
      ],
    );
  }

  Widget _buildE2eeNestedGroup(AppLocalizations l10n, Color cardBackground) {
    return AppPanelReveal(
      visible: draft.enabledScopes.contains(CloudSyncScope.providerProfiles),
      enableBlur: false,
      child: AppNestedGroup(
        child: Column(
          spacing: AppSpacing.xs,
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
                  control: AppKeyField(
                    controller: draft.e2eePassphraseController,
                    hintText: l10n.cloudSyncE2eePassphraseHint,
                    width: AppFormMetrics.fieldWidth,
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
      child: AppNestedGroup(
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

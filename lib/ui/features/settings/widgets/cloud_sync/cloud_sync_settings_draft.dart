part of '../cloud_sync_settings_tab.dart';

/// 云同步独立页草稿状态
class CloudSyncSettingsDraft implements NotifiableSettingsDraft {
  CloudSyncSettingsDraft(AppConfig config, {required this.onChanged})
    : endpointController = TextEditingController(
        text: config.promptSyncEndpoint,
      ),
      tokenController = TextEditingController(text: config.promptSyncToken),
      namespaceController = TextEditingController(
        text: config.promptSyncNamespace,
      ),
      e2eePassphraseController = TextEditingController(
        text: config.cloudSyncE2eePassphrase,
      ),
      autoEnabled = config.promptSyncAutoEnabled,
      autoIntervalMinutes = CloudSyncConfig(
        autoSyncIntervalMinutes: config.promptSyncAutoIntervalMinutes,
      ).normalizedAutoSyncIntervalMinutes,
      enabledScopes = CloudSyncScope.parseIdList(
        config.cloudSyncEnabledScopes,
        fallbackToDefault: false,
      ),
      secretsE2ee = config.cloudSyncSecretsE2ee,
      includeSessionImages = config.cloudSyncIncludeSessionImages,
      dailyRequestBudget = config.cloudSyncDailyRequestBudget.clamp(
        CloudSyncConfig.minDailyRequestBudget,
        CloudSyncConfig.maxDailyRequestBudget,
      ) {
    for (final c in _controllers) {
      c.addListener(notifyChanged);
    }
  }

  final VoidCallback onChanged;
  final TextEditingController endpointController;
  final TextEditingController tokenController;
  final TextEditingController namespaceController;
  final TextEditingController e2eePassphraseController;

  bool autoEnabled;
  int autoIntervalMinutes;
  Set<CloudSyncScope> enabledScopes;
  bool secretsE2ee;
  bool includeSessionImages;
  int dailyRequestBudget;

  List<TextEditingController> get _controllers => [
    endpointController,
    tokenController,
    namespaceController,
    e2eePassphraseController,
  ];

  @override
  void notifyChanged() => onChanged();

  CloudSyncConfig toConfig() {
    final ns = namespaceController.text.trim();
    return CloudSyncConfig(
      endpoint: endpointController.text.trim(),
      token: tokenController.text.trim(),
      namespace: ns.isEmpty ? 'default' : ns,
      autoSyncEnabled: autoEnabled,
      autoSyncIntervalMinutes: autoIntervalMinutes,
      enabledScopes: Set.of(enabledScopes),
      syncSecretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphraseController.text.trim(),
      includeSessionImages: includeSessionImages,
      dailyRequestBudget: dailyRequestBudget,
    );
  }

  bool isDirtyAgainst(AppConfig base) {
    final draftNs = namespaceController.text.trim().isEmpty
        ? 'default'
        : namespaceController.text.trim();
    final baseNs = base.promptSyncNamespace.trim().isEmpty
        ? 'default'
        : base.promptSyncNamespace.trim();
    final baseInterval = CloudSyncConfig(
      autoSyncIntervalMinutes: base.promptSyncAutoIntervalMinutes,
    ).normalizedAutoSyncIntervalMinutes;
    final baseScopes = CloudSyncScope.parseIdList(
      base.cloudSyncEnabledScopes,
      fallbackToDefault: false,
    );
    return endpointController.text.trim() != base.promptSyncEndpoint.trim() ||
        tokenController.text.trim() != base.promptSyncToken.trim() ||
        draftNs != baseNs ||
        autoEnabled != base.promptSyncAutoEnabled ||
        autoIntervalMinutes != baseInterval ||
        !setEquals(enabledScopes, baseScopes) ||
        secretsE2ee != base.cloudSyncSecretsE2ee ||
        e2eePassphraseController.text.trim() !=
            base.cloudSyncE2eePassphrase.trim() ||
        includeSessionImages != base.cloudSyncIncludeSessionImages ||
        dailyRequestBudget !=
            base.cloudSyncDailyRequestBudget.clamp(
              CloudSyncConfig.minDailyRequestBudget,
              CloudSyncConfig.maxDailyRequestBudget,
            );
  }

  void dispose() {
    for (final c in _controllers) {
      c.removeListener(notifyChanged);
      c.dispose();
    }
  }
}

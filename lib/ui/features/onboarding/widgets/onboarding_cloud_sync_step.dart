import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_copyable_box.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

/// 第 2 步云同步的三种用户意图分流。
enum OnboardingCloudSyncIntent {
  /// 已有其他设备配置好的云同步，准备填入凭据并拉回
  existing,

  /// 尚未配置过，查看获取 Token 指引并一键自动部署 Cloudflare Worker
  setupNew,

  /// 暂不使用云同步，纯本地使用
  skip,
}

/// 第 2 步：云同步意图询问、新手 Token 指引 + 自动部署、或老设备一键恢复（纯展示组件）。
class OnboardingCloudSyncStep extends StatelessWidget {
  static const String cloudflareApiTokensUrl =
      'https://dash.cloudflare.com/profile/api-tokens';

  static const List<String> requiredPermissions = <String>[
    'Account · Workers Scripts · Edit',
    'Account · D1 · Edit',
    'Account · Account Settings · Read',
  ];

  final OnboardingCloudSyncIntent? intent;
  final TextEditingController endpointController;
  final TextEditingController tokenController;
  final TextEditingController namespaceController;
  final TextEditingController e2eePassphraseController;
  final bool secretsE2ee;
  final bool isTesting;
  final bool isRestoring;
  final bool restoredSuccessfully;
  final bool deployedSuccessfully;
  final String? statusMessage;
  final OnboardingNoticeTone statusTone;
  final ValueChanged<OnboardingCloudSyncIntent> onIntentChanged;
  final ValueChanged<bool> onSecretsE2eeChanged;
  final VoidCallback onTestConnection;
  final VoidCallback onRestoreFromCloud;
  final VoidCallback onOpenAutoDeploy;
  final VoidCallback onEnterStudioNow;

  const OnboardingCloudSyncStep({
    super.key,
    required this.intent,
    required this.endpointController,
    required this.tokenController,
    required this.namespaceController,
    required this.e2eePassphraseController,
    required this.secretsE2ee,
    required this.isTesting,
    required this.isRestoring,
    required this.restoredSuccessfully,
    required this.deployedSuccessfully,
    required this.statusMessage,
    required this.statusTone,
    required this.onIntentChanged,
    required this.onSecretsE2eeChanged,
    required this.onTestConnection,
    required this.onRestoreFromCloud,
    required this.onOpenAutoDeploy,
    required this.onEnterStudioNow,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = isTesting || isRestoring;
    final isConfigured = restoredSuccessfully || deployedSuccessfully;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OnboardingStepHeader(
          title: l10n.onboardingCloudSyncTitle,
          subtitle: l10n.onboardingCloudSyncSubtitle,
          trailing: isConfigured
              ? AppBadge.pill(
                  label: l10n.onboardingDrawingConfiguredBadge,
                  icon: Icons.cloud_done_outlined,
                  variant: AppBadgeVariant.success,
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.xl),
        _buildIntentSelector(context, busy: busy),
        const SizedBox(height: AppSpacing.lg),
        AppPanelReveal(
          visible: intent == OnboardingCloudSyncIntent.existing,
          child: _buildExistingRestorePanel(context, busy: busy),
        ),
        AppPanelReveal(
          visible: intent == OnboardingCloudSyncIntent.setupNew,
          child: _buildSetupNewDeployPanel(context, busy: busy),
        ),
        AppPanelReveal(
          visible: intent == OnboardingCloudSyncIntent.skip,
          child: OnboardingStatusNotice(
            message: l10n.onboardingCloudSyncSkipNotice,
            tone: OnboardingNoticeTone.info,
          ),
        ),
      ],
    );
  }

  Widget _buildIntentSelector(BuildContext context, {required bool busy}) {
    final l10n = context.l10n;
    final cards = <Widget>[
      _IntentChoiceCard(
        key: const ValueKey('onboarding_cloud_intent_existing'),
        icon: Icons.cloud_download_outlined,
        title: l10n.onboardingCloudSyncChoiceExistingTitle,
        description: l10n.onboardingCloudSyncChoiceExistingDesc,
        isSelected: intent == OnboardingCloudSyncIntent.existing,
        enabled: !busy,
        onTap: () => onIntentChanged(OnboardingCloudSyncIntent.existing),
      ),
      _IntentChoiceCard(
        key: const ValueKey('onboarding_cloud_intent_new'),
        icon: Icons.rocket_launch_outlined,
        title: l10n.onboardingCloudSyncChoiceNewTitle,
        description: l10n.onboardingCloudSyncChoiceNewDesc,
        isSelected: intent == OnboardingCloudSyncIntent.setupNew,
        enabled: !busy,
        onTap: () => onIntentChanged(OnboardingCloudSyncIntent.setupNew),
      ),
      _IntentChoiceCard(
        key: const ValueKey('onboarding_cloud_intent_skip'),
        icon: Icons.laptop_outlined,
        title: l10n.onboardingCloudSyncChoiceSkipTitle,
        description: l10n.onboardingCloudSyncChoiceSkipDesc,
        isSelected: intent == OnboardingCloudSyncIntent.skip,
        enabled: !busy,
        onTap: () => onIntentChanged(OnboardingCloudSyncIntent.skip),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.smMd),
                  Expanded(child: cards[i]),
                ],
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              cards[i],
            ],
          ],
        );
      },
    );
  }

  Widget _buildExistingRestorePanel(
    BuildContext context, {
    required bool busy,
  }) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSettingGroup(
          children: [
            AppSettingTile(
              title: l10n.onboardingCloudSyncEndpointLabel,
              control: AppTextField(
                controller: endpointController,
                hintText: 'https://your-worker.workers.dev',
                enabled: !busy,
                monospace: true,
                maxWidth: AppFormMetrics.inputActionWidth,
              ),
            ),
            AppSettingTile(
              title: l10n.onboardingCloudSyncTokenLabel,
              control: AppKeyField(
                controller: tokenController,
                hintText: l10n.onboardingCloudSyncTokenHint,
                enabled: !busy,
                width: AppFormMetrics.inputActionWidth,
              ),
            ),
            AppSettingTile(
              title: l10n.onboardingCloudSyncNamespaceLabel,
              control: AppTextField(
                controller: namespaceController,
                hintText: 'default',
                enabled: !busy,
                monospace: true,
                maxWidth: AppFormMetrics.fieldWidthCompact,
              ),
            ),
            AppSettingTile.switchTile(
              title: l10n.cloudSyncSecretsE2eeTitle,
              value: secretsE2ee,
              onChanged: busy ? null : onSecretsE2eeChanged,
            ),
            AppPanelReveal(
              visible: secretsE2ee,
              child: AppSettingTile(
                title: l10n.cloudSyncE2eePassphraseTitle,
                control: AppKeyField(
                  controller: e2eePassphraseController,
                  hintText: l10n.cloudSyncE2eePassphraseHint,
                  enabled: !busy,
                  width: AppFormMetrics.inputActionWidth,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.smMd,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.start,
          children: [
            AppActionButton(
              key: const ValueKey('onboarding_cloud_test_button'),
              label: isTesting
                  ? l10n.librarySyncTesting
                  : l10n.librarySyncTestConnection,
              icon: Icons.wifi_tethering_rounded,
              variant: AppActionButtonVariant.outlined,
              isLoading: isTesting,
              stableLabels: [
                l10n.librarySyncTestConnection,
                l10n.librarySyncTesting,
              ],
              onPressed: busy ? null : onTestConnection,
            ),
            AppActionButton(
              key: const ValueKey('onboarding_cloud_restore_button'),
              label: isRestoring
                  ? l10n.onboardingCloudSyncRestoring
                  : l10n.onboardingCloudSyncRestoreButton,
              icon: Icons.cloud_download_outlined,
              variant: AppActionButtonVariant.primary,
              isLoading: isRestoring,
              stableLabels: [
                l10n.onboardingCloudSyncRestoreButton,
                l10n.onboardingCloudSyncRestoring,
              ],
              onPressed: busy ? null : onRestoreFromCloud,
            ),
          ],
        ),
        if (statusMessage != null && statusMessage!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          OnboardingStatusNotice(
            message: statusMessage!,
            tone: statusTone,
            trailing: restoredSuccessfully
                ? AppActionButton(
                    key: const ValueKey('onboarding_cloud_enter_now_button'),
                    label: l10n.onboardingCloudSyncEnterNow,
                    icon: Icons.arrow_forward_rounded,
                    variant: AppActionButtonVariant.primary,
                    onPressed: busy ? null : onEnterStudioNow,
                  )
                : null,
          ),
        ],
      ],
    );
  }

  Widget _buildSetupNewDeployPanel(BuildContext context, {required bool busy}) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.lg),
          elevation: AppSurfaceElevation.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.vpn_key_outlined, size: 16, color: colors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.onboardingCloudSyncGuideTitle,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.onboardingCloudSyncGuideStep1,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const AppCopyableBox(
                content: cloudflareApiTokensUrl,
                title: 'Cloudflare API Tokens',
                icon: Icons.link_rounded,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.onboardingCloudSyncGuideStep2,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xsSm,
                children: [
                  for (final perm in requiredPermissions)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: colors.cardBackground,
                        borderRadius: BorderRadius.circular(AppRadius.smMd),
                        border: Border.all(
                          color: colors.borderDefault,
                          width: 1,
                        ),
                      ),
                      child: Text(
                        perm,
                        style: AppTheme.monoStyle(
                          fontSize: 11.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.onboardingCloudSyncGuideStep3,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: AppActionButton(
            key: const ValueKey('onboarding_cloud_auto_deploy_button'),
            label: l10n.onboardingCloudSyncDeployButton,
            icon: Icons.rocket_launch_outlined,
            variant: AppActionButtonVariant.primary,
            onPressed: busy ? null : onOpenAutoDeploy,
          ),
        ),
        if (statusMessage != null && statusMessage!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          OnboardingStatusNotice(message: statusMessage!, tone: statusTone),
        ],
      ],
    );
  }
}

class _IntentChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final bool isSelected;
  final bool enabled;
  final VoidCallback onTap;

  const _IntentChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.isSelected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.lg);

    return AppTactileSurface(
      tier: AppTactileTier.card,
      onTap: enabled ? onTap : null,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: isSelected
          ? colors.primaryTint
          : colors.elevatedBackground,
      hoverColor: isSelected ? colors.primaryTint : colors.mutedBackground,
      borderColor: isSelected
          ? colors.primary.withValues(alpha: AppOpacity.borderActive)
          : colors.borderSubtle,
      borderWidth: isSelected ? 1.5 : 1.0,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? colors.primary : colors.textSecondary,
              ),
              const Spacer(),
              if (isSelected)
                Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: colors.primary,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.smMd),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: isSelected ? colors.primary : colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            description,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

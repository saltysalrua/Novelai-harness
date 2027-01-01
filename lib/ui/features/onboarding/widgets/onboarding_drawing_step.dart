import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

/// 第 3 步：绘图引擎配置（NovelAI API 或 ComfyUI Bridge，纯展示组件）。
class OnboardingDrawingStep extends StatelessWidget {
  final bool comfyUiEnabled;
  final bool hasExistingConfig;
  final TextEditingController novelAiKeyController;
  final bool opusFreeMode;
  final TextEditingController comfyUiBaseUrlController;
  final bool isVerifying;
  final String? statusMessage;
  final OnboardingNoticeTone statusTone;
  final ValueChanged<bool> onEngineChanged;
  final ValueChanged<bool> onOpusFreeModeChanged;
  final VoidCallback onVerify;

  const OnboardingDrawingStep({
    super.key,
    required this.comfyUiEnabled,
    required this.hasExistingConfig,
    required this.novelAiKeyController,
    required this.opusFreeMode,
    required this.comfyUiBaseUrlController,
    required this.isVerifying,
    required this.statusMessage,
    required this.statusTone,
    required this.onEngineChanged,
    required this.onOpusFreeModeChanged,
    required this.onVerify,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OnboardingStepHeader(
          title: l10n.onboardingDrawingTitle,
          subtitle: l10n.onboardingDrawingSubtitle,
          trailing: hasExistingConfig
              ? AppBadge.pill(
                  label: l10n.onboardingDrawingConfiguredBadge,
                  icon: Icons.check_circle_outline_rounded,
                  variant: AppBadgeVariant.success,
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.xl),
        AppSettingGroup(
          children: [
            AppSettingTile(
              title: l10n.onboardingDrawingEngineLabel,
              control: AppFormSegmentedControl<bool>(
                selectedValue: comfyUiEnabled,
                items: const [
                  AppSegmentedItem(
                    value: false,
                    icon: Icons.auto_awesome_outlined,
                    label: 'NovelAI',
                  ),
                  AppSegmentedItem(
                    value: true,
                    icon: Icons.hub_outlined,
                    label: 'ComfyUI Bridge',
                  ),
                ],
                onValueChanged: isVerifying ? null : onEngineChanged,
              ),
            ),
            if (!comfyUiEnabled) ...[
              AppSettingTile(
                title: l10n.onboardingDrawingNovelaiKeyLabel,
                control: AppKeyField(
                  controller: novelAiKeyController,
                  hintText: l10n.onboardingDrawingNovelaiKeyHint,
                  enabled: !isVerifying,
                  width: AppFormMetrics.inputActionWidth,
                ),
              ),
              AppSettingTile.switchTile(
                title: l10n.settingsOpusTitle,
                value: opusFreeMode,
                onChanged: isVerifying ? null : onOpusFreeModeChanged,
              ),
            ] else ...[
              AppSettingTile(
                title: l10n.settingsComfyBaseUrlTitle,
                control: AppTextField(
                  controller: comfyUiBaseUrlController,
                  hintText: l10n.settingsComfyBaseUrlHint,
                  enabled: !isVerifying,
                  monospace: true,
                  maxWidth: AppFormMetrics.inputActionWidth,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: AppActionButton(
            key: const ValueKey('onboarding_drawing_verify_button'),
            label: isVerifying
                ? l10n.onboardingDrawingVerifying
                : (comfyUiEnabled
                      ? l10n.librarySyncTestConnection
                      : l10n.onboardingDrawingVerifyKey),
            icon: comfyUiEnabled
                ? Icons.wifi_tethering_rounded
                : Icons.verified_user_outlined,
            variant: AppActionButtonVariant.outlined,
            isLoading: isVerifying,
            stableLabels: [
              l10n.onboardingDrawingVerifyKey,
              l10n.librarySyncTestConnection,
              l10n.onboardingDrawingVerifying,
            ],
            onPressed: isVerifying ? null : onVerify,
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

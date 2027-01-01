import 'package:flutter/material.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_anchor.dart';

/// 导览所属阶段（用于顶部阶段胶囊标签）。
enum StudioTourPhase { workspace, assistant }

/// 工作台 + AI 助手全流程引导步骤定义（共 16 步）。
enum StudioTourStep {
  account,
  engineSwitch,
  modelSwitch,
  resolutionPad,
  resolutionRatio,
  seedMode,
  presets,
  library,
  chatIntro,
  chatSessions,
  chatRewind,
  chatNewSession,
  chatPlusMenu,
  chatAtMention,
  chatModelPicker,
  chatContext,
}

extension StudioTourStepX on StudioTourStep {
  StudioTourPhase get phase => switch (this) {
    StudioTourStep.account ||
    StudioTourStep.engineSwitch ||
    StudioTourStep.modelSwitch ||
    StudioTourStep.resolutionPad ||
    StudioTourStep.resolutionRatio ||
    StudioTourStep.seedMode ||
    StudioTourStep.presets ||
    StudioTourStep.library => StudioTourPhase.workspace,
    StudioTourStep.chatIntro ||
    StudioTourStep.chatSessions ||
    StudioTourStep.chatRewind ||
    StudioTourStep.chatNewSession ||
    StudioTourStep.chatPlusMenu ||
    StudioTourStep.chatAtMention ||
    StudioTourStep.chatModelPicker ||
    StudioTourStep.chatContext => StudioTourPhase.assistant,
  };

  /// 该步骤在「查看入口」阶段高亮的锚点标识。
  StudioTourAnchorId get entryAnchorId => switch (this) {
    StudioTourStep.account => StudioTourAnchorId.accountStatus,
    StudioTourStep.engineSwitch => StudioTourAnchorId.engineSwitcher,
    StudioTourStep.modelSwitch => StudioTourAnchorId.modelSection,
    StudioTourStep.resolutionPad => StudioTourAnchorId.resolutionPicker,
    StudioTourStep.resolutionRatio => StudioTourAnchorId.resolutionPicker,
    StudioTourStep.seedMode => StudioTourAnchorId.seedSection,
    StudioTourStep.presets => StudioTourAnchorId.settingsEntry,
    StudioTourStep.library => StudioTourAnchorId.libraryNav,
    StudioTourStep.chatIntro => StudioTourAnchorId.chatStage,
    StudioTourStep.chatSessions => StudioTourAnchorId.chatSessionsButton,
    StudioTourStep.chatRewind => StudioTourAnchorId.chatRewindButton,
    StudioTourStep.chatNewSession => StudioTourAnchorId.chatNewSessionButton,
    StudioTourStep.chatPlusMenu => StudioTourAnchorId.chatPlusButton,
    StudioTourStep.chatAtMention => StudioTourAnchorId.chatMessageInput,
    StudioTourStep.chatModelPicker => StudioTourAnchorId.chatModelPicker,
    StudioTourStep.chatContext => StudioTourAnchorId.chatContextStatus,
  };

  /// 是否支持「先看入口位置 → 点开看真实界面」两段式演示。
  bool get supportsInteractivePreview => switch (this) {
    StudioTourStep.account ||
    StudioTourStep.engineSwitch ||
    StudioTourStep.modelSwitch ||
    StudioTourStep.seedMode ||
    StudioTourStep.presets ||
    StudioTourStep.library ||
    StudioTourStep.chatSessions ||
    StudioTourStep.chatRewind ||
    StudioTourStep.chatPlusMenu ||
    StudioTourStep.chatAtMention ||
    StudioTourStep.chatModelPicker ||
    StudioTourStep.chatContext => true,
    StudioTourStep.resolutionPad ||
    StudioTourStep.resolutionRatio ||
    StudioTourStep.chatIntro ||
    StudioTourStep.chatNewSession => false,
  };

  IconData get icon => switch (this) {
    StudioTourStep.account => Icons.vpn_key_outlined,
    StudioTourStep.engineSwitch => Icons.swap_horiz_rounded,
    StudioTourStep.modelSwitch => Icons.layers_outlined,
    StudioTourStep.resolutionPad => Icons.aspect_ratio_rounded,
    StudioTourStep.resolutionRatio => Icons.tune_rounded,
    StudioTourStep.seedMode => Icons.eco_rounded,
    StudioTourStep.presets => Icons.psychology_outlined,
    StudioTourStep.library => Icons.collections_bookmark_outlined,
    StudioTourStep.chatIntro => Icons.auto_awesome_outlined,
    StudioTourStep.chatSessions => Icons.menu_rounded,
    StudioTourStep.chatRewind => Icons.history_rounded,
    StudioTourStep.chatNewSession => Icons.maps_ugc_rounded,
    StudioTourStep.chatPlusMenu => Icons.add_circle_outline_rounded,
    StudioTourStep.chatAtMention => Icons.alternate_email_rounded,
    StudioTourStep.chatModelPicker => Icons.hub_outlined,
    StudioTourStep.chatContext => Icons.donut_large_rounded,
  };

  bool get needsScrollIntoView => switch (this) {
    StudioTourStep.engineSwitch ||
    StudioTourStep.modelSwitch ||
    StudioTourStep.resolutionPad ||
    StudioTourStep.resolutionRatio ||
    StudioTourStep.seedMode => true,
    _ => false,
  };

  double get scrollAlignment => switch (this) {
    StudioTourStep.engineSwitch => 0.15,
    StudioTourStep.modelSwitch => 0.15,
    StudioTourStep.resolutionPad || StudioTourStep.resolutionRatio => 0.18,
    StudioTourStep.seedMode => 0.5,
    _ => 0.25,
  };

  String title(AppLocalizations l10n) => switch (this) {
    StudioTourStep.account => l10n.studioTourAccountTitle,
    StudioTourStep.engineSwitch => l10n.studioTourEngineTitle,
    StudioTourStep.modelSwitch => l10n.studioTourModelTitle,
    StudioTourStep.resolutionPad => l10n.studioTourResolutionPadTitle,
    StudioTourStep.resolutionRatio => l10n.studioTourResolutionRatioTitle,
    StudioTourStep.seedMode => l10n.studioTourSeedTitle,
    StudioTourStep.presets => l10n.studioTourPresetsTitle,
    StudioTourStep.library => l10n.studioTourLibraryTitle,
    StudioTourStep.chatIntro => l10n.studioTourChatIntroTitle,
    StudioTourStep.chatSessions => l10n.studioTourChatSessionsTitle,
    StudioTourStep.chatRewind => l10n.studioTourChatRewindTitle,
    StudioTourStep.chatNewSession => l10n.studioTourChatNewSessionTitle,
    StudioTourStep.chatPlusMenu => l10n.studioTourChatPlusTitle,
    StudioTourStep.chatAtMention => l10n.studioTourChatMentionTitle,
    StudioTourStep.chatModelPicker => l10n.studioTourChatModelPickerTitle,
    StudioTourStep.chatContext => l10n.studioTourChatContextTitle,
  };

  String description(AppLocalizations l10n) => switch (this) {
    StudioTourStep.account => l10n.studioTourAccountDesc,
    StudioTourStep.engineSwitch => l10n.studioTourEngineDesc,
    StudioTourStep.modelSwitch => l10n.studioTourModelDesc,
    StudioTourStep.resolutionPad => l10n.studioTourResolutionPadDesc,
    StudioTourStep.resolutionRatio => l10n.studioTourResolutionRatioDesc,
    StudioTourStep.seedMode => l10n.studioTourSeedDesc,
    StudioTourStep.presets => l10n.studioTourPresetsDesc,
    StudioTourStep.library => l10n.studioTourLibraryDesc,
    StudioTourStep.chatIntro => l10n.studioTourChatIntroDesc,
    StudioTourStep.chatSessions => l10n.studioTourChatSessionsDesc,
    StudioTourStep.chatRewind => l10n.studioTourChatRewindDesc,
    StudioTourStep.chatNewSession => l10n.studioTourChatNewSessionDesc,
    StudioTourStep.chatPlusMenu => l10n.studioTourChatPlusDesc,
    StudioTourStep.chatAtMention => l10n.studioTourChatMentionDesc,
    StudioTourStep.chatModelPicker => l10n.studioTourChatModelPickerDesc,
    StudioTourStep.chatContext => l10n.studioTourChatContextDesc,
  };

  String entryToggleLabel(AppLocalizations l10n) => switch (this) {
    StudioTourStep.engineSwitch => l10n.studioTourEnginePreviewNovelAi,
    _ => l10n.studioTourToggleEntry,
  };

  String openedToggleLabel(AppLocalizations l10n) => switch (this) {
    StudioTourStep.engineSwitch => l10n.studioTourEnginePreviewComfyUi,
    StudioTourStep.presets ||
    StudioTourStep.library => l10n.studioTourToggleEnterPage,
    StudioTourStep.modelSwitch ||
    StudioTourStep.seedMode ||
    StudioTourStep.chatPlusMenu => l10n.studioTourToggleOpenMenu,
    _ => l10n.studioTourToggleOpenPanel,
  };
}

/// 导览卡片内部的两段式切换控制区：
/// 允许用户在「看入口位置」与「点开看真实界面」之间自由切回比对，
/// 预设步骤额外展示路径提示胶囊（设置 → AI 助手 → 预设）。
class StudioTourStepControls extends StatelessWidget {
  const StudioTourStepControls({
    super.key,
    required this.step,
    required this.previewOpened,
    required this.onPreviewOpenedChanged,
  });

  final StudioTourStep step;
  final bool previewOpened;
  final ValueChanged<bool> onPreviewOpenedChanged;

  @override
  Widget build(BuildContext context) {
    if (!step.supportsInteractivePreview) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step == StudioTourStep.presets) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.xsSm,
            ),
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Icon(Icons.settings_outlined, size: 13, color: colors.primary),
                const SizedBox(width: AppSpacing.xsSm),
                Expanded(
                  child: Text(
                    l10n.studioTourPresetsPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppSegmentedCardBar<bool>(
          items: <AppSegmentedItem<bool>>[
            AppSegmentedItem<bool>(
              value: false,
              label: step.entryToggleLabel(l10n),
            ),
            AppSegmentedItem<bool>(
              value: true,
              label: step.openedToggleLabel(l10n),
            ),
          ],
          selectedValue: previewOpened,
          expand: true,
          onValueChanged: onPreviewOpenedChanged,
        ),
      ],
    );
  }
}

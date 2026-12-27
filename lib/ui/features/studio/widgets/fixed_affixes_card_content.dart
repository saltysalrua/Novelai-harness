import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_resize_handle.dart';

/// 全局固定词缀一体化编辑卡内容 (由 PromptExtensionDeck 的 Fixed Affixes 页挂载)。
/// Prefix / Suffix 前后置词编辑区支持独立垂直拖拽调节高度。
class FixedAffixesCardContent extends StatelessWidget {
  final StudioViewModel viewModel;
  final TextEditingController prefixController;
  final TextEditingController suffixController;

  static const double _defaultPrefixHeight = 88.0;
  static const double _defaultSuffixHeight = 64.0;

  const FixedAffixesCardContent({
    super.key,
    required this.viewModel,
    required this.prefixController,
    required this.suffixController,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = viewModel.params;
    final isEnabled = params.applyFixedPrompts;

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: colors.elevatedBackground,
      borderWidth: 0,
      child: AnimatedOpacity(
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        opacity: isEnabled ? 1.0 : 0.55,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                boxShadow: context.shadowControl,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AffixFieldHeader(
                      badge: l10n.promptsPrefixBadge,
                      isPrimary: true,
                    ),
                    ResizableTextField(
                      controller: prefixController,
                      onChanged: (val) => viewModel.updateParams(
                        params.copyWith(prefixPrompt: val),
                      ),
                      hintText: '<artist>\n0.7::artist_name::, year 2026...',
                      defaultHeight: _defaultPrefixHeight,
                      initialHeight: viewModel.layout.prefixPromptHeight,
                      onHeightChanged:
                          viewModel.layout.updatePrefixPromptHeight,
                      minHeight: 44,
                      maxHeight: 400,
                      resizeTooltip: l10n.affixResizePrefixTooltip,
                      enableAutocomplete:
                          viewModel.config.enableTagAutocomplete,
                      showTranslation: viewModel.config.showTagTranslations,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.48,
                        color: colors.textPrimary,
                      ),
                      hintStyle: TextStyle(
                        fontSize: 13,
                        height: 1.48,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                boxShadow: context.shadowControl,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AffixFieldHeader(
                      badge: l10n.promptsSuffixBadge,
                      isPrimary: false,
                    ),
                    ResizableTextField(
                      controller: suffixController,
                      onChanged: (val) => viewModel.updateParams(
                        params.copyWith(suffixPrompt: val),
                      ),
                      hintText: 'very aesthetic, masterpiece...',
                      defaultHeight: _defaultSuffixHeight,
                      initialHeight: viewModel.layout.suffixPromptHeight,
                      onHeightChanged:
                          viewModel.layout.updateSuffixPromptHeight,
                      minHeight: 38,
                      maxHeight: 300,
                      resizeTooltip: l10n.affixResizeSuffixTooltip,
                      enableAutocomplete:
                          viewModel.config.enableTagAutocomplete,
                      showTranslation: viewModel.config.showTagTranslations,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.48,
                        color: colors.textPrimary,
                      ),
                      hintStyle: TextStyle(
                        fontSize: 13,
                        height: 1.48,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 排除违禁词独立卡片 (置于提示词管理页底部；只影响返回给 Agent 的参数文本，不影响实际生图)
class BannedWordsCard extends StatefulWidget {
  final StudioViewModel viewModel;

  const BannedWordsCard({super.key, required this.viewModel});

  @override
  State<BannedWordsCard> createState() => _BannedWordsCardState();
}

class _BannedWordsCardState extends State<BannedWordsCard> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.viewModel.params.bannedWords,
    );
  }

  @override
  void didUpdateWidget(covariant BannedWordsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.viewModel.params.bannedWords;
    if (_controller.text != next) {
      _controller.text = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = widget.viewModel.params;
    final enabled = params.stripBannedWords;

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: colors.elevatedBackground,
      borderWidth: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.bannedWordsTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      l10n.bannedWordsSubtitle,
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppToolChip(
                icon: enabled ? Icons.check_rounded : Icons.close_rounded,
                label: enabled
                    ? l10n.charPromptEnabled
                    : l10n.charPromptDisabled,
                isSelected: enabled,
                height: 28,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                unselectedBackgroundColor: colors.cardBackground,
                borderColor: Colors.transparent,
                onTap: () => widget.viewModel.updateParams(
                  params.copyWith(stripBannedWords: !enabled),
                ),
              ),
            ],
          ),
          AppPanelReveal(
            visible: enabled,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.base,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: TextField(
                controller: _controller,
                minLines: 2,
                maxLines: 4,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: colors.textPrimary,
                ),
                decoration: appSoftInputDecoration(
                  context,
                  hintText: l10n.bannedWordsHint,
                  outlined: false,
                  fillColor: colors.cardBackground,
                ),
                onChanged: (val) => widget.viewModel.updateParams(
                  widget.viewModel.params.copyWith(bannedWords: val),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Prefix / Suffix 区块标头 (轻量无分隔线内嵌徽标)
class _AffixFieldHeader extends StatelessWidget {
  final String badge;
  final bool isPrimary;

  const _AffixFieldHeader({required this.badge, required this.isPrimary});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm + 2,
        AppSpacing.sm,
        AppSpacing.sm,
        2,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppBadge(
          label: badge,
          variant: isPrimary
              ? AppBadgeVariant.primary
              : AppBadgeVariant.neutral,
          shape: AppBadgeShape.rounded,
          fontSize: 10.5,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          animate: false,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';

/// 模型调用错误卡片：单层轻着色容器 + 柔和灰字模型尾注 + 单行底部操作与按需展开重试记录。
class ChatModelErrorCard extends StatefulWidget {
  final String message;
  final String? modelLabel;
  final List<String> attemptReasons;
  final VoidCallback? onDismiss;
  final VoidCallback? onQuickRetry;
  final VoidCallback? onRetryUntilSuccess;

  const ChatModelErrorCard({
    super.key,
    required this.message,
    this.modelLabel,
    this.attemptReasons = const [],
    this.onDismiss,
    this.onQuickRetry,
    this.onRetryUntilSuccess,
  });

  @override
  State<ChatModelErrorCard> createState() => _ChatModelErrorCardState();
}

class _ChatModelErrorCardState extends State<ChatModelErrorCard> {
  bool _historyExpanded = false;

  String _buildCopyText() {
    final buf = StringBuffer();
    if (widget.modelLabel != null && widget.modelLabel!.trim().isNotEmpty) {
      buf.writeln('[${widget.modelLabel!.trim()}]');
    }
    buf.write(widget.message.trim());
    if (widget.attemptReasons.isNotEmpty) {
      buf.writeln();
      for (final reason in widget.attemptReasons) {
        buf.writeln(reason);
      }
    }
    return buf.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final title = l10n?.chatModelErrorTitle ?? '模型调用失败';
    final dismissTooltip = l10n?.chatModelErrorDismissTooltip ?? '关闭错误提示';
    final copyTooltip = l10n?.chatCopyMessageTooltip ?? '复制内容';
    final copiedTooltip = l10n?.commonCopied ?? '已复制';
    final label = widget.modelLabel?.trim();
    final hasActions =
        widget.onQuickRetry != null || widget.onRetryUntilSuccess != null;
    final hasHistory = widget.attemptReasons.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppSoftContainer(
        radius: AppRadius.lg,
        padding: const EdgeInsets.all(AppSpacing.md),
        backgroundColor: context.adaptiveTintSurface(
          colors.error,
          lightAlpha: 0.065,
          darkAlpha: 0.11,
        ),
        border: Border.all(
          color: colors.error.withValues(
            alpha: context.showSurfaceBorders
                ? AppOpacity.borderActive
                : AppOpacity.tintStrong,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIconLabel(
                        leading: Icon(
                          Icons.error_outline_rounded,
                          size: 15,
                          color: colors.error,
                        ),
                        label: title,
                        gap: AppSpacing.xs,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.error,
                        ),
                      ),
                      if (label != null && label.isNotEmpty) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            '· $label',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SelectionContainer.disabled(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MessageCopyButton(
                        key: const ValueKey('chat_model_error_copy_button'),
                        text: _buildCopyText(),
                        size: 26,
                        iconColor: colors.textSecondary,
                        copyTooltip: copyTooltip,
                        copiedTooltip: copiedTooltip,
                      ),
                      if (widget.onDismiss != null)
                        AppIconButton(
                          key: const ValueKey(
                            'chat_model_error_dismiss_button',
                          ),
                          icon: Icons.close_rounded,
                          size: 26,
                          iconSize: 15,
                          radius: AppRadius.pill,
                          iconColor: colors.textSecondary,
                          tooltip: dismissTooltip,
                          variant: AppIconButtonVariant.ghost,
                          onPressed: widget.onDismiss,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            BoundedSelectableText(
              text: widget.message.trim(),
              maxHeight: 180,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.48,
                color: colors.textPrimary,
              ),
            ),
            if (hasHistory || hasActions) ...[
              const SizedBox(height: AppSpacing.sm),
              SelectionContainer.disabled(
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (hasHistory)
                        AppTactileSurface(
                          key: const ValueKey(
                            'chat_model_error_history_toggle',
                          ),
                          tier: AppTactileTier.micro,
                          onTap: () => setState(
                            () => _historyExpanded = !_historyExpanded,
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          focusBorderRadius: BorderRadius.circular(
                            AppRadius.sm,
                          ),
                          hoverColor: context.ghostHoverColor,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                            vertical: AppSpacing.xs,
                          ),
                          semanticButton: true,
                          child: AppIconLabel(
                            leading: AnimatedRotation(
                              turns: _historyExpanded ? 0.25 : 0.0,
                              duration: AppMotion.resolveDuration(
                                context,
                                AppMotionDurations.fast,
                              ),
                              curve: AppMotionCurves.smoothOut,
                              child: Icon(
                                Icons.keyboard_arrow_right_rounded,
                                size: 14,
                                color: colors.textMuted,
                              ),
                            ),
                            label:
                                l10n?.chatModelErrorRetryHistory(
                                  widget.attemptReasons.length,
                                ) ??
                                '${widget.attemptReasons.length} 次重试',
                            gap: AppSpacing.xs,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.textSecondary,
                            ),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                      if (hasActions)
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (widget.onRetryUntilSuccess != null)
                              AppActionButton(
                                key: const ValueKey(
                                  'chat_model_error_retry_until_success',
                                ),
                                label:
                                    l10n?.chatModelErrorRetryUntilSuccess ??
                                    '持续重试',
                                variant: AppActionButtonVariant.ghost,
                                height: 28,
                                radius: AppRadius.pill,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                ),
                                onPressed: widget.onRetryUntilSuccess,
                              ),
                            if (widget.onQuickRetry != null)
                              AppActionButton(
                                key: const ValueKey(
                                  'chat_model_error_quick_retry',
                                ),
                                icon: Icons.refresh_rounded,
                                label: l10n?.chatModelErrorQuickRetry ?? '重试',
                                variant: AppActionButtonVariant.primary,
                                height: 28,
                                radius: AppRadius.pill,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                ),
                                onPressed: widget.onQuickRetry,
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (hasHistory)
              AppPanelReveal(
                visible: _historyExpanded,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Divider(
                      height: AppSpacing.md,
                      color: colors.error.withValues(
                        alpha: AppOpacity.tintStrong,
                      ),
                    ),
                    BoundedSelectableText(
                      text: widget.attemptReasons.join('\n'),
                      maxHeight: 150,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        color: colors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

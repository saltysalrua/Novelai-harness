import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';

/// Agent 卡片内嵌的模型调用错误卡片（纯参数驱动，不写入 LLM 协议历史）
class ChatModelErrorCard extends StatelessWidget {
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

  String _buildCopyText() {
    final buf = StringBuffer();
    if (modelLabel != null && modelLabel!.trim().isNotEmpty) {
      buf.writeln('[${modelLabel!.trim()}]');
    }
    buf.write(message.trim());
    if (attemptReasons.isNotEmpty) {
      buf.writeln();
      for (final reason in attemptReasons) {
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
    final label = modelLabel?.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.sm,
          10,
        ),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.error.withValues(alpha: context.isDarkMode ? 0.12 : 0.08),
            colors.cardBackground,
          ),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(
            color: colors.error.withValues(
              alpha: context.isFlatShadowMode ? 0.42 : 0.22,
            ),
          ),
          boxShadow: context.shadowSurface,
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
                        gap: 5,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.error,
                        ),
                      ),
                      if (label != null && label.isNotEmpty) ...[
                        const SizedBox(width: 6),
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
                      if (onDismiss != null)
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
                          onPressed: onDismiss,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.xs,
                right: AppSpacing.xs,
              ),
              child: BoundedSelectableText(
                text: message,
                maxHeight: 220,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (attemptReasons.isNotEmpty) ...[
              const SizedBox(height: 6),
              CollapsibleTile(
                margin: EdgeInsets.zero,
                borderRadius: AppRadius.sm,
                inlineChevron: true,
                rotateChevronRightToDown: true,
                headerPadding: const EdgeInsets.symmetric(
                  horizontal: 0,
                  vertical: 2,
                ),
                bodyPadding: const EdgeInsets.fromLTRB(
                  0,
                  AppSpacing.xs,
                  AppSpacing.xs,
                  2,
                ),
                header: SelectionContainer.disabled(
                  child: Text(
                    l10n?.chatModelErrorRetryHistory(attemptReasons.length) ??
                        '重试记录（${attemptReasons.length} 次）',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                bodyBuilder: (context) => Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: context.flatFallbackBorder,
                    boxShadow: context.shadowControl,
                  ),
                  child: BoundedSelectableText(
                    text: attemptReasons.join('\n'),
                    maxHeight: 160,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ],
            if (onQuickRetry != null || onRetryUntilSuccess != null) ...[
              const SizedBox(height: AppSpacing.sm),
              SelectionContainer.disabled(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (onQuickRetry != null)
                      AppActionButton(
                        key: const ValueKey('chat_model_error_quick_retry'),
                        icon: Icons.refresh_rounded,
                        label: l10n?.chatModelErrorQuickRetry ?? '快速重试',
                        variant: AppActionButtonVariant.primary,
                        height: 28,
                        radius: AppRadius.pill,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        onPressed: onQuickRetry,
                      ),
                    if (onRetryUntilSuccess != null)
                      AppActionButton(
                        key: const ValueKey(
                          'chat_model_error_retry_until_success',
                        ),
                        icon: Icons.all_inclusive_rounded,
                        label:
                            l10n?.chatModelErrorRetryUntilSuccess ?? '重试直到成功',
                        variant: AppActionButtonVariant.outlined,
                        height: 28,
                        radius: AppRadius.pill,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        onPressed: onRetryUntilSuccess,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

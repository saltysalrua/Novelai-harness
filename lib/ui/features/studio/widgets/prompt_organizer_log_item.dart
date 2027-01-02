import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/view_models/inbox_organizer_models.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';

/// 待整理区后台整理时间线单条日志项（无状态、纯参数驱动）
class PromptOrganizerLogItem extends StatelessWidget {
  final InboxOrganizerLogEntry entry;
  final bool isLive;

  const PromptOrganizerLogItem({
    super.key,
    required this.entry,
    this.isLive = false,
  });

  static const double _trackWidth = 18.0;
  static const double _trackGap = 8.0;
  static const double _contentIndent = _trackWidth + _trackGap;

  static final DateFormat _timeFormat = DateFormat('HH:mm:ss');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

  static String _formatTime(DateTime timestamp) {
    return _timeFormat.format(timestamp.toLocal());
  }

  static String _singleLinePreview(String raw) {
    return raw.replaceAll(_whitespaceRegex, ' ').trim();
  }

  static String _prettyBodyText(String raw) {
    final trimmed = raw.trim();
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        final decoded = jsonDecode(trimmed);
        return _prettyJsonEncoder.convert(decoded);
      } catch (_) {
        return trimmed;
      }
    }
    return trimmed;
  }

  String _resolvedSingleLinePreview() {
    return isLive
        ? _singleLinePreview(entry.text)
        : entry.singleLinePreview(_singleLinePreview);
  }

  String _resolvedPrettyBodyText() {
    return isLive
        ? _prettyBodyText(entry.text)
        : entry.prettyBodyText(_prettyBodyText);
  }

  static IconData _toolIcon(String? title) {
    final name = title?.trim() ?? '';
    return switch (name) {
      'prompt_library' => Icons.auto_stories_outlined,
      'generate_library_preview' => Icons.image_outlined,
      _ => Icons.build_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final timeStr = isLive
        ? _formatTime(entry.timestamp)
        : entry.formattedTime(_formatTime);

    return switch (entry.kind) {
      InboxOrganizerLogKind.error => _buildErrorCard(context, timeStr),
      InboxOrganizerLogKind.thought => _buildThoughtRow(context, timeStr),
      InboxOrganizerLogKind.toolCall => _buildCollapsibleStep(
        context,
        icon: _toolIcon(entry.title),
        iconColor: colors.textSecondary,
        title: entry.title?.isNotEmpty == true
            ? entry.title!
            : l10n.organizerLogFallbackToolCall,
        titleColor: colors.textPrimary,
        summary: _resolvedSingleLinePreview(),
        summaryColor: colors.textMuted,
        bodyTextBuilder: _resolvedPrettyBodyText,
        bodyColor: colors.textSecondary,
        monoBody: true,
        timeStr: timeStr,
      ),
      InboxOrganizerLogKind.toolResult => _buildCollapsibleStep(
        context,
        icon: entry.isError
            ? Icons.error_outline_rounded
            : Icons.check_circle_outline_rounded,
        iconColor: entry.isError ? colors.error : colors.success,
        title: entry.title?.isNotEmpty == true
            ? entry.title!
            : l10n.organizerLogFallbackToolResult,
        titleColor: entry.isError ? colors.error : colors.textPrimary,
        summary: _resolvedSingleLinePreview(),
        summaryColor: entry.isError
            ? colors.error.withValues(alpha: AppOpacity.mutedHoverStrong)
            : colors.textMuted,
        bodyTextBuilder: entry.text.trim,
        bodyColor: entry.isError ? colors.error : colors.textSecondary,
        monoBody: false,
        timeStr: timeStr,
      ),
      InboxOrganizerLogKind.content => _buildContentBlock(context, timeStr),
      InboxOrganizerLogKind.system => _buildSystemRow(context, timeStr),
    };
  }

  Widget _buildErrorCard(BuildContext context, String timeStr) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = entry.title?.isNotEmpty == true
        ? entry.title!
        : l10n.organizerLogFallbackError;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.smMd,
          AppSpacing.sm,
          AppSpacing.smMd,
          AppSpacing.smMd,
        ),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: AppOpacity.tintSubtle),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: colors.error.withValues(alpha: AppOpacity.borderSubtle),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: AppIconLabel(
                    leading: Icon(
                      Icons.error_outline_rounded,
                      size: 14,
                      color: colors.error,
                    ),
                    label: title,
                    gap: 5,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.error,
                    ),
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            BoundedSelectableText(
              text: entry.text,
              maxHeight: 160,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThoughtRow(BuildContext context, String timeStr) {
    final colors = context.colors;
    final l10n = context.l10n;
    final preview = isLive ? '' : _resolvedSingleLinePreview();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
      child: CollapsibleTile(
        margin: EdgeInsets.zero,
        borderRadius: AppRadius.sm,
        inlineChevron: true,
        rotateChevronRightToDown: true,
        isExpanded: isLive ? true : null,
        headerPadding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        bodyPadding: const EdgeInsets.fromLTRB(
          _contentIndent,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xxs,
        ),
        header: Row(
          children: [
            SizedBox(
              width: _trackWidth,
              height: 18,
              child: Center(
                child: Icon(
                  Icons.psychology_alt_outlined,
                  size: 14,
                  color: colors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: _trackGap),
            Text(
              isLive ? l10n.organizerLogThinkingLive : l10n.chatThinkingProcess,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.textSecondary,
              ),
            ),
            if (!isLive && preview.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ),
            ] else
              const Spacer(),
            const SizedBox(width: AppSpacing.sm),
            Text(
              timeStr,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                color: colors.textMuted.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
              ),
            ),
          ],
        ),
        bodyBuilder: (context) => Container(
          padding: const EdgeInsets.only(left: AppSpacing.smMd),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: colors.borderDefault, width: 2),
            ),
          ),
          child: BoundedSelectableText(
            text: entry.text.trim(),
            maxHeight: 160,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: colors.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsibleStep(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required Color titleColor,
    required String summary,
    required Color summaryColor,
    required String Function() bodyTextBuilder,
    required Color bodyColor,
    required bool monoBody,
    required String timeStr,
  }) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: CollapsibleTile(
        margin: EdgeInsets.zero,
        borderRadius: AppRadius.sm,
        inlineChevron: true,
        rotateChevronRightToDown: true,
        headerPadding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        bodyPadding: const EdgeInsets.fromLTRB(
          _contentIndent,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
        ),
        header: Row(
          children: [
            SizedBox(
              width: _trackWidth,
              height: 18,
              child: Center(child: Icon(icon, size: 14, color: iconColor)),
            ),
            const SizedBox(width: _trackGap),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: titleColor,
                ),
              ),
            ),
            if (summary.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: summaryColor),
                ),
              ),
            ] else
              const Spacer(),
            const SizedBox(width: AppSpacing.sm),
            Text(
              timeStr,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                color: colors.textMuted.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
              ),
            ),
          ],
        ),
        bodyBuilder: (context) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.elevatedBackground.withValues(
              alpha: AppOpacity.mutedHoverStrong,
            ),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: BoundedSelectableText(
            text: bodyTextBuilder(),
            maxHeight: 180,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: monoBody ? AppTheme.monoFontFamily : null,
              fontFamilyFallback: monoBody
                  ? AppTheme.monoFontFamilyFallback
                  : null,
              color: bodyColor,
              height: 1.45,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContentBlock(BuildContext context, String timeStr) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(
        top: AppSpacing.xxs,
        bottom: AppSpacing.sm,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.smMd,
          AppSpacing.sm,
          AppSpacing.smMd,
          AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colors.elevatedBackground.withValues(
            alpha: AppOpacity.mutedFill,
          ),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: AppIconLabel(
                    leading: Icon(
                      Icons.summarize_outlined,
                      size: 13.5,
                      color: colors.primary,
                    ),
                    label: isLive
                        ? l10n.organizerLogSummarizingLive
                        : l10n.organizerLogReportTitle,
                    gap: 5,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    color: colors.textMuted.withValues(
                      alpha: AppOpacity.mutedHoverStrong,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              entry.text.trim(),
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSystemRow(BuildContext context, String timeStr) {
    final colors = context.colors;
    final hasTitle = entry.title != null && entry.title!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _trackWidth,
            height: 18,
            child: Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.textMuted.withValues(
                    alpha: AppOpacity.mutedSoft,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: _trackGap),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (hasTitle)
                    TextSpan(
                      text: '${entry.title!} · ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  TextSpan(
                    text: entry.text,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            timeStr,
            style: TextStyle(
              fontSize: 10.5,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              color: colors.textMuted.withValues(
                alpha: AppOpacity.mutedHoverStrong,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

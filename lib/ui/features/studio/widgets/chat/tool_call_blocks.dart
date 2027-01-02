import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_media_action_scope.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_argument_summary.dart'
    show summarizeToolArguments;
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_display_formatter.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_image_thumbnail.dart'
    show ChatBrokenImageFallback;
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';

export 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart'
    show
        kChatTimelineContentIndent,
        kChatTimelineNodeAxisCenterY,
        kChatTimelineNodeBoxHeight,
        kChatTimelineThoughtTextIndent,
        kChatTimelineTrackAxisOffset,
        kChatTimelineTrackGap,
        kChatTimelineTrackWidth;

part 'tool_call_blocks_args.dart';
part 'tool_call_blocks_media.dart';
part 'tool_call_blocks_metadata.dart';
part 'tool_call_blocks_pipeline.dart';
part 'tool_call_blocks_result.dart';

/// 时间线工具步骤行：
/// 未展开时无边框单行展示；点击展开为单层轻底色卡片（零嵌套子盒、零工程标题行），
/// 默认呈现人类可读的参数与批处理子步骤视图，右上角极轻 `{}` 图标按需切回原始 JSON。
class ToolCallBlock extends StatefulWidget {
  final ToolCall call;
  final AgentMessage? result;
  final bool isActive;

  /// 是否在本块内部直出工具结果附图 (在 [AgentProcessTimeline] 内为 false，由外层统一置顶直出)
  final bool showInlineImage;

  const ToolCallBlock({
    super.key,
    required this.call,
    this.result,
    this.isActive = false,
    this.showInlineImage = true,
  });

  @override
  State<ToolCallBlock> createState() => _ToolCallBlockState();
}

class _ToolCallBlockState extends State<ToolCallBlock> {
  bool _showRawJson = false;
  final Set<String> _expandedKeys = <String>{};

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final pairedResult = widget.result;
    final running = pairedResult == null && widget.isActive;
    final isError = pairedResult?.isError ?? false;
    final meta = describeToolStep(widget.call, pairedResult, l10n);

    var effectiveIconTool = widget.call.name;
    if (widget.call.name == 'run_pipeline') {
      final parsedSteps = parsePipelineSteps(widget.call.arguments);
      if (parsedSteps.length == 1) {
        effectiveIconTool = parsedSteps.first.toolName;
      }
    }

    final iconColor = isError
        ? colors.error
        : (running ? colors.primary : colors.textSecondary);
    final statusIcon = isError
        ? Icons.error_outline_rounded
        : toolSemanticIcon(effectiveIconTool);

    final leadingIndicator = SizedBox(
      width: kChatTimelineTrackWidth,
      height: kChatTimelineNodeBoxHeight,
      child: Center(
        child: AppIconSwap(
          swapKey: running
              ? 'running'
              : (pairedResult == null ? 'pending' : isError),
          enableBlur: false,
          duration: AppMotionDurations.quick,
          child: running
              ? const AppMatrixDotLoader.inlineOrbit(key: ValueKey('running'))
              : Icon(
                  statusIcon,
                  key: ValueKey(pairedResult == null ? 'pending' : isError),
                  size: 16,
                  color: iconColor,
                ),
        ),
      ),
    );

    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      color: isError ? colors.error : colors.textPrimary,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final subtitleStyle = TextStyle(
      fontSize: 12.5,
      color: isError
          ? colors.error.withValues(alpha: AppOpacity.mutedHoverStrong)
          : colors.textMuted,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final headerLabelWidget = SelectionContainer.disabled(
      child: running
          ? AppShimmerText(
              text: meta.subtitle.isEmpty
                  ? meta.title
                  : '${meta.title}  ${meta.subtitle}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              baseColor: colors.textSecondary,
              highlightColor: colors.textPrimary,
              style: titleStyle,
            )
          : Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: meta.title, style: titleStyle),
                  if (meta.subtitle.isNotEmpty) ...[
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: SizedBox(width: AppSpacing.sm),
                    ),
                    TextSpan(text: meta.subtitle, style: subtitleStyle),
                  ],
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CollapsibleTile(
          margin: EdgeInsets.zero,
          borderRadius: AppRadius.md,
          showChevron: false,
          headerPadding: const EdgeInsets.symmetric(
            horizontal: 0,
            vertical: AppSpacing.xxs,
          ),
          bodyPadding: const EdgeInsets.fromLTRB(
            kChatTimelineContentIndent,
            AppSpacing.xsSm,
            0,
            AppSpacing.xxs,
          ),
          header: AppIconLabel(
            leading: leadingIndicator,
            gap: kChatTimelineTrackGap,
            label: meta.title,
            style: titleStyle,
            mainAxisSize: MainAxisSize.max,
            labelWidget: headerLabelWidget,
          ),
          bodyBuilder: (context) => _buildExpandedSurface(
            context,
            pairedResult: pairedResult,
            isError: isError,
          ),
        ),
        if (widget.showInlineImage && (pairedResult?.hasToolImage ?? false))
          ToolOutputImagePreview(
            filePath: pairedResult!.imageFilePath,
            bytes: pairedResult.imageFilePath == null
                ? pairedResult.imageBytes
                : null,
            loadBytes: pairedResult.loadImageBytes,
          ),
      ],
    );
  }

  Widget _buildExpandedSurface(
    BuildContext context, {
    required AgentMessage? pairedResult,
    required bool isError,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final args = widget.call.arguments;
    final hasArgs = args.isNotEmpty;
    final hasResult =
        pairedResult != null && pairedResult.content.trim().isNotEmpty;
    final pipelineSteps = widget.call.name == 'run_pipeline'
        ? parsePipelineSteps(args)
        : const <PipelineStepSpec>[];
    final usePipelineView = !_showRawJson && pipelineSteps.isNotEmpty;

    final rawJsonButton = SelectionContainer.disabled(
      child: AppIconButton(
        key: const ValueKey('tool_raw_json_toggle'),
        icon: _showRawJson ? Icons.notes_rounded : Icons.data_object_rounded,
        size: 22,
        iconSize: 13.5,
        radius: AppRadius.sm,
        iconColor: _showRawJson ? colors.primary : colors.textMuted,
        tooltip: l10n.chatToolToggleJsonTooltip,
        variant: AppIconButtonVariant.ghost,
        onPressed: () => setState(() => _showRawJson = !_showRawJson),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground.withValues(
          alpha: AppOpacity.mutedHoverStrong,
        ),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: isError
              ? colors.error.withValues(alpha: AppOpacity.borderSubtle)
              : colors.borderSubtle,
        ),
      ),
      child: usePipelineView
          ? _PipelineBatchBody(
              steps: pipelineSteps,
              vars: toSafeStringMap(args['vars']),
              resultContent: pairedResult?.content,
              isError: isError,
              expandedKeys: _expandedKeys,
              onToggleKey: _toggleExpandedKey,
              trailingToggle: rawJsonButton,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasArgs)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _showRawJson
                            ? _AlignedActionContent(
                                child: SelectableText(
                                  const JsonEncoder.withIndent('  ')
                                      .convert(args),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontFamily: AppTheme.monoFontFamily,
                                    fontFamilyFallback:
                                        AppTheme.monoFontFamilyFallback,
                                    color: colors.textSecondary,
                                    height: 1.45,
                                    leadingDistribution:
                                        TextLeadingDistribution.even,
                                  ),
                                ),
                              )
                            : _ToolCompactKeyValueList(
                                toolName: widget.call.name,
                                arguments: args,
                                expandedKeys: _expandedKeys,
                                onToggleKey: _toggleExpandedKey,
                                alignFirstRowWithActionButton: true,
                              ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      rawJsonButton,
                    ],
                  ),
                if (hasArgs && hasResult)
                  Divider(height: AppSpacing.mdLg, color: colors.borderSubtle),
                if (hasResult)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _AlignedActionContent(
                          child: BoundedSelectableText(
                            text: pairedResult.content,
                            maxHeight: 260,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: AppTheme.monoFontFamily,
                              fontFamilyFallback:
                                  AppTheme.monoFontFamilyFallback,
                              color: isError
                                  ? colors.error
                                  : colors.textSecondary,
                              height: 1.45,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      SelectionContainer.disabled(
                        child: MessageCopyButton(
                          text: pairedResult.content,
                          size: 22,
                          iconColor: colors.textMuted,
                          copyTooltip: l10n.chatCopyMessageTooltip,
                          copiedTooltip: l10n.commonCopied,
                        ),
                      ),
                    ],
                  ),
                if (pairedResult != null &&
                    pairedResult.toolDetailImages.isNotEmpty) ...[
                  if (hasArgs || hasResult)
                    Divider(
                      height: AppSpacing.mdLg,
                      color: colors.borderSubtle,
                    ),
                  ChatDeliveredMediaGallery(
                    images: pairedResult.toolDetailImages,
                    maxSingleHeight: 220,
                  ),
                ],
              ],
            ),
    );
  }

  void _toggleExpandedKey(String key) {
    setState(() {
      if (!_expandedKeys.remove(key)) {
        _expandedKeys.add(key);
      }
    });
  }
}

/// 将单行/多行主体内容与右侧 24px 按钮（`AppIconButton` / `MessageCopyButton`）保持中轴对齐
class _AlignedActionContent extends StatelessWidget {
  final Widget child;

  const _AlignedActionContent({required this.child});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 24),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }
}

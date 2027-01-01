import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/types.dart';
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

typedef ToolDisplayMeta = ({String title, String subtitle});

/// 将内部工具名映射为简洁自然的人类可读标题
String humanizeToolName(String toolName, AppLocalizations l10n) {
  return switch (toolName) {
    'novelai_generate' => l10n.chatToolNameGenerate,
    'novelai_upscale' => l10n.chatToolNameUpscale,
    'novelai_inpaint' => l10n.chatToolNameInpaint,
    'get_inpaint_geometry' => l10n.chatToolNameGetInpaintGeometry,
    'ai_edit_image' => l10n.chatToolNameAiEditImage,
    'novelai_suggest_tags' => l10n.chatToolNameSuggestTags,
    'novelai_account_info' => l10n.chatToolNameAccountInfo,
    'get_studio_parameters' => l10n.chatToolNameGetStudioParameters,
    'update_studio_parameters' => l10n.chatToolNameUpdateStudioParameters,
    'run_pipeline' => l10n.chatToolNameRunPipeline,
    'view_canvas_image' => l10n.chatToolNameViewCanvasImage,
    'view_image_annotations' => l10n.chatToolNameViewAnnotations,
    'add_image_annotation' => l10n.chatToolNameAddAnnotation,
    'update_image_annotation' => l10n.chatToolNameUpdateAnnotation,
    'remove_image_annotation' => l10n.chatToolNameRemoveAnnotation,
    'clear_image_annotations' => l10n.chatToolNameClearAnnotations,
    'image_annotations' => l10n.chatToolNameManageAnnotations,
    'list_character_prompts' => l10n.chatToolNameListCharacterPrompts,
    'add_character_prompt' => l10n.chatToolNameAddCharacterPrompt,
    'update_character_prompt' => l10n.chatToolNameUpdateCharacterPrompt,
    'remove_character_prompt' => l10n.chatToolNameRemoveCharacterPrompt,
    'character_prompts' => l10n.chatToolNameManageCharacterPrompts,
    'reference_guides' => l10n.chatToolNameReferenceGuides,
    'danbooru_search_tags' ||
    'search_danbooru_tags' => l10n.chatToolNameDanbooruSearchTags,
    'danbooru_related_tags' => l10n.chatToolNameDanbooruRelatedTags,
    'danbooru_recommend_artists' => l10n.chatToolNameDanbooruRecommendArtists,
    'danbooru_tags' => l10n.chatToolNameDanbooruTags,
    'search_prompt_library' => l10n.chatToolNameSearchPromptLibrary,
    'add_prompt_library_entry' => l10n.chatToolNameAddPromptLibraryEntry,
    'update_prompt_library_entry' => l10n.chatToolNameUpdatePromptLibraryEntry,
    'delete_prompt_library_entry' => l10n.chatToolNameDeletePromptLibraryEntry,
    'set_prompt_library_preview' => l10n.chatToolNameSetPromptLibraryPreview,
    'generate_library_preview' => l10n.chatToolNameGenerateLibraryPreview,
    'prompt_library' => l10n.chatToolNamePromptLibrary,
    'web_search' => l10n.chatToolNameWebSearch,
    'web_extract' => l10n.chatToolNameWebExtract,
    'web_research' => l10n.chatToolNameWebResearch,
    'get_search_domains' => l10n.chatToolNameGetSearchDomains,
    'load_skill' => l10n.chatToolNameLoadSkill,
    'context_memory' => l10n.chatToolNameContextMemory,
    'describe_tools' => l10n.chatToolNameDescribeTools,
    'ask_user' => l10n.chatToolNameAskUser,
    'workspace_files' => l10n.chatToolNameWorkspaceFiles,
    'workspace_exec' => l10n.chatToolNameWorkspaceExec,
    'workspace_media_bridge' => l10n.chatToolNameWorkspaceMediaBridge,
    'send_chat_image' => l10n.chatToolNameSendChatImage,
    _ => toolName,
  };
}

/// 生成干净的工具步骤标题与副标题，剥离冗长前缀、重复套话与工程噪声
ToolDisplayMeta describeToolStep(
  ToolCall call,
  AgentMessage? result,
  AppLocalizations l10n,
) {
  final isError = result?.isError ?? false;

  // 特殊处理 run_pipeline：按子步骤提取清晰的人类可读动作与步内核心摘要
  if (call.name == 'run_pipeline') {
    final steps = parsePipelineSteps(call.arguments);
    if (steps.length == 1) {
      final only = steps.first;
      return (
        title: humanizeToolName(only.toolName, l10n),
        subtitle: isError
            ? firstCleanProcessLine(result?.content ?? '')
            : extractToolStepSubtitle(only.toolName, only.args, l10n),
      );
    }
    if (steps.length > 1) {
      final subLabels = [
        for (final step in steps) humanizeToolName(step.toolName, l10n),
      ];
      return (
        title: l10n.chatToolPipelineSteps(steps.length),
        subtitle: isError
            ? firstCleanProcessLine(result?.content ?? '')
            : subLabels.take(3).join(' → ') + (subLabels.length > 3 ? '…' : ''),
      );
    }
  }

  final title = humanizeToolName(call.name, l10n);
  final isKnownTool = title != call.name;

  if (isError) {
    final errLine = firstCleanProcessLine(result?.content ?? '');
    return (title: title, subtitle: errLine);
  }

  final structuredSubtitle = extractToolStepSubtitle(
    call.name,
    call.arguments,
    l10n,
  );
  if (isKnownTool && structuredSubtitle.isNotEmpty) {
    return (title: title, subtitle: structuredSubtitle);
  }

  if (isKnownTool) {
    return (title: title, subtitle: '');
  }

  // 未知/第三方工具：保留清洗后的结果摘要或可读参数摘要
  final resultLine = result != null && result.content.trim().isNotEmpty
      ? firstCleanProcessLine(result.content)
      : '';
  return (
    title: title,
    subtitle: resultLine.isNotEmpty
        ? resultLine
        : (structuredSubtitle.isNotEmpty
              ? structuredSubtitle
              : summarizeToolArguments(call.arguments)),
  );
}

/// 按工具名匹配轻盈的单色细线语义图标 (对齐 Gemini 极简时间线风格)
IconData toolSemanticIcon(String toolName) {
  final lower = toolName.toLowerCase();
  if (lower.contains('generate') ||
      lower.contains('upscale') ||
      lower.contains('send_chat_image') ||
      lower.contains('media_bridge')) {
    return Icons.image_outlined;
  }
  if (lower.contains('inpaint') || lower.contains('edit')) {
    return Icons.auto_fix_high_outlined;
  }
  if (lower.contains('annotation') || lower.contains('canvas')) {
    return Icons.draw_outlined;
  }
  if (lower.contains('search') ||
      lower.contains('danbooru') ||
      lower.contains('web')) {
    return Icons.search_rounded;
  }
  if (lower.contains('library') || lower.contains('prompt_combo')) {
    return Icons.collections_bookmark_outlined;
  }
  if (lower.contains('pipeline')) {
    return Icons.layers_outlined;
  }
  if (lower.contains('param') ||
      lower.contains('character') ||
      lower.contains('reference')) {
    return Icons.tune_rounded;
  }
  if (lower.contains('skill') ||
      lower.contains('memory') ||
      lower.contains('describe')) {
    return Icons.description_outlined;
  }
  return Icons.build_outlined;
}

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
      color: isError
          ? colors.error
          : colors.textPrimary.withValues(alpha: 0.88),
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final subtitleStyle = TextStyle(
      fontSize: 12.5,
      color: isError ? colors.error.withValues(alpha: 0.85) : colors.textMuted,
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
                                  const JsonEncoder.withIndent(
                                    '  ',
                                  ).convert(args),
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

/// `run_pipeline` 专属批处理结构化视图：按步骤顺序呈现子工具名、人类可读参数、状态与分段结果
class _PipelineBatchBody extends StatelessWidget {
  final List<PipelineStepSpec> steps;
  final Map<String, dynamic> vars;
  final String? resultContent;
  final bool isError;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final Widget trailingToggle;

  const _PipelineBatchBody({
    required this.steps,
    required this.vars,
    required this.resultContent,
    required this.isError,
    required this.expandedKeys,
    required this.onToggleKey,
    required this.trailingToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final outcomes = parsePipelineReport(resultContent);
    final hasRawResult =
        resultContent != null && resultContent!.trim().isNotEmpty;
    final hasUnmatchedResult = hasRawResult && outcomes.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (vars.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _AlignedActionContent(
                      child: Text(
                        l10n.chatToolBatchVarsLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                          height: 1.4,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _ToolCompactKeyValueList(
                      toolName: 'run_pipeline',
                      arguments: vars,
                      expandedKeys: expandedKeys,
                      onToggleKey: onToggleKey,
                      keyPrefix: 'vars:',
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              trailingToggle,
            ],
          ),
          Divider(height: AppSpacing.mdLg, color: colors.borderSubtle),
        ],
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) Divider(height: AppSpacing.md, color: colors.borderSubtle),
          _PipelineStepCard(
            step: steps[i],
            outcome: outcomes[steps[i].id],
            expandedKeys: expandedKeys,
            onToggleKey: onToggleKey,
            trailingAction: vars.isEmpty && i == 0 ? trailingToggle : null,
          ),
        ],
        if (hasUnmatchedResult) ...[
          Divider(height: AppSpacing.mdLg, color: colors.borderSubtle),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _AlignedActionContent(
                  child: BoundedSelectableText(
                    text: resultContent!,
                    maxHeight: 220,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: isError ? colors.error : colors.textSecondary,
                      height: 1.45,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              SelectionContainer.disabled(
                child: MessageCopyButton(
                  text: resultContent!,
                  size: 22,
                  iconColor: colors.textMuted,
                  copyTooltip: l10n.chatCopyMessageTooltip,
                  copiedTooltip: l10n.commonCopied,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PipelineStepCard extends StatelessWidget {
  final PipelineStepSpec step;
  final PipelineStepOutcome? outcome;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final Widget? trailingAction;

  const _PipelineStepCard({
    required this.step,
    required this.outcome,
    required this.expandedKeys,
    required this.onToggleKey,
    this.trailingAction,
  });

  static const int _resultTruncateLimit = 180;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = humanizeToolName(step.toolName, l10n);
    final subtitle = extractToolStepSubtitle(step.toolName, step.args, l10n);
    final status = outcome?.status ?? PipelineStepStatus.pending;
    final outputText = outcome?.content ?? '';
    final showOutput = outputText.isNotEmpty && !outputText.startsWith('完成 (');
    final resultToggleKey = 'pipeline_out:${step.index}:${step.id}';
    final isResultExpanded = expandedKeys.contains(resultToggleKey);
    final resultLineCount = '\n'.allMatches(outputText).length + 1;
    final canTruncateResult =
        outputText.length > _resultTruncateLimit || resultLineCount > 3;
    final displayOutput = canTruncateResult && !isResultExpanded
        ? (outputText.length > _resultTruncateLimit
              ? '${outputText.substring(0, _resultTruncateLimit)}…'
              : '${outputText.split('\n').take(3).join('\n')}…')
        : outputText;

    final statusColor = switch (status) {
      PipelineStepStatus.failed => colors.error,
      PipelineStepStatus.skipped => colors.textMuted,
      PipelineStepStatus.done => colors.textMuted,
      PipelineStepStatus.pending => colors.primary,
    };

    final statusLabel = switch (status) {
      PipelineStepStatus.failed => l10n.chatToolBatchStepFailed,
      PipelineStepStatus.skipped => l10n.chatToolBatchStepSkipped,
      PipelineStepStatus.done => l10n.chatToolBatchStepDone,
      PipelineStepStatus.pending => '',
    };

    final stepTitleStyle = TextStyle(
      fontSize: 12.0,
      fontWeight: FontWeight.w500,
      color: status == PipelineStepStatus.failed
          ? colors.error
          : colors.textPrimary,
      height: 1.4,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final headerRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: status == PipelineStepStatus.failed
                ? colors.error.withValues(alpha: AppOpacity.tintMedium)
                : colors.mutedBackground,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Text(
            '${step.index + 1}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: status == PipelineStepStatus.failed
                  ? colors.error
                  : colors.textSecondary,
              height: 1.0,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xsSm),
        Expanded(
          child: AppIconLabel(
            leading: Icon(
              status == PipelineStepStatus.failed
                  ? Icons.error_outline_rounded
                  : toolSemanticIcon(step.toolName),
              size: 13.5,
              color: status == PipelineStepStatus.failed
                  ? colors.error
                  : colors.textSecondary,
            ),
            gap: AppSpacing.xs,
            label: title,
            style: stepTitleStyle,
            mainAxisSize: MainAxisSize.max,
            labelWidget: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title, style: stepTitleStyle),
                  if (subtitle.isNotEmpty) ...[
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: SizedBox(width: AppSpacing.xsSm),
                    ),
                    TextSpan(
                      text: subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        height: 1.4,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ],
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (statusLabel.isNotEmpty) ...[
          const SizedBox(width: AppSpacing.xsSm),
          Text(
            statusLabel,
            style: TextStyle(
              fontSize: 11.0,
              fontWeight: status == PipelineStepStatus.failed
                  ? FontWeight.w600
                  : FontWeight.w400,
              color: statusColor,
              height: 1.4,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trailingAction != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _AlignedActionContent(child: headerRow)),
              const SizedBox(width: AppSpacing.xs),
              trailingAction!,
            ],
          )
        else
          _AlignedActionContent(child: headerRow),
        if (step.args.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xxl,
              top: AppSpacing.xs,
            ),
            child: _ToolCompactKeyValueList(
              toolName: step.toolName,
              arguments: step.args,
              expandedKeys: expandedKeys,
              onToggleKey: onToggleKey,
              keyPrefix: 'step_${step.index}:',
            ),
          ),
        if (showOutput)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xxl,
              top: AppSpacing.xsSm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _AlignedActionContent(
                    child: SelectableText(
                      displayOutput,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        color: status == PipelineStepStatus.failed
                            ? colors.error
                            : colors.textSecondary,
                        height: 1.45,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                ),
                if (canTruncateResult) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _ToolExpandToggleButton(
                    isExpanded: isResultExpanded,
                    onPressed: () => onToggleKey(resultToggleKey),
                  ),
                ],
                const SizedBox(width: AppSpacing.xs),
                SelectionContainer.disabled(
                  child: MessageCopyButton(
                    text: outputText,
                    size: 22,
                    iconColor: colors.textMuted,
                    copyTooltip: l10n.chatCopyMessageTooltip,
                    copiedTooltip: l10n.commonCopied,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 人类可读紧凑键值列表：自动汉化/柔化参数名、友好渲染布尔/枚举/数组与批量对象项
class _ToolCompactKeyValueList extends StatelessWidget {
  final String toolName;
  final Map<String, dynamic> arguments;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final String keyPrefix;
  final bool alignFirstRowWithActionButton;
  final int depth;

  const _ToolCompactKeyValueList({
    required this.toolName,
    required this.arguments,
    required this.expandedKeys,
    required this.onToggleKey,
    this.keyPrefix = '',
    this.alignFirstRowWithActionButton = false,
    this.depth = 0,
  });

  static const int _truncateCharLimit = 160;
  static const int _maxInlineBatchObjects = 8;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isZh = l10n.localeName.startsWith('zh');
    final entries = arguments.entries.toList();

    final keyStyle = TextStyle(
      fontSize: 12.0,
      fontWeight: FontWeight.w500,
      color: colors.textMuted,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final valueStyle = TextStyle(
      fontSize: 12.0,
      color: colors.textPrimary,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.xsSm),
          _buildEntryRow(
            context,
            entry: entries[i],
            isFirstRow: i == 0,
            isZh: isZh,
            keyStyle: keyStyle,
            valueStyle: valueStyle,
          ),
        ],
      ],
    );
  }

  Widget _buildEntryRow(
    BuildContext context, {
    required MapEntry<String, dynamic> entry,
    required bool isFirstRow,
    required bool isZh,
    required TextStyle keyStyle,
    required TextStyle valueStyle,
  }) {
    final displayKey = humanizeToolArgKey(
      entry.key,
      isZh: isZh,
      toolName: toolName,
    );
    final value = entry.value;
    final toggleKey = '$keyPrefix${entry.key}';

    final isScalar =
        value == null || value is String || value is num || value is bool;

    final Widget row;
    if (isScalar) {
      final formatted = humanizeToolScalarValue(entry.key, value, isZh: isZh);
      final lineCount = '\n'.allMatches(formatted).length + 1;
      final canTruncate =
          formatted.length > _truncateCharLimit || lineCount > 3;
      final isExpanded = expandedKeys.contains(toggleKey);
      final displayValue = canTruncate && !isExpanded
          ? (formatted.length > _truncateCharLimit
                ? '${formatted.substring(0, _truncateCharLimit)}…'
                : '${formatted.split('\n').take(3).join('\n')}…')
          : formatted;

      row = Row(
        crossAxisAlignment: canTruncate
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.baseline,
        textBaseline: canTruncate ? null : TextBaseline.alphabetic,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, maxWidth: 108),
            child: Text(
              displayKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: keyStyle,
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Expanded(child: SelectableText(displayValue, style: valueStyle)),
          if (canTruncate) ...[
            const SizedBox(width: AppSpacing.xs),
            _ToolExpandToggleButton(
              isExpanded: isExpanded,
              onPressed: () => onToggleKey(toggleKey),
            ),
          ],
        ],
      );
    } else {
      row = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, maxWidth: 108),
            child: Text(
              displayKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: keyStyle,
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Expanded(
            child: _buildStructuredValue(
              context,
              entryKey: entry.key,
              toggleKey: toggleKey,
              value: value,
              isZh: isZh,
              valueStyle: valueStyle,
            ),
          ),
        ],
      );
    }

    if (isFirstRow && alignFirstRowWithActionButton) {
      return _AlignedActionContent(child: row);
    }
    return row;
  }

  Widget _buildStructuredValue(
    BuildContext context, {
    required String entryKey,
    required String toggleKey,
    required Object? value,
    required bool isZh,
    required TextStyle valueStyle,
  }) {
    final colors = context.colors;

    // 1. 标量列表（如 skill_names / queries / tags / urls / ids）-> 紧凑轻胶囊
    if (value is List<Object?> && isScalarList(value)) {
      if (value.isEmpty) {
        return Text(
          isZh ? '无' : 'None',
          style: valueStyle.copyWith(color: colors.textMuted),
        );
      }
      return Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final item in value)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xsSm,
                vertical: AppSpacing.xxs,
              ),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: SelectableText(
                humanizeToolScalarValue(entryKey, item, isZh: isZh),
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.textPrimary,
                  height: 1.35,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
        ],
      );
    }

    // 2. 对象列表（如 characters / annotations / updates / entries / questions）-> 紧凑编号子项
    if (value is List<Object?> && isObjectList(value) && depth < 2) {
      final isExpanded = expandedKeys.contains(toggleKey);
      final visibleCount = !isExpanded && value.length > _maxInlineBatchObjects
          ? _maxInlineBatchObjects
          : value.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < visibleCount; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xsSm,
              ),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(
                  alpha: AppOpacity.disabled,
                ),
                borderRadius: BorderRadius.circular(AppRadius.smMd),
                border: Border.all(
                  color: colors.borderSubtle.withValues(alpha: 0.7),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${i + 1}',
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w600,
                      color: colors.textMuted,
                      height: 1.45,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _ToolCompactKeyValueList(
                      toolName: toolName,
                      arguments: toSafeStringMap(value[i]),
                      expandedKeys: expandedKeys,
                      onToggleKey: onToggleKey,
                      keyPrefix: '$toggleKey[$i]:',
                      depth: depth + 1,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (value.length > _maxInlineBatchObjects)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                children: [
                  if (!isExpanded)
                    Text(
                      '+${value.length - _maxInlineBatchObjects} …',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  if (!isExpanded) const SizedBox(width: AppSpacing.xs),
                  _ToolExpandToggleButton(
                    isExpanded: isExpanded,
                    onPressed: () => onToggleKey(toggleKey),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    // 3. 嵌套普通对象（如 favorite_resolution / params / filter）-> 递归人类可读键值
    if (value is Map<Object?, Object?> && depth < 2) {
      final safeMap = toSafeStringMap(value);
      if (safeMap.isEmpty) {
        return Text(
          isZh ? '无' : 'None',
          style: valueStyle.copyWith(color: colors.textMuted),
        );
      }
      return _ToolCompactKeyValueList(
        toolName: toolName,
        arguments: safeMap,
        expandedKeys: expandedKeys,
        onToggleKey: onToggleKey,
        keyPrefix: '$toggleKey.',
        depth: depth + 1,
      );
    }

    // 4. 兜底格式化
    String formatted;
    try {
      formatted = const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      formatted = value.toString();
    }
    final isExpanded = expandedKeys.contains(toggleKey);
    final canTruncate = formatted.length > _truncateCharLimit;
    final display = canTruncate && !isExpanded
        ? '${formatted.substring(0, _truncateCharLimit)}…'
        : formatted;
    final selectable = SelectableText(
      display,
      style: TextStyle(
        fontSize: 11.5,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
        color: colors.textPrimary,
        height: 1.45,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
    if (!canTruncate) return selectable;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: selectable),
        const SizedBox(width: AppSpacing.xs),
        _ToolExpandToggleButton(
          isExpanded: isExpanded,
          onPressed: () => onToggleKey(toggleKey),
        ),
      ],
    );
  }
}

class _ToolExpandToggleButton extends StatelessWidget {
  final bool isExpanded;
  final VoidCallback onPressed;

  const _ToolExpandToggleButton({
    required this.isExpanded,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final tooltip = isExpanded
        ? (l10n?.chatToolCollapseValue ?? 'Collapse')
        : (l10n?.chatToolExpandValue ?? 'Expand');
    return SelectionContainer.disabled(
      child: AppIconButton(
        icon: isExpanded
            ? Icons.expand_less_rounded
            : Icons.expand_more_rounded,
        tooltip: tooltip,
        size: 22,
        iconSize: 13.5,
        radius: AppRadius.sm,
        variant: AppIconButtonVariant.ghost,
        iconColor: colors.textMuted,
        onPressed: onPressed,
      ),
    );
  }
}

/// 独立工具结果块 (无前序配对调用时的兜底渲染，与工具步骤保持同一单层轻卡片风格)
class ToolResultBlock extends StatelessWidget {
  final AgentMessage message;

  const ToolResultBlock({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final lineCount = message.content.isEmpty
        ? 0
        : message.content.split('\n').length;
    final firstLine = message.content.isEmpty
        ? (l10n?.chatToolNoOutput ?? '(无输出)')
        : sanitizeProcessLine(message.content.split('\n').first);
    final rawName = message.toolName ?? (l10n?.toolFallbackName ?? '工具');
    final displayName = l10n != null
        ? humanizeToolName(rawName, l10n)
        : rawName;
    final accent = message.isError
        ? colors.error
        : colors.textPrimary.withValues(alpha: 0.88);
    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      color: accent,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CollapsibleTile(
            margin: EdgeInsets.zero,
            borderRadius: AppRadius.md,
            inlineChevron: true,
            rotateChevronRightToDown: true,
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
            header: SelectionContainer.disabled(
              child: AppIconLabel(
                leading: SizedBox(
                  width: kChatTimelineTrackWidth,
                  height: kChatTimelineNodeBoxHeight,
                  child: Center(
                    child: Icon(
                      message.isError
                          ? Icons.error_outline_rounded
                          : toolSemanticIcon(rawName),
                      size: 16,
                      color: message.isError
                          ? colors.error
                          : colors.textSecondary,
                    ),
                  ),
                ),
                gap: kChatTimelineTrackGap,
                label: displayName,
                style: titleStyle,
                labelWidget: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: displayName, style: titleStyle),
                      if (firstLine.isNotEmpty) ...[
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: SizedBox(width: AppSpacing.sm),
                        ),
                        TextSpan(
                          text:
                              l10n?.chatToolResultSummary(
                                lineCount,
                                firstLine,
                              ) ??
                              '$lineCount 行 · $firstLine',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textMuted,
                            height: 1.48,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            bodyBuilder: (context) => Container(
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
                  color: message.isError
                      ? colors.error.withValues(alpha: AppOpacity.borderSubtle)
                      : colors.borderSubtle,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _AlignedActionContent(
                      child: BoundedSelectableText(
                        text: message.content,
                        maxHeight: 280,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: AppTheme.monoFontFamily,
                          fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                          color: message.isError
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
                      text: message.content,
                      size: 22,
                      iconColor: colors.textMuted,
                      copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                      copiedTooltip: l10n?.commonCopied ?? '已复制',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (message.hasToolImage)
            for (final img in message.resolvedToolImages)
              ToolOutputImagePreview(
                media: img,
                filePath: img.filePath,
                bytes: img.filePath == null ? img.bytes : null,
                loadBytes: img.loadBytes,
                mimeType: img.mimeType,
                caption: img.caption,
                mediaKind: img.mediaKind,
              ),
        ],
      ),
    );
  }
}

/// 聊天区直出媒体画廊（单图自适应限高展示，多图紧凑双列网格；支持 GIF 原生播放、视频直发播放与长按/右键下载）
class ChatDeliveredMediaGallery extends StatelessWidget {
  final List<AgentMessageImage> images;
  final double maxSingleHeight;

  const ChatDeliveredMediaGallery({
    super.key,
    required this.images,
    this.maxSingleHeight = 340,
  });

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    if (images.length == 1) {
      final img = images.first;
      return ToolOutputImagePreview(
        media: img,
        filePath: img.filePath,
        bytes: img.filePath == null ? img.bytes : null,
        loadBytes: img.loadBytes,
        mimeType: img.mimeType,
        caption: img.caption,
        mediaKind: img.mediaKind,
        maxHeight: maxSingleHeight,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = ((constraints.maxWidth - AppSpacing.sm) / 2).clamp(
          110.0,
          360.0,
        );
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final img in images)
              SizedBox(
                width: colWidth,
                child: ToolOutputImagePreview(
                  media: img,
                  filePath: img.filePath,
                  bytes: img.filePath == null ? img.bytes : null,
                  loadBytes: img.loadBytes,
                  mimeType: img.mimeType,
                  caption: img.caption,
                  mediaKind: img.mediaKind,
                  maxHeight: 200,
                ),
              ),
          ],
        );
      },
    );
  }
}

typedef _FileHeaderCacheKey = ({String path, int modifiedMicros, int length});

/// 工具结果附带的图片/动图/视频预览：优先走外置文件 Image.file 零 RAM 驻留，按面板宽度量化解码尺寸；
/// GIF 动图跳过 `cacheWidth` 重采样以保持原生流畅动画播放，视频卡片支持一键播放与下载，
/// 全部媒体均支持移动端长按 / 桌面端右键下载保存。
class ToolOutputImagePreview extends StatefulWidget {
  final AgentMessageImage? media;
  final Uint8List? bytes;
  final String? filePath;
  final Future<Uint8List?> Function()? loadBytes;
  final String? mimeType;
  final String? caption;
  final String? mediaKind;
  final double? maxHeight;

  const ToolOutputImagePreview({
    super.key,
    this.media,
    this.bytes,
    this.filePath,
    this.loadBytes,
    this.mimeType,
    this.caption,
    this.mediaKind,
    this.maxHeight,
  });

  @override
  State<ToolOutputImagePreview> createState() => _ToolOutputImagePreviewState();
}

class _ToolOutputImagePreviewState extends State<ToolOutputImagePreview> {
  static const int _maxHeaderCacheEntries = 64;
  static final Map<_FileHeaderCacheKey, ({int width, int height})>
  _fileHeaderSizeCache = <_FileHeaderCacheKey, ({int width, int height})>{};

  ({int width, int height})? _probedFileSize;
  int _probeGeneration = 0;
  bool _isSaving = false;

  Future<void> _handleSaveMedia(ChatMediaDescriptor media) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await triggerChatMediaSave(context, media);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _resolveFileHeaderSize();
  }

  @override
  void didUpdateWidget(covariant ToolOutputImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pathChanged = oldWidget.filePath != widget.filePath;
    final bytesChanged = oldWidget.bytes != widget.bytes;
    if (pathChanged) {
      _probeGeneration++;
      _probedFileSize = null;
    }
    if (pathChanged || bytesChanged || _shouldProbeFileHeader) {
      _resolveFileHeaderSize();
    }
  }

  @override
  void dispose() {
    _probeGeneration++;
    super.dispose();
  }

  bool get _shouldProbeFileHeader {
    final path = widget.filePath;
    final memBytes = widget.bytes;
    return path != null &&
        path.isNotEmpty &&
        (memBytes == null || memBytes.isEmpty);
  }

  void _resolveFileHeaderSize() {
    if (!_shouldProbeFileHeader) {
      _probeGeneration++;
      return;
    }
    final path = widget.filePath!;
    final generation = ++_probeGeneration;
    unawaited(_probeFileHeaderAsync(path, generation));
  }

  Future<void> _probeFileHeaderAsync(String path, int generation) async {
    ({int width, int height})? size;
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final versionBefore = await readLocalFileVersion(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (versionBefore == null) {
          size = null;
          break;
        }
        final cacheKey = (
          path: path,
          modifiedMicros: versionBefore.modifiedMicros,
          length: versionBefore.length,
        );
        final cached = _fileHeaderSizeCache.remove(cacheKey);
        if (cached != null) {
          _fileHeaderSizeCache[cacheKey] = cached;
          size = cached;
          break;
        }
        final headerBytes = await readLocalFileHeaderBytes(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (headerBytes == null || headerBytes.isEmpty) {
          size = null;
          break;
        }
        final parsed = probeImageHeaderSize(headerBytes);
        final versionAfter = await readLocalFileVersion(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (versionAfter != versionBefore) {
          continue;
        }
        size = parsed;
        if (parsed != null) {
          _cacheFileHeaderSize(cacheKey, parsed);
        }
        break;
      }
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ToolOutputImagePreview',
        operation: 'probeFileHeader',
        error: e,
        stackTrace: stackTrace,
      );
      size = null;
    }
    if (!mounted || generation != _probeGeneration || widget.filePath != path) {
      return;
    }
    if (_probedFileSize != size) {
      setState(() => _probedFileSize = size);
    }
  }

  static void _cacheFileHeaderSize(
    _FileHeaderCacheKey key,
    ({int width, int height}) size,
  ) {
    _fileHeaderSizeCache.removeWhere(
      (existingKey, _) => existingKey.path == key.path && existingKey != key,
    );
    _fileHeaderSizeCache.remove(key);
    while (_fileHeaderSizeCache.length >= _maxHeaderCacheEntries) {
      _fileHeaderSizeCache.remove(_fileHeaderSizeCache.keys.first);
    }
    _fileHeaderSizeCache[key] = size;
  }

  bool get _isGif {
    if (widget.mimeType?.trim().toLowerCase() == 'image/gif') return true;
    final p = widget.filePath?.toLowerCase() ?? '';
    return p.endsWith('.gif');
  }

  bool get _isPlayableVideo =>
      widget.mediaKind == 'video' && (widget.media?.hasSourceFile ?? false);

  String? get _badgeLabel {
    if (_isPlayableVideo) {
      final rawName =
          widget.media?.fileName ?? widget.media?.sourceFilePath ?? '';
      final dot = rawName.lastIndexOf('.');
      if (dot >= 0 && dot + 1 < rawName.length) {
        final ext = rawName.substring(dot + 1).trim().toUpperCase();
        if (ext.isNotEmpty && ext.length <= 5) return ext;
      }
      return 'VIDEO';
    }
    if (_isGif || widget.mediaKind == 'gif') return 'GIF';
    if (widget.mediaKind == 'video_storyboard') return 'VIDEO';
    return null;
  }

  ChatMediaDescriptor? _resolveEffectiveMedia() {
    final source = widget.media;
    if (source != null) {
      return ChatMediaDescriptor(
        mimeType: source.mimeType,
        filePath: source.filePath,
        fileName: source.fileName,
        mediaKind: source.mediaKind,
        sourceFilePath: source.sourceFilePath,
        loadBytes: source.loadBytes,
      );
    }
    final path = widget.filePath;
    if (path != null && path.isNotEmpty) {
      final loadBytes = widget.loadBytes;
      return ChatMediaDescriptor(
        mimeType: widget.mimeType ?? 'image/png',
        filePath: path,
        mediaKind: widget.mediaKind,
        loadBytes: () async => (await loadBytes?.call()) ?? Uint8List(0),
      );
    }
    final mem = widget.bytes;
    if (mem != null && mem.isNotEmpty) {
      return ChatMediaDescriptor(
        mimeType: widget.mimeType ?? 'image/png',
        mediaKind: widget.mediaKind,
        loadBytes: () async => mem,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final path = widget.filePath;
    final hasFile = path != null && path.isNotEmpty;
    final memBytes = widget.bytes;
    if (!hasFile && (memBytes == null || memBytes.isEmpty)) {
      return const SizedBox.shrink();
    }
    final isGif = _isGif;
    final isPlayableVideo = _isPlayableVideo;
    final badge = _badgeLabel;
    final trimmedCaption = widget.caption?.trim() ?? '';
    final effectiveMedia = _resolveEffectiveMedia();
    final hasActionScope = ChatMediaActionScope.readOf(context) != null;

    void openLightbox() {
      final Future<void> Function()? saveCallback =
          hasActionScope && effectiveMedia != null
          ? () => triggerChatMediaSave(context, effectiveMedia)
          : null;
      if (memBytes != null && memBytes.isNotEmpty) {
        showImageLightboxBytes(context, memBytes, onSave: saveCallback);
      } else if (widget.loadBytes != null) {
        showImageLightboxLoader(
          context,
          loader: widget.loadBytes,
          onSave: saveCallback,
        );
      }
    }

    return SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.xs,
          bottom: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final panelWidth = constraints.maxWidth;
                final dpr = MediaQuery.devicePixelRatioOf(context);
                // 按 128px 档位量化解码缓存宽度，拖拽分栏/缩放窗口时不逐像素触发重解码；
                // GIF 跳过 cacheWidth 避免 ResizeImage 丢失帧或增加动图解码抖动。
                final rawCacheWidth = (panelWidth * dpr).round();
                final int? cacheWidth = isGif
                    ? null
                    : (((rawCacheWidth + 127) ~/ 128) * 128).clamp(320, 1600);
                final errorFallback = ChatBrokenImageFallback(
                  iconSize: 28,
                  width: double.infinity,
                  height: 112,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                );
                final imageWidget = hasFile
                    ? LocalFileImage(
                        path: path,
                        fit: BoxFit.contain,
                        cacheWidth: cacheWidth,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => errorFallback,
                      )
                    : Image.memory(
                        memBytes!,
                        fit: BoxFit.contain,
                        cacheWidth: cacheWidth,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => errorFallback,
                      );
                final probed = memBytes != null && memBytes.isNotEmpty
                    ? probeImageHeaderSize(memBytes)
                    : _probedFileSize;
                final isCompactTile = panelWidth < 180;
                final playButtonSize = isCompactTile ? 36.0 : 48.0;
                final playIconSize = isCompactTile ? 22.0 : 30.0;
                final overlayInset = isCompactTile
                    ? AppSpacing.xs
                    : AppSpacing.xsSm;
                final downloadSize = isCompactTile ? 26.0 : 30.0;
                final downloadIconSize = isCompactTile ? 14.0 : 16.0;
                final baseImage = probed != null
                    ? ColoredBox(
                        color: colors.canvasBackground,
                        child: imageWidget,
                      )
                    : imageWidget;
                final hasOverlays = badge != null || isPlayableVideo;
                final clipped = ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: !hasOverlays
                      ? baseImage
                      : Stack(
                          fit: StackFit.passthrough,
                          children: [
                            baseImage,
                            if (isPlayableVideo)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Center(
                                    child: Container(
                                      width: playButtonSize,
                                      height: playButtonSize,
                                      decoration: BoxDecoration(
                                        color: AppChromeColors.black.withValues(
                                          alpha: AppOpacity.mutedHoverStrong,
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppChromeColors
                                              .overlaySubtleBorder,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        size: playIconSize,
                                        color: AppChromeColors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (badge != null)
                              Positioned(
                                top: overlayInset,
                                left: overlayInset,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isCompactTile
                                          ? AppSpacing.xs
                                          : AppSpacing.xsSm,
                                      vertical: isCompactTile
                                          ? 1
                                          : AppSpacing.xxs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppChromeColors.black.withValues(
                                        alpha: AppOpacity.mutedHoverStrong,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                    ),
                                    child: Text(
                                      badge,
                                      style: TextStyle(
                                        fontSize: isCompactTile ? 9 : 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                        color: AppChromeColors.white,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (isPlayableVideo &&
                                hasActionScope &&
                                effectiveMedia != null)
                              Positioned(
                                top: overlayInset,
                                right: overlayInset,
                                child: AppAsyncIconButton(
                                  icon: Icons.download_rounded,
                                  size: downloadSize,
                                  iconSize: downloadIconSize,
                                  radius: AppRadius.pill,
                                  tooltip: l10n?.chatMediaDownload ?? '下载保存',
                                  backgroundColor: AppChromeColors.black
                                      .withValues(
                                        alpha: AppOpacity.mutedHoverStrong,
                                      ),
                                  iconColor: AppChromeColors.white,
                                  isLoading: _isSaving,
                                  onPressed: _isSaving
                                      ? null
                                      : () => unawaited(
                                          _handleSaveMedia(effectiveMedia),
                                        ),
                                ),
                              ),
                          ],
                        ),
                );
                final pressable = AppTactilePressable(
                  tier: AppTactileTier.card,
                  cursor: isPlayableVideo
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.zoomIn,
                  onTap: () {
                    if (isPlayableVideo &&
                        hasActionScope &&
                        effectiveMedia != null) {
                      unawaited(
                        triggerChatMediaPlayVideo(context, effectiveMedia),
                      );
                    } else {
                      openLightbox();
                    }
                  },
                  child: clipped,
                );
                final image = (hasActionScope && effectiveMedia != null)
                    ? AppContextMenuRegion(
                        onShow: (pos) => showChatMediaContextMenu(
                          context,
                          position: pos,
                          media: effectiveMedia,
                          onPreviewLightbox: isPlayableVideo
                              ? null
                              : openLightbox,
                        ),
                        child: pressable,
                      )
                    : pressable;
                Widget framed;
                if (probed == null) {
                  framed = SizedBox(width: double.infinity, child: image);
                } else {
                  framed = AspectRatio(
                    aspectRatio: probed.width / probed.height,
                    child: image,
                  );
                }
                if (widget.maxHeight != null) {
                  framed = ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: widget.maxHeight!),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1.0,
                      child: framed,
                    ),
                  );
                }
                return framed;
              },
            ),
            if (trimmedCaption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  trimmedCaption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.textMuted,
                    height: 1.35,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

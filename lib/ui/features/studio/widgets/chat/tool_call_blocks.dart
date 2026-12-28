import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_argument_summary.dart'
    show summarizeToolArguments;
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';

/// Gemini 风格时间线左侧轨道几何常量：图标中心与思考竖线精确共轴 (x = 9.0)，文字统一左起 x = 28.0
const double kChatTimelineTrackWidth = 18.0;
const double kChatTimelineTrackGap = 10.0;
const double kChatTimelineContentIndent =
    kChatTimelineTrackWidth + kChatTimelineTrackGap;
const double kChatTimelineTrackAxisOffset = 8.5;
const double kChatTimelineThoughtTextIndent = kChatTimelineContentIndent - 9.5;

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

  // 特殊处理 run_pipeline：按子步骤提取清晰的人类可读动作，不再暴露 "[params] get_studio_parameters:"
  if (call.name == 'run_pipeline') {
    final rawSteps = call.arguments['steps'];
    if (rawSteps is List && rawSteps.isNotEmpty) {
      final subLabels = <String>[];
      for (final item in rawSteps) {
        if (item is Map) {
          final subTool = item['tool']?.toString().trim() ?? '';
          if (subTool.isNotEmpty) {
            subLabels.add(humanizeToolName(subTool, l10n));
          }
        }
      }
      if (subLabels.length == 1) {
        return (
          title: subLabels.first,
          subtitle: isError ? firstCleanProcessLine(result?.content ?? '') : '',
        );
      }
      if (subLabels.length > 1) {
        return (
          title: l10n.chatToolPipelineSteps(subLabels.length),
          subtitle: isError
              ? firstCleanProcessLine(result?.content ?? '')
              : subLabels.take(3).join(' → ') +
                    (subLabels.length > 3 ? '…' : ''),
        );
      }
    }
  }

  final title = humanizeToolName(call.name, l10n);
  final isKnownTool = title != call.name;

  if (isError) {
    final errLine = firstCleanProcessLine(result?.content ?? '');
    return (title: title, subtitle: errLine);
  }

  // 搜索 / 技能类工具提取最核心的检索词或技能名，信息密度高且无废话
  final queryArg =
      call.arguments['query'] ??
      call.arguments['keyword'] ??
      call.arguments['tag'] ??
      call.arguments['skill_name'] ??
      call.arguments['name'];
  if (isKnownTool && queryArg is String && queryArg.trim().isNotEmpty) {
    return (title: title, subtitle: sanitizeProcessLine(queryArg));
  }

  // 已知内置工具在正常完成时标题已自解释（如“生成图片”、“修改工作台参数”），
  // 除非有非冗余的短信息，否则不重复拼接冗长模板输出
  if (isKnownTool) {
    return (title: title, subtitle: '');
  }

  // 未知/第三方工具：保留清洗后的结果摘要或参数摘要
  final resultLine = result != null && result.content.trim().isNotEmpty
      ? firstCleanProcessLine(result.content)
      : '';
  return (
    title: title,
    subtitle: resultLine.isNotEmpty
        ? resultLine
        : summarizeToolArguments(call.arguments),
  );
}

/// 按工具名匹配轻盈的单色细线语义图标 (对齐 Gemini 极简时间线风格)
IconData toolSemanticIcon(String toolName) {
  final lower = toolName.toLowerCase();
  if (lower.contains('generate') || lower.contains('upscale')) {
    return Icons.auto_awesome_outlined;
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
    return Icons.terminal_rounded;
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
/// 默认呈现清爽的紧凑键值列表，右上角极轻 `{}` 图标按需切回原始 JSON。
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
      if (widget.call.arguments['steps'] case [
        final Map<Object?, Object?> firstStep,
      ]) {
        final sub = firstStep['tool']?.toString().trim() ?? '';
        if (sub.isNotEmpty) effectiveIconTool = sub;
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
      height: 20,
      child: Center(
        child: AppIconSwap(
          swapKey: running
              ? 'running'
              : (pairedResult == null ? 'pending' : isError),
          enableBlur: false,
          duration: AppMotionDurations.quick,
          child: running
              ? SizedBox(
                  key: const ValueKey('running'),
                  width: 14,
                  height: 14,
                  child: Center(
                    child: AppMatrixDotLoader(
                      variant: AppMatrixDotVariant.orbit,
                      rounded: true,
                      dotSize: 1.9,
                      gap: 1.4,
                      baseColor: colors.primary.withValues(alpha: 0.25),
                      activeColor: colors.primary,
                    ),
                  ),
                )
              : Icon(
                  statusIcon,
                  key: ValueKey(pairedResult == null ? 'pending' : isError),
                  size: 15,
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
          : colors.textPrimary.withValues(alpha: 0.85),
      height: 1.4,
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
            vertical: AppSpacing.xs,
          ),
          bodyPadding: const EdgeInsets.fromLTRB(
            kChatTimelineContentIndent,
            AppSpacing.xs,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          header: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              leadingIndicator,
              const SizedBox(width: kChatTimelineTrackGap),
              Flexible(
                child: SelectionContainer.disabled(
                  child: running
                      ? AppShimmerText(
                          text: meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          baseColor: colors.textSecondary,
                          highlightColor: colors.textPrimary,
                          style: titleStyle,
                        )
                      : Text(
                          meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                ),
              ),
              if (meta.subtitle.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  flex: 2,
                  child: SelectionContainer.disabled(
                    child: Text(
                      meta.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isError
                            ? colors.error.withValues(alpha: 0.85)
                            : colors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ],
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.elevatedBackground.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: isError
              ? colors.error.withValues(alpha: 0.25)
              : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasArgs)
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xxl),
                  child: _showRawJson
                      ? SelectableText(
                          const JsonEncoder.withIndent('  ').convert(args),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: AppTheme.monoFontFamily,
                            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                            color: colors.textSecondary,
                            height: 1.45,
                          ),
                        )
                      : _ToolCompactKeyValueList(
                          arguments: args,
                          expandedKeys: _expandedKeys,
                          onToggleKey: (key) => setState(() {
                            if (!_expandedKeys.remove(key)) {
                              _expandedKeys.add(key);
                            }
                          }),
                        ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: SelectionContainer.disabled(
                    child: AppIconButton(
                      key: const ValueKey('tool_raw_json_toggle'),
                      icon: _showRawJson
                          ? Icons.notes_rounded
                          : Icons.data_object_rounded,
                      size: 22,
                      iconSize: 13.5,
                      radius: AppRadius.sm,
                      iconColor: _showRawJson
                          ? colors.primary
                          : colors.textMuted,
                      tooltip: l10n.chatToolToggleJsonTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: () =>
                          setState(() => _showRawJson = !_showRawJson),
                    ),
                  ),
                ),
              ],
            ),
          if (hasArgs && hasResult)
            Divider(height: AppSpacing.md, color: colors.borderSubtle),
          if (hasResult)
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xxl),
                  child: BoundedSelectableText(
                    text: pairedResult.content,
                    maxHeight: 260,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: isError ? colors.error : colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: SelectionContainer.disabled(
                    child: MessageCopyButton(
                      text: pairedResult.content,
                      size: 22,
                      iconColor: colors.textMuted,
                      copyTooltip: l10n.chatCopyMessageTooltip,
                      copiedTooltip: l10n.commonCopied,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ToolCompactKeyValueList extends StatelessWidget {
  final Map<String, dynamic> arguments;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;

  const _ToolCompactKeyValueList({
    required this.arguments,
    required this.expandedKeys,
    required this.onToggleKey,
  });

  static const int _truncateCharLimit = 160;

  String _formatValue(Object? value) {
    if (value == null) return 'null';
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final entries = arguments.entries.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.xs),
          Builder(
            builder: (context) {
              final entry = entries[i];
              final formatted = _formatValue(entry.value);
              final lineCount = '\n'.allMatches(formatted).length + 1;
              final canTruncate =
                  formatted.length > _truncateCharLimit || lineCount > 3;
              final isExpanded = expandedKeys.contains(entry.key);
              final displayValue = canTruncate && !isExpanded
                  ? (formatted.length > _truncateCharLimit
                        ? '${formatted.substring(0, _truncateCharLimit)}…'
                        : '${formatted.split('\n').take(3).join('\n')}…')
                  : formatted;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 64,
                      maxWidth: 112,
                    ),
                    child: Text(
                      entry.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        color: colors.textMuted,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: canTruncate ? () => onToggleKey(entry.key) : null,
                      child: SelectableText(
                        displayValue,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: entry.value is String
                              ? null
                              : AppTheme.monoFontFamily,
                          fontFamilyFallback: entry.value is String
                              ? null
                              : AppTheme.monoFontFamilyFallback,
                          color: colors.textPrimary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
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
        : colors.textPrimary.withValues(alpha: 0.85);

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
              vertical: AppSpacing.xs,
            ),
            bodyPadding: const EdgeInsets.fromLTRB(
              kChatTimelineContentIndent,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            header: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: kChatTimelineTrackWidth,
                  height: 20,
                  child: Center(
                    child: Icon(
                      message.isError
                          ? Icons.error_outline_rounded
                          : toolSemanticIcon(rawName),
                      size: 15,
                      color: message.isError
                          ? colors.error
                          : colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: kChatTimelineTrackGap),
                Flexible(
                  child: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: accent,
                    ),
                  ),
                ),
                if (firstLine.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    flex: 2,
                    child: Text(
                      l10n?.chatToolResultSummary(lineCount, firstLine) ??
                          '$lineCount 行 · $firstLine',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                    ),
                  ),
                ],
              ],
            ),
            bodyBuilder: (context) => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.elevatedBackground.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: message.isError
                      ? colors.error.withValues(alpha: 0.25)
                      : colors.borderSubtle,
                ),
              ),
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.xxl),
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
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: SelectionContainer.disabled(
                      child: MessageCopyButton(
                        text: message.content,
                        size: 22,
                        iconColor: colors.textMuted,
                        copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                        copiedTooltip: l10n?.commonCopied ?? '已复制',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (message.hasToolImage)
            ToolOutputImagePreview(
              filePath: message.imageFilePath,
              bytes: message.imageFilePath == null ? message.imageBytes : null,
              loadBytes: message.loadImageBytes,
            ),
        ],
      ),
    );
  }
}

/// 工具结果附带的图片预览：优先走外置文件 Image.file 零 RAM 驻留，按面板宽度量化解码尺寸。
class ToolOutputImagePreview extends StatelessWidget {
  final Uint8List? bytes;
  final String? filePath;
  final Future<Uint8List?> Function()? loadBytes;

  const ToolOutputImagePreview({
    super.key,
    this.bytes,
    this.filePath,
    this.loadBytes,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final path = filePath;
    final hasFile = path != null && path.isNotEmpty;
    final memBytes = bytes;
    if (!hasFile && (memBytes == null || memBytes.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panelWidth = constraints.maxWidth;
          final dpr = MediaQuery.devicePixelRatioOf(context);
          // 按 128px 档位量化解码缓存宽度，拖拽分栏/缩放窗口时不逐像素触发重解码
          final rawCacheWidth = (panelWidth * dpr).round();
          final cacheWidth = (((rawCacheWidth + 127) ~/ 128) * 128).clamp(
            320,
            1600,
          );
          final imageWidget = hasFile
              ? LocalFileImage(
                  path: path,
                  fit: BoxFit.contain,
                  cacheWidth: cacheWidth,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )
              : Image.memory(
                  memBytes!,
                  fit: BoxFit.contain,
                  cacheWidth: cacheWidth,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                );
          final image = AppTactilePressable(
            tier: AppTactileTier.card,
            cursor: SystemMouseCursors.zoomIn,
            onTap: () {
              if (memBytes != null && memBytes.isNotEmpty) {
                showImageLightboxBytes(context, memBytes);
              } else if (loadBytes != null) {
                showImageLightboxLoader(context, loader: loadBytes);
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: imageWidget,
            ),
          );
          final probed = memBytes != null
              ? probeImageHeaderSize(memBytes)
              : null;
          if (probed == null) {
            return SizedBox(width: double.infinity, child: image);
          }
          return ColoredBox(
            color: colors.canvasBackground,
            child: AspectRatio(
              aspectRatio: probed.width / probed.height,
              child: image,
            ),
          );
        },
      ),
    );
  }
}

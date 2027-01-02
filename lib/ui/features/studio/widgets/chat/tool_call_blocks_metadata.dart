part of 'tool_call_blocks.dart';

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

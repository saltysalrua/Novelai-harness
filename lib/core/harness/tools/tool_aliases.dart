/// 纯 Dart 工具别名映射辅助（零 `lib/data/` 依赖），供 Core Harness、Pipeline 与 DescribeTools 共用。
library;

/// 旧拆分 Danbooru 工具名 -> 统一工具 `danbooru_tags` 的 action 映射。
const Map<String, String> kLegacyDanbooruToolActions = {
  'danbooru_search_tags': 'search',
  'search_danbooru_tags': 'search',
  'danbooru_related_tags': 'related',
  'danbooru_recommend_artists': 'artists',
  'novelai_suggest_tags': 'suggest',
};

/// 根据旧 Danbooru 工具名解析对应 action；非旧工具名返回 null。
String? legacyDanbooruActionForToolName(String toolName) =>
    kLegacyDanbooruToolActions[toolName.trim().toLowerCase()];

/// 旧拆分角色提示词工具名 -> 统一工具 `character_prompts` 的 action 映射。
const Map<String, String> kLegacyCharacterPromptToolActions = {
  'list_character_prompts': 'list',
  'add_character_prompt': 'add',
  'update_character_prompt': 'update',
  'remove_character_prompt': 'remove',
};

/// 根据旧角色提示词工具名解析对应 action；非旧工具名返回 null。
String? legacyCharacterPromptActionForToolName(String toolName) =>
    kLegacyCharacterPromptToolActions[toolName.trim().toLowerCase()];

/// 旧拆分图片批注工具名 -> 统一工具 `image_annotations` 的 action 映射。
const Map<String, String> kLegacyImageAnnotationToolActions = {
  'view_image_annotations': 'view',
  'add_image_annotation': 'add',
  'update_image_annotation': 'update',
  'remove_image_annotation': 'remove',
  'clear_image_annotations': 'clear',
};

/// 根据旧图片批注工具名解析对应 action；非旧工具名返回 null。
String? legacyImageAnnotationActionForToolName(String toolName) =>
    kLegacyImageAnnotationToolActions[toolName.trim().toLowerCase()];

/// 旧拆分词库工具名 -> 统一工具 `prompt_library` 的 action 映射。
const Map<String, String> kLegacyPromptLibraryToolActions = {
  'search_prompt_library': 'search',
  'add_prompt_library_entry': 'add',
  'update_prompt_library_entry': 'update',
  'delete_prompt_library_entry': 'delete',
  'set_prompt_library_preview': 'set_preview',
};

/// 根据旧词库工具名解析对应 action；非旧工具名返回 null。
String? legacyPromptLibraryActionForToolName(String toolName) =>
    kLegacyPromptLibraryToolActions[toolName.trim().toLowerCase()];

/// 旧拆分网络搜索/提取工具名 -> 统一工具 `web_research` 的 action 映射。
const Map<String, String> kLegacyWebResearchToolActions = {
  'web_search': 'search',
  'get_search_domains': 'domains',
  'web_extract': 'extract',
};

/// 根据旧网络搜索工具名解析对应 action；非旧工具名返回 null。
String? legacyWebResearchActionForToolName(String toolName) =>
    kLegacyWebResearchToolActions[toolName.trim().toLowerCase()];

/// 统一解析全部 5 组已合并旧工具名到 `(toolName, action)`；非旧工具名返回 null。
({String toolName, String action})? resolveLegacyToolAlias(String toolName) {
  final normalized = toolName.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  final danbooruAction = kLegacyDanbooruToolActions[normalized];
  if (danbooruAction != null) {
    return (toolName: 'danbooru_tags', action: danbooruAction);
  }
  final characterAction = kLegacyCharacterPromptToolActions[normalized];
  if (characterAction != null) {
    return (toolName: 'character_prompts', action: characterAction);
  }
  final annotationAction = kLegacyImageAnnotationToolActions[normalized];
  if (annotationAction != null) {
    return (toolName: 'image_annotations', action: annotationAction);
  }
  final libraryAction = kLegacyPromptLibraryToolActions[normalized];
  if (libraryAction != null) {
    return (toolName: 'prompt_library', action: libraryAction);
  }
  final webAction = kLegacyWebResearchToolActions[normalized];
  if (webAction != null) {
    return (toolName: 'web_research', action: webAction);
  }
  return null;
}

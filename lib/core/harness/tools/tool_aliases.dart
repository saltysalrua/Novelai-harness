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

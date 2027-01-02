import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';

/// 系统提示词与精简二级工具索引拼装器（纯 Dart）
abstract final class HarnessPromptBuilder {
  static const Set<String> defaultPrimaryToolNames = {
    'update_studio_parameters',
    'character_prompts',
    'novelai_generate',
    'novelai_inpaint',
    'view_canvas_image',
    'send_chat_image',
    'ask_user',
    'load_skill',
    'run_pipeline',
    'describe_tools',
  };

  static bool shouldUseCompactToolSurface({
    required bool compactToolSurface,
    required List<AgentTool> enabledTools,
    required Set<String> primaryToolNames,
  }) {
    if (!compactToolSurface) return false;
    final hasBridge = enabledTools.any(
      (t) => t.name == 'run_pipeline' || t.name == 'describe_tools',
    );
    if (!hasBridge) return false;
    return enabledTools.any(
      (t) => t.usesCompactSurface && !primaryToolNames.contains(t.name),
    );
  }

  static List<AgentTool> resolveProviderTools({
    required bool useCompactToolSurface,
    required List<AgentTool> enabledTools,
    required Set<String> primaryToolNames,
    required Set<String> mountedSecondaryToolNames,
  }) {
    if (!useCompactToolSurface) return enabledTools;
    return enabledTools
        .where(
          (t) =>
              !t.usesCompactSurface ||
              primaryToolNames.contains(t.name) ||
              mountedSecondaryToolNames.contains(t.name),
        )
        .toList();
  }

  /// 非 ASCII 保守按一字符一 token 估计，避免中文 chars/4 严重低估。
  static int estimateTextTokens(String text) {
    var ascii = 0;
    var other = 0;
    for (final code in text.runes) {
      if (code < 128) {
        ascii++;
      } else {
        other++;
      }
    }
    return (ascii / 4).ceil() + other;
  }

  static String formatCompactToolSignature(AgentTool tool) {
    final props = tool.parameters['properties'];
    final requiredList = tool.parameters['required'];
    final requiredSet = requiredList is List
        ? requiredList.map((e) => e.toString()).toSet()
        : const <String>{};
    if (props is! Map || props.isEmpty) {
      return '${tool.name}(): ${tool.label}';
    }
    final args = props.keys
        .map((k) {
          final name = k.toString();
          final suffix = requiredSet.contains(name) ? '' : '?';
          final spec = props[k];
          if (name == 'action' && spec is Map) {
            final rawEnum = spec['enum'];
            if (rawEnum is List && rawEnum.isNotEmpty && rawEnum.length <= 12) {
              final values = rawEnum.map((e) => e.toString()).join('|');
              return '$name$suffix=$values';
            }
          }
          return '$name$suffix';
        })
        .join(', ');
    return '${tool.name}($args): ${tool.label}';
  }

  /// 构建本轮对话的完整系统提示词
  /// (预设人设/工作流 + Pi 标准 available_skills 按需加载声明 + 精简二级工具索引)
  static String buildSystemPrompt({
    required AgentPreset preset,
    required SkillRegistry? skillRegistry,
    required List<AgentTool> enabledTools,
    required bool useCompactToolSurface,
    required Set<String> primaryToolNames,
  }) {
    final buffer = StringBuffer(preset.systemPrompt.trim());
    final enabledSkills = preset.enabledSkillIds
        .map(
          (id) => skillRegistry != null
              ? skillRegistry.get(id)
              : BuiltinSkills.findById(id),
        )
        .whereType<Skill>()
        .toList();
    final pinnedSet = preset.pinnedSkillIds.toSet();
    final pinnedSkills = enabledSkills
        .where((s) => pinnedSet.contains(s.id) && !s.disableModelInvocation)
        .toList();
    final onDemandSkills = enabledSkills
        .where((s) => !pinnedSet.contains(s.id))
        .toList();
    if (pinnedSkills.isNotEmpty) {
      buffer.writeln('\n\n<pinned_skills>');
      buffer.writeln(
        '以下核心技能已常驻预加载至系统前缀，请直接遵循其中规范，无需重复调用 `load_skill` 读取其正文（若需读取其配套参考资源文件，可直接传 `skill_name` + `path`/`paths`）。',
      );
      for (final skill in pinnedSkills) {
        buffer.writeln('<skill name="${skill.id}">');
        buffer.writeln('### 【${skill.name}】专业指令与工作流');
        buffer.writeln(skill.systemPrompt.trim());
        if (skill.resourcePaths.isNotEmpty) {
          buffer.writeln(
            '配套资源（${skill.resourcePaths.length} 个）：${skill.resourcePaths.join(', ')}',
          );
        }
        buffer.writeln('</skill>');
      }
      buffer.write('</pinned_skills>');
    }
    if (onDemandSkills.isNotEmpty) {
      final skillsXml = Skill.formatSkillsForSystemPrompt(onDemandSkills);
      if (skillsXml.isNotEmpty) {
        buffer.writeln('\n\n$skillsXml');
        buffer.writeln(
          '如需加载多个技能/参考文档或同时读取工作台参数，请在首轮并行批量调用（`load_skill` 支持 `skill_names` / `paths`），避免串行多轮爬坡。',
        );
      }
    }
    if (useCompactToolSurface) {
      final secondary = enabledTools
          .where(
            (t) => t.usesCompactSurface && !primaryToolNames.contains(t.name),
          )
          .toList();
      if (secondary.isNotEmpty) {
        buffer.writeln('\n<secondary_tools>');
        buffer.writeln(
          '以下二级工具（含已接入的 MCP 外部工具）已启用但未展开顶层 Schema，严禁直接作为顶层函数名发起调用；请通过 `run_pipeline` 编排执行（支持 @step.tags、vars.join 拼装与 filter 过滤），或先调用 `describe_tools` 查看精确参数：',
        );
        for (final tool in secondary) {
          buffer.writeln('- ${formatCompactToolSignature(tool)}');
        }
        buffer.write('</secondary_tools>');
      }
    }
    final secondaryHint = useCompactToolSurface
        ? '（未展开顶层 Schema 时请经由 run_pipeline 调用，切勿直接发起未声明的顶层工具调用）'
        : '';
    if (enabledTools.any((t) => t.name == 'context_memory')) {
      buffer.writeln(
        '\n可用 context_memory 保存会话笔记、将指定轮次或回复上下文保存为工作区文件 (`export_file`)，'
        '或把对话上下文与聊天区/画板图片打包成 ZIP (`pack_assets`)$secondaryHint；'
        '需按编号回看旧回复时先调用 `list` 获取编号再 `read_reply`，'
        '优先通过写文件沉淀重要结论，避免中途频繁 `forget_reply` 导致提示词缓存失效。',
      );
    }
    if (enabledTools.any((t) => t.name == 'prompt_library')) {
      buffer.writeln(
        '若用户消息末尾附带 <library_characters>，表示系统已自动关联本地词库角色，'
        '请直接采用其提示词设定，无需让用户提醒去查词库；若提及未自动关联的角色或整理归档词库，'
        '可调用 prompt_library(action: "search", category: "角色", include_prompt_preview: true) '
        '盘点现有条目或用核心特征词检索$secondaryHint，不要因单一猜测词未命中就重复新建，新增条目时建议补充中英文检索 tags。',
      );
    }
    if (enabledTools.any((t) => t.name == 'danbooru_tags')) {
      buffer.writeln(
        '查询常规 Danbooru / NovelAI 标签时，优先使用 danbooru_tags(action: "local", query: "...") 离线秒查（支持逗号分隔多词、queries 或 tags 数组批量核验，单次最多 24 条）；'
        '复杂自然语言描述用 action: "search"，共现关联/画师推荐用 action: "related" / "artists" 并传 tags（未展开顶层 Schema 时经由 run_pipeline 调用）。',
      );
    }
    if (enabledTools.any(
      (t) => t.name == 'send_chat_image' || t.name == 'workspace_media_bridge',
    )) {
      buffer.writeln(
        '工作区媒体与聊天发图：需要直接给用户在聊天区展示工作区图片、GIF 动图或 MP4 视频分帧时，直接调用 send_chat_image（无需先导出到画板）；'
        '需要自己视觉检查工作区内的图片、GIF 或 MP4 等视频分帧时，调用 workspace_media_bridge(action: "inspect_workspace", path: "...")$secondaryHint（支持 mode: "storyboard"|"frames" 与 save_frames_dir 落盘）。',
      );
    }
    return buffer.toString();
  }
}

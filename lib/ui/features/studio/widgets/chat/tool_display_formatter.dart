import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';

/// 批处理 (`run_pipeline`) 单步解析结果（UI 展示专用，零跨层依赖 core/harness）
enum PipelineStepStatus { pending, done, failed, skipped }

class PipelineStepSpec {
  final int index;
  final String id;
  final String toolName;
  final Map<String, dynamic> args;
  final String? whenExpr;
  final bool continueOnError;

  const PipelineStepSpec({
    required this.index,
    required this.id,
    required this.toolName,
    required this.args,
    this.whenExpr,
    this.continueOnError = false,
  });
}

class PipelineStepOutcome {
  final String id;
  final String toolName;
  final PipelineStepStatus status;
  final String content;

  const PipelineStepOutcome({
    required this.id,
    required this.toolName,
    required this.status,
    required this.content,
  });
}

/// 常用内置工具参数键名 -> (中文可读名, 英文可读名)
const Map<String, (String, String)> _kArgKeyLabels = {
  // 通用与批处理
  'action': ('操作', 'Action'),
  'id': ('编号', 'ID'),
  'ids': ('编号列表', 'IDs'),
  'name': ('名称', 'Name'),
  'names': ('名称列表', 'Names'),
  'title': ('标题', 'Title'),
  'type': ('类型', 'Type'),
  'kind': ('类型', 'Kind'),
  'mode': ('模式', 'Mode'),
  'scope': ('范围', 'Scope'),
  'text': ('内容', 'Text'),
  'texts': ('内容列表', 'Texts'),
  'notes': ('笔记列表', 'Notes'),
  'limit': ('数量上限', 'Limit'),
  'offset': ('起始偏移', 'Offset'),
  'session_id': ('会话编号', 'Session ID'),
  'from_end': ('从末尾读取', 'From end'),
  'enabled': ('启用', 'Enabled'),
  'replace': ('替换现有', 'Replace'),
  'vars': ('预设变量', 'Variables'),
  'steps': ('执行步骤', 'Steps'),
  'return_steps': ('返回步骤', 'Return steps'),
  'when': ('执行条件', 'Condition'),
  'continue_on_error': ('出错继续', 'Continue on error'),
  'filter': ('输出过滤', 'Filter'),

  // 技能与工具说明
  'skill_name': ('技能', 'Skill'),
  'skill_names': ('技能列表', 'Skills'),
  'path': ('路径', 'Path'),
  'paths': ('路径列表', 'Paths'),
  'list_resources': ('列出资源', 'List resources'),

  // 搜索 / Danbooru / 联网调研
  'query': ('关键词', 'Query'),
  'queries': ('关键词列表', 'Queries'),
  'keyword': ('关键词', 'Keyword'),
  'tag': ('标签', 'Tag'),
  'tags': ('标签列表', 'Tags'),
  'category': ('分类', 'Category'),
  'series': ('系列', 'Series'),
  'include_wiki': ('含词条说明', 'Include wiki'),
  'use_segmentation': ('长句分词', 'Segmentation'),
  'min_cooc': ('最小共现', 'Min co-occurrence'),
  'max_results': ('结果上限', 'Max results'),
  'sub_domain': ('搜索域', 'Sub-domain'),
  'domains': ('搜索域列表', 'Domains'),
  'params': ('附加参数', 'Extra params'),
  'zone': ('区域', 'Zone'),
  'language': ('语言', 'Language'),
  'url': ('网页链接', 'URL'),
  'urls': ('网页列表', 'URLs'),

  // 绘图与工作台参数
  'prompt': ('正向提示词', 'Prompt'),
  'negative_prompt': ('负向提示词', 'Negative prompt'),
  'prefix_prompt': ('前置提示词', 'Prefix prompt'),
  'suffix_prompt': ('后置提示词', 'Suffix prompt'),
  'model': ('模型', 'Model'),
  'width': ('宽度', 'Width'),
  'height': ('高度', 'Height'),
  'resolution': ('分辨率', 'Resolution'),
  'resolution_preset': ('分辨率预设', 'Resolution preset'),
  'aspect_ratio': ('画幅比例', 'Aspect ratio'),
  'megapixels': ('像素总量', 'Megapixels'),
  'keep_opus_free': ('保持 Opus 免费', 'Keep Opus free'),
  'favorite_resolution': ('收藏分辨率', 'Favorite resolution'),
  'steps_count': ('步数', 'Steps'),
  'scale': ('引导强度', 'Guidance scale'),
  'cfg_rescale': ('CFG 重缩放', 'CFG rescale'),
  'sampler': ('采样器', 'Sampler'),
  'noise_schedule': ('噪声调度', 'Noise schedule'),
  'quality_preset': ('质量预设', 'Quality preset'),
  'character_ai_position': ('AI 自动站位', 'AI auto position'),
  'keys': ('读取字段', 'Fields'),
  'label': ('备注名', 'Label'),

  // 局部修复与 AI 改图
  'rect': ('选区范围', 'Region'),
  'strength': ('强度', 'Strength'),
  'noise': ('附加噪声', 'Noise'),
  'context_padding': ('上下文外延', 'Context padding'),
  'image_index': ('图片序号', 'Image index'),
  'image_id': ('图片编号', 'Image ID'),
  'image_path': ('图片路径', 'Image path'),
  'task': ('任务类型', 'Task'),
  'transparent_background': ('透明背景', 'Transparent background'),
  'thinking_level': ('思考深度', 'Thinking level'),
  'previous_interaction_id': ('关联上轮', 'Previous turn'),

  // 角色提示词与参考图引导
  'characters': ('角色列表', 'Characters'),
  'updates': ('修改列表', 'Updates'),
  'position_x': ('横坐标', 'X position'),
  'position_y': ('纵坐标', 'Y position'),
  'use_auto_position': ('自动站位', 'Auto position'),
  'ref_type': ('参考类型', 'Reference type'),
  'ref_ids': ('参考图列表', 'Reference IDs'),
  'prefer_same_outfit': ('保持服装一致', 'Keep same outfit'),
  'fidelity': ('还原度', 'Fidelity'),
  'information_extracted': ('信息提取度', 'Info extracted'),
  'normalize_vibe_strength': ('归一化风格强度', 'Normalize vibe strength'),
  'include_precise': ('含精准参考', 'Include precise'),
  'include_vibe': ('含风格参考', 'Include vibe'),
  'entry_id': ('条目编号', 'Entry ID'),

  // 本地词库与待整理区
  'entries': ('条目列表', 'Entries'),
  'favorite': ('收藏', 'Favorite'),
  'inbox_id': ('待整理编号', 'Inbox ID'),
  'inbox_ids': ('待整理列表', 'Inbox IDs'),
  'preview_inbox_id': ('预览图来源', 'Preview source'),
  'include_prompt_preview': ('含提示词预览', 'Include preview'),
  'allow_duplicate': ('允许重复', 'Allow duplicate'),
  'apply_prompt': ('应用提示词', 'Apply prompt'),
  'apply_precise_references': ('应用精准参考', 'Apply precise refs'),
  'apply_vibe_references': ('应用风格参考', 'Apply vibe refs'),
  'replace_references': ('替换现有参考', 'Replace refs'),
  'attach_workspace_references': ('附带精准参考', 'Attach precise refs'),
  'attach_workspace_vibes': ('附带风格参考', 'Attach vibe refs'),

  // 编程工作区与终端
  'command': ('终端命令', 'Command'),
  'working_dir': ('工作目录', 'Working dir'),
  'timeout_seconds': ('超时秒数', 'Timeout (s)'),
  'content': ('文件内容', 'Content'),
  'append': ('追加写入', 'Append'),
  'old_text': ('原文本', 'Old text'),
  'new_text': ('新文本', 'New text'),
  'replace_all': ('全部替换', 'Replace all'),
  'start_line': ('起始行', 'Start line'),
  'end_line': ('结束行', 'End line'),
  'recursive': ('递归', 'Recursive'),
  'is_regex': ('正则匹配', 'Regex'),
  'return_preview': ('返回预览', 'Return preview'),
  'caption': ('说明', 'Caption'),
  'max_frames': ('采样帧数', 'Max frames'),
  'start_sec': ('起始时间(秒)', 'Start (s)'),
  'end_sec': ('结束时间(秒)', 'End (s)'),
  'timestamps': ('采样时间点', 'Timestamps'),
  'fps': ('抽帧帧率', 'FPS'),
  'save_frames_dir': ('帧保存目录', 'Save frames dir'),

  // 画布与批注
  'index': ('图片序号', 'Image index'),
  'with_image': ('附带原图', 'With image'),
  'with_overlay': ('附带标注叠加', 'With overlay'),
  'include_image': ('附带原图', 'Include image'),
  'full_resolution': ('原图分辨率', 'Full resolution'),
  'annotation': ('批注序号', 'Annotation index'),
  'annotation_id': ('批注编号', 'Annotation ID'),
  'annotation_ids': ('批注列表', 'Annotation IDs'),
  'annotations': ('批注列表', 'Annotations'),
  'note': ('批注内容', 'Note'),
  'point': ('锚点坐标', 'Point'),
  'color': ('颜色', 'Color'),
  'color_index': ('颜色编号', 'Color'),
  'x': ('横坐标', 'X'),
  'y': ('纵坐标', 'Y'),
  'w': ('宽度', 'Width'),
  'h': ('高度', 'Height'),

  // 向用户确认
  'questions': ('问题列表', 'Questions'),
  'question': ('问题', 'Question'),
  'header': ('分组标题', 'Header'),
  'multiSelect': ('允许多选', 'Multi-select'),
  'options': ('候选项', 'Options'),
  'description': ('说明', 'Description'),
};

/// 常见操作枚举值 -> (中文可读名, 英文可读名)
const Map<String, (String, String)> _kActionValueLabels = {
  'local': ('离线查词', 'Local lookup'),
  'search': ('搜索', 'Search'),
  'get': ('读取详情', 'Get details'),
  'read': ('读取', 'Read'),
  'view': ('查看', 'View'),
  'list': ('查看列表', 'List'),
  'add': ('新增', 'Add'),
  'create': ('创建', 'Create'),
  'update': ('修改', 'Update'),
  'edit': ('编辑', 'Edit'),
  'delete': ('删除', 'Delete'),
  'remove': ('移除', 'Remove'),
  'clear': ('清空', 'Clear'),
  'apply': ('应用到工作台', 'Apply'),
  'set_preview': ('设置预览图', 'Set preview'),
  'extract': ('提取网页', 'Extract'),
  'domains': ('查看来源', 'Domains'),
  'related': ('关联标签', 'Related tags'),
  'artists': ('推荐画师', 'Recommend artists'),
  'suggest': ('标签联想', 'Suggest tags'),
  'list_inbox': ('查看待整理区', 'List inbox'),
  'read_inbox': ('读取待整理项', 'Read inbox'),
  'delete_inbox': ('删除待整理项', 'Delete inbox'),
  'apply_library': ('从词库应用', 'Apply from library'),
  'set_normalize': ('切换强度归一化', 'Toggle normalize'),
  'upsert': ('保存收藏', 'Save favorite'),
  'focus': ('焦点特写', 'Focus detail'),
  'standard': ('常规重绘', 'Standard'),
  'precise': ('精准参考', 'Precise ref'),
  'vibe': ('风格参考', 'Vibe ref'),
  'character': ('角色', 'Character'),
  'style': ('画风', 'Style'),
  'character_and_style': ('角色与画风', 'Character & style'),
  'rect': ('矩形选区', 'Rectangle'),
  'pin': ('图钉锚点', 'Pin'),
  'import_from_canvas': ('从画板导入工作区', 'Import from canvas'),
  'export_to_canvas': ('从工作区导出画板', 'Export to canvas'),
  'inspect_workspace': ('查看工作区媒体', 'Inspect workspace media'),
  'read_session': ('读取历史会话', 'Read session'),
  'storyboard': ('分帧拼图', 'Storyboard'),
  'frames': ('多帧单图', 'Frames'),
  'auto': ('自动', 'Auto'),
};

/// 将工具参数键名转为人类可读标签；未知字段自动将 snake_case / camelCase 拆词柔化。
String humanizeToolArgKey(String key, {required bool isZh, String? toolName}) {
  // 区分绘图步数与批处理步骤
  if (key == 'steps' && toolName != 'run_pipeline') {
    return isZh ? '采样步数' : 'Steps';
  }
  final known = _kArgKeyLabels[key];
  if (known != null) {
    return isZh ? known.$1 : known.$2;
  }
  return _softenIdentifier(key);
}

String _softenIdentifier(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return raw;
  final spaced = trimmed
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (m) => '${m.group(1)} ${m.group(2)}',
      )
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (spaced.isEmpty) return raw;
  return spaced[0].toUpperCase() + spaced.substring(1);
}

/// 将已知标量参数值（布尔、action/mode/kind 等枚举）转为人类可读文本；其余原样返回。
String humanizeToolScalarValue(
  String key,
  Object? value, {
  required bool isZh,
}) {
  if (value == null) return isZh ? '无' : 'None';
  if (value is bool) {
    return value ? (isZh ? '是' : 'Yes') : (isZh ? '否' : 'No');
  }
  if (value is String) {
    final lower = value.trim().toLowerCase();
    if (key == 'action' ||
        key == 'mode' ||
        key == 'kind' ||
        key == 'ref_type' ||
        key == 'type') {
      final mapped = _kActionValueLabels[lower];
      if (mapped != null) return isZh ? mapped.$1 : mapped.$2;
    }
    return value;
  }
  return value.toString();
}

/// 判断列表是否由纯标量值组成（可渲染为轻胶囊或自然短列表）
bool isScalarList(List<Object?> list) {
  if (list.isEmpty) return true;
  return list.every((e) => e == null || e is String || e is num || e is bool);
}

/// 判断列表是否由 Map 对象组成（如 characters / annotations / updates / entries / questions）
bool isObjectList(List<Object?> list) {
  if (list.isEmpty) return false;
  return list.every((e) => e is Map<Object?, Object?>);
}

/// 将任意 Map 转为安全的 `Map<String, dynamic>`（避免裸强转）
Map<String, dynamic> toSafeStringMap(Object? raw) {
  if (raw is! Map<Object?, Object?>) return const <String, dynamic>{};
  return <String, dynamic>{
    for (final entry in raw.entries) '${entry.key}': entry.value,
  };
}

/// 提取单个工具步骤（不含 run_pipeline 外层）的简洁人类可读副标题，
/// 原生适配单条关键词、action 语义和各类批量数组参数。
String extractToolStepSubtitle(
  String toolName,
  Map<String, dynamic> arguments,
  AppLocalizations l10n,
) {
  if (arguments.isEmpty) return '';
  final isZh = l10n.localeName.startsWith('zh');
  final joinSep = isZh ? '、' : ', ';

  final rawAction = arguments['action']?.toString().trim() ?? '';
  final actionLabel = rawAction.isNotEmpty
      ? humanizeToolScalarValue('action', rawAction, isZh: isZh)
      : '';

  // 1. 单值核心关键词 / 技能名 / 标题 / 链接 / 路径
  const singleTextKeys = [
    'query',
    'keyword',
    'tag',
    'skill_name',
    'name',
    'title',
    'url',
    'path',
  ];
  for (final key in singleTextKeys) {
    final val = arguments[key];
    if (val is String && val.trim().isNotEmpty) {
      final clean = sanitizeProcessLine(val);
      if (clean.isNotEmpty) {
        return actionLabel.isNotEmpty ? '$actionLabel · $clean' : clean;
      }
    }
  }

  // 2. 批量标量数组参数（如 skill_names / queries / urls / tags / paths / names / ids）
  const batchScalarKeys = [
    'skill_names',
    'queries',
    'tags',
    'names',
    'urls',
    'paths',
    'domains',
    'keys',
    'texts',
    'ids',
    'inbox_ids',
    'annotation_ids',
    'ref_ids',
  ];
  for (final key in batchScalarKeys) {
    final val = arguments[key];
    if (val is List<Object?> && val.isNotEmpty) {
      final items = <String>[
        for (final item in val)
          if (item != null && item.toString().trim().isNotEmpty)
            sanitizeProcessLine(item.toString()),
      ];
      if (items.isEmpty) continue;
      final summary = items.length <= 2
          ? items.join(joinSep)
          : l10n.chatToolBatchMoreCount(
              items.take(2).join(joinSep),
              items.length,
            );
      return actionLabel.isNotEmpty ? '$actionLabel · $summary' : summary;
    }
  }

  // 3. 批量对象数组参数（如 characters / annotations / updates / entries / notes / questions）
  const batchObjectKeys = [
    'characters',
    'annotations',
    'updates',
    'entries',
    'notes',
    'questions',
  ];
  for (final key in batchObjectKeys) {
    final val = arguments[key];
    if (val is List<Object?> && val.isNotEmpty) {
      final names = <String>[];
      for (final item in val) {
        if (item is Map<Object?, Object?>) {
          final label =
              item['name'] ??
              item['title'] ??
              item['header'] ??
              item['note'] ??
              item['text'] ??
              item['question'];
          if (label is String && label.trim().isNotEmpty) {
            names.add(sanitizeProcessLine(label));
          }
        }
      }
      final countText = names.isNotEmpty && names.length <= 2
          ? names.join(joinSep)
          : l10n.chatToolBatchItemCount(val.length);
      return actionLabel.isNotEmpty ? '$actionLabel · $countText' : countText;
    }
  }

  // 4. 修改工作台参数：提炼前几个可读字段名
  if (toolName == 'update_studio_parameters') {
    final labels = <String>[
      for (final k in arguments.keys)
        humanizeToolArgKey(k, isZh: isZh, toolName: toolName),
    ];
    if (labels.isNotEmpty) {
      return labels.length <= 3
          ? labels.join(joinSep)
          : l10n.chatToolBatchMoreCount(
              labels.take(2).join(joinSep),
              labels.length,
            );
    }
  }

  // 5. 仅有 action（如 list_inbox / clear / list）时返回可读操作名
  if (actionLabel.isNotEmpty) {
    return actionLabel;
  }

  return '';
}

/// 解析 `run_pipeline` 的 `steps` 数组为强类型子步骤列表
List<PipelineStepSpec> parsePipelineSteps(Map<String, dynamic> arguments) {
  final rawSteps = arguments['steps'];
  if (rawSteps is! List<Object?>) return const <PipelineStepSpec>[];

  final result = <PipelineStepSpec>[];
  for (var i = 0; i < rawSteps.length; i++) {
    final item = rawSteps[i];
    if (item is! Map<Object?, Object?>) continue;
    final map = toSafeStringMap(item);
    final rawId = map['id']?.toString().trim() ?? '';
    final stepId = rawId.isNotEmpty ? rawId : 'step_${i + 1}';
    final toolName = map['tool']?.toString().trim() ?? '';
    if (toolName.isEmpty) continue;
    result.add(
      PipelineStepSpec(
        index: i,
        id: stepId,
        toolName: toolName,
        args: toSafeStringMap(map['args']),
        whenExpr: map['when']?.toString().trim(),
        continueOnError: map['continue_on_error'] == true,
      ),
    );
  }
  return result;
}

final RegExp _pipelineReportHeaderPattern = RegExp(
  r'^\[([^\]]+)\]\s+([^\s:(]+)(?:\s*\((失败)\))?:\s*(.*)$',
);

/// 解析 `RunPipelineTool._formatReport` 生成的分段文本结果，按 stepId 映射回各子步骤。
Map<String, PipelineStepOutcome> parsePipelineReport(String? content) {
  if (content == null || content.trim().isEmpty) {
    return const <String, PipelineStepOutcome>{};
  }
  final outcomes = <String, PipelineStepOutcome>{};
  final lines = content.split('\n');

  String? currentId;
  String? currentTool;
  PipelineStepStatus currentStatus = PipelineStepStatus.done;
  final currentBuffer = <String>[];

  void flush() {
    final id = currentId;
    final tool = currentTool;
    if (id == null || tool == null) return;
    outcomes[id] = PipelineStepOutcome(
      id: id,
      toolName: tool,
      status: currentStatus,
      content: currentBuffer.join('\n').trim(),
    );
    currentId = null;
    currentTool = null;
    currentBuffer.clear();
  }

  for (final line in lines) {
    final match = _pipelineReportHeaderPattern.firstMatch(line);
    if (match != null) {
      flush();
      final id = match.group(1)!.trim();
      final tool = match.group(2)!.trim();
      final failedFlag = match.group(3);
      final inlineTail = (match.group(4) ?? '').trim();

      if (failedFlag != null) {
        currentId = id;
        currentTool = tool;
        currentStatus = PipelineStepStatus.failed;
        if (inlineTail.isNotEmpty) currentBuffer.add(inlineTail);
      } else if (inlineTail == '已跳过') {
        outcomes[id] = PipelineStepOutcome(
          id: id,
          toolName: tool,
          status: PipelineStepStatus.skipped,
          content: '',
        );
      } else if (inlineTail.startsWith('完成 (')) {
        outcomes[id] = PipelineStepOutcome(
          id: id,
          toolName: tool,
          status: PipelineStepStatus.done,
          content: inlineTail,
        );
      } else {
        currentId = id;
        currentTool = tool;
        currentStatus = PipelineStepStatus.done;
        if (inlineTail.isNotEmpty) currentBuffer.add(inlineTail);
      }
      continue;
    }

    if (currentId != null) {
      currentBuffer.add(line);
    }
  }
  flush();

  return outcomes;
}

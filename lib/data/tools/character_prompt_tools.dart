import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_aliases.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';

/// 回调类型：获取当前角色提示词列表
typedef CharacterPromptsGetter = List<NaiCharacterPrompt> Function();

/// 回调类型：整体更新角色提示词列表 (同步工作台 UI)
typedef CharacterPromptsUpdater =
    void Function(List<NaiCharacterPrompt> characters);

/// 回调类型：获取当前模型的角色数量上限 (V5=22，V4/V4.5=6，v3=0)
typedef CharacterLimitGetter = int Function();

/// 回调类型：获取全局角色位置模式 (true = AI 自动布局)
typedef CharacterAiPositionGetter = bool Function();

/// 构建角色提示词列表可读报表 (list 工具与参数报表共用)
///
/// [sanitizeText] 在开关打开时复用生成参数的 textForAgent。
/// 不传则原样返回，存档里的角色提示词不受影响。
String buildCharacterPromptsReport(
  List<NaiCharacterPrompt> characters, {
  bool aiPosition = true,
  String Function(String text)? sanitizeText,
}) {
  final positionMode = aiPosition
      ? 'AI 自动布局 (官方 AI\'s Choice，不发送位置参数)'
      : '自定义定位 (发送 use_coords 与各角色 center)';
  String visible(String text) {
    final shown = sanitizeText?.call(text) ?? text;
    return shown.isEmpty ? '(空)' : shown;
  }

  if (characters.isEmpty) {
    return '当前没有角色提示词 (单角色场景无需配置，主提示词即可)。'
        '位置模式: $positionMode。';
  }
  final lines = characters.asMap().entries.map((entry) {
    final index = entry.key;
    final c = entry.value;
    final showCoords = !aiPosition || c.useCustomPosition;
    final position = !aiPosition
        ? (c.useCustomPosition
              ? '手动 (${(c.positionX * 100).toStringAsFixed(0)}%, ${(c.positionY * 100).toStringAsFixed(0)}%)'
              : '自动布局')
        : 'AI 自动布局';
    return [
      '[$index] ${c.name} (id: ${c.id})',
      '    状态: ${c.enabled ? '启用' : '停用'} | 定位: $position',
      if (showCoords)
        '    坐标原值: position_x: ${c.positionX} | position_y: ${c.positionY}',
      '    正向: ${visible(c.prompt)}',
      '    负面: ${visible(c.negativePrompt)}',
    ].join('\n');
  });
  return '共 ${characters.length} 个角色提示词，位置模式: $positionMode。\n${lines.join('\n')}';
}

/// 工具参数错误结果
ToolResult _toolError(String toolCallId, String message) =>
    ToolResult.error(toolCallId: toolCallId, content: message);

/// 解析批量参数：未传数组时退化为「当前顶层参数即单条规格」
({List<Map<String, dynamic>> specs, String? error}) _resolveSpecs(
  Map<String, dynamic> args,
  String key,
) => resolveToolBatchSpecs(args, key: key);

/// 解析坐标值：兼容 `position_x`/`x`/`center.x` 及数字字符串
({double? x, double? y}) _extractPositionCoords(Map<String, dynamic> spec) {
  double? x = parseNullableDoubleArg(spec['position_x'] ?? spec['x']);
  double? y = parseNullableDoubleArg(spec['position_y'] ?? spec['y']);
  final center = parseMapArg(spec['center']);
  if (center != null) {
    x ??= parseNullableDoubleArg(center['x']);
    y ??= parseNullableDoubleArg(center['y']);
  }
  return (x: x, y: y);
}

/// 读取正向提示词：兼容 `prompt` / `positive_prompt` / `caption` 与标签数组
String? _extractOptionalPrompt(Map<String, dynamic> spec) {
  for (final key in const ['prompt', 'positive_prompt', 'caption']) {
    if (spec.containsKey(key) && spec[key] != null) {
      return parseOptionalStringArg(spec[key]);
    }
  }
  return null;
}

/// 读取负向提示词：兼容 `negative_prompt` / `uc` / `negative` 与标签数组
String? _extractOptionalNegativePrompt(Map<String, dynamic> spec) {
  for (final key in const ['negative_prompt', 'uc', 'negative']) {
    if (spec.containsKey(key) && spec[key] != null) {
      return parseOptionalStringArg(spec[key]);
    }
  }
  return null;
}

/// 解析单个或逗号/数组形式的 ID 列表
List<String> _parseIdList(Object? raw) {
  final out = <String>[];
  void collect(Object? item) {
    if (item == null) return;
    if (item is List) {
      for (final child in item) {
        collect(child);
      }
      return;
    }
    final text = parseTextArg(item);
    if (text.isEmpty) return;
    for (final part in text.split(RegExp(r'[,，、;；\s]+'))) {
      final clean = part.trim();
      if (clean.isNotEmpty) out.add(clean);
    }
  }

  collect(raw);
  return out;
}

/// 角色提示词列表查询工具
class NovelAiListCharacterPromptsTool extends AgentTool {
  final CharacterPromptsGetter getCharacterPrompts;
  final CharacterAiPositionGetter? getAiPosition;

  /// 返回给 Agent 前处理正负提示词。工作台传入当前参数的 textForAgent。
  final String Function(String text)? sanitizeText;

  NovelAiListCharacterPromptsTool({
    required this.getCharacterPrompts,
    this.getAiPosition,
    this.sanitizeText,
  }) : super(
         name: 'list_character_prompts',
         label: '角色列表',
         description: '查看工作台当前的全部多角色提示词 (id、名称、启停、定位与正负提示词) 与全局位置模式。',
         parameters: const {
           'type': 'object',
           'properties': <String, dynamic>{},
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    return ToolResult(
      toolCallId: toolCallId,
      content: buildCharacterPromptsReport(
        getCharacterPrompts(),
        aiPosition: getAiPosition?.call() ?? true,
        sanitizeText: sanitizeText,
      ),
    );
  }
}

/// 角色提示词添加工具 (支持 characters 数组一次添加复数角色)
class NovelAiAddCharacterPromptTool extends AgentTool {
  final CharacterPromptsGetter getCharacterPrompts;
  final CharacterPromptsUpdater updateCharacterPrompts;
  final CharacterLimitGetter? getCharacterLimit;
  final void Function()? onCustomPositionUsed;

  NovelAiAddCharacterPromptTool({
    required this.getCharacterPrompts,
    required this.updateCharacterPrompts,
    this.getCharacterLimit,
    this.onCustomPositionUsed,
  }) : super(
         name: 'add_character_prompt',
         label: '添加角色',
         executionMode: ToolExecutionMode.sequential,
         description:
             '为工作台添加一个多角色提示词 (V5 最多 22 个，V4/V4.5 最多 6 个)；'
             '需要一次添加复数角色时改用 characters 数组，一次调用即可，不要逐条多次调用。'
             '默认交由 AI 自动布局 (AI\'s Choice)：除非用户明确要求固定站位、漫画分镜占格或固定角落文字，否则严禁传 position_x/position_y（传坐标会强制切为自定义定位并限制自然构图）。'
             '添加后可配合 novelai_generate 进行多角色隔离生图；修改已有角色请用 update_character_prompt。',
         parameters: const {
           'type': 'object',
           'properties': {
             'name': {
               'type': 'string',
               'description': '角色名称 (仅本地标识，如 "银发少女"；留空自动命名)',
             },
             'prompt': {
               'type': 'string',
               'description':
                   '该角色的正向提示词 (以 girl/boy/other 等人数标签开头，不加数字；总人数标签如 2girls 写在主提示词)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '该角色专属的负面提示词 (留空则不排除)',
             },
             'position_x': {
               'type': 'number',
               'description':
                   '可选：手动定位坐标 X (0.0=最左, 1.0=最右)。默认留空不传，交由 AI 自动布局；仅在确需强制固定位置时传入（传入将自动切为自定义定位）',
             },
             'position_y': {
               'type': 'number',
               'description':
                   '可选：手动定位坐标 Y (0.0=最上, 1.0=最下)。默认留空不传，仅在确需强制固定位置时传入',
             },
             'characters': {
               'type': 'array',
               'description':
                   '批量添加多个角色：每项字段与顶层同名参数一致 (prompt 必填；position_x/y 默认留空不传，除非确需手动定位)，本次调用内一次全部添加',
               'items': {
                 'type': 'object',
                 'properties': {
                   'name': {'type': 'string', 'description': '角色名称 (留空自动命名)'},
                   'prompt': {'type': 'string', 'description': '该角色正向提示词'},
                   'negative_prompt': {
                     'type': 'string',
                     'description': '该角色负面提示词',
                   },
                   'position_x': {
                     'type': 'number',
                     'description': '可选：手动定位 X (0.0~1.0)，默认留空交由 AI 自动布局',
                   },
                   'position_y': {
                     'type': 'number',
                     'description': '可选：手动定位 Y (0.0~1.0)，默认留空交由 AI 自动布局',
                   },
                 },
                 'required': ['prompt'],
               },
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final characters = getCharacterPrompts();
    final limit = getCharacterLimit?.call() ?? 6;
    final batch = args['characters'] != null;
    final resolved = _resolveSpecs(args, 'characters');
    if (resolved.error case final String error) {
      return _toolError(toolCallId, '错误：$error');
    }
    final specs = resolved.specs;

    final prompts = <String>[];
    for (final spec in specs) {
      final prompt = (_extractOptionalPrompt(spec) ?? '').trim();
      if (prompt.isEmpty) {
        return _toolError(toolCallId, '错误：prompt (角色正向提示词) 不能为空。');
      }
      prompts.add(prompt);
    }

    final available = limit - characters.length;
    if (specs.length > available) {
      final detail = available <= 0
          ? '当前模型角色提示词已达上限 $limit 个'
          : '当前 $limit 个上限下仅剩 $available 个名额，本次要添加 ${specs.length} 个';
      return _toolError(
        toolCallId,
        '错误：$detail，请先用 character_prompts(action: "remove") 删除后再添加。',
      );
    }

    // 传入了任一坐标即视为手动定位；未传则按启用顺序自动布局
    final created = _buildNewCharacters(
      specs: specs,
      prompts: prompts,
      existingCount: characters.length,
    );

    updateCharacterPrompts([...characters, ...created]);
    final usedCustomCoords = created.any((c) => c.useCustomPosition);
    if (usedCustomCoords) {
      onCustomPositionUsed?.call();
    }

    return ToolResult(
      toolCallId: toolCallId,
      content: _formatAddResult(
        created: created,
        total: characters.length + created.length,
        batch: batch,
        usedCustomCoords: usedCustomCoords,
      ),
    );
  }

  List<NaiCharacterPrompt> _buildNewCharacters({
    required List<Map<String, dynamic>> specs,
    required List<String> prompts,
    required int existingCount,
  }) {
    final created = <NaiCharacterPrompt>[];
    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final coords = _extractPositionCoords(spec);
      final positionX = (coords.x ?? 0.5).clamp(0.0, 1.0);
      final positionY = (coords.y ?? 0.5).clamp(0.0, 1.0);
      final rawName = parseTextArg(spec['name']);
      final enabled = parseNullableBoolArg(spec['enabled']) ?? true;
      created.add(
        NaiCharacterPrompt.create(
          name: rawName.isEmpty ? '角色 ${existingCount + i + 1}' : rawName,
          prompt: prompts[i],
          negativePrompt: _extractOptionalNegativePrompt(spec) ?? '',
        ).copyWith(
          enabled: enabled,
          useCustomPosition: coords.x != null || coords.y != null,
          positionX: positionX,
          positionY: positionY,
        ),
      );
    }
    return created;
  }

  String _formatAddResult({
    required List<NaiCharacterPrompt> created,
    required int total,
    required bool batch,
    required bool usedCustomCoords,
  }) {
    final details = created
        .map(
          (c) =>
              '• 名称: ${c.name}\n'
              '• ID: ${c.id}\n'
              '• 正向提示词: 已设置\n'
              '• 负面提示词: ${c.negativePrompt.isEmpty ? '(空)' : '已设置'}\n'
              '• 定位: ${c.useCustomPosition ? '手动 (${c.positionX}, ${c.positionY})' : '自动布局 (跟随全局 AI 自动 / 自定义模式)'}',
        )
        .join('\n');
    final coordNote = usedCustomCoords && onCustomPositionUsed != null
        ? ' 已自动将全局角色位置模式切换为自定义定位。'
        : '';
    final tail = batch
        ? '当前共 $total 个角色。后续修改或删除角色请引用上述 ID。$coordNote'
        : '当前共 $total 个角色。后续修改或删除该角色请引用 ID: ${created.first.id}。$coordNote';
    return '${batch ? '已添加 ${created.length} 个角色提示词' : '已添加角色提示词'}并同步到工作台 UI：\n'
        '$details\n$tail';
  }
}

/// 角色提示词修改工具 (支持 updates 数组一次修改复数角色)
class NovelAiUpdateCharacterPromptTool extends AgentTool {
  final CharacterPromptsGetter getCharacterPrompts;
  final CharacterPromptsUpdater updateCharacterPrompts;
  final void Function()? onCustomPositionUsed;

  NovelAiUpdateCharacterPromptTool({
    required this.getCharacterPrompts,
    required this.updateCharacterPrompts,
    this.onCustomPositionUsed,
  }) : super(
         name: 'update_character_prompt',
         label: '修改角色',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 修改已有的角色提示词，只需传入要修改的字段 (名称/正负提示词/启停/定位坐标)，未传入的字段保持不变。'
             '一次修改复数角色时用 updates 数组 (每项含 id 与要改的字段)，避免逐条多次调用。'
             '全局位置模式 (AI 自动 / 自定义) 请用 update_studio_parameters 的 character_ai_position 参数切换。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {
               'type': 'string',
               'description':
                   '目标角色的 8 位十六进制 ID (可先用 list_character_prompts 查询)',
             },
             'name': {'type': 'string', 'description': '新的角色名称'},
             'prompt': {'type': 'string', 'description': '新的正向提示词'},
             'negative_prompt': {'type': 'string', 'description': '新的负面提示词'},
             'enabled': {
               'type': 'boolean',
               'description': '是否启用该角色 (false 则不参与生成)',
             },
             'position_x': {
               'type': 'number',
               'description': '可选：手动定位坐标 X (0.0~1.0)。非必要勿传，传入将切为手动定位',
             },
             'position_y': {
               'type': 'number',
               'description': '可选：手动定位坐标 Y (0.0~1.0)。非必要勿传，传入将切为手动定位',
             },
             'use_auto_position': {
               'type': 'boolean',
               'description': 'true 时清除手动定位，恢复按启用顺序自动布局',
             },
             'updates': {
               'type': 'array',
               'description':
                   '批量修改多个角色：每项含 id 与要修改的字段 (字段名与顶层同名参数一致)，本次调用内一次全部应用',
               'items': {
                 'type': 'object',
                 'properties': {
                   'id': {'type': 'string', 'description': '目标角色的 8 位十六进制 ID'},
                   'name': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'enabled': {'type': 'boolean'},
                   'position_x': {'type': 'number'},
                   'position_y': {'type': 'number'},
                   'use_auto_position': {'type': 'boolean'},
                 },
                 'required': ['id'],
               },
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final characters = getCharacterPrompts();
    final batch = args['updates'] != null;
    final resolved = _resolveSpecs(args, 'updates');
    if (resolved.error case final String error) {
      return _toolError(toolCallId, '错误：$error');
    }
    final specs = resolved.specs;

    if (!batch) {
      final id = parseTextArg(args['id']);
      if (id.isEmpty) {
        return _toolError(toolCallId, '错误：必须传入目标角色的 id (8 位十六进制)。');
      }
      if (!characters.any((c) => c.id == id)) {
        return _toolError(
          toolCallId,
          '错误：未找到 ID 为 $id 的角色。当前角色：'
          '${characters.isEmpty ? '(无)' : characters.map((c) => '${c.name}(${c.id})').join(', ')}。',
        );
      }
    }

    final newList = [...characters];
    final applied = <String>[];
    final failed = <String>[];
    var usedCustomCoords = false;
    for (final spec in specs) {
      final id = parseTextArg(spec['id']);
      if (id.isEmpty) {
        failed.add('缺少角色 id');
        continue;
      }
      final index = newList.indexWhere((c) => c.id == id);
      if (index < 0) {
        failed.add('未找到 ID 为 $id 的角色');
        continue;
      }
      final coords = _extractPositionCoords(spec);
      final result = _applyCharacterUpdate(newList[index], spec);
      if (result.changes.isEmpty) {
        failed.add('ID $id 未传入有效修改字段');
        continue;
      }
      if ((coords.x != null || coords.y != null) &&
          result.character.useCustomPosition) {
        usedCustomCoords = true;
      }
      newList[index] = result.character;
      applied.add(
        '已修改角色「${result.character.name}」(${result.character.id}) 并同步到工作台 UI：\n'
        '${result.changes.map((c) => '• $c').join('\n')}',
      );
    }

    if (applied.isEmpty) {
      if (batch) {
        return _toolError(toolCallId, '未修改任何角色：${failed.join('；')}。');
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: '未修改任何字段 (没有传入有效的更新内容)。',
      );
    }

    updateCharacterPrompts(newList);
    if (usedCustomCoords) {
      onCustomPositionUsed?.call();
    }
    final buffer = StringBuffer(applied.join('\n'));
    if (usedCustomCoords && onCustomPositionUsed != null) {
      buffer.write('\n已自动将全局角色位置模式切换为自定义定位。');
    }
    if (failed.isNotEmpty) {
      buffer.write('\n未修改：${failed.join('；')}。');
    }
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }
}

/// 对单个角色应用规格中的字段修改，返回新角色与人类可读的改动清单
({NaiCharacterPrompt character, List<String> changes}) _applyCharacterUpdate(
  NaiCharacterPrompt original,
  Map<String, dynamic> spec,
) {
  var updated = original;
  final changes = <String>[];
  if (spec.containsKey('name') && spec['name'] != null) {
    final name = parseTextArg(spec['name']);
    if (name.isNotEmpty) {
      updated = updated.copyWith(name: name);
      changes.add('名称: $name');
    }
  }
  final prompt = _extractOptionalPrompt(spec);
  if (prompt != null) {
    updated = updated.copyWith(prompt: prompt);
    changes.add('正向提示词: 已更新');
  }
  final negativePrompt = _extractOptionalNegativePrompt(spec);
  if (negativePrompt != null) {
    updated = updated.copyWith(negativePrompt: negativePrompt);
    changes.add('负面提示词: 已更新');
  }
  final enabled = parseNullableBoolArg(spec['enabled']);
  if (enabled != null) {
    updated = updated.copyWith(enabled: enabled);
    changes.add('启用状态: ${updated.enabled ? '启用' : '停用'}');
  }
  if (parseNullableBoolArg(spec['use_auto_position']) == true) {
    updated = updated.copyWith(useCustomPosition: false);
    changes.add('定位: 恢复自动布局');
  }
  final coords = _extractPositionCoords(spec);
  if (coords.x != null) {
    updated = updated.copyWith(
      positionX: coords.x!.clamp(0.0, 1.0),
      useCustomPosition: true,
    );
    changes.add('坐标 X: ${updated.positionX}');
  }
  if (coords.y != null) {
    updated = updated.copyWith(
      positionY: coords.y!.clamp(0.0, 1.0),
      useCustomPosition: true,
    );
    changes.add('坐标 Y: ${updated.positionY}');
  }
  return (character: updated, changes: changes);
}

/// 角色提示词删除工具 (支持 ids 数组一次删除复数角色)
class NovelAiRemoveCharacterPromptTool extends AgentTool {
  final CharacterPromptsGetter getCharacterPrompts;
  final CharacterPromptsUpdater updateCharacterPrompts;

  NovelAiRemoveCharacterPromptTool({
    required this.getCharacterPrompts,
    required this.updateCharacterPrompts,
  }) : super(
         name: 'remove_character_prompt',
         label: '删除角色',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 删除角色提示词并同步到工作台 UI；'
             '删除复数角色时用 ids 数组一次完成，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {'type': 'string', 'description': '要删除的角色 ID (8 位十六进制)'},
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的角色 ID 列表 (与 id 可并用)',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final characters = getCharacterPrompts();
    final ids = <String>{
      ..._parseIdList(args['id']),
      ..._parseIdList(args['ids']),
    };
    if (args.containsKey('ids') &&
        args['ids'] != null &&
        _parseIdList(args['ids']).isEmpty) {
      return _toolError(toolCallId, '错误：ids 必须是非空字符串数组。');
    }
    if (ids.isEmpty) {
      return _toolError(toolCallId, '错误：必须传入要删除的角色 id (或 ids 数组)。');
    }

    final matched = characters.where((c) => ids.contains(c.id)).toList();
    if (matched.isEmpty) {
      return _toolError(
        toolCallId,
        '错误：未找到 ID 为 ${ids.join('、')} 的角色。当前角色：'
        '${characters.isEmpty ? '(无)' : characters.map((c) => '${c.name}(${c.id})').join(', ')}。',
      );
    }

    updateCharacterPrompts(
      characters.where((c) => !ids.contains(c.id)).toList(),
    );

    final removed = matched.map((c) => '「${c.name}」(${c.id})').join('、');
    final missing = ids.where((id) => !matched.any((c) => c.id == id)).toList();
    final buffer = StringBuffer(
      '已删除角色$removed并同步到工作台 UI。当前剩余 ${characters.length - matched.length} 个角色。',
    );
    if (missing.isNotEmpty) buffer.write('未找到 ${missing.join('、')}。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }
}

/// 统一多角色提示词管理工具（合并 list / add / update / remove 为单工具 action 调度）
class CharacterPromptsTool extends AgentTool {
  final NovelAiListCharacterPromptsTool _listTool;
  final NovelAiAddCharacterPromptTool _addTool;
  final NovelAiUpdateCharacterPromptTool _updateTool;
  final NovelAiRemoveCharacterPromptTool _removeTool;

  CharacterPromptsTool({
    required List<NaiCharacterPrompt> Function() getCharacterPrompts,
    required void Function(List<NaiCharacterPrompt> next)
    updateCharacterPrompts,
    required bool Function() getAiPosition,
    required int Function() getCharacterLimit,
    void Function()? onCustomPositionUsed,
    String Function(String text)? sanitizeText,
  }) : _listTool = NovelAiListCharacterPromptsTool(
         getCharacterPrompts: getCharacterPrompts,
         getAiPosition: getAiPosition,
         sanitizeText: sanitizeText,
       ),
       _addTool = NovelAiAddCharacterPromptTool(
         getCharacterPrompts: getCharacterPrompts,
         updateCharacterPrompts: updateCharacterPrompts,
         getCharacterLimit: getCharacterLimit,
         onCustomPositionUsed: onCustomPositionUsed,
       ),
       _updateTool = NovelAiUpdateCharacterPromptTool(
         getCharacterPrompts: getCharacterPrompts,
         updateCharacterPrompts: updateCharacterPrompts,
         onCustomPositionUsed: onCustomPositionUsed,
       ),
       _removeTool = NovelAiRemoveCharacterPromptTool(
         getCharacterPrompts: getCharacterPrompts,
         updateCharacterPrompts: updateCharacterPrompts,
       ),
       super(
         name: 'character_prompts',
         label: '角色提示词管理',
         executionMode: ToolExecutionMode.sequential,
         description:
             '统一管理多主体/角色提示词槽位。默认使用 AI 自动布局 (AI\'s Choice)：'
             '除非用户明确要求固定站位、漫画分镜占格或固定角落文字，否则 add/update 一律不要传 position_x/position_y（传坐标会强制切为自定义定位并限制自然构图）。\n'
             '通过 action 选择操作（省略 action 且无写参时默认 list）：\n'
             '- list: 查看当前全部角色槽位与定位模式（可直接空参调用）；\n'
             '- add: 新增单个或批量角色槽位（支持 name/prompt/negative_prompt 或 characters 数组；坐标仅在确需手动定位时传）；\n'
             '- update: 按 id 或 updates 数组批量修改角色槽位（支持 use_auto_position: true 恢复自动布局）；\n'
             '- remove: 按 id 或 ids 数组批量删除角色槽位。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['list', 'add', 'update', 'remove'],
               'description': '操作类型：list（默认）/ add / update / remove',
             },
             'id': {
               'type': 'string',
               'description': '目标角色 ID (update / remove)',
             },
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的角色 ID 列表 (remove)',
             },
             'name': {
               'type': 'string',
               'description': '角色名称/类型 (add / update)',
             },
             'prompt': {
               'type': 'string',
               'description': '角色正向提示词 (add / update)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '角色负向提示词 (add / update)',
             },
             'enabled': {'type': 'boolean', 'description': '是否启用该槽位'},
             'use_auto_position': {
               'type': 'boolean',
               'description': 'true 时清除手动定位，恢复按启用顺序自动布局 (update)',
             },
             'position_x': {
               'type': 'number',
               'description':
                   '可选：手动水平锚点 0.0~1.0 (0=左, 0.5=中, 1=右)。默认留空不传，交由 AI 自动布局；仅在用户明确要求固定站位/分镜占格时传入',
             },
             'position_y': {
               'type': 'number',
               'description':
                   '可选：手动垂直锚点 0.0~1.0 (0=上, 0.5=中, 1=下)。默认留空不传，仅在确需手动定位时传入',
             },
             'characters': {
               'type': 'array',
               'description': '批量新增的角色数组 (add；每项含 prompt，position_x/y 默认留空不传)',
               'items': {
                 'type': 'object',
                 'properties': {
                   'name': {'type': 'string', 'description': '角色名称 (留空自动命名)'},
                   'prompt': {'type': 'string', 'description': '角色正向提示词'},
                   'negative_prompt': {
                     'type': 'string',
                     'description': '角色负向提示词',
                   },
                   'enabled': {'type': 'boolean'},
                   'position_x': {'type': 'number'},
                   'position_y': {'type': 'number'},
                 },
                 'required': ['prompt'],
               },
             },
             'updates': {
               'type': 'array',
               'description': '批量修改的角色数组，每项需含 id (update)',
               'items': {
                 'type': 'object',
                 'properties': {
                   'id': {'type': 'string', 'description': '目标角色 ID'},
                   'name': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'enabled': {'type': 'boolean'},
                   'use_auto_position': {'type': 'boolean'},
                   'position_x': {'type': 'number'},
                   'position_y': {'type': 'number'},
                 },
                 'required': ['id'],
               },
             },
           },
         },
       );

  /// 旧拆分角色工具名 -> 统一工具 action 映射（供 Harness / Pipeline 透明兼容）
  static const Map<String, String> legacyToolActions =
      kLegacyCharacterPromptToolActions;

  /// 根据旧工具名解析对应 action；非旧工具名返回 null
  static String? legacyActionForToolName(String toolName) =>
      legacyCharacterPromptActionForToolName(toolName);

  static bool _hasUpdateFields(Map<String, dynamic> args) {
    const keys = [
      'name',
      'prompt',
      'positive_prompt',
      'caption',
      'negative_prompt',
      'uc',
      'negative',
      'enabled',
      'position_x',
      'position_y',
      'x',
      'y',
      'center',
      'use_auto_position',
    ];
    return keys.any((k) => args.containsKey(k) && args[k] != null);
  }

  /// 规范化 action 别名；漏传 action 时结合入参形态安全推断（空参默认 list）
  static String _resolveAction(Map<String, dynamic> args) {
    final raw = parseTextArg(args['action']).toLowerCase();
    if (raw.isEmpty) {
      if (args['updates'] != null) return 'update';
      if (args['characters'] != null) return 'add';
      final hasId = parseTextArg(args['id']).isNotEmpty;
      final hasIds = _parseIdList(args['ids']).isNotEmpty;
      final hasUpdates = _hasUpdateFields(args);
      if (hasIds && !hasUpdates) return 'remove';
      if (hasId) {
        return hasUpdates ? 'update' : '__ambiguous_id__';
      }
      if (_extractOptionalPrompt(args) != null) return 'add';
      return 'list';
    }
    return switch (raw) {
      'list' ||
      'get' ||
      'view' ||
      'read' ||
      'show' ||
      'ls' ||
      'all' ||
      'inspect' ||
      'list_character_prompts' => 'list',
      'add' ||
      'create' ||
      'new' ||
      'insert' ||
      'append' ||
      'push' ||
      'add_character_prompt' => 'add',
      'update' ||
      'edit' ||
      'modify' ||
      'patch' ||
      'change' ||
      'update_character_prompt' => 'update',
      'set' =>
        (args['updates'] != null || parseTextArg(args['id']).isNotEmpty)
            ? 'update'
            : (args['characters'] != null ||
                  _extractOptionalPrompt(args) != null)
            ? 'add'
            : 'update',
      'remove' ||
      'delete' ||
      'del' ||
      'rm' ||
      'drop' ||
      'remove_character_prompt' => 'remove',
      _ => raw,
    };
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = _resolveAction(args);
    return switch (action) {
      'list' => _listTool.execute(toolCallId, args),
      'add' => _addTool.execute(toolCallId, args),
      'update' => _updateTool.execute(toolCallId, args),
      'remove' => _removeTool.execute(toolCallId, args),
      '__ambiguous_id__' => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：仅传了角色 id 但未指定 action，请明确传 action: "update"（附修改字段）或 action: "remove"。',
      ),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：character_prompts 的 action 必须是 list / add / update / remove'
            '（收到 "${parseTextArg(args['action'])}"）。'
            '示例：{"action": "list"} 或 {"action": "add", "prompt": "girl, ..."}。',
      ),
    };
  }
}

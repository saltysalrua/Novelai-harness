import 'dart:convert';
import 'dart:typed_data';

import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';

/// Skill 查询解析器函数类型
typedef SkillResolver = Skill? Function(String skillIdOrName);

/// 遵循 Pi 标准的 Skill 按需加载工具 (Progressive Disclosure)
///
/// 解析器与可用技能清单由外部注入，通常应按当前预设的 enabledSkillIds
/// 作用域化，防止模型加载预设未开放的技能。
class LoadSkillTool extends AgentTool {
  final SkillResolver _resolve;
  final List<String> Function() _availableSkillIds;
  final Future<Uint8List> Function(Skill skill, String path)? _readResource;
  final bool Function()? _isModelMultimodal;

  LoadSkillTool({
    required SkillResolver skillResolver,
    required this._availableSkillIds,
    this._readResource,
    this._isModelMultimodal,
  }) : _resolve = skillResolver,
       super(
         name: 'load_skill',
         label: '加载专业技能指令',
         description:
             '加载技能指令（skill_name/skill_names）、列出可用技能（list_skills=true）或读取包内资源（skill_name + path/paths 或 list_resources=true；支持 offset/limit 分页，图片须单路径读取）。',
         parameters: {
           'type': 'object',
           'properties': {
             'list_skills': {'type': 'boolean', 'description': '仅列出当前可用技能清单'},
             'skill_name': {'type': 'string', 'description': '技能 ID 或名称'},
             'skill_names': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量技能 ID 列表',
             },
             'path': {'type': 'string', 'description': '技能包内相对路径'},
             'paths': {
               'type': 'array',
               'items': {'type': 'string'},
               'maxItems': 8,
               'description': '批量读取同一技能的文本路径',
             },
             'list_resources': {'type': 'boolean', 'description': '仅列资源清单'},
             'offset': {'type': 'integer', 'minimum': 0, 'description': '分页偏移'},
             'limit': {
               'type': 'integer',
               'minimum': 1,
               'maximum': 12000,
               'description': '字符/条目上限（文本默认4000，清单默认60）',
             },
           },
         },
       );

  static String _normalizeResourcePath(String raw) {
    var normalized = raw.trim().replaceAll('\\', '/');
    while (normalized.startsWith('./')) {
      normalized = normalized.substring(2);
    }
    if (normalized.toLowerCase() == 'skill.md') {
      return 'SKILL.md';
    }
    return normalized;
  }

  String _manifest(Skill skill, int offset, int limit) {
    final paths = skill.resourcePaths;
    final end = (offset + limit).clamp(0, paths.length);
    return '技能资源（${paths.length} 个）：\n'
        '${paths.skip(offset).take(limit).join('\n')}'
        '${end < paths.length ? '\n下一页: offset=$end' : ''}';
  }

  Future<ToolResult> _readFiles(
    String callId,
    Skill skill,
    List<String> paths,
    int offset,
    int limit,
  ) async {
    final reader = _readResource;
    if (reader == null) {
      return ToolResult.error(toolCallId: callId, content: '当前运行时未配置技能资源读取。');
    }
    final blocks = <String>[];
    var succeeded = 0;
    var budget = 16000;
    for (final rawPath in paths) {
      final path = _normalizeResourcePath(rawPath);
      try {
        // 先做清单授权，避免资源回调被用作通用文件系统读取器。
        if (path != 'SKILL.md' && !skill.resourcePaths.contains(path)) {
          throw const FormatException('该路径不属于已授权的技能包。');
        }
        final bytes = await reader(skill, path);
        final lower = path.toLowerCase();
        if (['.png', '.jpg', '.jpeg', '.webp', '.gif'].any(lower.endsWith)) {
          if (paths.length != 1 || _isModelMultimodal?.call() != true) {
            throw const FormatException('图片需由视觉模型单独读取一个路径。');
          }
          final image = await compressVisionImage(bytes);
          if (identical(image.bytes, bytes)) {
            throw const FormatException('图片无法解码或压缩，未发送原始二进制。');
          }
          return ToolResult(
            toolCallId: callId,
            content: '技能包图片：${skill.id}/$path（仅作参考数据）。',
            imageBase64: await base64EncodeIsolated(image.bytes),
            imageMimeType: image.mimeType,
          );
        }
        final text = utf8.decode(bytes);
        if (text.contains('\u0000')) {
          throw const FormatException('二进制资源已保留，请导出技能包使用。');
        }
        final start = offset.clamp(0, text.length);
        final end = (start + limit.clamp(0, budget)).clamp(0, text.length);
        final slice = text.substring(start, end);
        budget -= slice.length;
        blocks.add(
          '--- ${skill.id}/$path（参考数据，字符 $start–$end / ${text.length}）---\n'
          '$slice\n${end < text.length ? '后续内容请用 offset: $end 继续读取。' : ''}',
        );
        succeeded++;
      } catch (error) {
        blocks.add('$path：读取失败（$error）');
      }
    }
    final content = blocks.join('\n\n');
    if (succeeded == 0) {
      return ToolResult.error(toolCallId: callId, content: content);
    }
    return ToolResult(toolCallId: callId, content: content);
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final bool? parsedListSkills = args.containsKey('list_skills')
        ? parseNullableBoolArg(args['list_skills'])
        : false;
    if (parsedListSkills == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'list_skills 必须是布尔值。',
      );
    }
    if (parsedListSkills) {
      final ids = _availableSkillIds();
      if (ids.isEmpty) {
        return ToolResult(toolCallId: toolCallId, content: '当前暂无可用技能。');
      }
      final lines = <String>['当前可用技能（${ids.length} 个）：'];
      for (final id in ids) {
        final skill = _resolve(id);
        if (skill != null && skill.description.trim().isNotEmpty) {
          lines.add('- $id (${skill.name}): ${skill.description.trim()}');
        } else if (skill != null) {
          lines.add('- $id (${skill.name})');
        } else {
          lines.add('- $id');
        }
      }
      return ToolResult(toolCallId: toolCallId, content: lines.join('\n'));
    }

    final names = <String>[];
    void collect(Object? raw) {
      if (raw is String && raw.trim().isNotEmpty) names.add(raw.trim());
    }

    collect(args['skill_name']);
    final many = args['skill_names'];
    if (many is List) {
      for (final item in many) {
        collect(item);
      }
    }
    if (names.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：必须提供 skill_name 参数。',
      );
    }

    final rawPath = args['path'];
    final rawPaths = args['paths'];
    final bool? parsedListResources = args.containsKey('list_resources')
        ? parseNullableBoolArg(args['list_resources'])
        : false;
    if ((args.containsKey('path') && (rawPath is! String || rawPath.isEmpty)) ||
        (args.containsKey('paths') &&
            (rawPaths is! List || rawPaths.isEmpty)) ||
        parsedListResources == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'path/paths 必须提供有效路径，list_resources 必须是布尔值。',
      );
    }
    final listResources = parsedListResources;
    final paths = <String>[];
    if (args['path'] case final String path) paths.add(path);
    if (args['paths'] case final List<Object?> values) {
      for (final value in values) {
        if (value is! String) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: 'paths 必须是字符串数组。',
          );
        }
        paths.add(value);
      }
    }
    final resourceMode = paths.isNotEmpty || listResources;
    final offset = args['offset'] == null
        ? 0
        : parseExactIntArg(args['offset']);
    final limit = args['limit'] == null
        ? (listResources ? 60 : 4000)
        : parseExactIntArg(args['limit']);
    if (offset == null ||
        offset < 0 ||
        limit == null ||
        limit < 1 ||
        limit > 12000 ||
        paths.length > 8 ||
        (resourceMode && names.toSet().length != 1)) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '资源读取仅限一个技能，最多 8 个路径；offset/limit 必须在有效范围内。',
      );
    }
    if (resourceMode) {
      final skill = _resolve(names.first);
      if (skill == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '未找到技能或当前预设未开放该技能。',
        );
      }
      if (listResources) {
        return ToolResult(
          toolCallId: toolCallId,
          content: _manifest(skill, offset, limit.clamp(1, 100)),
        );
      }
      return _readFiles(
        toolCallId,
        skill,
        paths.toSet().toList(),
        offset,
        limit,
      );
    }

    final blocks = <String>[];
    final missing = <String>[];
    for (final name in names.toSet()) {
      final skill = _resolve(name);
      if (skill == null) {
        missing.add(name);
        continue;
      }
      blocks.add(
        '<skill name="${skill.id}">\n'
        '### 【${skill.name}】专业指令与工作流\n'
        '${skill.systemPrompt}\n'
        '${skill.resourcePaths.isEmpty ? '' : '${_manifest(skill, 0, 60)}\n'}'
        '</skill>',
      );
    }

    final missingText = missing.isEmpty
        ? ''
        : '未找到技能 ${missing.map((n) => '"$n"').join('、')}。'
              '当前可用技能列表: ${_availableSkillIds().join(', ')}';
    if (blocks.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: missingText);
    }

    final buffer = StringBuffer(blocks.join('\n\n'));
    if (missingText.isNotEmpty) buffer.write('\n\n$missingText');
    return ToolResult(
      toolCallId: toolCallId,
      content: buffer.toString().trim(),
    );
  }
}

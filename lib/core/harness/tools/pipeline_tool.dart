import 'dart:convert';

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_aliases.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 轻量纯 Dart CodeMode 编排工具：单轮内串联多步工具调用、变量拼装与中间结果过滤。
///
/// 设计目标：
/// - 减少多轮 LLM 往返与中间大段结果对上下文的污染；
/// - 支持模块化字符串/数组拼装，便于在工具参数内完成提示词构造与隔离；
/// - 严格复用 [ToolRegistry] 与预设白名单校验，不绕过任何权限约束。
class RunPipelineTool extends AgentTool {
  static const int _maxSteps = 20;

  final ToolRegistry registry;
  final bool Function(String toolName)? isToolAllowed;
  final bool Function()? isCancelled;

  RunPipelineTool({required this.registry, this.isToolAllowed, this.isCancelled})
    : super(
        name: 'run_pipeline',
        label: '批量编排',
        executionMode: ToolExecutionMode.sequential,
        description:
            '单轮顺序编排多步工具（含二级/MCP 工具），支持 vars 拼装与 filter 裁剪。\n'
            'vars: 支持 {"join":[", ","@a",[...]]} / {"concat":[...]}；\n'
            'steps: [{id?, tool, args?, when?, continue_on_error?, filter?}]；\n'
            '引用: @id / @id.tags / @id.tags_list / @id.lines / @id.first_line / "{{id}}"；return_steps 支持 "last"。',
        parameters: const {
          'type': 'object',
          'properties': {
            'vars': {'type': 'object', 'description': '初始变量表'},
            'steps': {
              'type': 'array',
              'description': '顺序步骤列表（≤20步）',
              'items': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string', 'description': '步骤 ID（供 @id 引用）'},
                  'tool': {'type': 'string', 'description': '工具名'},
                  'args': {'type': 'object', 'description': '工具参数对象'},
                  'when': {'description': '执行条件（bool 或 @var / !@var）'},
                  'continue_on_error': {
                    'type': 'boolean',
                    'description': '失败后是否继续（默认 false）',
                  },
                  'filter': {
                    'type': 'object',
                    'description': '输出裁剪过滤',
                    'properties': {
                      'extract_tags': {'type': 'boolean'},
                      'grep': {'type': 'string'},
                      'max_lines': {'type': 'integer', 'minimum': 1},
                      'max_chars': {'type': 'integer', 'minimum': 1},
                      'silent': {'type': 'boolean'},
                    },
                  },
                },
                'required': ['tool'],
              },
            },
            'return_steps': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '仅详细返回这些步骤 ID（支持 "last"）',
            },
          },
          'required': ['steps'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final rawSteps = args['steps'];
    if (rawSteps is! List || rawSteps.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：steps 必须是非空步骤数组。',
      );
    }
    if (rawSteps.length > _maxSteps) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：单次编排最多支持 $_maxSteps 步（收到 ${rawSteps.length} 步）。',
      );
    }

    final envResult = _initializeEnv(args['vars']);
    if (envResult.error != null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: envResult.error!,
      );
    }
    final env = envResult.env;
    final orderedRecords = <_PipelineStepRecord>[];
    final collectedImages = <AgentMessageImage>[];
    var singlePrimaryStep = true;
    var hadAnyError = false;

    ToolResult buildPipelineResult({required bool isError}) {
      if (collectedImages.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: _formatReport(orderedRecords, args['return_steps']),
          isError: isError,
        );
      }
      if (singlePrimaryStep &&
          collectedImages.length == 1 &&
          collectedImages.single.filePath == null &&
          collectedImages.single.fileName == null &&
          collectedImages.single.caption == null &&
          collectedImages.single.mediaKind == null &&
          collectedImages.single.hasInlineBase64) {
        final single = collectedImages.single;
        return ToolResult(
          toolCallId: toolCallId,
          content: _formatReport(orderedRecords, args['return_steps']),
          isError: isError,
          imageBase64: single.base64,
          imageMimeType: single.mimeType,
          displayInChat: single.displayInChat ?? false,
          sendImageToLlm: single.sendImageToLlm ?? true,
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: _formatReport(orderedRecords, args['return_steps']),
        isError: isError,
        images: List<AgentMessageImage>.unmodifiable(collectedImages),
        displayInChat: collectedImages.any((img) => img.displayInChat == true),
        sendImageToLlm: collectedImages.any(
          (img) => img.sendImageToLlm != false,
        ),
      );
    }

    for (var i = 0; i < rawSteps.length; i++) {
      if (isCancelled?.call() == true) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: _formatAborted(orderedRecords),
        );
      }

      final outcome = await _executeSingleStep(
        toolCallId: toolCallId,
        index: i,
        rawStep: rawSteps[i],
        env: env,
      );
      if (outcome.fatalError != null) return outcome.fatalError!;

      final record = outcome.record!;
      orderedRecords.add(record);
      if (outcome.imageBase64 != null) {
        collectedImages.add(
          AgentMessageImage(
            base64: outcome.imageBase64!,
            mimeType: outcome.imageMimeType ?? 'image/png',
            displayInChat: outcome.displayInChat,
            sendImageToLlm: outcome.sendImageToLlm,
          ),
        );
      }
      if (outcome.images.isNotEmpty) {
        singlePrimaryStep = false;
        for (final img in outcome.images) {
          if (!img.hasImage) continue;
          collectedImages.add(
            AgentMessageImage(
              base64: img.hasInlineBase64 ? img.base64 : '',
              mimeType: img.mimeType,
              filePath: img.filePath,
              fileName: img.fileName,
              caption: img.caption,
              mediaKind: img.mediaKind,
              displayInChat: img.displayInChat ?? outcome.displayInChat,
              sendImageToLlm: img.sendImageToLlm ?? outcome.sendImageToLlm,
            ),
          );
        }
      }

      if (record.isError) {
        hadAnyError = true;
        if (!outcome.continueOnError) {
          return buildPipelineResult(isError: true);
        }
      }
    }

    return buildPipelineResult(
      isError:
          hadAnyError && orderedRecords.every((r) => r.isError || r.skipped),
    );
  }

  ({Map<String, Object?> env, String? error}) _initializeEnv(Object? rawVars) {
    final env = <String, Object?>{};
    final parsed = _coerceObjectMap(rawVars, fieldLabel: 'vars');
    if (parsed.error != null) {
      return (env: env, error: parsed.error);
    }
    final varsMap = parsed.map;
    if (varsMap != null) {
      final varsScope = <String, Object?>{};
      for (final entry in varsMap.entries) {
        final key = '${entry.key}';
        final resolved = _resolveValue(entry.value, env);
        env[key] = resolved;
        varsScope[key] = resolved;
      }
      env['vars'] = varsScope;
    }
    return (env: env, error: null);
  }

  static ({Map<Object?, Object?>? map, String? error}) _coerceObjectMap(
    Object? raw, {
    required String fieldLabel,
  }) {
    if (raw == null) return (map: null, error: null);
    if (raw is Map<Object?, Object?>) return (map: raw, error: null);
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return (map: const <String, Object?>{}, error: null);
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<Object?, Object?>) {
          return (map: decoded, error: null);
        }
      } on FormatException {
        return (map: null, error: '错误：$fieldLabel 必须是对象或合法的 JSON 对象字符串。');
      }
    }
    return (map: null, error: '错误：$fieldLabel 必须是对象或合法的 JSON 对象字符串。');
  }

  ({AgentTool? tool, String? legacyAction, ToolResult? error})
  _resolvePipelineTool({
    required String toolCallId,
    required String stepId,
    required String toolName,
  }) {
    var resolvedToolName = toolName;
    String? legacyAction;
    var targetTool = registry.get(resolvedToolName);
    if (targetTool == null) {
      final danbooruAction = legacyDanbooruActionForToolName(resolvedToolName);
      final characterAction = legacyCharacterPromptActionForToolName(
        resolvedToolName,
      );
      final annotationAction = legacyImageAnnotationActionForToolName(
        resolvedToolName,
      );
      if (danbooruAction != null && registry.get('danbooru_tags') != null) {
        resolvedToolName = 'danbooru_tags';
        legacyAction = danbooruAction;
        targetTool = registry.get(resolvedToolName);
      } else if (characterAction != null &&
          registry.get('character_prompts') != null) {
        resolvedToolName = 'character_prompts';
        legacyAction = characterAction;
        targetTool = registry.get(resolvedToolName);
      } else if (annotationAction != null &&
          registry.get('image_annotations') != null) {
        resolvedToolName = 'image_annotations';
        legacyAction = annotationAction;
        targetTool = registry.get(resolvedToolName);
      }
    }
    if (targetTool == null) {
      return (
        tool: null,
        legacyAction: null,
        error: ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：步骤 [$stepId] 引用了未知工具 "$toolName"。',
        ),
      );
    }
    if (isToolAllowed != null && !isToolAllowed!(resolvedToolName)) {
      return (
        tool: null,
        legacyAction: null,
        error: ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：步骤 [$stepId] 的工具 "$toolName" 未在当前预设中启用。',
        ),
      );
    }
    return (tool: targetTool, legacyAction: legacyAction, error: null);
  }

  Future<
    ({
      _PipelineStepRecord? record,
      bool continueOnError,
      String? imageBase64,
      String? imageMimeType,
      List<AgentMessageImage> images,
      bool displayInChat,
      bool sendImageToLlm,
      ToolResult? fatalError,
    })
  >
  _executeSingleStep({
    required String toolCallId,
    required int index,
    required Object? rawStep,
    required Map<String, Object?> env,
  }) async {
    if (rawStep is! Map) {
      return (
        record: null,
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：第 ${index + 1} 步必须是对象。',
        ),
      );
    }

    final step = Map<String, dynamic>.from(rawStep);
    final rawStepId = parseTextArg(step['id']);
    final stepId = rawStepId.isNotEmpty ? rawStepId : 'step_${index + 1}';
    final toolName = parseTextArg(step['tool']);
    if (toolName.isEmpty) {
      return (
        record: null,
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：步骤 [$stepId] 缺少 tool 名称。',
        ),
      );
    }
    if (toolName == name) {
      return (
        record: null,
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：步骤 [$stepId] 不允许递归调用 $name。',
        ),
      );
    }

    final whenValue = step['when'];
    if (whenValue != null && !_evalCondition(whenValue, env)) {
      return (
        record: _PipelineStepRecord(
          id: stepId,
          toolName: toolName,
          content: '(已跳过)',
          isError: false,
          silent: true,
          skipped: true,
        ),
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: null,
      );
    }

    final resolvedTool = _resolvePipelineTool(
      toolCallId: toolCallId,
      stepId: stepId,
      toolName: toolName,
    );
    if (resolvedTool.error != null) {
      return (
        record: null,
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: resolvedTool.error,
      );
    }

    final parsedArgs = _coerceObjectMap(
      step['args'],
      fieldLabel: '步骤 [$stepId] 的 args',
    );
    if (parsedArgs.error != null) {
      return (
        record: null,
        continueOnError: false,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: ToolResult.error(
          toolCallId: toolCallId,
          content: parsedArgs.error!,
        ),
      );
    }
    final rawArgs = parsedArgs.map;
    final resolvedArgs = switch (rawArgs != null
        ? _resolveValue(rawArgs, env)
        : null) {
      final Map<Object?, Object?> resolved => Map<String, dynamic>.from(
        resolved,
      ),
      _ => <String, dynamic>{},
    };
    if (resolvedTool.legacyAction != null &&
        !resolvedArgs.containsKey('action')) {
      resolvedArgs['action'] = resolvedTool.legacyAction;
    }

    final ToolResult stepResult;
    try {
      stepResult = await resolvedTool.tool!.execute(
        '${toolCallId}_$stepId',
        resolvedArgs,
      );
    } catch (e) {
      final errText = '步骤 [$stepId] 工具 "$toolName" 执行异常: $e';
      final record = _PipelineStepRecord(
        id: stepId,
        toolName: toolName,
        content: errText,
        rawLength: errText.length,
        isError: true,
      );
      env[stepId] = errText;
      env['last'] = errText;
      return (
        record: record,
        continueOnError: step['continue_on_error'] == true,
        imageBase64: null,
        imageMimeType: null,
        images: const <AgentMessageImage>[],
        displayInChat: false,
        sendImageToLlm: true,
        fatalError: null,
      );
    }

    final filterMap = switch (step['filter']) {
      final Map<Object?, Object?> rawFilter => Map<String, dynamic>.from(
        rawFilter,
      ),
      _ => null,
    };
    final filteredText = _applyFilter(stepResult.content, filterMap);
    final silent = filterMap?['silent'] == true;

    final record = _PipelineStepRecord(
      id: stepId,
      toolName: toolName,
      content: filteredText,
      rawLength: stepResult.content.length,
      isError: stepResult.isError,
      silent: silent,
    );
    env[stepId] = filteredText;
    env['last'] = filteredText;

    final hasImage =
        stepResult.imageBase64 != null && stepResult.imageBase64!.isNotEmpty;
    return (
      record: record,
      continueOnError: step['continue_on_error'] == true,
      imageBase64: hasImage ? stepResult.imageBase64 : null,
      imageMimeType: hasImage ? stepResult.imageMimeType : null,
      images: stepResult.images,
      displayInChat: stepResult.displayInChat,
      sendImageToLlm: stepResult.sendImageToLlm,
      fatalError: null,
    );
  }

  Object? _resolveValue(Object? value, Map<String, Object?> env) {
    if (value is String) {
      return _resolveString(value, env);
    }
    if (value is List) {
      return [for (final item in value) _resolveValue(item, env)];
    }
    if (value is Map) {
      if (value.length == 1 && value.containsKey('join')) {
        return _evalJoin(value['join'], env);
      }
      if (value.length == 1 && value.containsKey('concat')) {
        return _evalConcat(value['concat'], env);
      }
      return {
        for (final entry in value.entries)
          '${entry.key}': _resolveValue(entry.value, env),
      };
    }
    return value;
  }

  Object? _resolveString(String raw, Map<String, Object?> env) {
    if (raw.startsWith('@') && !raw.contains(RegExp(r'\s'))) {
      return _lookupRef(raw.substring(1), env);
    }
    if (!raw.contains('{{')) return raw;
    return raw.replaceAllMapped(RegExp(r'\{\{\s*([a-zA-Z0-9_.-]+)\s*\}\}'), (
      match,
    ) {
      final resolved = _lookupRef(match.group(1)!, env);
      return _stringify(resolved);
    });
  }

  ({Object? value, bool found}) _lookupRefWithPresence(
    String path,
    Map<String, Object?> env,
  ) {
    if (env.containsKey(path)) return (value: env[path], found: true);
    final dot = path.indexOf('.');
    if (dot <= 0) return (value: null, found: false);
    final root = path.substring(0, dot);
    final member = path.substring(dot + 1);
    if (!env.containsKey(root)) return (value: null, found: false);
    final base = env[root];
    if (base is Map && base.containsKey(member)) {
      return (value: base[member], found: true);
    }
    final text = _stringify(base);
    return switch (member) {
      'lines' => (value: _nonEmptyLines(text), found: true),
      'first_line' => (
        value: _nonEmptyLines(text).firstOrNull ?? '',
        found: true,
      ),
      'tags' => (value: _extractTagsList(text).join(', '), found: true),
      'tags_list' => (value: _extractTagsList(text), found: true),
      _ => (value: null, found: false),
    };
  }

  Object? _lookupRef(String path, Map<String, Object?> env) {
    final lookup = _lookupRefWithPresence(path, env);
    return lookup.found ? lookup.value : '@$path';
  }

  String _evalJoin(Object? spec, Map<String, Object?> env) {
    String sep = ', ';
    List<Object?> items = const [];
    if (spec is List && spec.isNotEmpty) {
      sep = _stringify(_resolveValue(spec.first, env));
      items = spec.skip(1).toList();
    } else if (spec is Map) {
      sep = _stringify(_resolveValue(spec['sep'] ?? ', ', env));
      final rawItems = spec['items'];
      if (rawItems is List) items = rawItems;
    }
    final flattened = <String>[];
    void collect(Object? item) {
      final resolved = _resolveValue(item, env);
      if (resolved is List) {
        for (final child in resolved) {
          collect(child);
        }
      } else if (resolved != null) {
        final s = _stringify(resolved).trim();
        if (s.isNotEmpty) flattened.add(s);
      }
    }

    for (final item in items) {
      collect(item);
    }
    return flattened.join(sep);
  }

  String _evalConcat(Object? spec, Map<String, Object?> env) {
    if (spec is! List) return _stringify(_resolveValue(spec, env));
    final buffer = StringBuffer();
    for (final item in spec) {
      final resolved = _resolveValue(item, env);
      if (resolved != null) buffer.write(_stringify(resolved));
    }
    return buffer.toString();
  }

  bool _evalCondition(Object? cond, Map<String, Object?> env) {
    if (cond is bool) return cond;
    if (cond is String) {
      final trimmed = cond.trim();
      final negate = trimmed.startsWith('!');
      final expr = negate ? trimmed.substring(1).trim() : trimmed;
      final Object? resolved;
      if (expr.startsWith('@') && !expr.contains(RegExp(r'\s'))) {
        final lookup = _lookupRefWithPresence(expr.substring(1), env);
        resolved = lookup.found ? lookup.value : null;
      } else {
        resolved = _resolveValue(expr, env);
      }
      final truthy = switch (resolved) {
        final bool b => b,
        final num n => n != 0,
        final String s =>
          s.trim().isNotEmpty && s.trim().toLowerCase() != 'false',
        final List<Object?> l => l.isNotEmpty,
        final Map<Object?, Object?> m => m.isNotEmpty,
        null => false,
        _ => true,
      };
      return negate ? !truthy : truthy;
    }
    return cond != null;
  }

  static String _stringify(Object? value) {
    return switch (value) {
      null => '',
      final String s => s,
      final List<Object?> l =>
        l.map(_stringify).where((s) => s.isNotEmpty).join(', '),
      final Map<Object?, Object?> m => jsonEncode(m),
      _ => '$value',
    };
  }

  static List<String> _nonEmptyLines(String text) => text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  /// 从 Danbooru / 建议工具输出中提取纯净标签名列表
  static List<String> _extractTagsList(String text) {
    final tags = <String>[];
    final seen = <String>{};
    for (final rawLine in _nonEmptyLines(text)) {
      if (!rawLine.startsWith('- ')) continue;
      var body = rawLine.substring(2).trim();
      final cutIndices = [
        body.indexOf(' ('),
        body.indexOf(' ['),
        body.indexOf(' --'),
      ].where((idx) => idx >= 0);
      if (cutIndices.isNotEmpty) {
        final cut = cutIndices.reduce((a, b) => a < b ? a : b);
        body = body.substring(0, cut).trim();
      }
      if (body.isNotEmpty && seen.add(body)) {
        tags.add(body);
      }
    }
    if (tags.isNotEmpty) return tags;
    // 回退：逗号分隔格式
    for (final part in text.split(',')) {
      final clean = part.trim();
      if (clean.isNotEmpty && !clean.contains('\n') && seen.add(clean)) {
        tags.add(clean);
      }
    }
    return tags;
  }

  static String _applyFilter(String text, Map<String, dynamic>? filter) {
    if (filter == null || filter.isEmpty) return text;
    var current = text;

    if (filter['extract_tags'] == true) {
      final tags = _extractTagsList(current);
      if (tags.isNotEmpty) {
        current = tags.join(', ');
      }
    }

    final grep = parseTextArg(filter['grep']);
    if (grep.isNotEmpty) {
      RegExp? pattern;
      try {
        pattern = RegExp(grep, caseSensitive: false);
      } catch (_) {}
      final matched = _nonEmptyLines(current).where((line) {
        if (pattern != null) return pattern.hasMatch(line);
        return line.toLowerCase().contains(grep.toLowerCase());
      }).toList();
      current = matched.join('\n');
    }

    final maxLines = parseNullableIntArg(filter['max_lines']);
    if (maxLines != null && maxLines > 0) {
      final lines = _nonEmptyLines(current);
      if (lines.length > maxLines) {
        current = '${lines.take(maxLines).join('\n')}\n…(共 ${lines.length} 行)';
      }
    }

    final maxChars = parseNullableIntArg(filter['max_chars']);
    if (maxChars != null && maxChars > 0 && current.length > maxChars) {
      current = '${current.substring(0, maxChars)}…(已截断，原长 ${current.length})';
    }

    return current;
  }

  static String _formatAborted(List<_PipelineStepRecord> records) {
    final prefix = records.isEmpty ? '' : '${_formatReport(records, null)}\n';
    return '$prefix用户已中断，后续编排步骤未执行。';
  }

  static String _formatReport(
    List<_PipelineStepRecord> records,
    Object? rawReturnSteps,
  ) {
    if (records.isEmpty) return '编排未执行任何步骤。';
    Set<String>? selectedIds;
    if (rawReturnSteps is List && rawReturnSteps.isNotEmpty) {
      selectedIds = rawReturnSteps.map((e) => e.toString().trim()).toSet();
      if (selectedIds.remove('last')) {
        selectedIds.add(records.last.id);
      }
    }

    final buffer = StringBuffer();
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      final isLast = i == records.length - 1;
      if (r.skipped) {
        buffer.writeln('[${r.id}] ${r.toolName}: 已跳过');
        continue;
      }
      final includeDetail = selectedIds != null
          ? (selectedIds.contains(r.id) || r.isError)
          : (!r.silent || isLast || r.isError);
      if (!includeDetail) {
        buffer.writeln('[${r.id}] ${r.toolName}: 完成 (${r.rawLength} 字符)');
      } else {
        final header = r.isError
            ? '[${r.id}] ${r.toolName} (失败):'
            : '[${r.id}] ${r.toolName}:';
        buffer.writeln(header);
        buffer.writeln(r.content);
      }
    }
    return buffer.toString().trim();
  }
}

class _PipelineStepRecord {
  final String id;
  final String toolName;
  final String content;
  final int rawLength;
  final bool isError;
  final bool silent;
  final bool skipped;

  const _PipelineStepRecord({
    required this.id,
    required this.toolName,
    required this.content,
    this.rawLength = 0,
    required this.isError,
    this.silent = false,
    this.skipped = false,
  });
}

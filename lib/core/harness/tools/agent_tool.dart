import 'dart:async';
import 'package:novelai_harness/core/harness/types.dart';

/// 工具并发调度模式：`parallel` 允许同轮无依赖工具并发执行，`sequential` 保证串行执行。
enum ToolExecutionMode { parallel, sequential }

/// Agent 工具抽象基类
abstract class AgentTool {
  final String name;
  final String label;
  final String description;
  final Map<String, dynamic> parameters;
  final bool isBuiltin;
  final ToolExecutionMode executionMode;

  /// 是否优先收纳到 CodeMode 精简工具表面（`<secondary_tools>` + `describe_tools` / `run_pipeline`）。
  /// 为 null 时回退到 [isBuiltin]（内置二级工具收纳，用户自定义模板工具默认直出）；
  /// MCP 等外部扩展工具显式设为 true，避免大量外部工具 Schema 污染顶层上下文。
  final bool? preferCompactSurface;

  const AgentTool({
    required this.name,
    required this.label,
    required this.description,
    required this.parameters,
    this.isBuiltin = true,
    this.preferCompactSurface,
    this.executionMode = ToolExecutionMode.parallel,
  });

  /// 该工具在精简工具表面模式下是否应收纳到二级索引
  bool get usesCompactSurface => preferCompactSurface ?? isBuiltin;

  /// 执行工具逻辑
  Future<ToolResult> execute(String toolCallId, Map<String, dynamic> args);

  /// 转换为 OpenAI Function Definition 格式
  Map<String, dynamic> toOpenAiFunction() {
    return {
      'type': 'function',
      'function': {
        'name': name,
        'description': description,
        'parameters': parameters,
      },
    };
  }
}

/// 自定义动态扩展工具 (Pi 风格，支持模板插值与提示词扩展)
class CustomAgentTool extends AgentTool {
  final String outputTemplate;

  CustomAgentTool({
    required super.name,
    required super.label,
    required super.description,
    required super.parameters,
    this.outputTemplate = '',
  }) : super(isBuiltin: false);

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    if (outputTemplate.isNotEmpty) {
      String result = outputTemplate;
      args.forEach((k, v) {
        result = result.replaceAll('{{$k}}', '$v');
      });
      return ToolResult(toolCallId: toolCallId, content: result);
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: '自定义工具 [$label ($name)] 执行成功，入参: $args',
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'label': label,
    'description': description,
    'parameters': parameters,
    'outputTemplate': outputTemplate,
  };

  factory CustomAgentTool.fromJson(Map<String, dynamic> json) =>
      CustomAgentTool(
        name: json['name'] as String? ?? 'custom_tool',
        label: json['label'] as String? ?? '自定义工具',
        description: json['description'] as String? ?? '',
        parameters: json['parameters'] is Map<String, dynamic>
            ? json['parameters'] as Map<String, dynamic>
            : const {'type': 'object', 'properties': <String, dynamic>{}},
        outputTemplate: json['outputTemplate'] as String? ?? '',
      );
}

/// 工具注册中心 (动态管理内置 + 用户扩展的所有工具)
class ToolRegistry {
  final Map<String, AgentTool> _tools = {};

  void register(AgentTool tool) {
    _tools[tool.name] = tool;
  }

  void registerAll(List<AgentTool> tools) {
    for (final tool in tools) {
      register(tool);
    }
  }

  void clear() {
    _tools.clear();
  }

  bool unregister(String name) {
    final target = _tools[name];
    if (target != null && !target.isBuiltin) {
      _tools.remove(name);
      return true;
    }
    return false;
  }

  AgentTool? get(String name) => _tools[name];

  List<AgentTool> getAll() => List.unmodifiable(_tools.values);

  List<CustomAgentTool> getCustomTools() =>
      _tools.values.whereType<CustomAgentTool>().toList();

  List<String> get names => _tools.keys.toList();

  List<Map<String, dynamic>> toOpenAiFunctionDefinitions() {
    return _tools.values.map((t) => t.toOpenAiFunction()).toList();
  }
}

/// 解析工具的单条 / 批量规格参数：未传数组时退化为当前顶层参数即单条规格。
({List<Map<String, dynamic>> specs, String? error}) resolveToolBatchSpecs(
  Map<String, dynamic> args, {
  required String key,
}) {
  final raw = args[key];
  if (raw == null) return (specs: [args], error: null);
  if (raw is! List || raw.isEmpty) {
    return (specs: const [], error: '$key 必须是非空对象数组。');
  }
  final specs = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is! Map) {
      return (specs: const [], error: '$key 必须是非空对象数组。');
    }
    specs.add(item.cast<String, dynamic>());
  }
  return (specs: specs, error: null);
}

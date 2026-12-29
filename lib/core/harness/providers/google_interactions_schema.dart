part of 'google_interactions_provider.dart';

/// Google Gemini Interactions API 的工具 Schema 与参数双向适配器。
///
/// Gemini Interactions API 对 `function_call` 走严格的受限解码（Constrained Decoding），
/// 遇到既无 `properties` 又未显式关闭 `additionalProperties` 的裸 `type: 'object'` 节点时，
/// 编译出的合法 key 集合为空，模型被迫只能输出 `{}`（典型症状：`run_pipeline` 的
/// `steps[].args` 与 `vars` 全部被锁死成空对象）。
///
/// 本适配器在 Interactions 协议边界透明执行双向转换：
/// 1. 出站声明（顶层 `tools` 与中段 `system_input.added_tools`）：将嵌套的自由字典
///    `type: 'object'` 改写为 `type: 'string'` 并附带 JSON 对象字符串提示；
/// 2. 入站响应（`function_call`）：依据工具原始 Schema 把对应路径的 JSON 字符串无损解码回
///    `Map<String, dynamic>`，对上层工具、UI 与会话落盘保持规范对象形态；
/// 3. 历史回放（`input` 中的 `function_call` 步）：按同一路径把规范对象重新编码为
///    JSON 字符串，确保多轮回放与 Interactions 声明类型完全自洽。
abstract final class GoogleInteractionsSchemaAdapter {
  static const String _jsonObjectHint =
      '（请传入合法的 JSON 对象字符串，例如 {"key":"value"}）';

  /// 收集当前请求可见的全部工具原始 Schema（顶层 tools + 中段 added_tools）
  static Map<String, Map<String, dynamic>> collectToolSchemas({
    required List<AgentTool> tools,
    required List<AgentMessage> messages,
  }) {
    final schemas = <String, Map<String, dynamic>>{
      for (final tool in tools) tool.name: tool.parameters,
    };
    for (final msg in messages) {
      for (final spec in msg.addedTools) {
        schemas[spec.name] = spec.parameters;
      }
    }
    return schemas;
  }

  /// 构建经 Interactions 适配的函数工具声明
  static Map<String, dynamic> buildFunctionDeclaration({
    required String name,
    required String description,
    required Map<String, dynamic> parameters,
  }) => <String, dynamic>{
    'type': 'function',
    'name': name,
    'description': description,
    'parameters': adaptParameters(parameters),
  };

  /// 递归适配工具的 `parameters` Schema（不修改原 Map）
  static Map<String, dynamic> adaptParameters(Map<String, dynamic> parameters) {
    return _adaptSchemaNode(parameters, isRoot: true);
  }

  /// 入站解码：将 Interactions 返回的 JSON 字符串字段按原始 Schema 还原为对象 Map
  static Map<String, dynamic> decodeArguments(
    Map<String, dynamic> arguments,
    Map<String, dynamic>? originalSchema,
  ) {
    if (originalSchema == null || arguments.isEmpty) {
      return arguments;
    }
    final decoded = _decodeNode(arguments, originalSchema, isRoot: true);
    return decoded is Map<String, dynamic> ? decoded : arguments;
  }

  /// 出站编码：历史 `function_call` 回放时，将自由对象字段按原始 Schema 编码为 JSON 字符串
  static Map<String, dynamic> encodeArguments(
    Map<String, dynamic> arguments,
    Map<String, dynamic>? originalSchema,
  ) {
    if (originalSchema == null || arguments.isEmpty) {
      return arguments;
    }
    final encoded = _encodeNode(arguments, originalSchema, isRoot: true);
    return encoded is Map<String, dynamic> ? encoded : arguments;
  }

  static bool _isFreeformObjectSchema(Map<String, dynamic> node) {
    if (node['type'] != 'object') return false;
    if (node['additionalProperties'] == false) return false;
    final props = node['properties'];
    if (props is Map && props.isNotEmpty) return false;
    if (node.containsKey('anyOf') ||
        node.containsKey('oneOf') ||
        node.containsKey('allOf') ||
        node.containsKey('patternProperties')) {
      return false;
    }
    return true;
  }

  static String _appendJsonObjectHint(Object? rawDescription) {
    final desc = rawDescription is String ? rawDescription.trim() : '';
    if (desc.isEmpty) {
      return 'JSON 对象字符串，例如 {"key":"value"}';
    }
    if (desc.contains('JSON 对象字符串')) return desc;
    return '$desc $_jsonObjectHint';
  }

  static Map<String, dynamic> _adaptSchemaNode(
    Map<String, dynamic> node, {
    required bool isRoot,
  }) {
    if (!isRoot && _isFreeformObjectSchema(node)) {
      return <String, dynamic>{
        'type': 'string',
        'description': _appendJsonObjectHint(node['description']),
      };
    }

    final result = <String, dynamic>{};
    for (final entry in node.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key == 'properties' && value is Map) {
        final adaptedProps = <String, dynamic>{};
        for (final prop in value.entries) {
          final propName = '${prop.key}';
          final propSchema = _asSchemaMap(prop.value);
          adaptedProps[propName] = propSchema != null
              ? _adaptSchemaNode(propSchema, isRoot: false)
              : prop.value;
        }
        result[key] = adaptedProps;
      } else if ((key == 'items' || key == 'additionalProperties') &&
          value is Map) {
        final subSchema = _asSchemaMap(value);
        result[key] = subSchema != null
            ? _adaptSchemaNode(subSchema, isRoot: false)
            : value;
      } else if ((key == 'anyOf' || key == 'oneOf' || key == 'allOf') &&
          value is List) {
        result[key] = [
          for (final branch in value)
            switch (_asSchemaMap(branch)) {
              final Map<String, dynamic> sub => _adaptSchemaNode(
                sub,
                isRoot: false,
              ),
              null => branch,
            },
        ];
      } else {
        result[key] = value;
      }
    }
    return result;
  }

  static Object? _decodeNode(
    Object? value,
    Map<String, dynamic> schema, {
    required bool isRoot,
  }) {
    if (value == null) return null;
    if (!isRoot && _isFreeformObjectSchema(schema)) {
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) return <String, dynamic>{};
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            return Map<String, dynamic>.from(decoded);
          }
        } on FormatException {
          return value;
        }
      }
      return value;
    }

    if (value is Map) {
      final props = _asSchemaMap(schema['properties']);
      final additionalSchema = _asSchemaMap(schema['additionalProperties']);
      if (props == null && additionalSchema == null) return value;
      final out = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = '${entry.key}';
        final propSchema =
            (props != null ? _asSchemaMap(props[key]) : null) ??
            additionalSchema;
        out[key] = propSchema != null
            ? _decodeNode(entry.value, propSchema, isRoot: false)
            : entry.value;
      }
      return out;
    }

    if (value is List) {
      final itemSchema = _asSchemaMap(schema['items']);
      if (itemSchema == null) return value;
      return [
        for (final item in value) _decodeNode(item, itemSchema, isRoot: false),
      ];
    }

    return value;
  }

  static Object? _encodeNode(
    Object? value,
    Map<String, dynamic> schema, {
    required bool isRoot,
  }) {
    if (value == null) return null;
    if (!isRoot && _isFreeformObjectSchema(schema)) {
      if (value is Map) {
        return jsonEncode(value);
      }
      return value;
    }

    if (value is Map) {
      final props = _asSchemaMap(schema['properties']);
      final additionalSchema = _asSchemaMap(schema['additionalProperties']);
      if (props == null && additionalSchema == null) return value;
      final out = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = '${entry.key}';
        final propSchema =
            (props != null ? _asSchemaMap(props[key]) : null) ??
            additionalSchema;
        out[key] = propSchema != null
            ? _encodeNode(entry.value, propSchema, isRoot: false)
            : entry.value;
      }
      return out;
    }

    if (value is List) {
      final itemSchema = _asSchemaMap(schema['items']);
      if (itemSchema == null) return value;
      return [
        for (final item in value) _encodeNode(item, itemSchema, isRoot: false),
      ];
    }

    return value;
  }

  static Map<String, dynamic>? _asSchemaMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }
}

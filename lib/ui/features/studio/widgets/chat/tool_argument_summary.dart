import 'dart:convert';

/// 将工具参数压缩为单行摘要: key=value key2="..."
String summarizeToolArguments(Map<String, dynamic> arguments) {
  if (arguments.isEmpty) return '{}';
  return arguments.entries
      .map((e) {
        final value = jsonEncode(e.value);
        final short = value.length > 60 ? '${value.substring(0, 60)}…' : value;
        return '${e.key}=$short';
      })
      .join(' ');
}

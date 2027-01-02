/// 安全工具参数解析辅助函数（兼容弱类型 JSON 输入，避免直接强转崩溃）。
library;

import 'dart:async';

/// 安全读取字符串参数（兼容 List / num / bool，空值返回空串并去首尾空白）。
String parseTextArg(Object? raw) {
  return switch (raw) {
    null => '',
    final String s => s.trim(),
    final List<Object?> l =>
      l.map(parseTextArg).where((s) => s.isNotEmpty).join(', '),
    _ => raw.toString().trim(),
  };
}

/// 安全读取可选字符串参数：仅当输入为 `null` 时返回 `null`，否则转为字符串。
/// 保留空字符串 `""`（用于显式清空字段等场景）。
String? parseOptionalStringArg(Object? raw) {
  return switch (raw) {
    null => null,
    final String s => s,
    final List<Object?> l =>
      l.map(parseTextArg).where((s) => s.isNotEmpty).join(', '),
    _ => raw.toString(),
  };
}

/// 编号、分页等不可截断的参数只接受整数值或十进制整数字符串。
int? parseExactIntArg(Object? raw) => switch (raw) {
  final int value => value,
  final double value when value.isFinite && value == value.toInt() =>
    value.toInt(),
  final String text => int.tryParse(text.trim(), radix: 10),
  _ => null,
};

/// 安全读取可选整型参数（兼容 int / num / 数字字符串；无法解析时返回 `null`）。
int? parseNullableIntArg(Object? raw) {
  return switch (raw) {
    final int i => i,
    final num n => n.isFinite ? n.toInt() : null,
    final String s => () {
      final trimmed = s.trim();
      final asInt = int.tryParse(trimmed);
      if (asInt != null) return asInt;
      final asDouble = double.tryParse(trimmed);
      return (asDouble != null && asDouble.isFinite) ? asDouble.toInt() : null;
    }(),
    _ => null,
  };
}

/// 安全读取整型参数（兼容 num 与数字字符串）。
int parseIntArg(Object? raw, int fallback) =>
    parseNullableIntArg(raw) ?? fallback;

/// 安全读取可选浮点参数（兼容 num 与数字字符串；非有限值或无法解析时返回 `null`）。
double? parseNullableDoubleArg(Object? raw) {
  return switch (raw) {
    final num n => n.isFinite ? n.toDouble() : null,
    final String s => () {
      final parsed = double.tryParse(s.trim());
      return (parsed != null && parsed.isFinite) ? parsed : null;
    }(),
    _ => null,
  };
}

/// 安全读取浮点参数（兼容 num 与数字字符串）。
double parseDoubleArg(Object? raw, double fallback) =>
    parseNullableDoubleArg(raw) ?? fallback;

/// 安全读取非负有限浮点数组参数（非列表或无有效项时返回 `null`）。
List<double>? parseNonNegativeDoubleListArg(Object? raw) {
  if (raw is! List<Object?> || raw.isEmpty) return null;
  final result = <double>[];
  for (final item in raw) {
    final value = parseNullableDoubleArg(item);
    if (value != null && value.isFinite && value >= 0) {
      result.add(value);
    }
  }
  return result.isEmpty ? null : result;
}

/// 安全读取可选布尔参数（兼容 bool / num / "true"/"false"/"1"/"0"/"yes"/"no"/"on"/"off"）。
bool? parseNullableBoolArg(Object? raw) {
  return switch (raw) {
    final bool b => b,
    final num n => n != 0,
    final String s => switch (s.trim().toLowerCase()) {
      'true' || '1' || 'yes' || 'on' => true,
      'false' || '0' || 'no' || 'off' => false,
      _ => null,
    },
    _ => null,
  };
}

/// 安全读取布尔参数（兼容 bool 与 "true"/"false"/"1"/"0"）。
bool parseBoolArg(Object? raw, bool fallback) =>
    parseNullableBoolArg(raw) ?? fallback;

/// 安全读取对象映射参数（非 Map 时返回 `null`）。
Map<String, dynamic>? parseMapArg(Object? raw) {
  if (raw is! Map) return null;
  return {for (final entry in raw.entries) entry.key.toString(): entry.value};
}

/// 为工具异步调用附加统一超时兜底，超时后抛出 [onTimeout] 构造的领域异常。
Future<T> withToolTimeout<T>(
  Future<T> future,
  Duration timeout, {
  required Exception Function() onTimeout,
}) async {
  try {
    return await future.timeout(timeout);
  } on TimeoutException {
    throw onTimeout();
  }
}

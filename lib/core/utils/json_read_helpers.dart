/// 跨层共用的 JSON 数值安全读取辅助函数（严格仅接受 `num`，不强转字符串）。
library;

/// 从 JSON Map 中读取 `double` 字段；缺失或非 `num` 时返回 [fallback]。
double readJsonDouble(
  Map<Object?, Object?> json,
  String key, [
  double fallback = 0.0,
]) {
  final raw = json[key];
  return raw is num ? raw.toDouble() : fallback;
}

/// 从 JSON Map 中读取可选 `double` 字段；缺失或非 `num` 时返回 `null`。
double? readJsonNullableDouble(Map<Object?, Object?> json, String key) {
  final raw = json[key];
  return raw is num ? raw.toDouble() : null;
}

/// 从 JSON Map 中读取 `int` 字段；缺失或非 `num` 时返回 [fallback]。
int readJsonInt(Map<Object?, Object?> json, String key, [int fallback = 0]) {
  final raw = json[key];
  return raw is num ? raw.toInt() : fallback;
}

/// 从 JSON Map 中读取可选 `int` 字段；缺失或非 `num` 时返回 `null`。
int? readJsonNullableInt(Map<Object?, Object?> json, String key) {
  final raw = json[key];
  return raw is num ? raw.toInt() : null;
}

/// 将任意 JSON 列表元素或值安全转为 `double`；非 `num` 时返回 [fallback]。
double coerceJsonDouble(Object? raw, [double fallback = 0.0]) =>
    raw is num ? raw.toDouble() : fallback;

/// 将任意 JSON 对象安全规整为 `Map<String, dynamic>`；非 Map 时返回 `null`。
Map<String, dynamic>? asStringMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map<Object?, Object?>) {
    return {for (final entry in raw.entries) entry.key.toString(): entry.value};
  }
  return null;
}

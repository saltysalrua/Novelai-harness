import 'package:flutter/foundation.dart' show immutable;

/// NovelAI API Key 账号配置项。
///
/// 仅将非敏感元数据（`id`、`name`）持久化至 SharedPreferences，
/// 敏感凭证 `apiKey` 由 `ConfigService` 独立写入 `SecretStore`。
@immutable
class NovelAiApiKeyProfile {
  /// 默认单 Key 迁移槽位 ID，对应 `ConfigStorageKeys.novelAiKey`。
  static const String defaultId = 'default';

  final String id;
  final String name;
  final String apiKey;

  const NovelAiApiKeyProfile({
    required this.id,
    this.name = '',
    this.apiKey = '',
  });

  NovelAiApiKeyProfile copyWith({String? id, String? name, String? apiKey}) =>
      NovelAiApiKeyProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        apiKey: apiKey ?? this.apiKey,
      );

  /// 仅序列化非敏感元数据；`apiKey` 由 `ConfigService` 独立写入 `SecretStore`。
  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory NovelAiApiKeyProfile.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] as String?)?.trim() ?? '';
    return NovelAiApiKeyProfile(
      id: rawId.isNotEmpty ? rawId : defaultId,
      name: (json['name'] as String?)?.trim() ?? '',
      apiKey: (json['apiKey'] as String?)?.trim() ?? '',
    );
  }

  /// 脱敏展示片段（如 `pst-ab…wxyz`），不暴露完整密钥。
  String get maskedKey {
    final clean = apiKey.trim();
    if (clean.isEmpty) return '';
    if (clean.length <= 8) return '••••';
    return '${clean.substring(0, 6)}…${clean.substring(clean.length - 4)}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NovelAiApiKeyProfile &&
          id == other.id &&
          name == other.name &&
          apiKey == other.apiKey;

  @override
  int get hashCode => Object.hash(id, name, apiKey);
}

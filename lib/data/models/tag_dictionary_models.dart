import 'package:flutter/foundation.dart' show immutable;

/// 已安装词库的元信息 (持久化在应用数据目录 tagdict/meta.json)
class TagDictMeta {
  const TagDictMeta({
    required this.entryCount,
    required this.etag,
    required this.installedAt,
    required this.lastCheckAt,
  });

  final int entryCount;
  final String etag;
  final DateTime installedAt;
  final DateTime lastCheckAt;

  Map<String, dynamic> toJson() => {
    'entryCount': entryCount,
    'etag': etag,
    'installedAt': installedAt.toIso8601String(),
    'lastCheckAt': lastCheckAt.toIso8601String(),
  };

  static TagDictMeta? fromJson(Map<String, dynamic> json) {
    final count = json['entryCount'];
    final etag = json['etag'];
    final installed = DateTime.tryParse(json['installedAt'] ?? '');
    final lastCheck = DateTime.tryParse(json['lastCheckAt'] ?? '');
    if (count is! int || etag is! String || installed == null) return null;
    // 兼容旧版本存储的弱校验前缀 (W/")，统一为规范形式
    final normalizedEtag = etag.startsWith('W/') ? etag.substring(2) : etag;
    return TagDictMeta(
      entryCount: count,
      etag: normalizedEtag,
      installedAt: installed,
      lastCheckAt: lastCheck ?? installed,
    );
  }
}

/// 一次词库更新的结果
class TagDictUpdateResult {
  const TagDictUpdateResult({
    required this.success,
    required this.message,
    this.upToDate = false,
    this.entryCount = 0,
  });

  final bool success;
  final String message;
  final bool upToDate;
  final int entryCount;
}

/// 单个标签行 (sqlite 读取结果的纯数据形态，便于合并与测试)
@immutable
class TagRow {
  const TagRow(this.name, this.category, this.cn, this.count);

  final String name;
  final int category;
  final String cn;
  final int count;
}

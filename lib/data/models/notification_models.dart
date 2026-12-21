import 'package:flutter/foundation.dart' show immutable;

/// 通知严重级别
enum AppNoticeLevel {
  error,
  warning,
  info;

  static AppNoticeLevel fromName(String? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return AppNoticeLevel.error;
  }
}

/// 通知所属业务来源
enum AppNoticeSource {
  generation,
  inpaint,
  agent,
  account,
  comfyUi,
  storage,
  system;

  static AppNoticeSource fromName(String? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return AppNoticeSource.system;
  }
}

/// 单条本地持久化的通知/报错记录
@immutable
class AppNoticeRecord {
  final String id;
  final AppNoticeLevel level;
  final AppNoticeSource source;
  final String message;
  final DateTime timestamp;
  final bool read;

  const AppNoticeRecord({
    required this.id,
    required this.level,
    required this.source,
    required this.message,
    required this.timestamp,
    this.read = false,
  });

  AppNoticeRecord copyWith({
    String? id,
    AppNoticeLevel? level,
    AppNoticeSource? source,
    String? message,
    DateTime? timestamp,
    bool? read,
  }) {
    return AppNoticeRecord(
      id: id ?? this.id,
      level: level ?? this.level,
      source: source ?? this.source,
      message: message ?? this.message,
      timestamp: timestamp ?? this.timestamp,
      read: read ?? this.read,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'level': level.name,
    'source': source.name,
    'message': message,
    'timestamp': timestamp.toIso8601String(),
    'read': read,
  };

  static AppNoticeRecord? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final message = json['message'];
    if (id is! String || id.isEmpty || message is! String || message.isEmpty) {
      return null;
    }
    final tsRaw = json['timestamp'];
    final timestamp =
        (tsRaw is String ? DateTime.tryParse(tsRaw) : null) ?? DateTime.now();
    return AppNoticeRecord(
      id: id,
      level: AppNoticeLevel.fromName(json['level'] as String?),
      source: AppNoticeSource.fromName(json['source'] as String?),
      message: message,
      timestamp: timestamp,
      read: json['read'] as bool? ?? false,
    );
  }
}

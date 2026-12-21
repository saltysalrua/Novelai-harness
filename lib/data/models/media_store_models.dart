import 'package:flutter/services.dart' show PlatformException;

/// 自选 SAF 导出目录信息 (原生目录选择器返回)。
class SafDirectoryInfo {
  const SafDirectoryInfo({required this.uri, required this.name});

  factory SafDirectoryInfo.fromChannelMap(Map<Object?, Object?> map) =>
      SafDirectoryInfo(
        uri: map['uri'] as String? ?? '',
        name: map['name'] as String? ?? '',
      );

  /// SAF 目录树 URI (`content://...`)，持久授权后跨重启可用。
  final String uri;

  /// 目录友好显示名 (设置页展示)。
  final String name;
}

/// 媒体库/剪贴板写入失败的统一异常，携带原生错误码与原因。
class MediaStoreException implements Exception {
  const MediaStoreException(this.message, {this.code});

  factory MediaStoreException.fromPlatform(PlatformException error) =>
      MediaStoreException(error.message ?? error.code, code: error.code);

  final String message;
  final String? code;

  /// Android 9 及以下缺少存储权限：调用方可回退 SAF 单文件导出。
  bool get isPermissionDenied => code == 'PERMISSION_DENIED';

  @override
  String toString() => code == null
      ? 'MediaStoreException: $message'
      : 'MediaStoreException($code): $message';
}

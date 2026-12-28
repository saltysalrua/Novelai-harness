import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 已安装在线词库 TSV 文件的本地存储辅助（叶模块，避免词库服务与更新服务循环依赖）。
class TagDictionaryInstalledStorage {
  TagDictionaryInstalledStorage._();

  @visibleForTesting
  TagDictionaryInstalledStorage.forTesting();

  static final TagDictionaryInstalledStorage instance =
      TagDictionaryInstalledStorage._();

  Directory? baseDirOverride;

  Future<Directory> baseDir() async {
    if (baseDirOverride != null) return baseDirOverride!;
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}${Platform.pathSeparator}tagdict');
  }

  File tsvFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}danbooru.tsv');

  /// 读取本地已安装的在线词库内容；无文件、空内容或路径不可用时返回 null。
  Future<String?> readInstalledTsvIfPresent() async {
    try {
      final dir = await baseDir();
      final file = tsvFile(dir);
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      return content;
    } on MissingPluginException {
      return null;
    } on FileSystemException {
      return null;
    } catch (_) {
      return null;
    }
  }
}

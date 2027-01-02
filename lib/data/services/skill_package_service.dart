import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/skills/skill_format_exception.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 标准技能包的唯一文件边界：安全解包、托管存储、资源读取和无损导出。
/// 从不执行脚本，也不把文档中的 allowed-tools 当作权限。
class SkillPackageService {
  static const maxPackageBytes = 32 * 1024 * 1024;
  static const maxFileBytes = 8 * 1024 * 1024;
  static const maxFiles = 512;
  static const maxInstructionBytes = 256 * 1024;
  static const missingPackageError = SkillFormatException(
    SkillFormatError.missingPackage,
    '技能包文件缺失，请重新导入。',
  );

  /// 标准规范：小写字母、数字与连字符，不能以连字符开头或结尾。
  static final RegExp skillIdPattern = kSkillIdPattern;
  final Future<Directory> Function() _rootDirectory;

  SkillPackageService({Future<Directory> Function()? rootDirectory})
    : _rootDirectory = rootDirectory ?? _defaultRoot;

  static Future<Directory> _defaultRoot() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'skill_packages'),
  );

  Future<SkillPackage> readImportFile(String path, {String? filename}) async {
    final bytes = await _readBounded(File(path), maxPackageBytes);
    final resolvedName = (filename != null && filename.trim().isNotEmpty)
        ? filename.trim()
        : p.basename(path);
    return Isolate.run(() => decodeImport(bytes, resolvedName));
  }

  /// 读取单个文件并支持多技能 ZIP 批量拆包。
  Future<List<SkillPackage>> readImportFileAll(
    String path, {
    String? filename,
  }) async {
    final bytes = await _readBounded(File(path), maxPackageBytes);
    final resolvedName = (filename != null && filename.trim().isNotEmpty)
        ? filename.trim()
        : p.basename(path);
    return Isolate.run(() => decodeImportAll(bytes, resolvedName));
  }

  /// 按路径实际类型（文件或目录，不跟随符号链接）分发读取技能包列表。
  Future<List<SkillPackage>> readImportPathAll(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      return readImportDirectoryAll(path);
    }
    if (type == FileSystemEntityType.file) {
      return readImportFileAll(path);
    }
    return const [];
  }

  /// 直接从内存字节解码技能包（Android SAF 文件选择器未落盘本地路径时走此入口）。
  Future<SkillPackage> readImportBytes(Uint8List bytes, String filename) {
    if (bytes.length > maxPackageBytes) {
      throw const SkillFormatException(
        SkillFormatError.packageTooLarge,
        '技能包不能超过 32 MiB。',
      );
    }
    return Isolate.run(() => decodeImport(bytes, filename));
  }

  /// 直接从内存字节解码并支持多技能 ZIP 批量拆包。
  Future<List<SkillPackage>> readImportBytesAll(
    Uint8List bytes,
    String filename,
  ) {
    if (bytes.length > maxPackageBytes) {
      throw const SkillFormatException(
        SkillFormatError.packageTooLarge,
        '技能包不能超过 32 MiB。',
      );
    }
    return Isolate.run(() => decodeImportAll(bytes, filename));
  }

  /// .skill 是 ZIP 容器的常用扩展名；Markdown 继续兼容单文件导入。
  static SkillPackage decodeImport(Uint8List bytes, String filename) {
    final packages = decodeImportAll(bytes, filename, allowMultiple: false);
    return packages.single;
  }

  /// 解码技能导入文件；当 [allowMultiple] 为 true 时允许一个 ZIP 包含多个技能目录。
  static List<SkillPackage> decodeImportAll(
    Uint8List bytes,
    String filename, {
    bool allowMultiple = true,
  }) {
    if (bytes.length > maxPackageBytes) {
      throw const SkillFormatException(
        SkillFormatError.packageTooLarge,
        '技能包不能超过 32 MiB。',
      );
    }
    if (p.extension(filename).toLowerCase() == '.md') {
      if (bytes.length > maxInstructionBytes) {
        throw const SkillFormatException(
          SkillFormatError.instructionsTooLarge,
          'SKILL.md 不能超过 256 KiB。',
        );
      }
      final skill = Skill.fromSkillMd(
        utf8.decode(bytes),
        defaultId: p.basenameWithoutExtension(filename).toLowerCase() == 'skill'
            ? 'imported-skill'
            : p.basenameWithoutExtension(filename),
      );
      return [
        SkillPackage(skill: skill, files: {'SKILL.md': bytes}),
      ];
    }
    if (!['.zip', '.skill'].contains(p.extension(filename).toLowerCase())) {
      throw const SkillFormatException(
        SkillFormatError.fileType,
        '请选择 .zip、.skill 或 .md 文件。',
      );
    }
    try {
      // 直接检查中央目录，避免 ZipDecoder 自动解压符号链接与合并同名项。
      final directory = ZipDirectory.read(InputStream(bytes));
      if (directory.fileHeaders.length > maxFiles * 2) {
        throw const SkillFormatException(
          SkillFormatError.tooManyEntries,
          '技能包条目过多。',
        );
      }
      final paths = <String>{};
      final files = <String, Uint8List>{};
      var total = 0;
      for (final header in directory.fileHeaders) {
        // 兼容 Windows 打包工具生成的反斜杠分隔符，同时保持 validatePath 的严格安全校验。
        final rawName = header.filename.replaceAll('\\', '/');
        final isDirectory = rawName.endsWith('/');
        final trimmed = isDirectory
            ? rawName.substring(0, rawName.length - 1)
            : rawName;
        if (trimmed.isEmpty) continue;
        if (_ignoredPath(trimmed)) continue;
        final path = validatePath(trimmed);
        final mode = (header.externalFileAttributes ?? 0) >> 16;
        final type = mode & 0xf000;
        if (type != 0 && type != 0x8000 && type != 0x4000) {
          throw const SkillFormatException(
            SkillFormatError.specialFile,
            '技能包不允许链接或特殊文件。',
          );
        }
        if (!paths.add(path.toLowerCase())) {
          throw SkillFormatException(
            SkillFormatError.duplicatePath,
            '技能包存在重复路径：$path',
            detail: path,
          );
        }
        if (isDirectory || type == 0x4000) continue;
        final size = header.uncompressedSize ?? -1;
        if (size < 0 ||
            size > maxFileBytes ||
            (total += size) > maxPackageBytes ||
            files.length >= maxFiles) {
          throw const SkillFormatException(
            SkillFormatError.sizeLimit,
            '技能包超出限制：单文件 8 MiB、总量 32 MiB、512 个文件。',
          );
        }
        final file = header.file;
        if (file == null || (file.flags & 1) != 0) {
          throw const SkillFormatException(
            SkillFormatError.encrypted,
            '不支持加密或损坏的技能包。',
          );
        }
        final compressed = file.rawContent?.toUint8List();
        if (compressed == null) {
          throw const SkillFormatException(
            SkillFormatError.missingData,
            '技能包文件数据缺失。',
          );
        }
        final Uint8List content;
        switch (file.compressionMethod) {
          case ZipFile.zipCompressionStore:
            content = Uint8List.fromList(compressed);
          case ZipFile.zipCompressionDeflate:
            // 按输出块限制实际大小，不信任 ZIP 声称的未压缩长度。
            try {
              content = BoundedDecompression.zlibDecode(
                compressed,
                maxBytes: size,
                raw: true,
              );
            } on DecompressionLimitExceededException {
              throw const SkillFormatException(
                SkillFormatError.unpackedSize,
                '解压文件超过大小限制。',
              );
            }
          default:
            throw const SkillFormatException(
              SkillFormatError.compression,
              '技能包仅支持 ZIP Store / Deflate 压缩。',
            );
        }
        if (content.length != size || getCrc32(content) != header.crc32) {
          throw const SkillFormatException(
            SkillFormatError.checksum,
            '技能包长度或 CRC 校验失败。',
          );
        }
        files[path] = content;
      }
      return _fromFilesAll(files, allowMultiple: allowMultiple);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const SkillFormatException(
        SkillFormatError.invalidZip,
        '无法读取 ZIP 技能包，请检查文件是否完整。',
      );
    }
  }

  Future<SkillPackage> readImportDirectory(String path) async {
    final packages = await readImportDirectoryAll(path, allowMultiple: false);
    return packages.single;
  }

  Future<List<SkillPackage>> readImportDirectoryAll(
    String path, {
    bool allowMultiple = true,
  }) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const SkillFormatException(
        SkillFormatError.directory,
        '请选择普通技能文件夹，不能选择链接。',
      );
    }
    final root = Directory(await Directory(path).resolveSymbolicLinks());
    final files = <String, Uint8List>{};
    final directories = <Directory>[root];
    final seen = <String>{};
    var total = 0;
    var count = 0;
    while (directories.isNotEmpty) {
      final directory = directories.removeLast();
      await for (final entity in directory.list(followLinks: false)) {
        if (++count > maxFiles * 2) {
          throw const SkillFormatException(
            SkillFormatError.tooManyEntries,
            '技能包条目过多。',
          );
        }
        final relative = p
            .relative(entity.path, from: root.path)
            .split(p.separator)
            .join('/');
        if (_ignoredPath(relative)) continue;
        final key = validatePath(relative);
        if (!seen.add(key.toLowerCase())) {
          throw SkillFormatException(
            SkillFormatError.duplicatePath,
            '技能包存在重复路径：$key',
            detail: key,
          );
        }
        if (entity is Link) {
          throw const SkillFormatException(
            SkillFormatError.linkFile,
            '技能包不允许链接文件。',
          );
        }
        final resolved = await entity.resolveSymbolicLinks();
        if (!p.isWithin(root.path, resolved)) {
          throw const SkillFormatException(
            SkillFormatError.pathEscape,
            '技能包路径越界。',
          );
        }
        if (entity is Directory) {
          directories.add(entity);
        } else if (entity is File) {
          final bytes = await _readBounded(entity, maxFileBytes);
          total += bytes.length;
          if (total > maxPackageBytes || files.length >= maxFiles) {
            throw const SkillFormatException(
              SkillFormatError.packageLimit,
              '技能包不能超过 32 MiB 或 512 个文件。',
            );
          }
          files[key] = bytes;
        } else {
          throw const SkillFormatException(
            SkillFormatError.specialEntry,
            '技能包不允许特殊文件。',
          );
        }
      }
    }
    return _fromFilesAll(files, allowMultiple: allowMultiple);
  }

  static bool _ignoredPath(String path) => path.split('/').any((part) {
    final lower = part.toLowerCase();
    return lower == '.git' ||
        lower == '__macosx' ||
        lower == '.ds_store' ||
        lower == 'thumbs.db' ||
        lower == 'desktop.ini' ||
        part.startsWith('._');
  });

  static List<SkillPackage> _fromFilesAll(
    Map<String, Uint8List> files, {
    required bool allowMultiple,
  }) {
    final entries =
        files.keys
            .where((key) => p.posix.basename(key).toLowerCase() == 'skill.md')
            .toList()
          ..sort();
    if (entries.isEmpty || (!allowMultiple && entries.length != 1)) {
      throw const SkillFormatException(
        SkillFormatError.oneEntry,
        '请选择包含一个 SKILL.md 的技能目录或压缩包；多个技能请分别导入。',
      );
    }

    // 预计算每个技能的目录前缀，若存在嵌套目录则较深前缀优先归属子技能。
    final prefixes = <String, String>{
      for (final entry in entries)
        entry: entry.substring(
          0,
          entry.length - p.posix.basename(entry).length,
        ),
    };

    final packages = <SkillPackage>[];
    for (final entry in entries) {
      final bytes = files[entry]!;
      if (bytes.length > maxInstructionBytes) {
        throw const SkillFormatException(
          SkillFormatError.instructionsTooLarge,
          'SKILL.md 不能超过 256 KiB。',
        );
      }
      final prefix = prefixes[entry]!;
      final defaultFolderId = prefix.isEmpty
          ? ''
          : p.posix.basename(prefix.substring(0, prefix.length - 1));
      final skill = Skill.fromSkillMd(
        utf8.decode(bytes),
        defaultId: defaultFolderId,
      );
      validateSkill(skill);

      final nestedChildPrefixes = prefixes.values
          .where(
            (other) =>
                other != prefix &&
                other.length > prefix.length &&
                other.startsWith(prefix),
          )
          .toList();

      final selected = <String, Uint8List>{};
      for (final item in files.entries) {
        if (!item.key.startsWith(prefix)) continue;
        if (nestedChildPrefixes.any(item.key.startsWith)) {
          continue;
        }
        final rel = item.key.substring(prefix.length);
        final normalizedRel = rel.toLowerCase() == 'skill.md'
            ? 'SKILL.md'
            : rel;
        selected[normalizedRel] = item.value;
      }
      _validateFileTree(selected);
      packages.add(
        SkillPackage(
          skill: skill.copyWith(resourcePaths: _resourcePaths(selected)),
          files: selected,
        ),
      );
    }
    return packages;
  }

  static void validateSkill(Skill skill) {
    if (!skillIdPattern.hasMatch(skill.id)) {
      throw const SkillFormatException(
        SkillFormatError.invalidId,
        '技能标识应为 1–64 位小写字母、数字与连字符，不能以连字符开头或结尾。',
      );
    }
    if (skill.description.trim().isEmpty || skill.description.length > 1024) {
      throw const SkillFormatException(
        SkillFormatError.description,
        '标准技能 description 必须为 1–1024 个字符。',
      );
    }
  }

  static List<String> _resourcePaths(Map<String, Uint8List> files) =>
      files.keys.where((name) => name != 'SKILL.md').toList()..sort();

  static void _validateFileTree(Map<String, Uint8List> files) {
    var total = 0;
    final names = <String>{};
    for (final entry in files.entries) {
      final path = validatePath(entry.key).toLowerCase();
      if (!names.add(path)) {
        throw SkillFormatException(
          SkillFormatError.duplicateFile,
          '重复的技能文件：${entry.key}',
          detail: entry.key,
        );
      }
      if (entry.value.length > maxFileBytes ||
          (total += entry.value.length) > maxPackageBytes ||
          files.length > maxFiles) {
        throw const SkillFormatException(
          SkillFormatError.fileLimit,
          '技能包超出文件大小或数量限制。',
        );
      }
    }
    for (final path in names) {
      var parent = p.posix.dirname(path);
      while (parent != '.') {
        if (names.contains(parent)) {
          throw const SkillFormatException(
            SkillFormatError.treeConflict,
            '技能包文件和目录路径冲突。',
          );
        }
        parent = p.posix.dirname(parent);
      }
    }
  }

  /// 使用跨平台保守规则，拒绝 ../、绝对路径、Windows ADS/设备名及大小写别名。
  static String validatePath(String path) {
    if (path.isEmpty ||
        path.contains('\\') ||
        path.startsWith('/') ||
        utf8.encode(path).length > 240) {
      throw const SkillFormatException(
        SkillFormatError.relativePath,
        '无效的技能包相对路径。',
      );
    }
    final parts = path.split('/');
    if (parts.length > 12) {
      throw const SkillFormatException(
        SkillFormatError.pathDepth,
        '技能包目录层级过深。',
      );
    }
    for (final part in parts) {
      if (part.isEmpty ||
          part == '.' ||
          part == '..' ||
          part.endsWith('.') ||
          part.endsWith(' ') ||
          RegExp(r'[\x00-\x1f\x7f<>:"|?*]').hasMatch(part) ||
          RegExp(
            r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\.|$)',
            caseSensitive: false,
          ).hasMatch(part)) {
        throw SkillFormatException(
          SkillFormatError.unsafePath,
          '不安全的技能包路径：$path',
          detail: path,
        );
      }
    }
    return path;
  }

  Future<Skill> install(SkillPackage package, Skill edited) async {
    validateSkill(edited);
    final files = {
      ...package.files,
      'SKILL.md': utf8.encode(edited.toSkillMd()),
    };
    final normalized = files.map(
      (key, bytes) => MapEntry(key, Uint8List.fromList(bytes)),
    );
    _validateFileTree(normalized);
    if (normalized['SKILL.md']!.length > maxInstructionBytes) {
      throw const SkillFormatException(
        SkillFormatError.instructionsTooLarge,
        'SKILL.md 不能超过 256 KiB。',
      );
    }
    final root = await _rootDirectory();
    await root.create(recursive: true);
    // createTemp 原子分配目录，无覆盖旧包或用户源文件的可能。
    final directory = await root.createTemp('pkg_');
    try {
      for (final entry in normalized.entries) {
        final file = File(p.joinAll([directory.path, ...entry.key.split('/')]));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.value, flush: true);
      }
      return edited.copyWith(
        isBuiltin: false,
        packageId: p.basename(directory.path),
        resourcePaths: List.unmodifiable(_resourcePaths(normalized)),
      );
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<Directory> _packageDirectory(String id) async {
    if (!RegExp(r'^pkg_[a-zA-Z0-9]+$').hasMatch(id)) {
      throw const SkillFormatException(
        SkillFormatError.storageId,
        '无效的技能存储标识。',
      );
    }
    final root = await _rootDirectory();
    final directory = Directory(p.join(root.path, id));
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw missingPackageError;
    }
    if (!p.isWithin(
      await root.resolveSymbolicLinks(),
      await directory.resolveSymbolicLinks(),
    )) {
      throw const SkillFormatException(SkillFormatError.pathEscape, '技能包路径越界。');
    }
    return directory;
  }

  Future<File> _resolveResourceFile(Skill skill, String path) async {
    validatePath(path);
    if (skill.packageId == null || !skill.resourcePaths.contains(path)) {
      throw const SkillFormatException(
        SkillFormatError.missingResource,
        '未找到该技能包内的资源。',
      );
    }
    final directory = await _packageDirectory(skill.packageId!);
    var target = directory.path;
    for (final part in path.split('/')) {
      target = p.join(target, part);
      if (await FileSystemEntity.type(target, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const SkillFormatException(
          SkillFormatError.readLink,
          '不能读取技能包内的链接。',
        );
      }
    }
    final file = File(target);
    if (!p.isWithin(
      await directory.resolveSymbolicLinks(),
      await file.resolveSymbolicLinks(),
    )) {
      throw const SkillFormatException(
        SkillFormatError.resourceEscape,
        '技能资源路径越界。',
      );
    }
    return file;
  }

  /// 获取技能包内指定资源文件的文件元信息（不读取正文，供云同步指纹缓存使用）
  Future<FileStat?> statResource(Skill skill, String path) async {
    try {
      final file = await _resolveResourceFile(skill, path);
      final stat = await file.stat();
      return stat.type == FileSystemEntityType.file ? stat : null;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> readResource(Skill skill, String path) async {
    validatePath(path);
    if (path == 'SKILL.md') return utf8.encode(skill.toSkillMd());
    final file = await _resolveResourceFile(skill, path);
    return _readBounded(file, maxFileBytes);
  }

  Future<Uint8List> exportPackage(Skill skill) async {
    final files = <String, Uint8List>{
      'SKILL.md': utf8.encode(skill.toSkillMd()),
    };
    for (final path in skill.resourcePaths) {
      files[path] = await readResource(skill, path);
    }
    _validateFileTree(files);
    // 旧版自由命名技能也能导出；安全目录名只影响容器，不改写技能 ID。
    final folder = skillIdPattern.hasMatch(skill.id) ? skill.id : 'skill';
    return Isolate.run(() {
      final archive = Archive();
      for (final entry in files.entries) {
        archive.addFile(
          ArchiveFile('$folder/${entry.key}', entry.value.length, entry.value),
        );
      }
      return Uint8List.fromList(ZipEncoder().encode(archive)!);
    });
  }

  Future<void> deletePackage(Skill skill) async {
    if (skill.packageId == null) return;
    final directory = await _packageDirectory(skill.packageId!);
    await directory.delete(recursive: true);
  }

  /// 清理不再被任何已保存技能引用的孤儿 `pkg_*` 目录（如安装写盘后配置保存前崩溃遗留）。
  Future<int> pruneOrphanedPackages(
    Set<String> activePackageIds, {
    Duration minAge = const Duration(minutes: 1),
  }) async {
    try {
      final root = await _rootDirectory();
      if (!await root.exists()) return 0;
      final cutoff = DateTime.now().subtract(minAge);
      var removed = 0;
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final id = p.basename(entity.path);
        if (!RegExp(r'^pkg_[a-zA-Z0-9]+$').hasMatch(id)) continue;
        if (activePackageIds.contains(id)) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete(recursive: true);
          removed++;
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'SkillPackageService',
            operation: 'pruneOrphanedPackages.deleteDir',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      return removed;
    } catch (_) {
      return 0;
    }
  }

  static Future<Uint8List> _readBounded(File file, int limit) async {
    if (await file.length() > limit) {
      throw const SkillFormatException(
        SkillFormatError.readSize,
        '文件超过技能包大小限制。',
      );
    }
    final sink = LimitedByteSink(limit);
    try {
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      return sink.bytes.takeBytes();
    } on DecompressionLimitExceededException {
      throw const SkillFormatException(
        SkillFormatError.unpackedSize,
        '解压文件超过大小限制。',
      );
    } finally {
      sink.close();
    }
  }
}

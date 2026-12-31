import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Shared data-layer gateway for native file picking, local file reads/writes,
/// and temporary clipboard PNG staging.
///
/// Centralizes `dart:io`, `file_picker`, and `path_provider` access so UI
/// widgets and views remain decoupled from local filesystem APIs and can be
/// tested by injecting a fake gateway into ViewModels/Controllers.
class LocalFilePickerService {
  LocalFilePickerService._() : _getTemporaryDirectory = getTemporaryDirectory;

  @visibleForTesting
  LocalFilePickerService.forTesting({
    Future<Directory> Function()? getTemporaryDirectoryOverride,
  }) : _getTemporaryDirectory =
           getTemporaryDirectoryOverride ?? getTemporaryDirectory;

  static final LocalFilePickerService instance = LocalFilePickerService._();

  final Future<Directory> Function() _getTemporaryDirectory;

  static FileType _toFileType(PickedFileKind kind) => switch (kind) {
    PickedFileKind.custom => FileType.custom,
    PickedFileKind.image => FileType.image,
    PickedFileKind.any => FileType.any,
  };

  /// Picks a single file, reading its contents only when requested.
  Future<PickedFilePayload?> pickFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  }) async {
    final files = await pickFiles(
      type: type,
      allowedExtensions: allowedExtensions,
      allowMultiple: false,
      loadBytes: loadBytes,
    );
    return files.isEmpty ? null : files.first;
  }

  /// Picks one or more files with optional extension filtering.
  Future<List<PickedFilePayload>> pickFiles({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool allowMultiple = true,
    bool loadBytes = true,
  }) async {
    final fileType = _toFileType(type);
    final extensions = type == PickedFileKind.custom ? allowedExtensions : null;
    final List<PlatformFile> files;
    if (allowMultiple) {
      files = await FilePicker.pickFiles(
        type: fileType,
        allowedExtensions: extensions,
      );
    } else {
      final file = await FilePicker.pickFile(
        type: fileType,
        allowedExtensions: extensions,
      );
      if (file == null) return const [];
      files = [file];
    }

    final payloads = <PickedFilePayload>[];
    for (final file in files) {
      final bytes = loadBytes ? await _readPickedFileBytes(file) : null;
      payloads.add(
        PickedFilePayload(name: file.name, path: file.path, bytes: bytes),
      );
    }
    return payloads;
  }

  Future<Uint8List?> _readPickedFileBytes(PlatformFile file) async {
    try {
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalFilePickerService',
        operation: 'readPickedFileBytes',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Only local directories are usable by dart:io. Android SAF trees go
  /// through MediaStoreService instead.
  Future<String?> pickDirectory({String? dialogTitle}) async {
    final uri = await FilePicker.pickDirectory(dialogTitle: dialogTitle);
    return uri != null && uri.scheme == 'file' ? uri.toFilePath() : null;
  }

  /// The native picker writes the bytes on every platform. Android may
  /// return a content URI instead of a file path.
  Future<String?> saveFileBytes({
    required String fileName,
    required Uint8List bytes,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) async {
    final uri = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
      darwinOptions: DarwinOptions(saveExtensions: allowedExtensions),
      windowsOptions: WindowsOptions(saveExtensions: allowedExtensions),
      linuxOptions: LinuxOptions(saveExtensions: allowedExtensions),
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  }

  /// Reads raw bytes from [path], returning `null` if the file is missing or empty.
  Future<Uint8List?> readFileBytes(String path) async {
    if (path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  }

  /// Reads a UTF-8 string from [path], returning `null` if the file is missing.
  Future<String?> readFileString(String path) async {
    if (path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  /// Checks whether a local file exists at [path].
  Future<bool> fileExists(String path) async {
    if (path.trim().isEmpty) return false;
    return File(path).exists();
  }

  /// Opens a local file with the desktop OS default viewer (Windows / macOS / Linux).
  Future<bool> openLocalFileInSystemApp(String filePath) async {
    if (filePath.trim().isEmpty || Platform.isAndroid || Platform.isIOS) {
      return false;
    }
    final file = File(filePath);
    if (!await file.exists()) return false;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [file.path], runInShell: false);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [file.path], runInShell: false);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [file.path], runInShell: false);
        return true;
      }
      return false;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalFilePickerService',
        operation: 'openLocalFileInSystemApp',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// Stages an uncompressed user chat media attachment (image / GIF / video) into
  /// `<appSupportDir>/chat_input_sources/` so workspace tools (`import_from_chat`)
  /// and media download/playback can access the lossless original file even after
  /// temporary picker caches expire. Keeps the most recent 24 staged files.
  Future<String?> stageChatAttachmentSource({
    String? sourcePath,
    Uint8List? bytes,
    required String fileName,
  }) async {
    try {
      final hasSource = sourcePath != null && sourcePath.trim().isNotEmpty;
      final srcFile = hasSource ? File(sourcePath) : null;
      final srcExists = srcFile != null && await srcFile.exists();
      final hasBytes = bytes != null && bytes.isNotEmpty;
      if (!srcExists && !hasBytes) return null;

      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'chat_input_sources'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final cleanBase = p
          .basename(fileName.trim().isEmpty ? 'attachment.bin' : fileName)
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
      final safeName = cleanBase.isEmpty ? 'attachment.bin' : cleanBase;
      final ts = DateTime.now().microsecondsSinceEpoch;
      final target = File(p.join(dir.path, '${ts}_$safeName'));

      if (srcExists) {
        await srcFile.copy(target.path);
      } else {
        await target.writeAsBytes(bytes!, flush: true);
      }

      await _pruneStagedChatSources(dir, maxKeep: 24);
      return target.path;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalFilePickerService',
        operation: 'stageChatAttachmentSource',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> _pruneStagedChatSources(
    Directory dir, {
    required int maxKeep,
  }) async {
    try {
      final files = <({File file, DateTime modified})>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          files.add((file: entity, modified: stat.modified));
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'LocalFilePickerService',
            operation: 'statChatSourceFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      if (files.length <= maxKeep) return;
      files.sort((a, b) => b.modified.compareTo(a.modified));
      for (final stale in files.skip(maxKeep)) {
        try {
          await stale.file.delete();
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'LocalFilePickerService',
            operation: 'deleteStaleChatSourceFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalFilePickerService',
        operation: 'pruneStagedChatSources',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Stages a temporary PNG file for clipboard copy (raw PNG metadata preservation
  /// or Linux fallback) and prunes older staged clipboard PNGs.
  Future<String> stageClipboardTempPng(
    Uint8List bytes, {
    required bool raw,
  }) async {
    final tempDir = await _getTemporaryDirectory();
    await pruneOldClipboardTempFiles(tempDir);
    final tag = raw ? 'raw' : 'img';
    final tempFile = File(
      p.join(
        tempDir.path,
        'nai_clipboard_${tag}_${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await tempFile.writeAsBytes(bytes);
    return tempFile.path;
  }

  /// Keeps the 2 most recent `nai_clipboard_(raw|img)_*.png` files in [tempDir]
  /// and deletes older ones.
  Future<void> pruneOldClipboardTempFiles(Directory tempDir) async {
    try {
      final files = <({File file, DateTime modified})>[];
      await for (final entity in tempDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if ((!name.startsWith('nai_clipboard_raw_') &&
                !name.startsWith('nai_clipboard_img_')) ||
            !name.endsWith('.png')) {
          continue;
        }
        try {
          final stat = await entity.stat();
          files.add((file: entity, modified: stat.modified));
        } catch (e, st) {
          DiagnosticLogger.logError(
            scope: 'LocalFilePickerService',
            operation: 'statClipboardTempFile',
            error: e,
            stackTrace: st,
          );
        }
      }
      if (files.length <= 2) return;
      files.sort((a, b) => b.modified.compareTo(a.modified));
      for (final stale in files.skip(2)) {
        try {
          await stale.file.delete();
        } catch (e, st) {
          DiagnosticLogger.logError(
            scope: 'LocalFilePickerService',
            operation: 'deleteStaleClipboardTempFile',
            error: e,
            stackTrace: st,
          );
        }
      }
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'LocalFilePickerService',
        operation: 'pruneOldClipboardTempFiles',
        error: e,
        stackTrace: st,
      );
    }
  }
}

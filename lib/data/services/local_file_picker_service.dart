import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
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
  LocalFilePickerService({
    Future<Directory> Function()? getTemporaryDirectoryOverride,
  }) : _getTemporaryDirectory =
           getTemporaryDirectoryOverride ?? getTemporaryDirectory;

  static final LocalFilePickerService instance = LocalFilePickerService();

  final Future<Directory> Function() _getTemporaryDirectory;

  static FileType _toFileType(PickedFileKind kind) => switch (kind) {
    PickedFileKind.custom => FileType.custom,
    PickedFileKind.image => FileType.image,
    PickedFileKind.any => FileType.any,
  };

  /// Picks a single file. When [loadBytes] is true, populates [PickedFilePayload.bytes]
  /// from in-memory picker bytes or falls back to reading [PickedFilePayload.path].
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
    final result = await FilePicker.platform.pickFiles(
      type: _toFileType(type),
      allowedExtensions: type == PickedFileKind.custom
          ? allowedExtensions
          : null,
      allowMultiple: allowMultiple,
      withData: loadBytes,
    );
    if (result == null || result.files.isEmpty) return const [];

    final payloads = <PickedFilePayload>[];
    for (final file in result.files) {
      final bytes = loadBytes
          ? await resolveFileBytes(inMemoryBytes: file.bytes, path: file.path)
          : file.bytes;
      payloads.add(
        PickedFilePayload(name: file.name, path: file.path, bytes: bytes),
      );
    }
    return payloads;
  }

  /// Opens the native directory picker and returns the chosen path, if any.
  Future<String?> pickDirectory({String? dialogTitle}) {
    return FilePicker.platform.getDirectoryPath(dialogTitle: dialogTitle);
  }

  /// Opens the native save-file dialog and persists [bytes].
  ///
  /// On mobile platforms (`isMobile: true`), passes [bytes] directly to
  /// `FilePicker.platform.saveFile` (SAF / iOS document picker).
  /// On desktop platforms (`isMobile: false`), writes [bytes] to the chosen path.
  Future<String?> saveFileBytes({
    required String fileName,
    required Uint8List bytes,
    required bool isMobile,
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      type: _toFileType(type),
      allowedExtensions: type == PickedFileKind.custom
          ? allowedExtensions
          : null,
      bytes: isMobile ? bytes : null,
    );
    if (path == null || path.isEmpty) return null;
    if (!isMobile) {
      await writeFileBytes(path, bytes);
    }
    return path;
  }

  /// Returns [inMemoryBytes] if non-empty; otherwise reads bytes from [path].
  Future<Uint8List?> resolveFileBytes({
    Uint8List? inMemoryBytes,
    String? path,
  }) async {
    if (inMemoryBytes != null && inMemoryBytes.isNotEmpty) {
      return inMemoryBytes;
    }
    if (path == null || path.isEmpty) return null;
    return readFileBytes(path);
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

  /// Writes [bytes] to [path].
  Future<void> writeFileBytes(String path, Uint8List bytes) async {
    await File(path).writeAsBytes(bytes);
  }

  /// Stages a temporary PNG file for clipboard copy (raw PNG metadata preservation
  /// or Linux fallback) and prunes older staged clipboard PNGs.
  Future<String> stageClipboardTempPng(
    Uint8List bytes, {
    required bool raw,
  }) async {
    final tempDir = await _getTemporaryDirectory();
    unawaited(pruneOldClipboardTempFiles(tempDir));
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

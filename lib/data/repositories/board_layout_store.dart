import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/novelai_service.dart'
    show AsyncLock;
import 'package:path/path.dart' as p;

/// 自由大画布布局与外部参考图持久化存储服务：
/// 负责 `canvas_board.json` 原子读写、节点图片还原、`board_refs/` 参考图落盘与孤立文件清理。
class BoardLayoutStore {
  const BoardLayoutStore._();

  static const String kBoardLayoutFileName = 'canvas_board.json';
  static const String kBoardRefsDirName = 'board_refs';
  static final AsyncLock _writeLock = AsyncLock();
  static String? _lastPrunedRefsSignature;

  /// 将大画布布局 (节点位置尺寸/便利贴/连线/视口) 写入 canvas_board.json。
  /// [enabled] 为 false 时删除布局文件与 board_refs 目录 (关闭持久化时调用)。
  static Future<void> saveBoardLayout(
    CanvasBoardData data, {
    required String saveDir,
    bool enabled = true,
  }) => _writeLock.runExclusive(() async {
    if (saveDir.isEmpty) return;
    final layoutFile = File(p.join(saveDir, kBoardLayoutFileName));
    if (!enabled) {
      _lastPrunedRefsSignature = null;
      await deleteIfExists(layoutFile);
      await deleteIfExists(Directory(p.join(saveDir, kBoardRefsDirName)));
      return;
    }

    try {
      final jsonMap = data.toJson();
      final encoded = await Isolate.run(() => jsonEncode(jsonMap));
      await atomicWriteString(layoutFile, encoded);
      // 仅当参考图节点集合相对上次发生变化时才扫描 board_refs/，视口平移缩放跳过目录枚举
      final sig = _refsSignature(data, saveDir);
      if (sig != _lastPrunedRefsSignature) {
        _lastPrunedRefsSignature = sig;
        await _pruneBoardRefs(data, saveDir);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'BoardLayoutStore',
        operation: 'saveBoardLayout',
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  static String _refsSignature(CanvasBoardData data, String saveDir) {
    final paths = <String>[
      for (final node in data.imageNodes)
        if (node.image.localFilePath != null &&
            node.image.localFilePath!.isNotEmpty)
          node.image.localFilePath!,
    ]..sort();
    return '$saveDir|${paths.join(',')}';
  }

  /// 从 canvas_board.json 恢复大画布布局。
  /// 图片节点优先按 imageId 从历史记录解析；不在历史里的参考图按路径与元信息重建。
  static Future<CanvasBoardData?> loadBoardLayout({
    required String saveDir,
    required List<NaiGeneratedImage> history,
  }) async {
    if (saveDir.isEmpty) return null;
    final layoutFile = File(p.join(saveDir, kBoardLayoutFileName));
    if (!layoutFile.existsSync()) return null;

    try {
      final decoded = jsonDecode(await layoutFile.readAsString());
      if (decoded is! Map<String, dynamic>) return null;

      final rawImages = decoded['imageNodes'];
      if (rawImages is! List) return null;
      final imageMap = {for (final img in history) img.id: img};

      final imageNodes = <CanvasImageNode>[];
      for (final raw in rawImages) {
        if (raw is! Map<String, dynamic>) continue;
        final imgId = raw['imageId'] as String? ?? raw['id'] as String?;
        final image = imageMap[imgId] ?? await _rebuildBoardImageFromFile(raw);
        if (image == null) continue;
        try {
          imageNodes.add(CanvasImageNode.fromJson(raw, image: image));
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'BoardLayoutStore',
            operation: 'parseCanvasImageNode',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }

      final rawNotes = decoded['noteNodes'];
      final noteNodes = rawNotes is List
          ? rawNotes
                .whereType<Map<String, dynamic>>()
                .map(CanvasNoteNode.fromJson)
                .toList()
          : <CanvasNoteNode>[];

      final rawLinks = decoded['imageLinks'];
      final imageLinks = rawLinks is List
          ? rawLinks
                .whereType<Map<String, dynamic>>()
                .map(CanvasImageLink.fromJson)
                .where(
                  (l) =>
                      l.sourceImageId.isNotEmpty &&
                      l.targetImageId.isNotEmpty &&
                      l.targetAnnotationId.isNotEmpty,
                )
                .toList()
          : <CanvasImageLink>[];

      return CanvasBoardData(
        imageNodes: imageNodes,
        noteNodes: noteNodes,
        imageLinks: imageLinks,
        viewScale: readJsonDouble(decoded, 'viewScale', 1.0),
        viewTx: readJsonDouble(decoded, 'viewTx'),
        viewTy: readJsonDouble(decoded, 'viewTy'),
      );
    } catch (_) {
      return null;
    }
  }

  /// 异步将参考图字节原子写入 board_refs 子目录 (不阻塞主 Isolate)
  static Future<String?> writeBoardReferenceImageAsync(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) async {
    if (saveDir.isEmpty || bytes.isEmpty) return null;
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    final safeId = imageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final normalizedExt = ext.startsWith('.') ? ext : '.$ext';
    final filePath = p.join(refsDir.path, '$safeId$normalizedExt');
    try {
      await AtomicFileWriter.writeBytes(File(filePath), bytes);
      _lastPrunedRefsSignature = null;
      return filePath;
    } catch (_) {
      return null;
    }
  }

  /// 把参考图字节写入 board_refs 子目录 (同步兼容入口)
  static String? writeBoardReferenceImage(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) {
    if (saveDir.isEmpty || bytes.isEmpty) return null;
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    final safeId = imageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final normalizedExt = ext.startsWith('.') ? ext : '.$ext';
    final filePath = p.join(refsDir.path, '$safeId$normalizedExt');
    try {
      AtomicFileWriter.writeBytesSync(File(filePath), bytes);
      _lastPrunedRefsSignature = null;
      return filePath;
    } catch (_) {
      return null;
    }
  }

  /// 原子写入文本文件 (唯一临时后缀 + flush + 原子重命名覆盖)
  static Future<void> atomicWriteString(File file, String content) =>
      AtomicFileWriter.writeString(file, content);

  static Future<void> deleteIfExists(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) {
        await entity.delete(recursive: true);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'BoardLayoutStore',
        operation: 'deleteIfExists',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<NaiGeneratedImage?> _rebuildBoardImageFromFile(
    Map<String, dynamic> raw,
  ) async {
    final filePath =
        raw['imageOriginalFilePath'] as String? ??
        raw['imageFilePath'] as String?;
    if (filePath == null || filePath.isEmpty) return null;
    final file = File(filePath);
    if (!file.existsSync()) return null;

    try {
      final meta = switch (raw['imageMeta']) {
        final Map<Object?, Object?> rawMeta => Map<String, dynamic>.from(
          rawMeta,
        ),
        _ => const <String, dynamic>{},
      };
      final createdAtStr = meta['createdAt'] as String?;
      final imgId = raw['imageId'] as String? ?? raw['id'] as String? ?? '';
      return NaiGeneratedImage(
        id: imgId.isNotEmpty
            ? imgId
            : 'ref-${DateTime.now().millisecondsSinceEpoch}',
        bytes: Uint8List(0),
        localFilePath: raw['imageFilePath'] as String?,
        originalFilePath: raw['imageOriginalFilePath'] as String?,
        params: NaiGenerationParams(
          prompt: meta['prompt'] as String? ?? '参考图',
          width: readJsonInt(meta, 'width', 1024),
          height: readJsonInt(meta, 'height', 1024),
        ),
        createdAt: createdAtStr != null
            ? (DateTime.tryParse(createdAtStr) ?? DateTime.now())
            : DateTime.now(),
        seed: readJsonInt(meta, 'seed', -1),
        isOpusFree: false,
        isImportedReference: meta['isImportedReference'] as bool? ?? true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> _pruneBoardRefs(
    CanvasBoardData data,
    String saveDir,
  ) async {
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    if (!refsDir.existsSync()) return;
    final referenced = <String>{};
    for (final node in data.imageNodes) {
      final path = node.image.localFilePath;
      if (path != null &&
          path.isNotEmpty &&
          p.equals(p.dirname(path), refsDir.path)) {
        referenced.add(p.normalize(path));
      }
    }
    try {
      await for (final entity in refsDir.list()) {
        if (entity is! File) continue;
        if (!referenced.contains(p.normalize(entity.path))) {
          await deleteIfExists(entity);
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'BoardLayoutStore',
        operation: 'pruneBoardRefs',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

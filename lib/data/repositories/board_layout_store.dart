import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../models/novelai_models.dart';

/// 自由大画布布局与外部参考图持久化存储服务：
/// 负责 `canvas_board.json` 原子读写、节点图片还原、`board_refs/` 参考图落盘与孤立文件清理。
class BoardLayoutStore {
  const BoardLayoutStore._();

  static const String kBoardLayoutFileName = 'canvas_board.json';
  static const String kBoardRefsDirName = 'board_refs';

  /// 将大画布布局 (节点位置尺寸/便利贴/连线/视口) 写入 canvas_board.json。
  /// [enabled] 为 false 时删除布局文件与 board_refs 目录 (关闭持久化时调用)。
  static Future<void> saveBoardLayout(
    CanvasBoardData data, {
    required String saveDir,
    bool enabled = true,
  }) async {
    if (saveDir.isEmpty) return;
    final layoutFile = File(p.join(saveDir, kBoardLayoutFileName));
    if (!enabled) {
      await deleteIfExists(layoutFile);
      await deleteIfExists(Directory(p.join(saveDir, kBoardRefsDirName)));
      return;
    }

    try {
      await atomicWriteString(layoutFile, jsonEncode(data.toJson()));
      await _pruneBoardRefs(data, saveDir);
    } catch (_) {}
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
        } catch (_) {}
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
        viewScale: (decoded['viewScale'] as num?)?.toDouble() ?? 1.0,
        viewTx: (decoded['viewTx'] as num?)?.toDouble() ?? 0.0,
        viewTy: (decoded['viewTy'] as num?)?.toDouble() ?? 0.0,
      );
    } catch (_) {
      return null;
    }
  }

  /// 把参考图字节写入 board_refs 子目录 (纯画布卡片，不进生图历史)
  static String? writeBoardReferenceImage(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) {
    if (saveDir.isEmpty || bytes.isEmpty) return null;
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    if (!refsDir.existsSync()) {
      refsDir.createSync(recursive: true);
    }
    final safeId = imageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final normalizedExt = ext.startsWith('.') ? ext : '.$ext';
    final filePath = p.join(refsDir.path, '$safeId$normalizedExt');
    try {
      File(filePath).writeAsBytesSync(bytes);
      return filePath;
    } catch (_) {
      return null;
    }
  }

  /// 原子写入文本文件 (先写同目录 `.tmp` 并 flush，再原子重命名覆盖目标)
  static Future<void> atomicWriteString(File file, String content) async {
    final parent = file.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }
    final tmpFile = File('${file.path}.tmp');
    await tmpFile.writeAsString(content, flush: true);
    await tmpFile.rename(file.path);
  }

  static Future<void> deleteIfExists(FileSystemEntity entity) async {
    try {
      if (entity.existsSync()) {
        await entity.delete(recursive: true);
      }
    } catch (_) {}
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
      final meta = (raw['imageMeta'] as Map?)?.cast<String, dynamic>() ?? {};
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
          width: (meta['width'] as num?)?.toInt() ?? 1024,
          height: (meta['height'] as num?)?.toInt() ?? 1024,
        ),
        createdAt: createdAtStr != null
            ? (DateTime.tryParse(createdAtStr) ?? DateTime.now())
            : DateTime.now(),
        seed: (meta['seed'] as num?)?.toInt() ?? -1,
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
    } catch (_) {}
  }
}

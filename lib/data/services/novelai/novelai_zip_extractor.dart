import 'dart:typed_data';

import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_exception.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';

const int _maxNovelAiZipEntries = 32;
const int _maxNovelAiZipEntryBytes = 64 * 1024 * 1024;
const int _maxNovelAiZipTotalBytes = 128 * 1024 * 1024;

bool isNovelAiZipBytes(List<int> bytes) {
  return bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;
}

List<Uint8List> extractImagesFromNovelAiZipBytes(
  Uint8List zipBytes, {
  int maxEntries = _maxNovelAiZipEntries,
  int maxEntryBytes = _maxNovelAiZipEntryBytes,
  int maxTotalBytes = _maxNovelAiZipTotalBytes,
}) {
  final entries = BoundedDecompression.extractZipEntries(
    zipBytes,
    maxEntries: maxEntries,
    maxEntryBytes: maxEntryBytes,
    maxTotalBytes: maxTotalBytes,
  );
  final images = <Uint8List>[];

  for (final entry in entries) {
    if (entry.name.toLowerCase().endsWith('.png')) {
      images.add(entry.bytes);
    }
  }

  if (images.isEmpty && entries.isNotEmpty) {
    images.add(entries.first.bytes);
  }

  if (images.isEmpty) {
    throw const NovelAiException('压缩包内未找到有效图像文件。');
  }

  return images;
}

Future<List<Uint8List>> extractImagesFromNovelAiZipIsolated(
  Uint8List zipBytes,
) async {
  try {
    return await runIsolated(
      _extractImagesFromZipIsolate,
      IsolateBytes(zipBytes),
    );
  } catch (e) {
    throw NovelAiException('解析图片数据流失败: $e');
  }
}

List<Uint8List> _extractImagesFromZipIsolate(IsolateBytes packed) {
  return extractImagesFromNovelAiZipBytes(packed.materialize());
}

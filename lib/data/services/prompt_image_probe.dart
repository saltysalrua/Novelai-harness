import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';

import 'package:novelai_harness/data/services/image_binary_helpers.dart';

/// 轻量级图片宽高比探测器：只读取文件头字节解析真实分辨率，
/// 不解码完整像素，供词库瀑布流以零留白、零裁切方式展示完整图片。
abstract final class PromptImageProbe {
  static const int _maxCacheEntries = 2000;
  static final Map<String, double> _aspectCache = {};
  static final Set<String> _missingOrInvalid = {};
  static final Map<String, Future<double?>> _inFlight = {};

  static void _putAspect(String key, double ratio) {
    _aspectCache.remove(key);
    if (_aspectCache.length >= _maxCacheEntries) {
      _aspectCache.remove(_aspectCache.keys.first);
    }
    _aspectCache[key] = ratio;
  }

  static void _markMissing(String key) {
    _missingOrInvalid.remove(key);
    if (_missingOrInvalid.length >= _maxCacheEntries) {
      _missingOrInvalid.remove(_missingOrInvalid.first);
    }
    _missingOrInvalid.add(key);
  }

  /// 同步读取内存缓存的宽高比 (无磁盘 I/O；未命中返回 null)
  static double? getCachedAspectRatio(String? path) {
    final key = path?.trim();
    if (key == null || key.isEmpty) return null;
    return _aspectCache[key];
  }

  /// 是否已确认该路径不存在或无效 (仅作为异步探测后的快速提示)
  static bool isKnownMissing(String? path) {
    final key = path?.trim();
    if (key == null || key.isEmpty) return true;
    return _missingOrInvalid.contains(key);
  }

  /// 记录已知宽高比 (例如保存新预览图时直接写入，免去后续探测)
  static void recordBytes(String path, Uint8List bytes) {
    final key = path.trim();
    if (key.isEmpty) return;
    final ratio = probeBytes(bytes);
    if (ratio != null && ratio > 0) {
      _missingOrInvalid.remove(key);
      _putAspect(key, ratio);
    }
  }

  /// 清除指定路径缓存
  static void invalidate(String? path) {
    final key = path?.trim();
    if (key == null || key.isEmpty) return;
    _aspectCache.remove(key);
    _missingOrInvalid.remove(key);
  }

  /// 批量异步预热路径宽高比 (分批限流，避免启动时打开过多文件句柄争抢首图 I/O)
  static Future<void> warmUpPaths(
    Iterable<String?> paths, {
    int maxConcurrency = 6,
  }) async {
    final keys = <String>[];
    for (final path in paths) {
      final key = path?.trim();
      if (key == null ||
          key.isEmpty ||
          _aspectCache.containsKey(key) ||
          _missingOrInvalid.contains(key)) {
        continue;
      }
      keys.add(key);
    }
    if (keys.isEmpty) return;
    final batchSize = maxConcurrency < 1 ? 1 : maxConcurrency;
    for (var i = 0; i < keys.length; i += batchSize) {
      final end = (i + batchSize < keys.length) ? i + batchSize : keys.length;
      await Future.wait(keys.sublist(i, end).map(probeFile));
    }
  }

  /// 异步读取文件头并缓存真实宽高比 (PNG / JPEG / WebP)
  static Future<double?> probeFile(String? path) {
    final key = path?.trim();
    if (key == null || key.isEmpty) return Future.value(null);
    final cached = _aspectCache[key];
    if (cached != null) return Future.value(cached);
    if (_missingOrInvalid.contains(key)) return Future.value(null);

    return _inFlight.putIfAbsent(key, () async {
      try {
        final file = File(key);
        if (!await file.exists()) {
          _markMissing(key);
          return null;
        }
        final raf = await file.open();
        try {
          // 绝大多数 PNG/WebP 仅需 32 字节；JPEG EXIF 后 SOF 通常在 64KB 内
          final head = await raf.read(32);
          var ratio = probeBytes(head);
          if (ratio == null &&
              head.length >= 2 &&
              head[0] == 0xFF &&
              head[1] == 0xD8) {
            await raf.setPosition(0);
            final larger = await raf.read(65536);
            ratio = probeBytes(larger);
          }
          if (ratio != null && ratio > 0) {
            _putAspect(key, ratio);
            return ratio;
          }
          return null;
        } finally {
          await raf.close();
        }
      } catch (_) {
        return null;
      } finally {
        unawaited(_inFlight.remove(key));
      }
    });
  }

  /// 从字节头解析真实宽高 (PNG / GIF / WebP / JPEG)
  static (int, int)? probeDimensions(Uint8List bytes) {
    final size = parseImageHeaderDimensions(bytes);
    if (size == null) return null;
    return (size.width, size.height);
  }

  /// 从字节头解析宽高比 (PNG / GIF / WebP / JPEG)
  static double? probeBytes(Uint8List bytes) {
    final size = probeDimensions(bytes);
    if (size == null) return null;
    return size.$1 / size.$2;
  }
}

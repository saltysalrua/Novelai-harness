import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';

// 保留迁移前的根 isolate 引擎解码往返路径作为对照。
Uint8List _legacyClearAlpha(IsolateBytes bytes) {
  final rgba = bytes.materialize();
  ImageMetadataService.clearAlphaLsbInPlace(rgba);
  return rgba;
}

Future<Uint8List> _legacyStrip(Uint8List bytes) async {
  final image = (await decodeToRawRgba(bytes))!;
  final rgba = await runIsolated(_legacyClearAlpha, IsolateBytes(image.rgba));
  return encodeRawRgbaToPng(rgba, image.width, image.height);
}

// 定时器仅近似衡量根 isolate 响应间隔，不代表真实渲染帧耗时。
Future<String> _measure(Future<Uint8List> Function() action) async {
  final clock = Stopwatch()..start();
  var last = 0;
  var longest = 0;
  void sample() {
    final now = clock.elapsedMicroseconds;
    if (now - last > longest) longest = now - last;
    last = now;
  }

  final timer = Timer.periodic(
    const Duration(milliseconds: 4),
    (_) => sample(),
  );
  try {
    final bytes = await action();
    sample();
    return '${clock.elapsedMilliseconds}ms, maxGap=${(longest / 1000).toStringAsFixed(1)}ms, ${bytes.length} bytes';
  } finally {
    timer.cancel();
  }
}

Uint8List _legacyThumb(IsolateBytes bytes) {
  final image = img.decodeImage(bytes.materialize())!;
  final aspect = image.width / image.height;
  return Uint8List.fromList(
    img.encodePng(
      img.copyResize(
        image,
        width: aspect >= 1 ? 240 : (240 * aspect).round(),
        height: aspect >= 1 ? (240 / aspect).round() : 240,
        interpolation: img.Interpolation.average,
      ),
    ),
  );
}

Future<Uint8List> _fixture(int w, int h) async {
  final rgba = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      rgba[i] = x & 255;
      rgba[i + 1] = y & 255;
      rgba[i + 2] = (x ^ y) & 255;
      rgba[i + 3] = x < 16 ? 254 | (y & 1) : 255;
    }
  }
  return encodeRawRgbaToPng(rgba, w, h);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('同进程合成图基准（非 Release；不作为性能门禁）', () async {
    for (final size in [(832, 1216), (3328, 4864)]) {
      final bytes = await _fixture(size.$1, size.$2);
      final old = await _measure(() => _legacyStrip(bytes));
      final current = await _measure(
        () => ImageMetadataService.stripPngMetadataAsync(bytes),
      );
      stdout.writeln(
        'STRIP ${size.$1}x${size.$2}: engine=[$old] isolate=[$current]',
      );
    }
    final dir = await Directory.systemTemp.createTemp('nai_thumb_bench_');
    try {
      final bytes = await _fixture(832, 1216);
      final sources = <File>[];
      for (var i = 0; i < 20; i++) {
        final file = File('${dir.path}/$i.png');
        await file.writeAsBytes(bytes);
        sources.add(file);
      }
      final old = Stopwatch()..start();
      for (final file in sources) {
        await runIsolated(_legacyThumb, IsolateBytes(await file.readAsBytes()));
      }
      old.stop();
      final cold = Stopwatch()..start();
      for (final file in sources) {
        await ImageThumbnailService.load(
          sourcePath: file.path,
          cacheDirectory: '${dir.path}/thumbs',
        );
      }
      cold.stop();
      final warm = Stopwatch()..start();
      for (final file in sources) {
        await ImageThumbnailService.load(
          sourcePath: file.path,
          cacheDirectory: '${dir.path}/thumbs',
        );
      }
      warm.stop();
      stdout.writeln(
        'THUMBS 20 images: old=${old.elapsedMilliseconds}ms cold=${cold.elapsedMilliseconds}ms warm=${warm.elapsedMilliseconds}ms',
      );
    } finally {
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

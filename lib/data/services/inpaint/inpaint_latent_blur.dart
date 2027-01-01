import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_mask_rasterizer.dart';

/// 潜空间网格尺寸 (8px 对应一个 latent 单元，请求尺寸为 64 倍数必然整除)
const int kInpaintLatentGridSize = 8;

/// 回贴合成蒙版的潜空间膨胀迭代数 (官方 4 格，覆盖服务端量化后的重绘区)
const int kInpaintLatentDilationIterations = 4;

/// 合成蒙版羽化模糊半径与迭代 (官方 stack blur 20px × 2)
const int kInpaintCompositeBlurRadius = 20;
const int kInpaintCompositeBlurIterations = 2;

/// 把请求尺寸蒙版降采样为潜空间二值网格 (格中心采样 + 亮度阈值，
/// 与官方 canvas nearest 采样 + alpha>155 阈值同效)
List<Uint8List> latentGridOf(RawRgbaImage mask, int gridSize) {
  final lw = math.max(1, mask.width ~/ gridSize);
  final lh = math.max(1, mask.height ~/ gridSize);
  final grid = List.generate(lh, (_) => Uint8List(lw), growable: false);
  final half = gridSize ~/ 2;
  for (var ly = 0; ly < lh; ly++) {
    for (var lx = 0; lx < lw; lx++) {
      final px = (lx * gridSize + half).clamp(0, mask.width - 1);
      final py = (ly * gridSize + half).clamp(0, mask.height - 1);
      grid[ly][lx] = mask.rgba[mask.offsetOf(px, py)] > 127 ? 1 : 0;
    }
  }
  return grid;
}

/// 潜空间网格四邻域膨胀
List<Uint8List> dilateLatentGrid(List<Uint8List> grid, int iterations) {
  if (iterations <= 0) return grid;
  var cur = grid;
  final lh = cur.length;
  for (var it = 0; it < iterations; it++) {
    final lw = cur[0].length;
    final next = List.generate(
      lh,
      (y) => Uint8List.fromList(cur[y]),
      growable: false,
    );
    for (var y = 0; y < lh; y++) {
      for (var x = 0; x < lw; x++) {
        if (cur[y][x] == 1) continue;
        final up = y > 0 && cur[y - 1][x] == 1;
        final down = y + 1 < lh && cur[y + 1][x] == 1;
        final left = x > 0 && cur[y][x - 1] == 1;
        final right = x + 1 < lw && cur[y][x + 1] == 1;
        if (up || down || left || right) next[y][x] = 1;
      }
    }
    cur = next;
  }
  return cur;
}

/// 由潜空间网格构建请求尺寸二值蒙版 (整格涂白，量化后发给 API)
RawRgbaImage gridToRequestMask(
  List<Uint8List> grid,
  int gridSize,
  int width,
  int height,
) {
  final buf = newBlackMaskBuffer(width, height);
  for (var y = 0; y < grid.length; y++) {
    final row = grid[y];
    for (var x = 0; x < row.length; x++) {
      if (row[x] == 0) continue;
      fillRectWhite(
        buf,
        width,
        x * gridSize,
        y * gridSize,
        math.min(gridSize, width - x * gridSize),
        math.min(gridSize, height - y * gridSize),
      );
    }
  }
  return RawRgbaImage(rgba: buf, width: width, height: height);
}

/// 由膨胀后的潜空间网格构建客户端回贴合成蒙版：整格涂白 → 盒式模糊
/// 羽化 → alpha 匹配亮度 (Aaalice _officialWorkerBlur + _alphaMatchRed)
RawRgbaImage compositeMaskFromGrid(
  List<Uint8List> grid,
  int gridSize,
  int width,
  int height,
) {
  final mask = gridToRequestMask(grid, gridSize, width, height);
  if (kInpaintCompositeBlurRadius > 0 && kInpaintCompositeBlurIterations > 0) {
    boxBlurRgba(
      mask.rgba,
      width,
      height,
      radius: kInpaintCompositeBlurRadius,
      iterations: kInpaintCompositeBlurIterations,
    );
  }
  // alpha 匹配亮度：蒙版亮度即回贴混合强度
  for (var i = 0; i < mask.rgba.length; i += 4) {
    mask.rgba[i + 3] = mask.rgba[i];
  }
  return mask;
}

/// 把请求尺寸蒙版量化到潜空间网格后重建 (发给官方 API 的最终蒙版)
RawRgbaImage quantizeInpaintMaskToLatentGrid(
  RawRgbaImage requestMask, {
  int gridSize = kInpaintLatentGridSize,
}) {
  if (gridSize <= 1) return requestMask;
  final grid = latentGridOf(requestMask, gridSize);
  return gridToRequestMask(
    grid,
    gridSize,
    requestMask.width,
    requestMask.height,
  );
}

/// 盒式模糊 (可分离 + 滑窗，O(1)/像素)，作用于 RGB 通道，alpha 恒写 255
void boxBlurRgba(
  Uint8List buf,
  int width,
  int height, {
  required int radius,
  required int iterations,
}) {
  if (width <= 1 || height <= 1 || radius < 1) return;
  final tmp = Uint8List(width * height * 4);
  for (var it = 0; it < iterations; it++) {
    _boxBlurHorizontalPass(buf, tmp, width, height, radius);
    _boxBlurVerticalPass(tmp, buf, width, height, radius);
  }
}

void _boxBlurHorizontalPass(
  Uint8List src,
  Uint8List dst,
  int width,
  int height,
  int radius,
) {
  for (var y = 0; y < height; y++) {
    var sumR = 0, sumG = 0, sumB = 0;
    final initCount = math.min(radius + 1, width);
    for (var k = 0; k < initCount; k++) {
      final i = (y * width + k) * 4;
      sumR += src[i];
      sumG += src[i + 1];
      sumB += src[i + 2];
    }
    var count = initCount;
    for (var x = 0; x < width; x++) {
      final d = (y * width + x) * 4;
      dst[d] = (sumR ~/ count).clamp(0, 255);
      dst[d + 1] = (sumG ~/ count).clamp(0, 255);
      dst[d + 2] = (sumB ~/ count).clamp(0, 255);
      dst[d + 3] = 255;
      final addX = x + radius + 1;
      if (addX < width) {
        final a = (y * width + addX) * 4;
        sumR += src[a];
        sumG += src[a + 1];
        sumB += src[a + 2];
        count++;
      }
      final removeX = x - radius;
      if (removeX >= 0) {
        final r = (y * width + removeX) * 4;
        sumR -= src[r];
        sumG -= src[r + 1];
        sumB -= src[r + 2];
        count--;
      }
    }
  }
}

void _boxBlurVerticalPass(
  Uint8List src,
  Uint8List dst,
  int width,
  int height,
  int radius,
) {
  for (var x = 0; x < width; x++) {
    var sumR = 0, sumG = 0, sumB = 0;
    final initCount = math.min(radius + 1, height);
    for (var k = 0; k < initCount; k++) {
      final i = (k * width + x) * 4;
      sumR += src[i];
      sumG += src[i + 1];
      sumB += src[i + 2];
    }
    var count = initCount;
    for (var y = 0; y < height; y++) {
      final d = (y * width + x) * 4;
      dst[d] = (sumR ~/ count).clamp(0, 255);
      dst[d + 1] = (sumG ~/ count).clamp(0, 255);
      dst[d + 2] = (sumB ~/ count).clamp(0, 255);
      dst[d + 3] = 255;
      final addY = y + radius + 1;
      if (addY < height) {
        final a = (addY * width + x) * 4;
        sumR += src[a];
        sumG += src[a + 1];
        sumB += src[a + 2];
        count++;
      }
      final removeY = y - radius;
      if (removeY >= 0) {
        final r = (removeY * width + x) * 4;
        sumR -= src[r];
        sumG -= src[r + 1];
        sumB -= src[r + 2];
        count--;
      }
    }
  }
}

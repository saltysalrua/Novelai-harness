import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/data/models/anlas_pricing.dart';
import 'package:novelai_harness/data/models/json_read_helpers.dart';

/// 收藏或近期使用的分辨率记录条目 (64 像素对齐，范围 64..2048)。
@immutable
class ResolutionEntry {
  /// 收藏分辨率上限
  static const int maxFavorites = 24;

  /// 近期使用分辨率 LRU 上限
  static const int maxRecents = 12;

  final int width;
  final int height;
  final String label;
  final bool isFavorite;
  final int useCount;
  final int lastUsedAtMs;

  const ResolutionEntry({
    required this.width,
    required this.height,
    this.label = '',
    this.isFavorite = false,
    this.useCount = 1,
    this.lastUsedAtMs = 0,
  });

  /// 唯一尺寸键，例如 `832x1216`
  String get key => '${width}x$height';

  /// 总像素量（百万像素 MP）
  double get megapixels => (width * height) / 1000000.0;

  /// 是否在 Opus 免费像素上限内
  bool get isOpusFree => width * height <= AnlasPricing.opusFreeMaxPixels;

  ResolutionEntry copyWith({
    int? width,
    int? height,
    String? label,
    bool? isFavorite,
    int? useCount,
    int? lastUsedAtMs,
  }) => ResolutionEntry(
    width: width ?? this.width,
    height: height ?? this.height,
    label: label ?? this.label,
    isFavorite: isFavorite ?? this.isFavorite,
    useCount: useCount ?? this.useCount,
    lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
  );

  Map<String, dynamic> toJson() => {
    'width': width,
    'height': height,
    if (label.isNotEmpty) 'label': label,
    if (isFavorite) 'isFavorite': true,
    'useCount': useCount,
    'lastUsedAtMs': lastUsedAtMs,
  };

  static ResolutionEntry? fromJson(Map<String, dynamic> json) {
    final rawW = readJsonNullableInt(json, 'width');
    final rawH = readJsonNullableInt(json, 'height');
    if (rawW == null || rawH == null || rawW <= 0 || rawH <= 0) return null;
    final w = ResolutionMath.snapTo64(rawW);
    final h = ResolutionMath.snapTo64(rawH);
    final rawLabel = (json['label'] as String?)?.trim() ?? '';
    final isFav = json['isFavorite'] == true;
    final count = readJsonInt(json, 'useCount', 1).clamp(1, 1000000);
    final ts = readJsonInt(json, 'lastUsedAtMs').clamp(0, 9999999999999);
    return ResolutionEntry(
      width: w,
      height: h,
      label: rawLabel,
      isFavorite: isFav,
      useCount: count,
      lastUsedAtMs: ts,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolutionEntry &&
          other.width == width &&
          other.height == height &&
          other.label == label &&
          other.isFavorite == isFavorite &&
          other.useCount == useCount &&
          other.lastUsedAtMs == lastUsedAtMs;

  @override
  int get hashCode =>
      Object.hash(width, height, label, isFavorite, useCount, lastUsedAtMs);
}

/// 标准宽高比条目
typedef AspectRatioPreset = ({String label, int w, int h});

/// 分辨率比例与总像素量纯数学求解器。
abstract final class ResolutionMath {
  /// 合法步长 (64 像素倍数)
  static const int step = 64;

  /// 单边最小尺寸
  static const int minDimension = 64;

  /// 单边最大尺寸
  static const int maxDimension = 2048;

  /// Opus 免费像素上限 (1024x1024 = 1,048,576 px)
  static const int opusFreeMaxPixels = AnlasPricing.opusFreeMaxPixels;

  /// UI 常用比例胶囊列表
  static const List<AspectRatioPreset> uiAspectPresets = [
    (label: '1:1', w: 1, h: 1),
    (label: '2:3', w: 2, h: 3),
    (label: '3:4', w: 3, h: 4),
    (label: '9:16', w: 9, h: 16),
    (label: '3:2', w: 3, h: 2),
    (label: '4:3', w: 4, h: 3),
    (label: '16:9', w: 16, h: 9),
    (label: '21:9', w: 21, h: 9),
  ];

  /// 反向解析标准比参考表
  static const List<AspectRatioPreset> _knownAspectRatios = [
    (label: '1:1', w: 1, h: 1),
    (label: '2:3', w: 2, h: 3),
    (label: '3:2', w: 3, h: 2),
    (label: '3:4', w: 3, h: 4),
    (label: '4:3', w: 4, h: 3),
    (label: '4:5', w: 4, h: 5),
    (label: '5:4', w: 5, h: 4),
    (label: '9:16', w: 9, h: 16),
    (label: '16:9', w: 16, h: 9),
    (label: '13:19', w: 13, h: 19),
    (label: '19:13', w: 19, h: 13),
    (label: '9:21', w: 9, h: 21),
    (label: '21:9', w: 21, h: 9),
  ];

  /// 快捷总像素量档位 (MP)
  static const List<double> quickMegapixelPresets = [0.5, 1.0, 1.5, 2.0, 3.1];

  /// 将任意数值对齐到最近的 64 倍数并钳制在 `[64, 2048]`
  static int snapTo64(num value) {
    final snapped = (value / step).round() * step;
    return snapped.clamp(minDimension, maxDimension);
  }

  /// 解析比例字符串（支持 `"16:9"`, `"16：9"`, `"3/4"`, `"2x3"`, `"1.5"` 等）为正数 `width / height`
  static double? parseAspectRatio(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final separatorMatch = RegExp(
      r'^([0-9]+(?:\.[0-9]+)?)\s*[:：/xX×]\s*([0-9]+(?:\.[0-9]+)?)$',
    ).firstMatch(trimmed);
    if (separatorMatch != null) {
      final w = double.tryParse(separatorMatch.group(1)!);
      final h = double.tryParse(separatorMatch.group(2)!);
      if (w != null && h != null && w > 0 && h > 0) {
        return w / h;
      }
      return null;
    }
    final scalar = double.tryParse(trimmed);
    if (scalar != null && scalar.isFinite && scalar > 0) {
      return scalar;
    }
    return null;
  }

  /// 按目标比例与总像素量（单位 MP）求解最优的 64 对齐分辨率。
  ///
  /// - 宽高恒为 64 的倍数且在 `[64, 2048]` 范围内；
  /// - [clampToOpusFree] 为 `true` 时，保证 `width * height <= 1,048,576`，
  ///   并在合法格点中优先最小化比例相对误差。
  static ({int width, int height}) solve({
    required double aspectRatio,
    required double targetMegapixels,
    bool clampToOpusFree = false,
  }) {
    final ratio = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio.clamp(1.0 / 32.0, 32.0).toDouble()
        : 1.0;
    final rawPixels = (targetMegapixels.isFinite && targetMegapixels > 0)
        ? targetMegapixels * 1000000.0
        : opusFreeMaxPixels.toDouble();
    final maxPixels = clampToOpusFree
        ? opusFreeMaxPixels.toDouble()
        : (maxDimension * maxDimension).toDouble();
    final targetPixels = rawPixels.clamp(
      (minDimension * minDimension).toDouble(),
      maxPixels,
    );

    var w0 = math.sqrt(targetPixels * ratio);
    var h0 = math.sqrt(targetPixels / ratio);
    if (w0 > maxDimension) {
      w0 = maxDimension.toDouble();
      h0 = (w0 / ratio).clamp(minDimension.toDouble(), maxDimension.toDouble());
    } else if (h0 > maxDimension) {
      h0 = maxDimension.toDouble();
      w0 = (h0 * ratio).clamp(minDimension.toDouble(), maxDimension.toDouble());
    }

    final wFloor = ((w0 / step).floor() * step).clamp(
      minDimension,
      maxDimension,
    );
    final wCeil = ((w0 / step).ceil() * step).clamp(minDimension, maxDimension);
    final hFloor = ((h0 / step).floor() * step).clamp(
      minDimension,
      maxDimension,
    );
    final hCeil = ((h0 / step).ceil() * step).clamp(minDimension, maxDimension);

    final candidates = <({int width, int height})>{
      (width: wFloor, height: hFloor),
      (width: wFloor, height: hCeil),
      (width: wCeil, height: hFloor),
      (width: wCeil, height: hCeil),
    };

    if (clampToOpusFree) {
      var valid = candidates
          .where((c) => c.width * c.height <= opusFreeMaxPixels)
          .toList();

      if (valid.isEmpty) {
        // 极端细长比或边界钳制导致 4 个相邻格点均超限时，按步长 64 向下搜索合法最大面积格点
        var w = wFloor;
        var h = hFloor;
        while (w * h > opusFreeMaxPixels &&
            (w > minDimension || h > minDimension)) {
          final currentRatio = w / h;
          if (currentRatio >= ratio && w > minDimension) {
            w -= step;
          } else if (h > minDimension) {
            h -= step;
          } else {
            w -= step;
          }
        }
        valid = [(width: w, height: h)];
      }

      // 若目标像素就是 Opus 免费上限附近，也补充一步相邻的更大面积免费格点（例如 832x1216 vs 768x1280）
      if ((targetPixels - opusFreeMaxPixels).abs() < 64 * 64) {
        for (final dw in const [-step, 0, step]) {
          for (final dh in const [-step, 0, step]) {
            final cw = (wFloor + dw).clamp(minDimension, maxDimension);
            final ch = (hFloor + dh).clamp(minDimension, maxDimension);
            if (cw * ch <= opusFreeMaxPixels) {
              valid.add((width: cw, height: ch));
            }
          }
        }
      }

      valid.sort((a, b) {
        final aRatioErr = ((a.width / a.height) - ratio).abs() / ratio;
        final bRatioErr = ((b.width / b.height) - ratio).abs() / ratio;
        final aAreaErr =
            ((a.width * a.height) - targetPixels).abs() / targetPixels;
        final bAreaErr =
            ((b.width * b.height) - targetPixels).abs() / targetPixels;
        // 免费模式下优先最小化比例误差，同时不牺牲过多目标面积（避免退化到极小格点）
        final aScore = aRatioErr + 0.15 * aAreaErr;
        final bScore = bRatioErr + 0.15 * bAreaErr;
        final cmp = aScore.compareTo(bScore);
        if (cmp != 0) return cmp;
        return (b.width * b.height).compareTo(a.width * a.height);
      });
      return valid.first;
    }

    final list = candidates.toList()
      ..sort((a, b) {
        final aErr = _weightedError(a.width, a.height, ratio, targetPixels);
        final bErr = _weightedError(b.width, b.height, ratio, targetPixels);
        return aErr.compareTo(bErr);
      });
    return list.first;
  }

  static double _weightedError(
    int width,
    int height,
    double targetRatio,
    double targetPixels,
  ) {
    final ratioErr = ((width / height) - targetRatio).abs() / targetRatio;
    final areaErr = ((width * height) - targetPixels).abs() / targetPixels;
    return 0.7 * ratioErr + 0.3 * areaErr;
  }

  /// 反向解析宽高比文案（优先标准常用比，其次最简整数比，保证全界面比例展示唯一一致）
  static String formatAspectRatio(int width, int height) {
    if (width <= 0 || height <= 0) return '1:1';
    final actual = width / height;

    // 1. 先检查精确或近标准常用比 (<= 2.5%，如 768x1344 -> 9:16、832x1216 -> 13:19)
    AspectRatioPreset? best;
    var bestErr = double.infinity;
    for (final preset in _knownAspectRatios) {
      final presetRatio = preset.w / preset.h;
      final err = (actual - presetRatio).abs() / presetRatio;
      if (err < bestErr) {
        bestErr = err;
        best = preset;
      }
    }
    if (best != null && bestErr <= 0.025) {
      return best.label;
    }

    // 2. 否则回退到最简整数比
    final g = _gcd(width, height);
    final rw = width ~/ g;
    final rh = height ~/ g;
    if (rw <= 21 && rh <= 21) {
      return '$rw:$rh';
    }
    if (actual >= 1.0) {
      return '${actual.toStringAsFixed(2)}:1';
    }
    return '1:${(1.0 / actual).toStringAsFixed(2)}';
  }

  /// 将 [formatAspectRatio] 拆分为左右两段数字字符串（供双框比例输入与显示严格一致）。
  static ({String w, String h}) splitAspectRatio(int width, int height) {
    final formatted = formatAspectRatio(width, height);
    final idx = formatted.indexOf(':');
    if (idx <= 0 || idx >= formatted.length - 1) {
      return (w: '1', h: '1');
    }
    return (w: formatted.substring(0, idx), h: formatted.substring(idx + 1));
  }

  /// 格式化总像素量（单位 MP）
  static String formatMegapixels(int width, int height) =>
      '${((width * height) / 1000000.0).toStringAsFixed(2)} MP';

  /// 输出 `比例 · X.XX MP` 组合标注
  static String formatAspectAndMp(int width, int height) =>
      '${formatAspectRatio(width, height)} · ${formatMegapixels(width, height)}';

  /// 查找最匹配当前宽高的 UI 预设比例（与 [formatAspectRatio] 使用同一 2.5% 容差，避免上下比例冲突）
  static AspectRatioPreset? matchUiAspectPreset(int width, int height) {
    if (width <= 0 || height <= 0) return null;
    final formatted = formatAspectRatio(width, height);
    for (final preset in uiAspectPresets) {
      if (preset.label == formatted) return preset;
    }
    return null;
  }

  static int _gcd(int a, int b) {
    var x = a.abs();
    var y = b.abs();
    while (y != 0) {
      final t = x % y;
      x = y;
      y = t;
    }
    return x == 0 ? 1 : x;
  }
}

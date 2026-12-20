import 'dart:math' as math;
import 'dart:typed_data';

/// 向量压缩量化格式
enum VectorQuantizationType {
  /// 8-bit 有符号对称标量量化 (体积 ÷ 4，精度损失 < 0.5%)
  int8,

  /// 4-bit 有符号对称标量量化 (体积 ÷ 8，每字节存 2 维，精度损失约 2%)
  int4,

  /// 1-bit 符号二值化量化 (体积 ÷ 32，每字节存 8 维，适合超快粗排 + Rerank)
  binary,
}

/// Int8 标量量化后的紧凑向量
class Int8QuantizedVector {
  final Int8List data;
  final double scale;

  const Int8QuantizedVector({required this.data, required this.scale});

  int get dimensions => data.length;
}

/// Int4 标量量化后的紧凑向量（低 4 位存偶数维，高 4 位存奇数维，偏移 +8 映射到 1..15）
class Int4QuantizedVector {
  final Uint8List packed;
  final int dimensions;
  final double scale;

  const Int4QuantizedVector({
    required this.packed,
    required this.dimensions,
    required this.scale,
  });
}

/// RRF 融合后的排序项
class RrfRankedItem<T> {
  final T item;
  final double score;

  const RrfRankedItem({required this.item, required this.score});
}

/// 纯 Dart 零依赖向量归一化、量化与多路检索融合引擎
///
/// 设计目标：
/// - 个人词库 SQLite 向量与 Danbooru 预构建量化底包共用同一套数学实现；
/// - 全部采用类型化数组 ([Float32List] / [Int8List] / [Uint8List]) 避免装箱，
///   在移动端 ARM64 上毫秒级扫描数万条向量且无明显发热。
class VectorQuantizer {
  const VectorQuantizer._();

  /// 256 项字节 bit 计数查表（用于 Binary 汉明距离极速计算）
  static final Uint8List _popcountTable = Uint8List.fromList([
    for (var i = 0; i < 256; i++) _bitCount8(i),
  ]);

  static int _bitCount8(int v) {
    var x = v;
    var c = 0;
    while (x != 0) {
      x &= x - 1;
      c++;
    }
    return c;
  }

  /// 将输入向量做 L2 单位归一化（零向量安全返回全 0）
  static Float32List l2Normalize(List<double> raw) {
    final n = raw.length;
    final out = Float32List(n);
    var sumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final v = raw[i];
      sumSq += v * v;
    }
    if (sumSq <= 1e-12) return out;
    final invNorm = 1.0 / math.sqrt(sumSq);
    for (var i = 0; i < n; i++) {
      out[i] = raw[i] * invNorm;
    }
    return out;
  }

  /// Float32 与 Float32 余弦点积（要求已 L2 归一化）
  static double dotFloat32(Float32List a, Float32List b) {
    final len = math.min(a.length, b.length);
    var sum = 0.0;
    for (var i = 0; i < len; i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }

  // ── Int8 标量量化 (体积 1/4) ──────────────────────────────

  /// 将 L2 归一化后的 Float32 向量压缩为对称 Int8 (-127..127)
  static Int8QuantizedVector quantizeInt8(Float32List vec) {
    final n = vec.length;
    var maxAbs = 0.0;
    for (var i = 0; i < n; i++) {
      final a = vec[i].abs();
      if (a > maxAbs) maxAbs = a;
    }
    final data = Int8List(n);
    if (maxAbs <= 1e-12) {
      return Int8QuantizedVector(data: data, scale: 0.0);
    }
    final scale = maxAbs / 127.0;
    final invScale = 127.0 / maxAbs;
    for (var i = 0; i < n; i++) {
      final q = (vec[i] * invScale).round().clamp(-127, 127);
      data[i] = q;
    }
    return Int8QuantizedVector(data: data, scale: scale);
  }

  /// 非对称点积：高精度 Float32 Query × Int8 存储向量（支持偏移零拷贝切片）
  static double dotFloat32Int8(
    Float32List query,
    Int8List quantized,
    double scale, {
    int offset = 0,
  }) {
    if (scale == 0.0) return 0.0;
    final avail = quantized.length - offset;
    if (avail <= 0) return 0.0;
    final len = math.min(query.length, avail);
    var sum = 0.0;
    for (var i = 0; i < len; i++) {
      sum += query[i] * quantized[offset + i];
    }
    return sum * scale;
  }

  // ── Int4 标量量化 (体积 1/8) ──────────────────────────────

  /// 将 Float32 向量压缩为对称 Int4 (-7..7，偏移 +8 打包为每字节 2 维)
  static Int4QuantizedVector quantizeInt4(Float32List vec) {
    final n = vec.length;
    var maxAbs = 0.0;
    for (var i = 0; i < n; i++) {
      final a = vec[i].abs();
      if (a > maxAbs) maxAbs = a;
    }
    final packed = Uint8List((n + 1) >> 1);
    if (maxAbs <= 1e-12) {
      // 0 对应偏移值 8 (0x88)
      packed.fillRange(0, packed.length, 0x88);
      return Int4QuantizedVector(packed: packed, dimensions: n, scale: 0.0);
    }
    final scale = maxAbs / 7.0;
    final invScale = 7.0 / maxAbs;
    for (var i = 0; i < n; i += 2) {
      final q0 = (vec[i] * invScale).round().clamp(-7, 7) + 8;
      final q1 = (i + 1 < n)
          ? (vec[i + 1] * invScale).round().clamp(-7, 7) + 8
          : 8;
      packed[i >> 1] = (q0 & 0x0F) | ((q1 & 0x0F) << 4);
    }
    return Int4QuantizedVector(packed: packed, dimensions: n, scale: scale);
  }

  /// 非对称点积：高精度 Float32 Query × Int4 打包向量（支持偏移零拷贝切片）
  static double dotFloat32Int4(
    Float32List query,
    Uint8List packed,
    int dimensions,
    double scale, {
    int offset = 0,
  }) {
    if (scale == 0.0) return 0.0;
    final len = math.min(query.length, dimensions);
    var sum = 0.0;
    var byteIdx = offset;
    final maxByte = packed.length;
    var i = 0;
    for (; i + 1 < len && byteIdx < maxByte; i += 2, byteIdx++) {
      final b = packed[byteIdx];
      final q0 = (b & 0x0F) - 8;
      final q1 = ((b >> 4) & 0x0F) - 8;
      sum += query[i] * q0 + query[i + 1] * q1;
    }
    if (i < len && byteIdx < maxByte) {
      final q0 = (packed[byteIdx] & 0x0F) - 8;
      sum += query[i] * q0;
    }
    return sum * scale;
  }

  // ── Binary 1-bit 二值量化 (体积 1/32) ─────────────────────

  /// 将 Float32 向量按符号位二值化（> 0 记 1，<= 0 记 0，每字节 8 维）
  static Uint8List quantizeBinary(Float32List vec) {
    final n = vec.length;
    final packed = Uint8List((n + 7) >> 3);
    for (var i = 0; i < n; i++) {
      if (vec[i] > 0.0) {
        packed[i >> 3] |= 1 << (i & 7);
      }
    }
    return packed;
  }

  /// 二值向量归一化汉明相似度（范围 [-1.0, 1.0]，1.0 表示完全一致；支持偏移零拷贝）
  static double hammingSimilarityBinary(
    Uint8List a,
    Uint8List b,
    int dimensions, {
    int bOffset = 0,
  }) {
    if (dimensions <= 0) return 0.0;
    final bAvail = b.length - bOffset;
    if (bAvail <= 0) return 0.0;
    final byteCount = math.min(
      math.min(a.length, bAvail),
      (dimensions + 7) >> 3,
    );
    var diffBits = 0;
    final table = _popcountTable;
    for (var i = 0; i < byteCount; i++) {
      diffBits += table[a[i] ^ b[bOffset + i]];
    }
    // 将汉明距离 d ∈ [0, D] 映射到近似余弦范围 [-1, 1]：1 - 2*d/D
    return 1.0 - (2.0 * diffBits) / dimensions;
  }

  // ── 多路召回 RRF 倒数排名融合 ─────────────────────────────

  /// Reciprocal Rank Fusion (RRF)：将多个不同量纲的召回列表（如词法 + 向量）
  /// 无参数稳定融合，按融合得分降序返回去重列表。
  static List<RrfRankedItem<T>> rrfFuse<T>(
    List<List<T>> rankedLists,
    String Function(T item) keyOf, {
    int k = 60,
    List<double>? weights,
  }) {
    final scores = <String, double>{};
    final items = <String, T>{};
    final safeK = k <= 0 ? 60 : k;

    for (var listIdx = 0; listIdx < rankedLists.length; listIdx++) {
      final list = rankedLists[listIdx];
      final w = (weights != null && listIdx < weights.length)
          ? weights[listIdx]
          : 1.0;
      if (w <= 0) continue;
      final seenInList = <String>{};
      for (var rank = 0; rank < list.length; rank++) {
        final item = list[rank];
        final key = keyOf(item);
        if (!seenInList.add(key)) continue;
        items.putIfAbsent(key, () => item);
        scores[key] = (scores[key] ?? 0.0) + w / (safeK + rank + 1);
      }
    }

    final result = <RrfRankedItem<T>>[
      for (final entry in scores.entries)
        RrfRankedItem<T>(item: items[entry.key] as T, score: entry.value),
    ];
    result.sort((a, b) => b.score.compareTo(a.score));
    return result;
  }
}

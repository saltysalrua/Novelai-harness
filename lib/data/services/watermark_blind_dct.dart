part of 'watermark_service.dart';

/// Koch-Zhao 8x8 频域 DCT 盲水印编码、嵌入、提取与 CRC16 校验分部
abstract final class _WatermarkBlindCodec {
  /// 构造盲水印载荷: magic(4) + 长度(2 BE) + CRC16(2 BE) + UTF-8 数据
  static Uint8List? _buildBlindPayload(String text) {
    final data = utf8.encode(text);
    if (data.isEmpty || data.length > 0xFFFF) return null;
    final payload = Uint8List(8 + data.length);
    payload.setAll(0, _blindMagic);
    payload[4] = (data.length >> 8) & 0xFF;
    payload[5] = data.length & 0xFF;
    final crc = _crc16(data);
    payload[6] = (crc >> 8) & 0xFF;
    payload[7] = crc & 0xFF;
    payload.setAll(8, data);
    return payload;
  }

  static String? _decodeBlindPayload(Uint8List bits) {
    final byteLen = bits.length ~/ 8;
    if (byteLen < 8) return null;
    final bytes = Uint8List(byteLen);
    for (var i = 0; i < bits.length; i++) {
      if (bits[i] == 1) {
        bytes[i ~/ 8] |= 1 << (7 - (i % 8));
      }
    }
    // 校验 magic
    for (var i = 0; i < _blindMagic.length; i++) {
      if (bytes[i] != _blindMagic[i]) return null;
    }
    final dataLen = (bytes[4] << 8) | bytes[5];
    if (dataLen == 0 || 8 + dataLen > byteLen) return null;
    final data = bytes.sublist(8, 8 + dataLen);
    final crc = (bytes[6] << 8) | bytes[7];
    if (_crc16(data) != crc) return null;
    try {
      return utf8.decode(data);
    } catch (_) {
      return null;
    }
  }

  /// Koch-Zhao: 每个独立 PRNG 选出的中频系数对编码一个比特
  /// (纯像素计算，直接改写 [rgba]，compute isolate 内执行)
  static bool _embedBlindBits(
    Uint8List rgba,
    int width,
    int height,
    Uint8List payload,
    int strength,
  ) {
    final blocksX = width ~/ 8;
    final blocksY = height ~/ 8;
    final totalBlocks = blocksX * blocksY;
    final payloadBits = payload.length * 8;
    // 至少 2 倍冗余 (重复嵌入 + 多数投票提取)
    if (totalBlocks < payloadBits * 2) return false;

    // 基础 QIM 步长 (纹理区全强度)；平坦块在 _embedBlindBlock 内自适应降档
    final step = _blindMargin(strength);
    final rng = _BlindRng(_blindKeySeed);
    final block = List<double>.filled(64, 0.0);
    final dct = List<double>.filled(64, 0.0);
    final scratch = List<double>.filled(64, 0.0);

    var blockIndex = 0;
    for (var by = 0; by < blocksY; by++) {
      for (var bx = 0; bx < blocksX; bx++) {
        final bit =
            (payload[(blockIndex % payloadBits) ~/ 8] >>
                (7 - (blockIndex % payloadBits) % 8)) &
            1;
        final pairIndex = rng.nextInt(_blindPairs.length);
        _embedBlindBlock(
          rgba,
          width,
          bx * 8,
          by * 8,
          bit,
          _blindPairs[pairIndex],
          step,
          block,
          dct,
          scratch,
        );
        blockIndex++;
      }
    }
    return true;
  }

  static Uint8List? _extractBlindBits(Uint8List rgba, int width, int height) {
    final blocksX = width ~/ 8;
    final blocksY = height ~/ 8;
    final totalBlocks = blocksX * blocksY;
    if (totalBlocks < 16) return null;

    // 1. 按嵌入侧同一 PRNG 序列逐块提取原始比特
    final rawBits = Uint8List(totalBlocks);
    final rng = _BlindRng(_blindKeySeed);
    final block = List<double>.filled(64, 0.0);
    final dct = List<double>.filled(64, 0.0);
    final scratch = List<double>.filled(64, 0.0);
    var idx = 0;
    for (var by = 0; by < blocksY; by++) {
      for (var bx = 0; bx < blocksX; bx++) {
        final pairIndex = rng.nextInt(_blindPairs.length);
        rawBits[idx++] = _extractBlindBlockBit(
          rgba,
          width,
          bx * 8,
          by * 8,
          _blindPairs[pairIndex],
          block,
          dct,
          scratch,
        );
      }
    }

    // 2. 载荷头部 (magic+len=8 字节) 固定映射在前 64 个块，可直接读出
    if (totalBlocks < 64) return null;
    final headerBits = Uint8List(64);
    for (var i = 0; i < 64; i++) {
      headerBits[i] = rawBits[i];
    }
    final headerBytes = Uint8List(8);
    for (var i = 0; i < 64; i++) {
      if (headerBits[i] == 1) {
        headerBytes[i ~/ 8] |= 1 << (7 - (i % 8));
      }
    }
    for (var i = 0; i < _blindMagic.length; i++) {
      if (headerBytes[i] != _blindMagic[i]) return null;
    }
    final dataLen = (headerBytes[4] << 8) | headerBytes[5];
    if (dataLen == 0 || dataLen > 0xFFFF) return null;

    // 3. 按真实载荷长度做多数投票解码 (冗余重复嵌入)
    final payloadBits = (8 + dataLen) * 8;
    if (payloadBits > totalBlocks) return null;
    final bits = Uint8List(payloadBits);
    for (var i = 0; i < payloadBits; i++) {
      var ones = 0;
      var zeros = 0;
      for (var b = i; b < totalBlocks; b += payloadBits) {
        if (rawBits[b] == 1) {
          ones++;
        } else {
          zeros++;
        }
      }
      bits[i] = ones >= zeros ? 1 : 0;
    }
    return bits;
  }

  /// Koch-Zhao 单块嵌入 (QIM 奇偶格点量化 + 平坦区自适应步长 + 色相安全写回)
  ///
  /// 1. QIM: bit=1 把系数差 d 吸附到最近的 {+Δ/2, +3Δ/2, ...} 格点，
  ///    bit=0 吸附到 {-Δ/2, -3Δ/2, ...}。单系数对最大位移 Δ/2 (旧强制余量
  ///    方案为 Δ+2)，平均畸变约减半；提取端只判 d 符号，解码保证
  ///    |d| >= Δ/2 且符号正确，与旧已嵌入图的提取完全向后兼容。
  /// 2. 平坦块感知掩码：中高频能量低的块 (皮肤/天空/纯色背景) 步长降到
  ///    约 1/3，视觉接近无损；纹理区保持全强度鲁棒。提取端无需感知能量。
  /// 3. 写回时 RGB 三通道加同一增量并按像素公共区间钳制，色相严格保持。
  static void _embedBlindBlock(
    Uint8List rgba,
    int imgWidth,
    int px,
    int py,
    int bit,
    (int, int, int, int) pair,
    double baseStep,
    List<double> block,
    List<double> dct,
    List<double> scratch,
  ) {
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        final i = ((py + y) * imgWidth + (px + x)) * 4;
        block[y * 8 + x] =
            0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2];
      }
    }

    // 2. 正向 DCT
    _dct8x8(block, dct, scratch);

    // 平坦块能量评估 (中高频 u+v>=2，排除 DC 与最低频)
    var energy = 0.0;
    for (var i = 0; i < 64; i++) {
      final u = i % 8;
      final v = i ~/ 8;
      if (u + v < 2) continue;
      energy += dct[i].abs();
    }
    final step =
        baseStep * (energy >= kTexturedBlockEnergy ? 1.0 : kFlatStepScale);

    // QIM 奇偶格点量化
    final (u1, v1, u2, v2) = pair;
    final i1 = v1 * 8 + u1;
    final i2 = v2 * 8 + u2;
    final d = dct[i1] - dct[i2];
    final half = step / 2;
    final newD = bit == 1
        ? half + step * math.max(0, ((d - half) / step).round())
        : -half - step * math.max(0, ((-d - half) / step).round());
    final adjust = (newD - d) / 2;
    dct[i1] += adjust;
    dct[i2] -= adjust;

    // 3. 逆向 DCT 并写回 (亮度差值等量叠加到 RGB，保持色相)
    _idct8x8(dct, block, scratch);
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        final i = ((py + y) * imgWidth + (px + x)) * 4;
        final oldLuma =
            0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2];
        final delta = (block[y * 8 + x] - oldLuma).round();
        if (delta == 0) continue;
        // 像素级公共区间钳制：三通道加同一个值，色相严格保持，
        // 不再逐通道独立 clamp 造成极亮/极暗处偏色
        final lo = -math.min(math.min(rgba[i], rgba[i + 1]), rgba[i + 2]);
        final hi = 255 - math.max(math.max(rgba[i], rgba[i + 1]), rgba[i + 2]);
        final shift = delta.clamp(lo, hi).toInt();
        if (shift == 0) continue;
        rgba[i] += shift;
        rgba[i + 1] += shift;
        rgba[i + 2] += shift;
      }
    }
  }

  static int _extractBlindBlockBit(
    Uint8List rgba,
    int imgWidth,
    int px,
    int py,
    (int, int, int, int) pair,
    List<double> block,
    List<double> dct,
    List<double> scratch,
  ) {
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        final i = ((py + y) * imgWidth + (px + x)) * 4;
        block[y * 8 + x] =
            0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2];
      }
    }
    _dct8x8(block, dct, scratch);
    final (u1, v1, u2, v2) = pair;
    final d = dct[v1 * 8 + u1] - dct[v2 * 8 + u2];
    return d > 0 ? 1 : 0;
  }

  static double _blindMargin(int strength) {
    // 强度 1~5 -> QIM 步长 16~80 (正交 DCT 中频系数量级，对应像素扰动约 T/8)。
    // strength 语义不变：越高越抗压缩；平坦块在 _embedBlindBlock 内自适应降档，
    // 低档强度下平坦区抗 JPEG 重压缩能力相应下降，这是可接受的取舍。
    return 10.0 + strength * 12.0;
  }

  /// 平坦块判定阈值：块内中高频 DCT 系数绝对值之和 (u+v>=2，排除 DC)。
  /// 依据 2026-09 用 3 张真实 NAI 生成图 (832x1216 两张、1024x1024 一张)
  /// 实测 E 分布校准：p25≈33~46 / p50≈96~151 / p75≈283~441，E<200 占
  /// 56%~67% (皮肤/天空/渐变等视觉平坦区)，E>=200 的块含真实纹理细节。
  static const double kTexturedBlockEnergy = 200.0;

  /// 平坦块嵌入步长缩放：扰动降到约 1/3，视觉接近无损；
  /// 纹理区保持全强度鲁棒。提取端只判符号，无需感知能量。
  static const double kFlatStepScale = 0.35;

  static const List<int> _blindMagic = [0x4E, 0x48, 0x57, 0x4D]; // 'NHWM'
  static const int _blindKeySeed = 0x4E48574D; // 固定内部密钥

  /// Koch-Zhao 中频系数对候选 (u1, v1, u2, v2)，均处于 8x8 DCT 中频区
  static const List<(int, int, int, int)> _blindPairs = [
    (1, 5, 5, 1),
    (3, 3, 4, 2),
    (2, 4, 4, 3),
    (1, 6, 6, 1),
    (2, 5, 5, 2),
    (2, 6, 6, 2),
    (3, 5, 5, 3),
    (1, 4, 4, 1),
    (2, 3, 3, 2),
    (3, 4, 4, 3),
    (1, 3, 3, 1),
    (2, 2, 3, 3),
    (1, 2, 2, 1),
    (1, 5, 2, 6),
    (4, 4, 5, 5),
  ];

  static int _crc16(List<int> data) {
    var crc = 0xFFFF;
    for (final b in data) {
      crc ^= b << 8;
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc;
  }

  /// 分离式正交 8 点 DCT-II / DCT-III (查表 + 行列两趟)
  static final List<double> _cosTable = _buildCosTable();

  static List<double> _buildCosTable() {
    final table = List<double>.filled(64, 0.0);
    for (var k = 0; k < 8; k++) {
      for (var n = 0; n < 8; n++) {
        table[k * 8 + n] = math.cos((2 * n + 1) * k * math.pi / 16);
      }
    }
    return table;
  }

  static double _dctScale(int k) => k == 0 ? _s0 : _s1;
  static final double _s0 = math.sqrt(1 / 8);
  static final double _s1 = math.sqrt(2 / 8);

  /// 正交 2D DCT-II: F(v,u) = c(v)c(u) ΣΣ f(y,x) cos... (先 行后 列)
  static void _dct8x8(List<double> src, List<double> dst, List<double> tmp) {
    // 行变换
    for (var y = 0; y < 8; y++) {
      for (var k = 0; k < 8; k++) {
        var sum = 0.0;
        for (var n = 0; n < 8; n++) {
          sum += src[y * 8 + n] * _cosTable[k * 8 + n];
        }
        tmp[y * 8 + k] = sum * _dctScale(k);
      }
    }
    // 列变换
    for (var x = 0; x < 8; x++) {
      for (var k = 0; k < 8; k++) {
        var sum = 0.0;
        for (var n = 0; n < 8; n++) {
          sum += tmp[n * 8 + x] * _cosTable[k * 8 + n];
        }
        dst[k * 8 + x] = sum * _dctScale(k);
      }
    }
  }

  /// 正交 2D DCT-III (逆变换): 先列后行
  static void _idct8x8(List<double> src, List<double> dst, List<double> tmp) {
    // 列逆变换
    for (var x = 0; x < 8; x++) {
      for (var n = 0; n < 8; n++) {
        var sum = 0.0;
        for (var k = 0; k < 8; k++) {
          sum += _dctScale(k) * src[k * 8 + x] * _cosTable[k * 8 + n];
        }
        tmp[n * 8 + x] = sum;
      }
    }
    // 行逆变换
    for (var y = 0; y < 8; y++) {
      for (var n = 0; n < 8; n++) {
        var sum = 0.0;
        for (var k = 0; k < 8; k++) {
          sum += _dctScale(k) * tmp[y * 8 + k] * _cosTable[k * 8 + n];
        }
        dst[y * 8 + n] = sum;
      }
    }
  }

}

class _BlindEmbedTask {
  final IsolateBytes image;
  final int width;
  final int height;
  final Uint8List payload;
  final int strength;

  const _BlindEmbedTask({
    required this.image,
    required this.width,
    required this.height,
    required this.payload,
    required this.strength,
  });
}

/// 容量不足时返回 null (调用方原样返回原图)
Uint8List? _embedBlindIsolate(_BlindEmbedTask args) {
  final rgba = args.image.materialize();
  final ok = _WatermarkBlindCodec._embedBlindBits(
    rgba,
    args.width,
    args.height,
    args.payload,
    args.strength,
  );
  return ok ? rgba : null;
}

class _BlindExtractTask {
  final IsolateBytes image;
  final int width;
  final int height;

  const _BlindExtractTask({
    required this.image,
    required this.width,
    required this.height,
  });
}

String? _extractBlindIsolate(_BlindExtractTask args) {
  final bits = _WatermarkBlindCodec._extractBlindBits(
    args.image.materialize(),
    args.width,
    args.height,
  );
  if (bits == null) return null;
  return _WatermarkBlindCodec._decodeBlindPayload(bits);
}

/// 盲水印系数对选择用的确定性 PRNG (xorshift32)
class _BlindRng {
  int _state;

  _BlindRng(int seed) : _state = seed == 0 ? 0x9E3779B9 : seed;

  int nextInt(int max) {
    var x = _state;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >>> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _state = x;
    return (x & 0x7FFFFFFF) % max;
  }
}

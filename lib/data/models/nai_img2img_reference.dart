/// NovelAI 图生图 (Image-to-Image / img2img) 数据模型。
///
/// 协议与行为对齐 NovelAI 官方网页端：
/// - 启用后生图请求 `action` 切为 `img2img`，下发与当前画布尺寸严格匹配的
///   `image` (Base64 PNG)、`strength` (0.01~0.99)、`noise` (0.00~0.99)、
///   `extra_noise_seed = seed - 1` 与 `color_correct = false`。
/// - 可与精准参考 (Precise Reference)、Vibe Transfer、多角色提示词叠加使用。
/// - 仅驻留工作台内存状态，不写入 SharedPreferences 配置 JSON。
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

/// 工作台单张图生图底图配置
@immutable
class NaiImg2ImgReference {
  static const double defaultStrength = 0.70;
  static const double defaultNoise = 0.00;
  static const double minStrength = 0.01;
  static const double maxStrength = 0.99;
  static const double minNoise = 0.00;
  static const double maxNoise = 0.99;

  /// 原始底图字节 (PNG/JPG/WebP)
  final Uint8List imageBytes;

  /// 原始文件名 (可选，仅用于界面展示)
  final String? fileName;

  /// 原图像素宽度 (可选，导入时探测)
  final int? width;

  /// 原图像素高度 (可选，导入时探测)
  final int? height;

  /// 变化强度 (0.01 ~ 0.99，越高变化越大，默认 0.70)
  final double strength;

  /// 噪声量 (0.00 ~ 0.99，默认 0.00)
  final double noise;

  /// 是否启用图生图
  final bool enabled;

  const NaiImg2ImgReference({
    required this.imageBytes,
    this.fileName,
    this.width,
    this.height,
    this.strength = defaultStrength,
    this.noise = defaultNoise,
    this.enabled = true,
  });

  /// 当前是否有效可参与生成
  bool get isEffective => enabled && imageBytes.isNotEmpty;

  /// 经过边界钳制的合法强度值 (0.01 ~ 0.99)
  double get clampedStrength =>
      strength.clamp(minStrength, maxStrength).toDouble();

  /// 经过边界钳制的合法噪声值 (0.00 ~ 0.99)
  double get clampedNoise => noise.clamp(minNoise, maxNoise).toDouble();

  /// 是否已知原图尺寸
  bool get hasDimensions => (width ?? 0) > 0 && (height ?? 0) > 0;

  NaiImg2ImgReference copyWith({
    Uint8List? imageBytes,
    String? fileName,
    int? width,
    int? height,
    double? strength,
    double? noise,
    bool? enabled,
  }) {
    return NaiImg2ImgReference(
      imageBytes: imageBytes ?? this.imageBytes,
      fileName: fileName ?? this.fileName,
      width: width ?? this.width,
      height: height ?? this.height,
      strength: strength ?? this.strength,
      noise: noise ?? this.noise,
      enabled: enabled ?? this.enabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NaiImg2ImgReference &&
          identical(imageBytes, other.imageBytes) &&
          fileName == other.fileName &&
          width == other.width &&
          height == other.height &&
          strength == other.strength &&
          noise == other.noise &&
          enabled == other.enabled;

  @override
  int get hashCode => Object.hash(
    identityHashCode(imageBytes),
    fileName,
    width,
    height,
    strength,
    noise,
    enabled,
  );
}

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/data/models/image_metadata_models.dart';

/// 图像落盘、缓存、水印与历史持久化配置参数对象。
@immutable
class ImagePersistenceOptions {
  /// 图像保存根目录（空字符串表示不写入磁盘）。
  final String saveDir;

  /// 是否持久化历史记录索引文件。
  final bool enablePersistence;

  /// 历史记录保留上限。
  final int maxImages;

  /// 导出时是否剥离 PNG 元数据。
  final bool stripMetadata;

  /// 导出时是否叠加可见水印。
  final bool enableWatermark;

  /// 经过水印或去元数据加工时是否同时保留原始未加工图。
  final bool keepOriginalImage;

  /// 水印与盲水印配置。
  final WatermarkConfig? watermarkConfig;

  /// 可见水印图片字节。
  final Uint8List? watermarkBytes;

  /// 是否自动导出到保存目录（false 时仅写入缓存目录并标记为未保存）。
  final bool autoSave;

  /// 自定义保存路径模板（空字符串表示使用默认命名）。
  final String imageSaveTemplate;

  const ImagePersistenceOptions({
    this.saveDir = '',
    this.enablePersistence = true,
    this.maxImages = 50,
    this.stripMetadata = false,
    this.enableWatermark = false,
    this.keepOriginalImage = false,
    this.watermarkConfig,
    this.watermarkBytes,
    this.autoSave = true,
    this.imageSaveTemplate = '',
  });

  ImagePersistenceOptions copyWith({
    String? saveDir,
    bool? enablePersistence,
    int? maxImages,
    bool? stripMetadata,
    bool? enableWatermark,
    bool? keepOriginalImage,
    WatermarkConfig? watermarkConfig,
    bool clearWatermarkConfig = false,
    Uint8List? watermarkBytes,
    bool clearWatermarkBytes = false,
    bool? autoSave,
    String? imageSaveTemplate,
  }) {
    return ImagePersistenceOptions(
      saveDir: saveDir ?? this.saveDir,
      enablePersistence: enablePersistence ?? this.enablePersistence,
      maxImages: maxImages ?? this.maxImages,
      stripMetadata: stripMetadata ?? this.stripMetadata,
      enableWatermark: enableWatermark ?? this.enableWatermark,
      keepOriginalImage: keepOriginalImage ?? this.keepOriginalImage,
      watermarkConfig: clearWatermarkConfig
          ? null
          : (watermarkConfig ?? this.watermarkConfig),
      watermarkBytes: clearWatermarkBytes
          ? null
          : (watermarkBytes ?? this.watermarkBytes),
      autoSave: autoSave ?? this.autoSave,
      imageSaveTemplate: imageSaveTemplate ?? this.imageSaveTemplate,
    );
  }
}

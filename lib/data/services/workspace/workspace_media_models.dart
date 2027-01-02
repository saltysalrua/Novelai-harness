import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';

/// 媒体文件大类
enum WorkspaceMediaKind { image, gif, video }

/// 视频基础探测元数据
@immutable
class VideoProbeMetadata {
  final int width;
  final int height;
  final double durationSec;
  final double fps;
  final String codec;

  const VideoProbeMetadata({
    required this.width,
    required this.height,
    required this.durationSec,
    required this.fps,
    this.codec = '',
  });
}

/// 媒体解析与分帧结果（覆盖静态图、GIF/动态 WebP 与 MP4/WebM/MOV/MKV/AVI 视频）
@immutable
class WorkspaceMediaInspectionResult {
  final WorkspaceMediaKind kind;
  final String mimeType;
  final int width;
  final int height;
  final int fileSizeBytes;
  final int totalFrames;
  final double durationSec;
  final double fps;
  final String codec;

  /// 静态图处理后的单图负载（仅 `kind == image`）
  final VisionImagePayload? staticImage;

  /// 动图/视频采样得到的各帧（带时间戳与 JPEG 字节）
  final List<ExtractedMediaFrame> frames;

  /// 动图/视频合成的带帧号/时间戳拼图
  final VisionImagePayload? storyboard;

  /// 若调用方指定了 `saveFramesDir`，此处返回落盘在工作区内的帧文件相对路径列表
  final List<String> savedFramePaths;

  const WorkspaceMediaInspectionResult({
    required this.kind,
    required this.mimeType,
    required this.width,
    required this.height,
    required this.fileSizeBytes,
    this.totalFrames = 1,
    this.durationSec = 0,
    this.fps = 0,
    this.codec = '',
    this.staticImage,
    this.frames = const [],
    this.storyboard,
    this.savedFramePaths = const [],
  });
}

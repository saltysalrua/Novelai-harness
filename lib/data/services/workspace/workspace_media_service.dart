import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_android.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_desktop.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_sampling.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:path/path.dart' as p;

export 'package:novelai_harness/data/services/workspace/workspace_media_models.dart';

/// 跨平台工作区与聊天附件媒体解析服务：
/// - 静态图（PNG / JPEG / WebP / BMP）：读取尺寸并按需压至视觉友好分辨率；
/// - 动图（GIF / 动态 WebP）：纯 Dart 后台 Isolate 全帧解析、均匀/定点抽帧并合成拼图；
/// - 视频（MP4 / MOV / WebM / MKV / AVI / M4V）：桌面端直调 `ffprobe`/`ffmpeg`（参数数组零 Shell 注入），
///   Android 端经 [WorkspaceShellExecutor] 在 PRoot Linux 容器内调用 `ffmpeg`。
class WorkspaceMediaService {
  const WorkspaceMediaService();

  static const Set<String> imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
    'gif',
    'heic',
    'heif',
  };

  static const Set<String> videoExtensions = {
    'mp4',
    'mov',
    'webm',
    'mkv',
    'avi',
    'm4v',
  };

  static const int maxImageFileBytes = 48 * 1024 * 1024;
  static const int maxVideoFileBytes = 512 * 1024 * 1024;

  static String extensionOf(String pathOrName) {
    final ext = p.extension(pathOrName).toLowerCase();
    return ext.startsWith('.') ? ext.substring(1) : ext;
  }

  static bool isVideoPath(String pathOrName) =>
      videoExtensions.contains(extensionOf(pathOrName));

  static bool isImagePath(String pathOrName) =>
      imageExtensions.contains(extensionOf(pathOrName));

  static bool isMediaPath(String pathOrName) =>
      isImagePath(pathOrName) || isVideoPath(pathOrName);

  static String videoMimeFromExtension(String ext) =>
      switch (ext.toLowerCase()) {
        'mp4' || 'm4v' => 'video/mp4',
        'mov' => 'video/quicktime',
        'webm' => 'video/webm',
        'mkv' => 'video/x-matroska',
        'avi' => 'video/x-msvideo',
        _ => 'video/mp4',
      };

  /// 解析本地或工作区内的任意图片/动图/视频，按需分帧、拼图与落盘。
  Future<WorkspaceMediaInspectionResult> inspectMediaFile({
    required String filePath,
    String? workspaceRoot,
    String? saveFramesDir,
    int maxFrames = 6,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    List<int>? frameIndices,
    double? fps,
    bool fullResolution = false,
    WorkspaceShellExecutor? shellExecutor,
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('媒体文件不存在', filePath);
    }
    final stat = await file.stat();
    if (stat.size <= 0) {
      throw FileSystemException('媒体文件为空', filePath);
    }

    final ext = extensionOf(filePath);
    if (videoExtensions.contains(ext)) {
      if (stat.size > maxVideoFileBytes) {
        throw const FormatException('视频文件过大（超过 512 MB），请先裁剪后再分帧查看。');
      }
      return _inspectVideoFile(
        filePath: filePath,
        fileSizeBytes: stat.size,
        ext: ext,
        workspaceRoot: workspaceRoot,
        saveFramesDir: saveFramesDir,
        maxFrames: maxFrames.clamp(1, 16),
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
        fps: fps,
        shellExecutor: shellExecutor,
        androidDistro: androidDistro,
      );
    }

    if (stat.size > maxImageFileBytes) {
      throw const FormatException('图片文件过大（超过 48 MB），请先压缩后再读取。');
    }
    final bytes = await file.readAsBytes();
    return inspectImageOrGifBytes(
      bytes: bytes,
      fileName: p.basename(filePath),
      workspaceRoot: workspaceRoot,
      saveFramesDir: saveFramesDir,
      maxFrames: maxFrames,
      startSec: startSec,
      endSec: endSec,
      timestamps: timestamps,
      frameIndices: frameIndices,
      fullResolution: fullResolution,
    );
  }

  /// 将内存中的视频字节落临时文件后执行分帧与拼图（供无本地路径的移动端内容 URI 使用）。
  Future<WorkspaceMediaInspectionResult> inspectVideoBytes({
    required Uint8List bytes,
    required String fileName,
    String? workspaceRoot,
    int maxFrames = 6,
    WorkspaceShellExecutor? shellExecutor,
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('视频文件为空。');
    }
    if (bytes.lengthInBytes > maxVideoFileBytes) {
      throw const FormatException('视频文件过大（超过 512 MB），请先裁剪后再分帧查看。');
    }
    final ext = extensionOf(fileName);
    final safeExt = videoExtensions.contains(ext) ? ext : 'mp4';
    final tempDir = await Directory.systemTemp.createTemp('nai_video_input_');
    try {
      final tempFile = File(p.join(tempDir.path, 'input.$safeExt'));
      await tempFile.writeAsBytes(bytes, flush: true);
      return await inspectMediaFile(
        filePath: tempFile.path,
        workspaceRoot: workspaceRoot,
        maxFrames: maxFrames,
        shellExecutor: shellExecutor,
        androidDistro: androidDistro,
      );
    } finally {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'WorkspaceMediaService',
          operation: 'cleanupTempVideoInput',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// 直接解析内存字节（静态图 / GIF / 动态 WebP）。
  Future<WorkspaceMediaInspectionResult> inspectImageOrGifBytes({
    required Uint8List bytes,
    String? fileName,
    String? workspaceRoot,
    String? saveFramesDir,
    int maxFrames = 6,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    List<int>? frameIndices,
    bool fullResolution = false,
  }) async {
    final mime =
        detectSupportedImageMimeType(bytes, allowBmp: true) ??
        tryImageMimeFromExtension(extensionOf(fileName ?? '')) ??
        '';
    if (mime.isEmpty) {
      throw const FormatException(
        '不支持的文件格式（图片仅支持 PNG / JPEG / WebP / GIF / BMP，视频支持 MP4 / MOV / WebM / MKV / AVI）。',
      );
    }

    if (mime == 'image/gif' || mime == 'image/webp') {
      final anim = await extractAnimatedImageStoryboard(
        bytes,
        maxFrames: maxFrames,
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
        frameIndices: frameIndices,
      );
      if (anim != null && anim.isAnimated) {
        final savedPaths = await saveWorkspaceMediaFrames(
          frames: anim.frames,
          workspaceRoot: workspaceRoot,
          saveFramesDir: saveFramesDir,
        );
        return WorkspaceMediaInspectionResult(
          kind: WorkspaceMediaKind.gif,
          mimeType: mime,
          width: anim.width,
          height: anim.height,
          fileSizeBytes: bytes.lengthInBytes,
          totalFrames: anim.totalFrames,
          durationSec: anim.durationSec,
          fps: anim.fps,
          frames: anim.frames,
          storyboard: anim.storyboard,
          savedFramePaths: savedPaths,
        );
      }
    }

    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    final VisionImagePayload payload;
    if (fullResolution && mime != 'image/bmp') {
      payload = VisionImagePayload(bytes: bytes, mimeType: mime);
    } else {
      payload = await compressVisionImage(bytes);
    }
    return WorkspaceMediaInspectionResult(
      kind: WorkspaceMediaKind.image,
      mimeType: mime,
      width: dims?.width ?? 0,
      height: dims?.height ?? 0,
      fileSizeBytes: bytes.lengthInBytes,
      totalFrames: 1,
      staticImage: payload,
    );
  }

  Future<WorkspaceMediaInspectionResult> _inspectVideoFile({
    required String filePath,
    required int fileSizeBytes,
    required String ext,
    String? workspaceRoot,
    String? saveFramesDir,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    double? fps,
    WorkspaceShellExecutor? shellExecutor,
    required AndroidLinuxDistro androidDistro,
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      return WorkspaceMediaAndroidRunner.inspectVideo(
        filePath: filePath,
        fileSizeBytes: fileSizeBytes,
        ext: ext,
        mimeType: videoMimeFromExtension(ext),
        videoExtensions: videoExtensions,
        parseFfprobeJson: parseFfprobeJson,
        workspaceRoot: workspaceRoot,
        saveFramesDir: saveFramesDir,
        maxFrames: maxFrames,
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
        fps: fps,
        shellExecutor: shellExecutor,
        androidDistro: androidDistro,
      );
    }

    final probe = await WorkspaceMediaDesktopRunner.probeVideo(
      filePath,
      parseFfprobeJson: parseFfprobeJson,
      parseFfmpegStderrProbe: parseFfmpegStderrProbe,
    );
    final tempDir = await Directory.systemTemp.createTemp('nai_video_frames_');
    return assembleVideoInspectionResult(
      tempDir: tempDir,
      cleanupOperation: 'cleanupTempVideoFrames',
      mimeType: videoMimeFromExtension(ext),
      fileSizeBytes: fileSizeBytes,
      emptyFramesMessage: '未能从视频中提取出有效画面帧，请检查文件是否完整或受编码器支持。',
      workspaceRoot: workspaceRoot,
      saveFramesDir: saveFramesDir,
      extract: () async {
        final extracted = await WorkspaceMediaDesktopRunner.extractFrames(
          filePath: filePath,
          probe: probe,
          outDir: tempDir.path,
          maxFrames: maxFrames,
          startSec: startSec,
          endSec: endSec,
          timestamps: timestamps,
          fps: fps,
        );
        return (probe: probe, frames: extracted);
      },
    );
  }

  /// 计算视频均匀采样时间点（纯逻辑，供单测直接验证）
  static List<double> computeSampleTimestamps({
    required double durationSec,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? explicitTimestamps,
  }) => WorkspaceMediaSamplingPlanner.computeSampleTimestamps(
    durationSec: durationSec,
    maxFrames: maxFrames,
    startSec: startSec,
    endSec: endSec,
    explicitTimestamps: explicitTimestamps,
  );

  /// 解析 `ffprobe -of json` 输出（纯逻辑，便于单测验证）
  static VideoProbeMetadata? parseFfprobeJson(String jsonText) {
    try {
      final root = jsonDecode(jsonText);
      if (root is! Map<Object?, Object?>) return null;
      var width = 0;
      var height = 0;
      var fps = 0.0;
      var codec = '';
      var durationSec = 0.0;

      final streams = root['streams'];
      if (streams is List<Object?> && streams.isNotEmpty) {
        final first = streams.first;
        if (first is Map<Object?, Object?>) {
          final w = first['width'];
          final h = first['height'];
          if (w is num) width = w.toInt();
          if (h is num) height = h.toInt();
          final rawCodec = first['codec_name'];
          if (rawCodec is String) codec = rawCodec;
          fps = _parseFpsFraction(
            first['avg_frame_rate']?.toString() ??
                first['r_frame_rate']?.toString() ??
                '',
          );
          if (fps <= 0) {
            fps = _parseFpsFraction(first['r_frame_rate']?.toString() ?? '');
          }
          final streamDur = double.tryParse(
            first['duration']?.toString() ?? '',
          );
          if (streamDur != null && streamDur.isFinite && streamDur > 0) {
            durationSec = streamDur;
          }
        }
      }

      final format = root['format'];
      if (format is Map<Object?, Object?>) {
        final dur = double.tryParse(format['duration']?.toString() ?? '');
        if (dur != null && dur.isFinite && dur > 0) {
          durationSec = dur;
        }
      }

      return VideoProbeMetadata(
        width: width,
        height: height,
        durationSec: durationSec,
        fps: fps,
        codec: codec,
      );
    } catch (_) {
      return null;
    }
  }

  /// 解析 `ffmpeg -i` stderr 中的分辨率、时长与帧率（纯逻辑，作 ffprobe 兜底）
  static VideoProbeMetadata parseFfmpegStderrProbe(String stderr) {
    var width = 0;
    var height = 0;
    var durationSec = 0.0;
    var fps = 0.0;
    var codec = '';

    final durMatch = RegExp(
      r'Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)',
    ).firstMatch(stderr);
    if (durMatch != null) {
      final h = int.tryParse(durMatch.group(1)!) ?? 0;
      final m = int.tryParse(durMatch.group(2)!) ?? 0;
      final s = double.tryParse(durMatch.group(3)!) ?? 0;
      durationSec = h * 3600 + m * 60 + s;
    }

    final videoLine = RegExp(r'Video:\s*([^\r\n]+)').firstMatch(stderr);
    if (videoLine != null) {
      final info = videoLine.group(1) ?? '';
      final codecMatch = RegExp(r'^([a-zA-Z0-9_]+)').firstMatch(info.trim());
      if (codecMatch != null) codec = codecMatch.group(1) ?? '';
      final dimMatch = RegExp(r',\s*(\d{2,5})x(\d{2,5})\b').firstMatch(info);
      if (dimMatch != null) {
        width = int.tryParse(dimMatch.group(1)!) ?? 0;
        height = int.tryParse(dimMatch.group(2)!) ?? 0;
      }
      final fpsMatch = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(info);
      if (fpsMatch != null) {
        fps = double.tryParse(fpsMatch.group(1)!) ?? 0;
      }
    }

    return VideoProbeMetadata(
      width: width,
      height: height,
      durationSec: durationSec,
      fps: fps,
      codec: codec,
    );
  }

  static double _parseFpsFraction(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final slash = trimmed.indexOf('/');
    if (slash > 0) {
      final numVal = double.tryParse(trimmed.substring(0, slash));
      final denVal = double.tryParse(trimmed.substring(slash + 1));
      if (numVal != null && denVal != null && denVal > 0) {
        final v = numVal / denVal;
        return v.isFinite && v > 0 ? v : 0;
      }
      return 0;
    }
    final parsed = double.tryParse(trimmed);
    return (parsed != null && parsed.isFinite && parsed > 0) ? parsed : 0;
  }

  @visibleForTesting
  Future<WorkspaceMediaInspectionResult> inspectVideoViaAndroidShellForTesting({
    required String filePath,
    required String workspaceRoot,
    required WorkspaceShellExecutor shellExecutor,
    String? saveFramesDir,
    int maxFrames = 6,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    double? fps,
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
  }) async {
    final file = File(filePath);
    final stat = await file.stat();
    final ext = extensionOf(filePath);
    return WorkspaceMediaAndroidRunner.inspectVideo(
      filePath: filePath,
      fileSizeBytes: stat.size,
      ext: ext,
      mimeType: videoMimeFromExtension(ext),
      videoExtensions: videoExtensions,
      parseFfprobeJson: parseFfprobeJson,
      workspaceRoot: workspaceRoot,
      saveFramesDir: saveFramesDir,
      maxFrames: maxFrames.clamp(1, 16),
      startSec: startSec,
      endSec: endSec,
      timestamps: timestamps,
      fps: fps,
      shellExecutor: shellExecutor,
      androidDistro: androidDistro,
    );
  }
}

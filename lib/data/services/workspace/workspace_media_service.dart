import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/workspace/managed_subprocess_runner.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:path/path.dart' as p;

/// 媒体文件大类
enum WorkspaceMediaKind { image, gif, video }

/// 视频基础探测元数据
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
        throw FormatException('视频文件过大（超过 512 MB），请先裁剪后再分帧查看。');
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
      throw FormatException('图片文件过大（超过 48 MB），请先压缩后再读取。');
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
        final savedPaths = await _saveFramesToWorkspace(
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
      return _inspectVideoViaAndroidShell(
        filePath: filePath,
        fileSizeBytes: fileSizeBytes,
        ext: ext,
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

    final probe = await _probeVideoDesktop(filePath);
    final tempDir = await Directory.systemTemp.createTemp('nai_video_frames_');
    try {
      final extracted = await _extractVideoFramesDesktop(
        filePath: filePath,
        probe: probe,
        outDir: tempDir.path,
        maxFrames: maxFrames,
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
        fps: fps,
      );
      if (extracted.isEmpty) {
        throw const FormatException('未能从视频中提取出有效画面帧，请检查文件是否完整或受编码器支持。');
      }
      final storyboard = await composeStoryboardGrid([
        for (final f in extracted) (bytes: f.bytes, label: f.label),
      ]);
      final savedPaths = await _saveFramesToWorkspace(
        frames: extracted,
        workspaceRoot: workspaceRoot,
        saveFramesDir: saveFramesDir,
      );
      final firstDims = parseImageHeaderDimensions(extracted.first.bytes);
      return WorkspaceMediaInspectionResult(
        kind: WorkspaceMediaKind.video,
        mimeType: videoMimeFromExtension(ext),
        width: probe.width > 0 ? probe.width : (firstDims?.width ?? 0),
        height: probe.height > 0 ? probe.height : (firstDims?.height ?? 0),
        fileSizeBytes: fileSizeBytes,
        totalFrames: probe.durationSec > 0 && probe.fps > 0
            ? (probe.durationSec * probe.fps).round()
            : extracted.length,
        durationSec: probe.durationSec,
        fps: probe.fps,
        codec: probe.codec,
        frames: extracted,
        storyboard: storyboard,
        savedFramePaths: savedPaths,
      );
    } finally {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'WorkspaceMediaService',
          operation: 'cleanupTempVideoFrames',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// 计算视频均匀采样时间点（纯逻辑，供单测直接验证）
  static List<double> computeSampleTimestamps({
    required double durationSec,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? explicitTimestamps,
  }) {
    final safeMax = maxFrames.clamp(1, 16);
    if (explicitTimestamps != null && explicitTimestamps.isNotEmpty) {
      final result = <double>[];
      for (final raw in explicitTimestamps) {
        if (!raw.isFinite || raw < 0) continue;
        final clamped = durationSec > 0
            ? raw.clamp(0.0, math.max(0.0, durationSec - 0.05)).toDouble()
            : raw;
        result.add(clamped);
        if (result.length >= safeMax) break;
      }
      if (result.isNotEmpty) return result;
    }

    if (durationSec <= 0) return const [];
    final safeStart = (startSec != null && startSec.isFinite && startSec > 0)
        ? startSec.clamp(0.0, math.max(0.0, durationSec - 0.05)).toDouble()
        : 0.0;
    final maxEnd = math.max(safeStart, durationSec - 0.05);
    final safeEnd = (endSec != null && endSec.isFinite && endSec > safeStart)
        ? endSec.clamp(safeStart, maxEnd).toDouble()
        : maxEnd;

    if (safeMax == 1 || (safeEnd - safeStart) < 0.05) {
      return [safeStart];
    }

    // 避开首尾纯黑/淡入淡出极端边角：在 [safeStart, safeEnd] 内均匀取点
    return [
      for (var i = 0; i < safeMax; i++)
        safeStart + (safeEnd - safeStart) * (i / (safeMax - 1)),
    ];
  }

  Future<VideoProbeMetadata> _probeVideoDesktop(String filePath) async {
    try {
      final res = await ManagedSubprocessRunner.run(
        executable: 'ffprobe',
        arguments: [
          '-v',
          'error',
          '-select_streams',
          'v:0',
          '-show_entries',
          'stream=width,height,r_frame_rate,avg_frame_rate,codec_name:format=duration',
          '-of',
          'json',
          filePath,
        ],
        timeout: const Duration(seconds: 15),
      );
      if (res.timedOut) {
        throw const FormatException('ffprobe 解析视频元数据超时，已终止子进程。');
      }
      if (res.exitCode == 0) {
        final text = res.stdout.trim();
        if (text.isNotEmpty) {
          final parsed = parseFfprobeJson(text);
          if (parsed != null) return parsed;
        }
      }
    } on ProcessException catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceMediaService',
        operation: 'ffprobe',
        error: e,
        stackTrace: st,
      );
    }

    try {
      final res = await ManagedSubprocessRunner.run(
        executable: 'ffmpeg',
        arguments: ['-hide_banner', '-i', filePath],
        timeout: const Duration(seconds: 15),
      );
      if (res.timedOut) {
        throw const FormatException('ffmpeg 探测视频信息超时，已终止子进程。');
      }
      return parseFfmpegStderrProbe(res.stderr);
    } on ProcessException {
      throw const FormatException(
        '未检测到 ffmpeg，无法直接解析视频文件。请安装 ffmpeg 并确保已加入系统 PATH（或在工作区终端使用 Python 脚本分帧）。',
      );
    }
  }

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

  Future<List<ExtractedMediaFrame>> _extractVideoFramesDesktop({
    required String filePath,
    required VideoProbeMetadata probe,
    required String outDir,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    double? fps,
  }) async {
    // 1. 显式指定 fps 时走顺序滤镜提取
    if (fps != null && fps.isFinite && fps > 0) {
      final safeFps = fps.clamp(0.05, 30.0);
      final outPattern = p.join(outDir, 'frame_%03d.jpg');
      final args = <String>[
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        if (startSec != null && startSec > 0) ...[
          '-ss',
          startSec.toStringAsFixed(3),
        ],
        if (endSec != null && endSec > (startSec ?? 0)) ...[
          '-to',
          endSec.toStringAsFixed(3),
        ],
        '-i',
        filePath,
        '-vf',
        "fps=$safeFps,scale='min(1024,iw)':-2",
        '-frames:v',
        '$maxFrames',
        '-q:v',
        '3',
        outPattern,
      ];
      await _runFfmpegDesktop(args);
      return _collectExtractedFramesFromDir(
        outDir,
        startSec: startSec ?? 0.0,
        stepSec: 1.0 / safeFps,
      );
    }

    // 2. 已知时长或显式时间戳时使用快速定位单帧抽取（大视频秒级响应）
    final sampleTimes = computeSampleTimestamps(
      durationSec: probe.durationSec,
      maxFrames: maxFrames,
      startSec: startSec,
      endSec: endSec,
      explicitTimestamps: timestamps,
    );
    if (sampleTimes.isNotEmpty) {
      final frames = <ExtractedMediaFrame>[];
      for (var i = 0; i < sampleTimes.length; i++) {
        final ts = sampleTimes[i];
        final outPath = p.join(
          outDir,
          'frame_${(i + 1).toString().padLeft(3, '0')}.jpg',
        );
        final args = <String>[
          '-hide_banner',
          '-loglevel',
          'error',
          '-y',
          '-ss',
          ts.toStringAsFixed(3),
          '-i',
          filePath,
          '-frames:v',
          '1',
          '-vf',
          "scale='min(1024,iw)':-2",
          '-q:v',
          '3',
          outPath,
        ];
        await _runFfmpegDesktop(args);
        final outFile = File(outPath);
        if (await outFile.exists()) {
          final bytes = await outFile.readAsBytes();
          if (bytes.isNotEmpty) {
            frames.add(
              ExtractedMediaFrame(
                index: i,
                timestampSec: ts,
                label: '#${i + 1} ${formatStoryboardTimestamp(ts)}',
                bytes: bytes,
              ),
            );
          }
        }
      }
      if (frames.isNotEmpty) return frames;
    }

    // 3. 无法探测时长时的兜底：按 1fps 提取前 maxFrames 帧
    final outPattern = p.join(outDir, 'frame_%03d.jpg');
    await _runFfmpegDesktop([
      '-hide_banner',
      '-loglevel',
      'error',
      '-y',
      '-i',
      filePath,
      '-vf',
      "fps=1,scale='min(1024,iw)':-2",
      '-frames:v',
      '$maxFrames',
      '-q:v',
      '3',
      outPattern,
    ]);
    return _collectExtractedFramesFromDir(outDir, startSec: 0, stepSec: 1.0);
  }

  Future<void> _runFfmpegDesktop(List<String> args) async {
    try {
      final res = await ManagedSubprocessRunner.run(
        executable: 'ffmpeg',
        arguments: args,
        timeout: const Duration(seconds: 45),
      );
      if (res.timedOut) {
        throw const FormatException('ffmpeg 提取视频帧超时，已终止子进程。');
      }
      if (res.exitCode != 0) {
        final err = res.stderr.trim();
        throw FormatException(
          'ffmpeg 提取视频帧失败 (exitCode=${res.exitCode})${err.isNotEmpty ? ': $err' : ''}',
        );
      }
    } on ProcessException {
      throw const FormatException(
        '未检测到 ffmpeg，无法直接解析视频文件。请安装 ffmpeg 并确保已加入系统 PATH。',
      );
    }
  }

  Future<List<ExtractedMediaFrame>> _collectExtractedFramesFromDir(
    String dirPath, {
    required double startSec,
    required double stepSec,
  }) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return const [];
    final files = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.jpg')) {
        files.add(entity);
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    final frames = <ExtractedMediaFrame>[];
    for (var i = 0; i < files.length; i++) {
      final bytes = await files[i].readAsBytes();
      if (bytes.isEmpty) continue;
      final ts = startSec + i * stepSec;
      frames.add(
        ExtractedMediaFrame(
          index: i,
          timestampSec: ts,
          label: '#${i + 1} ${formatStoryboardTimestamp(ts)}',
          bytes: bytes,
        ),
      );
    }
    return frames;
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
    return _inspectVideoViaAndroidShell(
      filePath: filePath,
      fileSizeBytes: stat.size,
      ext: extensionOf(filePath),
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

  Future<WorkspaceMediaInspectionResult> _inspectVideoViaAndroidShell({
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
    if (shellExecutor == null ||
        workspaceRoot == null ||
        workspaceRoot.isEmpty) {
      throw const FormatException(
        'Android 端解析视频需要启用内置 Linux 容器并在工作区中安装 ffmpeg。',
      );
    }
    final tempRelDir =
        'tmp/.nai_frames_${DateTime.now().microsecondsSinceEpoch}';
    final tempAbsDir = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: tempRelDir,
    );
    await Directory(tempAbsDir).create(recursive: true);

    String sq(String s) => "'${s.replaceAll("'", "'\"'\"'")}'";

    try {
      final canonicalRoot = Directory(workspaceRoot).resolveSymbolicLinksSync();
      final canonicalInput = File(filePath).resolveSymbolicLinksSync();
      final isWithinWorkspace = p.isWithin(canonicalRoot, canonicalInput);
      final relInput = isWithinWorkspace
          ? p
                .relative(canonicalInput, from: canonicalRoot)
                .replaceAll('\\', '/')
          : '';
      final relSegments = relInput.split('/');
      final canMountInPlace =
          isWithinWorkspace &&
          relInput.isNotEmpty &&
          relInput != '.' &&
          !relSegments.contains('..');

      final String containerInput;
      if (canMountInPlace) {
        containerInput = '/workspace/$relInput';
      } else {
        final safeExt = videoExtensions.contains(ext) ? ext : 'mp4';
        final stagedFileName = 'input.$safeExt';
        final stagedAbsPath = p.join(tempAbsDir, stagedFileName);
        await File(filePath).copy(stagedAbsPath);
        containerInput = '/workspace/$tempRelDir/$stagedFileName';
      }

      final containerOut = '/workspace/$tempRelDir';
      final probeRes = await shellExecutor.execute(
        workspaceRoot: workspaceRoot,
        command:
            'ffprobe -v error -select_streams v:0 '
            '-show_entries stream=width,height,r_frame_rate,avg_frame_rate,codec_name:format=duration '
            '-of json ${sq(containerInput)}',
        timeout: const Duration(seconds: 20),
        androidDistro: androidDistro,
      );
      final probe =
          (probeRes.isSuccess ? parseFfprobeJson(probeRes.stdout) : null) ??
          const VideoProbeMetadata(width: 0, height: 0, durationSec: 0, fps: 0);

      final useFpsMode = fps != null && fps.isFinite && fps > 0;
      final safeFps = useFpsMode ? fps.clamp(0.05, 30.0).toDouble() : null;
      final sampleTimes = useFpsMode
          ? const <double>[]
          : computeSampleTimestamps(
              durationSec: probe.durationSec,
              maxFrames: maxFrames,
              startSec: startSec,
              endSec: endSec,
              explicitTimestamps: timestamps,
            );
      final String extractCmd;
      if (useFpsMode) {
        final ssArg = (startSec != null && startSec > 0)
            ? '-ss ${startSec.toStringAsFixed(3)} '
            : '';
        final toArg = (endSec != null && endSec > (startSec ?? 0))
            ? '-to ${endSec.toStringAsFixed(3)} '
            : '';
        extractCmd =
            'ffmpeg -hide_banner -loglevel error -y $ssArg$toArg-i ${sq(containerInput)} '
            "-vf \"fps=$safeFps,scale='min(1024,iw)':-2\" -frames:v $maxFrames -q:v 3 "
            '${sq('$containerOut/frame_%03d.jpg')}';
      } else if (sampleTimes.isNotEmpty) {
        final cmds = <String>[
          for (var i = 0; i < sampleTimes.length; i++)
            'ffmpeg -hide_banner -loglevel error -y -ss ${sampleTimes[i].toStringAsFixed(3)} '
                '-i ${sq(containerInput)} -frames:v 1 '
                "-vf \"scale='min(1024,iw)':-2\" -q:v 3 "
                '${sq('$containerOut/frame_${(i + 1).toString().padLeft(3, '0')}.jpg')}',
        ];
        extractCmd = cmds.join(' && ');
      } else {
        extractCmd =
            'ffmpeg -hide_banner -loglevel error -y -i ${sq(containerInput)} '
            "-vf \"fps=1,scale='min(1024,iw)':-2\" -frames:v $maxFrames -q:v 3 "
            '${sq('$containerOut/frame_%03d.jpg')}';
      }

      final execRes = await shellExecutor.execute(
        workspaceRoot: workspaceRoot,
        command: extractCmd,
        timeout: const Duration(seconds: 60),
        androidDistro: androidDistro,
      );
      if (!execRes.isSuccess) {
        throw FormatException(
          'Linux 容器内 ffmpeg 分帧失败（请确认已安装 ffmpeg）：${execRes.stderr.trim()}',
        );
      }

      final extracted = useFpsMode
          ? await _collectExtractedFramesFromDir(
              tempAbsDir,
              startSec: startSec ?? 0.0,
              stepSec: 1.0 / safeFps!,
            )
          : (sampleTimes.isNotEmpty
                ? await _collectSampledFramesByTimestamps(
                    tempAbsDir,
                    sampleTimes,
                  )
                : await _collectExtractedFramesFromDir(
                    tempAbsDir,
                    startSec: startSec ?? 0.0,
                    stepSec: 1.0,
                  ));
      if (extracted.isEmpty) {
        throw const FormatException('未能从视频中提取出有效画面帧。');
      }
      final storyboard = await composeStoryboardGrid([
        for (final f in extracted) (bytes: f.bytes, label: f.label),
      ]);
      final savedPaths = await _saveFramesToWorkspace(
        frames: extracted,
        workspaceRoot: workspaceRoot,
        saveFramesDir: saveFramesDir,
      );
      final firstDims = parseImageHeaderDimensions(extracted.first.bytes);
      return WorkspaceMediaInspectionResult(
        kind: WorkspaceMediaKind.video,
        mimeType: videoMimeFromExtension(ext),
        width: probe.width > 0 ? probe.width : (firstDims?.width ?? 0),
        height: probe.height > 0 ? probe.height : (firstDims?.height ?? 0),
        fileSizeBytes: fileSizeBytes,
        totalFrames: probe.durationSec > 0 && probe.fps > 0
            ? (probe.durationSec * probe.fps).round()
            : extracted.length,
        durationSec: probe.durationSec,
        fps: probe.fps,
        codec: probe.codec,
        frames: extracted,
        storyboard: storyboard,
        savedFramePaths: savedPaths,
      );
    } finally {
      try {
        final d = Directory(tempAbsDir);
        if (await d.exists()) {
          await d.delete(recursive: true);
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'WorkspaceMediaService',
          operation: 'cleanupAndroidTempVideoFrames',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<List<ExtractedMediaFrame>> _collectSampledFramesByTimestamps(
    String dirPath,
    List<double> sampleTimes,
  ) async {
    final frames = <ExtractedMediaFrame>[];
    for (var i = 0; i < sampleTimes.length; i++) {
      final f = File(
        p.join(dirPath, 'frame_${(i + 1).toString().padLeft(3, '0')}.jpg'),
      );
      if (!await f.exists()) continue;
      final bytes = await f.readAsBytes();
      if (bytes.isEmpty) continue;
      final ts = sampleTimes[i];
      frames.add(
        ExtractedMediaFrame(
          index: i,
          timestampSec: ts,
          label: '#${i + 1} ${formatStoryboardTimestamp(ts)}',
          bytes: bytes,
        ),
      );
    }
    return frames;
  }

  Future<List<String>> _saveFramesToWorkspace({
    required List<ExtractedMediaFrame> frames,
    required String? workspaceRoot,
    required String? saveFramesDir,
  }) async {
    final trimmedDir = saveFramesDir?.trim() ?? '';
    if (trimmedDir.isEmpty ||
        workspaceRoot == null ||
        workspaceRoot.isEmpty ||
        frames.isEmpty) {
      return const [];
    }
    final targetDir = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: trimmedDir,
    );
    await Directory(targetDir).create(recursive: true);
    final saved = <String>[];
    for (var i = 0; i < frames.length; i++) {
      final ext = imageExtensionFromMimeType(
        frames[i].mimeType,
        fallback: 'jpg',
      );
      final fileName = 'frame_${(i + 1).toString().padLeft(3, '0')}.$ext';
      final fullPath = p.join(targetDir, fileName);
      await File(fullPath).writeAsBytes(frames[i].bytes, flush: true);
      saved.add(
        WorkspacePathGuard.toRelativeDisplayPath(workspaceRoot, fullPath),
      );
    }
    return saved;
  }
}

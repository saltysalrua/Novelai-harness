import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:path/path.dart' as p;

/// ffmpeg 分帧策略模式
enum FfmpegSamplingMode { fps, timestamps, fallback1Fps }

/// 单条 ffmpeg 抽帧命令描述符（供桌面参数数组与 Android Shell 命令共用）。
@immutable
class FfmpegSamplingStep {
  const FfmpegSamplingStep({
    required this.outputFileName,
    required this.videoFilter,
    required this.framesLimit,
    this.seekSec,
    this.toSec,
    this.timestampSec,
  });

  final String outputFileName;
  final String videoFilter;
  final int framesLimit;
  final double? seekSec;
  final double? toSec;
  final double? timestampSec;

  /// 构建桌面端直调 `ffmpeg` 的参数数组（零 Shell 注入）。
  List<String> buildDesktopArgs({
    required String inputPath,
    required String outDir,
  }) => <String>[
    '-hide_banner',
    '-loglevel',
    'error',
    '-y',
    if (seekSec != null) ...['-ss', seekSec!.toStringAsFixed(3)],
    if (toSec != null) ...['-to', toSec!.toStringAsFixed(3)],
    '-i',
    inputPath,
    if (framesLimit == 1 && timestampSec != null) ...[
      '-frames:v',
      '1',
      '-vf',
      videoFilter,
    ] else ...[
      '-vf',
      videoFilter,
      '-frames:v',
      '$framesLimit',
    ],
    '-q:v',
    '3',
    p.join(outDir, outputFileName),
  ];

  /// 构建 Android PRoot Linux 容器内的单条 Shell 命令。
  String buildAndroidShellCommand({
    required String containerInput,
    required String containerOutDir,
  }) {
    final ssPart = seekSec != null ? '-ss ${seekSec!.toStringAsFixed(3)} ' : '';
    final toPart = toSec != null ? '-to ${toSec!.toStringAsFixed(3)} ' : '';
    final outPath = shellSingleQuote('$containerOutDir/$outputFileName');
    if (framesLimit == 1 && timestampSec != null) {
      return 'ffmpeg -hide_banner -loglevel error -y $ssPart'
          '-i ${shellSingleQuote(containerInput)} -frames:v 1 '
          '-vf "$videoFilter" -q:v 3 $outPath';
    }
    return 'ffmpeg -hide_banner -loglevel error -y $ssPart$toPart'
        '-i ${shellSingleQuote(containerInput)} '
        '-vf "$videoFilter" -frames:v $framesLimit -q:v 3 $outPath';
  }
}

/// 跨平台共享的 ffmpeg 抽帧计划（统一三分支策略与帧时间戳元数据）。
@immutable
class FfmpegSamplingPlan {
  const FfmpegSamplingPlan({
    required this.mode,
    required this.steps,
    required this.sampleTimes,
    required this.startSec,
    required this.stepSec,
  });

  final FfmpegSamplingMode mode;
  final List<FfmpegSamplingStep> steps;
  final List<double> sampleTimes;
  final double startSec;
  final double stepSec;

  /// 将计划拼接为 Android 容器内可一次执行的 `&&` 命令串。
  String buildAndroidShellCommand({
    required String containerInput,
    required String containerOutDir,
  }) => steps
      .map(
        (step) => step.buildAndroidShellCommand(
          containerInput: containerInput,
          containerOutDir: containerOutDir,
        ),
      )
      .join(' && ');
}

/// 跨平台共享的 ffmpeg 三分支抽帧策略规划器。
abstract final class WorkspaceMediaSamplingPlanner {
  static const double minFps = 0.05;
  static const double maxFps = 30.0;
  static const String _scaleFilter = "scale='min(1024,iw)':-2";

  /// 计算视频均匀采样时间点（纯逻辑，供单测直接验证）。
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

  /// 生成三分支抽帧计划：
  /// 1. 显式指定 `fps`（钳位 `0.05..30.0`）走顺序滤镜提取；
  /// 2. 已知时长或显式时间戳时走快速定位单帧抽取；
  /// 3. 无法探测时长时回退为 `1fps` 提取前 `maxFrames` 帧。
  static FfmpegSamplingPlan buildPlan({
    required double durationSec,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    double? fps,
  }) {
    if (fps != null && fps.isFinite && fps > 0) {
      final safeFps = fps.clamp(minFps, maxFps).toDouble();
      final effectiveSeek = (startSec != null && startSec > 0)
          ? startSec
          : null;
      final effectiveTo = (endSec != null && endSec > (startSec ?? 0))
          ? endSec
          : null;
      return FfmpegSamplingPlan(
        mode: FfmpegSamplingMode.fps,
        steps: [
          FfmpegSamplingStep(
            outputFileName: 'frame_%03d.jpg',
            videoFilter: 'fps=$safeFps,$_scaleFilter',
            framesLimit: maxFrames,
            seekSec: effectiveSeek,
            toSec: effectiveTo,
          ),
        ],
        sampleTimes: const [],
        startSec: startSec ?? 0.0,
        stepSec: 1.0 / safeFps,
      );
    }

    final sampleTimes = computeSampleTimestamps(
      durationSec: durationSec,
      maxFrames: maxFrames,
      startSec: startSec,
      endSec: endSec,
      explicitTimestamps: timestamps,
    );
    if (sampleTimes.isNotEmpty) {
      return FfmpegSamplingPlan(
        mode: FfmpegSamplingMode.timestamps,
        steps: [
          for (var i = 0; i < sampleTimes.length; i++)
            FfmpegSamplingStep(
              outputFileName: 'frame_${(i + 1).toString().padLeft(3, '0')}.jpg',
              videoFilter: _scaleFilter,
              framesLimit: 1,
              seekSec: sampleTimes[i],
              timestampSec: sampleTimes[i],
            ),
        ],
        sampleTimes: sampleTimes,
        startSec: sampleTimes.first,
        stepSec: 1.0,
      );
    }

    return buildFallback1FpsPlan(
      maxFrames: maxFrames,
      startSec: startSec ?? 0.0,
    );
  }

  /// 构建 `1fps` 兜底抽帧计划。
  static FfmpegSamplingPlan buildFallback1FpsPlan({
    required int maxFrames,
    double startSec = 0.0,
  }) => FfmpegSamplingPlan(
    mode: FfmpegSamplingMode.fallback1Fps,
    steps: [
      FfmpegSamplingStep(
        outputFileName: 'frame_%03d.jpg',
        videoFilter: 'fps=1,$_scaleFilter',
        framesLimit: maxFrames,
      ),
    ],
    sampleTimes: const [],
    startSec: startSec,
    stepSec: 1.0,
  );
}

/// POSIX 单引号安全转义。
String shellSingleQuote(String value) =>
    "'${value.replaceAll("'", "'\"'\"'")}'";

/// 按文件顺序从临时目录收集抽帧 JPEG，并附带递增时间戳标签。
Future<List<ExtractedMediaFrame>> collectExtractedFramesFromDir(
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

/// 按显式时间戳列表收集定位抽帧 JPEG。
Future<List<ExtractedMediaFrame>> collectSampledFramesByTimestamps(
  String dirPath,
  List<double> sampleTimes,
) async {
  final frames = <ExtractedMediaFrame>[];
  for (var i = 0; i < sampleTimes.length; i++) {
    final file = File(
      p.join(dirPath, 'frame_${(i + 1).toString().padLeft(3, '0')}.jpg'),
    );
    if (!await file.exists()) continue;
    final bytes = await file.readAsBytes();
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

/// 将提取的单帧落盘到工作区受控子目录并返回相对路径列表。
Future<List<String>> saveWorkspaceMediaFrames({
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
    final ext = imageExtensionFromMimeType(frames[i].mimeType, fallback: 'jpg');
    final fileName = 'frame_${(i + 1).toString().padLeft(3, '0')}.$ext';
    final fullPath = p.join(targetDir, fileName);
    await File(fullPath).writeAsBytes(frames[i].bytes, flush: true);
    saved.add(
      WorkspacePathGuard.toRelativeDisplayPath(workspaceRoot, fullPath),
    );
  }
  return saved;
}

/// 跨平台共享的视频抽帧结果组装器：
/// 统一处理空帧校验、拼图合成、可选落盘、尺寸兜底、[WorkspaceMediaInspectionResult] 构建与 `finally` 临时目录清理。
Future<WorkspaceMediaInspectionResult> assembleVideoInspectionResult({
  required Directory tempDir,
  required String cleanupOperation,
  required Future<
    ({VideoProbeMetadata probe, List<ExtractedMediaFrame> frames})
  >
  Function()
  extract,
  required String mimeType,
  required int fileSizeBytes,
  required String emptyFramesMessage,
  String? workspaceRoot,
  String? saveFramesDir,
}) async {
  try {
    final outcome = await extract();
    final extracted = outcome.frames;
    final probe = outcome.probe;
    if (extracted.isEmpty) {
      throw FormatException(emptyFramesMessage);
    }
    final storyboard = await composeStoryboardGrid([
      for (final f in extracted) (bytes: f.bytes, label: f.label),
    ]);
    final savedPaths = await saveWorkspaceMediaFrames(
      frames: extracted,
      workspaceRoot: workspaceRoot,
      saveFramesDir: saveFramesDir,
    );
    final firstDims = parseImageHeaderDimensions(extracted.first.bytes);
    return WorkspaceMediaInspectionResult(
      kind: WorkspaceMediaKind.video,
      mimeType: mimeType,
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
        operation: cleanupOperation,
        error: e,
        stackTrace: st,
      );
    }
  }
}

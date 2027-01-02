import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/data/services/workspace/managed_subprocess_runner.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_sampling.dart';

/// 桌面端直调 `ffprobe` / `ffmpeg` 的视频探测与分帧执行器。
abstract final class WorkspaceMediaDesktopRunner {
  static Future<VideoProbeMetadata> probeVideo(
    String filePath, {
    required VideoProbeMetadata? Function(String jsonText) parseFfprobeJson,
    required VideoProbeMetadata Function(String stderr) parseFfmpegStderrProbe,
  }) async {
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

  static Future<List<ExtractedMediaFrame>> extractFrames({
    required String filePath,
    required VideoProbeMetadata probe,
    required String outDir,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
    double? fps,
  }) async {
    final plan = WorkspaceMediaSamplingPlanner.buildPlan(
      durationSec: probe.durationSec,
      maxFrames: maxFrames,
      startSec: startSec,
      endSec: endSec,
      timestamps: timestamps,
      fps: fps,
    );

    if (plan.mode == FfmpegSamplingMode.fps) {
      await _runFfmpeg(
        plan.steps.first.buildDesktopArgs(inputPath: filePath, outDir: outDir),
      );
      return collectExtractedFramesFromDir(
        outDir,
        startSec: plan.startSec,
        stepSec: plan.stepSec,
      );
    }

    if (plan.mode == FfmpegSamplingMode.timestamps) {
      for (final step in plan.steps) {
        await _runFfmpeg(
          step.buildDesktopArgs(inputPath: filePath, outDir: outDir),
        );
      }
      final frames = await collectSampledFramesByTimestamps(
        outDir,
        plan.sampleTimes,
      );
      if (frames.isNotEmpty) return frames;
    }

    final fallbackPlan = plan.mode == FfmpegSamplingMode.fallback1Fps
        ? plan
        : WorkspaceMediaSamplingPlanner.buildFallback1FpsPlan(
            maxFrames: maxFrames,
          );
    await _runFfmpeg(
      fallbackPlan.steps.first.buildDesktopArgs(
        inputPath: filePath,
        outDir: outDir,
      ),
    );
    return collectExtractedFramesFromDir(outDir, startSec: 0, stepSec: 1.0);
  }

  static Future<void> _runFfmpeg(List<String> args) async {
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
}

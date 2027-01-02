import 'dart:io';

import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_sampling.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:path/path.dart' as p;

/// Android PRoot Linux 容器内的 `ffprobe` / `ffmpeg` 编排执行器。
abstract final class WorkspaceMediaAndroidRunner {
  static Future<WorkspaceMediaInspectionResult> inspectVideo({
    required String filePath,
    required int fileSizeBytes,
    required String ext,
    required String mimeType,
    required Set<String> videoExtensions,
    required VideoProbeMetadata? Function(String jsonText) parseFfprobeJson,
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
    final tempDir = Directory(tempAbsDir);
    await tempDir.create(recursive: true);

    return assembleVideoInspectionResult(
      tempDir: tempDir,
      cleanupOperation: 'cleanupAndroidTempVideoFrames',
      mimeType: mimeType,
      fileSizeBytes: fileSizeBytes,
      emptyFramesMessage: '未能从视频中提取出有效画面帧。',
      workspaceRoot: workspaceRoot,
      saveFramesDir: saveFramesDir,
      extract: () async {
        final canonicalRoot = Directory(
          workspaceRoot,
        ).resolveSymbolicLinksSync();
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
              '-of json ${shellSingleQuote(containerInput)}',
          timeout: const Duration(seconds: 20),
          androidDistro: androidDistro,
        );
        final probe =
            (probeRes.isSuccess ? parseFfprobeJson(probeRes.stdout) : null) ??
            const VideoProbeMetadata(
              width: 0,
              height: 0,
              durationSec: 0,
              fps: 0,
            );

        final plan = WorkspaceMediaSamplingPlanner.buildPlan(
          durationSec: probe.durationSec,
          maxFrames: maxFrames,
          startSec: startSec,
          endSec: endSec,
          timestamps: timestamps,
          fps: fps,
        );
        final extractCmd = plan.buildAndroidShellCommand(
          containerInput: containerInput,
          containerOutDir: containerOut,
        );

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

        final extracted = switch (plan.mode) {
          FfmpegSamplingMode.fps => await collectExtractedFramesFromDir(
            tempAbsDir,
            startSec: plan.startSec,
            stepSec: plan.stepSec,
          ),
          FfmpegSamplingMode.timestamps =>
            await collectSampledFramesByTimestamps(
              tempAbsDir,
              plan.sampleTimes,
            ),
          FfmpegSamplingMode.fallback1Fps =>
            await collectExtractedFramesFromDir(
              tempAbsDir,
              startSec: plan.startSec,
              stepSec: plan.stepSec,
            ),
        };
        return (probe: probe, frames: extracted);
      },
    );
  }
}

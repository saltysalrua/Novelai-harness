import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/android_proot_service.dart';
import 'package:novelai_harness/data/services/workspace/managed_subprocess_runner.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';

/// 跨平台工作区 Shell 执行抽象（便于单测与桌面/安卓多端实现切换）
abstract interface class WorkspaceShellExecutor {
  Future<WorkspaceExecResult> execute({
    required String workspaceRoot,
    required String command,
    String workingDir = '.',
    Duration timeout = const Duration(seconds: 60),
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
    ManagedSubprocessCancellationToken? cancellationToken,
  });
}

/// 跨平台工作区终端执行服务：
/// - Windows：在隔离工作区目录内运行 PowerShell（强制 UTF-8 输出编码）
/// - macOS / Linux：在隔离工作区目录内运行 `/bin/sh -c`
/// - Android：经 [AndroidProotService] 在无 Root PRoot + Ubuntu/Alpine 容器内执行
class PlatformWorkspaceShellService implements WorkspaceShellExecutor {
  PlatformWorkspaceShellService({AndroidProotService? prootService})
    : _prootService = prootService ?? AndroidProotService.instance;

  static const int maxOutputBytes =
      ManagedSubprocessRunner.defaultMaxOutputBytes;

  final AndroidProotService _prootService;

  @override
  Future<WorkspaceExecResult> execute({
    required String workspaceRoot,
    required String command,
    String workingDir = '.',
    Duration timeout = const Duration(seconds: 60),
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
    ManagedSubprocessCancellationToken? cancellationToken,
  }) async {
    final resolvedDir = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: workingDir,
      allowRoot: true,
    );
    final dir = Directory(resolvedDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    if (!kIsWeb && Platform.isAndroid) {
      final rel = WorkspacePathGuard.toRelativeDisplayPath(
        workspaceRoot,
        resolvedDir,
      );
      final containerWorkingDir = rel == '.' ? '/workspace' : '/workspace/$rel';
      if (cancellationToken?.isCancelled ?? false) {
        return WorkspaceExecResult(
          exitCode: -1,
          stdout: '',
          stderr: '',
          timedOut: false,
          cancelled: true,
          durationMs: 0,
          workingDir: containerWorkingDir,
        );
      }
      final execId = 'exec_${DateTime.now().microsecondsSinceEpoch}';
      final removeCancel = cancellationToken?.addListener(() {
        unawaited(_prootService.cancelExec(execId));
      });
      try {
        return await _prootService.exec(
          distro: androidDistro,
          command: command,
          workingDir: rel == '.' ? '' : rel,
          workspaceDir: workspaceRoot,
          timeout: timeout,
          execId: execId,
        );
      } finally {
        removeCancel?.call();
      }
    }

    return _executeDesktopShell(
      workingDirectory: resolvedDir,
      command: command,
      timeout: timeout,
      cancellationToken: cancellationToken,
    );
  }

  Future<WorkspaceExecResult> _executeDesktopShell({
    required String workingDirectory,
    required String command,
    required Duration timeout,
    ManagedSubprocessCancellationToken? cancellationToken,
  }) async {
    final String executable;
    final List<String> arguments;
    if (Platform.isWindows) {
      executable = 'powershell.exe';
      const utf8Prefix =
          '[Console]::InputEncoding = [System.Text.UTF8Encoding]::new(\$false); '
          '[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new(\$false); '
          '\$OutputEncoding = [System.Text.UTF8Encoding]::new(\$false); ';
      arguments = [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        '$utf8Prefix$command',
      ];
    } else {
      executable = '/bin/sh';
      arguments = ['-c', command];
    }

    final result = await ManagedSubprocessRunner.run(
      executable: executable,
      arguments: arguments,
      workingDirectory: workingDirectory,
      timeout: timeout,
      maxOutputBytes: maxOutputBytes,
      cancellationToken: cancellationToken,
    );

    return WorkspaceExecResult(
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
      timedOut: result.timedOut,
      cancelled: result.cancelled,
      durationMs: result.durationMs,
      workingDir: workingDirectory,
    );
  }
}

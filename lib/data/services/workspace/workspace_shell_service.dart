import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/android_proot_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';

/// 跨平台工作区 Shell 执行抽象（便于单测与桌面/安卓多端实现切换）
abstract interface class WorkspaceShellExecutor {
  Future<WorkspaceExecResult> execute({
    required String workspaceRoot,
    required String command,
    String workingDir = '.',
    Duration timeout = const Duration(seconds: 60),
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
  });
}

/// 跨平台工作区终端执行服务：
/// - Windows：在隔离工作区目录内运行 PowerShell（强制 UTF-8 输出编码）
/// - macOS / Linux：在隔离工作区目录内运行 `/bin/sh -c`
/// - Android：经 [AndroidProotService] 在无 Root PRoot + Ubuntu/Alpine 容器内执行
class PlatformWorkspaceShellService implements WorkspaceShellExecutor {
  PlatformWorkspaceShellService({AndroidProotService? prootService})
    : _prootService = prootService ?? AndroidProotService.instance;

  static const int maxOutputBytes = 256 * 1024;

  final AndroidProotService _prootService;

  @override
  Future<WorkspaceExecResult> execute({
    required String workspaceRoot,
    required String command,
    String workingDir = '.',
    Duration timeout = const Duration(seconds: 60),
    AndroidLinuxDistro androidDistro = AndroidLinuxDistro.ubuntu,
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
      return _prootService.exec(
        distro: androidDistro,
        command: command,
        workingDir: rel == '.' ? '' : rel,
        workspaceDir: workspaceRoot,
        timeout: timeout,
      );
    }

    return _executeDesktopShell(
      workingDirectory: resolvedDir,
      command: command,
      timeout: timeout,
    );
  }

  Future<WorkspaceExecResult> _executeDesktopShell({
    required String workingDirectory,
    required String command,
    required Duration timeout,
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

    final stopwatch = Stopwatch()..start();
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      runInShell: false,
    );

    final stdoutFuture = _readBoundedUtf8(process.stdout, maxOutputBytes);
    final stderrFuture = _readBoundedUtf8(process.stderr, maxOutputBytes);

    var timedOut = false;
    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      exitCode = -1;
    }

    final stdoutText = await stdoutFuture.timeout(
      const Duration(seconds: 3),
      onTimeout: () => '',
    );
    final stderrText = await stderrFuture.timeout(
      const Duration(seconds: 3),
      onTimeout: () => '',
    );
    stopwatch.stop();

    return WorkspaceExecResult(
      exitCode: exitCode,
      stdout: stdoutText,
      stderr: stderrText,
      timedOut: timedOut,
      durationMs: stopwatch.elapsedMilliseconds,
      workingDir: workingDirectory,
    );
  }

  static Future<String> _readBoundedUtf8(
    Stream<List<int>> stream,
    int maxBytes,
  ) async {
    final collected = <int>[];
    var truncated = false;
    await for (final chunk in stream) {
      final remaining = maxBytes - collected.length;
      if (remaining > 0) {
        if (chunk.length <= remaining) {
          collected.addAll(chunk);
        } else {
          collected.addAll(chunk.sublist(0, remaining));
          truncated = true;
        }
      } else {
        truncated = true;
      }
    }
    final text = utf8.decode(collected, allowMalformed: true);
    return truncated ? '$text\n...[输出已截断]...' : text;
  }
}

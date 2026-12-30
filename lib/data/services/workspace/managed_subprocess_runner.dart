import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:path/path.dart' as p;

/// 桌面端子进程取消令牌（支持外部主动中止正在执行的命令并清理整棵进程树）
class ManagedSubprocessCancellationToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessCancellationToken',
          operation: 'cancel',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

/// 受控桌面端子进程执行结果
class ManagedSubprocessResult {
  const ManagedSubprocessResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.timedOut,
    required this.cancelled,
    required this.durationMs,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
  final bool cancelled;
  final int durationMs;

  bool get isSuccess => !timedOut && !cancelled && exitCode == 0;
}

/// 跨桌面平台受控子进程执行器：
/// - 使用按操作系统收敛的环境变量白名单（`includeParentEnvironment: false`），杜绝宿主密钥泄露；
/// - 进程启动后立即关闭 `stdin`，避免读取标准输入的命令挂起至超时；
/// - 增量有界收集 `stdout`/`stderr`，超时或取消时保留已捕获的部分输出；
/// - 超时或取消时执行 OS 级整棵进程树清理（Windows `taskkill /T /F`，POSIX 进程组 + 子孙进程 `SIGKILL`）。
abstract final class ManagedSubprocessRunner {
  static const int defaultMaxOutputBytes = 256 * 1024;
  static const String truncationNotice = '\n...[输出已截断]...';

  static const List<String> posixEnvAllowlist = <String>[
    'PATH',
    'HOME',
    'TMPDIR',
    'LANG',
    'LC_ALL',
    'TERM',
    'USER',
  ];

  static const List<String> windowsEnvAllowlist = <String>[
    'PATH',
    'SystemRoot',
    'COMSPEC',
    'PATHEXT',
    'WINDIR',
    'USERPROFILE',
    'TEMP',
    'TMP',
  ];

  /// 构造按操作系统收敛的安全环境变量映射（仅保留运行必需的基础键）。
  static Map<String, String> buildSafeEnvironment({
    Map<String, String>? hostEnv,
    bool? isWindows,
    Map<String, String>? extraEnv,
  }) {
    final source = hostEnv ?? Platform.environment;
    final win = isWindows ?? Platform.isWindows;
    final safe = <String, String>{};

    if (win) {
      final upperLookup = <String, MapEntry<String, String>>{};
      for (final entry in source.entries) {
        upperLookup.putIfAbsent(entry.key.toUpperCase(), () => entry);
      }
      for (final allowedKey in windowsEnvAllowlist) {
        final match = upperLookup[allowedKey.toUpperCase()];
        if (match != null) {
          safe[allowedKey] = match.value;
        }
      }
    } else {
      for (final allowedKey in posixEnvAllowlist) {
        final value = source[allowedKey];
        if (value != null) {
          safe[allowedKey] = value;
        }
      }
    }

    if (extraEnv != null) {
      safe.addAll(extraEnv);
    }
    return safe;
  }

  /// 运行桌面子进程并在超时或取消时终止整棵进程树。
  static Future<ManagedSubprocessResult> run({
    required String executable,
    required List<String> arguments,
    String? workingDirectory,
    required Duration timeout,
    int maxOutputBytes = defaultMaxOutputBytes,
    Map<String, String>? extraEnvironment,
    ManagedSubprocessCancellationToken? cancellationToken,
  }) async {
    if (cancellationToken?.isCancelled == true) {
      return const ManagedSubprocessResult(
        exitCode: -1,
        stdout: '',
        stderr: '',
        timedOut: false,
        cancelled: true,
        durationMs: 0,
      );
    }

    final safeEnv = buildSafeEnvironment(extraEnv: extraEnvironment);
    final launch = _prepareLaunchCommand(
      executable: executable,
      arguments: arguments,
      environment: safeEnv,
    );

    final stopwatch = Stopwatch()..start();
    final process = await Process.start(
      launch.executable,
      launch.arguments,
      workingDirectory: workingDirectory,
      environment: safeEnv,
      includeParentEnvironment: false,
      runInShell: false,
    );

    // 立即关闭 stdin，确保尝试读取标准输入的命令立刻收到 EOF 而非卡死至超时
    unawaited(
      process.stdin.close().catchError((Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'closeStdin',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );

    final stdoutCollector = _BoundedByteCollector(maxOutputBytes);
    final stderrCollector = _BoundedByteCollector(maxOutputBytes);
    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();

    final stdoutSub = process.stdout.listen(
      stdoutCollector.add,
      onDone: () {
        if (!stdoutDone.isCompleted) stdoutDone.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'readStdout',
          error: error,
          stackTrace: stackTrace,
        );
        if (!stdoutDone.isCompleted) stdoutDone.complete();
      },
      cancelOnError: false,
    );

    final stderrSub = process.stderr.listen(
      stderrCollector.add,
      onDone: () {
        if (!stderrDone.isCompleted) stderrDone.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'readStderr',
          error: error,
          stackTrace: stackTrace,
        );
        if (!stderrDone.isCompleted) stderrDone.complete();
      },
      cancelOnError: false,
    );

    var timedOut = false;
    var cancelled = false;
    int exitCode = -1;

    final outcome = Completer<int>();
    final timer = Timer(timeout, () {
      if (!outcome.isCompleted) {
        timedOut = true;
        outcome.complete(-1);
      }
    });

    final removeCancelListener = cancellationToken?.addListener(() {
      if (!outcome.isCompleted) {
        cancelled = true;
        outcome.complete(-1);
      }
    });

    unawaited(
      process.exitCode.then(
        (code) {
          if (!outcome.isCompleted) {
            outcome.complete(code);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          DiagnosticLogger.logError(
            scope: 'ManagedSubprocessRunner',
            operation: 'awaitExitCode',
            error: error,
            stackTrace: stackTrace,
          );
          if (!outcome.isCompleted) {
            outcome.complete(-1);
          }
        },
      ),
    );

    try {
      exitCode = await outcome.future;
    } finally {
      timer.cancel();
      removeCancelListener?.call();
    }

    if (timedOut || cancelled) {
      await _killProcessTree(
        process,
        usedProcessGroup: launch.usedProcessGroup,
      );
      await _drainOrCancel(
        stdoutSub,
        stdoutDone,
        const Duration(milliseconds: 250),
      );
      await _drainOrCancel(
        stderrSub,
        stderrDone,
        const Duration(milliseconds: 250),
      );
    } else {
      await _drainOrCancel(stdoutSub, stdoutDone, const Duration(seconds: 2));
      await _drainOrCancel(stderrSub, stderrDone, const Duration(seconds: 2));
    }

    stopwatch.stop();
    return ManagedSubprocessResult(
      exitCode: exitCode,
      stdout: stdoutCollector.toUtf8String(),
      stderr: stderrCollector.toUtf8String(),
      timedOut: timedOut,
      cancelled: cancelled,
      durationMs: stopwatch.elapsedMilliseconds,
    );
  }

  static ({String executable, List<String> arguments, bool usedProcessGroup})
  _prepareLaunchCommand({
    required String executable,
    required List<String> arguments,
    required Map<String, String> environment,
  }) {
    if (Platform.isWindows) {
      return (
        executable: executable,
        arguments: arguments,
        usedProcessGroup: false,
      );
    }
    const setsidPath = '/usr/bin/setsid';
    if (File(setsidPath).existsSync() &&
        _canResolveExecutable(executable, environment['PATH'])) {
      return (
        executable: setsidPath,
        arguments: <String>[executable, ...arguments],
        usedProcessGroup: true,
      );
    }
    return (
      executable: executable,
      arguments: arguments,
      usedProcessGroup: false,
    );
  }

  static bool _canResolveExecutable(String executable, String? pathEnv) {
    if (executable.contains('/')) {
      return File(executable).existsSync();
    }
    if (pathEnv == null || pathEnv.isEmpty) return false;
    for (final dir in pathEnv.split(':')) {
      if (dir.isEmpty) continue;
      if (File(p.join(dir, executable)).existsSync()) {
        return true;
      }
    }
    return false;
  }

  static Future<void> _drainOrCancel(
    StreamSubscription<List<int>> sub,
    Completer<void> done,
    Duration waitDuration,
  ) async {
    try {
      await done.future.timeout(waitDuration, onTimeout: () {});
    } finally {
      try {
        await sub.cancel();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'cancelStreamSubscription',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  static Future<void> _killProcessTree(
    Process process, {
    required bool usedProcessGroup,
  }) async {
    final pid = process.pid;
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', [
          '/T',
          '/F',
          '/PID',
          '$pid',
        ], runInShell: false).timeout(const Duration(seconds: 3));
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'taskkillTree',
          error: error,
          stackTrace: stackTrace,
        );
      }
      process.kill(ProcessSignal.sigkill);
      return;
    }

    // POSIX：优先向独立进程组发送 SIGKILL，同时兜底递归清理子孙进程
    if (usedProcessGroup) {
      try {
        await Process.run('kill', [
          '-9',
          '-$pid',
        ], runInShell: false).timeout(const Duration(seconds: 2));
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ManagedSubprocessRunner',
          operation: 'killProcessGroup',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    final descendants = await _collectPosixDescendants(pid);
    for (final childPid in descendants.reversed) {
      Process.killPid(childPid, ProcessSignal.sigkill);
    }
    process.kill(ProcessSignal.sigkill);
  }

  static Future<List<int>> _collectPosixDescendants(int rootPid) async {
    try {
      final res = await Process.run('ps', [
        '-eo',
        'pid=,ppid=',
      ], runInShell: false).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return const [];
      final childrenByParent = <int, List<int>>{};
      final lines = const LineSplitter().convert('${res.stdout}');
      for (final line in lines) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length < 2) continue;
        final pid = int.tryParse(parts[0]);
        final ppid = int.tryParse(parts[1]);
        if (pid == null || ppid == null) continue;
        childrenByParent.putIfAbsent(ppid, () => <int>[]).add(pid);
      }
      final result = <int>[];
      final queue = <int>[rootPid];
      final visited = <int>{rootPid};
      while (queue.isNotEmpty) {
        final current = queue.removeAt(0);
        final children = childrenByParent[current];
        if (children == null) continue;
        for (final child in children) {
          if (visited.add(child)) {
            result.add(child);
            queue.add(child);
          }
        }
      }
      return result;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ManagedSubprocessRunner',
        operation: 'collectPosixDescendants',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }
}

class _BoundedByteCollector {
  _BoundedByteCollector(this.maxBytes);

  final int maxBytes;
  final List<int> _bytes = <int>[];
  bool _truncated = false;

  void add(List<int> chunk) {
    if (chunk.isEmpty) return;
    final remaining = maxBytes - _bytes.length;
    if (remaining > 0) {
      if (chunk.length <= remaining) {
        _bytes.addAll(chunk);
      } else {
        _bytes.addAll(chunk.sublist(0, remaining));
        _truncated = true;
      }
    } else {
      _truncated = true;
    }
  }

  String toUtf8String() {
    final text = utf8.decode(_bytes, allowMalformed: true);
    return _truncated
        ? '$text${ManagedSubprocessRunner.truncationNotice}'
        : text;
  }
}

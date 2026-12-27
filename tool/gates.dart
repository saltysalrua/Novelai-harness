// 跨进程互斥的统一质量门禁入口 (dart run tool/gates.dart)
//
// 背景：多 Agent / 多 IDE 会话共用同一 worktree 时，两个全量 `flutter test`
// 并发执行会竞态共享 `.dart_tool/flutter_build` 内核产物并触发 Windows 文件锁
// 报错。本脚本用 [File.createSync] 的 `exclusive: true` (POSIX O_EXCL /
// Windows CREATE_NEW) 实现跨进程互斥锁，把所有门禁执行天然串行化——
// 即使两个 Agent 同时调用，后者也会自动排队等待，而非互相破坏。
//
// 用法：
//   dart run tool/gates.dart            # 全量门禁：format + dart analyze + flutter test + cloudflare
//   dart run tool/gates.dart format     # 仅格式与 lint 检查 (dart format + cloudflare worker check)
//   dart run tool/gates.dart analyze    # 仅静态检查
//   dart run tool/gates.dart self-check # 仅运行门禁词法器与规则自检
//   dart run tool/gates.dart test       # 仅全量测试
//   dart run tool/gates.dart test test/app_card_test.dart ...  # 指定测试文件
//   dart run tool/gates.dart cloudflare # 仅运行 Cloudflare Worker 同步服务测试
//
// 退出码：0 = 全绿；1 = 门禁未通过；2 = 等锁超时；130 = 收到中断信号退出。
import 'dart:async';
import 'dart:io';

import 'gates/lock.dart';
import 'gates/runner.dart';
import 'gates/self_check.dart';

Future<void> main(List<String> args) async {
  scriptStart = DateTime.now();
  final String mode = args.isNotEmpty ? args.first : 'all';

  await acquireLock();
  final heartbeat = startLockHeartbeat();
  final signalSubs = <StreamSubscription<ProcessSignal>>[];
  var cleanedUp = false;

  Future<void> cleanup() async {
    if (cleanedUp) return;
    cleanedUp = true;
    heartbeat.cancel();
    for (final sub in signalSubs) {
      await sub.cancel();
    }
    releaseLock();
  }

  void handleSignal(ProcessSignal signal) {
    stderr.writeln('\n[gates] 收到中断信号 (${signal.name})，正在终止子进程并释放门禁锁…');
    try {
      activeProcess?.kill();
    } catch (_) {}
    heartbeat.cancel();
    releaseLock();
    exit(130);
  }

  signalSubs.add(ProcessSignal.sigint.watch().listen(handleSignal));
  if (!Platform.isWindows) {
    signalSubs.add(ProcessSignal.sigterm.watch().listen(handleSignal));
  }

  int exitCode;
  try {
    switch (mode) {
      case 'all':
        final hasCloudflare = discoverCloudflareTestFiles().isNotEmpty;
        final totalGates = hasCloudflare ? 4 : 3;
        final okFormat = await runFormatGate(
          stepIndex: 1,
          totalGates: totalGates,
        );
        if (!okFormat) {
          exitCode = 1;
          break;
        }
        final okAnalyze = await runAnalyzeGate(
          stepIndex: 2,
          totalGates: totalGates,
        );
        if (!okAnalyze) {
          exitCode = 1;
          break;
        }
        final okTest = await runGate(
          '门禁 3/$totalGates · flutter test (全量)',
          'flutter',
          ['test'],
        );
        if (!okTest) {
          exitCode = 1;
          break;
        }
        if (hasCloudflare) {
          final okCf = await runCloudflareGate(
            '门禁 4/$totalGates · cloudflare worker test',
          );
          exitCode = okCf ? 0 : 1;
        } else {
          exitCode = 0;
        }
      case 'format':
        exitCode = await runFormatGate() ? 0 : 1;
      case 'analyze':
        exitCode = await runAnalyzeGate() ? 0 : 1;
      case 'self-check':
        exitCode = runGatesSelfCheck('门禁 · gates self-check', scriptStart)
            ? 0
            : 1;
      case 'test':
        exitCode =
            await runGate(
              '门禁 · flutter test${args.length > 1 ? ' (范围: ${args.skip(1).join(' ')})' : ' (全量)'}',
              'flutter',
              ['test', ...args.skip(1)],
            )
            ? 0
            : 1;
      case 'cloudflare':
        exitCode = await runCloudflareGate('门禁 · cloudflare worker test')
            ? 0
            : 1;
      default:
        stderr.writeln('未知模式: $mode');
        stderr.writeln(
          '用法: dart run tool/gates.dart [all|format|analyze|self-check|test [路径...]|cloudflare]',
        );
        exitCode = 1;
    }
  } finally {
    // 注意：exit() 不会执行 finally，因此锁的释放必须在 exit 之前完成
    await cleanup();
  }
  exit(exitCode);
}

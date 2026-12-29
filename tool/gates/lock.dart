import 'dart:async';
import 'dart:convert';
import 'dart:io';

const String kLockFilePath = '.dart_tool/gates.lock';

String? _resolvedLockFilePath;

File _activeLockFile() => File(_resolvedLockFilePath ?? kLockFilePath);

/// 锁持有超过该时长且无进展时视为陈旧锁 (进程崩溃残留)，自动抢占清除
const Duration kStaleLockThreshold = Duration(minutes: 20);

/// 等锁总超时：超时放弃并报错，避免无限悬挂
const Duration kLockWaitTimeout = Duration(minutes: 30);

/// 锁文件心跳续期间隔，避免超长测试被误判为陈旧锁
const Duration kLockHeartbeatInterval = Duration(seconds: 30);

Timer startLockHeartbeat() {
  return Timer.periodic(kLockHeartbeatInterval, (_) {
    try {
      final lockFile = _activeLockFile();
      if (lockFile.existsSync()) {
        lockFile.setLastModifiedSync(DateTime.now());
      }
    } catch (_) {}
  });
}

/// 原子获取跨进程互斥锁
///
/// 用 [File.createSync] 的 `exclusive: true` (POSIX O_EXCL / Windows
/// CREATE_NEW) 做原子独占创建；注意 Directory.createSync 对已存在目录
/// 静默成功，无独占语义，不可用作锁。
Future<void> acquireLock() async {
  final lockFile = File(kLockFilePath).absolute;
  _resolvedLockFilePath = lockFile.path;
  final stopwatch = Stopwatch()..start();
  DateTime lastNotice = DateTime.now();

  while (true) {
    try {
      lockFile.parent.createSync(recursive: true);
      // 原子独占：文件已存在时抛 FileSystemException
      lockFile.createSync(exclusive: true);
      lockFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'pid': pid,
          'acquiredAt': DateTime.now().toIso8601String(),
          'host': Platform.localHostname,
        }),
      );
      return;
    } on FileSystemException {
      // 已被其他进程持有：先判陈旧 (持有方崩溃残留)，再排队等待
      if (_isStaleLock(lockFile)) {
        stderr.writeln('[gates] 检测到陈旧锁 (持有方疑似已退出)，自动清除重试');
        _tryDelete(lockFile);
        continue;
      }
      if (stopwatch.elapsed > kLockWaitTimeout) {
        stderr.writeln(
          '[gates] 等待门禁锁超时 (${kLockWaitTimeout.inMinutes} 分钟)，放弃执行',
        );
        exit(2);
      }
      final now = DateTime.now();
      if (now.difference(lastNotice) >= const Duration(seconds: 15)) {
        final owner = _readLockOwner();
        stderr.writeln(
          '[gates] 门禁正被其他进程持有 (pid=${owner?['pid']} @ ${owner?['acquiredAt']})，排队等待中… '
          '已等 ${stopwatch.elapsed.inSeconds}s',
        );
        lastNotice = now;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
}

void releaseLock() {
  _tryDelete(_activeLockFile());
}

/// 锁文件超过阈值未更新则视为陈旧 (持有方崩溃残留)
bool _isStaleLock(File lockFile) {
  try {
    if (!lockFile.existsSync()) return false;
    final modified = lockFile.lastModifiedSync();
    return DateTime.now().difference(modified) > kStaleLockThreshold;
  } catch (_) {
    return false;
  }
}

Map<String, dynamic>? _readLockOwner() {
  try {
    return jsonDecode(_activeLockFile().readAsStringSync())
        as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

void _tryDelete(File f) {
  try {
    f.deleteSync();
  } catch (_) {
    // 删除失败 (另一进程恰好也在抢占) 交给下一轮循环重试
  }
}

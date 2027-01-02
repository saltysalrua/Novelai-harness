import 'dart:io';

/// 递归扫描目录下所有 `.dart` 文件，并按规范化 POSIX 路径升序排列。
List<File> listDartFilesSorted(Directory dir) {
  final files =
      dir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort(
          (a, b) =>
              normalizeRelPath(a.path).compareTo(normalizeRelPath(b.path)),
        );
  return files;
}

/// 将文件路径规范化为 POSIX 分隔符，并移除可选的根目录前缀。
String normalizeRelPath(String rawPath, {String? rootPrefix}) {
  final normalized = rawPath.replaceAll('\\', '/');
  if (rootPrefix != null && normalized.startsWith(rootPrefix)) {
    return normalized.substring(rootPrefix.length);
  }
  return normalized;
}

/// 对称精确棘轮（symmetric exact ratchet）比对结果。
class RatchetComparisonResult {
  const RatchetComparisonResult({
    required this.regressions,
    required this.staleEntries,
  });

  final List<String> regressions;
  final List<String> staleEntries;

  bool get hasFailures => regressions.isNotEmpty || staleEntries.isNotEmpty;
}

/// 统一执行对称精确棘轮检查：
/// - 实际命中 > 基线：记录为 [RatchetComparisonResult.regressions]；
/// - 实际命中 < 基线（含归零）：记录为 [RatchetComparisonResult.staleEntries]。
RatchetComparisonResult evaluateSymmetricRatchet({
  required Map<String, int> actualCounts,
  required Map<String, int> baseline,
  required String Function(String path, int actual, int allowed)
  formatRegression,
  required String Function(String path, int actual, int allowed) formatStale,
}) {
  final regressions = <String>[];
  final staleEntries = <String>[];

  final sortedActualPaths = actualCounts.keys.toList()..sort();
  for (final path in sortedActualPaths) {
    final actual = actualCounts[path]!;
    final allowed = baseline[path] ?? 0;
    if (actual > allowed) {
      regressions.add(formatRegression(path, actual, allowed));
    }
  }

  final sortedBaselinePaths = baseline.keys.toList()..sort();
  for (final path in sortedBaselinePaths) {
    final allowed = baseline[path]!;
    final actual = actualCounts[path] ?? 0;
    if (actual < allowed) {
      staleEntries.add(formatStale(path, actual, allowed));
    }
  }

  return RatchetComparisonResult(
    regressions: regressions,
    staleEntries: staleEntries,
  );
}

/// 统一的门禁横幅、计时与 PASS/FAIL 输出辅助。
class GateReporter {
  GateReporter(this.title, this.scriptStart, {this.emitOutput = true})
    : _elapsed = Stopwatch()..start() {
    if (emitOutput) {
      stdout.writeln('');
      stdout.writeln('━━━ $title ━━━');
    }
  }

  final String title;
  final DateTime scriptStart;
  final bool emitOutput;
  final Stopwatch _elapsed;

  String get elapsedSeconds =>
      (_elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);

  int get totalElapsedSeconds =>
      DateTime.now().difference(scriptStart).inSeconds;

  void info(String message) {
    if (emitOutput) {
      stdout.writeln(message);
    }
  }

  void error(String message) {
    if (emitOutput) {
      stderr.writeln(message);
    }
  }

  bool pass() {
    if (emitOutput) {
      stdout.writeln(
        '✅ PASS · $title · ${elapsedSeconds}s · 总耗时 ${totalElapsedSeconds}s',
      );
    }
    return true;
  }

  bool skip(String reason) {
    if (emitOutput) {
      stdout.writeln(
        '⏭️ SKIP · $title · ${elapsedSeconds}s · $reason · 总耗时 ${totalElapsedSeconds}s',
      );
    }
    return true;
  }

  bool fail([String? detail]) {
    if (emitOutput) {
      if (detail == null || detail.isEmpty) {
        stdout.writeln('❌ FAIL · $title');
      } else {
        stdout.writeln('❌ FAIL · $title · ${elapsedSeconds}s · $detail');
      }
    }
    return false;
  }
}

enum MissingBinaryDecision { fail, skip }

/// 决定本地缺少 `gitleaks` 时的策略：
/// - 默认 fail-closed 阻断提交/推送；
/// - `GATES_REQUIRE_GITLEAKS=1` 始终优先级最高并阻断；
/// - 仅在未设置 `GATES_REQUIRE_GITLEAKS=1` 且显式设置
///   `GATES_ALLOW_MISSING_GITLEAKS=1` 时允许跳过并输出 SKIP。
MissingBinaryDecision resolveMissingGitleaksPolicy(
  Map<String, String> environment,
) {
  if (environment['GATES_REQUIRE_GITLEAKS'] == '1') {
    return MissingBinaryDecision.fail;
  }
  if (environment['GATES_ALLOW_MISSING_GITLEAKS'] == '1') {
    return MissingBinaryDecision.skip;
  }
  return MissingBinaryDecision.fail;
}

/// 决定本地缺少 `workflow-lint` 工具时的策略：
/// - 默认 fail-closed 阻断提交/推送；
/// - `GATES_REQUIRE_WORKFLOW_LINT=1` 始终优先级最高并阻断；
/// - 仅在未设置 `GATES_REQUIRE_WORKFLOW_LINT=1` 且显式设置
///   `GATES_ALLOW_MISSING_WORKFLOW_LINT=1` 时允许跳过缺失工具并仅运行已安装子检查。
MissingBinaryDecision resolveMissingWorkflowLintPolicy(
  Map<String, String> environment,
) {
  if (environment['GATES_REQUIRE_WORKFLOW_LINT'] == '1') {
    return MissingBinaryDecision.fail;
  }
  if (environment['GATES_ALLOW_MISSING_WORKFLOW_LINT'] == '1') {
    return MissingBinaryDecision.skip;
  }
  return MissingBinaryDecision.fail;
}

const List<String> kAllowlistedFlutterDeprecationSymbols = [
  "'package:flutter/material.dart'",
  "'GlobalMaterialLocalizations'",
  "'GlobalCupertinoLocalizations'",
];

bool isAllowlistedFlutterDeprecation({
  required String severity,
  required String errorCode,
  required String message,
}) {
  if (severity.toUpperCase() != 'INFO' ||
      errorCode.toUpperCase() != 'DEPRECATED_MEMBER_USE') {
    return false;
  }
  return kAllowlistedFlutterDeprecationSymbols.any(message.contains);
}

/// 逐字节比对两个文件是否均存在且内容完全一致。
bool filesHaveIdenticalBytes(File a, File b) {
  if (!a.existsSync() || !b.existsSync()) return false;
  final bytesA = a.readAsBytesSync();
  final bytesB = b.readAsBytesSync();
  if (bytesA.length != bytesB.length) return false;
  for (var i = 0; i < bytesA.length; i++) {
    if (bytesA[i] != bytesB[i]) return false;
  }
  return true;
}

/// 解析 pre-commit 暂存区快照中的 `.gitleaks.toml` 路径；
/// 若暂存区快照中不存在该文件，则回退到 [fallbackConfigPath]（fail-closed 避免绕过扫描）。
String resolveStagedGitleaksConfigPath({
  required String snapshotRoot,
  String fallbackConfigPath = '.gitleaks.toml',
}) {
  final stagedConfig = File(
    '$snapshotRoot${Platform.pathSeparator}.gitleaks.toml',
  );
  if (stagedConfig.existsSync()) {
    return stagedConfig.path;
  }
  return fallbackConfigPath;
}

typedef GitSyncRunner = ProcessResult Function(List<String> args);

/// 从指定提交 [commitSha] 中提取 `.gitleaks.toml` 到 [tempDir] 并返回文件路径；
/// 若该提交不包含 `.gitleaks.toml`，则回退到 [fallbackConfigPath]（fail-closed 避免绕过扫描）；
/// 若提交存在 `.gitleaks.toml` 但 `git show` 失败，则抛出 [StateError] 阻断推送。
String resolveCommitGitleaksConfigPath({
  required String commitSha,
  required Directory tempDir,
  String fallbackConfigPath = '.gitleaks.toml',
  GitSyncRunner? runGitSync,
}) {
  final git =
      runGitSync ?? ((List<String> args) => Process.runSync('git', args));
  final blobSpec = '$commitSha:.gitleaks.toml';
  final existsRes = git(['cat-file', '-e', blobSpec]);
  if (existsRes.exitCode != 0) {
    return fallbackConfigPath;
  }
  final showRes = git(['show', blobSpec]);
  if (showRes.exitCode != 0) {
    final err = showRes.stderr.toString().trim();
    throw StateError(
      '无法读取提交 $commitSha 的 .gitleaks.toml'
      '${err.isEmpty ? '（退出码 ${showRes.exitCode}）' : ': $err'}',
    );
  }
  final extracted = File(
    '${tempDir.path}${Platform.pathSeparator}.gitleaks.toml',
  );
  extracted.writeAsStringSync(showRes.stdout.toString());
  return extracted.path;
}

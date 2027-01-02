import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'gate_utils.dart';
import 'self_check.dart';
import 'static_gates.dart';

const String kCloudflareDir = 'cloudflare/prompt-library-sync';
const String kCloudflarePackageJsonRelPath = 'package.json';
const String kCloudflarePackageLockRelPath = 'package-lock.json';
const String kCloudflareTestDirRelPath = 'test';
const String kWorkflowLintScriptPath = 'tool/workflow_lint.py';
const List<String> kDartFormatTargets = ['lib', 'test', 'tool'];

String _cloudflareNodeBinPath(String baseDir, String binName) =>
    '$baseDir/node_modules/.bin/${Platform.isWindows ? '$binName.cmd' : binName}';

String get _cloudflareBiomeBinPath =>
    _cloudflareNodeBinPath(kCloudflareDir, 'biome');

DateTime scriptStart = DateTime.now();
Process? activeProcess;
Directory? _activeSnapshotDir;
String? _activeOriginalCwd;

/// 在正常结束或收到中断信号时恢复工作目录并删除临时快照目录。
void cleanupActiveSnapshot() {
  final originalCwd = _activeOriginalCwd;
  _activeOriginalCwd = null;
  if (originalCwd != null) {
    try {
      Directory.current = originalCwd;
    } on FileSystemException catch (e) {
      stderr.writeln('[gates] 警告：恢复工作目录 $originalCwd 失败: $e');
    }
  }
  final snapshotDir = _activeSnapshotDir;
  _activeSnapshotDir = null;
  if (snapshotDir != null) {
    try {
      if (snapshotDir.existsSync()) {
        snapshotDir.deleteSync(recursive: true);
      }
    } on FileSystemException catch (e) {
      stderr.writeln('[gates] 警告：清理临时快照目录 ${snapshotDir.path} 失败: $e');
    }
  }
}

Future<bool> runFormatGate({int? stepIndex, int? totalGates}) async {
  final hasCloudflarePkg = File(
    '$kCloudflareDir/$kCloudflarePackageJsonRelPath',
  ).existsSync();
  final dartTitle = switch ((stepIndex, totalGates, hasCloudflarePkg)) {
    (final int idx, final int total, true) => '门禁 ${idx}a/$total · dart format',
    (final int idx, final int total, false) => '门禁 $idx/$total · dart format',
    (_, _, true) => '门禁 1/2 · dart format',
    (_, _, false) => '门禁 · dart format',
  };
  final okDart = await runGate(dartTitle, 'dart', [
    'format',
    '--output=none',
    '--set-exit-if-changed',
    ...kDartFormatTargets,
  ]);
  if (!okDart) return false;
  if (!hasCloudflarePkg) return true;

  final cfTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}b/$total · cloudflare worker check',
    _ => '门禁 2/2 · cloudflare worker check',
  };
  final biomeBin = File(_cloudflareBiomeBinPath);
  if (!biomeBin.existsSync()) {
    stdout.writeln('');
    stdout.writeln('━━━ $cfTitle ━━━');
    stderr.writeln('[gates] 未检测到本地 Biome 可执行文件 (${biomeBin.path})。');
    stderr.writeln('[gates] 请先在 $kCloudflareDir 目录安装依赖后再运行格式门禁：');
    stderr.writeln('        cd $kCloudflareDir && npm ci');
    stdout.writeln('❌ FAIL · $cfTitle · 缺少本地 Biome 依赖');
    return false;
  }
  return runGate(cfTitle, 'npm', const [
    'run',
    'check',
  ], workingDirectory: kCloudflareDir);
}

Future<bool> runAnalyzeGate({int? stepIndex, int? totalGates}) async {
  final selfCheckTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}a/$total · gates self-check',
    _ => '门禁 1/19 · gates self-check',
  };
  final okSelfCheck = runGatesSelfCheck(selfCheckTitle, scriptStart);
  if (!okSelfCheck) return false;

  final analyzeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}b/$total · dart analyze',
    _ => '门禁 2/19 · dart analyze',
  };
  final okAnalyze = await runDartAnalyzeGate(analyzeTitle);
  if (!okAnalyze) return false;

  final emptyCatchTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}c/$total · empty catch gate',
    _ => '门禁 3/19 · empty catch gate',
  };
  final okEmptyCatch = runEmptyCatchGate(emptyCatchTitle, scriptStart);
  if (!okEmptyCatch) return false;

  final boundaryTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}d/$total · MVVM layer boundary',
    _ => '门禁 4/19 · MVVM layer boundary',
  };
  final okBoundary = runLayerBoundaryGate(boundaryTitle, scriptStart);
  if (!okBoundary) return false;

  final radiusTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}e/$total · AppRadius token guard',
    _ => '门禁 5/19 · AppRadius token guard',
  };
  final okRadius = runAppRadiusTokenGate(radiusTitle, scriptStart);
  if (!okRadius) return false;

  final spacingTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}f/$total · AppSpacing token guard',
    _ => '门禁 6/19 · AppSpacing token guard',
  };
  final okSpacing = runAppSpacingTokenGate(spacingTitle, scriptStart);
  if (!okSpacing) return false;

  final opacityTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}g/$total · AppOpacity token guard',
    _ => '门禁 7/19 · AppOpacity token guard',
  };
  final okOpacity = runAppOpacityTokenGate(opacityTitle, scriptStart);
  if (!okOpacity) return false;

  final motionTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}h/$total · AppMotion token guard',
    _ => '门禁 8/19 · AppMotion token guard',
  };
  final okMotion = runAppMotionTokenGate(motionTitle, scriptStart);
  if (!okMotion) return false;

  final monoTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}i/$total · monospace token guard',
    _ => '门禁 9/19 · monospace token guard',
  };
  final okMono = runMonospaceTokenGate(monoTitle, scriptStart);
  if (!okMono) return false;

  final l10nTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}j/$total · l10n hygiene guard',
    _ => '门禁 10/19 · l10n hygiene guard',
  };
  final okL10n = runL10nHygieneGate(l10nTitle, scriptStart);
  if (!okL10n) return false;

  final debugPrintTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}k/$total · debugPrint guard',
    _ => '门禁 11/19 · debugPrint guard',
  };
  final okDebugPrint = runDebugPrintGate(debugPrintTitle, scriptStart);
  if (!okDebugPrint) return false;

  final rawColorTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}l/$total · raw Color literal guard',
    _ => '门禁 12/19 · raw Color literal guard',
  };
  final okRawColor = runRawColorLiteralGate(rawColorTitle, scriptStart);
  if (!okRawColor) return false;

  final uiChromeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}m/$total · UI shadow & brightness guard',
    _ => '门禁 13/19 · UI shadow & brightness guard',
  };
  final okUiChrome = runUiChromeTokenGate(uiChromeTitle, scriptStart);
  if (!okUiChrome) return false;

  final uiTokenTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}n/$total · UI haptics & tooltip token guard',
    _ => '门禁 14/19 · UI haptics & tooltip token guard',
  };
  final okUiToken = runUiHapticsAndTooltipTokenGate(uiTokenTitle, scriptStart);
  if (!okUiToken) return false;

  final rawCastTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}o/$total · raw collection cast guard',
    _ => '门禁 15/19 · raw collection cast guard',
  };
  final okRawCast = runRawCollectionCastGate(rawCastTitle, scriptStart);
  if (!okRawCast) return false;

  final dataNumericCastTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}p/$total · data numeric cast guard',
    _ => '门禁 16/19 · data numeric cast guard',
  };
  final okDataNumericCast = runDataNumericCastGate(
    dataNumericCastTitle,
    scriptStart,
  );
  if (!okDataNumericCast) return false;

  final versionSyncTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}q/$total · about version sync guard',
    _ => '门禁 17/19 · about version sync guard',
  };
  final okAboutVersion = runAboutVersionSyncGate(versionSyncTitle, scriptStart);
  if (!okAboutVersion) return false;

  final workerSyncTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}r/$total · cloudflare worker asset sync guard',
    _ => '门禁 18/19 · cloudflare worker asset sync guard',
  };
  final okWorkerSync = runCloudflareWorkerSyncGate(
    workerSyncTitle,
    scriptStart,
  );
  if (!okWorkerSync) return false;

  final devStorySyncTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}s/$total · dev story registry sync guard',
    _ => '门禁 19/19 · dev story registry sync guard',
  };
  return runDevStoryRegistrySyncGate(devStorySyncTitle, scriptStart);
}

/// 运行 `dart analyze --format=machine`，阻断所有 ERROR / WARNING 以及除
/// Flutter 3.47 SDK 分包迁移白名单 `deprecated_member_use` 外的全部 INFO 诊断。
Future<bool> runDartAnalyzeGate(String title) async {
  final reporter = GateReporter(title, scriptStart);

  final process = await Process.start('dart', const [
    'analyze',
    '--format=machine',
  ], runInShell: true);
  activeProcess = process;
  final blockingDiagnostics = <String>[];
  var ignoredDeprecations = 0;
  final cwdPrefix = '${Directory.current.path.replaceAll('\\', '/')}/';

  try {
    const decoder = Utf8Codec(allowMalformed: true);
    await Future.wait<void>([
      process.stdout
          .transform(decoder.decoder)
          .transform(const LineSplitter())
          .forEach((line) {
            final trimmed = line.trim();
            if (trimmed.isEmpty) return;
            final parts = trimmed.split('|');
            if (parts.length < 8) {
              stdout.writeln(line);
              return;
            }
            final severity = parts[0].toUpperCase();
            final errorCode = parts[2].toUpperCase();
            final message = parts.sublist(7).join('|');
            if (isAllowlistedFlutterDeprecation(
              severity: severity,
              errorCode: errorCode,
              message: message,
            )) {
              ignoredDeprecations++;
              return;
            }
            final relFile = normalizeRelPath(parts[3], rootPrefix: cwdPrefix);
            final lineNo = parts[4];
            final colNo = parts[5];
            blockingDiagnostics.add(
              '${severity.toLowerCase()} • $message • $relFile:$lineNo:$colNo • ${errorCode.toLowerCase()}',
            );
          }),
      process.stderr
          .transform(decoder.decoder)
          .transform(const LineSplitter())
          .forEach(stderr.writeln),
    ]);
    final code = await process.exitCode;

    if (ignoredDeprecations > 0) {
      reporter.info(
        '[gates] 已忽略 $ignoredDeprecations 条 deprecated_member_use (info) 兼容提示。',
      );
    }

    if (blockingDiagnostics.isNotEmpty) {
      for (final diag in blockingDiagnostics) {
        reporter.error('  $diag');
      }
      return reporter.fail('${blockingDiagnostics.length} 处阻断诊断');
    }

    if (code != 0) {
      return reporter.fail('退出码 $code');
    }

    return reporter.pass();
  } finally {
    if (identical(activeProcess, process)) {
      activeProcess = null;
    }
  }
}

List<String> discoverCloudflareTestFiles({String baseDir = kCloudflareDir}) {
  final testDir = Directory('$baseDir/$kCloudflareTestDirRelPath');
  if (!testDir.existsSync()) return const [];
  final basePrefix = '${baseDir.replaceAll('\\', '/')}/';
  final files = <String>[];
  for (final entity in testDir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final normalized = entity.path.replaceAll('\\', '/');
    if (!normalized.endsWith('.test.mjs')) continue;
    final relPath = normalized.startsWith(basePrefix)
        ? normalized.substring(basePrefix.length)
        : normalized;
    files.add(relPath);
  }
  files.sort();
  return files;
}

Future<bool> runCloudflareGate(
  String title, {
  String workingDirectory = kCloudflareDir,
}) async {
  final wranglerBin = File(
    _cloudflareNodeBinPath(workingDirectory, 'wrangler'),
  );
  if (!wranglerBin.existsSync()) {
    final reporter = GateReporter('$title · bundle:check', scriptStart);
    reporter.error('[gates] 未检测到本地 Wrangler 可执行文件 (${wranglerBin.path})。');
    reporter.error('[gates] 请先在 $kCloudflareDir 目录安装依赖后再运行 Cloudflare 门禁：');
    reporter.error('        cd $kCloudflareDir && npm ci');
    return reporter.fail('缺少本地 Wrangler 依赖');
  }

  final okBundle = await runGate('$title · bundle:check', 'npm', const [
    'run',
    'bundle:check',
  ], workingDirectory: workingDirectory);
  if (!okBundle) return false;

  final testFiles = discoverCloudflareTestFiles(baseDir: workingDirectory);
  if (testFiles.isEmpty) {
    stdout.writeln(
      '❌ FAIL · $title · 未在 $workingDirectory/$kCloudflareTestDirRelPath 下找到任何 *.test.mjs 测试文件',
    );
    return false;
  }
  return runGate('$title · node --test', 'node', [
    '--test',
    ...testFiles,
  ], workingDirectory: workingDirectory);
}

String? _resolvePythonExecutable() {
  for (final candidate
      in Platform.isWindows
          ? const ['python', 'python3']
          : const ['python3', 'python']) {
    if (_isExecutableOnPath(candidate)) {
      return candidate;
    }
  }
  return null;
}

List<String> _findMissingWorkflowLintTools() {
  final missingTools = <String>[];
  if (!_isExecutableOnPath('actionlint')) {
    missingTools.add('actionlint');
  }
  if (!_isExecutableOnPath('shellcheck')) {
    missingTools.add('shellcheck');
  }
  if (_resolvePythonExecutable() == null) {
    missingTools.add('python3');
  }
  return missingTools;
}

List<String> _discoverToolPythonFiles(String baseDir) {
  final toolDir = Directory('$baseDir/tool');
  if (!toolDir.existsSync()) return const [];
  final files = <String>[];
  for (final entity in toolDir.listSync(recursive: false, followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    if (!name.endsWith('.py')) continue;
    files.add('tool/$name');
  }
  files.sort();
  return files;
}

Future<bool> runWorkflowLintGate({
  int? stepIndex,
  int? totalGates,
  String? workingDirectory,
  String? titleOverride,
}) async {
  final title =
      titleOverride ??
      switch ((stepIndex, totalGates)) {
        (final int idx, final int total) =>
          '门禁 $idx/$total · workflow & shell lint',
        _ => '门禁 · workflow & shell lint',
      };

  final hasActionlint = _isExecutableOnPath('actionlint');
  final hasShellcheck = _isExecutableOnPath('shellcheck');
  final pythonExe = _resolvePythonExecutable();
  final missingTools = _findMissingWorkflowLintTools();

  if (missingTools.isNotEmpty) {
    final reporter = GateReporter(title, scriptStart);
    final missingList = missingTools.join(', ');
    final policy = resolveMissingWorkflowLintPolicy(Platform.environment);
    if (policy == MissingBinaryDecision.fail) {
      reporter.error('[gates] 缺少工作流检查工具: $missingList，已阻断本次操作（fail-closed）。');
      reporter.error(
        '[gates] 安装指南: actionlint (https://github.com/rhysd/actionlint) / '
        'shellcheck (https://www.shellcheck.net/) / python3',
      );
      reporter.error(
        '[gates] 如确需在缺少工具的本地环境临时跳过缺失子检查，请显式设置 '
        'GATES_ALLOW_MISSING_WORKFLOW_LINT=1 (若同时设置 '
        'GATES_REQUIRE_WORKFLOW_LINT=1 仍将强制阻断)。',
      );
      return reporter.fail('缺少本地工具: $missingList');
    }
    reporter.info(
      '[gates] 未在 PATH 中检测到 $missingList，已按 '
      'GATES_ALLOW_MISSING_WORKFLOW_LINT=1 跳过缺失工具并仅运行已安装子检查。',
    );
    reporter.skip('缺少本地工具: $missingList (GATES_ALLOW_MISSING_WORKFLOW_LINT=1)');
  }

  final baseDir = workingDirectory ?? '.';
  if (hasActionlint && Directory('$baseDir/.github/workflows').existsSync()) {
    final okActionlint = await runGate(
      '$title · actionlint',
      'actionlint',
      const [],
      workingDirectory: workingDirectory,
      runInShell: false,
    );
    if (!okActionlint) return false;
  }

  final existingHookFiles = kTrackedHookFiles
      .where((relPath) => File('$baseDir/$relPath').existsSync())
      .toList();
  if (hasShellcheck && existingHookFiles.isNotEmpty) {
    final okHooks = await runGate(
      '$title · shellcheck (.githooks)',
      'shellcheck',
      existingHookFiles,
      workingDirectory: workingDirectory,
      runInShell: false,
    );
    if (!okHooks) return false;
  }

  if (pythonExe != null) {
    final toolPyFiles = _discoverToolPythonFiles(baseDir);
    if (toolPyFiles.isNotEmpty) {
      final okPyCompile = await runGate(
        '$title · python py_compile',
        pythonExe,
        ['-m', 'py_compile', ...toolPyFiles],
        workingDirectory: workingDirectory,
        runInShell: false,
      );
      if (!okPyCompile) return false;
    }

    if (toolPyFiles.any((path) => path.startsWith('tool/test_'))) {
      final okPyTests = await runGate(
        '$title · python unittest',
        pythonExe,
        const ['-m', 'unittest', 'discover', '-s', 'tool', '-p', 'test_*.py'],
        workingDirectory: workingDirectory,
        runInShell: false,
      );
      if (!okPyTests) return false;
    }

    if (File('$baseDir/$kWorkflowLintScriptPath').existsSync()) {
      if (hasShellcheck) {
        return runGate(
          '$title · composite actions',
          pythonExe,
          const [kWorkflowLintScriptPath],
          workingDirectory: workingDirectory,
          runInShell: false,
        );
      }
    } else if (Directory('$baseDir/.github/actions').existsSync()) {
      final reporter = GateReporter('$title · composite actions', scriptStart);
      reporter.error(
        '[gates] 未找到 $kWorkflowLintScriptPath，无法检查 .github/actions/ 下的 composite actions。',
      );
      return reporter.fail('缺少 $kWorkflowLintScriptPath');
    }
  }

  return true;
}

Future<bool> runWorkflowLintGateForCommit(
  String title,
  String commitSha,
) async {
  final missingTools = _findMissingWorkflowLintTools();
  if (missingTools.isNotEmpty) {
    final policy = resolveMissingWorkflowLintPolicy(Platform.environment);
    if (policy == MissingBinaryDecision.fail || missingTools.length == 3) {
      return runWorkflowLintGate(titleOverride: title);
    }
  }

  final shortSha = _shortSha(commitSha);
  final lsResult = _runGitSync([
    'ls-tree',
    '-r',
    '--name-only',
    commitSha,
    '--',
    '.github',
    '.githooks',
    'tool',
  ]);
  if (lsResult.exitCode != 0) {
    final reporter = GateReporter(title, scriptStart);
    reporter.error('[gates] 无法枚举提交 $shortSha 中的工作流与钩子文件，已阻止推送以避免误报通过。');
    final err = lsResult.stderr.toString().trim();
    if (err.isNotEmpty) reporter.error(err);
    return reporter.fail('git ls-tree 失败');
  }

  final files = const LineSplitter()
      .convert(lsResult.stdout.toString())
      .map((line) => line.trim())
      .where(
        (line) =>
            line.startsWith('.github/') ||
            line.startsWith('.githooks/') ||
            (line.startsWith('tool/') && line.endsWith('.py')),
      )
      .toList();
  if (files.isEmpty) {
    final reporter = GateReporter(title, scriptStart);
    reporter.info(
      '[gates] 提交 $shortSha 中不包含 .github/.githooks/tool/*.py 文件，已跳过。',
    );
    return reporter.pass();
  }

  final tmpDir = Directory.systemTemp.createTempSync('novelai_gates_wf_');
  try {
    final indexFile = '${tmpDir.path}${Platform.pathSeparator}index';
    final snapshotDir = '${tmpDir.path}${Platform.pathSeparator}snapshot';
    Directory(snapshotDir).createSync(recursive: true);
    final env = <String, String>{
      ...Platform.environment,
      'GIT_INDEX_FILE': indexFile,
    };

    final readTreeResult = _runGitSync([
      'read-tree',
      commitSha,
    ], environment: env);
    if (readTreeResult.exitCode != 0) {
      final reporter = GateReporter(title, scriptStart);
      reporter.error('[gates] 无法读取提交 $shortSha 的工作流树对象，已阻止推送以避免误报通过。');
      final err = readTreeResult.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('git read-tree 失败');
    }

    final prefix = '${snapshotDir.replaceAll('\\', '/')}/';
    final checkoutResult = _runGitSync([
      'checkout-index',
      '-f',
      '--prefix=$prefix',
      '--',
      ...files,
    ], environment: env);
    if (checkoutResult.exitCode != 0) {
      final reporter = GateReporter(title, scriptStart);
      reporter.error('[gates] 无法导出提交 $shortSha 的工作流快照，已阻止推送以避免误报通过。');
      final err = checkoutResult.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('git checkout-index 失败');
    }

    // 为 actionlint 提供仓库根目录锚点，避免向上搜索到宿主目录或其他仓库。
    Directory('$snapshotDir${Platform.pathSeparator}.git').createSync();

    return await runWorkflowLintGate(
      titleOverride: title,
      workingDirectory: snapshotDir,
    );
  } finally {
    try {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    } on FileSystemException catch (e) {
      stderr.writeln('[gates] 警告：清理临时目录 ${tmpDir.path} 失败: $e');
    }
  }
}

const List<String> kTrackedHookFiles = [
  '.githooks/pre-commit',
  '.githooks/pre-push',
];

Future<bool> runInstallHooks() async {
  final reporter = GateReporter('安装 Git hooks (.githooks)', scriptStart);

  for (final hookPath in kTrackedHookFiles) {
    if (!File(hookPath).existsSync()) {
      reporter.error('[gates] 缺少受版本控制的钩子脚本: $hookPath');
      return reporter.fail('缺少钩子脚本');
    }
  }

  final configResult = await Process.run('git', const [
    'config',
    'core.hooksPath',
    '.githooks',
  ], runInShell: true);
  if (configResult.exitCode != 0) {
    final err = configResult.stderr.toString().trim();
    if (err.isNotEmpty) {
      reporter.error(err);
    }
    return reporter.fail('git config core.hooksPath 失败');
  }

  if (!Platform.isWindows) {
    final chmodResult = await Process.run('chmod', [
      '+x',
      ...kTrackedHookFiles,
    ], runInShell: true);
    if (chmodResult.exitCode != 0) {
      final err = chmodResult.stderr.toString().trim();
      if (err.isNotEmpty) {
        reporter.error(err);
      }
      return reporter.fail('设置钩子脚本可执行权限失败');
    }
  }

  reporter.info('[gates] 已配置 core.hooksPath = .githooks');
  reporter.info(
    '[gates] pre-commit: 在隔离暂存区快照中执行 format + analyze，并执行 staged gitleaks (受 .dart_tool/gates.lock 保护)',
  );
  reporter.info(
    '[gates] pre-push: 按需执行 cloudflare worker (check + bundle:check + test)、workflow-lint 与 gitleaks 提交扫描',
  );
  return reporter.pass();
}

bool _isExecutableOnPath(String executable) {
  final locator = Platform.isWindows ? 'where' : 'which';
  final result = Process.runSync(locator, [executable], runInShell: true);
  return result.exitCode == 0;
}

class PushRefUpdate {
  const PushRefUpdate({
    required this.localRef,
    required this.localSha,
    required this.remoteRef,
    required this.remoteSha,
  });

  final String localRef;
  final String localSha;
  final String remoteRef;
  final String remoteSha;
}

final RegExp _zeroOidPattern = RegExp(r'^0+$');

bool _isZeroOid(String sha) => _zeroOidPattern.hasMatch(sha);

String _shortSha(String sha) => sha.length >= 7 ? sha.substring(0, 7) : sha;

ProcessResult _runGitSync(
  List<String> args, {
  Map<String, String>? environment,
}) {
  return Process.runSync('git', args, environment: environment);
}

List<PushRefUpdate> _parsePrePushStdin(String rawInput) {
  final updates = <PushRefUpdate>[];
  for (final rawLine in const LineSplitter().convert(rawInput)) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) continue;
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length != 4) {
      throw FormatException('无法解析 git pre-push 标准输入行: "$trimmed"');
    }
    updates.add(
      PushRefUpdate(
        localRef: parts[0],
        localSha: parts[1],
        remoteRef: parts[2],
        remoteSha: parts[3],
      ),
    );
  }
  return updates;
}

List<PushRefUpdate>? _resolveInteractivePushUpdates(GateReporter reporter) {
  final headResult = _runGitSync(const ['rev-parse', '--verify', 'HEAD']);
  if (headResult.exitCode != 0) {
    reporter.error('[gates] 无法解析当前 HEAD 提交，无法执行 pre-push 校验。');
    final err = headResult.stderr.toString().trim();
    if (err.isNotEmpty) reporter.error(err);
    return null;
  }
  final headSha = headResult.stdout.toString().trim();
  const zeroSha = '0000000000000000000000000000000000000000';

  for (final upstreamRef in const ['@{u}', 'origin/master']) {
    final upResult = _runGitSync(['rev-parse', '--verify', upstreamRef]);
    if (upResult.exitCode == 0) {
      return [
        PushRefUpdate(
          localRef: 'HEAD',
          localSha: headSha,
          remoteRef: upstreamRef,
          remoteSha: upResult.stdout.toString().trim(),
        ),
      ];
    }
  }
  return [
    PushRefUpdate(
      localRef: 'HEAD',
      localSha: headSha,
      remoteRef: 'refs/heads/HEAD',
      remoteSha: zeroSha,
    ),
  ];
}

String _resolveRemoteExclusionArg(String? remoteName) {
  if (remoteName != null && remoteName.isNotEmpty) {
    final check = _runGitSync(['remote', 'get-url', remoteName]);
    if (check.exitCode == 0) {
      return '--remotes=$remoteName';
    }
  }
  return '--remotes';
}

bool _linkDirectorySync(Directory source, String targetPath) {
  final absoluteSource = source.absolute.path;
  if (Platform.isWindows) {
    final res = Process.runSync('cmd', [
      '/c',
      'mklink',
      '/J',
      targetPath,
      absoluteSource,
    ], runInShell: false);
    if (res.exitCode == 0) return true;
  }
  Link(targetPath).createSync(absoluteSource);
  return true;
}

bool _bridgePackageConfigSync({
  required String repoRoot,
  required String snapshotRoot,
  required GateReporter reporter,
}) {
  final srcConfig = File('$repoRoot/.dart_tool/package_config.json');
  if (!srcConfig.existsSync()) {
    reporter.error(
      '[gates] 未找到 ${srcConfig.path}，无法在隔离快照中执行 dart analyze。请先运行 flutter pub get。',
    );
    return false;
  }

  final rawJson = srcConfig.readAsStringSync();
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map<String, dynamic>) {
    reporter.error('[gates] 无法解析 .dart_tool/package_config.json。');
    return false;
  }

  final srcDartToolUri = Directory('$repoRoot/.dart_tool').absolute.uri;
  final packages = decoded['packages'];
  if (packages is List<dynamic>) {
    for (final entry in packages) {
      if (entry is! Map<String, dynamic>) continue;
      final rootUri = entry['rootUri'];
      if (rootUri is! String) continue;
      if (rootUri == '../' || rootUri == '..') continue;
      final parsed = Uri.tryParse(rootUri);
      if (parsed != null && !parsed.hasScheme) {
        entry['rootUri'] = srcDartToolUri.resolveUri(parsed).toString();
      }
    }
  }

  final dstDartTool = Directory('$snapshotRoot/.dart_tool');
  dstDartTool.createSync(recursive: true);
  File('${dstDartTool.path}${Platform.pathSeparator}package_config.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(decoded));
  return true;
}

Future<bool> runPreCommitGate() async {
  final repoRoot = Directory.current.absolute.path;
  final tmpDir = Directory.systemTemp.createTempSync('novelai_gates_staged_');
  _activeSnapshotDir = tmpDir;
  _activeOriginalCwd = repoRoot;

  try {
    final prefix = '${tmpDir.path.replaceAll('\\', '/')}/';
    final checkoutResult = _runGitSync([
      'checkout-index',
      '-a',
      '-f',
      '--prefix=$prefix',
    ], environment: Platform.environment);
    if (checkoutResult.exitCode != 0) {
      final reporter = GateReporter('门禁 · pre-commit 导出暂存区快照', scriptStart);
      reporter.error('[gates] 无法导出当前 Git 暂存区快照，已阻止提交以避免误报通过。');
      final err = checkoutResult.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('git checkout-index 失败');
    }

    final bridgeReporter = GateReporter(
      '门禁 · pre-commit 桥接本地依赖',
      scriptStart,
      emitOutput: false,
    );
    if (!_bridgePackageConfigSync(
      repoRoot: repoRoot,
      snapshotRoot: tmpDir.path,
      reporter: bridgeReporter,
    )) {
      final reporter = GateReporter('门禁 · pre-commit 桥接本地依赖', scriptStart);
      reporter.error(
        '[gates] 无法桥接 .dart_tool/package_config.json，请先运行 flutter pub get。',
      );
      return reporter.fail('依赖元数据桥接失败');
    }

    final snapshotCfPkg = File(
      '${tmpDir.path}/$kCloudflareDir/$kCloudflarePackageJsonRelPath',
    );
    if (snapshotCfPkg.existsSync()) {
      final localLock = File(
        '$repoRoot/$kCloudflareDir/$kCloudflarePackageLockRelPath',
      );
      final snapshotLock = File(
        '${tmpDir.path}/$kCloudflareDir/$kCloudflarePackageLockRelPath',
      );
      final localNodeModules = Directory(
        '$repoRoot/$kCloudflareDir/node_modules',
      );
      final snapshotNodeModulesPath =
          '${tmpDir.path}${Platform.pathSeparator}$kCloudflareDir${Platform.pathSeparator}node_modules'
              .replaceAll('/', Platform.pathSeparator);
      if (localNodeModules.existsSync()) {
        if (!filesHaveIdenticalBytes(localLock, snapshotLock)) {
          final reporter = GateReporter('门禁 · pre-commit 桥接本地依赖', scriptStart);
          reporter.error(
            '[gates] 暂存区与工作区的 $kCloudflareDir/$kCloudflarePackageLockRelPath 不一致，拒绝复用本地 node_modules。',
          );
          reporter.error('[gates] 请先在 $kCloudflareDir 目录同步依赖后再提交：');
          reporter.error('        cd $kCloudflareDir && npm ci');
          return reporter.fail('Cloudflare package-lock.json 与本地依赖不一致');
        }
        try {
          _linkDirectorySync(localNodeModules, snapshotNodeModulesPath);
        } on FileSystemException catch (e) {
          final reporter = GateReporter('门禁 · pre-commit 桥接本地依赖', scriptStart);
          reporter.error('[gates] 无法桥接 $kCloudflareDir/node_modules: $e');
          return reporter.fail('Cloudflare node_modules 桥接失败');
        }
      }
    }

    final snapshotEntry = File(
      '${tmpDir.path}${Platform.pathSeparator}tool${Platform.pathSeparator}gates.dart',
    );
    if (!snapshotEntry.existsSync()) {
      final reporter = GateReporter('门禁 · pre-commit 校验暂存区门禁入口', scriptStart);
      reporter.error('[gates] 暂存区快照缺少 tool/gates.dart，无法执行暂存版门禁检查。');
      return reporter.fail('缺少暂存版 tool/gates.dart');
    }

    // 在独立 Dart 子进程中加载暂存区快照内的 tool/gates.dart format / analyze，
    // 确保暂存版的 runner/self_check/static_gates/baselines 全部生效且不会递归触发 pre-commit。
    final okFormat = await runGate(
      '门禁 1/3 · staged format (snapshot)',
      Platform.resolvedExecutable,
      const ['run', 'tool/gates.dart', 'format'],
      workingDirectory: tmpDir.path,
      runInShell: false,
    );
    if (!okFormat) return false;

    final okAnalyze = await runGate(
      '门禁 2/3 · staged analyze (snapshot)',
      Platform.resolvedExecutable,
      const ['run', 'tool/gates.dart', 'analyze'],
      workingDirectory: tmpDir.path,
      runInShell: false,
    );
    if (!okAnalyze) return false;

    final stagedGitleaksConfigPath = resolveStagedGitleaksConfigPath(
      snapshotRoot: tmpDir.path,
    );
    return await runSecretScanGate(
      stagedOnly: true,
      configPath: stagedGitleaksConfigPath,
      stepIndex: 3,
      totalGates: 3,
    );
  } finally {
    cleanupActiveSnapshot();
  }
}

Future<bool> runCloudflareGateForCommit(
  String title,
  String commitSha, {
  bool checkWorkerAssetSync = false,
}) async {
  final shortSha = _shortSha(commitSha);
  final treeCheck = _runGitSync([
    'rev-parse',
    '--verify',
    '$commitSha:$kCloudflareDir',
  ]);
  if (treeCheck.exitCode != 0) {
    final reporter = GateReporter(title, scriptStart);
    reporter.error(
      '[gates] 提交 $shortSha 中未找到 $kCloudflareDir 目录，无法验证 Cloudflare Worker 测试，已阻止推送。',
    );
    final err = treeCheck.stderr.toString().trim();
    if (err.isNotEmpty) reporter.error(err);
    return reporter.fail('无法提取待推送提交的 Worker 目录');
  }

  final tmpDir = Directory.systemTemp.createTempSync('novelai_gates_cf_');
  try {
    final indexFile = '${tmpDir.path}${Platform.pathSeparator}index';
    final workerDir = '${tmpDir.path}${Platform.pathSeparator}worker';
    Directory(workerDir).createSync(recursive: true);
    final env = <String, String>{
      ...Platform.environment,
      'GIT_INDEX_FILE': indexFile,
    };

    final readTreeResult = _runGitSync([
      'read-tree',
      '$commitSha:$kCloudflareDir',
    ], environment: env);
    if (readTreeResult.exitCode != 0) {
      final reporter = GateReporter(title, scriptStart);
      reporter.error(
        '[gates] 无法读取提交 $shortSha 的 $kCloudflareDir 树对象，已阻止推送以避免误报通过。',
      );
      final err = readTreeResult.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('git read-tree 失败');
    }

    final prefix = '${workerDir.replaceAll('\\', '/')}/';
    final checkoutResult = _runGitSync([
      'checkout-index',
      '-a',
      '--prefix=$prefix',
    ], environment: env);
    if (checkoutResult.exitCode != 0) {
      final reporter = GateReporter(title, scriptStart);
      reporter.error(
        '[gates] 无法导出提交 $shortSha 的 $kCloudflareDir 快照，已阻止推送以避免误报通过。',
      );
      final err = checkoutResult.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('git checkout-index 失败');
    }

    final localLock = File('$kCloudflareDir/$kCloudflarePackageLockRelPath');
    final snapshotLock = File('$workerDir/$kCloudflarePackageLockRelPath');
    final localNodeModules = Directory('$kCloudflareDir/node_modules');
    if (localNodeModules.existsSync() &&
        filesHaveIdenticalBytes(localLock, snapshotLock)) {
      try {
        _linkDirectorySync(
          localNodeModules,
          '$workerDir${Platform.pathSeparator}node_modules',
        );
      } on FileSystemException catch (e) {
        final reporter = GateReporter(title, scriptStart);
        reporter.error('[gates] 无法复用本地 $kCloudflareDir/node_modules: $e');
        return reporter.fail('Cloudflare node_modules 桥接失败');
      }
    }

    final biomeBin = File(_cloudflareNodeBinPath(workerDir, 'biome'));
    if (!biomeBin.existsSync()) {
      final reporter = GateReporter('$title · check', scriptStart);
      reporter.error(
        '[gates] 待推送快照缺少可用的本地 Biome 依赖 (${biomeBin.path})，'
        '可能是本地未安装依赖或 package-lock.json 与待推送提交不一致。',
      );
      reporter.error('[gates] 请先在 $kCloudflareDir 目录同步依赖后再推送：');
      reporter.error('        cd $kCloudflareDir && npm ci');
      return reporter.fail('缺少匹配的本地 Worker 依赖');
    }

    final okCheck = await runGate('$title · npm run check', 'npm', const [
      'run',
      'check',
    ], workingDirectory: workerDir);
    if (!okCheck) return false;

    final okCloudflare = await runCloudflareGate(
      title,
      workingDirectory: workerDir,
    );
    if (!okCloudflare) return false;

    if (checkWorkerAssetSync) {
      final syncIndexFile = '${tmpDir.path}${Platform.pathSeparator}sync_index';
      final syncSnapshotDir =
          '${tmpDir.path}${Platform.pathSeparator}sync_snapshot';
      Directory(syncSnapshotDir).createSync(recursive: true);
      final syncEnv = <String, String>{
        ...Platform.environment,
        'GIT_INDEX_FILE': syncIndexFile,
      };

      final lsResult = _runGitSync([
        'ls-tree',
        '-r',
        '--name-only',
        commitSha,
        '--',
        '$kCloudflareDir/src',
        '$kCloudflareDir/wrangler.toml',
        'assets/cloudflare_worker',
        'lib/data/models/cloud_sync/cloudflare_worker_bundle.dart',
      ]);
      if (lsResult.exitCode != 0) {
        final reporter = GateReporter(
          '$title · worker asset sync',
          scriptStart,
        );
        reporter.error(
          '[gates] 无法枚举提交 $shortSha 中的 Cloudflare Worker 同步资产文件，已阻止推送以避免误报通过。',
        );
        final err = lsResult.stderr.toString().trim();
        if (err.isNotEmpty) reporter.error(err);
        return reporter.fail('git ls-tree 失败');
      }

      final syncFiles = const LineSplitter()
          .convert(lsResult.stdout.toString())
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();

      if (syncFiles.isNotEmpty) {
        final syncReadTree = _runGitSync([
          'read-tree',
          commitSha,
        ], environment: syncEnv);
        if (syncReadTree.exitCode != 0) {
          final reporter = GateReporter(
            '$title · worker asset sync',
            scriptStart,
          );
          reporter.error(
            '[gates] 无法读取提交 $shortSha 的树对象以校验 Worker 资产同步，已阻止推送以避免误报通过。',
          );
          final err = syncReadTree.stderr.toString().trim();
          if (err.isNotEmpty) reporter.error(err);
          return reporter.fail('git read-tree 失败');
        }

        final syncPrefix = '${syncSnapshotDir.replaceAll('\\', '/')}/';
        final syncCheckout = _runGitSync([
          'checkout-index',
          '-f',
          '--prefix=$syncPrefix',
          '--',
          ...syncFiles,
        ], environment: syncEnv);
        if (syncCheckout.exitCode != 0) {
          final reporter = GateReporter(
            '$title · worker asset sync',
            scriptStart,
          );
          reporter.error(
            '[gates] 无法导出提交 $shortSha 的 Worker 资产同步快照，已阻止推送以避免误报通过。',
          );
          final err = syncCheckout.stderr.toString().trim();
          if (err.isNotEmpty) reporter.error(err);
          return reporter.fail('git checkout-index 失败');
        }
      }

      return runCloudflareWorkerSyncGate(
        '$title · worker asset sync',
        scriptStart,
        rootDir: syncSnapshotDir,
      );
    }

    return true;
  } finally {
    try {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    } on FileSystemException catch (e) {
      stderr.writeln('[gates] 警告：清理临时目录 ${tmpDir.path} 失败: $e');
    }
  }
}

Future<bool> runSecretScanGate({
  required bool stagedOnly,
  List<String>? logOptsList,
  String configPath = '.gitleaks.toml',
  int? stepIndex,
  int? totalGates,
}) async {
  final title = switch ((stepIndex, totalGates, stagedOnly)) {
    (final int idx, final int total, true) =>
      '门禁 $idx/$total · secret scan (gitleaks staged)',
    (final int idx, final int total, false) =>
      '门禁 $idx/$total · secret scan (gitleaks)',
    (_, _, true) => '门禁 · secret scan (gitleaks staged)',
    (_, _, false) => '门禁 · secret scan (gitleaks)',
  };

  if (!_isExecutableOnPath('gitleaks')) {
    final reporter = GateReporter(title, scriptStart);
    final policy = resolveMissingGitleaksPolicy(Platform.environment);
    if (policy == MissingBinaryDecision.skip) {
      reporter.info(
        '[gates] 未在 PATH 中检测到 gitleaks，已按 GATES_ALLOW_MISSING_GITLEAKS=1 跳过本地密钥扫描。',
      );
      return reporter.skip('未安装 gitleaks (GATES_ALLOW_MISSING_GITLEAKS=1)');
    }
    reporter.error('[gates] 未在 PATH 中检测到 gitleaks，已阻断本次操作（fail-closed）。');
    reporter.error(
      '[gates] 安装指南: https://github.com/gitleaks/gitleaks#installing '
      '(macOS: brew install gitleaks / Windows: winget install Gitleaks.Gitleaks)',
    );
    reporter.error(
      '[gates] 如确需在无 gitleaks 的本地环境临时跳过，请显式设置 GATES_ALLOW_MISSING_GITLEAKS=1 '
      '(若同时设置 GATES_REQUIRE_GITLEAKS=1 仍将强制阻断)。',
    );
    return reporter.fail('未安装 gitleaks');
  }

  if (stagedOnly) {
    return runGate(title, 'gitleaks', [
      'git',
      '--staged',
      '--config',
      configPath,
      '--no-banner',
      '--redact',
    ], runInShell: false);
  }

  if (logOptsList == null || logOptsList.isEmpty) {
    return runGate(title, 'gitleaks', [
      'git',
      '--config',
      configPath,
      '--no-banner',
      '--redact',
    ], runInShell: false);
  }

  for (var i = 0; i < logOptsList.length; i++) {
    final logOpts = logOptsList[i];
    final rangeTitle = logOptsList.length == 1
        ? title
        : '$title (${i + 1}/${logOptsList.length})';
    final ok = await runGate(rangeTitle, 'gitleaks', [
      'git',
      '--config',
      configPath,
      '--no-banner',
      '--redact',
      '--log-opts=$logOpts',
    ], runInShell: false);
    if (!ok) return false;
  }
  return true;
}

Future<bool> runPrePushGate({String? remoteName}) async {
  final List<PushRefUpdate> updates;
  if (!stdin.hasTerminal) {
    final rawInput = await stdin
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    try {
      updates = _parsePrePushStdin(rawInput);
    } on FormatException catch (e) {
      final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
      reporter.error('[gates] ${e.message}');
      return reporter.fail('无法解析推送 ref 列表');
    }
  } else {
    final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
    final fallback = _resolveInteractivePushUpdates(reporter);
    if (fallback == null) {
      return reporter.fail('无法解析当前 HEAD');
    }
    updates = fallback;
  }

  final activeUpdates = updates.where((u) => !_isZeroOid(u.localSha)).toList();
  if (activeUpdates.isEmpty) {
    final reporter = GateReporter('门禁 · pre-push', scriptStart);
    reporter.info('[gates] 本次推送仅包含远程引用删除或无待推送提交，已跳过测试与密钥扫描。');
    return reporter.pass();
  }

  const cfPrefix = '$kCloudflareDir/';
  const cfSrcPrefix = '$kCloudflareDir/src/';
  const cfWranglerPath = '$kCloudflareDir/wrangler.toml';
  final remoteExclude = _resolveRemoteExclusionArg(remoteName);
  final cloudflareTargets = <String, List<String>>{};
  final cloudflareSyncCommits = <String>{};
  final workflowLintTargets = <String, List<String>>{};
  final secretScanTargets = <String, List<String>>{};

  for (final update in activeUpdates) {
    final commitRes = _runGitSync([
      'rev-parse',
      '--verify',
      '${update.localSha}^{commit}',
    ]);
    if (commitRes.exitCode != 0) {
      final typeRes = _runGitSync(['cat-file', '-t', update.localSha]);
      final objType = typeRes.exitCode == 0
          ? typeRes.stdout.toString().trim()
          : '';
      if (objType == 'blob' || objType == 'tree') {
        continue;
      }
      final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
      reporter.error(
        '[gates] 无法验证待推送对象 ${update.localRef} (${update.localSha})，已阻止推送以避免误报通过。',
      );
      final err = commitRes.stderr.toString().trim();
      if (err.isNotEmpty) reporter.error(err);
      return reporter.fail('待推送对象不可解析');
    }
    final localCommit = commitRes.stdout.toString().trim();

    final hasRemoteCommit =
        !_isZeroOid(update.remoteSha) &&
        _runGitSync(['cat-file', '-e', '${update.remoteSha}^{commit}'])
                .exitCode ==
            0;

    final List<String> changedFiles;
    if (hasRemoteCommit) {
      final diffRes = _runGitSync([
        'diff',
        '--no-renames',
        '--name-only',
        update.remoteSha,
        localCommit,
      ]);
      if (diffRes.exitCode != 0) {
        final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
        reporter.error(
          '[gates] 无法比较 ${update.remoteSha}..$localCommit (${update.localRef}) 的文件变更，已阻止推送。',
        );
        final err = diffRes.stderr.toString().trim();
        if (err.isNotEmpty) reporter.error(err);
        return reporter.fail('无法计算推送 diff');
      }
      changedFiles = const LineSplitter().convert(diffRes.stdout.toString());

      final newCommitsRes = _runGitSync([
        'rev-list',
        '-n',
        '1',
        '${update.remoteSha}..$localCommit',
      ]);
      if (newCommitsRes.exitCode != 0) {
        final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
        reporter.error(
          '[gates] 无法枚举 ${update.remoteSha}..$localCommit (${update.localRef}) 的新增提交，已阻止推送。',
        );
        return reporter.fail('无法计算推送提交列表');
      }
      if (newCommitsRes.stdout.toString().trim().isNotEmpty) {
        secretScanTargets
            .putIfAbsent(localCommit, () => <String>[])
            .add('${update.remoteSha}..$localCommit');
      }
    } else {
      final revListRes = _runGitSync([
        'rev-list',
        '-n',
        '1',
        localCommit,
        '--not',
        remoteExclude,
      ]);
      if (revListRes.exitCode != 0) {
        final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
        reporter.error(
          '[gates] 无法计算新分支 ${update.localRef} ($localCommit) 的待推送提交范围，已阻止推送。',
        );
        final err = revListRes.stderr.toString().trim();
        if (err.isNotEmpty) reporter.error(err);
        return reporter.fail('无法计算新分支提交范围');
      }
      if (revListRes.stdout.toString().trim().isEmpty) {
        continue;
      }

      final logRes = _runGitSync([
        'log',
        '--format=',
        '--name-only',
        '--root',
        '-m',
        '--first-parent',
        localCommit,
        '--not',
        remoteExclude,
      ]);
      if (logRes.exitCode != 0) {
        final reporter = GateReporter('门禁 · pre-push 解析待推送范围', scriptStart);
        reporter.error(
          '[gates] 无法读取新分支 ${update.localRef} ($localCommit) 的改动文件列表，已阻止推送。',
        );
        final err = logRes.stderr.toString().trim();
        if (err.isNotEmpty) reporter.error(err);
        return reporter.fail('无法读取新分支文件变更');
      }
      changedFiles = const LineSplitter().convert(logRes.stdout.toString());
      secretScanTargets
          .putIfAbsent(localCommit, () => <String>[])
          .add('$localCommit --not $remoteExclude');
    }

    final touchesCloudflare = changedFiles.any((line) {
      final trimmed = line.trim();
      return trimmed == kCloudflareDir || trimmed.startsWith(cfPrefix);
    });
    if (touchesCloudflare) {
      cloudflareTargets
          .putIfAbsent(localCommit, () => <String>[])
          .add(update.localRef);
      final touchesCloudflareSync = changedFiles.any((line) {
        final trimmed = line.trim();
        return trimmed.startsWith(cfSrcPrefix) || trimmed == cfWranglerPath;
      });
      if (touchesCloudflareSync) {
        cloudflareSyncCommits.add(localCommit);
      }
    }

    final touchesWorkflowOrHooks = changedFiles.any((line) {
      final trimmed = line.trim();
      return trimmed == '.github' ||
          trimmed.startsWith('.github/') ||
          trimmed == '.githooks' ||
          trimmed.startsWith('.githooks/') ||
          (trimmed.startsWith('tool/') && trimmed.endsWith('.py'));
    });
    if (touchesWorkflowOrHooks) {
      workflowLintTargets
          .putIfAbsent(localCommit, () => <String>[])
          .add(update.localRef);
    }
  }

  final totalGates =
      cloudflareTargets.length +
      workflowLintTargets.length +
      secretScanTargets.length;
  if (totalGates == 0) {
    final reporter = GateReporter('门禁 · pre-push', scriptStart);
    reporter.info('[gates] 待推送引用未包含新的提交，已跳过测试与密钥扫描。');
    return reporter.pass();
  }

  var stepIndex = 1;
  for (final entry in cloudflareTargets.entries) {
    final commitSha = entry.key;
    final refLabel = entry.value.join(', ');
    final okCf = await runCloudflareGateForCommit(
      '门禁 $stepIndex/$totalGates · cloudflare worker ($refLabel@${_shortSha(commitSha)})',
      commitSha,
      checkWorkerAssetSync: cloudflareSyncCommits.contains(commitSha),
    );
    if (!okCf) return false;
    stepIndex++;
  }

  for (final entry in workflowLintTargets.entries) {
    final commitSha = entry.key;
    final refLabel = entry.value.join(', ');
    final okWorkflowLint = await runWorkflowLintGateForCommit(
      '门禁 $stepIndex/$totalGates · workflow & shell lint ($refLabel@${_shortSha(commitSha)})',
      commitSha,
    );
    if (!okWorkflowLint) return false;
    stepIndex++;
  }

  for (final entry in secretScanTargets.entries) {
    final commitSha = entry.key;
    final ranges = entry.value;
    final tmpDir = Directory.systemTemp.createTempSync(
      'novelai_gates_gitleaks_',
    );
    try {
      final String configPath;
      try {
        configPath = resolveCommitGitleaksConfigPath(
          commitSha: commitSha,
          tempDir: tmpDir,
          runGitSync: _runGitSync,
        );
      } on StateError catch (e) {
        final reporter = GateReporter(
          '门禁 $stepIndex/$totalGates · secret scan (gitleaks @${_shortSha(commitSha)})',
          scriptStart,
        );
        reporter.error('[gates] ${e.message}');
        return reporter.fail('提取提交 .gitleaks.toml 失败');
      }
      final okSecrets = await runSecretScanGate(
        stagedOnly: false,
        logOptsList: ranges,
        configPath: configPath,
        stepIndex: stepIndex,
        totalGates: totalGates,
      );
      if (!okSecrets) return false;
      stepIndex++;
    } finally {
      try {
        if (tmpDir.existsSync()) {
          tmpDir.deleteSync(recursive: true);
        }
      } on FileSystemException catch (e) {
        stderr.writeln('[gates] 警告：清理临时目录 ${tmpDir.path} 失败: $e');
      }
    }
  }

  return true;
}

/// 顺序执行一道门禁并实时透传输出；返回是否通过
Future<bool> runGate(
  String title,
  String executable,
  List<String> args, {
  String? workingDirectory,
  bool runInShell = true,
}) async {
  final reporter = GateReporter(title, scriptStart);

  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    runInShell: runInShell,
  );
  activeProcess = process;
  try {
    const decoder = Utf8Codec(allowMalformed: true);
    await Future.wait<void>([
      process.stdout
          .transform(decoder.decoder)
          .transform(const LineSplitter())
          .forEach(stdout.writeln),
      process.stderr
          .transform(decoder.decoder)
          .transform(const LineSplitter())
          .forEach(stderr.writeln),
    ]);
    final code = await process.exitCode;

    return code == 0 ? reporter.pass() : reporter.fail('退出码 $code');
  } finally {
    if (identical(activeProcess, process)) {
      activeProcess = null;
    }
  }
}

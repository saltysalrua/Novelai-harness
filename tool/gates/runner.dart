import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'gate_utils.dart';
import 'static_gates.dart';

const String kCloudflareDir = 'cloudflare/prompt-library-sync';
const String kCloudflarePackageJsonRelPath = 'package.json';
const String kCloudflareTestDirRelPath = 'test';
const List<String> kDartFormatTargets = ['lib', 'test', 'tool'];

String get _cloudflareBiomeBinPath =>
    '$kCloudflareDir/node_modules/.bin/${Platform.isWindows ? 'biome.cmd' : 'biome'}';

DateTime scriptStart = DateTime.now();
Process? activeProcess;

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

Future<bool> runAnalyzeGate({int? stepIndex, int? totalGates}) async {
  final analyzeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}a/$total · dart analyze',
    _ => '门禁 1/12 · dart analyze',
  };
  final okAnalyze = await runDartAnalyzeGate(analyzeTitle);
  if (!okAnalyze) return false;

  final emptyCatchTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}b/$total · empty catch gate',
    _ => '门禁 2/12 · empty catch gate',
  };
  final okEmptyCatch = runEmptyCatchGate(emptyCatchTitle, scriptStart);
  if (!okEmptyCatch) return false;

  final boundaryTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}c/$total · MVVM layer boundary',
    _ => '门禁 3/12 · MVVM layer boundary',
  };
  final okBoundary = runLayerBoundaryGate(boundaryTitle, scriptStart);
  if (!okBoundary) return false;

  final radiusTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}d/$total · AppRadius token guard',
    _ => '门禁 4/12 · AppRadius token guard',
  };
  final okRadius = runAppRadiusTokenGate(radiusTitle, scriptStart);
  if (!okRadius) return false;

  final spacingTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}e/$total · AppSpacing token guard',
    _ => '门禁 5/12 · AppSpacing token guard',
  };
  final okSpacing = runAppSpacingTokenGate(spacingTitle, scriptStart);
  if (!okSpacing) return false;

  final monoTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}f/$total · monospace token guard',
    _ => '门禁 6/12 · monospace token guard',
  };
  final okMono = runMonospaceTokenGate(monoTitle, scriptStart);
  if (!okMono) return false;

  final l10nTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}g/$total · l10n hygiene guard',
    _ => '门禁 7/12 · l10n hygiene guard',
  };
  final okL10n = runL10nHygieneGate(l10nTitle, scriptStart);
  if (!okL10n) return false;

  final debugPrintTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}h/$total · debugPrint guard',
    _ => '门禁 8/12 · debugPrint guard',
  };
  final okDebugPrint = runDebugPrintGate(debugPrintTitle, scriptStart);
  if (!okDebugPrint) return false;

  final rawColorTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}i/$total · raw Color literal guard',
    _ => '门禁 9/12 · raw Color literal guard',
  };
  final okRawColor = runRawColorLiteralGate(rawColorTitle, scriptStart);
  if (!okRawColor) return false;

  final uiChromeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}j/$total · UI shadow & brightness guard',
    _ => '门禁 10/12 · UI shadow & brightness guard',
  };
  final okUiChrome = runUiChromeTokenGate(uiChromeTitle, scriptStart);
  if (!okUiChrome) return false;

  final uiTokenTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}k/$total · UI haptics & tooltip token guard',
    _ => '门禁 11/12 · UI haptics & tooltip token guard',
  };
  final okUiToken = runUiHapticsAndTooltipTokenGate(uiTokenTitle, scriptStart);
  if (!okUiToken) return false;

  final rawCastTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}l/$total · raw collection cast guard',
    _ => '门禁 12/12 · raw collection cast guard',
  };
  return runRawCollectionCastGate(rawCastTitle, scriptStart);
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
  final testFiles = discoverCloudflareTestFiles(baseDir: workingDirectory);
  if (testFiles.isEmpty) {
    stdout.writeln(
      '❌ FAIL · $title · 未在 $workingDirectory/$kCloudflareTestDirRelPath 下找到任何 *.test.mjs 测试文件',
    );
    return false;
  }
  return runGate(title, 'node', [
    '--test',
    ...testFiles,
  ], workingDirectory: workingDirectory);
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
    '[gates] pre-commit: 自动执行 format + analyze + staged gitleaks (受 .dart_tool/gates.lock 保护)',
  );
  reporter.info('[gates] pre-push: 按需执行 cloudflare worker 测试 + gitleaks 提交扫描');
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

Future<bool> runCloudflareGateForCommit(String title, String commitSha) async {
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

    return await runCloudflareGate(title, workingDirectory: workerDir);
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
    reporter.info('[gates] 未在 PATH 中检测到 gitleaks，已跳过本地密钥扫描。');
    reporter.info(
      '[gates] 安装指南: https://github.com/gitleaks/gitleaks#installing '
      '(macOS: brew install gitleaks / Windows: winget install Gitleaks.Gitleaks)',
    );
    reporter.info(
      '[gates] 如需在缺少 gitleaks 时阻断提交，请设置环境变量 GATES_REQUIRE_GITLEAKS=1。',
    );
    if (Platform.environment['GATES_REQUIRE_GITLEAKS'] == '1') {
      return reporter.fail('未安装 gitleaks 且已设置 GATES_REQUIRE_GITLEAKS=1');
    }
    return reporter.pass();
  }

  if (stagedOnly) {
    return runGate(title, 'gitleaks', const [
      'git',
      '--staged',
      '--config',
      '.gitleaks.toml',
      '--no-banner',
      '--redact',
    ], runInShell: false);
  }

  if (logOptsList == null || logOptsList.isEmpty) {
    return runGate(title, 'gitleaks', const [
      'git',
      '--config',
      '.gitleaks.toml',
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
      '.gitleaks.toml',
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
  final remoteExclude = _resolveRemoteExclusionArg(remoteName);
  final cloudflareTargets = <String, List<String>>{};
  final secretScanRanges = <String>[];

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
        _runGitSync([
              'cat-file',
              '-e',
              '${update.remoteSha}^{commit}',
            ]).exitCode ==
            0;

    final List<String> changedFiles;
    if (hasRemoteCommit) {
      final diffRes = _runGitSync([
        'diff',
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
        secretScanRanges.add('${update.remoteSha}..$localCommit');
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
      secretScanRanges.add('$localCommit --not $remoteExclude');
    }

    final touchesCloudflare = changedFiles.any((line) {
      final trimmed = line.trim();
      return trimmed == kCloudflareDir || trimmed.startsWith(cfPrefix);
    });
    if (touchesCloudflare) {
      cloudflareTargets
          .putIfAbsent(localCommit, () => <String>[])
          .add(update.localRef);
    }
  }

  final hasSecretRanges = secretScanRanges.isNotEmpty;
  final totalGates = cloudflareTargets.length + (hasSecretRanges ? 1 : 0);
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
      '门禁 $stepIndex/$totalGates · cloudflare worker test ($refLabel@${_shortSha(commitSha)})',
      commitSha,
    );
    if (!okCf) return false;
    stepIndex++;
  }

  if (hasSecretRanges) {
    final okSecrets = await runSecretScanGate(
      stagedOnly: false,
      logOptsList: secretScanRanges,
      stepIndex: stepIndex,
      totalGates: totalGates,
    );
    if (!okSecrets) return false;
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

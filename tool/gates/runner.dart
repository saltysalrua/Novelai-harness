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

Future<bool> runAnalyzeGate({int? stepIndex, int? totalGates}) async {
  final analyzeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}a/$total · dart analyze',
    _ => '门禁 1/8 · dart analyze',
  };
  final okAnalyze = await runDartAnalyzeGate(analyzeTitle);
  if (!okAnalyze) return false;

  final emptyCatchTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}b/$total · empty catch gate',
    _ => '门禁 2/8 · empty catch gate',
  };
  final okEmptyCatch = runEmptyCatchGate(emptyCatchTitle, scriptStart);
  if (!okEmptyCatch) return false;

  final boundaryTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}c/$total · MVVM layer boundary',
    _ => '门禁 3/8 · MVVM layer boundary',
  };
  final okBoundary = runLayerBoundaryGate(boundaryTitle, scriptStart);
  if (!okBoundary) return false;

  final radiusTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}d/$total · AppRadius token guard',
    _ => '门禁 4/8 · AppRadius token guard',
  };
  final okRadius = runAppRadiusTokenGate(radiusTitle, scriptStart);
  if (!okRadius) return false;

  final monoTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}e/$total · monospace token guard',
    _ => '门禁 5/8 · monospace token guard',
  };
  final okMono = runMonospaceTokenGate(monoTitle, scriptStart);
  if (!okMono) return false;

  final l10nTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}f/$total · l10n hygiene guard',
    _ => '门禁 6/8 · l10n hygiene guard',
  };
  final okL10n = runL10nHygieneGate(l10nTitle, scriptStart);
  if (!okL10n) return false;

  final debugPrintTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}g/$total · debugPrint guard',
    _ => '门禁 7/8 · debugPrint guard',
  };
  final okDebugPrint = runDebugPrintGate(debugPrintTitle, scriptStart);
  if (!okDebugPrint) return false;

  final rawColorTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}h/$total · raw Color literal guard',
    _ => '门禁 8/8 · raw Color literal guard',
  };
  return runRawColorLiteralGate(rawColorTitle, scriptStart);
}

/// 运行 `dart analyze --format=machine`，阻断所有 ERROR / WARNING 以及除
/// `deprecated_member_use` 外的全部 INFO 诊断。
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
            if (severity == 'INFO' && errorCode == 'DEPRECATED_MEMBER_USE') {
              ignoredDeprecations++;
              return;
            }
            final relFile = normalizeRelPath(parts[3], rootPrefix: cwdPrefix);
            final lineNo = parts[4];
            final colNo = parts[5];
            final message = parts.sublist(7).join('|');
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

List<String> discoverCloudflareTestFiles() {
  final testDir = Directory('$kCloudflareDir/$kCloudflareTestDirRelPath');
  if (!testDir.existsSync()) return const [];
  final basePrefix = '${kCloudflareDir.replaceAll('\\', '/')}/';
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

Future<bool> runCloudflareGate(String title) async {
  final testFiles = discoverCloudflareTestFiles();
  if (testFiles.isEmpty) {
    stdout.writeln(
      '❌ FAIL · $title · 未在 $kCloudflareDir/$kCloudflareTestDirRelPath 下找到任何 *.test.mjs 测试文件',
    );
    return false;
  }
  return runGate(title, 'node', [
    '--test',
    ...testFiles,
  ], workingDirectory: kCloudflareDir);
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

Future<bool> runSecretScanGate({
  required bool stagedOnly,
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

  final args = stagedOnly
      ? const [
          'git',
          '--staged',
          '--config',
          '.gitleaks.toml',
          '--no-banner',
          '--redact',
        ]
      : const ['git', '--config', '.gitleaks.toml', '--no-banner', '--redact'];
  return runGate(title, 'gitleaks', args);
}

bool hasCloudflareChangesForPush() {
  const prefix = '$kCloudflareDir/';
  final diffAttempts = <List<String>>[
    const ['diff', '--name-only', '@{u}...HEAD'],
    const ['diff', '--name-only', 'origin/master...HEAD'],
  ];
  for (final args in diffAttempts) {
    final result = Process.runSync('git', args, runInShell: true);
    if (result.exitCode == 0) {
      final lines = const LineSplitter().convert(result.stdout.toString());
      return lines.any((line) => line.trim().startsWith(prefix));
    }
  }
  final statusResult = Process.runSync('git', const [
    'status',
    '--porcelain',
  ], runInShell: true);
  if (statusResult.exitCode == 0) {
    final lines = const LineSplitter().convert(statusResult.stdout.toString());
    return lines.any((line) => line.contains(prefix));
  }
  return false;
}

/// 顺序执行一道门禁并实时透传输出；返回是否通过
Future<bool> runGate(
  String title,
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  final reporter = GateReporter(title, scriptStart);

  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    runInShell: true,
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

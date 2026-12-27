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

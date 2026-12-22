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
//   dart run tool/gates.dart test       # 仅全量测试
//   dart run tool/gates.dart test test/app_card_test.dart ...  # 指定测试文件
//   dart run tool/gates.dart cloudflare # 仅运行 Cloudflare Worker 同步服务测试
//
// 退出码：0 = 全绿；1 = 门禁未通过；2 = 等锁超时；130 = 收到中断信号退出。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const String kLockFilePath = '.dart_tool/gates.lock';
const String kCloudflareDir = 'cloudflare/prompt-library-sync';
const String kCloudflarePackageJsonRelPath = 'package.json';
const String kCloudflareTestRelPath = 'test/worker.test.mjs';
const List<String> kDartFormatTargets = ['lib', 'test', 'tool'];

/// 已审计的低风险清理/释放/格式探测与中风险降级空 catch 基线 (file -> max count)。
/// 禁止新增任何超出基线的空 `catch (...) {}`；新错误处理应通过
/// `DiagnosticLogger.logError(...)` 记录诊断信息。
const Map<String, int> kEmptyCatchBaseline = {
  'lib/core/harness/mcp/mcp_client.dart': 2,
  'lib/core/harness/mcp/mcp_manager.dart': 3,
  'lib/core/harness/providers/provider_http_transport.dart': 1,
  'lib/core/harness/tools/danbooru_search_tools.dart': 1,
  'lib/core/harness/tools/novelai_inpaint_tool.dart': 1,
  'lib/core/harness/tools/novelai_tools.dart': 2,
  'lib/core/harness/tools/pipeline_tool.dart': 1,
  'lib/data/repositories/board_layout_store.dart': 2,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/repositories/novelai_repository_upscale.dart': 2,
  'lib/data/services/atomic_file_writer.dart': 4,
  'lib/data/services/cloud_sync/cloud_sync_apply_scopes.dart': 1,
  'lib/data/services/cloud_sync_crypto.dart': 1,
  'lib/data/services/cloud_sync_service.dart': 2,
  'lib/data/services/comfyui_service.dart': 2,
  'lib/data/services/danbooru_search_service.dart': 1,
  'lib/data/services/danbooru_vector_index_service.dart': 3,
  'lib/data/services/image_metadata_png_codec.dart': 1,
  'lib/data/services/image_metadata_service.dart': 3,
  'lib/data/services/novelai_service.dart': 2,
  'lib/data/services/prompt_library_service.dart': 7,
  'lib/data/services/prompt_library_vector_service.dart': 3,
  'lib/data/services/rtx_upscale_service.dart': 1,
  'lib/data/services/skill_package_service.dart': 1,
  'lib/data/services/tag_dictionary_service.dart': 6,
  'lib/data/services/tag_dictionary_update_service.dart': 6,
  'lib/data/services/tag_dictionary_worker.dart': 2,
  'lib/data/services/vibe_transfer_service.dart': 2,
  'lib/data/services/watermark_service.dart': 2,
  'lib/data/services/window_state_service.dart': 3,
  'lib/ui/core/widgets/window_controls.dart': 4,
  'lib/ui/features/settings/widgets/general/general_settings_sections.dart': 1,
  'lib/ui/features/settings/widgets/semantic_search_settings_section.dart': 2,
  'lib/ui/features/studio/view_models/canvas/canvas_gallery_controller.dart': 1,
  'lib/ui/features/studio/view_models/library/prompt_library_sync_vectors.dart':
      1,
  'lib/ui/features/studio/view_models/studio_view_model.dart': 1,
  'lib/ui/features/studio/view_models/workbench/workbench_controller.dart': 3,
  'lib/ui/features/studio/views/studio_view_shortcuts.dart': 1,
  'lib/ui/features/studio/widgets/freeform_annotation_board.dart': 1,
  'lib/ui/features/studio/widgets/image_canvas_actions.dart': 3,
  'lib/ui/features/studio/widgets/mobile_composer_dock_switcher.dart': 1,
  'lib/ui/features/studio/widgets/precise_reference_page.dart': 1,
  'lib/ui/features/studio/widgets/prompt_library_view.dart': 1,
};

final RegExp _emptyCatchPattern = RegExp(
  r'catch\s*\([^)]*\)\s*\{\s*(?:(?://[^\n]*|/\*[\s\S]*?\*/)\s*)*\}',
  multiLine: true,
);

String get _cloudflareBiomeBinPath =>
    '$kCloudflareDir/node_modules/.bin/${Platform.isWindows ? 'biome.cmd' : 'biome'}';

/// 锁持有超过该时长且无进展时视为陈旧锁 (进程崩溃残留)，自动抢占清除
const Duration kStaleLockThreshold = Duration(minutes: 20);

/// 等锁总超时：超时放弃并报错，避免无限悬挂
const Duration kLockWaitTimeout = Duration(minutes: 30);

/// 锁文件心跳续期间隔，避免超长测试被误判为陈旧锁
const Duration kLockHeartbeatInterval = Duration(seconds: 30);

final DateTime _scriptStart = DateTime.now();
Process? _activeProcess;

Future<void> main(List<String> args) async {
  final String mode = args.isNotEmpty ? args.first : 'all';

  await _acquireLock();
  final heartbeat = _startLockHeartbeat();
  final signalSubs = <StreamSubscription<ProcessSignal>>[];
  var cleanedUp = false;

  Future<void> cleanup() async {
    if (cleanedUp) return;
    cleanedUp = true;
    heartbeat.cancel();
    for (final sub in signalSubs) {
      await sub.cancel();
    }
    _releaseLock();
  }

  void handleSignal(ProcessSignal signal) {
    stderr.writeln('\n[gates] 收到中断信号 (${signal.name})，正在终止子进程并释放门禁锁…');
    try {
      _activeProcess?.kill();
    } catch (_) {}
    heartbeat.cancel();
    _releaseLock();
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
        final hasCloudflare = File(
          '$kCloudflareDir/$kCloudflareTestRelPath',
        ).existsSync();
        final totalGates = hasCloudflare ? 4 : 3;
        final okFormat = await _runFormatGate(
          stepIndex: 1,
          totalGates: totalGates,
        );
        if (!okFormat) {
          exitCode = 1;
          break;
        }
        final okAnalyze = await _runAnalyzeGate(
          stepIndex: 2,
          totalGates: totalGates,
        );
        if (!okAnalyze) {
          exitCode = 1;
          break;
        }
        final okTest = await _runGate(
          '门禁 3/$totalGates · flutter test (全量)',
          'flutter',
          ['test'],
        );
        if (!okTest) {
          exitCode = 1;
          break;
        }
        if (hasCloudflare) {
          final okCf = await _runCloudflareGate(
            '门禁 4/$totalGates · cloudflare worker test',
          );
          exitCode = okCf ? 0 : 1;
        } else {
          exitCode = 0;
        }
      case 'format':
        exitCode = await _runFormatGate() ? 0 : 1;
      case 'analyze':
        exitCode = await _runAnalyzeGate() ? 0 : 1;
      case 'test':
        exitCode =
            await _runGate(
              '门禁 · flutter test${args.length > 1 ? ' (范围: ${args.skip(1).join(' ')})' : ' (全量)'}',
              'flutter',
              ['test', ...args.skip(1)],
            )
            ? 0
            : 1;
      case 'cloudflare':
        exitCode = await _runCloudflareGate('门禁 · cloudflare worker test')
            ? 0
            : 1;
      default:
        stderr.writeln('未知模式: $mode');
        stderr.writeln(
          '用法: dart run tool/gates.dart [all|format|analyze|test [路径...]|cloudflare]',
        );
        exitCode = 1;
    }
  } finally {
    // 注意：exit() 不会执行 finally，因此锁的释放必须在 exit 之前完成
    await cleanup();
  }
  exit(exitCode);
}

Timer _startLockHeartbeat() {
  return Timer.periodic(kLockHeartbeatInterval, (_) {
    try {
      final lockFile = File(kLockFilePath);
      if (lockFile.existsSync()) {
        lockFile.setLastModifiedSync(DateTime.now());
      }
    } catch (_) {}
  });
}

Future<bool> _runFormatGate({int? stepIndex, int? totalGates}) async {
  final hasCloudflarePkg = File(
    '$kCloudflareDir/$kCloudflarePackageJsonRelPath',
  ).existsSync();
  final dartTitle = switch ((stepIndex, totalGates, hasCloudflarePkg)) {
    (final int idx, final int total, true) => '门禁 ${idx}a/$total · dart format',
    (final int idx, final int total, false) => '门禁 $idx/$total · dart format',
    (_, _, true) => '门禁 1/2 · dart format',
    (_, _, false) => '门禁 · dart format',
  };
  final okDart = await _runGate(dartTitle, 'dart', [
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
  return _runGate(cfTitle, 'npm', const [
    'run',
    'check',
  ], workingDirectory: kCloudflareDir);
}

Future<bool> _runAnalyzeGate({int? stepIndex, int? totalGates}) async {
  final analyzeTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}a/$total · dart analyze',
    _ => '门禁 1/4 · dart analyze',
  };
  final okAnalyze = await _runDartAnalyzeGate(analyzeTitle);
  if (!okAnalyze) return false;

  final emptyCatchTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) => '门禁 ${idx}b/$total · empty catch gate',
    _ => '门禁 2/4 · empty catch gate',
  };
  final okEmptyCatch = _runEmptyCatchGate(emptyCatchTitle);
  if (!okEmptyCatch) return false;

  final boundaryTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}c/$total · MVVM layer boundary',
    _ => '门禁 3/4 · MVVM layer boundary',
  };
  final okBoundary = _runLayerBoundaryGate(boundaryTitle);
  if (!okBoundary) return false;

  final radiusTitle = switch ((stepIndex, totalGates)) {
    (final int idx, final int total) =>
      '门禁 ${idx}d/$total · AppRadius token guard',
    _ => '门禁 4/4 · AppRadius token guard',
  };
  return _runAppRadiusTokenGate(radiusTitle);
}

final RegExp _rawBorderRadiusPattern = RegExp(r'BorderRadius\.circular\(\s*\d');

/// 将 Dart 源码中的单行/文档注释 (`//`、`///`) 与块注释 (`/* ... */`，支持嵌套)
/// 替换为空格并保留换行符，避免注释内容触发静态正则误报，同时保持行号严格对齐。
String _stripDartCommentsPreservingLines(String source) {
  final out = StringBuffer();
  final len = source.length;
  var i = 0;
  var blockCommentDepth = 0;
  String? stringQuote;
  var tripleQuote = false;
  var rawString = false;

  while (i < len) {
    final ch = source[i];
    final next = i + 1 < len ? source[i + 1] : '';

    if (blockCommentDepth > 0) {
      if (ch == '/' && next == '*') {
        blockCommentDepth++;
        out.write('  ');
        i += 2;
      } else if (ch == '*' && next == '/') {
        blockCommentDepth--;
        out.write('  ');
        i += 2;
      } else {
        out.write(ch == '\n' ? '\n' : ' ');
        i++;
      }
      continue;
    }

    if (stringQuote != null) {
      if (!rawString && ch == '\\' && i + 1 < len) {
        out.write(ch);
        out.write(next);
        i += 2;
        continue;
      }
      if (tripleQuote) {
        if (i + 2 < len &&
            source[i] == stringQuote &&
            source[i + 1] == stringQuote &&
            source[i + 2] == stringQuote) {
          out.write(stringQuote * 3);
          stringQuote = null;
          tripleQuote = false;
          rawString = false;
          i += 3;
          continue;
        }
      } else if (ch == stringQuote) {
        out.write(ch);
        stringQuote = null;
        rawString = false;
        i++;
        continue;
      }
      out.write(ch);
      i++;
      continue;
    }

    if (ch == '/' && next == '/') {
      while (i < len && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }

    if (ch == '/' && next == '*') {
      blockCommentDepth = 1;
      out.write('  ');
      i += 2;
      continue;
    }

    if (ch == 'r' && (next == "'" || next == '"')) {
      final quote = next;
      if (i + 3 < len && source[i + 2] == quote && source[i + 3] == quote) {
        stringQuote = quote;
        tripleQuote = true;
        rawString = true;
        out.write('r${quote * 3}');
        i += 4;
        continue;
      }
      stringQuote = quote;
      tripleQuote = false;
      rawString = true;
      out.write('r$quote');
      i += 2;
      continue;
    }

    if (ch == "'" || ch == '"') {
      if (i + 2 < len && source[i + 1] == ch && source[i + 2] == ch) {
        stringQuote = ch;
        tripleQuote = true;
        rawString = false;
        out.write(ch * 3);
        i += 3;
        continue;
      }
      stringQuote = ch;
      tripleQuote = false;
      rawString = false;
      out.write(ch);
      i++;
      continue;
    }

    out.write(ch);
    i++;
  }

  return out.toString();
}

/// 静态圆角 Token 门禁：
/// 禁止 `lib/` 下（`lib/ui/core/theme/` 之外）的非生成 Dart 代码直接写裸数字
/// `BorderRadius.circular(<number>)`，统一使用 `AppRadius` 令牌。
bool _runAppRadiusTokenGate(String title) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stderr.writeln('[gates] 未找到 lib/ 目录，无法执行 AppRadius 令牌检查。');
    stdout.writeln('❌ FAIL · $title');
    return false;
  }

  final dartFiles =
      libDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final normalizedPath = file.path.replaceAll('\\', '/');
    if (normalizedPath.startsWith('lib/ui/core/theme/') ||
        _isGeneratedDartFile(normalizedPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final strippedLines = const LineSplitter().convert(
      _stripDartCommentsPreservingLines(rawSource),
    );
    for (var i = 0; i < strippedLines.length; i++) {
      if (_rawBorderRadiusPattern.hasMatch(strippedLines[i])) {
        final displayLine = i < rawLines.length
            ? rawLines[i].trim()
            : strippedLines[i].trim();
        violations.add('$normalizedPath:${i + 1}: $displayLine');
      }
    }
  }

  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
  if (violations.isNotEmpty) {
    stderr.writeln(
      '[gates] 检测到 ${violations.length} 处裸数字 BorderRadius.circular(...) 调用（请统一使用 AppRadius 令牌）：',
    );
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    stdout.writeln('❌ FAIL · $title · ${seconds}s · ${violations.length} 处违规');
    return false;
  }

  stdout.writeln('[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处裸数字圆角违规。');
  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s',
  );
  return true;
}

final RegExp _directiveImportPattern = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
);

/// 静态 MVVM 分层边界门禁：
/// 禁止 `lib/ui/` 下的非控制器文件（路径不含 `/view_models/` 或 `/controllers/`）
/// 直接 `import` 或 `export` `data/services/` 或 `data/repositories/`。
bool _runLayerBoundaryGate(String title) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final uiDir = Directory('lib/ui');
  if (!uiDir.existsSync()) {
    final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
    stdout.writeln(
      '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s',
    );
    return true;
  }

  final violations = <String>[];
  final dartFiles =
      uiDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in dartFiles) {
    final normalizedPath = file.path.replaceAll('\\', '/');
    if (normalizedPath.contains('/view_models/') ||
        normalizedPath.contains('/controllers/')) {
      continue;
    }

    final lines = file.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match = _directiveImportPattern.firstMatch(line);
      if (match == null) continue;
      final uri = match.group(1)!;
      if (uri.contains('data/services/') ||
          uri.contains('data/repositories/')) {
        violations.add('$normalizedPath:${i + 1}: ${line.trim()}');
      }
    }
  }

  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
  if (violations.isNotEmpty) {
    stderr.writeln(
      '[gates] 检测到 ${violations.length} 处 UI 层直接依赖 data/services 或 data/repositories 违规：',
    );
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    stderr.writeln(
      '[gates] 请将纯模型/DTO 抽离到 lib/data/models/，并将运行时服务调用收敛到对应 view_models/ 控制器。',
    );
    stdout.writeln(
      '❌ FAIL · $title · ${seconds}s · ${violations.length} 处分层违规',
    );
    return false;
  }

  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s',
  );
  return true;
}

bool _isGeneratedDartFile(String relPath) {
  final fileName = relPath.split('/').last;
  return fileName.endsWith('.g.dart') ||
      fileName.endsWith('.freezed.dart') ||
      fileName.startsWith('app_localizations');
}

bool _runEmptyCatchGate(String title) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stderr.writeln('[gates] 未找到 lib/ 目录，无法执行空 catch 检查。');
    stdout.writeln('❌ FAIL · $title');
    return false;
  }

  final files =
      libDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final violations = <String>[];
  final actualCounts = <String, int>{};
  var scannedFiles = 0;
  var totalEmptyCatches = 0;

  for (final file in files) {
    final relPath = file.path.replaceAll('\\', '/');
    if (_isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final content = file.readAsStringSync();
    final matches = _emptyCatchPattern.allMatches(content).toList();
    if (matches.isEmpty) continue;

    actualCounts[relPath] = matches.length;
    totalEmptyCatches += matches.length;
    final allowed = kEmptyCatchBaseline[relPath] ?? 0;
    if (matches.length > allowed) {
      final lineNumbers = [
        for (final m in matches)
          '\n'.allMatches(content.substring(0, m.start)).length + 1,
      ];
      violations.add(
        '$relPath (found ${matches.length}, baseline allows $allowed) at line(s): ${lineNumbers.join(', ')}',
      );
    }
  }

  final ratchetViolations = <String>[];
  for (final entry in kEmptyCatchBaseline.entries) {
    final actual = actualCounts[entry.key] ?? 0;
    if (actual < entry.value) {
      ratchetViolations.add(
        '${entry.key} (found $actual, baseline allows ${entry.value} — tighten or remove stale baseline entry)',
      );
    }
  }

  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
  if (violations.isNotEmpty || ratchetViolations.isNotEmpty) {
    if (violations.isNotEmpty) {
      stderr.writeln(
        '[gates] 检测到超出基线的空 catch 块（请改用 DiagnosticLogger.logError 记录诊断信息）：',
      );
      for (final v in violations) {
        stderr.writeln('  - $v');
      }
    }
    if (ratchetViolations.isNotEmpty) {
      stderr.writeln('[gates] 检测到陈旧或过宽的空 catch 基线条目（棘轮要求同步收紧或删除）：');
      for (final v in ratchetViolations) {
        stderr.writeln('  - $v');
      }
    }
    final totalFailures = violations.length + ratchetViolations.length;
    stdout.writeln('❌ FAIL · $title · ${seconds}s · $totalFailures 处违规');
    return false;
  }

  stdout.writeln(
    '[gates] 已扫描 $scannedFiles 个非生成文件，共 $totalEmptyCatches 处基线内空 catch，0 处新增违规，0 处陈旧基线。',
  );
  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s',
  );
  return true;
}

/// 运行 `dart analyze --format=machine`，阻断所有 ERROR / WARNING 以及除
/// `deprecated_member_use` 外的全部 INFO 诊断。
Future<bool> _runDartAnalyzeGate(String title) async {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final process = await Process.start('dart', const [
    'analyze',
    '--format=machine',
  ], runInShell: true);
  _activeProcess = process;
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
            final rawFile = parts[3].replaceAll('\\', '/');
            final relFile = rawFile.startsWith(cwdPrefix)
                ? rawFile.substring(cwdPrefix.length)
                : rawFile;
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
    final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);

    if (ignoredDeprecations > 0) {
      stdout.writeln(
        '[gates] 已忽略 $ignoredDeprecations 条 deprecated_member_use (info) 兼容提示。',
      );
    }

    if (blockingDiagnostics.isNotEmpty) {
      for (final diag in blockingDiagnostics) {
        stderr.writeln('  $diag');
      }
      stdout.writeln(
        '❌ FAIL · $title · ${seconds}s · ${blockingDiagnostics.length} 处阻断诊断',
      );
      return false;
    }

    if (code != 0) {
      stdout.writeln('❌ FAIL · $title · ${seconds}s · 退出码 $code');
      return false;
    }

    stdout.writeln(
      '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s',
    );
    return true;
  } finally {
    if (identical(_activeProcess, process)) {
      _activeProcess = null;
    }
  }
}

Future<bool> _runCloudflareGate(String title) {
  return _runGate(title, 'node', const [
    '--test',
    kCloudflareTestRelPath,
  ], workingDirectory: kCloudflareDir);
}

/// 原子获取跨进程互斥锁
///
/// 用 [File.createSync] 的 `exclusive: true` (POSIX O_EXCL / Windows
/// CREATE_NEW) 做原子独占创建；注意 Directory.createSync 对已存在目录
/// 静默成功，无独占语义，不可用作锁。
Future<void> _acquireLock() async {
  final lockFile = File(kLockFilePath);
  final stopwatch = Stopwatch()..start();
  DateTime lastNotice = DateTime.now();

  while (true) {
    try {
      Directory('.dart_tool').createSync(recursive: true);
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
    return jsonDecode(File(kLockFilePath).readAsStringSync())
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

void _releaseLock() {
  _tryDelete(File(kLockFilePath));
}

/// 顺序执行一道门禁并实时透传输出；返回是否通过
Future<bool> _runGate(
  String title,
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    runInShell: true,
  );
  _activeProcess = process;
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

    final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
    final ok = code == 0;
    stdout.writeln(
      ok
          ? '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(_scriptStart).inSeconds}s'
          : '❌ FAIL · $title · ${seconds}s · 退出码 $code',
    );
    return ok;
  } finally {
    if (identical(_activeProcess, process)) {
      _activeProcess = null;
    }
  }
}

import 'dart:io';

import 'dev_story_codegen.dart';
import 'gate_utils.dart';
import 'static_gates.dart';

void main() {
  exit(runGatesSelfCheck('门禁 · gates self-check', DateTime.now()) ? 0 : 1);
}

/// 运行 `tool/gates/` 内置自检（无须新建 `*_test.dart`），验证词法扫描器边界、
/// Flutter 3.47 废弃白名单过滤、裸色值构造正则与裸集合强转正则。
bool runGatesSelfCheck(String title, DateTime scriptStart) {
  final reporter = GateReporter(title, scriptStart);
  final failures = <String>[];
  var passed = 0;

  void expect(bool condition, String name, String detail) {
    if (condition) {
      passed++;
    } else {
      failures.add('$name: $detail');
    }
  }

  // 1. Nested block comments preserve line numbers and strip inner/outer text.
  {
    const src =
        'final a = 1;\n/* outer /* inner Color(0xFF000000) */\nstill comment */\nfinal b = 2;';
    final masked = stripDartSourcePreservingLines(src, maskStrings: true);
    final unmasked = stripDartSourcePreservingLines(src, maskStrings: false);
    expect(
      '\n'.allMatches(masked).length == '\n'.allMatches(src).length &&
          masked.length == src.length,
      'nested-block-comment-lines',
      'expected exact line count and length preservation',
    );
    expect(
      !masked.contains('Color') &&
          !masked.contains('still') &&
          masked.contains('final b = 2;'),
      'nested-block-comment-strip-masked',
      'masked output was: $masked',
    );
    expect(
      !unmasked.contains('Color') &&
          !unmasked.contains('still') &&
          unmasked.contains('final b = 2;'),
      'nested-block-comment-strip-unmasked',
      'unmasked output was: $unmasked',
    );
  }

  // 2. Raw strings (single & triple quoted) do not process escapes or ${...}.
  {
    const src =
        "final s1 = r'Color(0xFFFFFFFF) \\\${debugPrint(1)}';\nfinal s2 = r'''line1\nColor.fromARGB(1,2,3,4)\nline3''';\nfinal ok = 1;";
    final masked = stripDartSourcePreservingLines(src, maskStrings: true);
    final unmasked = stripDartSourcePreservingLines(src, maskStrings: false);
    expect(
      masked.length == src.length &&
          '\n'.allMatches(masked).length == '\n'.allMatches(src).length,
      'raw-string-line-preservation',
      'length/newline mismatch',
    );
    expect(
      !masked.contains('Color') &&
          !masked.contains('debugPrint') &&
          masked.contains('final ok = 1;'),
      'raw-string-masked',
      'masked output was: $masked',
    );
    expect(
      unmasked.contains("r'Color(0xFFFFFFFF)") &&
          unmasked.contains('Color.fromARGB(1,2,3,4)'),
      'raw-string-unmasked',
      'unmasked output was: $unmasked',
    );
  }

  // 3. Triple-quoted strings and `${...}` interpolation with nested quotes, braces, and comments.
  {
    const src = '''
final s = """
  prefix \${map['key'] ?? (x as Map) /* comment with 'quote' */}
  nested \${fn("inner 'text'", {1, 2})}
  literal 'monospace'
""";
final after = Color.fromRGBO(1, 2, 3, 0.5);''';
    final masked = stripDartSourcePreservingLines(src, maskStrings: true);
    final unmasked = stripDartSourcePreservingLines(src, maskStrings: false);
    expect(
      masked.length == src.length &&
          '\n'.allMatches(masked).length == '\n'.allMatches(src).length,
      'interpolation-line-preservation',
      'length/newline mismatch',
    );
    expect(
      masked.contains('as Map') &&
          !masked.contains('comment') &&
          !masked.contains('monospace') &&
          masked.contains('Color.fromRGBO(1, 2, 3, 0.5)'),
      'interpolation-masked-preserves-code-strips-strings-and-comments',
      'masked output was:\n$masked',
    );
    expect(
      unmasked.contains("'monospace'") &&
          !unmasked.contains('comment') &&
          unmasked.contains('as Map') &&
          unmasked.contains('Color.fromRGBO(1, 2, 3, 0.5)'),
      'interpolation-unmasked-keeps-strings-strips-comments',
      'unmasked output was:\n$unmasked',
    );
  }

  // 4. Scoped deprecation filtering: allows only the 3 Flutter 3.47 SDK split notices.
  {
    expect(
      isAllowlistedFlutterDeprecation(
        severity: 'INFO',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'package:flutter/material.dart' is deprecated and shouldn't be used.",
      ),
      'deprecation-allow-material-dart',
      'expected package:flutter/material.dart INFO notice to be allowlisted',
    );
    expect(
      isAllowlistedFlutterDeprecation(
        severity: 'INFO',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'GlobalMaterialLocalizations' is deprecated and shouldn't be used.",
      ),
      'deprecation-allow-global-material-l10n',
      'expected GlobalMaterialLocalizations INFO notice to be allowlisted',
    );
    expect(
      isAllowlistedFlutterDeprecation(
        severity: 'INFO',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'GlobalCupertinoLocalizations' is deprecated and shouldn't be used.",
      ),
      'deprecation-allow-global-cupertino-l10n',
      'expected GlobalCupertinoLocalizations INFO notice to be allowlisted',
    );
    expect(
      !isAllowlistedFlutterDeprecation(
        severity: 'INFO',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'withOpacity' is deprecated and shouldn't be used.",
      ),
      'deprecation-block-withOpacity',
      'expected withOpacity deprecation to be blocked',
    );
    expect(
      !isAllowlistedFlutterDeprecation(
        severity: 'INFO',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'CardTheme' is deprecated and shouldn't be used.",
      ),
      'deprecation-block-CardTheme',
      'expected CardTheme deprecation to be blocked',
    );
    expect(
      !isAllowlistedFlutterDeprecation(
        severity: 'WARNING',
        errorCode: 'DEPRECATED_MEMBER_USE',
        message: "'package:flutter/material.dart' is deprecated and shouldn't be used.",
      ),
      'deprecation-block-non-info-severity',
      'expected WARNING severity to never be allowlisted',
    );
  }

  // 5. Expanded raw color constructor patterns.
  {
    const shouldMatch = [
      'Color(0xFF112233)',
      'ui.Color(0x80ABCDEF)',
      'Color ( 0Xff00ff00 )',
      'Color.fromARGB(255, 1, 2, 3)',
      'ui.Color.fromARGB(255, 1, 2, 3)',
      'Color.fromRGBO(1, 2, 3, 0.5)',
      'ui.Color.fromRGBO(1, 2, 3, 0.5)',
      'Color.from(alpha: 1, red: 0, green: 0, blue: 0)',
      'ui.Color.from(alpha: 1, red: 0, green: 0, blue: 0)',
    ];
    for (final sample in shouldMatch) {
      expect(
        rawColorLiteralPattern.hasMatch(sample),
        'raw-color-match-$sample',
        'expected rawColorLiteralPattern to match "$sample"',
      );
    }

    const shouldNotMatch = [
      'Colors.white',
      'MyColor(0xFF112233)',
      'Color.alphaBlend(a, b)',
      'Color.lerp(a, b, 0.5)',
    ];
    for (final sample in shouldNotMatch) {
      expect(
        !rawColorLiteralPattern.hasMatch(sample),
        'raw-color-ignore-$sample',
        'expected rawColorLiteralPattern NOT to match "$sample"',
      );
    }
  }

  // 6. Raw collection cast patterns.
  {
    const shouldMatch = [
      'final m = x as Map;',
      'final m = x as Map?;',
      'final l = x as List;',
      'final l = x as List?;',
      'void fn(Map<dynamic, dynamic> raw) {}',
    ];
    for (final sample in shouldMatch) {
      expect(
        rawCollectionCastPattern.hasMatch(sample),
        'raw-cast-match-$sample',
        'expected rawCollectionCastPattern to match "$sample"',
      );
    }

    const shouldNotMatch = [
      'final m = x as Map<String, dynamic>;',
      'final m = x as Map<Object?, Object?>?;',
      'final l = x as List<dynamic>;',
      'final l = x as List<Object?>?;',
      'final e = x as MapEntry<String, int>;',
      'final w = x as Listener;',
    ];
    for (final sample in shouldNotMatch) {
      expect(
        !rawCollectionCastPattern.hasMatch(sample),
        'raw-cast-ignore-$sample',
        'expected rawCollectionCastPattern NOT to match "$sample"',
      );
    }
  }

  // 7. End-to-end gate scanning on multiline expressions, comments, and valid parameterized casts.
  {
    final tempDir = Directory.systemTemp.createTempSync('gates_self_check_');
    try {
      final violationsRoot = Directory('${tempDir.path}/violations');
      final violationsLib = Directory('${violationsRoot.path}/lib')
        ..createSync(recursive: true);
      File('${violationsLib.path}/multiline_violations.dart')
          .writeAsStringSync('''
const accent = Color(
  // Brand
  0xffbbccdd,
);
Object read(Object? value) => value as
    // Parsed collection
    List;
Map<
  // Source
  dynamic,
  dynamic
> entries = {};
''');

      final colorViolations = <String>[];
      final colorGatePassed = runRawColorLiteralGate(
        'self-check-raw-color-multiline',
        scriptStart,
        rootDir: violationsRoot.path,
        emitOutput: false,
        violationsOut: colorViolations,
      );
      expect(
        !colorGatePassed && colorViolations.length == 1,
        'gate-raw-color-multiline-count',
        'expected 1 multiline color violation, got passed=$colorGatePassed violations=$colorViolations',
      );
      expect(
        colorViolations.length == 1 &&
            colorViolations.single.startsWith(
              'lib/multiline_violations.dart:1:',
            ),
        'gate-raw-color-multiline-line',
        'expected violation at line 1, got $colorViolations',
      );

      final castViolations = <String>[];
      final castGatePassed = runRawCollectionCastGate(
        'self-check-raw-cast-multiline',
        scriptStart,
        rootDir: violationsRoot.path,
        emitOutput: false,
        violationsOut: castViolations,
      );
      expect(
        !castGatePassed && castViolations.length == 2,
        'gate-raw-cast-multiline-count',
        'expected 2 multiline collection cast violations, got passed=$castGatePassed violations=$castViolations',
      );
      expect(
        castViolations.length == 2 &&
            castViolations[0].startsWith('lib/multiline_violations.dart:5:') &&
            castViolations[1].startsWith('lib/multiline_violations.dart:8:'),
        'gate-raw-cast-multiline-lines',
        'expected violations at lines 5 and 8, got $castViolations',
      );

      final validRoot = Directory('${tempDir.path}/valid');
      final validLib = Directory('${validRoot.path}/lib')
        ..createSync(recursive: true);
      File('${validLib.path}/multiline_valid.dart').writeAsStringSync('''
List<String> read(Object value) =>
    value
        as List
        // Element type
        <String>;
Map<String, int> map(Object value) =>
    value
        as Map
        // Key and value types
        <String, int>;
''');

      final validColorViolations = <String>[];
      final validColorGatePassed = runRawColorLiteralGate(
        'self-check-raw-color-valid-multiline',
        scriptStart,
        rootDir: validRoot.path,
        emitOutput: false,
        violationsOut: validColorViolations,
      );
      expect(
        validColorGatePassed && validColorViolations.isEmpty,
        'gate-raw-color-valid-multiline',
        'expected 0 color violations, got passed=$validColorGatePassed violations=$validColorViolations',
      );

      final validCastViolations = <String>[];
      final validCastGatePassed = runRawCollectionCastGate(
        'self-check-raw-cast-valid-multiline',
        scriptStart,
        rootDir: validRoot.path,
        emitOutput: false,
        violationsOut: validCastViolations,
      );
      expect(
        validCastGatePassed && validCastViolations.isEmpty,
        'gate-raw-cast-valid-multiline',
        'expected 0 collection cast violations for valid multiline parameterized casts, got passed=$validCastGatePassed violations=$validCastViolations',
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  // 8. Verify .gitleaks.toml [allowlist].paths are ^-anchored, exempt zero lib/ Dart files,
  // and are covered by .gitignore (unless explicitly listed in kJustifiedTrackedGitleaksAllowlistPatterns).
  {
    final gitleaksConfig = File('.gitleaks.toml');
    final gitignoreFile = File('.gitignore');
    expect(
      gitleaksConfig.existsSync(),
      'gitleaks-config-exists',
      'expected .gitleaks.toml to exist at repository root',
    );
    expect(
      gitignoreFile.existsSync(),
      'gitleaks-gitignore-exists',
      'expected .gitignore to exist at repository root',
    );
    if (gitleaksConfig.existsSync()) {
      final allowlistPaths = _extractGitleaksAllowlistPaths(
        gitleaksConfig.readAsStringSync(),
      );
      final gitignoreContent = gitignoreFile.existsSync()
          ? gitignoreFile.readAsStringSync()
          : '';
      expect(
        allowlistPaths.isNotEmpty,
        'gitleaks-allowlist-paths-non-empty',
        'expected [allowlist].paths in .gitleaks.toml to contain at least one entry',
      );
      final libDir = Directory('lib');
      final libDartPaths = libDir.existsSync()
          ? listDartFilesSorted(libDir)
                .map((f) => normalizeRelPath(f.path))
                .toList()
          : const <String>[];
      for (final pattern in allowlistPaths) {
        expect(
          pattern.startsWith('^'),
          'gitleaks-allowlist-anchored-$pattern',
          'expected .gitleaks.toml allowlist path "$pattern" to start with ^',
        );
        final regex = RegExp(pattern);
        final matchedLibFiles = libDartPaths.where(regex.hasMatch).toList();
        expect(
          matchedLibFiles.isEmpty,
          'gitleaks-allowlist-no-lib-match-$pattern',
          'expected .gitleaks.toml allowlist path "$pattern" to match 0 lib/ files, matched ${matchedLibFiles.length} (e.g. ${matchedLibFiles.take(3).join(', ')})',
        );
        expect(
          _isGitleaksAllowlistPatternCovered(
            pattern: pattern,
            gitignoreContent: gitignoreContent,
          ),
          'gitleaks-allowlist-gitignored-$pattern',
          'expected .gitleaks.toml allowlist path "$pattern" to be ignored by .gitignore or explicitly justified in kJustifiedTrackedGitleaksAllowlistPatterns',
        );
      }

      // Fixture assertions for .gitignore coverage and tracked-safe justification map.
      const sampleGitignore = '''
# External reference clones
/reference/
# /tools/
/negated/
!/negated/
''';
      expect(
        _isGitleaksAllowlistPatternCovered(
          pattern: '^reference/',
          gitignoreContent: sampleGitignore,
        ),
        'gitleaks-allowlist-fixture-ignored-reference',
        'expected ^reference/ to pass when /reference/ is ignored by .gitignore',
      );
      expect(
        !_isGitleaksAllowlistPatternCovered(
          pattern: '^tools/',
          gitignoreContent: sampleGitignore,
        ),
        'gitleaks-allowlist-fixture-unignored-tools',
        'expected ^tools/ to fail when /tools/ is not ignored by .gitignore',
      );
      expect(
        !_isGitleaksAllowlistPatternCovered(
          pattern: '^negated/',
          gitignoreContent: sampleGitignore,
        ),
        'gitleaks-allowlist-fixture-negated-dir',
        'expected ^negated/ to fail when re-included by !/negated/ in .gitignore',
      );
      expect(
        _isGitleaksAllowlistPatternCovered(
          pattern: '^fixtures/synthetic/',
          gitignoreContent: sampleGitignore,
          justifiedTrackedPatterns: const {
            '^fixtures/synthetic/': 'Synthetic non-secret test fixtures',
          },
        ),
        'gitleaks-allowlist-fixture-justified-tracked',
        'expected explicitly justified tracked-safe pattern to pass',
      );
    }
  }

  // 8b. Pre-commit staged snapshot isolation: lockfile byte parity & staged .gitleaks.toml resolution.
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_precommit_isolation_self_check_',
    );
    try {
      final localLock = File('${tempDir.path}/local-lock.json')
        ..writeAsStringSync('{"lockfileVersion": 3}\n');
      final matchingSnapshotLock = File('${tempDir.path}/snapshot-match.json')
        ..writeAsStringSync('{"lockfileVersion": 3}\n');
      final mismatchedSnapshotLock = File(
        '${tempDir.path}/snapshot-mismatch.json',
      )..writeAsStringSync('{"lockfileVersion": 2}\n');
      final missingLock = File('${tempDir.path}/missing-lock.json');

      expect(
        filesHaveIdenticalBytes(localLock, matchingSnapshotLock),
        'precommit-lockfile-parity-match',
        'expected identical lockfiles to report byte parity',
      );
      expect(
        !filesHaveIdenticalBytes(localLock, mismatchedSnapshotLock),
        'precommit-lockfile-parity-mismatch',
        'expected differing lockfiles to fail byte parity',
      );
      expect(
        !filesHaveIdenticalBytes(localLock, missingLock),
        'precommit-lockfile-parity-missing',
        'expected missing lockfile to fail byte parity',
      );

      final snapshotWithConfig = Directory('${tempDir.path}/snap_with_config')
        ..createSync(recursive: true);
      final stagedConfigFile = File(
        '${snapshotWithConfig.path}${Platform.pathSeparator}.gitleaks.toml',
      )..writeAsStringSync('title = "staged"\n');
      expect(
        resolveStagedGitleaksConfigPath(
              snapshotRoot: snapshotWithConfig.path,
            ) ==
            stagedConfigFile.path,
        'precommit-staged-gitleaks-config-used',
        'expected staged .gitleaks.toml path to be returned when present in snapshot',
      );

      final snapshotWithoutConfig = Directory(
        '${tempDir.path}/snap_without_config',
      )..createSync(recursive: true);
      expect(
        resolveStagedGitleaksConfigPath(
              snapshotRoot: snapshotWithoutConfig.path,
            ) ==
            '.gitleaks.toml',
        'precommit-staged-gitleaks-config-fallback',
        'expected fallback .gitleaks.toml when absent from snapshot',
      );

      // Pre-push commit .gitleaks.toml extraction, fallback, fail-closed error, and temp cleanup.
      const commitWithConfig = '1111111111111111111111111111111111111111';
      const commitConfigBody = '[extend]\nuseDefault = true\n';
      final prepushTempDir = Directory('${tempDir.path}/prepush_commit_cfg')
        ..createSync(recursive: true);
      final extractedPath = resolveCommitGitleaksConfigPath(
        commitSha: commitWithConfig,
        tempDir: prepushTempDir,
        runGitSync: (args) {
          if (args.length == 3 &&
              args[0] == 'cat-file' &&
              args[1] == '-e' &&
              args[2] == '$commitWithConfig:.gitleaks.toml') {
            return ProcessResult(0, 0, '', '');
          }
          if (args.length == 2 &&
              args[0] == 'show' &&
              args[1] == '$commitWithConfig:.gitleaks.toml') {
            return ProcessResult(0, 0, commitConfigBody, '');
          }
          return ProcessResult(0, 1, '', 'unexpected git args: $args');
        },
      );
      final extractedFile = File(extractedPath);
      final expectedExtractedPath =
          '${prepushTempDir.path}${Platform.pathSeparator}.gitleaks.toml';
      expect(
        extractedPath == expectedExtractedPath &&
            extractedFile.existsSync() &&
            extractedFile.readAsStringSync() == commitConfigBody,
        'prepush-commit-gitleaks-config-extracted',
        'expected commit .gitleaks.toml to be extracted to tempDir with exact contents',
      );

      const commitWithoutConfig = '2222222222222222222222222222222222222222';
      final fallbackPath = resolveCommitGitleaksConfigPath(
        commitSha: commitWithoutConfig,
        tempDir: prepushTempDir,
        runGitSync: (args) => ProcessResult(0, 1, '', 'missing blob'),
      );
      expect(
        fallbackPath == '.gitleaks.toml',
        'prepush-commit-gitleaks-config-fallback',
        'expected fallback .gitleaks.toml when absent from pushed commit',
      );

      const commitBrokenShow = '3333333333333333333333333333333333333333';
      var showErrorThrown = false;
      try {
        resolveCommitGitleaksConfigPath(
          commitSha: commitBrokenShow,
          tempDir: prepushTempDir,
          runGitSync: (args) {
            if (args.first == 'cat-file') {
              return ProcessResult(0, 0, '', '');
            }
            return ProcessResult(0, 128, '', 'fatal: corrupt object');
          },
        );
      } on StateError {
        showErrorThrown = true;
      }
      expect(
        showErrorThrown,
        'prepush-commit-gitleaks-show-failure-fail-closed',
        'expected StateError when git show fails on an existing commit .gitleaks.toml blob',
      );

      prepushTempDir.deleteSync(recursive: true);
      expect(
        !extractedFile.existsSync() && !prepushTempDir.existsSync(),
        'prepush-commit-gitleaks-temp-cleanup',
        'expected extracted commit .gitleaks.toml and tempDir to be removed after cleanup',
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  // 9. Raw Material Tooltip widget pattern and gate exemption checks.
  {
    const shouldMatch = [
      'Tooltip(message: "hi", child: child)',
      'const Tooltip(message: "hi", child: child)',
      'return Tooltip (',
      'material.Tooltip(message: "hi", child: child)',
    ];
    for (final sample in shouldMatch) {
      expect(
        rawTooltipWidgetPattern.hasMatch(sample),
        'raw-tooltip-match-$sample',
        'expected rawTooltipWidgetPattern to match "$sample"',
      );
    }

    const shouldNotMatch = [
      'AppTooltip(message: "hi", child: child)',
      'TooltipVisibility(visible: false, child: child)',
      'Tooltip.dismissAllToolTips()',
      'MyTooltip(message: "hi", child: child)',
    ];
    for (final sample in shouldNotMatch) {
      expect(
        !rawTooltipWidgetPattern.hasMatch(sample),
        'raw-tooltip-ignore-$sample',
        'expected rawTooltipWidgetPattern NOT to match "$sample"',
      );
    }

    final tempDir = Directory.systemTemp.createTempSync('gates_tooltip_check_');
    try {
      final uiWidgetsDir = Directory('${tempDir.path}/lib/ui/core/widgets')
        ..createSync(recursive: true);
      final uiFeatureDir = Directory('${tempDir.path}/lib/ui/features')
        ..createSync(recursive: true);

      // Exempt internal semantics wrapper inside app_tooltip.dart.
      File('${uiWidgetsDir.path}/app_tooltip.dart').writeAsStringSync('''
Widget build() => TooltipVisibility(
  visible: false,
  child: Tooltip(message: 'ok', child: const SizedBox()),
);
''');

      // Feature file with comments, strings, AppTooltip, TooltipVisibility, and 3 violations (including multiline).
      File('${uiFeatureDir.path}/sample.dart').writeAsStringSync('''
// Tooltip(message: 'commented out')
const label = "Tooltip(message: 'in string')";
final good1 = AppTooltip(message: 'ok', child: const SizedBox());
final good2 = TooltipVisibility(visible: false, child: const SizedBox());
final bad1 = Tooltip(
  message: 'raw',
  child: const SizedBox(),
);
final bad2 = AppTooltip(
  message: 'raw-wait',
  waitDuration:
      const Duration(milliseconds: 500),
  child: const SizedBox(),
);
void bad3() {
  HapticFeedback
      .lightImpact();
}
''');

      final tooltipViolations = <String>[];
      final tooltipGatePassed = runUiHapticsAndTooltipTokenGate(
        'self-check-raw-tooltip',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: tooltipViolations,
      );
      expect(
        !tooltipGatePassed && tooltipViolations.length == 3,
        'gate-raw-tooltip-violation-count',
        'expected 3 haptics/tooltip violations, got passed=$tooltipGatePassed violations=$tooltipViolations',
      );
      expect(
        tooltipViolations.length == 3 &&
            tooltipViolations[0].startsWith('lib/ui/features/sample.dart:5:') &&
            tooltipViolations[1].startsWith(
              'lib/ui/features/sample.dart:11:',
            ) &&
            tooltipViolations[2].startsWith('lib/ui/features/sample.dart:16:'),
        'gate-raw-tooltip-violation-line',
        'expected violations at lines 5, 11, 16, got $tooltipViolations',
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  // 10. AppSpacing token gate half-step (2, 6, 10, 14) boundary checks.
  {
    final tempDir = Directory.systemTemp.createTempSync('gates_spacing_check_');
    try {
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);
      final featureDir = Directory('${tempDir.path}/lib/ui/features')
        ..createSync(recursive: true);

      // Theme directory is exempt from spacing token checks.
      File('${themeDir.path}/app_theme.dart').writeAsStringSync('''
const themePad = EdgeInsets.all(6);
const themeGap = SizedBox(width: 10);
''');

      // Violations covering all 4 half-step tokens across EdgeInsets.* and single-axis SizedBox.
      File('${featureDir.path}/half_step_violations.dart').writeAsStringSync('''
const a = EdgeInsets.all(2);
const b = EdgeInsets.symmetric(horizontal: 6.0, vertical: 10);
const c = EdgeInsets.only(left: 14, top: 0);
const d = EdgeInsets.fromLTRB(2.0, 6, 10.0, 14.0);
const e = SizedBox(width: 2);
const f = SizedBox(height: 6.0);
const g = SizedBox(width: 10);
const h = SizedBox(height: 14.0);
''');

      final spacingViolations = <String>[];
      final spacingViolationsPassed = runAppSpacingTokenGate(
        'self-check-app-spacing-half-steps',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {},
        exactViolationsOut: spacingViolations,
      );
      expect(
        !spacingViolationsPassed && spacingViolations.length == 8,
        'gate-app-spacing-half-step-count',
        'expected 8 half-step spacing violations, got passed=$spacingViolationsPassed violations=$spacingViolations',
      );
      expect(
        spacingViolations.length == 8 &&
            spacingViolations[0].contains('AppSpacing.xxs') &&
            spacingViolations[1].contains('AppSpacing.xsSm') &&
            spacingViolations[1].contains('AppSpacing.smMd') &&
            spacingViolations[2].contains('AppSpacing.mdLg') &&
            spacingViolations[3].contains('AppSpacing.xxs') &&
            spacingViolations[3].contains('AppSpacing.xsSm') &&
            spacingViolations[3].contains('AppSpacing.smMd') &&
            spacingViolations[3].contains('AppSpacing.mdLg') &&
            spacingViolations[4].contains('AppSpacing.xxs') &&
            spacingViolations[5].contains('AppSpacing.xsSm') &&
            spacingViolations[6].contains('AppSpacing.smMd') &&
            spacingViolations[7].contains('AppSpacing.mdLg'),
        'gate-app-spacing-half-step-suggestions',
        'expected exact AppSpacing half-step suggestions, got $spacingViolations',
      );

      // Valid usages + grandfathered off-scale literals (3, 5) should pass cleanly.
      File('${featureDir.path}/half_step_violations.dart').deleteSync();
      File('${featureDir.path}/valid_spacing.dart').writeAsStringSync('''
// EdgeInsets.all(6)
const label = "SizedBox(width: 10)";
const ok1 = EdgeInsets.all(AppSpacing.xxs);
const ok2 = EdgeInsets.symmetric(horizontal: AppSpacing.xsSm, vertical: AppSpacing.smMd);
const ok3 = EdgeInsets.only(top: AppSpacing.mdLg);
const ok4 = EdgeInsets.zero;
const ok5 = SizedBox.shrink();
const ok6 = SizedBox(width: 6, height: 6);
const ok7 = SizedBox(width: 10, child: SizedBox.shrink());
const ok8 = SizedBox(height: 0);
const offScale1 = EdgeInsets.all(3);
const offScale2 = SizedBox(width: 5);
''');

      final validSpacingViolations = <String>[];
      final validSpacingPassed = runAppSpacingTokenGate(
        'self-check-app-spacing-valid',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {'lib/ui/features/valid_spacing.dart': 2},
        exactViolationsOut: validSpacingViolations,
      );
      expect(
        validSpacingPassed && validSpacingViolations.isEmpty,
        'gate-app-spacing-valid-and-offscale-ratchet',
        'expected valid spacing + baselined off-scale file to pass, got passed=$validSpacingPassed violations=$validSpacingViolations',
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  // 11. Missing-binary fail-closed policies (gitleaks & workflow-lint) and GateReporter.skip() checks.
  {
    expect(
      resolveMissingGitleaksPolicy(const {}) == MissingBinaryDecision.fail,
      'gitleaks-missing-default-fail',
      'expected missing gitleaks to fail closed by default',
    );
    expect(
      resolveMissingGitleaksPolicy(const {
            'GATES_ALLOW_MISSING_GITLEAKS': '1',
          }) ==
          MissingBinaryDecision.skip,
      'gitleaks-missing-explicit-opt-out-skip',
      'expected GATES_ALLOW_MISSING_GITLEAKS=1 to allow skip',
    );
    expect(
      resolveMissingGitleaksPolicy(const {'GATES_REQUIRE_GITLEAKS': '1'}) ==
          MissingBinaryDecision.fail,
      'gitleaks-missing-require-fail',
      'expected GATES_REQUIRE_GITLEAKS=1 to fail',
    );
    expect(
      resolveMissingGitleaksPolicy(const {
            'GATES_REQUIRE_GITLEAKS': '1',
            'GATES_ALLOW_MISSING_GITLEAKS': '1',
          }) ==
          MissingBinaryDecision.fail,
      'gitleaks-missing-require-precedence',
      'expected GATES_REQUIRE_GITLEAKS=1 to override GATES_ALLOW_MISSING_GITLEAKS=1',
    );
    expect(
      resolveMissingWorkflowLintPolicy(const {}) == MissingBinaryDecision.fail,
      'workflow-lint-missing-default-fail',
      'expected missing workflow-lint tools to fail closed by default',
    );
    expect(
      resolveMissingWorkflowLintPolicy(const {
            'GATES_ALLOW_MISSING_WORKFLOW_LINT': '1',
          }) ==
          MissingBinaryDecision.skip,
      'workflow-lint-missing-explicit-opt-out-skip',
      'expected GATES_ALLOW_MISSING_WORKFLOW_LINT=1 to allow skip',
    );
    expect(
      resolveMissingWorkflowLintPolicy(const {
            'GATES_REQUIRE_WORKFLOW_LINT': '1',
          }) ==
          MissingBinaryDecision.fail,
      'workflow-lint-missing-require-fail',
      'expected GATES_REQUIRE_WORKFLOW_LINT=1 to fail',
    );
    expect(
      resolveMissingWorkflowLintPolicy(const {
            'GATES_REQUIRE_WORKFLOW_LINT': '1',
            'GATES_ALLOW_MISSING_WORKFLOW_LINT': '1',
          }) ==
          MissingBinaryDecision.fail,
      'workflow-lint-missing-require-precedence',
      'expected GATES_REQUIRE_WORKFLOW_LINT=1 to override GATES_ALLOW_MISSING_WORKFLOW_LINT=1',
    );
    final silentReporter = GateReporter(
      'self-check-skip',
      scriptStart,
      emitOutput: false,
    );
    expect(
      silentReporter.skip('explicit opt-out'),
      'gate-reporter-skip-returns-true',
      'expected GateReporter.skip() to return true',
    );
  }

  // Data numeric cast gate self-check (positive & negative fixtures).
  {
    expect(
      rawDataNumericCastPattern.hasMatch(
        'final x = (m["a"] as num?)?.toInt();',
      ),
      'data-numeric-cast-nullable-match',
      'expected nullable as num? to match',
    );
    expect(
      rawDataNumericCastPattern.hasMatch(
        'final x = (raw[i] as num).toDouble();',
      ),
      'data-numeric-cast-nonnull-match',
      'expected non-nullable as num to match',
    );
    expect(
      !rawDataNumericCastPattern.hasMatch('final x = raw as numValue;'),
      'data-numeric-cast-identifier-no-match',
      'expected identifier starting with num not to match',
    );
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_data_num_cast_self_check_',
    );
    try {
      final dataDir = Directory('${tempDir.path}/lib/data/services')
        ..createSync(recursive: true);
      File('${dataDir.path}/bad_service.dart').writeAsStringSync('''
int badA(Map<String, dynamic> j) => (j['a'] as num?)?.toInt() ?? 0;
double badB(List<dynamic> l) => (l[0] as num).toDouble();
// comment: (j['c'] as num?)?.toInt()
const text = "(j['d'] as num).toDouble()";
''');
      final violations = <String>[];
      final okBad = runDataNumericCastGate(
        'self-check-data-num-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: violations,
      );
      expect(
        !okBad && violations.length == 2,
        'data-numeric-cast-gate-catches-two',
        'expected gate to fail with 2 violations, got ok=$okBad violations=$violations',
      );
      File('${dataDir.path}/bad_service.dart').writeAsStringSync('''
int okA(Object? raw) => raw is num ? raw.toInt() : 0;
// comment: (j['c'] as num?)?.toInt()
const text = "(j['d'] as num).toDouble()";
''');
      final cleanViolations = <String>[];
      final okClean = runDataNumericCastGate(
        'self-check-data-num-clean',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: cleanViolations,
      );
      expect(
        okClean && cleanViolations.isEmpty,
        'data-numeric-cast-gate-clean-passes',
        'expected clean fixture to pass, got ok=$okClean violations=$cleanViolations',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // AppOpacity token gate self-check (exact match, off-scale ratchet, 0/1 allowance, masking).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_opacity_self_check_',
    );
    try {
      final uiDir = Directory('${tempDir.path}/lib/ui/features/demo')
        ..createSync(recursive: true);
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);
      // Theme files are excluded.
      File('${themeDir.path}/tokens.dart').writeAsStringSync('''
final c = base.withValues(alpha: 0.5);
''');
      // Exact match + multiline exact match should fail with token suggestions.
      File('${uiDir.path}/sample.dart').writeAsStringSync('''
final a = c.withValues(alpha: 0.5);
final b = c.withValues(
  alpha: 0.12,
);
final shorthand = c.withValues(alpha: .5);
final exponent = c.withValues(alpha: 5e-1);
final okZero = c.withValues(alpha: 0.0);
final okOne = c.withValues(alpha: 1);
// c.withValues(alpha: 0.25)
const s = "c.withValues(alpha: 0.35)";
''');
      final exactViolations = <String>[];
      final okExactFail = runAppOpacityTokenGate(
        'self-check-opacity-exact',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {},
        exactViolationsOut: exactViolations,
      );
      expect(
        !okExactFail &&
            exactViolations.length == 4 &&
            exactViolations[0].contains('AppOpacity.half') &&
            exactViolations[1].contains('AppOpacity.tintMedium') &&
            exactViolations[2].contains('AppOpacity.half') &&
            exactViolations[3].contains('AppOpacity.half'),
        'opacity-gate-exact-match',
        'expected 4 exact violations with suggestions, got ok=$okExactFail violations=$exactViolations',
      );

      // Off-scale ratchet: passes when baseline matches, fails on regression or stale baseline.
      File('${uiDir.path}/sample.dart').writeAsStringSync('''
final off = c.withValues(alpha: 0.77);
final okZero = c.withValues(alpha: 0);
final okOne = c.withValues(alpha: 1.0);
final okToken = c.withValues(alpha: AppOpacity.half);
''');
      final okBaselinePass = runAppOpacityTokenGate(
        'self-check-opacity-baseline-pass',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {'lib/ui/features/demo/sample.dart': 1},
      );
      expect(
        okBaselinePass,
        'opacity-gate-offscale-baseline-pass',
        'expected matching off-scale baseline to pass',
      );
      final okRegressionFail = runAppOpacityTokenGate(
        'self-check-opacity-regression',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {},
      );
      expect(
        !okRegressionFail,
        'opacity-gate-offscale-regression-fail',
        'expected unbaselined off-scale opacity to fail',
      );
      final okStaleFail = runAppOpacityTokenGate(
        'self-check-opacity-stale',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {'lib/ui/features/demo/sample.dart': 2},
      );
      expect(
        !okStaleFail,
        'opacity-gate-offscale-stale-fail',
        'expected stale off-scale baseline to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 14. AppRadius token gate self-check (multiline Radius.circular, theme exclusion, masking).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_radius_self_check_',
    );
    try {
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);
      final featureDir = Directory('${tempDir.path}/lib/ui/features')
        ..createSync(recursive: true);
      File('${themeDir.path}/tokens.dart').writeAsStringSync('''
final themeR = BorderRadius.circular(8);
''');
      File('${featureDir.path}/sample.dart').writeAsStringSync('''
// BorderRadius.circular(4)
const s = "Radius.circular(3)";
final ok = BorderRadius.circular(AppRadius.sm);
final bad1 = BorderRadius.circular(8);
final bad2 = Radius.circular(
  3,
);
''');
      final violations = <String>[];
      final okBad = runAppRadiusTokenGate(
        'self-check-radius-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: violations,
      );
      expect(
        !okBad &&
            violations.length == 2 &&
            violations[0].startsWith('lib/ui/features/sample.dart:4:') &&
            violations[1].startsWith('lib/ui/features/sample.dart:5:'),
        'radius-gate-catches-single-and-multiline',
        'expected 2 violations at lines 4 and 5, got ok=$okBad violations=$violations',
      );
      File('${featureDir.path}/sample.dart').writeAsStringSync('''
final ok1 = BorderRadius.circular(AppRadius.sm);
final ok2 = Radius.circular(
  AppRadius.xs,
);
''');
      final cleanViolations = <String>[];
      final okClean = runAppRadiusTokenGate(
        'self-check-radius-clean',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: cleanViolations,
      );
      expect(
        okClean && cleanViolations.isEmpty,
        'radius-gate-clean-passes',
        'expected clean radius fixture to pass, got ok=$okClean violations=$cleanViolations',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 15. Monospace token gate self-check (raw literals, comment masking, theme exclusion).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_mono_self_check_',
    );
    try {
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);
      final featureDir = Directory('${tempDir.path}/lib/ui/features')
        ..createSync(recursive: true);
      File('${themeDir.path}/app_theme.dart').writeAsStringSync('''
const mono = 'monospace';
''');
      File('${featureDir.path}/sample.dart').writeAsStringSync('''
// fontFamily: 'monospace'
const bad1 = 'monospace';
const bad2 = "monospace";
''');
      final violations = <String>[];
      final okBad = runMonospaceTokenGate(
        'self-check-mono-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        violationsOut: violations,
      );
      expect(
        !okBad &&
            violations.length == 2 &&
            violations[0].startsWith('lib/ui/features/sample.dart:2:') &&
            violations[1].startsWith('lib/ui/features/sample.dart:3:'),
        'mono-gate-catches-two',
        'expected 2 monospace violations at lines 2 and 3, got ok=$okBad violations=$violations',
      );
      File('${featureDir.path}/sample.dart').writeAsStringSync('''
// fontFamily: 'monospace'
final ok = AppTheme.monoFontFamily;
''');
      final okClean = runMonospaceTokenGate(
        'self-check-mono-clean',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
      );
      expect(
        okClean,
        'mono-gate-clean-passes',
        'expected clean monospace fixture to pass',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 16. L10n hygiene gate self-check (clean, missing key, placeholder mismatch, unused key).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_l10n_self_check_',
    );
    try {
      final l10nDir = Directory('${tempDir.path}/lib/l10n')
        ..createSync(recursive: true);
      final uiDir = Directory('${tempDir.path}/lib/ui')
        ..createSync(recursive: true);
      File('${uiDir.path}/usage.dart').writeAsStringSync('''
String render(dynamic l10n) => l10n.helloUser('a');
''');
      File('${l10nDir.path}/app_en.arb').writeAsStringSync('''
{
  "@@locale": "en",
  "helloUser": "Hello {name}",
  "@helloUser": { "placeholders": { "name": {} } }
}
''');
      File('${l10nDir.path}/app_zh.arb').writeAsStringSync('''
{
  "@@locale": "zh",
  "helloUser": "你好 {name}",
  "@helloUser": { "placeholders": { "name": {} } }
}
''');
      expect(
        runL10nHygieneGate(
          'self-check-l10n-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'l10n-gate-clean-passes',
        'expected valid symmetric ARB fixture to pass',
      );

      // Missing key in ZH.
      File('${l10nDir.path}/app_zh.arb')
          .writeAsStringSync('{"@@locale": "zh"}');
      expect(
        !runL10nHygieneGate(
          'self-check-l10n-missing',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'l10n-gate-missing-key-fails',
        'expected missing ZH key to fail',
      );

      // Placeholder mismatch.
      File('${l10nDir.path}/app_zh.arb').writeAsStringSync('''
{
  "@@locale": "zh",
  "helloUser": "你好 {other}",
  "@helloUser": { "placeholders": { "other": {} } }
}
''');
      expect(
        !runL10nHygieneGate(
          'self-check-l10n-placeholder',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'l10n-gate-placeholder-mismatch-fails',
        'expected placeholder mismatch to fail',
      );

      // Unused key.
      File('${l10nDir.path}/app_en.arb').writeAsStringSync('''
{
  "@@locale": "en",
  "helloUser": "Hello {name}",
  "@helloUser": { "placeholders": { "name": {} } },
  "unusedKey": "Unused"
}
''');
      File('${l10nDir.path}/app_zh.arb').writeAsStringSync('''
{
  "@@locale": "zh",
  "helloUser": "你好 {name}",
  "@helloUser": { "placeholders": { "name": {} } },
  "unusedKey": "未使用"
}
''');
      expect(
        !runL10nHygieneGate(
          'self-check-l10n-unused',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'l10n-gate-unused-key-fails',
        'expected unused ARB key to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 17. Layer boundary gate self-check (cycles, relative export, hard boundary, baseline ratchet).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_layer_self_check_',
    );
    try {
      final coreDir = Directory('${tempDir.path}/lib/core')
        ..createSync(recursive: true);
      final dataDir = Directory('${tempDir.path}/lib/data')
        ..createSync(recursive: true);
      File('${coreDir.path}/a.dart').writeAsStringSync('const a = 1;\n');
      File('${dataDir.path}/d.dart').writeAsStringSync(
        "import 'package:novelai_harness/core/a.dart';\nconst d = a;\n",
      );
      expect(
        runLayerBoundaryGate(
          'self-check-layer-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          dataToFlutterUiBaseline: const {},
          uiToCoreHarnessBaseline: const {},
          settingsStudioCrossFeatureBaseline: const {},
        ),
        'layer-gate-clean-passes',
        'expected clean layered fixture to pass',
      );

      // Cycle + hard violation (core->data) + relative export.
      File('${coreDir.path}/a.dart').writeAsStringSync('''
import
  'package:novelai_harness/data/d.dart';
import 'package:novelai_harness/core/b.dart';
export 'b.dart';
''');
      File('${coreDir.path}/b.dart').writeAsStringSync('''
import 'package:novelai_harness/core/a.dart';
''');
      final violations = <String>[];
      final okBad = runLayerBoundaryGate(
        'self-check-layer-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        dataToFlutterUiBaseline: const {},
        uiToCoreHarnessBaseline: const {},
        settingsStudioCrossFeatureBaseline: const {},
        violationsOut: violations,
      );
      expect(
        !okBad &&
            violations.any((v) => v.startsWith('[cycle]')) &&
            violations.any((v) => v.startsWith('[core->data]')) &&
            violations.any((v) => v.contains("export 'b.dart'")),
        'layer-gate-catches-cycle-hard-and-relative-export',
        'expected cycle, core->data, and relative export violations, got ok=$okBad violations=$violations',
      );

      // Baseline ratchet check for data->flutter_ui.
      File('${coreDir.path}/a.dart').writeAsStringSync('const a = 1;\n');
      File('${coreDir.path}/b.dart').deleteSync();
      File('${dataDir.path}/d.dart')
          .writeAsStringSync("import 'dart:ui';\nconst d = 1;\n");
      expect(
        runLayerBoundaryGate(
          'self-check-layer-baseline-pass',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          dataToFlutterUiBaseline: const {'lib/data/d.dart': 1},
          uiToCoreHarnessBaseline: const {},
          settingsStudioCrossFeatureBaseline: const {},
        ),
        'layer-gate-baseline-pass',
        'expected matching data->flutter_ui baseline to pass',
      );
      expect(
        !runLayerBoundaryGate(
          'self-check-layer-baseline-stale',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          dataToFlutterUiBaseline: const {'lib/data/d.dart': 2},
          uiToCoreHarnessBaseline: const {},
          settingsStudioCrossFeatureBaseline: const {},
        ),
        'layer-gate-baseline-stale-fails',
        'expected stale data->flutter_ui baseline to fail',
      );

      // Generalized cross-feature isolation across onboarding, studio, settings, and arbitrary features.
      File('${dataDir.path}/d.dart').writeAsStringSync('const d = 1;\n');
      final onboardingDir = Directory(
        '${tempDir.path}/lib/ui/features/onboarding/widgets',
      )..createSync(recursive: true);
      final studioDir = Directory(
        '${tempDir.path}/lib/ui/features/studio/widgets',
      )..createSync(recursive: true);
      final settingsDir = Directory(
        '${tempDir.path}/lib/ui/features/settings/widgets',
      )..createSync(recursive: true);
      final alphaDir = Directory('${tempDir.path}/lib/ui/features/alpha/views')
        ..createSync(recursive: true);
      final betaDir = Directory('${tempDir.path}/lib/ui/features/beta/views')
        ..createSync(recursive: true);

      File('${onboardingDir.path}/helper.dart')
          .writeAsStringSync('const h = 1;\n');
      File('${onboardingDir.path}/step.dart').writeAsStringSync(
        "import 'package:novelai_harness/ui/features/onboarding/widgets/helper.dart';\nconst s = h;\n",
      );
      File('${studioDir.path}/panel.dart').writeAsStringSync('const p = 1;\n');
      File('${settingsDir.path}/tab.dart').writeAsStringSync('const t = 1;\n');
      File('${alphaDir.path}/a_view.dart').writeAsStringSync('const av = 1;\n');
      File('${betaDir.path}/b_view.dart').writeAsStringSync('const bv = 1;\n');

      expect(
        runLayerBoundaryGate(
          'self-check-layer-same-feature-ok',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          dataToFlutterUiBaseline: const {},
          uiToCoreHarnessBaseline: const {},
          settingsStudioCrossFeatureBaseline: const {},
        ),
        'layer-gate-same-feature-passes',
        'expected intra-feature onboarding import to pass',
      );

      File('${onboardingDir.path}/step.dart').writeAsStringSync(
        "import 'package:novelai_harness/ui/features/studio/widgets/panel.dart';\n"
        "import 'package:novelai_harness/ui/features/settings/widgets/tab.dart';\n",
      );
      File('${studioDir.path}/panel.dart').writeAsStringSync(
        "import 'package:novelai_harness/ui/features/onboarding/widgets/helper.dart';\n",
      );
      File('${alphaDir.path}/a_view.dart').writeAsStringSync(
        "import 'package:novelai_harness/ui/features/beta/views/b_view.dart';\n",
      );

      final crossFeatureViolations = <String>[];
      final okCrossFeature = runLayerBoundaryGate(
        'self-check-layer-cross-feature-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        dataToFlutterUiBaseline: const {},
        uiToCoreHarnessBaseline: const {},
        settingsStudioCrossFeatureBaseline: const {},
        violationsOut: crossFeatureViolations,
      );
      expect(
        !okCrossFeature &&
            crossFeatureViolations.any(
              (v) => v.startsWith('[cross_feature:onboarding->studio]'),
            ) &&
            crossFeatureViolations.any(
              (v) => v.startsWith('[cross_feature:onboarding->settings]'),
            ) &&
            crossFeatureViolations.any(
              (v) => v.startsWith('[cross_feature:studio->onboarding]'),
            ) &&
            crossFeatureViolations.any(
              (v) => v.startsWith('[cross_feature:alpha->beta]'),
            ),
        'layer-gate-blocks-generalized-cross-feature-imports',
        'expected cross_feature violations for onboarding/studio/settings/alpha->beta, got ok=$okCrossFeature violations=$crossFeatureViolations',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 18. Empty catch gate self-check (catch / on / catchError + baseline ratchet).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_empty_catch_self_check_',
    );
    try {
      final libDir = Directory('${tempDir.path}/lib')
        ..createSync(recursive: true);
      File('${libDir.path}/sample.dart').writeAsStringSync('''
Future<void> run() async {
  try {
    throw const FormatException();
  } on FormatException {}
  try {
    throw Exception();
  } catch (e) {}
  await Future<void>.value().catchError((_) {});
}
''');
      expect(
        !runEmptyCatchGate(
          'self-check-empty-catch-fail',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {},
          onClauseBaseline: const {},
          catchErrorBaseline: const {},
        ),
        'empty-catch-gate-unbaselined-fails',
        'expected unbaselined empty catch/on/catchError to fail',
      );
      expect(
        runEmptyCatchGate(
          'self-check-empty-catch-baseline-pass',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {'lib/sample.dart': 1},
          onClauseBaseline: const {'lib/sample.dart': 1},
          catchErrorBaseline: const {'lib/sample.dart': 1},
        ),
        'empty-catch-gate-baseline-pass',
        'expected matching empty catch baselines to pass',
      );
      expect(
        !runEmptyCatchGate(
          'self-check-empty-catch-stale-fail',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {'lib/sample.dart': 2},
          onClauseBaseline: const {'lib/sample.dart': 1},
          catchErrorBaseline: const {'lib/sample.dart': 1},
        ),
        'empty-catch-gate-stale-baseline-fails',
        'expected stale empty catch baseline to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 19. debugPrint gate self-check (allowed DiagnosticLogger sink in main.dart vs raw call).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_debug_print_self_check_',
    );
    try {
      final libDir = Directory('${tempDir.path}/lib')
        ..createSync(recursive: true);
      File('${libDir.path}/main.dart').writeAsStringSync('''
void main() {
  DiagnosticLogger.setSink((msg) {
    debugPrint(msg);
  });
  // debugPrint('commented');
  const s = "debugPrint('string')";
}
''');
      expect(
        runDebugPrintGate(
          'self-check-debug-print-allowed',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'debug-print-gate-allowed-sink-passes',
        'expected DiagnosticLogger.setSink callback in lib/main.dart to pass',
      );
      File('${libDir.path}/leak.dart').writeAsStringSync('''
void log() => debugPrint('raw');
''');
      expect(
        !runDebugPrintGate(
          'self-check-debug-print-raw',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'debug-print-gate-raw-call-fails',
        'expected raw debugPrint outside DiagnosticLogger sink to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 20. UI chrome token gate self-check (BoxShadow, Theme.of(context).brightness, theme exclusion).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_chrome_self_check_',
    );
    try {
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);
      final featureDir = Directory('${tempDir.path}/lib/ui/features')
        ..createSync(recursive: true);
      File('${themeDir.path}/shadows.dart').writeAsStringSync('''
final s = BoxShadow(blurRadius: 4);
final b = Theme.of(context).brightness;
''');
      File('${featureDir.path}/clean.dart').writeAsStringSync('''
// BoxShadow(blurRadius: 2)
const t = "Theme.of(context).brightness";
final ok1 = context.shadowSubtle;
final ok2 = context.isDarkMode;
''');
      expect(
        runUiChromeTokenGate(
          'self-check-chrome-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'chrome-gate-clean-passes',
        'expected clean chrome fixture to pass',
      );
      File('${featureDir.path}/bad.dart').writeAsStringSync('''
final s = BoxShadow(blurRadius: 4);
final b = Theme.of(context).brightness;
''');
      expect(
        !runUiChromeTokenGate(
          'self-check-chrome-bad',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'chrome-gate-catches-shadow-and-brightness',
        'expected inline BoxShadow and Theme.of(context).brightness to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 21. About version sync gate self-check (matching, mismatched, missing fromEnvironment).
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_about_version_self_check_',
    );
    try {
      final aboutDir = Directory(
        '${tempDir.path}/lib/ui/features/settings/widgets',
      )..createSync(recursive: true);
      File('${tempDir.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nversion: 1.2.3+45\n');
      File('${aboutDir.path}/about_settings_tab.dart').writeAsStringSync('''
class AboutSettingsTab {
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.2.3',
  );
  static const String buildNumber = String.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: '45',
  );
}
''');
      expect(
        runAboutVersionSyncGate(
          'self-check-about-version-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'about-version-sync-gate-clean-passes',
        'expected matching pubspec.yaml and about_settings_tab.dart to pass',
      );

      // Mismatched build number should fail.
      File('${aboutDir.path}/about_settings_tab.dart').writeAsStringSync('''
class AboutSettingsTab {
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.2.3',
  );
  static const String buildNumber = String.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: '44',
  );
}
''');
      expect(
        !runAboutVersionSyncGate(
          'self-check-about-version-mismatch',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'about-version-sync-gate-mismatch-fails',
        'expected mismatched build number to fail',
      );

      // Missing String.fromEnvironment declaration should fail.
      File('${aboutDir.path}/about_settings_tab.dart').writeAsStringSync('''
class AboutSettingsTab {
  static const String appVersion = '1.2.3';
  static const String buildNumber = '45';
}
''');
      expect(
        !runAboutVersionSyncGate(
          'self-check-about-version-missing-env',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'about-version-sync-gate-missing-env-fails',
        'expected missing String.fromEnvironment declaration to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 13. Cloudflare Worker asset & build hash sync gate self-check.
  {
    final tempDir = Directory.systemTemp.createTempSync(
      'gates_worker_sync_check_',
    );
    try {
      final srcDir = Directory(
        '${tempDir.path}/cloudflare/prompt-library-sync/src',
      )..createSync(recursive: true);
      final assetDir = Directory('${tempDir.path}/assets/cloudflare_worker')
        ..createSync(recursive: true);
      final bundleDir = Directory('${tempDir.path}/lib/data/models/cloud_sync')
        ..createSync(recursive: true);

      const workerJs =
          'export default { fetch() { return new Response("ok"); } };\n';
      const draftConstantsJs =
          "export const PROTOCOL_VERSION = 2;\nexport const WORKER_VERSION = '2.1.0';\nexport const WORKER_BUILD_HASH = 'placeholder';\n";
      final expectedHash = computeCloudflareWorkerBuildHash({
        'constants.js': draftConstantsJs,
        'worker.js': workerJs,
      });
      final cleanConstantsJs =
          "export const PROTOCOL_VERSION = 2;\nexport const WORKER_VERSION = '2.1.0';\nexport const WORKER_BUILD_HASH = '$expectedHash';\n";

      File('${srcDir.path}/worker.js').writeAsStringSync(workerJs);
      File('${srcDir.path}/constants.js').writeAsStringSync(cleanConstantsJs);
      File('${assetDir.path}/worker.js').writeAsStringSync(workerJs);
      File('${assetDir.path}/constants.js').writeAsStringSync(cleanConstantsJs);
      File('${tempDir.path}/cloudflare/prompt-library-sync/wrangler.toml')
          .writeAsStringSync('''
name = "novelai-prompt-library-sync"
main = "src/worker.js"
compatibility_date = "2026-01-01"
''');
      File('${bundleDir.path}/cloudflare_worker_bundle.dart')
          .writeAsStringSync('''
abstract final class CloudflareWorkerBundle {
  static const int protocolVersion = 2;
  static const String workerVersion = '2.1.0';
  static const String workerBuildHash = '$expectedHash';
  static const String compatibilityDate = '2026-01-01';
  static const String mainModule = 'worker.js';
  static const List<String> moduleFiles = <String>['constants.js', 'worker.js'];
}
''');

      expect(
        runCloudflareWorkerSyncGate(
          'self-check-worker-sync-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'worker-sync-gate-clean-passes',
        'expected matching worker assets and build hash to pass',
      );

      File('${assetDir.path}/worker.js').writeAsStringSync('// drifted\n');
      expect(
        !runCloudflareWorkerSyncGate(
          'self-check-worker-sync-drift',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'worker-sync-gate-drift-fails',
        'expected drifted worker asset file to fail',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 25. Dev story auto-registry codegen & sync gate + ui/developer unidirectional boundary.
  {
    final tempDir = Directory.systemTemp.createTempSync('gates_dev_stories_');
    try {
      final storiesDir = Directory('${tempDir.path}/$kDevStoriesDirRelPath')
        ..createSync(recursive: true);
      final storyFile = File('${storiesDir.path}/demo_story.dart');
      storyFile.writeAsStringSync(
        "import 'package:flutter/material.dart';\n"
        "import 'package:novelai_harness/ui/developer/dev_story.dart';\n"
        '/* outer /* nested @DevStory(id: \'fake.comment\') */ */\n'
        "const _tripleFake = '''\n"
        "@DevStory(id: 'fake.triple', category: DevStoryCategory.core, title: 'No', icon: Icons.close)\n"
        "''';\n"
        "String _interpFake(String x) => 'prefix \${\"@DevStory(id: 'fake.interp')\"} \$x';\n"
        '@DevStory(\n'
        "  id: 'core.demo',\n"
        '  /* outer /* nested arg comment */ */\n'
        '  category: DevStoryCategory.core,\n'
        "  title: 'Demo Story',\n"
        '  icon: /* inline */ Icons.star_rounded,\n'
        ')\n'
        '/* outer /* nested comment before fn */ */\n'
        'Widget buildDemoStory(BuildContext context, DevStoryContext ctx) =>\n'
        '    const SizedBox.shrink();\n',
      );
      final generated = generateDevStoryRegistry(rootDir: tempDir.path);
      expect(
        generated.ok && generated.stories.length == 1,
        'dev-story-codegen-parses',
        'expected 1 parsed story, errors=${generated.errors}',
      );
      final regFile = File('${tempDir.path}/$kDevStoryRegistryRelPath')
        ..writeAsStringSync(generated.generatedSource);
      expect(
        runDevStoryRegistrySyncGate(
          'self-check-dev-story-sync-ok',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'dev-story-sync-gate-passes',
        'expected freshly generated story registry to pass',
      );
      regFile.writeAsStringSync('// stale\n');
      expect(
        !runDevStoryRegistrySyncGate(
          'self-check-dev-story-sync-stale',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        'dev-story-sync-gate-stale-fails',
        'expected stale story registry to fail',
      );

      final syntaxFile = File('${storiesDir.path}/syntax_story.dart');
      syntaxFile.writeAsStringSync(
        "import 'package:flutter/material.dart';\n"
        "import 'package:novelai_harness/ui/developer/dev_story.dart';\n"
        '@DevStory(\n'
        '  /* outer /* nested ) block comment */ still comment */\n'
        "  id: 'core.syntax',\n"
        '  category: DevStoryCategory.core,\n'
        '  title:\n'
        "      'Adjacent '\n"
        "      'Multi-line ' r'Raw (Title)',\n"
        "  subtitle: '''Triple\n"
        "Quoted ) Subtitle''',\n"
        '  icon: Icons.code_rounded,\n'
        '  width: 420,\n'
        '  estimatedHeight: 510,\n'
        ')\n'
        '/* comment before pragma */\n'
        "@pragma('vm:entry-point')\n"
        'Widget buildSyntaxStory(BuildContext context, DevStoryContext ctx) =>\n'
        '    const SizedBox.shrink();\n',
      );
      final parsedSyntax = generateDevStoryRegistry(rootDir: tempDir.path);
      final syntaxStory = parsedSyntax.stories
          .where((s) => s.id == 'core.syntax')
          .firstOrNull;
      expect(
        parsedSyntax.ok &&
            syntaxStory != null &&
            syntaxStory.titleLiteral == "'Adjacent Multi-line Raw (Title)'" &&
            syntaxStory.subtitleLiteral == r"'Triple\nQuoted ) Subtitle'",
        'dev-story-codegen-parses-hardened-syntax',
        'expected hardened syntax to parse cleanly, errors=${parsedSyntax.errors}, story=${syntaxStory?.titleLiteral} / ${syntaxStory?.subtitleLiteral}',
      );
      syntaxFile.deleteSync();

      final badDimsFile = File('${storiesDir.path}/bad_dims_story.dart');
      badDimsFile.writeAsStringSync(
        "import 'package:flutter/material.dart';\n"
        "import 'package:novelai_harness/ui/developer/dev_story.dart';\n"
        '@DevStory(\n'
        "  id: 'core.bad_dims',\n"
        '  category: DevStoryCategory.core,\n'
        "  title: 'Bad Dims',\n"
        '  icon: Icons.error_outline,\n'
        '  width: 0,\n'
        '  estimatedHeight: -10,\n'
        ')\n'
        'Widget buildBadDimsStory(BuildContext context, DevStoryContext ctx) =>\n'
        '    const SizedBox.shrink();\n',
      );
      final parsedBadDims = generateDevStoryRegistry(rootDir: tempDir.path);
      expect(
        !parsedBadDims.ok &&
            parsedBadDims.errors.any((e) => e.contains('width')),
        'dev-story-codegen-rejects-non-positive-dims',
        'expected non-positive width/estimatedHeight to fail, errors=${parsedBadDims.errors}',
      );
      badDimsFile.deleteSync();

      final vmFile = File(
        '${tempDir.path}/lib/ui/features/studio/view_models/mock_vm.dart',
      )..createSync(recursive: true);
      vmFile.writeAsStringSync('class MockVm {}\n');
      final badDevFile = File('${tempDir.path}/lib/ui/developer/bad_dev.dart')
        ..createSync(recursive: true);
      badDevFile.writeAsStringSync(
        "import 'package:novelai_harness/ui/features/studio/view_models/mock_vm.dart';\n",
      );
      final badFeatureFile = File(
        '${tempDir.path}/lib/ui/features/settings/widgets/bad_settings.dart',
      )..createSync(recursive: true);
      badFeatureFile.writeAsStringSync(
        "import 'package:novelai_harness/ui/developer/bad_dev.dart';\n",
      );
      final boundaryViolations = <String>[];
      final okBoundary = runLayerBoundaryGate(
        'self-check-dev-boundary',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        dataToFlutterUiBaseline: const <String, int>{},
        uiToCoreHarnessBaseline: const <String, int>{},
        settingsStudioCrossFeatureBaseline: const <String, int>{},
        violationsOut: boundaryViolations,
      );
      expect(
        !okBoundary &&
            boundaryViolations.any((v) => v.contains('[ui_developer->vm]')) &&
            boundaryViolations.any(
              (v) => v.contains('[non_dev->ui_developer]'),
            ),
        'dev-boundary-gate-blocks-vm-and-reverse-import',
        'expected [ui_developer->vm] and [non_dev->ui_developer], got: $boundaryViolations',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  // 26. AppMotion token gate & Opacity(opacity: ...) token check self-check.
  {
    final tempDir = Directory.systemTemp.createTempSync('gates_motion_self_');
    try {
      final studioDir = Directory(
        '${tempDir.path}/lib/ui/features/studio/widgets',
      )..createSync(recursive: true);
      final themeDir = Directory('${tempDir.path}/lib/ui/core/theme')
        ..createSync(recursive: true);

      // Theme files are exempt from both gates.
      File('${themeDir.path}/app_motion.dart').writeAsStringSync(
        'const d = Duration(milliseconds: 250);\n'
        'final c = curve.flipped;\n',
      );
      File('${studioDir.path}/clean_widget.dart').writeAsStringSync(
        'const d = AppMotionDurations.fast;\n'
        'const c = AppMotionCurves.smoothOutReverse;\n'
        'final o = Opacity(opacity: AppOpacity.mutedHover, child: w);\n'
        'final oZero = Opacity(opacity: 0.0, child: w);\n',
      );

      expect(
        runAppMotionTokenGate(
          'self-check-motion-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          baseline: const {},
        ),
        'motion-gate-clean-passes',
        'expected clean motion fixture to pass',
      );
      expect(
        runAppOpacityTokenGate(
          'self-check-opacity-widget-clean',
          scriptStart,
          rootDir: tempDir.path,
          emitOutput: false,
          baseline: const {},
        ),
        'opacity-widget-clean-passes',
        'expected clean Opacity(opacity: AppOpacity.*) fixture to pass',
      );

      // Failing motion fixture: raw Duration(milliseconds: ...) + runtime .flipped.
      File('${studioDir.path}/bad_motion.dart').writeAsStringSync(
        'final a = const Duration(milliseconds: 180);\n'
        'final b = AppMotionCurves.smoothOut.flipped;\n',
      );
      final motionViolations = <String>[];
      final okBadMotion = runAppMotionTokenGate(
        'self-check-motion-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {},
        violationsOut: motionViolations,
      );
      expect(
        !okBadMotion &&
            motionViolations.any((v) => v.startsWith('[raw_duration]')) &&
            motionViolations.any((v) => v.startsWith('[flipped_curve]')),
        'motion-gate-catches-raw-duration-and-flipped',
        'expected raw_duration and flipped_curve violations, got ok=$okBadMotion violations=$motionViolations',
      );

      // Failing Opacity(opacity: ...) fixture: exact-scale 0.60 and off-scale 0.58.
      File('${studioDir.path}/bad_opacity.dart').writeAsStringSync(
        'final exact = Opacity(opacity: 0.60, child: w);\n'
        'final offScale = Opacity(opacity: 0.58, child: w);\n',
      );
      final opacityExactViolations = <String>[];
      final okBadOpacity = runAppOpacityTokenGate(
        'self-check-opacity-widget-bad',
        scriptStart,
        rootDir: tempDir.path,
        emitOutput: false,
        baseline: const {},
        exactViolationsOut: opacityExactViolations,
      );
      expect(
        !okBadOpacity &&
            opacityExactViolations.any(
              (v) => v.contains('AppOpacity.mutedHover'),
            ),
        'opacity-gate-catches-opacity-widget-literals',
        'expected Opacity(opacity: 0.60/0.58) to fail with AppOpacity.mutedHover suggestion, got ok=$okBadOpacity exact=$opacityExactViolations',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }

  if (failures.isNotEmpty) {
    reporter.error('[gates] self-check 失败 (${failures.length} 项)：');
    for (final f in failures) {
      reporter.error('  - $f');
    }
    return reporter.fail('${failures.length} 项失败');
  }

  reporter.info('[gates] self-check 全部通过 ($passed 项断言)。');
  return reporter.pass();
}

List<String> _extractGitleaksAllowlistPaths(String tomlContent) {
  final lines = tomlContent.split(RegExp(r'\r?\n'));
  var inAllowlist = false;
  var inPathsArray = false;
  final pathsBuffer = StringBuffer();

  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (!inPathsArray) {
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      if (trimmed.startsWith('[')) {
        inAllowlist = trimmed == '[allowlist]';
        continue;
      }
      if (!inAllowlist) continue;
      final match = RegExp(r'^paths\s*=\s*(\[.*)$').firstMatch(trimmed);
      if (match != null) {
        final rest = match.group(1)!;
        pathsBuffer.writeln(rest);
        if (rest.contains(']')) {
          break;
        }
        inPathsArray = true;
      }
    } else {
      pathsBuffer.writeln(rawLine);
      if (trimmed.contains(']')) {
        break;
      }
    }
  }

  final rawArray = pathsBuffer.toString();
  final entryPattern = RegExp(
    r"'''([^']*)'''|"
    r'"""([^"]*)"""|'
    r"'([^']*)'|"
    r'"([^"]*)"',
  );
  final result = <String>[];
  for (final m in entryPattern.allMatches(rawArray)) {
    final value = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4);
    if (value != null && value.isNotEmpty) {
      result.add(value);
    }
  }
  return result;
}

/// Explicitly justified tracked-safe `.gitleaks.toml` `[allowlist].paths` entries.
/// Empty by default so any tracked exemption requires explicit code review.
const Map<String, String> kJustifiedTrackedGitleaksAllowlistPatterns = {};

String? _extractLeadingAllowlistDirPrefix(String pattern) {
  final regex = RegExp(r'^\^([A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*)/');
  return regex.firstMatch(pattern)?.group(1);
}

bool _isDirIgnoredByGitignore(String dirPrefix, String gitignoreContent) {
  var ignored = false;
  for (final rawLine in gitignoreContent.split(RegExp(r'\r?\n'))) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final isNegated = trimmed.startsWith('!');
    var rule = isNegated ? trimmed.substring(1).trim() : trimmed;
    if (rule.startsWith('/')) {
      rule = rule.substring(1);
    }
    if (rule.endsWith('/**')) {
      rule = rule.substring(0, rule.length - 3);
    } else if (rule.endsWith('/*')) {
      rule = rule.substring(0, rule.length - 2);
    } else if (rule.endsWith('/')) {
      rule = rule.substring(0, rule.length - 1);
    }
    if (rule.isEmpty) continue;
    if (rule == dirPrefix || dirPrefix.startsWith('$rule/')) {
      ignored = !isNegated;
    }
  }
  return ignored;
}

bool _isGitleaksAllowlistPatternCovered({
  required String pattern,
  required String gitignoreContent,
  Map<String, String>? justifiedTrackedPatterns,
}) {
  final justified =
      justifiedTrackedPatterns ?? kJustifiedTrackedGitleaksAllowlistPatterns;
  if (justified.containsKey(pattern)) {
    return true;
  }
  final dirPrefix = _extractLeadingAllowlistDirPrefix(pattern);
  if (dirPrefix == null) {
    return false;
  }
  return _isDirIgnoredByGitignore(dirPrefix, gitignoreContent);
}

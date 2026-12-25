import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';

import '../tool/gates/static_gates.dart';

void main() {
  group('AppTheme monospace token & theme integrity', () {
    test('monoStyle preserves monospace font family and CJK fallback', () {
      final style = AppTheme.monoStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppTheme.textPrimary,
        height: 1.4,
      );

      expect(style.fontFamily, AppTheme.monoFontFamily);
      expect(style.fontFamily, 'monospace');
      expect(style.fontFamilyFallback, AppTheme.monoFontFamilyFallback);
      expect(style.fontFamilyFallback, const [AppTheme.fontFamily]);
      expect(style.fontSize, 13);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.color, AppTheme.textPrimary);
      expect(style.height, 1.4);
    });

    test('lightTheme and darkTheme build cleanly with AppRadius tokens', () {
      final light = AppTheme.lightTheme;
      final dark = AppTheme.darkTheme;

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.inputDecorationTheme.border, isA<OutlineInputBorder>());
      expect(dark.inputDecorationTheme.border, isA<OutlineInputBorder>());
      expect(light.cardTheme.shape, isA<RoundedRectangleBorder>());
      expect(dark.cardTheme.shape, isA<RoundedRectangleBorder>());
    });
  });

  group('runMonospaceTokenGate', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('mono_gate_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void writeFile(String relPath, String content) {
      final file = File('${tempDir.path}/$relPath');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test('passes on clean files, theme files, and comments', () {
      writeFile(
        'lib/ui/core/theme/app_theme.dart',
        "const mono = 'monospace';\n",
      );
      writeFile(
        'lib/ui/features/sample.dart',
        "// 'monospace' in comment is ignored\n"
            '/* "monospace" in block comment is ignored */\n'
            'final style = AppTheme.monoStyle(fontSize: 12);\n',
      );

      expect(
        runMonospaceTokenGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isTrue,
      );
    });

    test('rejects single-quoted and double-quoted raw monospace literals', () {
      writeFile(
        'lib/ui/features/bad_single.dart',
        "const s = TextStyle(fontFamily: 'monospace');\n",
      );
      expect(
        runMonospaceTokenGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );

      File('${tempDir.path}/lib/ui/features/bad_single.dart').deleteSync();
      writeFile(
        'lib/ui/features/bad_double.dart',
        'const s = TextStyle(fontFamily: "monospace");\n',
      );
      expect(
        runMonospaceTokenGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );
    });
  });

  group('runL10nHygieneGate', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('l10n_gate_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void writeFile(String relPath, String content) {
      final file = File('${tempDir.path}/$relPath');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    void writeValidFixture({
      Map<String, Object?>? en,
      Map<String, Object?>? zh,
      String dartSource = 'final a = l10n.helloName("world");\n',
    }) {
      writeFile(
        'lib/l10n/app_en.arb',
        jsonEncode(
          en ??
              {
                '@@locale': 'en',
                'helloName': 'Hello {name}',
                '@helloName': {
                  'placeholders': {
                    'name': {'type': 'String'},
                  },
                },
              },
        ),
      );
      writeFile(
        'lib/l10n/app_zh.arb',
        jsonEncode(
          zh ??
              {
                '@@locale': 'zh',
                'helloName': '你好 {name}',
                '@helloName': {
                  'placeholders': {
                    'name': {'type': 'String'},
                  },
                },
              },
        ),
      );
      writeFile('lib/main.dart', dartSource);
    }

    test('passes when ARB keys, metadata, placeholders, and usages match', () {
      writeValidFixture();
      expect(
        runL10nHygieneGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isTrue,
      );
    });

    test('fails when a key is missing in one locale', () {
      writeValidFixture(
        en: {'@@locale': 'en', 'helloName': 'Hello', 'extraKey': 'Extra'},
        zh: {'@@locale': 'zh', 'helloName': '你好'},
        dartSource: 'final a = l10n.helloName; final b = l10n.extraKey;\n',
      );
      expect(
        runL10nHygieneGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );
    });

    test('fails on orphaned @-metadata block', () {
      writeValidFixture(
        en: {
          '@@locale': 'en',
          'helloName': 'Hello',
          '@ghostKey': {'description': 'Orphan'},
        },
        zh: {'@@locale': 'zh', 'helloName': '你好'},
      );
      expect(
        runL10nHygieneGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );
    });

    test('fails on placeholder mismatch between locales or metadata', () {
      writeValidFixture(
        en: {'@@locale': 'en', 'helloName': 'Hello {name}'},
        zh: {'@@locale': 'zh', 'helloName': '你好 {user}'},
      );
      expect(
        runL10nHygieneGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );

      writeValidFixture(
        en: {
          '@@locale': 'en',
          'helloName': 'Hello {name}',
          '@helloName': {
            'placeholders': {
              'name': {'type': 'String'},
            },
          },
        },
        zh: {
          '@@locale': 'zh',
          'helloName': '你好 {name}',
          '@helloName': {
            'placeholders': {
              'other': {'type': 'String'},
            },
          },
        },
      );
      expect(
        runL10nHygieneGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
        ),
        isFalse,
      );
    });

    test(
      'fails on unreferenced key and ignores prefix-only substring match',
      () {
        writeValidFixture(
          en: {'@@locale': 'en', 'hello': 'Hello', 'helloExtended': 'Hello!'},
          zh: {'@@locale': 'zh', 'hello': '你好', 'helloExtended': '你好！'},
          dartSource:
              '// l10n.hello in comment\nfinal a = l10n.helloExtended;\n',
        );
        expect(
          runL10nHygieneGate(
            'test',
            DateTime.now(),
            rootDir: tempDir.path,
            emitOutput: false,
          ),
          isFalse,
        );
      },
    );
  });

  group('runEmptyCatchGate', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('empty_catch_gate_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void writeFile(String relPath, String content) {
      final file = File('${tempDir.path}/$relPath');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test('passes when actual empty handlers match baselines exactly', () {
      writeFile(
        'lib/sample.dart',
        'void f() {\n'
            '  try {} catch (_) {}\n'
            '  try {} on FormatException {}\n'
            '  Future<void>.value().catchError((_) {});\n'
            '}\n',
      );

      expect(
        runEmptyCatchGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {'lib/sample.dart': 1},
          onClauseBaseline: const {'lib/sample.dart': 1},
          catchErrorBaseline: const {'lib/sample.dart': 1},
        ),
        isTrue,
      );
    });

    test('fails on unlisted empty catch and comment-only catch', () {
      writeFile(
        'lib/sample.dart',
        'void f() {\n'
            '  try {} catch (_) { /* silent */ }\n'
            '}\n',
      );

      expect(
        runEmptyCatchGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {},
          onClauseBaseline: const {},
          catchErrorBaseline: const {},
        ),
        isFalse,
      );
    });

    test('fails on unlisted empty on-clause and empty catchError', () {
      writeFile(
        'lib/on_only.dart',
        'void f() {\n'
            '  try {} on StateError {}\n'
            '}\n',
      );
      expect(
        runEmptyCatchGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {},
          onClauseBaseline: const {},
          catchErrorBaseline: const {},
        ),
        isFalse,
      );

      File('${tempDir.path}/lib/on_only.dart').deleteSync();
      writeFile(
        'lib/ce_only.dart',
        'void f() {\n'
            '  Future<void>.value().catchError((Object e) {});\n'
            '}\n',
      );
      expect(
        runEmptyCatchGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {},
          onClauseBaseline: const {},
          catchErrorBaseline: const {},
        ),
        isFalse,
      );
    });

    test('fails symmetrically on stale baseline entries', () {
      writeFile('lib/clean.dart', 'void f() {}\n');

      expect(
        runEmptyCatchGate(
          'test',
          DateTime.now(),
          rootDir: tempDir.path,
          emitOutput: false,
          catchBaseline: const {'lib/clean.dart': 1},
          onClauseBaseline: const {},
          catchErrorBaseline: const {},
        ),
        isFalse,
      );
    });
  });
}

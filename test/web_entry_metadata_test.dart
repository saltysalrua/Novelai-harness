import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/core/locale/web_document_lang.dart';

void main() {
  group('web/index.html accessibility metadata', () {
    late String html;

    setUpAll(() {
      final file = File('web/index.html');
      expect(file.existsSync(), isTrue, reason: 'web/index.html must exist');
      html = file.readAsStringSync();
    });

    test('html element defines a non-empty valid BCP 47 lang attribute', () {
      final htmlTagMatch = RegExp(
        r'<html\b[^>]*\blang="([^"]+)"[^>]*>',
        caseSensitive: false,
      ).firstMatch(html);
      expect(
        htmlTagMatch,
        isNotNull,
        reason: '<html> must declare a non-empty lang attribute (WCAG 3.1.1)',
      );
      final lang = htmlTagMatch!.group(1)!.trim();
      expect(lang, isNotEmpty);
      expect(
        RegExp(r'^[a-zA-Z]{2,3}(-[a-zA-Z0-9]{2,8})*$').hasMatch(lang),
        isTrue,
        reason: 'lang="$lang" must be a valid BCP 47 language tag',
      );
    });

    test('title and apple-mobile-web-app-title use NovelAI Harness', () {
      final titleMatch = RegExp(
        r'<title>([^<]*)</title>',
        caseSensitive: false,
      ).firstMatch(html);
      expect(titleMatch, isNotNull);
      expect(titleMatch!.group(1)!.trim(), 'NovelAI Harness');

      final appleTitleMatch = RegExp(
        r'<meta\b[^>]*name="apple-mobile-web-app-title"[^>]*content="([^"]*)"[^>]*>',
        caseSensitive: false,
      ).firstMatch(html);
      expect(appleTitleMatch, isNotNull);
      expect(appleTitleMatch!.group(1)!.trim(), 'NovelAI Harness');

      expect(
        html.contains('novelai_harness'),
        isFalse,
        reason: 'web/index.html must not expose raw package slug novelai_harness',
      );
    });
  });

  group('resolveWebDocumentLangTag', () {
    test('returns BCP 47 tag for explicit locales', () {
      expect(resolveWebDocumentLangTag(const Locale('zh')), 'zh');
      expect(resolveWebDocumentLangTag(const Locale('en')), 'en');
      expect(
        resolveWebDocumentLangTag(
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'CN',
          ),
        ),
        'zh-Hans-CN',
      );
    });

    test('falls back when resolved locale is null instead of clearing lang', () {
      expect(
        resolveWebDocumentLangTag(null, fallbackLocale: const Locale('en')),
        'en',
      );
      expect(resolveWebDocumentLangTag(null), isNull);
    });
  });
}

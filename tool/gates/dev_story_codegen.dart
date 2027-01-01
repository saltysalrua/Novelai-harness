import 'dart:io';

import 'gate_utils.dart';

const String kDevStoriesDirRelPath = 'lib/ui/developer/stories';
const String kDevStoryRegistryRelPath =
    'lib/ui/developer/generated_story_registry.g.dart';

const List<String> _kCategoryOrder = <String>[
  'core',
  'motion',
  'layout',
  'shared',
  'settings',
  'studio',
];

class ParsedDevStory {
  final String id;
  final String categoryExpr;
  final String categoryName;
  final String titleLiteral;
  final String? subtitleLiteral;
  final String iconExpr;
  final String widthExpr;
  final String estimatedHeightExpr;
  final int order;
  final bool isRealComponent;
  final String functionName;
  final String sourcePath;
  final String packageImportUri;

  const ParsedDevStory({
    required this.id,
    required this.categoryExpr,
    required this.categoryName,
    required this.titleLiteral,
    required this.subtitleLiteral,
    required this.iconExpr,
    required this.widthExpr,
    required this.estimatedHeightExpr,
    required this.order,
    required this.isRealComponent,
    required this.functionName,
    required this.sourcePath,
    required this.packageImportUri,
  });
}

class DevStoryCodegenResult {
  final String generatedSource;
  final List<ParsedDevStory> stories;
  final List<String> errors;

  const DevStoryCodegenResult({
    required this.generatedSource,
    required this.stories,
    required this.errors,
  });

  bool get ok => errors.isEmpty;
}

final RegExp _devStoryAnnotationPattern = RegExp(r'@DevStory\s*\(');
final RegExp _topLevelWidgetFnPattern = RegExp(
  r'^\s*(?:Widget\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\s*\(',
);
final RegExp _namedArgPattern = RegExp(
  r'^([a-zA-Z_][a-zA-Z0-9_]*)\s*:\s*([\s\S]+)$',
);

/// 扫描 `lib/ui/developer/stories/` 下的 `@DevStory(...)` 注解并生成注册表源码。
DevStoryCodegenResult generateDevStoryRegistry({String rootDir = '.'}) {
  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final storiesPath = normalizedRoot == '.'
      ? kDevStoriesDirRelPath
      : '$normalizedRoot/$kDevStoriesDirRelPath';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final storiesDir = Directory(storiesPath);

  final errors = <String>[];
  if (!storiesDir.existsSync()) {
    return const DevStoryCodegenResult(
      generatedSource: '',
      stories: <ParsedDevStory>[],
      errors: <String>['缺少 $kDevStoriesDirRelPath 目录。'],
    );
  }

  final dartFiles = listDartFilesSorted(storiesDir);
  final stories = <ParsedDevStory>[];
  final seenIds = <String, String>{};

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    final fileName = relPath.split('/').last;
    if (fileName.endsWith('.g.dart') || fileName.endsWith('.freezed.dart')) {
      continue;
    }

    final rawSource = file.readAsStringSync().replaceAll('\r\n', '\n');
    for (final match in _devStoryAnnotationPattern.allMatches(rawSource)) {
      if (_isInsideCommentOrString(rawSource, match.start)) {
        continue;
      }
      final openParen = rawSource.indexOf('(', match.start);
      final closeParen = _findBalancedParen(rawSource, openParen);
      if (closeParen < 0) {
        errors.add('$relPath: @DevStory(...) 括号未闭合。');
        continue;
      }

      final argsBody = rawSource.substring(openParen + 1, closeParen);
      final afterAnnotation = _skipWhitespaceAndComments(
        rawSource,
        closeParen + 1,
      );
      final fnTail = rawSource.substring(afterAnnotation);
      final fnMatch = _topLevelWidgetFnPattern.firstMatch(fnTail);
      if (fnMatch == null) {
        errors.add(
          '$relPath: @DevStory(...) 必须紧跟顶层 Widget 构建函数 '
          '(Widget fn(BuildContext context, DevStoryContext storyContext))。',
        );
        continue;
      }
      final functionName = fnMatch.group(1)!;
      if (functionName.startsWith('_')) {
        errors.add('$relPath: @DevStory 目标函数 $functionName 必须为公开函数（不能以 _ 开头）。');
        continue;
      }

      final namedArgs = _parseNamedArgs(argsBody);
      final idRaw = namedArgs['id'];
      final categoryRaw = namedArgs['category'];
      final titleRaw = namedArgs['title'];
      final subtitleRaw = namedArgs['subtitle'];
      final iconRaw = namedArgs['icon'];
      final widthRaw = namedArgs['width'] ?? '416';
      final estimatedHeightRaw = namedArgs['estimatedHeight'] ?? '520';
      final orderRaw = namedArgs['order'] ?? '100';
      final isRealRaw = namedArgs['isRealComponent'] ?? 'true';

      final idValue = _unquoteSingleLineString(idRaw);
      if (idValue == null || idValue.isEmpty) {
        errors.add('$relPath ($functionName): @DevStory 缺少有效的字符串参数 id。');
        continue;
      }
      if (seenIds.containsKey(idValue)) {
        errors.add(
          '$relPath ($functionName): 重复的 @DevStory id "$idValue"（已定义于 ${seenIds[idValue]}）。',
        );
        continue;
      }
      seenIds[idValue] = '$relPath:$functionName';

      if (categoryRaw == null || !categoryRaw.startsWith('DevStoryCategory.')) {
        errors.add(
          '$relPath ($functionName): @DevStory 缺少有效的 DevStoryCategory 参数 category。',
        );
        continue;
      }
      final categoryName = categoryRaw.substring('DevStoryCategory.'.length);
      if (!_kCategoryOrder.contains(categoryName)) {
        errors.add(
          '$relPath ($functionName): 未知的 DevStoryCategory "$categoryRaw"。',
        );
        continue;
      }

      if (titleRaw == null || _unquoteSingleLineString(titleRaw) == null) {
        errors.add('$relPath ($functionName): @DevStory 缺少有效的字符串参数 title。');
        continue;
      }
      if (subtitleRaw != null &&
          subtitleRaw != 'null' &&
          _unquoteSingleLineString(subtitleRaw) == null) {
        errors.add(
          '$relPath ($functionName): @DevStory 参数 subtitle 必须为字符串字面量。',
        );
        continue;
      }
      if (iconRaw == null || iconRaw.isEmpty) {
        errors.add('$relPath ($functionName): @DevStory 缺少参数 icon。');
        continue;
      }

      final orderValue = int.tryParse(orderRaw);
      if (orderValue == null) {
        errors.add('$relPath ($functionName): @DevStory 参数 order 必须为整数。');
        continue;
      }
      if (isRealRaw != 'true' && isRealRaw != 'false') {
        errors.add(
          '$relPath ($functionName): @DevStory 参数 isRealComponent 必须为布尔字面量。',
        );
        continue;
      }

      final packagePath = relPath.startsWith('lib/')
          ? relPath.substring('lib/'.length)
          : relPath;
      stories.add(
        ParsedDevStory(
          id: idValue,
          categoryExpr: categoryRaw,
          categoryName: categoryName,
          titleLiteral: _normalizeSingleQuoteLiteral(titleRaw),
          subtitleLiteral: subtitleRaw == null || subtitleRaw == 'null'
              ? null
              : _normalizeSingleQuoteLiteral(subtitleRaw),
          iconExpr: iconRaw,
          widthExpr: widthRaw,
          estimatedHeightExpr: estimatedHeightRaw,
          order: orderValue,
          isRealComponent: isRealRaw == 'true',
          functionName: functionName,
          sourcePath: relPath,
          packageImportUri: 'package:novelai_harness/$packagePath',
        ),
      );
    }
  }

  stories.sort((a, b) {
    final catCompare = _kCategoryOrder
        .indexOf(a.categoryName)
        .compareTo(_kCategoryOrder.indexOf(b.categoryName));
    if (catCompare != 0) return catCompare;
    final orderCompare = a.order.compareTo(b.order);
    if (orderCompare != 0) return orderCompare;
    return a.id.compareTo(b.id);
  });

  final imports = <String>{
    'package:flutter/material.dart',
    'package:novelai_harness/ui/developer/dev_story.dart',
    for (final story in stories) story.packageImportUri,
  }.toList()..sort();

  final aliasByImport = <String, String>{};
  var aliasIdx = 0;
  for (final uri in imports) {
    if (uri == 'package:flutter/material.dart' ||
        uri == 'package:novelai_harness/ui/developer/dev_story.dart') {
      continue;
    }
    aliasByImport[uri] = 'story_$aliasIdx';
    aliasIdx++;
  }

  final buf = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
    ..writeln('// Regenerate with: dart run tool/gen_dev_stories.dart')
    ..writeln();

  for (final uri in imports) {
    final alias = aliasByImport[uri];
    if (alias == null) {
      buf.writeln("import '$uri';");
    } else {
      buf.writeln("import '$uri' as $alias;");
    }
  }

  buf
    ..writeln()
    ..writeln(
      'const List<DevStoryEntry> kGeneratedDevStories = <DevStoryEntry>[',
    );

  for (final story in stories) {
    final alias = aliasByImport[story.packageImportUri]!;
    buf
      ..writeln('  DevStoryEntry(')
      ..writeln("    id: '${_escapeSingleQuoted(story.id)}',")
      ..writeln('    category: ${story.categoryExpr},')
      ..writeln('    title: ${story.titleLiteral},');
    if (story.subtitleLiteral != null) {
      buf.writeln('    subtitle: ${story.subtitleLiteral},');
    }
    buf
      ..writeln('    icon: ${story.iconExpr},')
      ..writeln('    width: ${story.widthExpr},')
      ..writeln('    estimatedHeight: ${story.estimatedHeightExpr},')
      ..writeln('    order: ${story.order},')
      ..writeln('    isRealComponent: ${story.isRealComponent},')
      ..writeln("    sourcePath: '${_escapeSingleQuoted(story.sourcePath)}',")
      ..writeln('    builder: $alias.${story.functionName},')
      ..writeln('  ),');
  }

  buf.writeln('];');

  return DevStoryCodegenResult(
    generatedSource: buf.toString(),
    stories: stories,
    errors: errors,
  );
}

bool _isInsideCommentOrString(String source, int targetOffset) {
  var i = 0;
  var blockDepth = 0;
  String? quote;
  var triple = false;
  var raw = false;

  while (i < targetOffset && i < source.length) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';

    if (blockDepth > 0) {
      if (ch == '/' && next == '*') {
        blockDepth++;
        i += 2;
      } else if (ch == '*' && next == '/') {
        blockDepth--;
        i += 2;
      } else {
        i++;
      }
      continue;
    }

    if (quote != null) {
      if (!raw && ch == '\\') {
        i += 2;
        continue;
      }
      if (triple) {
        if (i + 2 < source.length &&
            source[i] == quote &&
            source[i + 1] == quote &&
            source[i + 2] == quote) {
          quote = null;
          triple = false;
          raw = false;
          i += 3;
          continue;
        }
      } else if (ch == quote) {
        quote = null;
        raw = false;
      }
      i++;
      continue;
    }

    if (ch == '/' && next == '/') {
      final nl = source.indexOf('\n', i);
      if (nl < 0 || nl >= targetOffset) return true;
      i = nl + 1;
      continue;
    }
    if (ch == '/' && next == '*') {
      blockDepth = 1;
      i += 2;
      continue;
    }
    if (ch == 'r' && (next == "'" || next == '"')) {
      raw = true;
      quote = next;
      if (i + 3 < source.length &&
          source[i + 2] == next &&
          source[i + 3] == next) {
        triple = true;
        i += 4;
      } else {
        triple = false;
        i += 2;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      raw = false;
      quote = ch;
      if (i + 2 < source.length && source[i + 1] == ch && source[i + 2] == ch) {
        triple = true;
        i += 3;
      } else {
        triple = false;
        i += 1;
      }
      continue;
    }
    i++;
  }

  return blockDepth > 0 || quote != null;
}

int _findBalancedParen(String source, int openIdx) {
  var depth = 1;
  var i = openIdx + 1;
  String? quote;
  var raw = false;

  while (i < source.length && depth > 0) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';

    if (quote != null) {
      if (!raw && ch == '\\') {
        i += 2;
        continue;
      }
      if (ch == quote) {
        quote = null;
        raw = false;
      }
      i++;
      continue;
    }

    if (ch == '/' && next == '/') {
      final nl = source.indexOf('\n', i);
      if (nl < 0) return -1;
      i = nl + 1;
      continue;
    }
    if (ch == 'r' && (next == "'" || next == '"')) {
      raw = true;
      quote = next;
      i += 2;
      continue;
    }
    if (ch == "'" || ch == '"') {
      raw = false;
      quote = ch;
      i++;
      continue;
    }
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      depth--;
      if (depth == 0) return i;
    }
    i++;
  }
  return -1;
}

int _skipWhitespaceAndComments(String source, int start) {
  var i = start;
  while (i < source.length) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
      i++;
      continue;
    }
    if (ch == '/' && next == '/') {
      final nl = source.indexOf('\n', i);
      if (nl < 0) return source.length;
      i = nl + 1;
      continue;
    }
    if (ch == '/' && next == '*') {
      final end = source.indexOf('*/', i + 2);
      if (end < 0) return source.length;
      i = end + 2;
      continue;
    }
    break;
  }
  return i;
}

Map<String, String> _parseNamedArgs(String body) {
  final parts = <String>[];
  final buf = StringBuffer();
  var depth = 0;
  String? quote;
  var raw = false;

  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    final next = i + 1 < body.length ? body[i + 1] : '';

    if (quote != null) {
      buf.write(ch);
      if (!raw && ch == '\\' && i + 1 < body.length) {
        buf.write(body[i + 1]);
        i++;
        continue;
      }
      if (ch == quote) {
        quote = null;
        raw = false;
      }
      continue;
    }

    if (ch == '/' && next == '/') {
      final nl = body.indexOf('\n', i);
      if (nl < 0) break;
      i = nl;
      continue;
    }
    if (ch == 'r' && (next == "'" || next == '"')) {
      raw = true;
      quote = next;
      buf.write(ch);
      buf.write(next);
      i++;
      continue;
    }
    if (ch == "'" || ch == '"') {
      raw = false;
      quote = ch;
      buf.write(ch);
      continue;
    }
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
      buf.write(ch);
      continue;
    }
    if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
      buf.write(ch);
      continue;
    }
    if (ch == ',' && depth == 0) {
      final item = buf.toString().trim();
      if (item.isNotEmpty) parts.add(item);
      buf.clear();
      continue;
    }
    buf.write(ch);
  }

  final tail = buf.toString().trim();
  if (tail.isNotEmpty) parts.add(tail);

  final result = <String, String>{};
  for (final part in parts) {
    final m = _namedArgPattern.firstMatch(part);
    if (m != null) {
      result[m.group(1)!] = m.group(2)!.trim();
    }
  }
  return result;
}

String? _unquoteSingleLineString(String? raw) {
  if (raw == null || raw.length < 2) return null;
  final trimmed = raw.trim();
  final first = trimmed[0];
  final last = trimmed[trimmed.length - 1];
  if ((first == "'" && last == "'") || (first == '"' && last == '"')) {
    return trimmed
        .substring(1, trimmed.length - 1)
        .replaceAll(r"\'", "'")
        .replaceAll(r'\"', '"');
  }
  return null;
}

String _normalizeSingleQuoteLiteral(String raw) {
  final value = _unquoteSingleLineString(raw) ?? '';
  return "'${_escapeSingleQuoted(value)}'";
}

String _escapeSingleQuoted(String value) {
  return value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
}

/// 折叠非注释空白与尾逗号差异，便于门禁零子进程校验生成文件是否与注解保持同步。
String normalizeGeneratedRegistryForComparison(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final stripped = lines
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
  return stripped
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(', )', ')')
      .replaceAll(', ]', ']')
      .trim();
}

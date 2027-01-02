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
      final afterAnnotation = _skipWhitespaceCommentsAndAnnotations(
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

      final idValue = _unquoteStringLiteral(idRaw);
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

      final titleValue = _unquoteStringLiteral(titleRaw);
      if (titleValue == null) {
        errors.add('$relPath ($functionName): @DevStory 缺少有效的字符串参数 title。');
        continue;
      }
      final subtitleValue = subtitleRaw == null || subtitleRaw == 'null'
          ? null
          : _unquoteStringLiteral(subtitleRaw);
      if (subtitleRaw != null &&
          subtitleRaw != 'null' &&
          subtitleValue == null) {
        errors.add(
          '$relPath ($functionName): @DevStory 参数 subtitle 必须为字符串字面量。',
        );
        continue;
      }
      if (iconRaw == null || iconRaw.isEmpty) {
        errors.add('$relPath ($functionName): @DevStory 缺少参数 icon。');
        continue;
      }

      final widthValue = double.tryParse(widthRaw);
      if (widthValue == null || !widthValue.isFinite || widthValue <= 0) {
        errors.add('$relPath ($functionName): @DevStory 参数 width 必须为有限正数。');
        continue;
      }
      final estimatedHeightValue = double.tryParse(estimatedHeightRaw);
      if (estimatedHeightValue == null ||
          !estimatedHeightValue.isFinite ||
          estimatedHeightValue <= 0) {
        errors.add(
          '$relPath ($functionName): @DevStory 参数 estimatedHeight 必须为有限正数。',
        );
        continue;
      }

      final orderValue = int.tryParse(orderRaw);
      if (orderValue == null) {
        errors.add('$relPath ($functionName): @DevStory 参数 order 必须为整数。');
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
          titleLiteral: "'${_escapeSingleQuoted(titleValue)}'",
          subtitleLiteral: subtitleValue == null
              ? null
              : "'${_escapeSingleQuoted(subtitleValue)}'",
          iconExpr: iconRaw,
          widthExpr: widthRaw,
          estimatedHeightExpr: estimatedHeightRaw,
          order: orderValue,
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
  var blockDepth = 0;
  String? quote;
  var triple = false;
  var raw = false;

  while (i < source.length && depth > 0) {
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
      if (nl < 0) return -1;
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
      var depth = 1;
      i += 2;
      while (i < source.length && depth > 0) {
        final c = source[i];
        final n = i + 1 < source.length ? source[i + 1] : '';
        if (c == '/' && n == '*') {
          depth++;
          i += 2;
        } else if (c == '*' && n == '/') {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
      continue;
    }
    break;
  }
  return i;
}

final RegExp _annotationHeadPattern = RegExp(
  r'^@[a-zA-Z_][a-zA-Z0-9_]*(?:\.[a-zA-Z_][a-zA-Z0-9_]*)*',
);

/// 跳过空白、注释以及 `@DevStory(...)` 与顶层构建函数之间的其他注解（如 `@pragma(...)`）。
int _skipWhitespaceCommentsAndAnnotations(String source, int start) {
  var i = _skipWhitespaceAndComments(source, start);
  while (i < source.length && source[i] == '@') {
    final m = _annotationHeadPattern.firstMatch(source.substring(i));
    if (m == null) break;
    i += m.end;
    final afterHead = _skipWhitespaceAndComments(source, i);
    if (afterHead < source.length && source[afterHead] == '<') {
      final closeType = _findBalancedAngle(source, afterHead);
      if (closeType < 0) break;
      i = _skipWhitespaceAndComments(source, closeType + 1);
    } else {
      i = afterHead;
    }
    if (i < source.length && source[i] == '(') {
      final closeParen = _findBalancedParen(source, i);
      if (closeParen < 0) break;
      i = closeParen + 1;
    }
    i = _skipWhitespaceAndComments(source, i);
  }
  return i;
}

int _findBalancedAngle(String source, int openIdx) {
  var depth = 1;
  var i = openIdx + 1;
  while (i < source.length && depth > 0) {
    final ch = source[i];
    if (ch == '<') {
      depth++;
    } else if (ch == '>') {
      depth--;
      if (depth == 0) return i;
    }
    i++;
  }
  return -1;
}

Map<String, String> _parseNamedArgs(String body) {
  final parts = <String>[];
  final buf = StringBuffer();
  var depth = 0;
  var blockDepth = 0;
  String? quote;
  var triple = false;
  var raw = false;

  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    final next = i + 1 < body.length ? body[i + 1] : '';

    if (blockDepth > 0) {
      if (ch == '/' && next == '*') {
        blockDepth++;
        i++;
      } else if (ch == '*' && next == '/') {
        blockDepth--;
        i++;
      }
      continue;
    }

    if (quote != null) {
      buf.write(ch);
      if (!raw && ch == '\\' && i + 1 < body.length) {
        buf.write(body[i + 1]);
        i++;
        continue;
      }
      if (triple) {
        if (i + 2 < body.length &&
            body[i] == quote &&
            body[i + 1] == quote &&
            body[i + 2] == quote) {
          buf
            ..write(body[i + 1])
            ..write(body[i + 2]);
          i += 2;
          quote = null;
          triple = false;
          raw = false;
        }
      } else if (ch == quote) {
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
    if (ch == '/' && next == '*') {
      blockDepth = 1;
      i++;
      continue;
    }
    if (ch == 'r' && (next == "'" || next == '"')) {
      raw = true;
      quote = next;
      buf.write(ch);
      buf.write(next);
      if (i + 3 < body.length && body[i + 2] == next && body[i + 3] == next) {
        triple = true;
        buf
          ..write(body[i + 2])
          ..write(body[i + 3]);
        i += 3;
      } else {
        triple = false;
        i++;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      raw = false;
      quote = ch;
      buf.write(ch);
      if (i + 2 < body.length && body[i + 1] == ch && body[i + 2] == ch) {
        triple = true;
        buf
          ..write(body[i + 1])
          ..write(body[i + 2]);
        i += 2;
      } else {
        triple = false;
      }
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

/// 解析单个或相邻拼接的 Dart 字符串字面量（支持单/双引号、原始字符串 `r'...'` 与三引号多行字面量）。
String? _unquoteStringLiteral(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;

  final out = StringBuffer();
  var i = 0;
  var segments = 0;

  while (i < s.length) {
    i = _skipWhitespaceAndComments(s, i);
    if (i >= s.length) break;

    var isRaw = false;
    if (s[i] == 'r' &&
        i + 1 < s.length &&
        (s[i + 1] == "'" || s[i + 1] == '"')) {
      isRaw = true;
      i++;
    }
    if (i >= s.length || (s[i] != "'" && s[i] != '"')) {
      return null;
    }
    final quote = s[i];
    final isTriple = i + 2 < s.length && s[i + 1] == quote && s[i + 2] == quote;
    i += isTriple ? 3 : 1;

    // Dart 规范：三引号字面量紧跟开头换行的第一个换行符不计入内容。
    if (isTriple && i < s.length) {
      if (s[i] == '\r' && i + 1 < s.length && s[i + 1] == '\n') {
        i += 2;
      } else if (s[i] == '\n') {
        i += 1;
      }
    }

    var closed = false;
    while (i < s.length) {
      final ch = s[i];
      if (isTriple) {
        if (i + 2 < s.length &&
            s[i] == quote &&
            s[i + 1] == quote &&
            s[i + 2] == quote) {
          i += 3;
          closed = true;
          break;
        }
      } else if (ch == quote) {
        i++;
        closed = true;
        break;
      } else if (ch == '\n' || ch == '\r') {
        return null;
      }

      if (!isRaw && ch == '\\') {
        if (i + 1 >= s.length) return null;
        final esc = s[i + 1];
        switch (esc) {
          case 'n':
            out.write('\n');
          case 'r':
            out.write('\r');
          case 't':
            out.write('\t');
          case '\\':
            out.write('\\');
          case "'":
            out.write("'");
          case '"':
            out.write('"');
          case r'$':
            out.write(r'$');
          default:
            out.write(esc);
        }
        i += 2;
        continue;
      }

      out.write(ch);
      i++;
    }
    if (!closed) return null;
    segments++;
  }

  return segments > 0 ? out.toString() : null;
}

String _escapeSingleQuoted(String value) {
  return value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll(r'$', r'\$');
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

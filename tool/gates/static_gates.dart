import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'baselines.dart';
import 'dev_story_codegen.dart';
import 'gate_utils.dart';

final RegExp _emptyCatchPattern = RegExp(
  r'catch\s*\([^)]*\)\s*\{\s*(?:(?://[^\n]*|/\*[\s\S]*?\*/)\s*)*\}',
  multiLine: true,
);

final RegExp _emptyOnClausePattern = RegExp(
  r'\}\s*on\s+[A-Za-z_][A-Za-z0-9_.<>,\s\?]*\{\s*\}',
  multiLine: true,
);

final RegExp _emptyCatchErrorPattern = RegExp(
  r'\.catchError\s*\(\s*\([^)]*\)\s*(?:async\s*)?\{\s*\}\s*(?:,|\))',
  multiLine: true,
);

final RegExp _rawRadiusPattern = RegExp(
  r'(?:BorderRadius|(?<![a-zA-Z0-9_])Radius)\s*\.\s*circular\s*\(\s*\d',
);

final RegExp _rawMonospacePattern = RegExp(r'''['"]monospace['"]''');

final RegExp _rawHapticFeedbackPattern = RegExp(r'\bHapticFeedback\s*\.');

final RegExp _rawTooltipWaitDurationPattern = RegExp(
  r'\bwaitDuration\s*:\s*(?:const\s+)?Duration\s*\(',
);

/// 匹配裸 Material `Tooltip(` 构造调用，忽略 `AppTooltip(`、`TooltipVisibility(` 与 `Tooltip.dismissAllToolTips()`。
final RegExp rawTooltipWidgetPattern = RegExp(r'(?<![A-Za-z0-9_])Tooltip\s*\(');

final RegExp _dartIdentifierPattern = RegExp(r'\b[A-Za-z_][A-Za-z0-9_]*\b');

final RegExp _arbPlaceholderPattern = RegExp(
  r'\{([A-Za-z_][A-Za-z0-9_]*)(?:\s*,|\})',
);

final RegExp _directivePattern = RegExp(
  r'''^\s*(import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

const Set<String> _flutterUiDirectives = {
  'package:flutter/material.dart',
  'package:flutter/widgets.dart',
  'package:flutter/cupertino.dart',
  'package:flutter/painting.dart',
  'package:flutter/rendering.dart',
  'dart:ui',
};

bool isGeneratedDartFile(String relPath) {
  final fileName = relPath.split('/').last;
  return fileName.endsWith('.g.dart') ||
      fileName.endsWith('.freezed.dart') ||
      fileName.startsWith('app_localizations');
}

class _DartStringFrame {
  _DartStringFrame({
    required this.quote,
    required this.triple,
    required this.raw,
  });

  final String quote;
  final bool triple;
  final bool raw;

  /// When > 0, the scanner is inside a `${...}` interpolation expression
  /// belonging to this string literal; code inside `${...}` is preserved while
  /// comments (and, when `maskStrings: true`, nested strings) are masked.
  int interpBraceDepth = 0;
}

bool _isDartIdentChar(int codeUnit) {
  return (codeUnit >= 0x30 && codeUnit <= 0x39) || // 0-9
      (codeUnit >= 0x41 && codeUnit <= 0x5A) || // A-Z
      (codeUnit >= 0x61 && codeUnit <= 0x7A) || // a-z
      codeUnit == 0x5F || // _
      codeUnit == 0x24; // $
}

/// 单遍词法扫描：将 Dart 源码中的单行/文档注释 (`//`、`///`) 与块注释 (`/* ... */`，支持嵌套)
/// 替换为空格并严格保留换行符与字符偏移；当 [maskStrings] 为 `true` 时同步掩码字符串主体。
///
/// 完整支持嵌套块注释、原始字符串 (`r'...'` / `r'''...'''`)、三引号字符串以及
/// `${...}` 插值表达式内部的嵌套引号、花括号与注释，避免注释/字符串字面量触发静态门禁误报
/// 或因插值引号导致后续文件状态错位。
String stripDartSourcePreservingLines(
  String source, {
  bool maskStrings = true,
}) {
  final out = StringBuffer();
  final len = source.length;
  var i = 0;
  var blockCommentDepth = 0;
  final frames = <_DartStringFrame>[];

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

    final inStringBody = frames.isNotEmpty && frames.last.interpBraceDepth == 0;
    if (inStringBody) {
      final frame = frames.last;
      if (!frame.raw && ch == '\\' && i + 1 < len) {
        if (maskStrings) {
          out.write(' ');
          out.write(next == '\n' ? '\n' : ' ');
        } else {
          out.write(ch);
          out.write(next);
        }
        i += 2;
        continue;
      }
      if (!frame.raw && ch == r'$' && next == '{') {
        frame.interpBraceDepth = 1;
        out.write(maskStrings ? '  ' : r'${');
        i += 2;
        continue;
      }
      if (frame.triple) {
        if (i + 2 < len &&
            source[i] == frame.quote &&
            source[i + 1] == frame.quote &&
            source[i + 2] == frame.quote) {
          out.write(maskStrings ? '   ' : frame.quote * 3);
          frames.removeLast();
          i += 3;
          continue;
        }
      } else if (ch == frame.quote) {
        out.write(maskStrings ? ' ' : ch);
        frames.removeLast();
        i++;
        continue;
      }
      out.write(maskStrings ? (ch == '\n' ? '\n' : ' ') : ch);
      i++;
      continue;
    }

    // Code mode (top-level or inside `${...}` interpolation).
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

    if (ch == 'r' &&
        (next == "'" || next == '"') &&
        (i == 0 || !_isDartIdentChar(source.codeUnitAt(i - 1)))) {
      final quote = next;
      if (i + 3 < len && source[i + 2] == quote && source[i + 3] == quote) {
        frames.add(_DartStringFrame(quote: quote, triple: true, raw: true));
        out.write(maskStrings ? '    ' : 'r${quote * 3}');
        i += 4;
        continue;
      }
      frames.add(_DartStringFrame(quote: quote, triple: false, raw: true));
      out.write(maskStrings ? '  ' : 'r$quote');
      i += 2;
      continue;
    }

    if (ch == "'" || ch == '"') {
      if (i + 2 < len && source[i + 1] == ch && source[i + 2] == ch) {
        frames.add(_DartStringFrame(quote: ch, triple: true, raw: false));
        out.write(maskStrings ? '   ' : ch * 3);
        i += 3;
        continue;
      }
      frames.add(_DartStringFrame(quote: ch, triple: false, raw: false));
      out.write(maskStrings ? ' ' : ch);
      i++;
      continue;
    }

    if (frames.isNotEmpty) {
      final frame = frames.last;
      if (ch == '{') {
        frame.interpBraceDepth++;
        out.write(ch);
        i++;
        continue;
      }
      if (ch == '}') {
        frame.interpBraceDepth--;
        out.write(frame.interpBraceDepth == 0 && maskStrings ? ' ' : ch);
        i++;
        continue;
      }
    }

    out.write(ch);
    i++;
  }

  return out.toString();
}

/// 静态圆角 Token 门禁：
/// 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成 Dart 代码直接写裸数字
/// `BorderRadius.circular(<number>)` 或 `Radius.circular(<number>)`，统一使用
/// `AppRadius` 令牌。
bool runAppRadiusTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 AppRadius 令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final normalizedPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (normalizedPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(normalizedPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );
    for (final match in _rawRadiusPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$normalizedPath:${lineIdx + 1}: $displayLine');
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处裸数字 BorderRadius.circular / Radius.circular 调用（请统一使用 AppRadius 令牌）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处裸数字圆角违规。');
  return reporter.pass();
}

/// 静态等宽字体 Token 门禁：
/// 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成 Dart 代码直接写裸字面量
/// `'monospace'` 或 `"monospace"`，统一使用 `AppTheme.monoStyle(...)` 或
/// `AppTheme.monoFontFamily` / `AppTheme.monoFontFamilyFallback`。
bool runMonospaceTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行等宽字体令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final normalizedPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (normalizedPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(normalizedPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: false,
    );
    for (final match in _rawMonospacePattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$normalizedPath:${lineIdx + 1}: $displayLine');
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处裸 monospace 字体字面量（请统一使用 AppTheme.monoStyle 或 AppTheme.monoFontFamily / AppTheme.monoFontFamilyFallback）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处裸 monospace 字体违规。');
  return reporter.pass();
}

Set<String> _extractArbPlaceholders(String message) {
  final placeholders = <String>{};
  for (final match in _arbPlaceholderPattern.allMatches(message)) {
    final name = match.group(1);
    if (name != null) {
      placeholders.add(name);
    }
  }
  return placeholders;
}

Set<String> _extractMetadataPlaceholderNames(Object? metaValue) {
  if (metaValue is! Map<Object?, Object?>) return const <String>{};
  final rawPlaceholders = metaValue['placeholders'];
  if (rawPlaceholders is! Map<Object?, Object?>) return const <String>{};
  return rawPlaceholders.keys.whereType<String>().toSet();
}

/// 静态本地化（ARB）卫生门禁：
/// 1. 校验 `lib/l10n/app_en.arb` 与 `lib/l10n/app_zh.arb` 的消息键集合完全一致；
/// 2. 校验每个 `@key` 元数据块均对应同一 ARB 文件中存在的消息键；
/// 3. 校验 EN/ZH 之间的 `{placeholder}` 占位符与 `@key.placeholders` 定义完全一致；
/// 4. 扫描 `lib/` 与 `test/` 下非生成 Dart 文件（去注释 + 词边界匹配），零容忍未使用 ARB 键。
bool runL10nHygieneGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  String resolvePath(String rel) =>
      normalizedRoot == '.' ? rel : '$normalizedRoot/$rel';

  final enFile = File(resolvePath('lib/l10n/app_en.arb'));
  final zhFile = File(resolvePath('lib/l10n/app_zh.arb'));
  if (!enFile.existsSync() || !zhFile.existsSync()) {
    reporter.error(
      '[gates] 未找到 lib/l10n/app_en.arb 或 lib/l10n/app_zh.arb，无法执行本地化卫生检查。',
    );
    return reporter.fail();
  }

  final Map<String, Object?> enMap;
  final Map<String, Object?> zhMap;
  try {
    final enDecoded = jsonDecode(enFile.readAsStringSync());
    final zhDecoded = jsonDecode(zhFile.readAsStringSync());
    if (enDecoded is! Map<Object?, Object?> ||
        zhDecoded is! Map<Object?, Object?>) {
      reporter.error('[gates] ARB 文件根节点必须是 JSON 对象。');
      return reporter.fail('ARB 格式无效');
    }
    enMap = {
      for (final entry in enDecoded.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
    zhMap = {
      for (final entry in zhDecoded.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  } catch (e) {
    reporter.error('[gates] 解析 ARB JSON 失败: $e');
    return reporter.fail('ARB 解析失败');
  }

  final enKeys = enMap.keys.where((k) => !k.startsWith('@')).toSet();
  final zhKeys = zhMap.keys.where((k) => !k.startsWith('@')).toSet();

  final keyMismatchErrors = <String>[];
  final onlyInEn = enKeys.difference(zhKeys).toList()..sort();
  final onlyInZh = zhKeys.difference(enKeys).toList()..sort();
  for (final key in onlyInEn) {
    keyMismatchErrors.add('$key (存在于 app_en.arb，缺失于 app_zh.arb)');
  }
  for (final key in onlyInZh) {
    keyMismatchErrors.add('$key (存在于 app_zh.arb，缺失于 app_en.arb)');
  }

  final orphanMetaErrors = <String>[];
  void checkOrphanMeta(
    String label,
    Map<String, Object?> map,
    Set<String> keys,
  ) {
    final metaKeys =
        map.keys.where((k) => k.startsWith('@') && !k.startsWith('@@')).toList()
          ..sort();
    for (final metaKey in metaKeys) {
      final baseKey = metaKey.substring(1);
      if (!keys.contains(baseKey)) {
        orphanMetaErrors.add('$label: $metaKey（缺少对应的消息键 $baseKey）');
      }
    }
  }

  checkOrphanMeta('app_en.arb', enMap, enKeys);
  checkOrphanMeta('app_zh.arb', zhMap, zhKeys);

  final placeholderErrors = <String>[];
  final commonKeys = enKeys.intersection(zhKeys).toList()..sort();
  for (final key in commonKeys) {
    final enVal = enMap[key];
    final zhVal = zhMap[key];
    final enPlaceholders = enVal is String
        ? _extractArbPlaceholders(enVal)
        : const <String>{};
    final zhPlaceholders = zhVal is String
        ? _extractArbPlaceholders(zhVal)
        : const <String>{};
    if (enPlaceholders.length != zhPlaceholders.length ||
        !enPlaceholders.containsAll(zhPlaceholders)) {
      final enSorted = enPlaceholders.toList()..sort();
      final zhSorted = zhPlaceholders.toList()..sort();
      placeholderErrors.add('$key (消息占位符不一致: en=$enSorted vs zh=$zhSorted)');
    }

    final enMetaPlaceholders = _extractMetadataPlaceholderNames(enMap['@$key']);
    final zhMetaPlaceholders = _extractMetadataPlaceholderNames(zhMap['@$key']);
    if (enMetaPlaceholders.length != zhMetaPlaceholders.length ||
        !enMetaPlaceholders.containsAll(zhMetaPlaceholders)) {
      final enSorted = enMetaPlaceholders.toList()..sort();
      final zhSorted = zhMetaPlaceholders.toList()..sort();
      placeholderErrors.add(
        '@$key (元数据 placeholders 不一致: en=$enSorted vs zh=$zhSorted)',
      );
    }
  }

  final usedIdentifiers = <String>{};
  var scannedFiles = 0;
  for (final dirRel in const ['lib', 'test']) {
    final dir = Directory(resolvePath(dirRel));
    if (!dir.existsSync()) continue;
    for (final file in listDartFilesSorted(dir)) {
      final relPath = normalizeRelPath(file.path);
      if (isGeneratedDartFile(relPath)) continue;
      scannedFiles++;
      final stripped = stripDartSourcePreservingLines(
        file.readAsStringSync(),
        maskStrings: true,
      );
      for (final match in _dartIdentifierPattern.allMatches(stripped)) {
        usedIdentifiers.add(match.group(0)!);
      }
    }
  }

  final allKeys = enKeys.union(zhKeys).toList()..sort();
  final unusedKeys = <String>[
    for (final key in allKeys)
      if (!usedIdentifiers.contains(key)) key,
  ];

  final totalViolations =
      keyMismatchErrors.length +
      orphanMetaErrors.length +
      placeholderErrors.length +
      unusedKeys.length;

  if (totalViolations > 0) {
    if (keyMismatchErrors.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${keyMismatchErrors.length} 处 EN/ZH 本地化键不一致：',
      );
      for (final err in keyMismatchErrors) {
        reporter.error('  - $err');
      }
    }
    if (orphanMetaErrors.isNotEmpty) {
      reporter.error('[gates] 检测到 ${orphanMetaErrors.length} 处孤立的 @-元数据块：');
      for (final err in orphanMetaErrors) {
        reporter.error('  - $err');
      }
    }
    if (placeholderErrors.isNotEmpty) {
      reporter.error('[gates] 检测到 ${placeholderErrors.length} 处本地化占位符不一致：');
      for (final err in placeholderErrors) {
        reporter.error('  - $err');
      }
    }
    if (unusedKeys.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${unusedKeys.length} 个未被引用的 ARB 键（请清理并运行 flutter gen-l10n）：',
      );
      for (final key in unusedKeys) {
        reporter.error('  - $key');
      }
    }
    return reporter.fail('$totalViolations 处本地化违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非生成文件，校验 ${commonKeys.length} 个 ARB 键：0 键差异，0 孤立元数据，0 占位符差异，0 未使用键。',
  );
  return reporter.pass();
}

String? _resolveLibDirectivePath(String fromRelPath, String uri) {
  if (uri.startsWith('package:novelai_harness/')) {
    return 'lib/${uri.substring('package:novelai_harness/'.length)}';
  }
  if (uri.startsWith('package:') || uri.startsWith('dart:')) {
    return null;
  }
  final parentSegments = fromRelPath.split('/')..removeLast();
  final resolved = <String>[...parentSegments];
  for (final segment in uri.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (resolved.isNotEmpty) resolved.removeLast();
    } else {
      resolved.add(segment);
    }
  }
  return resolved.join('/');
}

/// Tarjan 强连通分量 (SCC) 循环依赖检测：返回所有长度 > 1 或包含自环的强连通分量。
List<List<String>> _findImportCycles(
  List<String> nodes,
  Map<String, Set<String>> graph,
) {
  var index = 0;
  final indices = <String, int>{};
  final lowlink = <String, int>{};
  final stack = <String>[];
  final onStack = <String>{};
  final cycles = <List<String>>[];

  void strongConnect(String v) {
    indices[v] = index;
    lowlink[v] = index;
    index++;
    stack.add(v);
    onStack.add(v);

    final neighbors = (graph[v] ?? const <String>{}).toList()..sort();
    for (final w in neighbors) {
      if (!indices.containsKey(w)) {
        strongConnect(w);
        if (lowlink[w]! < lowlink[v]!) {
          lowlink[v] = lowlink[w]!;
        }
      } else if (onStack.contains(w)) {
        if (indices[w]! < lowlink[v]!) {
          lowlink[v] = indices[w]!;
        }
      }
    }

    if (lowlink[v] == indices[v]) {
      final component = <String>[];
      while (true) {
        final w = stack.removeLast();
        onStack.remove(w);
        component.add(w);
        if (w == v) break;
      }
      if (component.length > 1 || (graph[v]?.contains(v) ?? false)) {
        cycles.add(component.reversed.toList());
      }
    }
  }

  for (final node in nodes) {
    if (!indices.containsKey(node)) {
      strongConnect(node);
    }
  }
  return cycles;
}

/// 静态架构与分层边界门禁：
/// 1. 零循环依赖（Tarjan SCC，扫描所有非生成 `lib/` 文件的 `import`/`export`）；
/// 2. 零相对路径 `export`；
/// 3. 零违规硬边界：
///    - `lib/core/` 零容忍不得依赖 `lib/data/`、`lib/ui/` 或任何 `package:flutter/` / `dart:ui`；
///    - `lib/data/` 不得依赖 `lib/ui/`；
///    - `view_models/` 与 `controllers/` 不得依赖 `widgets/`；
///    - 非控制器 `lib/ui/` 不得直接依赖 `lib/data/services/` 或 `lib/data/repositories/`；
///    - 非控制器 `lib/ui/features/` 不得依赖 `dart:io`；
///    - `lib/ui/core/` 不得依赖 `lib/ui/shared/` 或 `lib/ui/features/`；
///    - `lib/ui/shared/` 不得依赖 `lib/ui/features/`；
/// 4. 对称精确存量棘轮基线（新增或陈旧未收紧均阻断）：
///    - `lib/data/` -> Flutter UI / `dart:ui`；
///    - 非控制器 `lib/ui/` -> `core/harness/`；
///    - 全量 `lib/ui/features/<feature>/` 跨特性隔离（其中 `settings` <-> `studio` 历史存量走基线棘轮，
///      其余任意特性对零容忍阻断）。
bool runLayerBoundaryGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  Map<String, int> dataToFlutterUiBaseline = kDataToFlutterUiBaseline,
  Map<String, int> uiToCoreHarnessBaseline = kUiToCoreHarnessBaseline,
  Map<String, int> settingsStudioCrossFeatureBaseline =
      kSettingsStudioCrossFeatureBaseline,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final libPath = normalizedRoot == '.' ? 'lib' : '$normalizedRoot/lib';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final libDir = Directory(libPath);
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行架构边界检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(libDir);

  final nonGeneratedPaths = <String>[];
  final existingFiles = <String>{};
  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    existingFiles.add(relPath);
    if (!isGeneratedDartFile(relPath)) {
      nonGeneratedPaths.add(relPath);
    }
  }

  final graph = <String, Set<String>>{};
  final relativeExports = <String>[];
  final hardViolations = <String>[];

  final dataToUiHits = <String, List<String>>{};
  final uiToHarnessHits = <String, List<String>>{};
  final crossFeatureHits = <String, List<String>>{};

  for (final relPath in nonGeneratedPaths) {
    final filePath = normalizedRoot == '.'
        ? relPath
        : '$normalizedRoot/$relPath';
    final rawSource = File(filePath).readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: false,
    );
    final isUi = relPath.startsWith('lib/ui/');
    final isVm =
        relPath.contains('/view_models/') || relPath.contains('/controllers/');

    for (final match in _directivePattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final kind = match.group(1)!;
      final uri = match.group(2)!;
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      final loc = '$relPath:${lineIdx + 1}: $displayLine';

      if (kind == 'export' &&
          !uri.startsWith('package:') &&
          !uri.startsWith('dart:')) {
        relativeExports.add(loc);
      }

      final target = _resolveLibDirectivePath(relPath, uri);
      if (target != null &&
          existingFiles.contains(target) &&
          !isGeneratedDartFile(target)) {
        graph.putIfAbsent(relPath, () => <String>{}).add(target);
      }

      if (relPath.startsWith('lib/core/')) {
        if (target != null && target.startsWith('lib/data/')) {
          hardViolations.add('[core->data] $loc');
        }
        if (target != null && target.startsWith('lib/ui/')) {
          hardViolations.add('[core->ui] $loc');
        }
        if (uri.startsWith('package:flutter/') || uri == 'dart:ui') {
          hardViolations.add('[core->flutter] $loc');
        }
      }

      if (relPath.startsWith('lib/data/')) {
        if (target != null && target.startsWith('lib/ui/')) {
          hardViolations.add('[data->ui] $loc');
        }
        if (_flutterUiDirectives.contains(uri)) {
          dataToUiHits.putIfAbsent(relPath, () => <String>[]).add(loc);
        }
      }

      if (isVm && target != null && target.contains('/widgets/')) {
        hardViolations.add('[vm->widgets] $loc');
      }

      if (isUi && !isVm) {
        if (target != null &&
            (target.startsWith('lib/data/services/') ||
                target.startsWith('lib/data/repositories/'))) {
          hardViolations.add('[ui->data_service] $loc');
        }
        if (target != null && target.startsWith('lib/core/harness/')) {
          uiToHarnessHits.putIfAbsent(relPath, () => <String>[]).add(loc);
        }
        if (relPath.startsWith('lib/ui/features/') && uri == 'dart:io') {
          hardViolations.add('[ui_features->dart_io] $loc');
        }
        if (relPath.startsWith('lib/ui/developer/') && uri == 'dart:io') {
          hardViolations.add('[ui_developer->dart_io] $loc');
        }
      }

      if (relPath.startsWith('lib/ui/developer/') &&
          target != null &&
          (target.contains('/view_models/') ||
              target.contains('/controllers/'))) {
        hardViolations.add('[ui_developer->vm] $loc');
      }

      if (target != null &&
          target.startsWith('lib/ui/developer/') &&
          relPath != 'lib/main.dart' &&
          !relPath.startsWith('lib/ui/developer/')) {
        hardViolations.add('[non_dev->ui_developer] $loc');
      }

      if (relPath.startsWith('lib/ui/core/') && target != null) {
        if (target.startsWith('lib/ui/features/')) {
          hardViolations.add('[ui_core->ui_features] $loc');
        } else if (target.startsWith('lib/ui/shared/')) {
          hardViolations.add('[ui_core->ui_shared] $loc');
        }
      }

      if (relPath.startsWith('lib/ui/shared/') &&
          target != null &&
          target.startsWith('lib/ui/features/')) {
        hardViolations.add('[ui_shared->ui_features] $loc');
      }

      if (target != null) {
        final sourceFeature = _extractUiFeatureName(relPath);
        final targetFeature = _extractUiFeatureName(target);
        if (sourceFeature != null &&
            targetFeature != null &&
            sourceFeature != targetFeature) {
          final isLegacySettingsStudioPair =
              (sourceFeature == 'studio' && targetFeature == 'settings') ||
              (sourceFeature == 'settings' && targetFeature == 'studio');
          if (isLegacySettingsStudioPair) {
            crossFeatureHits.putIfAbsent(relPath, () => <String>[]).add(loc);
          } else {
            hardViolations.add(
              '[cross_feature:$sourceFeature->$targetFeature] $loc',
            );
          }
        }
      }
    }
  }

  final cycles = _findImportCycles(nonGeneratedPaths, graph);
  final ratchetViolations = <String>[];
  final staleBaselineViolations = <String>[];

  void checkRatchet(
    String label,
    Map<String, List<String>> hits,
    Map<String, int> baseline,
  ) {
    final actualCounts = <String, int>{
      for (final entry in hits.entries) entry.key: entry.value.length,
    };
    final result = evaluateSymmetricRatchet(
      actualCounts: actualCounts,
      baseline: baseline,
      formatRegression: (path, actual, allowed) =>
          '[$label] $path (found $actual, baseline allows $allowed):\n'
          '${hits[path]!.map((l) => '      $l').join('\n')}',
      formatStale: (path, actual, allowed) =>
          '[$label] $path (found $actual, baseline allows $allowed — tighten or remove stale baseline entry)',
    );
    ratchetViolations.addAll(result.regressions);
    staleBaselineViolations.addAll(result.staleEntries);
  }

  checkRatchet('data->flutter_ui', dataToUiHits, dataToFlutterUiBaseline);
  checkRatchet('ui->core_harness', uiToHarnessHits, uiToCoreHarnessBaseline);
  checkRatchet(
    'settings<->studio',
    crossFeatureHits,
    settingsStudioCrossFeatureBaseline,
  );

  if (violationsOut != null) {
    for (final cycle in cycles) {
      violationsOut.add('[cycle] ${[...cycle, cycle.first].join(' -> ')}');
    }
    violationsOut
      ..addAll(relativeExports)
      ..addAll(hardViolations)
      ..addAll(ratchetViolations)
      ..addAll(staleBaselineViolations);
  }

  final totalViolations =
      cycles.length +
      relativeExports.length +
      hardViolations.length +
      ratchetViolations.length +
      staleBaselineViolations.length;

  if (totalViolations > 0) {
    if (cycles.isNotEmpty) {
      reporter.error('[gates] 检测到 ${cycles.length} 处循环依赖 (SCC)：');
      for (final cycle in cycles) {
        reporter.error('  - ${[...cycle, cycle.first].join(' -> ')}');
      }
    }
    if (relativeExports.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${relativeExports.length} 处禁止使用的相对路径 export：',
      );
      for (final v in relativeExports) {
        reporter.error('  - $v');
      }
    }
    if (hardViolations.isNotEmpty) {
      reporter.error('[gates] 检测到 ${hardViolations.length} 处零容忍分层边界违规：');
      for (final v in hardViolations) {
        reporter.error('  - $v');
      }
    }
    if (ratchetViolations.isNotEmpty) {
      reporter.error('[gates] 检测到 ${ratchetViolations.length} 处超出存量基线的跨层依赖：');
      for (final v in ratchetViolations) {
        reporter.error('  - $v');
      }
    }
    if (staleBaselineViolations.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${staleBaselineViolations.length} 处陈旧或过宽的分层基线条目（棘轮要求同步收紧或删除）：',
      );
      for (final v in staleBaselineViolations) {
        reporter.error('  - $v');
      }
    }
    return reporter.fail('$totalViolations 处架构违规');
  }

  reporter.info(
    '[gates] 已扫描 ${nonGeneratedPaths.length} 个非生成文件：0 循环依赖，0 相对 export，0 硬边界违规，0 基线回归，0 陈旧基线。',
  );
  return reporter.pass();
}

bool runEmptyCatchGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  Map<String, int> catchBaseline = kEmptyCatchBaseline,
  Map<String, int> onClauseBaseline = kEmptyOnClauseBaseline,
  Map<String, int> catchErrorBaseline = kEmptyCatchErrorBaseline,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final libPath = normalizedRoot == '.' ? 'lib' : '$normalizedRoot/lib';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final libDir = Directory(libPath);
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行空 catch 检查。');
    return reporter.fail();
  }

  final files = listDartFilesSorted(libDir);

  final catchCounts = <String, int>{};
  final catchLines = <String, List<int>>{};
  final onClauseCounts = <String, int>{};
  final onClauseLines = <String, List<int>>{};
  final catchErrorCounts = <String, int>{};
  final catchErrorLines = <String, List<int>>{};
  var scannedFiles = 0;
  var totalEmptyCatches = 0;
  var totalEmptyOnClauses = 0;
  var totalEmptyCatchErrors = 0;

  List<int> matchLines(String content, List<RegExpMatch> matches) => [
    for (final m in matches)
      '\n'.allMatches(content.substring(0, m.start)).length + 1,
  ];

  for (final file in files) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final content = stripDartSourcePreservingLines(
      file.readAsStringSync(),
      maskStrings: true,
    );

    final catchMatches = _emptyCatchPattern.allMatches(content).toList();
    if (catchMatches.isNotEmpty) {
      catchCounts[relPath] = catchMatches.length;
      totalEmptyCatches += catchMatches.length;
      catchLines[relPath] = matchLines(content, catchMatches);
    }

    final onMatches = _emptyOnClausePattern.allMatches(content).toList();
    if (onMatches.isNotEmpty) {
      onClauseCounts[relPath] = onMatches.length;
      totalEmptyOnClauses += onMatches.length;
      onClauseLines[relPath] = matchLines(content, onMatches);
    }

    final catchErrorMatches = _emptyCatchErrorPattern
        .allMatches(content)
        .toList();
    if (catchErrorMatches.isNotEmpty) {
      catchErrorCounts[relPath] = catchErrorMatches.length;
      totalEmptyCatchErrors += catchErrorMatches.length;
      catchErrorLines[relPath] = matchLines(content, catchErrorMatches);
    }
  }

  final regressions = <String>[];
  final staleEntries = <String>[];

  void collectRatchet(
    String label,
    Map<String, int> actualCounts,
    Map<String, List<int>> lineMap,
    Map<String, int> baseline,
  ) {
    final result = evaluateSymmetricRatchet(
      actualCounts: actualCounts,
      baseline: baseline,
      formatRegression: (path, actual, allowed) =>
          '[$label] $path (found $actual, baseline allows $allowed) at line(s): ${lineMap[path]!.join(', ')}',
      formatStale: (path, actual, allowed) =>
          '[$label] $path (found $actual, baseline allows $allowed — tighten or remove stale baseline entry)',
    );
    regressions.addAll(result.regressions);
    staleEntries.addAll(result.staleEntries);
  }

  collectRatchet('catch', catchCounts, catchLines, catchBaseline);
  collectRatchet('on-clause', onClauseCounts, onClauseLines, onClauseBaseline);
  collectRatchet(
    'catchError',
    catchErrorCounts,
    catchErrorLines,
    catchErrorBaseline,
  );

  if (regressions.isNotEmpty || staleEntries.isNotEmpty) {
    if (regressions.isNotEmpty) {
      reporter.error(
        '[gates] 检测到超出基线的空错误处理块（请改用 DiagnosticLogger.logError 记录诊断信息）：',
      );
      for (final v in regressions) {
        reporter.error('  - $v');
      }
    }
    if (staleEntries.isNotEmpty) {
      reporter.error('[gates] 检测到陈旧或过宽的空错误处理基线条目（棘轮要求同步收紧或删除）：');
      for (final v in staleEntries) {
        reporter.error('  - $v');
      }
    }
    final totalFailures = regressions.length + staleEntries.length;
    return reporter.fail('$totalFailures 处违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非生成文件，共 $totalEmptyCatches 处基线内空 catch、$totalEmptyOnClauses 处空 on 子句、$totalEmptyCatchErrors 处空 catchError，0 处新增违规，0 处陈旧基线。',
  );
  return reporter.pass();
}

final RegExp _debugPrintPattern = RegExp(r'(?<![a-zA-Z0-9_])debugPrint\s*\(');
final RegExp _diagnosticSetSinkPattern = RegExp(
  r'DiagnosticLogger\.set(?:Info)?Sink\s*\(',
);

final RegExp rawColorLiteralPattern = RegExp(
  r'(?<![a-zA-Z0-9_])(?:ui\s*\.\s*)?Color(?:\s*\(\s*0[xX][0-9a-fA-F]+|\s*\.\s*from(?:ARGB|RGBO)?\s*\()',
);

final RegExp rawCollectionCastPattern = RegExp(
  r'\bas\s+(?:Map|List)\b(?!\s*<)|\bMap\s*<\s*dynamic\s*,\s*dynamic\s*>',
);

int _lineIndexAtOffset(String source, int offset) {
  var lineIdx = 0;
  for (var i = 0; i < offset; i++) {
    if (source.codeUnitAt(i) == 0x0A) {
      lineIdx++;
    }
  }
  return lineIdx;
}

final RegExp _rawColorsShorthandPattern = RegExp(
  r'(?<![a-zA-Z0-9_])Colors\.(?!transparent\b)[a-zA-Z0-9_]+',
);

final RegExp _inlineBoxShadowPattern = RegExp(
  r'(?<![a-zA-Z0-9_])BoxShadow\s*\(',
);

final RegExp _rawThemeBrightnessPattern = RegExp(
  r'Theme\.of\s*\([^)]*\)\s*\.brightness',
);

final RegExp _rawEdgeInsetsCallPattern = RegExp(
  r'(?<![a-zA-Z0-9_])EdgeInsets\.(?:all|symmetric|only|fromLTRB)\s*\(',
);

final RegExp _rawSizedBoxCallPattern = RegExp(
  r'(?<![a-zA-Z0-9_])SizedBox\s*\(',
);

final RegExp _numericLiteralArgPattern = RegExp(r'^\d+(?:\.\d+)?$');

final Map<double, String> _exactSpacingScaleTokens = {
  2.0: 'AppSpacing.xxs',
  4.0: 'AppSpacing.xs',
  6.0: 'AppSpacing.xsSm',
  8.0: 'AppSpacing.sm',
  10.0: 'AppSpacing.smMd',
  12.0: 'AppSpacing.md',
  14.0: 'AppSpacing.mdLg',
  16.0: 'AppSpacing.lg',
  20.0: 'AppSpacing.xl',
  24.0: 'AppSpacing.xxl',
};

const Set<String> _rawColorAllowlist = {
  'lib/ui/core/widgets/app_color_picker_dialog.dart',
  'lib/data/services/annotation_overlay_renderer.dart',
  'lib/data/models/image_annotation.dart',
};

String? _extractUiFeatureName(String path) {
  const prefix = 'lib/ui/features/';
  if (!path.startsWith(prefix)) return null;
  final rest = path.substring(prefix.length);
  final slash = rest.indexOf('/');
  if (slash <= 0) return null;
  return rest.substring(0, slash);
}

/// 在已完成词法脱敏（字符串/注释已替换为空格）的 Dart 源码 [source] 中，
/// 从左括号下标 [openParenIdx] 向右扫描并返回匹配右括号之后的下标；未闭合时返回 `-1`。
int findBalancedParenEnd(String source, int openParenIdx) {
  var depth = 1;
  var i = openParenIdx + 1;
  while (i < source.length && depth > 0) {
    final ch = source[i];
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      depth--;
    }
    i++;
  }
  return depth == 0 ? i : -1;
}

/// 静态 `debugPrint` 门禁：
/// 禁止 `lib/` 下的非生成代码直接调用 `debugPrint(...)`（仅允许 `lib/main.dart`
/// 中 `DiagnosticLogger.setSink(...)` / `DiagnosticLogger.setInfoSink(...)` 回调体），
/// 统一经 `DiagnosticLogger.logInfo` 或 `DiagnosticLogger.logError` 记录并执行敏感信息脱敏。
bool runDebugPrintGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final libPath = normalizedRoot == '.' ? 'lib' : '$normalizedRoot/lib';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final libDir = Directory(libPath);
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行 debugPrint 检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(libDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );

    final allowedSinkSpans = <({int start, int end})>[];
    if (relPath == 'lib/main.dart') {
      for (final sinkMatch in _diagnosticSetSinkPattern.allMatches(
        maskedSource,
      )) {
        final endIdx = findBalancedParenEnd(maskedSource, sinkMatch.end - 1);
        if (endIdx != -1) {
          allowedSinkSpans.add((start: sinkMatch.start, end: endIdx));
        }
      }
    }

    for (final match in _debugPrintPattern.allMatches(maskedSource)) {
      final insideAllowedSink = allowedSinkSpans.any(
        (span) => match.start >= span.start && match.end <= span.end,
      );
      if (insideAllowedSink) {
        continue;
      }
      final lineIdx = '\n'
          .allMatches(maskedSource.substring(0, match.start))
          .length;
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
  }

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处绕过 DiagnosticLogger 的 debugPrint 调用（请改用 DiagnosticLogger.logInfo / logError）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非生成文件，0 处未受控 debugPrint 调用。');
  return reporter.pass();
}

/// 静态裸色值门禁：
/// 禁止 `lib/` 下（`lib/ui/core/theme/` 与色板/批注墨水白名单之外）的非生成代码直接写
/// `Color(0x...)` 或 `ui.Color(0x...)`，统一使用主题色扩展或 `AppChromeColors` 令牌。
bool runRawColorLiteralGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final libPath = normalizedRoot == '.' ? 'lib' : '$normalizedRoot/lib';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final libDir = Directory(libPath);
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行裸色值检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(libDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (relPath.startsWith('lib/ui/core/theme/') ||
        _rawColorAllowlist.contains(relPath) ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );
    for (final match in rawColorLiteralPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
    if (relPath.startsWith('lib/ui/')) {
      for (final match in _rawColorsShorthandPattern.allMatches(maskedSource)) {
        final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
        final displayLine = lineIdx < rawLines.length
            ? rawLines[lineIdx].trim()
            : '';
        violations.add('$relPath:${lineIdx + 1}: $displayLine');
      }
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处裸 Color(0x...) / Color.from* 或非透明 Colors.* 字面量（请改用 context.colors / AppChromeColors，仅允许 Colors.transparent）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非主题/非白名单源码文件，0 处裸 Color 字面量违规。');
  return reporter.pass();
}

/// 静态触感与 Tooltip 延迟 Token 门禁：
/// 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成 Dart 代码直接调用
/// `HapticFeedback.*`、向 `waitDuration:` 传入裸 `Duration(...)` 字面量，
/// 或在 `lib/ui/core/widgets/app_tooltip.dart` 之外直接构造裸 Material `Tooltip(`，
/// 统一使用 `AppHaptics`、`AppMotionDurations` 与 `AppTooltip`。
bool runUiHapticsAndTooltipTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 UI 触感与 Tooltip 延迟令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final normalizedPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (normalizedPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(normalizedPath)) {
      continue;
    }
    scannedFiles++;

    final isAppTooltipFile =
        normalizedPath == 'lib/ui/core/widgets/app_tooltip.dart';
    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );
    final reasonsByLine = <int, Set<String>>{};
    void recordMatch(RegExp pattern, String reason) {
      for (final match in pattern.allMatches(maskedSource)) {
        final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
        reasonsByLine.putIfAbsent(lineIdx, () => <String>{}).add(reason);
      }
    }

    recordMatch(_rawHapticFeedbackPattern, 'HapticFeedback (请改用 AppHaptics)');
    recordMatch(
      _rawTooltipWaitDurationPattern,
      'waitDuration (请改用 AppMotionDurations)',
    );
    if (!isAppTooltipFile) {
      recordMatch(rawTooltipWidgetPattern, 'Tooltip (请改用 AppTooltip)');
    }

    final sortedLines = reasonsByLine.keys.toList()..sort();
    for (final lineIdx in sortedLines) {
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      final reasons = reasonsByLine[lineIdx]!.toList();
      violations.add(
        '$normalizedPath:${lineIdx + 1}: [${reasons.join(' / ')}] $displayLine',
      );
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处绕过 AppHaptics / AppMotionDurations / AppTooltip 的违规调用：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处裸 HapticFeedback、Tooltip 或 waitDuration 违规。',
  );
  return reporter.pass();
}

/// 静态集合强转门禁：
/// 禁止 `lib/` 下非生成代码使用无类型参数的 `as Map`、`as List` 强转以及
/// `Map<dynamic, dynamic>` 注解，统一改用 Dart 3 类型模式匹配（如
/// `case final Map<Object?, Object?>`、`case final List<Object?>`）或参数化类型。
bool runRawCollectionCastGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final libPath = normalizedRoot == '.' ? 'lib' : '$normalizedRoot/lib';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final libDir = Directory(libPath);
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行裸集合强转检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(libDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );
    for (final match in rawCollectionCastPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处裸集合强转或 Map<dynamic, dynamic>（请改用类型模式匹配或 Map<Object?, Object?>）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非生成源码文件，0 处裸集合强转违规。');
  return reporter.pass();
}

/// 匹配 `lib/data/` 中内联的 `as num` 或 `as num?` 强转。
final RegExp rawDataNumericCastPattern = RegExp(
  r'\bas\s+num\??(?![A-Za-z0-9_])',
);

/// 静态数据层数值强转门禁：
/// 禁止 `lib/data/` 下非生成代码使用内联 `as num` / `as num?` 强转，
/// 统一改用 `package:novelai_harness/core/utils/json_read_helpers.dart`
/// (`readJsonInt` / `readJsonDouble` / `readJsonNullableInt` /
/// `readJsonNullableDouble` / `coerceJsonDouble`) 或 Dart 3 类型模式匹配。
bool runDataNumericCastGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final dataPath = normalizedRoot == '.'
      ? 'lib/data'
      : '$normalizedRoot/lib/data';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final dataDir = Directory(dataPath);
  if (!dataDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/data/ 目录，无法执行数据层数值强转检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(dataDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );
    for (final match in rawDataNumericCastPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
  }

  violationsOut?.addAll(violations);

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] 检测到 ${violations.length} 处数据层内联 `as num` 强转（请改用 core/utils/json_read_helpers.dart 或 Dart 3 模式匹配）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个数据层非生成源码文件，0 处内联 as num 强转违规。');
  return reporter.pass();
}

/// 静态 UI 阴影与亮度 Token 门禁：
/// 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成代码直接写内联 `BoxShadow(...)`
/// 或直接调用 `Theme.of(context).brightness`，统一使用 `AppShadows` / `ThemeContextX`
/// (`context.shadowSubtle` / `context.shadowElevated` / `context.shadowDialog` /
/// `context.isDarkMode` / `context.themeBrightness`)。
bool runUiChromeTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行阴影与亮度令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final shadowViolations = <String>[];
  final brightnessViolations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (relPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );

    for (final match in _inlineBoxShadowPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      shadowViolations.add('$relPath:${lineIdx + 1}: $displayLine');
    }

    for (final match in _rawThemeBrightnessPattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      brightnessViolations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
  }

  if (shadowViolations.isNotEmpty || brightnessViolations.isNotEmpty) {
    if (shadowViolations.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${shadowViolations.length} 处内联 BoxShadow(...) 调用（请统一使用 AppShadows 或 context.shadowSubtle/Elevated/Dialog）：',
      );
      for (final v in shadowViolations) {
        reporter.error('  - $v');
      }
    }
    if (brightnessViolations.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${brightnessViolations.length} 处直接 Theme.of(context).brightness 调用（请统一使用 context.isDarkMode 或 context.themeBrightness）：',
      );
      for (final v in brightnessViolations) {
        reporter.error('  - $v');
      }
    }
    final total = shadowViolations.length + brightnessViolations.length;
    return reporter.fail('$total 处违规');
  }

  reporter.info('[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处内联 BoxShadow 与裸亮度查询违规。');
  return reporter.pass();
}

/// 按顶层逗号切分已脱敏参数列表 [inner]，返回每个片段的 `(start, end)` 字符偏移区间。
List<(int, int)> splitTopLevelArgRanges(String inner) {
  final ranges = <(int, int)>[];
  var depth = 0;
  var segStart = 0;
  for (var i = 0; i < inner.length; i++) {
    final ch = inner[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    }
    if (ch == ',' && depth == 0) {
      ranges.add((segStart, i));
      segStart = i + 1;
    }
  }
  if (segStart < inner.length) {
    ranges.add((segStart, inner.length));
  }
  return ranges;
}

List<String> _splitTopLevelArgs(String inner) {
  return <String>[
    for (final (start, end) in splitTopLevelArgRanges(inner))
      inner.substring(start, end).trim(),
  ];
}

/// 静态间距 Token 门禁：
/// 1. 零容忍阻断 `lib/ui/` 下（`lib/ui/core/theme/` 之外）命中 `AppSpacing` 标尺
///    (`2` / `4` / `6` / `8` / `10` / `12` / `14` / `16` / `20` / `24`) 的裸数字
///    `EdgeInsets.*` 与无子组件单轴间隔 `SizedBox(width: ...)` / `SizedBox(height: ...)`；
/// 2. 对非标尺存量裸数字间距调用执行对称精确棘轮 (`kRawSpacingBaseline`)，禁止新增并在
///    清理存量时要求同步收紧基线；允许 `EdgeInsets.zero`、`SizedBox.shrink()` 与
///    带 `child` 或双轴尺寸的 `SizedBox`。
bool runAppSpacingTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  Map<String, int> baseline = kRawSpacingBaseline,
  List<String>? exactViolationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 AppSpacing 令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final exactMatchViolations = <String>[];
  final actualOffScaleCounts = <String, int>{};
  var scannedFiles = 0;
  var totalOffScaleCalls = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (relPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );

    var offScaleInFile = 0;

    for (final match in _rawEdgeInsetsCallPattern.allMatches(maskedSource)) {
      final openIdx = match.end - 1;
      final endIdx = findBalancedParenEnd(maskedSource, openIdx);
      if (endIdx == -1) continue;
      final inner = maskedSource.substring(openIdx + 1, endIdx - 1);
      final args = _splitTopLevelArgs(inner);
      final exactSuggestions = <String>[];
      var hasOffScale = false;
      for (final arg in args) {
        if (arg.isEmpty) continue;
        final colonIdx = arg.indexOf(':');
        final val = (colonIdx == -1 ? arg : arg.substring(colonIdx + 1)).trim();
        if (!_numericLiteralArgPattern.hasMatch(val)) continue;
        final numVal = double.tryParse(val);
        if (numVal == null || numVal == 0.0) continue;
        final token = _exactSpacingScaleTokens[numVal];
        if (token != null) {
          exactSuggestions.add('$val -> $token');
        } else {
          hasOffScale = true;
        }
      }
      if (exactSuggestions.isNotEmpty) {
        final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
        final displayLine = lineIdx < rawLines.length
            ? rawLines[lineIdx].trim()
            : '';
        exactMatchViolations.add(
          '$relPath:${lineIdx + 1}: $displayLine (建议改用 ${exactSuggestions.join(', ')})',
        );
      } else if (hasOffScale) {
        offScaleInFile++;
      }
    }

    for (final match in _rawSizedBoxCallPattern.allMatches(maskedSource)) {
      final openIdx = match.end - 1;
      final endIdx = findBalancedParenEnd(maskedSource, openIdx);
      if (endIdx == -1) continue;
      final inner = maskedSource.substring(openIdx + 1, endIdx - 1);
      final args = _splitTopLevelArgs(inner);
      final argMap = <String, String>{};
      for (final arg in args) {
        if (arg.isEmpty) continue;
        final colonIdx = arg.indexOf(':');
        if (colonIdx == -1) continue;
        final key = arg.substring(0, colonIdx).trim();
        final val = arg.substring(colonIdx + 1).trim();
        argMap[key] = val;
      }
      if (argMap.containsKey('child')) continue;
      final hasWidth = argMap.containsKey('width');
      final hasHeight = argMap.containsKey('height');
      if (hasWidth == hasHeight) continue;
      final val = (hasWidth ? argMap['width'] : argMap['height'])!;
      if (!_numericLiteralArgPattern.hasMatch(val)) continue;
      final numVal = double.tryParse(val);
      if (numVal == null || numVal == 0.0) continue;
      final token = _exactSpacingScaleTokens[numVal];
      if (token != null) {
        final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
        final displayLine = lineIdx < rawLines.length
            ? rawLines[lineIdx].trim()
            : '';
        exactMatchViolations.add(
          '$relPath:${lineIdx + 1}: $displayLine (建议改用 $token)',
        );
      } else {
        offScaleInFile++;
      }
    }

    if (offScaleInFile > 0) {
      actualOffScaleCounts[relPath] = offScaleInFile;
      totalOffScaleCalls += offScaleInFile;
    }
  }

  exactViolationsOut?.addAll(exactMatchViolations);

  final ratchet = evaluateSymmetricRatchet(
    actualCounts: actualOffScaleCounts,
    baseline: baseline,
    formatRegression: (path, actual, allowed) =>
        '$path: 裸间距调用超出基线 (actual=$actual, baseline=$allowed)',
    formatStale: (path, actual, allowed) =>
        '$path: 裸间距基线陈旧，请同步收紧 kRawSpacingBaseline (actual=$actual, baseline=$allowed)',
  );

  if (exactMatchViolations.isNotEmpty || ratchet.hasFailures) {
    if (exactMatchViolations.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${exactMatchViolations.length} 处命中 AppSpacing 标尺的裸数字间距调用（请统一使用 AppSpacing.xxs/xs/xsSm/sm/smMd/md/mdLg/lg/xl/xxl）：',
      );
      for (final v in exactMatchViolations) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.regressions.isNotEmpty) {
      reporter.error('[gates] 检测到新增非标尺裸间距调用（请优先使用 AppSpacing 标尺令牌）：');
      for (final v in ratchet.regressions) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.staleEntries.isNotEmpty) {
      reporter.error('[gates] 检测到陈旧的 kRawSpacingBaseline 基线条目（棘轮要求同步收紧或删除）：');
      for (final v in ratchet.staleEntries) {
        reporter.error('  - $v');
      }
    }
    final totalFailures =
        exactMatchViolations.length +
        ratchet.regressions.length +
        ratchet.staleEntries.length;
    return reporter.fail('$totalFailures 处违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处标尺裸间距违规，共 $totalOffScaleCalls 处基线内非标尺间距调用，0 处新增回归，0 处陈旧基线。',
  );
  return reporter.pass();
}

final RegExp _opacityLiteralPattern = RegExp(
  r'^-?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?$',
);

final RegExp _rawWithValuesCallPattern = RegExp(r'\.withValues\s*\(');

final Map<double, String> _exactOpacityScaleTokens = {
  0.03: 'AppOpacity.hoverSubtleLight',
  0.04: 'AppOpacity.hoverLight',
  0.05: 'AppOpacity.hoverSubtleDark',
  0.06: 'AppOpacity.hoverDark',
  0.07: 'AppOpacity.groupedRowHoverDark',
  0.08: 'AppOpacity.tintSubtle',
  0.09: 'AppOpacity.selectedTint',
  0.12: 'AppOpacity.tintMedium',
  0.14: 'AppOpacity.selectedHoverTint',
  0.18: 'AppOpacity.tintStrong',
  0.25: 'AppOpacity.borderSubtle',
  0.35: 'AppOpacity.borderActive',
  0.45: 'AppOpacity.disabled',
  0.5: 'AppOpacity.half',
  0.55: 'AppOpacity.mutedSoft',
  0.6: 'AppOpacity.mutedHover',
  0.65: 'AppOpacity.mutedFill',
  0.72: 'AppOpacity.mutedHoverStrong',
};

final RegExp _rawOpacityWidgetPattern = RegExp(
  r'(?<![A-Za-z0-9_])Opacity\s*\(',
);

/// 静态透明度 Token 门禁：
/// 1. 零容忍阻断 `lib/ui/` 下（`lib/ui/core/theme/` 之外）命中 `AppOpacity` 18 个语义令牌
///    的裸数字 `.withValues(alpha: <literal>)` 与 `Opacity(opacity: <literal>)` 调用，并输出建议令牌名；
/// 2. 允许 `0` / `0.0` / `1` / `1.0`；
/// 3. 对非标尺存量裸数字透明度调用执行对称精确棘轮 (`kRawOpacityBaseline`)，
///    禁止新增并在清理存量时要求同步收紧基线。
bool runAppOpacityTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  Map<String, int> baseline = kRawOpacityBaseline,
  List<String>? exactViolationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 AppOpacity 令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final exactMatchViolations = <String>[];
  final actualOffScaleCounts = <String, int>{};
  var scannedFiles = 0;
  var totalOffScaleCalls = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (relPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );

    var offScaleInFile = 0;

    void inspectNamedOpacityCalls(RegExp pattern, String paramName) {
      for (final match in pattern.allMatches(maskedSource)) {
        final openIdx = match.end - 1;
        final endIdx = findBalancedParenEnd(maskedSource, openIdx);
        if (endIdx == -1) continue;
        final inner = maskedSource.substring(openIdx + 1, endIdx - 1);
        final args = _splitTopLevelArgs(inner);
        for (final arg in args) {
          if (arg.isEmpty) continue;
          final colonIdx = arg.indexOf(':');
          if (colonIdx == -1) continue;
          final key = arg.substring(0, colonIdx).trim();
          if (key != paramName) continue;
          final val = arg.substring(colonIdx + 1).trim().replaceAll('_', '');
          if (!_opacityLiteralPattern.hasMatch(val)) continue;
          final numVal = double.tryParse(val);
          if (numVal == null || numVal == 0.0 || numVal == 1.0) continue;
          final token = _exactOpacityScaleTokens[numVal];
          if (token != null) {
            final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
            final displayLine = lineIdx < rawLines.length
                ? rawLines[lineIdx].trim()
                : '';
            exactMatchViolations.add(
              '$relPath:${lineIdx + 1}: $displayLine (建议改用 $token)',
            );
          } else {
            offScaleInFile++;
          }
        }
      }
    }

    inspectNamedOpacityCalls(_rawWithValuesCallPattern, 'alpha');
    inspectNamedOpacityCalls(_rawOpacityWidgetPattern, 'opacity');

    if (offScaleInFile > 0) {
      actualOffScaleCounts[relPath] = offScaleInFile;
      totalOffScaleCalls += offScaleInFile;
    }
  }

  exactViolationsOut?.addAll(exactMatchViolations);

  final ratchet = evaluateSymmetricRatchet(
    actualCounts: actualOffScaleCounts,
    baseline: baseline,
    formatRegression: (path, actual, allowed) =>
        '$path: 裸透明度调用超出基线 (actual=$actual, baseline=$allowed)',
    formatStale: (path, actual, allowed) =>
        '$path: 裸透明度基线陈旧，请同步收紧 kRawOpacityBaseline (actual=$actual, baseline=$allowed)',
  );

  if (exactMatchViolations.isNotEmpty || ratchet.hasFailures) {
    if (exactMatchViolations.isNotEmpty) {
      reporter.error(
        '[gates] 检测到 ${exactMatchViolations.length} 处命中 AppOpacity 语义令牌的裸数字透明度调用（请改用 AppOpacity.*）：',
      );
      for (final v in exactMatchViolations) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.regressions.isNotEmpty) {
      reporter.error('[gates] 检测到新增非标尺裸透明度调用（请优先使用 AppOpacity 语义令牌）：');
      for (final v in ratchet.regressions) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.staleEntries.isNotEmpty) {
      reporter.error('[gates] 检测到陈旧的 kRawOpacityBaseline 基线条目（棘轮要求同步收紧或删除）：');
      for (final v in ratchet.staleEntries) {
        reporter.error('  - $v');
      }
    }
    final totalFailures =
        exactMatchViolations.length +
        ratchet.regressions.length +
        ratchet.staleEntries.length;
    return reporter.fail('$totalFailures 处违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非主题源码文件，0 处标尺裸透明度违规，共 $totalOffScaleCalls 处基线内非标尺透明度调用，0 处新增回归，0 处陈旧基线。',
  );
  return reporter.pass();
}

final RegExp _rawMotionDurationPattern = RegExp(
  r'(?<![A-Za-z0-9_])Duration\s*\(\s*milliseconds\s*:\s*[0-9_]+\s*,?\s*\)',
);
final RegExp _runtimeFlippedCurvePattern = RegExp(r'\.flipped\b');

/// 静态动效 Token 门禁：
/// 1. 零容忍阻断 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的运行期 `.flipped` 曲线分配，
///    要求改用 `AppMotionCurves.*Reverse` 编译期常量或 `AppMotion.reverseCurve(...)`；
/// 2. 零容忍阻断 `lib/ui/features/`（非 `view_models/` / `controllers/`）中的裸
///    `Duration(milliseconds: <literal>)` 字面量，要求统一使用 `AppMotionDurations.*`；
/// 3. 对非特性层 (`lib/ui/core/` / `lib/ui/shared/` / `lib/ui/developer/`) 的存量裸毫秒时长
///    执行对称精确棘轮 (`kRawMotionDurationBaseline`)。
bool runAppMotionTokenGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
  Map<String, int> baseline = kRawMotionDurationBaseline,
  List<String>? violationsOut,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final uiPath = normalizedRoot == '.' ? 'lib/ui' : '$normalizedRoot/lib/ui';
  final rootPrefix = normalizedRoot == '.' ? null : '$normalizedRoot/';
  final uiDir = Directory(uiPath);
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 AppMotion 令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final hardViolations = <String>[];
  final actualNonFeatureCounts = <String, int>{};
  var scannedFiles = 0;
  var totalBaselineDurations = 0;

  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path, rootPrefix: rootPrefix);
    if (relPath.startsWith('lib/ui/core/theme/') ||
        relPath.contains('/view_models/') ||
        relPath.contains('/controllers/') ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = stripDartSourcePreservingLines(
      rawSource,
      maskStrings: true,
    );

    for (final match in _runtimeFlippedCurvePattern.allMatches(maskedSource)) {
      final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      hardViolations.add(
        '[flipped_curve] $relPath:${lineIdx + 1}: $displayLine (请改用 AppMotionCurves.*Reverse 或 AppMotion.reverseCurve)',
      );
    }

    final isFeatureUi = relPath.startsWith('lib/ui/features/');
    var nonFeatureDurationsInFile = 0;
    for (final match in _rawMotionDurationPattern.allMatches(maskedSource)) {
      if (isFeatureUi) {
        final lineIdx = _lineIndexAtOffset(maskedSource, match.start);
        final displayLine = lineIdx < rawLines.length
            ? rawLines[lineIdx].trim()
            : '';
        hardViolations.add(
          '[raw_duration] $relPath:${lineIdx + 1}: $displayLine (请改用 AppMotionDurations.*)',
        );
      } else {
        nonFeatureDurationsInFile++;
      }
    }

    if (nonFeatureDurationsInFile > 0) {
      actualNonFeatureCounts[relPath] = nonFeatureDurationsInFile;
      totalBaselineDurations += nonFeatureDurationsInFile;
    }
  }

  final ratchet = evaluateSymmetricRatchet(
    actualCounts: actualNonFeatureCounts,
    baseline: baseline,
    formatRegression: (path, actual, allowed) =>
        '$path: 非特性层裸毫秒时长超出基线 (actual=$actual, baseline=$allowed)',
    formatStale: (path, actual, allowed) =>
        '$path: 裸毫秒时长基线陈旧，请同步收紧 kRawMotionDurationBaseline (actual=$actual, baseline=$allowed)',
  );

  violationsOut
    ?..addAll(hardViolations)
    ..addAll(ratchet.regressions)
    ..addAll(ratchet.staleEntries);

  if (hardViolations.isNotEmpty || ratchet.hasFailures) {
    if (hardViolations.isNotEmpty) {
      reporter.error('[gates] 检测到 ${hardViolations.length} 处动效令牌违规：');
      for (final v in hardViolations) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.regressions.isNotEmpty) {
      reporter.error('[gates] 检测到新增非特性层裸毫秒时长（请优先使用 AppMotionDurations.*）：');
      for (final v in ratchet.regressions) {
        reporter.error('  - $v');
      }
    }
    if (ratchet.staleEntries.isNotEmpty) {
      reporter.error(
        '[gates] 检测到陈旧的 kRawMotionDurationBaseline 基线条目（棘轮要求同步收紧或删除）：',
      );
      for (final v in ratchet.staleEntries) {
        reporter.error('  - $v');
      }
    }
    final totalFailures =
        hardViolations.length +
        ratchet.regressions.length +
        ratchet.staleEntries.length;
    return reporter.fail('$totalFailures 处违规');
  }

  reporter.info(
    '[gates] 已扫描 $scannedFiles 个非主题 UI 文件，0 处运行期 .flipped 或特性层裸时长违规，共 $totalBaselineDurations 处基线内非特性层计时，0 处新增回归，0 处陈旧基线。',
  );
  return reporter.pass();
}

/// 静态版本同步门禁：
/// 校验 `lib/ui/features/settings/widgets/about_settings_tab.dart` 中的
/// `APP_VERSION` / `APP_BUILD_NUMBER` 兜底常量与 `pubspec.yaml` 的 `version: x.y.z+N` 一致。
bool runAboutVersionSyncGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final pubspecPath = normalizedRoot == '.'
      ? 'pubspec.yaml'
      : '$normalizedRoot/pubspec.yaml';
  final aboutPath = normalizedRoot == '.'
      ? 'lib/ui/features/settings/widgets/about_settings_tab.dart'
      : '$normalizedRoot/lib/ui/features/settings/widgets/about_settings_tab.dart';

  final pubspecFile = File(pubspecPath);
  final aboutFile = File(aboutPath);
  if (!pubspecFile.existsSync() || !aboutFile.existsSync()) {
    reporter.error(
      '[gates] 缺少 pubspec.yaml 或 about_settings_tab.dart，无法执行版本同步检查。',
    );
    return reporter.fail();
  }

  final pubspecSource = pubspecFile.readAsStringSync();
  final pubspecMatch = RegExp(
    r'''^version:\s*['"]?([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)\+([0-9]+)['"]?\s*(?:#.*)?$''',
    multiLine: true,
  ).firstMatch(pubspecSource);
  if (pubspecMatch == null) {
    reporter.error('[gates] 无法从 pubspec.yaml 解析 version: x.y.z+N。');
    return reporter.fail();
  }
  final expectedVersion = pubspecMatch.group(1)!;
  final expectedBuild = pubspecMatch.group(2)!;

  final aboutSource = aboutFile.readAsStringSync();
  final appVersionMatch = RegExp(
    r'''String\.fromEnvironment\(\s*'APP_VERSION'\s*,\s*defaultValue:\s*'([^']+)'\s*,?\s*\)''',
  ).firstMatch(aboutSource);
  final buildNumberMatch = RegExp(
    r'''String\.fromEnvironment\(\s*'APP_BUILD_NUMBER'\s*,\s*defaultValue:\s*'([^']+)'\s*,?\s*\)''',
  ).firstMatch(aboutSource);

  if (appVersionMatch == null || buildNumberMatch == null) {
    reporter.error(
      '[gates] about_settings_tab.dart 未按规范通过 String.fromEnvironment(\'APP_VERSION\' / \'APP_BUILD_NUMBER\') 声明兜底版本号。',
    );
    return reporter.fail();
  }

  final actualVersion = appVersionMatch.group(1)!;
  final actualBuild = buildNumberMatch.group(1)!;
  if (actualVersion != expectedVersion || actualBuild != expectedBuild) {
    reporter.error(
      '[gates] About 版本号兜底常量与 pubspec.yaml 不一致：pubspec=$expectedVersion+$expectedBuild，about=$actualVersion+$actualBuild。',
    );
    return reporter.fail();
  }

  reporter.info(
    '[gates] About 版本号兜底常量与 pubspec.yaml 一致 ($expectedVersion+$expectedBuild)。',
  );
  return reporter.pass();
}

final RegExp _workerBuildHashLinePattern = RegExp(
  r'''^export const WORKER_BUILD_HASH = ['"][^'"]*['"];$''',
  multiLine: true,
);

/// 根据 Cloudflare Worker `src/*.js` 内容计算确定性 12 位 SHA-256 源码指纹。
///
/// 统一换行符为 LF 并掩码 `constants.js` 中的 `WORKER_BUILD_HASH` 声明行，
/// 确保跨平台一致且不会产生哈希自指循环。
String computeCloudflareWorkerBuildHash(Map<String, String> moduleSources) {
  final fileNames = moduleSources.keys.toList()..sort();
  final buffer = StringBuffer();
  for (final name in fileNames) {
    var normalized = (moduleSources[name] ?? '').replaceAll('\r\n', '\n');
    if (name == 'constants.js') {
      normalized = normalized.replaceAll(
        _workerBuildHashLinePattern,
        "export const WORKER_BUILD_HASH = '<BUILD_HASH>';",
      );
    }
    buffer
      ..write(name)
      ..write('\n')
      ..write(normalized)
      ..write('\n');
  }
  return sha256
      .convert(utf8.encode(buffer.toString()))
      .toString()
      .substring(0, 12);
}

/// 静态 Cloudflare Worker 资产与版本同步门禁：
/// 校验 `cloudflare/prompt-library-sync/src/*.js`、`wrangler.toml`、
/// `assets/cloudflare_worker/*.js` 与 `lib/data/models/cloud_sync/cloudflare_worker_bundle.dart`
/// 之间的版本、指纹、兼容日期与模块文件完全一致。
bool runCloudflareWorkerSyncGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);

  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  String joinRoot(String rel) =>
      normalizedRoot == '.' ? rel : '$normalizedRoot/$rel';

  final srcDir = Directory(joinRoot('cloudflare/prompt-library-sync/src'));
  final assetDir = Directory(joinRoot('assets/cloudflare_worker'));
  final wranglerFile = File(
    joinRoot('cloudflare/prompt-library-sync/wrangler.toml'),
  );
  final bundleFile = File(
    joinRoot('lib/data/models/cloud_sync/cloudflare_worker_bundle.dart'),
  );

  if (!srcDir.existsSync() ||
      !assetDir.existsSync() ||
      !wranglerFile.existsSync() ||
      !bundleFile.existsSync()) {
    reporter.error(
      '[gates] 缺少 Cloudflare Worker 源码、wrangler.toml、assets/cloudflare_worker 或 cloudflare_worker_bundle.dart。',
    );
    return reporter.fail();
  }

  Map<String, String> readJsFiles(Directory dir) {
    final map = <String, String>{};
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = normalizeRelPath(entity.path).split('/').last;
      if (!name.endsWith('.js')) continue;
      map[name] = entity.readAsStringSync().replaceAll('\r\n', '\n');
    }
    return map;
  }

  final srcFiles = readJsFiles(srcDir);
  final assetFiles = readJsFiles(assetDir);
  if (srcFiles.isEmpty) {
    reporter.error('[gates] cloudflare/prompt-library-sync/src 下未找到任何 .js 模块。');
    return reporter.fail();
  }

  final violations = <String>[];
  final srcNames = srcFiles.keys.toList()..sort();
  final assetNames = assetFiles.keys.toList()..sort();

  for (final name in srcNames) {
    if (!assetFiles.containsKey(name)) {
      violations.add('assets/cloudflare_worker 缺少模块文件: $name');
    } else if (assetFiles[name] != srcFiles[name]) {
      violations.add('assets/cloudflare_worker/$name 与 Worker 源码不一致');
    }
  }
  for (final name in assetNames) {
    if (!srcFiles.containsKey(name)) {
      violations.add('assets/cloudflare_worker 存在多余文件: $name');
    }
  }

  final constantsSource = srcFiles['constants.js'] ?? '';
  final protoMatch = RegExp(
    r'export const PROTOCOL_VERSION = (\d+);',
  ).firstMatch(constantsSource);
  final versionMatch = RegExp(
    r'''export const WORKER_VERSION = ['"]([^'"]+)['"];''',
  ).firstMatch(constantsSource);
  final hashMatch = RegExp(
    r'''export const WORKER_BUILD_HASH = ['"]([^'"]+)['"];''',
  ).firstMatch(constantsSource);

  if (protoMatch == null || versionMatch == null || hashMatch == null) {
    violations.add(
      'constants.js 缺少 PROTOCOL_VERSION / WORKER_VERSION / WORKER_BUILD_HASH 声明',
    );
  } else {
    final expectedHash = computeCloudflareWorkerBuildHash(srcFiles);
    final actualSrcHash = hashMatch.group(1)!;
    if (actualSrcHash != expectedHash) {
      violations.add(
        'constants.js 的 WORKER_BUILD_HASH=$actualSrcHash 与源码计算值 $expectedHash 不一致',
      );
    }

    final wranglerSource = wranglerFile.readAsStringSync();
    final compatMatch = RegExp(
      r'''^compatibility_date\s*=\s*['"]([^'"]+)['"]''',
      multiLine: true,
    ).firstMatch(wranglerSource);
    final mainMatch = RegExp(
      r'''^main\s*=\s*['"]([^'"]+)['"]''',
      multiLine: true,
    ).firstMatch(wranglerSource);
    final expectedCompat = compatMatch?.group(1) ?? '';
    final expectedMain = (mainMatch?.group(1) ?? '').replaceFirst(
      RegExp(r'^src/'),
      '',
    );
    if (expectedCompat.isEmpty || expectedMain.isEmpty) {
      violations.add('wrangler.toml 缺少 compatibility_date 或 main 声明');
    }

    final bundleSource = bundleFile.readAsStringSync();
    final dartProto = RegExp(
      r'static const int protocolVersion = (\d+);',
    ).firstMatch(bundleSource)?.group(1);
    final dartVersion = RegExp(
      r'''static const String workerVersion = ['"]([^'"]+)['"];''',
    ).firstMatch(bundleSource)?.group(1);
    final dartHash = RegExp(
      r'''static const String workerBuildHash = ['"]([^'"]+)['"];''',
    ).firstMatch(bundleSource)?.group(1);
    final dartCompat = RegExp(
      r'''static const String compatibilityDate = ['"]([^'"]+)['"];''',
    ).firstMatch(bundleSource)?.group(1);
    final dartMain = RegExp(
      r'''static const String mainModule = ['"]([^'"]+)['"];''',
    ).firstMatch(bundleSource)?.group(1);

    final moduleListMatch = RegExp(
      r'static const List<String> moduleFiles = <String>\[([\s\S]*?)\];',
    ).firstMatch(bundleSource);
    final dartModules = <String>[
      if (moduleListMatch != null)
        for (final m in RegExp(
          r'''['"]([^'"]+)['"]''',
        ).allMatches(moduleListMatch.group(1)!))
          m.group(1)!,
    ]..sort();

    if (dartProto != protoMatch.group(1)) {
      violations.add(
        'CloudflareWorkerBundle.protocolVersion ($dartProto) 与 constants.js (${protoMatch.group(1)}) 不一致',
      );
    }
    if (dartVersion != versionMatch.group(1)) {
      violations.add(
        'CloudflareWorkerBundle.workerVersion ($dartVersion) 与 constants.js (${versionMatch.group(1)}) 不一致',
      );
    }
    if (dartHash != expectedHash) {
      violations.add(
        'CloudflareWorkerBundle.workerBuildHash ($dartHash) 与源码指纹 ($expectedHash) 不一致',
      );
    }
    if (expectedCompat.isNotEmpty && dartCompat != expectedCompat) {
      violations.add(
        'CloudflareWorkerBundle.compatibilityDate ($dartCompat) 与 wrangler.toml ($expectedCompat) 不一致',
      );
    }
    if (expectedMain.isNotEmpty && dartMain != expectedMain) {
      violations.add(
        'CloudflareWorkerBundle.mainModule ($dartMain) 与 wrangler.toml ($expectedMain) 不一致',
      );
    }
    if (dartModules.join(',') != srcNames.join(',')) {
      violations.add(
        'CloudflareWorkerBundle.moduleFiles (${dartModules.join(', ')}) 与 src/*.js (${srcNames.join(', ')}) 不一致',
      );
    }
  }

  if (violations.isNotEmpty) {
    reporter.error(
      '[gates] Cloudflare Worker 资产与版本同步检查失败（请运行 dart run tool/sync_cloudflare_worker_assets.dart）：',
    );
    for (final v in violations) {
      reporter.error('  - $v');
    }
    return reporter.fail('${violations.length} 处不一致');
  }

  reporter.info(
    '[gates] Cloudflare Worker 内置资产与版本指纹一致 (v${versionMatch!.group(1)} · ${hashMatch!.group(1)} · ${srcNames.length} 个模块)。',
  );
  return reporter.pass();
}

/// 开发者画板 `@DevStory` 注册表同步门禁：
/// 校验 `lib/ui/developer/generated_story_registry.g.dart` 与
/// `lib/ui/developer/stories/` 下的 `@DevStory` 注解保持完全一致。
bool runDevStoryRegistrySyncGate(
  String title,
  DateTime scriptStart, {
  String rootDir = '.',
  bool emitOutput = true,
}) {
  final reporter = GateReporter(title, scriptStart, emitOutput: emitOutput);
  final normalizedRoot = normalizeRelPath(
    rootDir,
  ).replaceAll(RegExp(r'/+$'), '');
  final registryPath = normalizedRoot == '.'
      ? kDevStoryRegistryRelPath
      : '$normalizedRoot/$kDevStoryRegistryRelPath';

  final codegen = generateDevStoryRegistry(rootDir: rootDir);
  if (!codegen.ok) {
    reporter.error('[gates] 开发者故事注解解析失败：');
    for (final error in codegen.errors) {
      reporter.error('  - $error');
    }
    return reporter.fail('${codegen.errors.length} 处解析错误');
  }

  final registryFile = File(registryPath);
  if (!registryFile.existsSync()) {
    reporter.error(
      '[gates] 缺少 $kDevStoryRegistryRelPath，请运行：dart run tool/gen_dev_stories.dart',
    );
    return reporter.fail('注册表缺失');
  }

  final existing = registryFile.readAsStringSync().replaceAll('\r\n', '\n');
  if (normalizeGeneratedRegistryForComparison(existing) !=
      normalizeGeneratedRegistryForComparison(codegen.generatedSource)) {
    reporter.error(
      '[gates] $kDevStoryRegistryRelPath 与 $kDevStoriesDirRelPath 注解不一致，请运行：dart run tool/gen_dev_stories.dart',
    );
    return reporter.fail('注册表过期');
  }

  reporter.info(
    '[gates] 开发者画板自动注册表同步一致（共 ${codegen.stories.length} 个 @DevStory 节点）。',
  );
  return reporter.pass();
}

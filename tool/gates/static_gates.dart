import 'dart:convert';
import 'dart:io';

import 'baselines.dart';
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
  r'(?:BorderRadius|(?<![a-zA-Z0-9_])Radius)\.circular\(\s*\d',
);

final RegExp _rawMonospacePattern = RegExp(r'''['"]monospace['"]''');

final RegExp _dartIdentifierPattern = RegExp(r'\b[A-Za-z_][A-Za-z0-9_]*\b');

final RegExp _arbPlaceholderPattern = RegExp(
  r'\{([A-Za-z_][A-Za-z0-9_]*)(?:\s*,|\})',
);

final RegExp _directivePattern = RegExp(
  r'''^\s*(import|export)\s+['"]([^'"]+)['"]''',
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

/// 将 Dart 源码中的单行/文档注释 (`//`、`///`) 与块注释 (`/* ... */`，支持嵌套)
/// 替换为空格并保留换行符，避免注释内容触发静态正则误报，同时保持行号严格对齐。
String stripDartCommentsPreservingLines(String source) {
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
/// 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成 Dart 代码直接写裸数字
/// `BorderRadius.circular(<number>)` 或 `Radius.circular(<number>)`，统一使用
/// `AppRadius` 令牌。
bool runAppRadiusTokenGate(String title, DateTime scriptStart) {
  final reporter = GateReporter(title, scriptStart);

  final uiDir = Directory('lib/ui');
  if (!uiDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ui/ 目录，无法执行 AppRadius 令牌检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(uiDir);
  final violations = <String>[];
  var scannedFiles = 0;

  for (final file in dartFiles) {
    final normalizedPath = normalizeRelPath(file.path);
    if (normalizedPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(normalizedPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final strippedLines = const LineSplitter().convert(
      stripDartCommentsPreservingLines(rawSource),
    );
    for (var i = 0; i < strippedLines.length; i++) {
      if (_rawRadiusPattern.hasMatch(strippedLines[i])) {
        final displayLine = i < rawLines.length
            ? rawLines[i].trim()
            : strippedLines[i].trim();
        violations.add('$normalizedPath:${i + 1}: $displayLine');
      }
    }
  }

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
    final strippedLines = const LineSplitter().convert(
      stripDartCommentsPreservingLines(rawSource),
    );
    for (var i = 0; i < strippedLines.length; i++) {
      if (_rawMonospacePattern.hasMatch(strippedLines[i])) {
        final displayLine = i < rawLines.length
            ? rawLines[i].trim()
            : strippedLines[i].trim();
        violations.add('$normalizedPath:${i + 1}: $displayLine');
      }
    }
  }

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
      final stripped = stripDartCommentsPreservingLines(
        file.readAsStringSync(),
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
///    - 非 `tools/` 的 `lib/core/` 不得依赖 `lib/data/`；
///    - `lib/core/` 不得依赖 `lib/ui/` 或任何 `package:flutter/` / `dart:ui`（仅 `tools/` 的 `dart:ui` 走存量棘轮）；
///    - `lib/data/` 不得依赖 `lib/ui/`；
///    - `view_models/` 与 `controllers/` 不得依赖 `widgets/`；
///    - 非控制器 `lib/ui/` 不得直接依赖 `lib/data/services/` 或 `lib/data/repositories/`；
///    - 非控制器 `lib/ui/features/` 不得依赖 `dart:io`；
///    - `lib/ui/core/` 不得依赖 `lib/ui/features/`；
/// 4. 对称精确存量棘轮基线（新增或陈旧未收紧均阻断）：
///    - `core/harness/tools/` -> `data/`；
///    - `core/harness/tools/` -> `dart:ui`；
///    - `lib/data/` -> Flutter UI / `dart:ui`；
///    - 非控制器 `lib/ui/` -> `core/harness/`；
///    - `settings` <-> `studio` 跨特性依赖。
bool runLayerBoundaryGate(String title, DateTime scriptStart) {
  final reporter = GateReporter(title, scriptStart);

  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    reporter.error('[gates] 未找到 lib/ 目录，无法执行架构边界检查。');
    return reporter.fail();
  }

  final dartFiles = listDartFilesSorted(libDir);

  final nonGeneratedPaths = <String>[];
  final existingFiles = <String>{};
  for (final file in dartFiles) {
    final relPath = normalizeRelPath(file.path);
    existingFiles.add(relPath);
    if (!isGeneratedDartFile(relPath)) {
      nonGeneratedPaths.add(relPath);
    }
  }

  final graph = <String, Set<String>>{};
  final relativeExports = <String>[];
  final hardViolations = <String>[];

  final toolsToDataHits = <String, List<String>>{};
  final toolsToDartUiHits = <String, List<String>>{};
  final dataToUiHits = <String, List<String>>{};
  final uiToHarnessHits = <String, List<String>>{};
  final crossFeatureHits = <String, List<String>>{};

  for (final relPath in nonGeneratedPaths) {
    final rawSource = File(relPath).readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final strippedLines = const LineSplitter().convert(
      stripDartCommentsPreservingLines(rawSource),
    );
    final isUi = relPath.startsWith('lib/ui/');
    final isVm =
        relPath.contains('/view_models/') || relPath.contains('/controllers/');

    for (var i = 0; i < strippedLines.length; i++) {
      final match = _directivePattern.firstMatch(strippedLines[i]);
      if (match == null) continue;
      final kind = match.group(1)!;
      final uri = match.group(2)!;
      final displayLine = i < rawLines.length
          ? rawLines[i].trim()
          : strippedLines[i].trim();
      final loc = '$relPath:${i + 1}: $displayLine';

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
          if (relPath.startsWith('lib/core/harness/tools/')) {
            toolsToDataHits.putIfAbsent(relPath, () => <String>[]).add(loc);
          } else {
            hardViolations.add('[core->data] $loc');
          }
        }
        if (target != null && target.startsWith('lib/ui/')) {
          hardViolations.add('[core->ui] $loc');
        }
        if (uri.startsWith('package:flutter/') || uri == 'dart:ui') {
          if (relPath.startsWith('lib/core/harness/tools/') &&
              uri == 'dart:ui') {
            toolsToDartUiHits.putIfAbsent(relPath, () => <String>[]).add(loc);
          } else {
            hardViolations.add('[core->flutter] $loc');
          }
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
      }

      if (relPath.startsWith('lib/ui/core/') &&
          target != null &&
          target.startsWith('lib/ui/features/')) {
        hardViolations.add('[ui_core->ui_features] $loc');
      }

      if (target != null &&
          ((relPath.startsWith('lib/ui/features/studio/') &&
                  target.startsWith('lib/ui/features/settings/')) ||
              (relPath.startsWith('lib/ui/features/settings/') &&
                  target.startsWith('lib/ui/features/studio/')))) {
        crossFeatureHits.putIfAbsent(relPath, () => <String>[]).add(loc);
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

  checkRatchet('tools->data', toolsToDataHits, kHarnessToolsToDataBaseline);
  checkRatchet(
    'tools->dart_ui',
    toolsToDartUiHits,
    kHarnessToolsToDartUiBaseline,
  );
  checkRatchet('data->flutter_ui', dataToUiHits, kDataToFlutterUiBaseline);
  checkRatchet('ui->core_harness', uiToHarnessHits, kUiToCoreHarnessBaseline);
  checkRatchet(
    'settings<->studio',
    crossFeatureHits,
    kSettingsStudioCrossFeatureBaseline,
  );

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

    final content = stripDartCommentsPreservingLines(file.readAsStringSync());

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
  r'DiagnosticLogger\.setSink\s*\(',
);

final RegExp _rawColorLiteralPattern = RegExp(
  r'(?<![a-zA-Z0-9_])(?:ui\.)?Color\(\s*0[xX][0-9a-fA-F]+',
);

const Set<String> _rawColorAllowlist = {
  'lib/ui/core/widgets/app_color_picker_dialog.dart',
  'lib/data/services/annotation_overlay_renderer.dart',
  'lib/data/models/image_annotation.dart',
};

final RegExp _spacingCallPattern = RegExp(
  r'(?<![a-zA-Z0-9_])(?:EdgeInsets\.(?:all|symmetric|only|fromLTRB)|SizedBox)\s*\(',
);
final RegExp _exactAppSpacingLiteralPattern = RegExp(
  r'(?<![a-zA-Z0-9_.xX])(?:4|8|12|16|20|24)(?:\.0)?(?![a-zA-Z0-9_.])',
);
final RegExp _sizedBoxChildArgPattern = RegExp(r'\bchild\s*:');
final RegExp _sizedBoxWidthArgPattern = RegExp(r'\bwidth\s*:');
final RegExp _sizedBoxHeightArgPattern = RegExp(r'\bheight\s*:');
final RegExp _rawBoxShadowPattern = RegExp(r'(?<![a-zA-Z0-9_])BoxShadow\s*\(');

int _findBalancedParenEnd(String source, int openParenIdx) {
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

/// 将 Dart 源码中的注释与字符串内容替换为空格并保留换行符，便于对括号与字面量做精确扫描。
String _stripCommentsAndStringBodiesPreservingLines(String source) {
  final strippedComments = stripDartCommentsPreservingLines(source);
  final out = StringBuffer();
  final len = strippedComments.length;
  var i = 0;
  String? stringQuote;
  var tripleQuote = false;
  var rawString = false;

  while (i < len) {
    final ch = strippedComments[i];
    final next = i + 1 < len ? strippedComments[i + 1] : '';

    if (stringQuote != null) {
      if (!rawString && ch == '\\' && i + 1 < len) {
        out.write(' ');
        out.write(next == '\n' ? '\n' : ' ');
        i += 2;
        continue;
      }
      if (tripleQuote) {
        if (i + 2 < len &&
            strippedComments[i] == stringQuote &&
            strippedComments[i + 1] == stringQuote &&
            strippedComments[i + 2] == stringQuote) {
          out.write('   ');
          stringQuote = null;
          tripleQuote = false;
          rawString = false;
          i += 3;
          continue;
        }
      } else if (ch == stringQuote) {
        out.write(' ');
        stringQuote = null;
        rawString = false;
        i++;
        continue;
      }
      out.write(ch == '\n' ? '\n' : ' ');
      i++;
      continue;
    }

    if (ch == 'r' && (next == "'" || next == '"')) {
      final quote = next;
      if (i + 3 < len &&
          strippedComments[i + 2] == quote &&
          strippedComments[i + 3] == quote) {
        stringQuote = quote;
        tripleQuote = true;
        rawString = true;
        out.write('    ');
        i += 4;
        continue;
      }
      stringQuote = quote;
      tripleQuote = false;
      rawString = true;
      out.write('  ');
      i += 2;
      continue;
    }

    if (ch == "'" || ch == '"') {
      if (i + 2 < len &&
          strippedComments[i + 1] == ch &&
          strippedComments[i + 2] == ch) {
        stringQuote = ch;
        tripleQuote = true;
        rawString = false;
        out.write('   ');
        i += 3;
        continue;
      }
      stringQuote = ch;
      tripleQuote = false;
      rawString = false;
      out.write(' ');
      i++;
      continue;
    }

    out.write(ch);
    i++;
  }

  return out.toString();
}

/// 静态 `debugPrint` 门禁：
/// 禁止 `lib/` 下的非生成代码直接调用 `debugPrint(...)`（仅允许 `lib/main.dart`
/// 中 `DiagnosticLogger.setSink(...)` 回调体），统一经 `DiagnosticLogger.logInfo`
/// 或 `DiagnosticLogger.logError` 记录并执行敏感信息脱敏。
bool runDebugPrintGate(String title, DateTime scriptStart) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stderr.writeln('[gates] 未找到 lib/ 目录，无法执行 debugPrint 检查。');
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
    final relPath = file.path.replaceAll('\\', '/');
    if (isGeneratedDartFile(relPath)) continue;
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final strippedSource = stripDartCommentsPreservingLines(rawSource);
    final maskedSource = _stripCommentsAndStringBodiesPreservingLines(
      rawSource,
    );

    int? sinkStartOffset;
    int? sinkEndOffset;
    if (relPath == 'lib/main.dart') {
      final sinkMatch = _diagnosticSetSinkPattern.firstMatch(maskedSource);
      if (sinkMatch != null) {
        final endIdx = _findBalancedParenEnd(maskedSource, sinkMatch.end - 1);
        if (endIdx != -1) {
          sinkStartOffset = sinkMatch.start;
          sinkEndOffset = endIdx;
        }
      }
    }

    for (final match in _debugPrintPattern.allMatches(strippedSource)) {
      if (sinkStartOffset != null &&
          sinkEndOffset != null &&
          match.start >= sinkStartOffset &&
          match.end <= sinkEndOffset) {
        continue;
      }
      final lineIdx = '\n'
          .allMatches(strippedSource.substring(0, match.start))
          .length;
      final displayLine = lineIdx < rawLines.length
          ? rawLines[lineIdx].trim()
          : '';
      violations.add('$relPath:${lineIdx + 1}: $displayLine');
    }
  }

  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
  if (violations.isNotEmpty) {
    stderr.writeln(
      '[gates] 检测到 ${violations.length} 处绕过 DiagnosticLogger 的 debugPrint 调用（请改用 DiagnosticLogger.logInfo / logError）：',
    );
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    stdout.writeln('❌ FAIL · $title · ${seconds}s · ${violations.length} 处违规');
    return false;
  }

  stdout.writeln('[gates] 已扫描 $scannedFiles 个非生成文件，0 处未受控 debugPrint 调用。');
  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(scriptStart).inSeconds}s',
  );
  return true;
}

/// 静态裸色值门禁：
/// 禁止 `lib/` 下（`lib/ui/core/theme/` 与色板/批注墨水白名单之外）的非生成代码直接写
/// `Color(0x...)` 或 `ui.Color(0x...)`，统一使用主题色扩展或 `AppChromeColors` 令牌。
bool runRawColorLiteralGate(String title, DateTime scriptStart) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stderr.writeln('[gates] 未找到 lib/ 目录，无法执行裸色值检查。');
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
    final relPath = file.path.replaceAll('\\', '/');
    if (relPath.startsWith('lib/ui/core/theme/') ||
        _rawColorAllowlist.contains(relPath) ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final strippedLines = const LineSplitter().convert(
      stripDartCommentsPreservingLines(rawSource),
    );
    for (var i = 0; i < strippedLines.length; i++) {
      if (_rawColorLiteralPattern.hasMatch(strippedLines[i])) {
        final displayLine = i < rawLines.length
            ? rawLines[i].trim()
            : strippedLines[i].trim();
        violations.add('$relPath:${i + 1}: $displayLine');
      }
    }
  }

  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);
  if (violations.isNotEmpty) {
    stderr.writeln(
      '[gates] 检测到 ${violations.length} 处裸 Color(0x...) 字面量（请改用 context.colors / AppChromeColors / Colors.*）：',
    );
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    stdout.writeln('❌ FAIL · $title · ${seconds}s · ${violations.length} 处违规');
    return false;
  }

  stdout.writeln('[gates] 已扫描 $scannedFiles 个非主题/非白名单源码文件，0 处裸 Color 字面量违规。');
  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(scriptStart).inSeconds}s',
  );
  return true;
}

/// 静态间距与阴影 Token 门禁：
/// 1. 禁止 `lib/ui/` 下（`lib/ui/core/theme/` 之外）的非生成代码在 `EdgeInsets` 与
///    单轴无 child 占位 `SizedBox` 中直接写精确落标 `AppSpacing` 裸数字 (4/8/12/16/20/24)；
/// 2. 对 `lib/ui/` 下的内联 `BoxShadow(...)` 执行对称精确棘轮基线检查 (`kRawBoxShadowBaseline`)。
bool runAppSpacingAndShadowTokenGate(String title, DateTime scriptStart) {
  final elapsed = Stopwatch()..start();
  stdout.writeln('');
  stdout.writeln('━━━ $title ━━━');

  final uiDir = Directory('lib/ui');
  if (!uiDir.existsSync()) {
    stderr.writeln('[gates] 未找到 lib/ui/ 目录，无法执行 AppSpacing / AppShadows 令牌检查。');
    stdout.writeln('❌ FAIL · $title');
    return false;
  }

  final dartFiles =
      uiDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final spacingViolations = <String>[];
  final shadowViolations = <String>[];
  final actualShadowCounts = <String, int>{};
  var scannedFiles = 0;
  var totalBaselineShadows = 0;

  for (final file in dartFiles) {
    final relPath = file.path.replaceAll('\\', '/');
    if (relPath.startsWith('lib/ui/core/theme/') ||
        isGeneratedDartFile(relPath)) {
      continue;
    }
    scannedFiles++;

    final rawSource = file.readAsStringSync();
    final rawLines = const LineSplitter().convert(rawSource);
    final maskedSource = _stripCommentsAndStringBodiesPreservingLines(
      rawSource,
    );

    for (final callMatch in _spacingCallPattern.allMatches(maskedSource)) {
      final openIdx = callMatch.end - 1;
      final closeEnd = _findBalancedParenEnd(maskedSource, openIdx);
      if (closeEnd == -1) continue;
      final innerStart = openIdx + 1;
      final innerEnd = closeEnd - 1;
      final inner = maskedSource.substring(innerStart, innerEnd);
      final isSizedBox = callMatch.group(0)!.startsWith('SizedBox');
      if (isSizedBox) {
        if (_sizedBoxChildArgPattern.hasMatch(inner)) continue;
        final hasW = _sizedBoxWidthArgPattern.hasMatch(inner);
        final hasH = _sizedBoxHeightArgPattern.hasMatch(inner);
        if (hasW == hasH) continue;
      }

      for (final numMatch in _exactAppSpacingLiteralPattern.allMatches(inner)) {
        final prefix = inner.substring(0, numMatch.start).trimRight();
        if (prefix.endsWith('-')) continue;
        final absOffset = innerStart + numMatch.start;
        final lineIdx = '\n'
            .allMatches(maskedSource.substring(0, absOffset))
            .length;
        final displayLine = lineIdx < rawLines.length
            ? rawLines[lineIdx].trim()
            : '';
        spacingViolations.add('$relPath:${lineIdx + 1}: $displayLine');
      }
    }

    final shadowMatches = _rawBoxShadowPattern
        .allMatches(maskedSource)
        .toList();
    if (shadowMatches.isNotEmpty) {
      actualShadowCounts[relPath] = shadowMatches.length;
      totalBaselineShadows += shadowMatches.length;
      final allowed = kRawBoxShadowBaseline[relPath] ?? 0;
      if (shadowMatches.length > allowed) {
        final lineNumbers = [
          for (final m in shadowMatches)
            '\n'.allMatches(maskedSource.substring(0, m.start)).length + 1,
        ];
        shadowViolations.add(
          '$relPath (found ${shadowMatches.length}, baseline allows $allowed) at line(s): ${lineNumbers.join(', ')}',
        );
      }
    }
  }

  final staleShadowBaselines = <String>[];
  for (final entry in kRawBoxShadowBaseline.entries) {
    final actual = actualShadowCounts[entry.key] ?? 0;
    if (actual < entry.value) {
      staleShadowBaselines.add(
        '${entry.key} (found $actual, baseline allows ${entry.value} — tighten or remove stale baseline entry)',
      );
    }
  }

  final totalViolations =
      spacingViolations.length +
      shadowViolations.length +
      staleShadowBaselines.length;
  final seconds = (elapsed.elapsedMilliseconds / 1000).toStringAsFixed(1);

  if (totalViolations > 0) {
    if (spacingViolations.isNotEmpty) {
      stderr.writeln(
        '[gates] 检测到 ${spacingViolations.length} 处精确落标 AppSpacing 裸数字（请改用 AppSpacing.xs..xxl）：',
      );
      for (final v in spacingViolations) {
        stderr.writeln('  - $v');
      }
    }
    if (shadowViolations.isNotEmpty) {
      stderr.writeln(
        '[gates] 检测到 ${shadowViolations.length} 处超出基线的内联 BoxShadow（请优先使用 AppShadows / context.shadow*）：',
      );
      for (final v in shadowViolations) {
        stderr.writeln('  - $v');
      }
    }
    if (staleShadowBaselines.isNotEmpty) {
      stderr.writeln(
        '[gates] 检测到 ${staleShadowBaselines.length} 处陈旧的 BoxShadow 基线条目（棘轮要求同步收紧或删除）：',
      );
      for (final v in staleShadowBaselines) {
        stderr.writeln('  - $v');
      }
    }
    stdout.writeln('❌ FAIL · $title · ${seconds}s · $totalViolations 处违规');
    return false;
  }

  stdout.writeln(
    '[gates] 已扫描 $scannedFiles 个非主题 UI 文件：0 处精确 AppSpacing 裸数字，共 $totalBaselineShadows 处基线内自定义 BoxShadow，0 处陈旧基线。',
  );
  stdout.writeln(
    '✅ PASS · $title · ${seconds}s · 总耗时 ${DateTime.now().difference(scriptStart).inSeconds}s',
  );
  return true;
}

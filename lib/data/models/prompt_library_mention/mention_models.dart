part of '../prompt_library_mention.dart';

/// 系列 `@` 引用协议前缀 (`@[系列:名称]`)
const String kSeriesMentionPrefix = '系列:';

/// 分类筛选哨兵：仅查看系列
const String kMentionFilterSeries = '__series__';

/// 匹配显式 `@[标题]` 词库条目提及的正则表达式
final RegExp bracketMentionRegex = RegExp(r'@\[([^\[\]\r\n]+)\]');

final RegExp _bareMentionRegex = RegExp(
  r'(?<![A-Za-z0-9_.])@([^\s@,\[\]，。！？；：]+)',
);

/// 正在输入中的 `@` 词库提及片段
class ActiveCharacterMention {
  final int atIndex;
  final int cursorOffset;
  final String query;

  const ActiveCharacterMention({
    required this.atIndex,
    required this.cursorOffset,
    required this.query,
  });
}

/// 词库系列分组快照（将同系列的多个形态/词条收纳为一组，支持跨分类）
class PromptLibrarySeriesGroup {
  final String name;
  final List<PromptComboEntry> entries;

  const PromptLibrarySeriesGroup({required this.name, required this.entries});

  int get count => entries.length;

  bool get isFavorite => entries.any((e) => e.isFavorite);

  /// 封面预览图（优先取带有效预览图的首个条目）
  String? get coverImagePath {
    for (final e in entries) {
      final path = e.previewImagePath?.trim();
      if (path != null && path.isNotEmpty) return path;
    }
    return null;
  }

  /// 拼贴预览图列表（最多 4 张，用于系列堆叠卡片）
  List<String> get previewImagePaths {
    final paths = <String>[];
    final seen = <String>{};
    for (final e in entries) {
      final path = e.previewImagePath?.trim();
      if (path != null && path.isNotEmpty && seen.add(path)) {
        paths.add(path);
        if (paths.length >= 4) break;
      }
    }
    return paths;
  }

  /// 系列包含的去重分类列表
  List<String> get categories {
    final out = <String>[];
    final seen = <String>{};
    for (final e in entries) {
      final cat = e.category.trim();
      if (cat.isNotEmpty && seen.add(cat)) out.add(cat);
    }
    return out;
  }

  /// 是否包含任意参考引导（精准参考或 Vibe）
  bool get hasReferenceGuides => entries.any((e) => e.hasReferenceGuides);
}

/// `@` 补全面板候选条目（支持单个词条或整个系列）
class MentionSuggestionItem {
  final PromptLibrarySeriesGroup? series;
  final PromptComboEntry? entry;

  const MentionSuggestionItem.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  const MentionSuggestionItem.entry(PromptComboEntry this.entry)
    : series = null;

  bool get isSeries => series != null;

  String get displayTitle => isSeries ? series!.name : entry!.title;

  /// 写入 `ChatMentionTextController` 占位符及 `@[...]` 协议中的令牌
  String get mentionToken =>
      isSeries ? formatSeriesMentionToken(series!.name) : entry!.title;

  String get key =>
      isSeries ? 'series:${series!.name.toLowerCase()}' : 'entry:${entry!.id}';
}

/// 文本中自动隐式关联到的词库项（供输入框实时透明展示与单条排除）
class ImplicitLibraryMatch {
  final PromptComboEntry? entry;
  final PromptLibrarySeriesGroup? series;

  const ImplicitLibraryMatch.entry(PromptComboEntry this.entry) : series = null;

  const ImplicitLibraryMatch.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  bool get isSeries => series != null;

  String get key =>
      isSeries ? 'series:${series!.name.toLowerCase()}' : 'entry:${entry!.id}';

  String get displayTitle => isSeries ? series!.name : entry!.title;
}

/// 构造系列提及令牌主体 (`系列:名称`)
String formatSeriesMentionToken(String seriesName) {
  final safe = seriesName.trim().replaceAll('[', '(').replaceAll(']', ')');
  return '$kSeriesMentionPrefix$safe';
}

/// 将系列名格式化为标准提及标记 `@[系列:名称]`
String formatSeriesMention(String seriesName) =>
    formatCharacterMention(formatSeriesMentionToken(seriesName));

/// 从提及令牌中提取系列名（识别 `系列:` 或 `series:` 前缀，非系列令牌返回 null）
String? extractSeriesNameFromMentionToken(String token) {
  final trimmed = token.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith(kSeriesMentionPrefix)) {
    final name = trimmed.substring(kSeriesMentionPrefix.length).trim();
    return name.isNotEmpty ? name : null;
  }
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('series:')) {
    final name = trimmed.substring('series:'.length).trim();
    return name.isNotEmpty ? name : null;
  }
  if (trimmed.startsWith('系列：')) {
    final name = trimmed.substring('系列：'.length).trim();
    return name.isNotEmpty ? name : null;
  }
  return null;
}

/// 将角色标题格式化为标准提及标记 `@[标题]`（规避中括号冲突）
String formatCharacterMention(String title) {
  final safe = title.trim().replaceAll('[', '(').replaceAll(']', ')');
  return '@[$safe]';
}

String _normalizedMentionKey(String title) =>
    title.trim().replaceAll('[', '(').replaceAll(']', ')').toLowerCase();

/// 从光标位置提取正在输入中的 `@查询`（无命中或光标前在邮箱/空格后则返回 null）
ActiveCharacterMention? extractActiveCharacterMention(String text, int cursor) {
  if (cursor < 1 || cursor > text.length) return null;

  var atIndex = -1;
  for (var i = cursor - 1; i >= 0; i--) {
    final ch = text[i];
    if (ch == '@') {
      atIndex = i;
      break;
    }
    if (ch == ' ' ||
        ch == '\n' ||
        ch == '\t' ||
        ch == '\r' ||
        ch == '[' ||
        ch == ']' ||
        (ch.codeUnitAt(0) >= 0xE000 && ch.codeUnitAt(0) <= 0xF8FF)) {
      return null;
    }
  }

  if (atIndex == -1) return null;
  if (atIndex > 0) {
    final prev = text[atIndex - 1];
    if (RegExp(r'[A-Za-z0-9_.]').hasMatch(prev)) {
      return null;
    }
  }

  return ActiveCharacterMention(
    atIndex: atIndex,
    cursorOffset: cursor,
    query: text.substring(atIndex + 1, cursor),
  );
}

/// 解析指定条目的关联条目（默认仅解析单向显式出链 linkedEntryIds，避免角色被大量服装反链撑爆；
/// 如确需包含其他条目指向本条目的反链，可传 [includeIncoming] 为 true）
List<PromptComboEntry> resolveLinkedLibraryEntries(
  PromptComboEntry target,
  List<PromptComboEntry> allEntries, {
  bool includeIncoming = false,
}) {
  if (allEntries.isEmpty) return const [];
  final byId = <String, PromptComboEntry>{
    for (final e in allEntries)
      if (e.id.isNotEmpty) e.id: e,
  };
  final result = <PromptComboEntry>[];
  final seen = <String>{target.id};

  for (final id in target.linkedEntryIds) {
    final found = byId[id];
    if (found != null && seen.add(found.id)) {
      result.add(found);
    }
  }
  if (includeIncoming) {
    for (final other in allEntries) {
      if (other.id == target.id) continue;
      if (other.linkedEntryIds.contains(target.id) && seen.add(other.id)) {
        result.add(other);
      }
    }
  }
  return result;
}

/// 提取消息中已显式 `@[标题]` 引用的词库条目列表（全部分类，按出现顺序去重）
List<PromptComboEntry> extractLinkedCharacters(
  String text,
  List<PromptComboEntry> entries,
) {
  if (text.isEmpty || entries.isEmpty) return const [];

  final result = <PromptComboEntry>[];
  final seenIds = <String>{};
  for (final match in bracketMentionRegex.allMatches(text)) {
    final token = match.group(1);
    if (token == null) continue;
    final matched = findCharacterByMentionToken(token, entries);
    if (matched != null && seenIds.add(matched.id)) {
      result.add(matched);
    }
  }
  return result;
}

/// 从输入文本中移除指定角色的 `@[标题]` 引用并清理多余空白
String removeCharacterMention(String text, PromptComboEntry entry) {
  final targetKey = _normalizedMentionKey(entry.title);
  var updated = text.replaceAllMapped(bracketMentionRegex, (match) {
    final token = match.group(1) ?? '';
    return _normalizedMentionKey(token) == targetKey ? '' : match.group(0)!;
  });
  updated = updated
      .replaceAll(RegExp(r' {2,}'), ' ')
      .replaceAll(RegExp(r'^ +| +$', multiLine: true), '')
      .trim();
  return updated;
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';

/// 根据词库分类返回对应语义图标（与画廊、编辑器保持一致）
IconData libraryCategoryIcon(String? category, {bool isSeries = false}) {
  if (isSeries) return Icons.layers_outlined;
  return switch ((category ?? '').trim().toLowerCase()) {
    '角色' || 'character' => Icons.person_outline_rounded,
    '风格' || '画风' || 'style' => Icons.palette_outlined,
    '服装' || 'attire' || 'clothing' => Icons.checkroom_outlined,
    '构图' || 'composition' => Icons.crop_free_outlined,
    '环境' || 'environment' || 'background' => Icons.landscape_outlined,
    '特效' || 'effect' || 'effects' => Icons.blur_on_rounded,
    _ => Icons.bookmark_outline_rounded,
  };
}

/// 行内词库关联小卡片（输入框与已发送用户消息气泡共用；支持单条目与整个系列）
class CharacterMentionChip extends StatelessWidget {
  final String title;
  final String? category;
  final String? previewImagePath;
  final bool isSeries;
  final int? seriesCount;
  final bool hasVariants;
  final String? tooltip;
  final String? removeTooltip;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const CharacterMentionChip({
    super.key,
    required this.title,
    this.category,
    this.previewImagePath,
    this.isSeries = false,
    this.seriesCount,
    this.hasVariants = false,
    this.tooltip,
    this.removeTooltip,
    this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasRemove = onRemove != null;
    final isChar =
        !isSeries &&
        category != null &&
        PromptComboEntry.isCharacterCategory(category!);
    final fgColor = isChar ? colors.error : colors.primary;
    final bgColor = isChar ? colors.errorSurface : colors.primaryTint;
    final rawPath = previewImagePath?.trim();
    final hasValidPreview =
        rawPath != null &&
        rawPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(rawPath);

    Widget leading;
    if (hasValidPreview) {
      leading = ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xsHalf),
        child: SizedBox(
          width: 15,
          height: 15,
          child: Image(
            image: localFileImageProvider(
              rawPath,
              cacheWidth: 40,
              cacheHeight: 40,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => Icon(
              libraryCategoryIcon(category, isSeries: isSeries),
              size: 12,
              color: fgColor,
            ),
          ),
        ),
      );
    } else {
      leading = Icon(
        libraryCategoryIcon(category, isSeries: isSeries),
        size: 12,
        color: fgColor,
      );
    }

    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        leading,
        const SizedBox(width: AppSpacing.xs),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 168),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            strutStyle: const StrutStyle(
              fontSize: 12,
              height: 1.05,
              forceStrutHeight: true,
              leadingDistribution: TextLeadingDistribution.even,
            ),
            style: TextStyle(
              fontSize: 12,
              height: 1.05,
              fontWeight: FontWeight.w500,
              color: fgColor,
            ),
          ),
        ),
        if (isSeries && seriesCount != null && seriesCount! > 0) ...[
          const SizedBox(width: AppSpacing.xsSm / 2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs / 4,
            ),
            decoration: BoxDecoration(
              color: fgColor.withValues(alpha: AppOpacity.selectedHoverTint),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Text(
              '×$seriesCount',
              style: TextStyle(
                fontSize: 9.5,
                height: 1.05,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
            ),
          ),
        ] else if (hasVariants && onTap != null) ...[
          const SizedBox(width: AppSpacing.xxs),
          Icon(
            Icons.unfold_more_rounded,
            size: 11,
            color: fgColor.withValues(alpha: AppOpacity.mutedHoverStrong),
          ),
        ],
        if (hasRemove) ...[
          const SizedBox(width: AppSpacing.xxs),
          AppTactilePressable(
            tier: AppTactileTier.micro,
            onTap: onRemove,
            semanticLabel: removeTooltip,
            semanticButton: true,
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: removeTooltip ?? '',
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xxs / 4),
                child: Icon(
                  Icons.close_rounded,
                  size: 12,
                  color: fgColor.withValues(alpha: AppOpacity.mutedHoverStrong),
                ),
              ),
            ),
          ),
        ],
      ],
    );

    Widget chip = Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      padding: hasRemove
          ? const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xxs,
              AppSpacing.xsSm / 2,
              AppSpacing.xxs,
            )
          : const EdgeInsets.symmetric(
              horizontal: AppSpacing.xsSm,
              vertical: AppSpacing.xxs,
            ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppRadius.sm + 1),
        border: isSeries
            ? Border.all(
                color: fgColor.withValues(alpha: AppOpacity.borderSubtle),
                width: 0.8,
              )
            : null,
      ),
      child: content,
    );

    if (onTap != null) {
      chip = AppTactilePressable(
        tier: AppTactileTier.micro,
        onTap: onTap,
        semanticLabel: title,
        semanticButton: true,
        child: chip,
      );
    }

    final tip = tooltip?.trim();
    if (tip != null && tip.isNotEmpty) {
      chip = AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: tip,
        child: chip,
      );
    }
    return chip;
  }
}

/// 构造单个词条或系列在悬停提示中的简洁摘要
String buildLibraryMentionTooltip(
  BuildContext context, {
  PromptComboEntry? entry,
  PromptLibrarySeriesGroup? series,
}) {
  final l10n = context.maybeL10n;
  if (series != null) {
    final names = series.entries.take(6).map((e) => '• ${e.title}').join('\n');
    final more = series.count > 6 ? '\n… (+${series.count - 6})' : '';
    final label = l10n?.librarySeriesLabel ?? '系列';
    return '$label：${series.name} (${series.count})\n$names$more';
  }
  if (entry == null) return '';
  final catText = l10n != null
      ? comboCategoryLabelOf(l10n, entry.category)
      : entry.category;
  final header = entry.hasSeries
      ? '${entry.title} · $catText · ${entry.series.trim()}'
      : '${entry.title} · $catText';
  final summary = entry.displayPromptSummary.trim();
  if (summary.isEmpty) return header;
  final clipped = summary.length > 180
      ? '${summary.substring(0, 180)}…'
      : summary;
  return '$header\n$clipped';
}

/// 支持行内原子 `@[标题]` 与 `@[系列:名称]` 卡片的对话输入控制器。
///
/// 内部使用 Unicode 私有区单码位 (`0xE000..0xF8FF`) 映射每个插入实例，
/// 使 `WidgetSpan` 与 `TextEditingValue.text` 保持严格 1:1 长度同构：
/// - Backspace / 方向键天然按整张卡片原子移动与删除；
/// - 唯一码位映射在 Undo / Redo 时依然可无损找回对应词条/系列；
/// - 对外序列化/反序列化完全兼容既有 `@[标题]` 与 `@[系列:名称]` 纯文本协议。
class ChatMentionTextController extends TextEditingController {
  static const int _puaStart = 0xE000;
  static const int _puaEnd = 0xF8FF;

  final List<PromptComboEntry> Function() entriesProvider;

  /// 可选预构建词库提及索引提供者（存在时所有查找走 O(1) 索引，避免每次 buildTextSpan 线性扫描）
  final PromptLibraryMentionIndex Function()? mentionIndexProvider;

  /// 点击行内卡片移除按钮后的可选回调（用于保持焦点等）
  final VoidCallback? onChipRemoved;

  /// 点击行内卡片主体时的可选回调（用于弹出同系列形态切换或详情浮层）
  final void Function(
    int tokenIndex,
    String rawToken,
    BuildContext chipContext,
  )?
  onChipTap;

  final Map<int, String> _tokenTitles = {};
  int _nextCodeUnit = _puaStart;
  int _tokenVersion = 0;

  // TextSpan 全量缓存：光标移动/选区变化时 O(1) 返回，避免重复扫描与重建 WidgetSpan
  TextSpan? _cachedTextSpan;
  String? _cachedSpanText;
  int _cachedSpanTokenVersion = -1;
  PromptLibraryMentionIndex? _cachedSpanMentionIndex;
  List<PromptComboEntry>? _cachedSpanEntries;
  TextStyle? _cachedSpanStyle;
  TextRange _cachedSpanComposing = TextRange.empty;
  String? _cachedSpanLocaleName;
  int? _cachedSpanPrimaryArgb;

  // 提及卡片元数据缓存：在现有卡片旁输入普通文本时复用已解析的词库字段与本地化提示
  final Map<String, _ResolvedMentionMetadata> _metadataCache = {};
  PromptLibraryMentionIndex? _metadataCacheMentionIndex;
  List<PromptComboEntry>? _metadataCacheEntries;
  String? _metadataCacheLocaleName;

  ChatMentionTextController({
    required this.entriesProvider,
    this.mentionIndexProvider,
    this.onChipRemoved,
    this.onChipTap,
    String? initialSerializedText,
  }) {
    if (initialSerializedText != null && initialSerializedText.isNotEmpty) {
      final encoded = encodeSerializedText(initialSerializedText);
      value = TextEditingValue(
        text: encoded,
        selection: TextSelection.collapsed(offset: encoded.length),
      );
    }
  }

  /// 选区范围内是否包含任意行内卡片占位符
  bool containsMentionInRange(int start, int end) {
    final raw = text;
    final clampedStart = start.clamp(0, raw.length);
    final clampedEnd = end.clamp(clampedStart, raw.length);
    for (var i = clampedStart; i < clampedEnd; i++) {
      if (_tokenTitles.containsKey(raw.codeUnitAt(i))) return true;
    }
    return false;
  }

  /// 返回当前输入文本中已插入的所有提及令牌集合（小写归一化，供选择器显示勾选态）
  Set<String> referencedNormalizedTokens() {
    final raw = text;
    if (raw.isEmpty || _tokenTitles.isEmpty) return const {};
    final out = <String>{};
    for (var i = 0; i < raw.length; i++) {
      final token = _tokenTitles[raw.codeUnitAt(i)];
      if (token != null) {
        out.add(token.trim().toLowerCase());
      }
    }
    return out;
  }

  /// 分配一个单字符 PUA 占位符并绑定提及令牌（词条标题或 `系列:名称`）
  String _allocateToken(String title) {
    final safeTitle = title.trim().replaceAll('[', '(').replaceAll(']', ')');
    if (_nextCodeUnit > _puaEnd) {
      final activeUnits = <int>{};
      final raw = text;
      for (var i = 0; i < raw.length; i++) {
        final unit = raw.codeUnitAt(i);
        if (_tokenTitles.containsKey(unit)) {
          activeUnits.add(unit);
        }
      }
      _tokenTitles.removeWhere((unit, _) => !activeUnits.contains(unit));
      var candidate = _puaStart;
      while (candidate <= _puaEnd && _tokenTitles.containsKey(candidate)) {
        candidate++;
      }
      if (candidate > _puaEnd) {
        return formatCharacterMention(safeTitle);
      }
      _tokenTitles[candidate] = safeTitle;
      _tokenVersion++;
      return String.fromCharCode(candidate);
    }
    final unit = _nextCodeUnit++;
    _tokenTitles[unit] = safeTitle;
    _tokenVersion++;
    return String.fromCharCode(unit);
  }

  /// 解析一个 `@[...]` 括号内的令牌是否命中已知系列或词库条目，返回规范令牌
  String? _resolveCanonicalToken(
    String rawToken,
    List<PromptComboEntry> entries, {
    PromptLibraryMentionIndex? mentionIndex,
  }) {
    final seriesGroup = findSeriesGroupByMentionToken(
      rawToken,
      entries,
      index: mentionIndex,
    );
    if (seriesGroup != null) {
      return formatSeriesMentionToken(seriesGroup.name);
    }
    final matched = findCharacterByMentionToken(
      rawToken,
      entries,
      index: mentionIndex,
    );
    if (matched != null) {
      return matched.title;
    }
    return null;
  }

  /// 将文本中的已知词库条目 `@[标题]` 与系列 `@[系列:名称]` 编码为单字符内联占位符
  String encodeSerializedText(String serialized) {
    if (serialized.isEmpty || !serialized.contains('@[')) return serialized;
    final mentionIndex = mentionIndexProvider?.call();
    final entries = mentionIndex?.entries ?? entriesProvider();
    if (entries.isEmpty) return serialized;
    return serialized.replaceAllMapped(bracketMentionRegex, (match) {
      final rawToken = match.group(1);
      if (rawToken == null) return match.group(0)!;
      final canonical = _resolveCanonicalToken(
        rawToken,
        entries,
        mentionIndex: mentionIndex,
      );
      if (canonical == null) return match.group(0)!;
      return _allocateToken(canonical);
    });
  }

  /// 将包含占位符的编辑文本无损还原为标准 `@[标题]` / `@[系列:名称]` 协议文本
  String toSerializedText([String? source]) {
    final raw = source ?? text;
    if (_tokenTitles.isEmpty || raw.isEmpty) return raw;
    final buffer = StringBuffer();
    var segmentStart = 0;
    for (var i = 0; i < raw.length; i++) {
      final title = _tokenTitles[raw.codeUnitAt(i)];
      if (title == null) continue;
      if (i > segmentStart) {
        buffer.write(raw.substring(segmentStart, i));
      }
      buffer.write(formatCharacterMention(title));
      segmentStart = i + 1;
    }
    if (segmentStart == 0) return raw;
    if (segmentStart < raw.length) {
      buffer.write(raw.substring(segmentStart));
    }
    return buffer.toString();
  }

  /// 序列化指定字符区间（供复制/剪切写回剪贴板使用）
  String serializeRange(int start, int end) {
    final raw = text;
    final clampedStart = start.clamp(0, raw.length);
    final clampedEnd = end.clamp(clampedStart, raw.length);
    return toSerializedText(raw.substring(clampedStart, clampedEnd));
  }

  /// 以 `@[标题]` 序列化文本整体重置输入框内容
  void setSerializedText(String serialized, {bool collapseAtEnd = true}) {
    final encoded = encodeSerializedText(serialized);
    final nextOffset = collapseAtEnd
        ? encoded.length
        : selection.extentOffset.clamp(0, encoded.length);
    value = TextEditingValue(
      text: encoded,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  }

  void _clearCaches() {
    _cachedTextSpan = null;
    _cachedSpanText = null;
    _cachedSpanTokenVersion = -1;
    _cachedSpanMentionIndex = null;
    _cachedSpanEntries = null;
    _cachedSpanStyle = null;
    _cachedSpanComposing = TextRange.empty;
    _cachedSpanLocaleName = null;
    _cachedSpanPrimaryArgb = null;
    _metadataCache.clear();
    _metadataCacheMentionIndex = null;
    _metadataCacheEntries = null;
    _metadataCacheLocaleName = null;
  }

  /// 清空输入框并重置占位符映射表（发送完成后调用）
  void clearAll() {
    _tokenTitles.clear();
    _nextCodeUnit = _puaStart;
    _tokenVersion++;
    _clearCaches();
    clear();
  }

  @override
  void dispose() {
    _clearCaches();
    _tokenTitles.clear();
    super.dispose();
  }

  /// 在指定区间插入一个行内关联卡片，并在末尾可选追加空格
  void insertMention(
    String title, {
    required int replaceStart,
    required int replaceEnd,
    bool appendTrailingSpace = true,
  }) {
    final raw = text;
    final start = replaceStart.clamp(0, raw.length);
    final end = replaceEnd.clamp(start, raw.length);
    final token = _allocateToken(title);
    final inserted = appendTrailingSpace ? '$token ' : token;
    final nextText = raw.replaceRange(start, end, inserted);
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
  }

  /// 原地替换位于 [index] 的行内关联卡片（用于同系列形态一键切换）
  void replaceTokenAt(int index, String newTitle) {
    final raw = text;
    if (index < 0 || index >= raw.length) return;
    if (!_tokenTitles.containsKey(raw.codeUnitAt(index))) return;
    final newToken = _allocateToken(newTitle);
    final nextText = raw.replaceRange(index, index + 1, newToken);
    final prevSel = selection;
    value = TextEditingValue(
      text: nextText,
      selection: prevSel.isValid
          ? TextSelection(
              baseOffset: prevSel.baseOffset.clamp(0, nextText.length),
              extentOffset: prevSel.extentOffset.clamp(0, nextText.length),
            )
          : TextSelection.collapsed(offset: nextText.length),
    );
  }

  /// 在光标处或文本末尾追加一个关联卡片（避免与前文粘连）
  void appendMentionAtCursor(String title) {
    final raw = text;
    final sel = selection;
    final start = sel.isValid ? sel.start.clamp(0, raw.length) : raw.length;
    final end = sel.isValid ? sel.end.clamp(start, raw.length) : raw.length;
    final needsLeadingSpace =
        start > 0 && !RegExp(r'\s').hasMatch(raw[start - 1]);
    final token = _allocateToken(title);
    final inserted = needsLeadingSpace ? ' $token ' : '$token ';
    final nextText = raw.replaceRange(start, end, inserted);
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
  }

  /// 按令牌名称移除首个匹配的行内关联卡片（供选择器二次点击取消关联）
  bool removeMentionByToken(String targetToken) {
    final raw = text;
    final key = targetToken.trim().toLowerCase();
    for (var i = 0; i < raw.length; i++) {
      final token = _tokenTitles[raw.codeUnitAt(i)];
      if (token != null && token.trim().toLowerCase() == key) {
        removeTokenAt(i);
        return true;
      }
    }
    return false;
  }

  /// 删除位于 [index] 的行内关联卡片，并顺手清理紧随其后的冗余空格
  void removeTokenAt(int index) {
    final raw = text;
    if (index < 0 || index >= raw.length) return;
    if (!_tokenTitles.containsKey(raw.codeUnitAt(index))) return;

    var removeEnd = index + 1;
    if (removeEnd < raw.length &&
        raw[removeEnd] == ' ' &&
        (index == 0 || raw[index - 1] == ' ' || raw[index - 1] == '\n')) {
      removeEnd++;
    }
    final nextText = raw.replaceRange(index, removeEnd, '');
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(
        offset: index.clamp(0, nextText.length),
      ),
    );
    onChipRemoved?.call();
  }

  /// 词库异步加载完成或更新后，将正文中已存在的裸 `@[标题]` / `@[系列:名称]` 升级为行内卡片
  void upgradeRawMentions() {
    final raw = text;
    if (raw.isEmpty || !raw.contains('@[')) return;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    final mentionIndex = mentionIndexProvider?.call();
    final entries = mentionIndex?.entries ?? entriesProvider();
    if (entries.isEmpty) return;

    final matches = bracketMentionRegex.allMatches(raw).toList(growable: false);
    if (matches.isEmpty) return;

    final buffer = StringBuffer();
    var lastEnd = 0;
    var changed = false;
    final baseOffset = selection.isValid ? selection.baseOffset : raw.length;
    final extentOffset = selection.isValid
        ? selection.extentOffset
        : raw.length;
    var deltaBeforeBase = 0;
    var deltaBeforeExtent = 0;

    for (final match in matches) {
      final tokenText = match.group(1);
      final canonical = tokenText == null
          ? null
          : _resolveCanonicalToken(
              tokenText,
              entries,
              mentionIndex: mentionIndex,
            );
      if (canonical == null) continue;

      if (match.start > lastEnd) {
        buffer.write(raw.substring(lastEnd, match.start));
      }
      final placeholder = _allocateToken(canonical);
      buffer.write(placeholder);
      lastEnd = match.end;
      changed = true;

      final diff = placeholder.length - (match.end - match.start);
      if (baseOffset >= match.end) {
        deltaBeforeBase += diff;
      } else if (baseOffset > match.start) {
        deltaBeforeBase += placeholder.length - (baseOffset - match.start);
      }
      if (extentOffset >= match.end) {
        deltaBeforeExtent += diff;
      } else if (extentOffset > match.start) {
        deltaBeforeExtent += placeholder.length - (extentOffset - match.start);
      }
    }

    if (!changed) return;
    if (lastEnd < raw.length) {
      buffer.write(raw.substring(lastEnd));
    }
    final nextText = buffer.toString();
    final nextBase = (baseOffset + deltaBeforeBase).clamp(0, nextText.length);
    final nextExtent = (extentOffset + deltaBeforeExtent).clamp(
      0,
      nextText.length,
    );
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection(baseOffset: nextBase, extentOffset: nextExtent),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final raw = text;
    if (raw.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final slashPrefixEnd = findSlashCommandPrefixEnd(raw);
    if (_tokenTitles.isEmpty && slashPrefixEnd == 0) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final colors = context.colors;
    final primaryArgb = colors.primary.toARGB32();
    final mentionIndex = mentionIndexProvider?.call();
    final entries = mentionIndex?.entries ?? entriesProvider();
    final l10n = context.maybeL10n;
    final localeName = l10n?.localeName;
    final removeTooltip = l10n?.chatLibraryMentionRemoveTooltip;
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    // 仅当调用方提供不可变 mentionIndex 时启用跨调用缓存，防止外部原地修改 entries 列表导致脏缓存
    final canCacheByIdentity = mentionIndex != null;

    if (canCacheByIdentity &&
        _cachedTextSpan != null &&
        _cachedSpanText == raw &&
        _cachedSpanTokenVersion == _tokenVersion &&
        identical(_cachedSpanMentionIndex, mentionIndex) &&
        identical(_cachedSpanEntries, entries) &&
        _cachedSpanStyle == style &&
        _cachedSpanComposing == composing &&
        _cachedSpanLocaleName == localeName &&
        _cachedSpanPrimaryArgb == primaryArgb) {
      return _cachedTextSpan!;
    }

    if (!canCacheByIdentity ||
        !identical(_metadataCacheMentionIndex, mentionIndex) ||
        !identical(_metadataCacheEntries, entries) ||
        _metadataCacheLocaleName != localeName) {
      _metadataCache.clear();
      _metadataCacheMentionIndex = mentionIndex;
      _metadataCacheEntries = entries;
      _metadataCacheLocaleName = localeName;
    }

    final composingStyle = style?.merge(
      const TextStyle(decoration: TextDecoration.underline),
    );
    final slashCommandStyle = (style ?? const TextStyle()).copyWith(
      color: colors.primary,
      fontWeight: FontWeight.w600,
      fontFamily: AppTheme.monoFontFamily,
      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
    );

    final spans = <InlineSpan>[];
    var segmentStart = 0;

    void appendStyledPlain(int start, int end, TextStyle? segmentStyle) {
      if (end <= start) return;
      if (!composing.isValid ||
          composing.isCollapsed ||
          composing.end <= start ||
          composing.start >= end) {
        spans.add(
          TextSpan(text: raw.substring(start, end), style: segmentStyle),
        );
        return;
      }
      final compStart = composing.start.clamp(start, end);
      final compEnd = composing.end.clamp(start, end);
      if (compStart > start) {
        spans.add(
          TextSpan(text: raw.substring(start, compStart), style: segmentStyle),
        );
      }
      if (compEnd > compStart) {
        final mergedComposing = segmentStyle != null
            ? segmentStyle.copyWith(decoration: TextDecoration.underline)
            : composingStyle;
        spans.add(
          TextSpan(
            text: raw.substring(compStart, compEnd),
            style: mergedComposing,
          ),
        );
      }
      if (end > compEnd) {
        spans.add(
          TextSpan(text: raw.substring(compEnd, end), style: segmentStyle),
        );
      }
    }

    void appendPlainSegment(int start, int end) {
      if (end <= start) return;
      if (slashPrefixEnd > start && start < slashPrefixEnd) {
        final highlightEnd = end < slashPrefixEnd ? end : slashPrefixEnd;
        appendStyledPlain(start, highlightEnd, slashCommandStyle);
        if (end > highlightEnd) {
          appendStyledPlain(highlightEnd, end, null);
        }
        return;
      }
      appendStyledPlain(start, end, null);
    }

    for (var i = 0; i < raw.length; i++) {
      final token = _tokenTitles[raw.codeUnitAt(i)];
      if (token == null) continue;
      appendPlainSegment(segmentStart, i);

      final tokenIndex = i;
      final meta = canCacheByIdentity
          ? _metadataCache.putIfAbsent(
              token,
              () => _resolveMentionMetadata(
                context,
                token: token,
                entries: entries,
                mentionIndex: mentionIndex,
              ),
            )
          : _resolveMentionMetadata(
              context,
              token: token,
              entries: entries,
              mentionIndex: mentionIndex,
            );

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Builder(
            builder: (chipCtx) => CharacterMentionChip(
              title: meta.title,
              category: meta.category,
              previewImagePath: meta.previewImagePath,
              isSeries: meta.isSeries,
              seriesCount: meta.seriesCount,
              hasVariants: meta.hasVariants,
              tooltip: meta.tooltip,
              removeTooltip: removeTooltip,
              onTap: onChipTap != null
                  ? () => onChipTap!(tokenIndex, token, chipCtx)
                  : null,
              onRemove: () => removeTokenAt(tokenIndex),
            ),
          ),
        ),
      );
      segmentStart = i + 1;
    }

    final TextSpan built;
    if (segmentStart == 0 && slashPrefixEnd == 0) {
      built = super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    } else {
      appendPlainSegment(segmentStart, raw.length);
      built = TextSpan(style: style, children: spans);
    }

    if (canCacheByIdentity) {
      _cachedTextSpan = built;
      _cachedSpanText = raw;
      _cachedSpanTokenVersion = _tokenVersion;
      _cachedSpanMentionIndex = mentionIndex;
      _cachedSpanEntries = entries;
      _cachedSpanStyle = style;
      _cachedSpanComposing = composing;
      _cachedSpanLocaleName = localeName;
      _cachedSpanPrimaryArgb = primaryArgb;
    }

    return built;
  }

  _ResolvedMentionMetadata _resolveMentionMetadata(
    BuildContext context, {
    required String token,
    required List<PromptComboEntry> entries,
    required PromptLibraryMentionIndex? mentionIndex,
  }) {
    final seriesGroup = findSeriesGroupByMentionToken(
      token,
      entries,
      index: mentionIndex,
    );
    final matched = seriesGroup == null
        ? findCharacterByMentionToken(token, entries, index: mentionIndex)
        : null;
    final seriesNameFallback = extractSeriesNameFromMentionToken(token);
    final isSeries = seriesGroup != null || seriesNameFallback != null;
    final hasVariants =
        isSeries ||
        (matched != null &&
            matched.hasSeries &&
            (mentionIndex != null
                ? mentionIndex.hasSeriesSiblings(matched)
                : resolveSeriesSiblings(matched, entries).isNotEmpty));

    final chipTitle =
        seriesGroup?.name ?? seriesNameFallback ?? matched?.title ?? token;
    final tip = buildLibraryMentionTooltip(
      context,
      entry: matched,
      series: seriesGroup,
    );

    return _ResolvedMentionMetadata(
      title: chipTitle,
      category: matched?.category,
      previewImagePath:
          seriesGroup?.coverImagePath ?? matched?.previewImagePath,
      isSeries: isSeries,
      seriesCount: seriesGroup?.count,
      hasVariants: hasVariants,
      tooltip: tip.isNotEmpty ? tip : null,
    );
  }
}

class _ResolvedMentionMetadata {
  final String title;
  final String? category;
  final String? previewImagePath;
  final bool isSeries;
  final int? seriesCount;
  final bool hasVariants;
  final String? tooltip;

  const _ResolvedMentionMetadata({
    required this.title,
    required this.category,
    required this.previewImagePath,
    required this.isSeries,
    required this.seriesCount,
    required this.hasVariants,
    required this.tooltip,
  });
}

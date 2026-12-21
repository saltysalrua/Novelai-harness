import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_suggestion_tile.dart';

/// 自动补全浮动卡片视图 (Notion 极简风格，无多余头部，支持键盘自然平滑可视导航)
class TagAutocompleteCard extends StatefulWidget {
  final List<TagSuggestion> suggestions;
  final int selectedIndex;
  final String query;

  /// 是否显示中文释义 (设置项控制)
  final bool showTranslation;

  /// 是否为键盘按键导航触发 (键盘导航时平滑滚动入视野，鼠标 hover 绝不触发滚动)
  final bool isKeyboardNavigated;

  /// 是否使用标准 onTap 代替 onTapDown (移动端触摸滑动列表时防误触上屏)
  final bool useTapOnSelect;

  /// 卡片最大高度 (默认 320，移动端展开时按键盘上方剩余空间动态约束)
  final double maxHeight;

  final ValueChanged<TagSuggestion> onSelect;
  final ValueChanged<int> onHover;

  const TagAutocompleteCard({
    super.key,
    required this.suggestions,
    required this.selectedIndex,
    required this.query,
    this.showTranslation = true,
    this.isKeyboardNavigated = false,
    this.useTapOnSelect = false,
    this.maxHeight = 320,
    required this.onSelect,
    required this.onHover,
  });

  @override
  State<TagAutocompleteCard> createState() => _TagAutocompleteCardState();
}

class _TagAutocompleteCardState extends State<TagAutocompleteCard> {
  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _itemKeys = [];
  Offset? _lastPointerPos;
  DateTime? _lastKeyboardNavTime;

  @override
  void initState() {
    super.initState();
    _updateKeys();
  }

  @override
  void didUpdateWidget(covariant TagAutocompleteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.suggestions.length != widget.suggestions.length) {
      _updateKeys();
    }
    // 仅在键盘上下键导航时才检查滚动入视野，鼠标 hover 绝不触发滚动
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        widget.isKeyboardNavigated) {
      _lastKeyboardNavTime = DateTime.now();
      _scrollToIndex(widget.selectedIndex);
    }
  }

  void _handlePointerHover(PointerHoverEvent event, int index) {
    // 1. 若最近 250ms 内刚发生过键盘导航，忽略滚动引起的被动 hover
    if (_lastKeyboardNavTime != null &&
        DateTime.now().difference(_lastKeyboardNavTime!).inMilliseconds < 250) {
      _lastPointerPos = event.position;
      return;
    }

    // 2. 检查鼠标是否真的在屏幕上有物理位移 (防止列表滚动时静止鼠标被动触发)
    if (_lastPointerPos != null) {
      final delta = (event.position - _lastPointerPos!).distance;
      if (delta < 2.5) {
        return;
      }
    }

    _lastPointerPos = event.position;
    widget.onHover(index);
  }

  void _updateKeys() {
    _itemKeys.clear();
    for (int i = 0; i < widget.suggestions.length; i++) {
      _itemKeys.add(GlobalKey());
    }
  }

  void _scrollToIndex(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (index >= 0 && index < _itemKeys.length) {
        final keyContext = _itemKeys[index].currentContext;
        if (keyContext != null) {
          Scrollable.ensureVisible(
            keyContext,
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.micro,
            ),
            curve: AppMotionCurves.out,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderDefault),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: ListView.separated(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 4),
            shrinkWrap: true,
            itemCount: widget.suggestions.length,
            separatorBuilder: (context, index) =>
                Divider(height: 1, color: colors.borderSubtle),
            itemBuilder: (context, index) {
              final item = widget.suggestions[index];
              final isSelected = index == widget.selectedIndex;
              final itemKey = index < _itemKeys.length
                  ? _itemKeys[index]
                  : null;

              final tileBody = AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.micro,
                ),
                curve: AppMotionCurves.smoothOut,
                padding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: widget.useTapOnSelect ? 9 : 6,
                ),
                color: isSelected && !widget.useTapOnSelect
                    ? colors.primary.withValues(alpha: 0.08)
                    : colors.primary.withValues(alpha: 0.0),
                child: Row(
                  children: [
                    // 分类标识胶囊
                    TagCategoryPill(
                      category: item.category,
                      customLabel: item.customCategoryLabel,
                    ),
                    const SizedBox(width: 8),

                    // 英文 Tag + 匹配高亮
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildHighlightedTag(
                            context,
                            item.tag,
                            widget.query,
                            isSelected && !widget.useTapOnSelect,
                          ),
                          if (widget.showTranslation &&
                              item.translation != null &&
                              item.translation!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                item.translation!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isSelected && !widget.useTapOnSelect
                                      ? colors.primary
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 6),

                    // 词库特殊标识 / 别名 / 热度统计
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.isPromptCombo)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.mutedBackground,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: colors.textSecondary.withValues(
                                  alpha: 0.3,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.collections_bookmark_outlined,
                                  size: 10,
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  l10n.tabLibrary,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          TagCountText(formattedCount: item.formattedCount),
                        if (item.matchedAlias != null)
                          Text(
                            l10n.tagAcAlias(item.matchedAlias!),
                            style: TextStyle(
                              fontSize: 10,
                              color: colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );

              return Container(
                key: itemKey,
                child: widget.useTapOnSelect
                    ? AppTactileSurface(
                        tier: AppTactileTier.row,
                        onTap: () => widget.onSelect(item),
                        borderRadius: BorderRadius.zero,
                        focusBorderRadius: BorderRadius.zero,
                        semanticButton: true,
                        child: tileBody,
                      )
                    : MouseRegion(
                        onHover: (e) => _handlePointerHover(e, index),
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (_) {
                            // 桌面端鼠标在 pointer down 时精准上屏
                            widget.onSelect(item);
                          },
                          child: tileBody,
                        ),
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHighlightedTag(
    BuildContext context,
    String tag,
    String q,
    bool isSelected,
  ) {
    final colors = context.colors;
    final lowerTag = tag.toLowerCase();
    final lowerQ = q.toLowerCase();
    final matchIndex = lowerTag.indexOf(lowerQ);

    if (matchIndex < 0) {
      return Text(
        tag,
        style: TextStyle(
          fontSize: 13,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: isSelected ? colors.primary : colors.textPrimary,
        ),
      );
    }

    final before = tag.substring(0, matchIndex);
    final match = tag.substring(matchIndex, matchIndex + q.length);
    final after = tag.substring(matchIndex + q.length);

    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 13,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: isSelected ? colors.primary : colors.textPrimary,
        ),
        children: [
          if (before.isNotEmpty) TextSpan(text: before),
          TextSpan(
            text: match,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
            ),
          ),
          if (after.isNotEmpty) TextSpan(text: after),
        ],
      ),
    );
  }
}

/// 移动端贴合软键盘顶部的横向自动补全候选栏：
/// - 默认呈单行横向滚动胶囊条，贴在键盘正上方零遮挡输入框；
/// - 使用 `AppTactileSurface(onTap)`，滑动浏览候选项绝不误触上屏；
/// - 右侧支持一键向上展开完整竖排列表（查看热度/别名）与一键收起（不关闭键盘）。
class MobileTagAutocompleteBar extends StatelessWidget {
  final List<TagSuggestion> suggestions;
  final String query;
  final bool showTranslation;
  final bool expanded;
  final double maxExpandedHeight;
  final ValueChanged<TagSuggestion> onSelect;
  final VoidCallback onToggleExpand;
  final VoidCallback onDismiss;

  const MobileTagAutocompleteBar({
    super.key,
    required this.suggestions,
    required this.query,
    required this.showTranslation,
    required this.expanded,
    required this.maxExpandedHeight,
    required this.onSelect,
    required this.onToggleExpand,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final materialL10n = MaterialLocalizations.of(context);
    final hasAnyTranslation =
        showTranslation &&
        suggestions.any(
          (s) => s.translation != null && s.translation!.isNotEmpty,
        );
    final barHeight = hasAnyTranslation ? 52.0 : 44.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: TagAutocompleteCard(
              suggestions: suggestions,
              selectedIndex: 0,
              query: query,
              showTranslation: showTranslation,
              useTapOnSelect: true,
              maxHeight: maxExpandedHeight,
              onSelect: onSelect,
              onHover: (_) {},
            ),
          ),
        Material(
          color: colors.cardBackground,
          elevation: 0,
          child: Container(
            height: barHeight,
            decoration: BoxDecoration(
              color: colors.cardBackground,
              border: Border(top: BorderSide(color: colors.borderDefault)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    itemCount: suggestions.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) => _MobileTagChip(
                      item: suggestions[index],
                      query: query,
                      showTranslation: showTranslation,
                      onTap: () => onSelect(suggestions[index]),
                    ),
                  ),
                ),
                Container(width: 1, height: 22, color: colors.borderSubtle),
                if (suggestions.length > 1)
                  AppTactileSurface(
                    tier: AppTactileTier.micro,
                    onTap: onToggleExpand,
                    width: 38,
                    height: barHeight,
                    alignment: Alignment.center,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    focusBorderRadius: BorderRadius.circular(AppRadius.sm),
                    semanticLabel: expanded
                        ? materialL10n.expandedIconTapHint
                        : materialL10n.collapsedIconTapHint,
                    semanticButton: true,
                    semanticExpanded: expanded,
                    child: Icon(
                      expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_up_rounded,
                      size: 20,
                      color: expanded ? colors.primary : colors.textSecondary,
                    ),
                  ),
                AppTactileSurface(
                  tier: AppTactileTier.micro,
                  onTap: onDismiss,
                  width: 38,
                  height: barHeight,
                  alignment: Alignment.center,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  focusBorderRadius: BorderRadius.circular(AppRadius.sm),
                  semanticLabel: l10n.close,
                  semanticButton: true,
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MobileTagChip extends StatelessWidget {
  final TagSuggestion item;
  final String query;
  final bool showTranslation;
  final VoidCallback onTap;

  const _MobileTagChip({
    required this.item,
    required this.query,
    required this.showTranslation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final categoryColor = item.customCategoryLabel != null
        ? colors.primary
        : context.tagCategoryColor(item.category);
    final hasTranslation =
        showTranslation &&
        item.translation != null &&
        item.translation!.isNotEmpty;

    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      backgroundColor: colors.elevatedBackground,
      hoverColor: colors.mutedBackground.withValues(alpha: 0.8),
      borderColor: colors.borderSubtle,
      hoverBorderColor: colors.borderDefault,
      semanticButton: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (item.isPromptCombo)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Icon(
                Icons.collections_bookmark_outlined,
                size: 12,
                color: colors.primary,
              ),
            )
          else
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: categoryColor,
                shape: BoxShape.circle,
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCompactHighlightedTag(context, item.tag, query),
                if (hasTranslation)
                  Text(
                    item.translation!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.15,
                      color: colors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactHighlightedTag(
    BuildContext context,
    String tag,
    String q,
  ) {
    final colors = context.colors;
    final lowerTag = tag.toLowerCase();
    final lowerQ = q.toLowerCase();
    final matchIndex = lowerQ.isEmpty ? -1 : lowerTag.indexOf(lowerQ);

    final baseStyle = TextStyle(
      fontSize: 12.5,
      height: 1.2,
      fontWeight: FontWeight.w500,
      color: colors.textPrimary,
    );

    if (matchIndex < 0) {
      return Text(
        tag,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final before = tag.substring(0, matchIndex);
    final match = tag.substring(matchIndex, matchIndex + q.length);
    final after = tag.substring(matchIndex + q.length);

    return Text.rich(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      TextSpan(
        style: baseStyle,
        children: [
          if (before.isNotEmpty) TextSpan(text: before),
          TextSpan(
            text: match,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.primary,
            ),
          ),
          if (after.isNotEmpty) TextSpan(text: after),
        ],
      ),
    );
  }
}

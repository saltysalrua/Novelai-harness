part of '../app_dropdown.dart';

/// 统一现代化下拉选择器组件
///
/// 采用与 Agent 对话卡片模型选择器一致的锚定吸附浮层 (`showAnchoredPopover`)，
/// 完全基于 [AppColorsExtension] 与 [AppTokens]，支持深浅主题平滑自适应、
/// 窗口缩放重对齐与长列表实时搜索。
///
/// 内置两项防御性保障：
/// 1. **防悬挂兜底**：当 [value] 不在 [items] 中时（动态列表被外部刷新/删除），
///    自动在菜单头部追加一个「未识别」占位项，确保当前值可见；
/// 2. **菜单宽度保护**：胶囊与紧凑变体默认展开宽度扩展至安全最小值，避免选项被截断。
class AppDropdown<T> extends StatefulWidget {
  final T value;
  final List<AppDropdownItem<T>> items;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final AppDropdownVariant variant;
  final String? hintText;
  final double? width;
  final double? height;
  final bool isExpanded;

  /// 最小触控高度；手机工具栏设为 48，默认不改变桌面尺寸。
  final double minHeight;

  /// 菜单长标签允许折行 (最多两行后省略)，收起态仍保持单行。
  final bool multilineMenu;

  /// 展开菜单的宽度上限；未指定时自动贴合触发器与变体安全最小宽
  final double? menuWidth;

  /// [value] 不在 [items] 中时，占位项展示的文案
  final String? danglingLabel;

  /// 是否在浮层顶部显示实时搜索框；为 null 时在选项数 >= 8 自动开启
  final bool? searchable;

  /// 搜索框占位提示文案；为 null 时回落到通用 `commonSearchHint`
  final String? searchHint;

  /// 是否在触发器右侧显示下拉小箭头，默认 true
  final bool showChevron;

  const AppDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.variant = AppDropdownVariant.standard,
    this.hintText,
    this.width,
    this.height,
    this.isExpanded = true,
    this.minHeight = 0,
    this.multilineMenu = false,
    this.menuWidth,
    this.danglingLabel,
    this.searchable,
    this.searchHint,
    this.showChevron = true,
  });

  /// 便捷工厂：从普通对象列表与标签映射构造
  factory AppDropdown.simple({
    Key? key,
    required T value,
    required List<T> items,
    required String Function(T item) labelOf,
    required ValueChanged<T> onChanged,
    bool enabled = true,
    IconData? Function(T item)? iconOf,
    Widget? Function(T item, bool isSelected)? trailingOf,
    AppDropdownVariant variant = AppDropdownVariant.standard,
    double? width,
    double? height,
    bool isExpanded = true,
    double? menuWidth,
    bool? searchable,
    String? searchHint,
  }) {
    return AppDropdown<T>(
      key: key,
      value: value,
      items: items.map((item) {
        final isSelected = item == value;
        return AppDropdownItem<T>(
          value: item,
          label: labelOf(item),
          icon: iconOf?.call(item),
          trailing: trailingOf?.call(item, isSelected),
        );
      }).toList(),
      onChanged: onChanged,
      enabled: enabled,
      variant: variant,
      width: width,
      height: height,
      isExpanded: isExpanded,
      menuWidth: menuWidth,
      searchable: searchable,
      searchHint: searchHint,
    );
  }

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  bool _isOpen = false;
  bool _isHovered = false;

  @override
  void didUpdateWidget(covariant AppDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isHovered) {
      _isHovered = false;
    }
  }

  Future<void> _openPopover(
    BuildContext triggerContext,
    List<AppDropdownItem<T>> effectiveItems,
    double fontSize,
  ) async {
    final renderBox = triggerContext.findRenderObject() as RenderBox?;
    final triggerWidth = (renderBox != null && renderBox.hasSize)
        ? renderBox.size.width
        : 140.0;
    final showSearch = widget.searchable ?? (effectiveItems.length >= 8);
    final effectiveWidth =
        widget.menuWidth ??
        measureDropdownPopoverWidth<T>(
          triggerContext,
          effectiveItems,
          fontSize: fontSize,
          showSearch: showSearch,
          minWidth: math.max(triggerWidth, 124.0),
          maxWidth: math.max(triggerWidth, 420.0),
        );

    setState(() => _isOpen = true);
    try {
      final result = await showAnchoredPopover<({T value})>(
        context: triggerContext,
        preferAbove: false,
        autofocus: false,
        gap: AppSpacing.xs,
        minWidth: effectiveWidth,
        maxWidth: effectiveWidth,
        maxHeight: 380,
        builder: (_) => _AppDropdownPopoverSheet<T>(
          items: effectiveItems,
          selectedValue: widget.value,
          fontSize: fontSize,
          multilineMenu: widget.multilineMenu,
          showSearch: showSearch,
          searchHint: widget.searchHint,
        ),
      );
      if (result != null) {
        widget.onChanged(result.value);
      }
    } finally {
      if (mounted) {
        setState(() => _isOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (:effectiveItems, :currentItem) = _resolveDropdownSelection<T>(
      context,
      value: widget.value,
      items: widget.items,
      danglingLabel: widget.danglingLabel,
    );

    final (
      double height,
      double radius,
      double fontSize,
      EdgeInsets padding,
    ) = switch (widget.variant) {
      AppDropdownVariant.standard => (
        38.0,
        AppRadius.md,
        13.0,
        const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
      ),
      AppDropdownVariant.pill => (28.0, AppRadius.pill, 12.0, EdgeInsets.zero),
      AppDropdownVariant.chip => (
        28.0,
        AppRadius.smMd,
        12.0,
        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
      AppDropdownVariant.compact => (
        32.0,
        AppRadius.md,
        12.0,
        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
      AppDropdownVariant.inline => (
        32.0,
        AppRadius.md,
        12.0,
        const EdgeInsets.symmetric(horizontal: AppSpacing.xsSm),
      ),
      AppDropdownVariant.tonal => (
        34.0,
        AppRadius.md,
        12.0,
        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
    };

    final effectiveHeight = widget.height ?? height;
    final resolvedMinHeight = widget.minHeight > effectiveHeight
        ? widget.minHeight
        : effectiveHeight;
    final effectivePadding = widget.variant == AppDropdownVariant.pill
        ? AppPillMetrics.padding(
            height: resolvedMinHeight,
            normalHorizontal: AppSpacing.sm,
            leadingIconSize: currentItem.icon != null ? 14.0 : null,
            trailingIconSize: widget.showChevron ? 16.0 : null,
          )
        : padding;

    final labelWidget = Text(
      currentItem.label,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        color: widget.enabled ? colors.textPrimary : colors.textMuted,
      ),
    );

    final chevronColor = !widget.enabled
        ? colors.textMuted.withValues(alpha: AppOpacity.disabled)
        : (_isOpen ? colors.primary : colors.textMuted);

    final controlBaseBg = AppSurfaceToneScope.controlFillOf(context);
    final isRaised = _isOpen || (_isHovered && widget.enabled);
    final triggerFillColor = !widget.enabled
        ? colors.mutedBackground
        : switch (widget.variant) {
            AppDropdownVariant.inline =>
              isRaised ? context.ghostHoverColor : Colors.transparent,
            AppDropdownVariant.tonal ||
            AppDropdownVariant.standard ||
            AppDropdownVariant.compact ||
            AppDropdownVariant.chip ||
            AppDropdownVariant.pill =>
              isRaised
                  ? context.controlHoverOver(controlBaseBg)
                  : controlBaseBg,
          };
    final leadingIconColor = !widget.enabled
        ? colors.textMuted.withValues(alpha: AppOpacity.disabled)
        : (_isOpen ? colors.primary : colors.textMuted);

    final hasControlShadow =
        widget.enabled && widget.variant != AppDropdownVariant.inline;
    final fallbackBorder = context.surfaceBorderColor;
    final BoxBorder? foregroundBorder =
        _isOpen && widget.variant != AppDropdownVariant.inline
        ? Border.all(color: colors.primary, width: 1.5)
        : (widget.variant != AppDropdownVariant.inline && fallbackBorder != null
              ? Border.all(
                  color: !widget.enabled
                      ? colors.borderSubtle
                      : (_isHovered ? colors.borderHover : fallbackBorder),
                )
              : null);
    final triggerBorderRadius = BorderRadius.circular(radius);

    final triggerContent = Builder(
      builder: (triggerContext) => MouseRegion(
        onEnter: widget.enabled
            ? (_) {
                if (!_isHovered) setState(() => _isHovered = true);
              }
            : null,
        onExit: widget.enabled
            ? (_) {
                if (_isHovered) setState(() => _isHovered = false);
              }
            : null,
        child: AppTactilePressable(
          tier: AppTactileTier.button,
          hapticTier: AppHapticTier.selection,
          enabled: widget.enabled,
          focusBorderRadius: BorderRadius.circular(radius),
          semanticContainer: true,
          semanticButton: true,
          semanticExpanded: _isOpen,
          semanticValue: currentItem.label,
          onTap: widget.enabled
              ? () => _openPopover(triggerContext, effectiveItems, fontSize)
              : null,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            height: widget.minHeight == 0 ? effectiveHeight : null,
            constraints: BoxConstraints(minHeight: resolvedMinHeight),
            padding: effectivePadding,
            alignment: widget.isExpanded ? Alignment.centerLeft : null,
            decoration: BoxDecoration(
              color: triggerFillColor,
              borderRadius: triggerBorderRadius,
              boxShadow: hasControlShadow ? context.shadowControl : null,
            ),
            foregroundDecoration: foregroundBorder != null
                ? BoxDecoration(
                    borderRadius: triggerBorderRadius,
                    border: foregroundBorder,
                  )
                : null,
            child: Row(
              mainAxisSize: widget.isExpanded
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              children: [
                if (currentItem.icon != null) ...[
                  Icon(currentItem.icon, size: 14, color: leadingIconColor),
                  const SizedBox(width: AppSpacing.xsSm),
                ],
                if (widget.isExpanded)
                  Expanded(child: labelWidget)
                else
                  Flexible(child: labelWidget),
                if (currentItem.trailing != null) ...[
                  const SizedBox(width: AppSpacing.xsSm),
                  currentItem.trailing!,
                ],
                if (widget.showChevron) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _AppDropdownChevron(isOpen: _isOpen, color: chevronColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.width != null) {
      return SizedBox(width: widget.width, child: triggerContent);
    }
    return triggerContent;
  }
}

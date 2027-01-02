part of '../app_dropdown.dart';

/// 通用整行分组锚定浮层选择器（与「模型与采样器」`AppDropdownRowTile` 共享 100% 同源外观与交互）：
/// 左侧标题 + 右侧等宽当前值与平滑旋转下拉箭头，整行点击在右侧锚定弹出浮层。
///
/// 适合放在 `AppSettingGroup` 卡片内替代盒套盒的独立下拉框或居中模态选择器，
/// 既供 [AppDropdownRowTile] 内部复用，也供跨供应商分组模型选择器等自定义浮层直接复用。
class AppPopoverRowTile<T> extends StatefulWidget {
  final String title;
  final String valueLabel;
  final bool enabled;
  final bool valueMonospace;
  final bool highlightValue;
  final bool? twoLines;
  final double? menuWidth;
  final double Function(BuildContext context, double anchorWidth)?
  menuWidthResolver;
  final double minMenuWidth;
  final double maxMenuWidth;
  final double maxMenuHeight;
  final WidgetBuilder popoverBuilder;
  final ValueChanged<T>? onSelected;

  const AppPopoverRowTile({
    super.key,
    required this.title,
    required this.valueLabel,
    required this.popoverBuilder,
    this.onSelected,
    this.enabled = true,
    this.valueMonospace = true,
    this.highlightValue = false,
    this.twoLines,
    this.menuWidth,
    this.menuWidthResolver,
    this.minMenuWidth = 140.0,
    this.maxMenuWidth = 420.0,
    this.maxMenuHeight = 380.0,
  });

  @override
  State<AppPopoverRowTile<T>> createState() => _AppPopoverRowTileState<T>();
}

class _AppPopoverRowTileState<T> extends State<AppPopoverRowTile<T>> {
  final GlobalKey _anchorKey = GlobalKey();
  bool _isOpen = false;
  bool _isHovered = false;

  @override
  void didUpdateWidget(covariant AppPopoverRowTile<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isHovered) {
      _isHovered = false;
    }
  }

  Future<void> _openPopover(BuildContext fallbackContext) async {
    final anchorContext = _anchorKey.currentContext ?? fallbackContext;
    final renderBox = anchorContext.findRenderObject() as RenderBox?;
    final anchorWidth = (renderBox != null && renderBox.hasSize)
        ? renderBox.size.width
        : widget.minMenuWidth;
    final resolvedWidth =
        widget.menuWidth ??
        widget.menuWidthResolver?.call(anchorContext, anchorWidth);
    final effectiveMinWidth =
        resolvedWidth ?? math.max(anchorWidth, widget.minMenuWidth);
    final effectiveMaxWidth =
        resolvedWidth ?? math.max(anchorWidth, widget.maxMenuWidth);

    setState(() => _isOpen = true);
    try {
      final result = await showAnchoredPopover<T>(
        context: anchorContext,
        preferAbove: false,
        alignRight: true,
        autofocus: false,
        gap: AppSpacing.xs,
        minWidth: effectiveMinWidth,
        maxWidth: effectiveMaxWidth,
        maxHeight: widget.maxMenuHeight,
        builder: widget.popoverBuilder,
      );
      if (result != null) {
        widget.onSelected?.call(result);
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

    final isRaised = _isOpen || (_isHovered && widget.enabled);
    final bgColor = isRaised
        ? context.groupedRowHoverColor
        : context.groupedRowHoverColor.withValues(alpha: 0);
    final valueColor = !widget.enabled
        ? colors.textMuted
        : (_isOpen || widget.highlightValue
              ? colors.primary
              : colors.textSecondary);

    return Builder(
      builder: (rowContext) => MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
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
          tier: AppTactileTier.row,
          hapticTier: AppHapticTier.selection,
          enabled: widget.enabled,
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          semanticContainer: true,
          semanticButton: true,
          semanticExpanded: _isOpen,
          semanticLabel: widget.title,
          semanticValue: widget.valueLabel,
          onTap: widget.enabled ? () => _openPopover(rowContext) : null,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final titleStyle = TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.enabled ? colors.textPrimary : colors.textMuted,
                );
                final valueStyle = widget.valueMonospace
                    ? AppTheme.monoStyle(
                        fontSize: 12,
                        fontWeight: _isOpen ? FontWeight.w600 : FontWeight.w500,
                        color: valueColor,
                      )
                    : TextStyle(
                        fontSize: 12.5,
                        fontWeight: _isOpen ? FontWeight.w600 : FontWeight.w500,
                        color: valueColor,
                      );

                final chevron = _AppDropdownChevron(
                  isOpen: _isOpen,
                  color: _isOpen ? colors.primary : colors.textMuted,
                );

                var useTwoLines = widget.twoLines ?? false;
                if (widget.twoLines == null &&
                    constraints.maxWidth.isFinite &&
                    constraints.maxWidth < 460) {
                  final direction = Directionality.of(context);
                  final scaler = MediaQuery.textScalerOf(context);
                  final titlePainter = TextPainter(
                    text: TextSpan(text: widget.title, style: titleStyle),
                    maxLines: 1,
                    textDirection: direction,
                    textScaler: scaler,
                  )..layout();
                  final valuePainter = TextPainter(
                    text: TextSpan(text: widget.valueLabel, style: valueStyle),
                    maxLines: 1,
                    textDirection: direction,
                    textScaler: scaler,
                  )..layout();
                  final requiredWidth =
                      titlePainter.width +
                      AppSpacing.md +
                      valuePainter.width +
                      AppSpacing.xs +
                      16.0;
                  titlePainter.dispose();
                  valuePainter.dispose();
                  useTwoLines = requiredWidth > constraints.maxWidth;
                }

                if (useTwoLines) {
                  return Row(
                    key: _anchorKey,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              widget.valueLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: valueStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      chevron,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          key: _anchorKey,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                widget.valueLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: valueStyle,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            chevron,
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 整行分组下拉选择器（底层复用 [AppPopoverRowTile]）：
/// 左侧标题 + 右侧等宽当前值与下拉箭头，整行点击在右侧锚定展开 `_AppDropdownPopoverSheet`，
/// 适合放在 `AppSettingGroup` 卡片内替代盒套盒的独立下拉框。
class AppDropdownRowTile<T> extends StatelessWidget {
  final String title;
  final T value;
  final List<AppDropdownItem<T>> items;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final bool valueMonospace;
  final bool highlightValue;
  final bool? twoLines;
  final double? menuWidth;
  final String? danglingLabel;
  final bool? searchable;
  final String? searchHint;
  final bool multilineMenu;

  const AppDropdownRowTile({
    super.key,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.valueMonospace = true,
    this.highlightValue = false,
    this.twoLines,
    this.menuWidth,
    this.danglingLabel,
    this.searchable,
    this.searchHint,
    this.multilineMenu = false,
  });

  factory AppDropdownRowTile.simple({
    Key? key,
    required String title,
    required T value,
    required List<T> items,
    required String Function(T item) labelOf,
    required ValueChanged<T> onChanged,
    bool enabled = true,
    bool valueMonospace = true,
    bool highlightValue = false,
    bool? twoLines,
    IconData? Function(T item)? iconOf,
    Widget? Function(T item, bool isSelected)? trailingOf,
    double? menuWidth,
    bool? searchable,
    String? searchHint,
    bool multilineMenu = false,
  }) {
    return AppDropdownRowTile<T>(
      key: key,
      title: title,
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
      valueMonospace: valueMonospace,
      highlightValue: highlightValue,
      twoLines: twoLines,
      menuWidth: menuWidth,
      searchable: searchable,
      searchHint: searchHint,
      multilineMenu: multilineMenu,
    );
  }

  @override
  Widget build(BuildContext context) {
    final (:effectiveItems, :currentItem) = _resolveDropdownSelection<T>(
      context,
      value: value,
      items: items,
      danglingLabel: danglingLabel,
    );

    final showSearch = searchable ?? (effectiveItems.length >= 8);
    return AppPopoverRowTile<({T value})>(
      title: title,
      valueLabel: currentItem.label,
      enabled: enabled,
      valueMonospace: valueMonospace,
      highlightValue: highlightValue,
      twoLines: twoLines,
      menuWidth: menuWidth,
      menuWidthResolver: (anchorContext, anchorWidth) =>
          measureDropdownPopoverWidth<T>(
            anchorContext,
            effectiveItems,
            fontSize: 12.5,
            showSearch: showSearch,
            minWidth: math.max(anchorWidth, 132.0),
            maxWidth: 420.0,
          ),
      onSelected: (result) => onChanged(result.value),
      popoverBuilder: (_) => _AppDropdownPopoverSheet<T>(
        items: effectiveItems,
        selectedValue: value,
        fontSize: 12.5,
        multilineMenu: multilineMenu,
        showSearch: showSearch,
        searchHint: searchHint,
      ),
    );
  }
}

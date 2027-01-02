import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_hover_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_menu_navigation.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';

/// 实测单行文本在当前上下文中的视觉宽度（严格释放 [TextPainter]）。
double measureSingleLinePopoverTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
) {
  if (text.isEmpty) return 0.0;
  final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
  final painter = TextPainter(
    text: TextSpan(text: text, style: effectiveStyle),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// 根据下拉选项实际文本与图标/尾部徽章长度测算最合适的弹层宽度。
double measureDropdownPopoverWidth<T>(
  BuildContext context,
  List<AppDropdownItem<T>> items, {
  required double fontSize,
  required bool showSearch,
  double minWidth = 128.0,
  double maxWidth = 420.0,
}) {
  final defaultStyle = DefaultTextStyle.of(context).style;
  final textStyle = defaultStyle.merge(
    TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600),
  );
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  var widestRow = 0.0;
  for (final item in items) {
    final painter = TextPainter(
      text: TextSpan(text: item.label, style: textStyle),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final labelWidth = painter.width;
    painter.dispose();

    // 外层左右 padding(12) + 行内左右 padding(20) + 边框与舍入缓冲(6)
    var rowWidth = labelWidth + 38.0;
    if (item.icon != null) {
      rowWidth += 21.0; // 14px icon + 7px gap
    }
    if (item.trailing != null) {
      rowWidth += 46.0; // 6px gap + 徽章/状态标签安全宽度
    } else {
      rowWidth += 23.0; // 8px gap + 15px 选中勾
    }
    if (rowWidth > widestRow) {
      widestRow = rowWidth;
    }
  }

  final searchFloor = showSearch ? 224.0 : 0.0;
  final desired = math.max(widestRow, searchFloor);
  final effectiveMax = math.max(minWidth, maxWidth);
  return desired.clamp(minWidth, effectiveMax).toDouble();
}

/// 下拉组件展示形态变体
enum AppDropdownVariant {
  /// 标准表单形态 (高 38px，带轻边框，圆角 8px，适合模型/采样器等主要表单)
  standard,

  /// 药丸胶囊形态 (高 28px，圆角 9999px，适合行内椭圆切换)
  pill,

  /// 紧凑芯片形态 (高 28px，圆角 6px，随表面色阶自适应无框微阴影，适合提示词卡工具条与 AppToolChip 并排)
  chip,

  /// 紧凑形态 (高 32px，圆角 8px，适合标题栏/工具条内嵌)
  compact,

  /// 无边框工具栏形态，嵌入已有卡片时避免多层描边。
  inline,

  /// 无边框浅底色阶形态 (高 34px，圆角 8px，浅底 `mutedBackground` 承载层级，适合筛选/分类下拉)
  tonal,
}

/// 下拉选项数据契约
class AppDropdownItem<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Widget? trailing;
  final String? tooltip;

  const AppDropdownItem({
    required this.value,
    required this.label,
    this.icon,
    this.trailing,
    this.tooltip,
  });
}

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

    // 防悬挂兜底：value 不在 items 时追加占位项，保留选中可见性
    final bool valueExists = widget.items.any(
      (item) => item.value == widget.value,
    );
    final List<AppDropdownItem<T>> effectiveItems = valueExists
        ? widget.items
        : [
            AppDropdownItem<T>(
              value: widget.value,
              label:
                  widget.danglingLabel ??
                  context.maybeL10n?.commonUnrecognizedOption ??
                  '未识别',
              icon: Icons.help_outline_rounded,
            ),
            ...widget.items,
          ];

    final currentItem = effectiveItems.firstWhere(
      (item) => item.value == widget.value,
      orElse: () => effectiveItems.first,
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

    final chevronDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.dropdownOpen,
    );
    final chevronIcon = Icon(
      Icons.keyboard_arrow_down_rounded,
      size: 16,
      color: !widget.enabled
          ? colors.textMuted.withValues(alpha: AppOpacity.disabled)
          : (_isOpen ? colors.primary : colors.textMuted),
    );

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
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _isOpen ? math.pi : 0.0),
                    duration: chevronDuration,
                    curve: AppMotionCurves.segmentSnap,
                    builder: (context, angle, child) {
                      return Transform.rotate(angle: angle, child: child);
                    },
                    child: chevronIcon,
                  ),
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
    final chevronDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.dropdownOpen,
    );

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
          maxTiltDeg: 0.0,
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

                final chevron = TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: _isOpen ? math.pi : 0.0),
                  duration: chevronDuration,
                  curve: AppMotionCurves.segmentSnap,
                  builder: (context, angle, child) =>
                      Transform.rotate(angle: angle, child: child),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: _isOpen ? colors.primary : colors.textMuted,
                  ),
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
    final bool valueExists = items.any((item) => item.value == value);
    final List<AppDropdownItem<T>> effectiveItems = valueExists
        ? items
        : [
            AppDropdownItem<T>(
              value: value,
              label:
                  danglingLabel ??
                  context.maybeL10n?.commonUnrecognizedOption ??
                  '未识别',
              icon: Icons.help_outline_rounded,
            ),
            ...items,
          ];
    final currentItem = effectiveItems.firstWhere(
      (item) => item.value == value,
      orElse: () => effectiveItems.first,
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

/// 只读导览预览：直接复用生产下拉浮层列表（不抢占焦点、不触发写入）。
class AppDropdownMenuPreview<T> extends StatelessWidget {
  final List<AppDropdownItem<T>> items;
  final T selectedValue;
  final double fontSize;
  final bool multilineMenu;

  const AppDropdownMenuPreview({
    super.key,
    required this.items,
    required this.selectedValue,
    this.fontSize = 13.0,
    this.multilineMenu = false,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(
        child: _AppDropdownPopoverSheet<T>(
          items: items,
          selectedValue: selectedValue,
          fontSize: fontSize,
          multilineMenu: multilineMenu,
          showSearch: false,
          autofocus: false,
        ),
      ),
    );
  }
}

class _AppDropdownPopoverSheet<T> extends StatefulWidget {
  final List<AppDropdownItem<T>> items;
  final T selectedValue;
  final double fontSize;
  final bool multilineMenu;
  final bool showSearch;
  final String? searchHint;
  final bool autofocus;

  const _AppDropdownPopoverSheet({
    required this.items,
    required this.selectedValue,
    required this.fontSize,
    required this.multilineMenu,
    required this.showSearch,
    this.searchHint,
    this.autofocus = true,
  });

  @override
  State<_AppDropdownPopoverSheet<T>> createState() =>
      _AppDropdownPopoverSheetState<T>();
}

class _AppDropdownPopoverSheetState<T>
    extends State<_AppDropdownPopoverSheet<T>>
    with AppAutocompleteHoverMixin {
  String _query = '';
  int _activeIndex = -1;
  late final ScrollController _scrollController;
  late final FocusNode _sheetFocusNode;
  late final FocusNode _searchFocusNode;
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  List<AppDropdownItem<T>> get _filteredItems => _query.isEmpty
      ? widget.items
      : widget.items
            .where((item) => item.label.toLowerCase().contains(_query))
            .toList();

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _sheetFocusNode = FocusNode(
      onKeyEvent: (node, event) => _handleSheetKeyEvent(event),
    );
    _searchFocusNode = FocusNode(
      onKeyEvent: (node, event) => _handleSearchKeyEvent(event),
    );
    final selectedIdx = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    if (selectedIdx >= 0) {
      _activeIndex = selectedIdx;
      if (selectedIdx > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _activeIndex == selectedIdx) {
            _scrollActiveIntoView(
              selectedIdx,
              policy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
        });
      }
    } else if (widget.items.isNotEmpty) {
      _activeIndex = 0;
    }
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _sheetFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _hasModifierKeyPressed() {
    final kb = HardwareKeyboard.instance;
    return kb.isShiftPressed ||
        kb.isControlPressed ||
        kb.isAltPressed ||
        kb.isMetaPressed;
  }

  void _scrollActiveIntoView(
    int index, {
    required ScrollPositionAlignmentPolicy policy,
    int remainingAlignmentPasses = 2,
  }) {
    if (!mounted || _activeIndex != index) return;
    final rowContext = _rowKeys[index]?.currentContext;
    if (rowContext != null) {
      Scrollable.ensureVisible(
        rowContext,
        duration: Duration.zero,
        alignmentPolicy: policy,
      );
      return;
    }
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final double targetOffset;
    if (remainingAlignmentPasses == 2) {
      final estimatedExtent = widget.multilineMenu
          ? 56.0
          : kMinInteractiveDimension;
      targetOffset = (index * estimatedExtent).clamp(
        0.0,
        position.maxScrollExtent,
      );
    } else {
      final mountedIndices = _rowKeys.entries
          .where((e) => e.value.currentContext != null)
          .map((e) => e.key)
          .toList();
      if (mountedIndices.isEmpty) return;
      final minMounted = mountedIndices.reduce(math.min);
      final maxMounted = mountedIndices.reduce(math.max);
      final step = position.viewportDimension * 0.8;
      if (index > maxMounted) {
        targetOffset = (position.pixels + step).clamp(
          0.0,
          position.maxScrollExtent,
        );
      } else if (index < minMounted) {
        targetOffset = (position.pixels - step).clamp(
          0.0,
          position.maxScrollExtent,
        );
      } else {
        return;
      }
    }
    _scrollController.jumpTo(targetOffset);
    if (remainingAlignmentPasses > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeIndex == index) {
          _scrollActiveIntoView(
            index,
            policy: policy,
            remainingAlignmentPasses: remainingAlignmentPasses - 1,
          );
        }
      });
    }
  }

  void _selectHighlighted(List<AppDropdownItem<T>> filtered) {
    if (filtered.isEmpty) return;
    final idx = (_activeIndex >= 0 && _activeIndex < filtered.length)
        ? _activeIndex
        : 0;
    Navigator.of(context).pop<({T value})>((value: filtered[idx].value));
  }

  void _moveActiveIndex(
    AppMenuNavigationIntent intent,
    List<AppDropdownItem<T>> filtered,
  ) {
    if (filtered.isEmpty) return;
    final previousIndex = _activeIndex;
    final next = resolveNextMenuIndex(
      itemCount: filtered.length,
      currentIndex: _activeIndex,
      intent: intent,
    );
    markAutocompleteKeyboardNav();
    if (next >= 0 && next != _activeIndex) {
      final policy = switch (intent) {
        AppMenuNavigationIntent.first =>
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        AppMenuNavigationIntent.last =>
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        AppMenuNavigationIntent.next || AppMenuNavigationIntent.previous =>
          next < previousIndex
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      };
      setState(() => _activeIndex = next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeIndex == next) {
          _scrollActiveIntoView(next, policy: policy);
        }
      });
    }
  }

  KeyEventResult _handleSearchKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_hasModifierKeyPressed()) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveActiveIndex(AppMenuNavigationIntent.next, _filteredItems);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveActiveIndex(AppMenuNavigationIntent.previous, _filteredItems);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleSheetKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // 搜索框聚焦时首次 ESC 退焦到列表节点，保留方向键/回车导航；再按 ESC 冒泡给外层关闭浮层
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_searchFocusNode.hasFocus) {
        _sheetFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_searchFocusNode.hasFocus || _hasModifierKeyPressed()) {
      return KeyEventResult.ignored;
    }
    final filtered = _filteredItems;
    final intent = resolveMenuNavigationIntent(event.logicalKey);
    if (intent != null) {
      _moveActiveIndex(intent, filtered);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      if (filtered.isNotEmpty) {
        _selectHighlighted(filtered);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final filtered = _filteredItems;
    final platform = context.platform;
    final isDesktop =
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux;

    return Focus(
      focusNode: _sheetFocusNode,
      autofocus: widget.autofocus && !(widget.showSearch && isDesktop),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xsSm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showSearch) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs,
                  AppSpacing.xs,
                  AppSpacing.xs,
                  AppSpacing.xsSm,
                ),
                child: AppSearchField(
                  autofocus: isDesktop,
                  focusNode: _searchFocusNode,
                  debounceDuration: AppMotionDurations.searchDebounce,
                  hintText: widget.searchHint,
                  onChanged: (q) {
                    final nextQuery = q.trim().toLowerCase();
                    _rowKeys.clear();
                    setState(() {
                      _query = nextQuery;
                      _activeIndex = 0;
                    });
                    if (_scrollController.hasClients) {
                      _scrollController.jumpTo(0);
                    }
                  },
                  onSubmitted: (_) => _selectHighlighted(_filteredItems),
                ),
              ),
            ],
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xxl,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 22,
                              color: colors.textMuted,
                            ),
                            const SizedBox(height: AppSpacing.xsSm),
                            Text(
                              context.maybeL10n?.commonNoMatchingOptions ??
                                  '无匹配选项',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : AppScrollFadeEdge(
                      scrimColor: colors.cardBackground,
                      child: AppPopoverListView(
                        controller: _scrollController,
                        padding: EdgeInsets.zero,
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final isSelected = item.value == widget.selectedValue;
                          final isHighlighted = index == _activeIndex;
                          final rowKey = _rowKeys.putIfAbsent(
                            index,
                            GlobalKey.new,
                          );
                          final rowBg = isSelected
                              ? context.tintSurface(
                                  colors.primary,
                                  alpha: isHighlighted
                                      ? AppOpacity.selectedHoverTint
                                      : AppOpacity.selectedTint,
                                )
                              : (isHighlighted
                                    ? colors.mutedBackground
                                    : Colors.transparent);
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: index < filtered.length - 1 ? 2.0 : 0.0,
                            ),
                            child: MouseRegion(
                              key: rowKey,
                              onHover: (event) =>
                                  handleAutocompletePointerHover(event, index, (
                                    hoveredIndex,
                                  ) {
                                    if (_activeIndex != hoveredIndex) {
                                      setState(
                                        () => _activeIndex = hoveredIndex,
                                      );
                                    }
                                  }),
                              child: AppTooltip(
                                triggerMode: TooltipTriggerMode.longPress,
                                message: item.tooltip ?? item.label,
                                waitDuration: AppMotionDurations.verySlow,
                                excludeFromSemantics: true,
                                child: AppTactilePressable(
                                  tier: AppTactileTier.row,
                                  hapticTier: AppHapticTier.light,
                                  focusBorderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  semanticContainer: true,
                                  semanticButton: true,
                                  semanticSelected: isSelected,
                                  semanticLabel: item.label,
                                  onTap: () => Navigator.of(
                                    context,
                                  ).pop<({T value})>((value: item.value)),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: rowBg,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                    ),
                                    child: DropdownMenuItem<T>(
                                      value: item.value,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.smMd,
                                          vertical: AppSpacing.sm,
                                        ),
                                        child: Row(
                                          children: [
                                            if (item.icon != null) ...[
                                              Icon(
                                                item.icon,
                                                size: 14,
                                                color: isSelected
                                                    ? colors.primary
                                                    : colors.textMuted,
                                              ),
                                              const SizedBox(width: 7),
                                            ],
                                            Expanded(
                                              child: Text(
                                                item.label,
                                                overflow: TextOverflow.ellipsis,
                                                maxLines: widget.multilineMenu
                                                    ? 2
                                                    : 1,
                                                style: TextStyle(
                                                  fontSize: widget.fontSize,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                  color: isSelected
                                                      ? colors.primary
                                                      : colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            if (item.trailing != null) ...[
                                              const SizedBox(
                                                width: AppSpacing.xsSm,
                                              ),
                                              item.trailing!,
                                            ] else if (isSelected) ...[
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
                                              Icon(
                                                Icons.check_rounded,
                                                size: 15,
                                                color: colors.primary,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

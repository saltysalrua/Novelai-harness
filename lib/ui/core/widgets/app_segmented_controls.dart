import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/m3_accent_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/sliding_pill_indicator_mixin.dart';

part 'app_segmented_cards.dart';

/// 胶囊按钮项配置
class AppSegmentedItem<T> {
  /// 可选控件 Key (透传给单个分段按钮，便于测试定位)
  final Key? key;

  /// 对应的值
  final T value;

  /// 显示文案
  final String label;

  /// 前缀图标 (可选)
  final IconData? icon;

  /// 提示文字 (可选)
  final String? tooltip;

  /// 是否显示微徽章/提示点 (可选)
  final bool badge;

  /// 尾部计数徽标文案 (可选，如分类条目数)
  final String? badgeLabel;

  /// 选中态强调色 (可选，默认使用品牌主色，如角色分类用警示红)
  final Color? activeColor;

  const AppSegmentedItem({
    this.key,
    required this.value,
    required this.label,
    this.icon,
    this.tooltip,
    this.badge = false,
    this.badgeLabel,
    this.activeColor,
  });
}

/// 胶囊选中视觉模式
enum AppPillVariant {
  /// 实心模式 (选中态为品牌纯色背景 + 纯白文字/图标)
  solid,

  /// 柔和淡彩模式 (选中态为 12% 浅蓝底色 + 品牌深蓝文字/图标)
  soft,

  /// 无底色文字页签，仅以底部细线标记选中项 (移动端页面导航)。
  underline,
}

/// 统一水平胶囊分段单选条 (`AppSegmentedPillBar`, `16-tabs-sliding`)
///
/// 代码证据出处：
/// - `bill_settings_tab.dart:43-78` (账单周期切换全部/月/周/日胶囊组)
/// - `resolution_pad_picker.dart:178-215` (横屏/竖屏/正方形切换三连键)
///
/// 核心职责：
/// 提供轻量统一的水平药丸分段选择控件，选中激活胶囊在轨道间平滑滑动 (`250ms smoothOut`)，
/// 支持实心/柔和/下划线三种变体、自动适配减弱动画。
class AppSegmentedPillBar<T> extends StatefulWidget {
  /// 分段项列表
  final List<AppSegmentedItem<T>> items;

  /// 当前选中的值
  final T? selectedValue;

  /// 选中值改变回调
  final ValueChanged<T>? onValueChanged;

  /// 胶囊视觉模式，默认 [AppPillVariant.solid]
  final AppPillVariant variant;

  /// 是否允许横向滚动 (项较多时适用)，默认 false
  final bool scrollable;

  /// 选项之间的水平间距，默认 6.0
  final double spacing;

  /// 单个胶囊的内边距；未指定时在药丸圆角下自动按同心圆光学公式推导
  final EdgeInsetsGeometry? itemPadding;

  /// 是否均分满宽排布 (每项等宽拉伸，适合两栏对半等对称场景)，默认 false
  final bool expand;

  /// 默认药丸圆角；导航等场景可复用应用标准小圆角。
  final double radius;

  /// 最小点击高度；触屏导航可设为 48，桌面紧凑控件保持原尺寸。
  final double minHeight;

  /// 是否启用轨道内横向拖拽切换档位；当外层容器自带全区域滑动切页手势时应关闭以免竞技场冲突。
  final bool enableDragSwitch;

  /// 横向滚动模式 (`scrollable: true`) 下的内容内边距；传入左右边距可实现全出血贴边滚动并完整保留首尾胶囊阴影。
  final EdgeInsetsGeometry? scrollPadding;

  const AppSegmentedPillBar({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onValueChanged,
    this.variant = AppPillVariant.solid,
    this.scrollable = false,
    this.spacing = 6.0,
    this.itemPadding,
    this.expand = false,
    this.radius = AppRadius.pill,
    this.minHeight = 0,
    this.enableDragSwitch = true,
    this.scrollPadding,
  });

  @override
  State<AppSegmentedPillBar<T>> createState() => _AppSegmentedPillBarState<T>();
}

class _AppSegmentedPillBarState<T> extends State<AppSegmentedPillBar<T>>
    with
        SingleTickerProviderStateMixin,
        SlidingPillIndicatorMixin<AppSegmentedPillBar<T>> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;

  List<Rect> _itemRects = const [];
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
    schedulePillMeasure(animate: false);
  }

  int? _hitTestSegmentIndex(Offset localPosition) {
    if (_itemRects.isEmpty) return null;
    for (var i = 0; i < _itemRects.length; i++) {
      final r = _itemRects[i];
      if (localPosition.dx >= r.left && localPosition.dx <= r.right) {
        return i;
      }
    }
    var bestIndex = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < _itemRects.length; i++) {
      final dist = (localPosition.dx - _itemRects[i].center.dx).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (widget.onValueChanged == null || _itemRects.isEmpty) return;
    final hitIndex = _hitTestSegmentIndex(details.localPosition);
    final fallback = (hitIndex != null && hitIndex < _itemRects.length)
        ? _itemRects[hitIndex]
        : null;
    beginPillDrag(pointerDx: details.localPosition.dx, fallbackRect: fallback);
    if (hitIndex != null && hitIndex < widget.items.length) {
      final targetValue = widget.items[hitIndex].value;
      if (targetValue != widget.selectedValue) {
        AppHaptics.selection();
        widget.onValueChanged!(targetValue);
      }
    }
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.onValueChanged == null) return;
    updatePillDrag(
      pointerDx: details.localPosition.dx,
      deltaDx: details.delta.dx,
      itemRects: _itemRects,
    );
    final hitIndex = _hitTestSegmentIndex(details.localPosition);
    if (hitIndex == null || hitIndex >= widget.items.length) return;
    final targetValue = widget.items[hitIndex].value;
    if (targetValue != widget.selectedValue) {
      AppHaptics.selection();
      widget.onValueChanged!(targetValue);
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    final snapRect = (selectedIndex >= 0 && selectedIndex < _itemRects.length)
        ? _itemRects[selectedIndex]
        : null;
    endPillDrag(snapTargetRect: snapRect);
    if (widget.onValueChanged != null) {
      AppHaptics.light();
    }
  }

  void _handleHorizontalDragCancel() {
    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    final snapRect = (selectedIndex >= 0 && selectedIndex < _itemRects.length)
        ? _itemRects[selectedIndex]
        : null;
    endPillDrag(snapTargetRect: snapRect);
  }

  @override
  void didUpdateWidget(covariant AppSegmentedPillBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final itemsChanged = widget.items.length != oldWidget.items.length;
    final dragDisabled =
        widget.onValueChanged == null ||
        !widget.enableDragSwitch ||
        widget.scrollable ||
        widget.items.length <= 1;
    if (isPillDragging && (dragDisabled || itemsChanged)) {
      cancelPillDrag(snapToTarget: !itemsChanged);
    }
    if (widget.items.length != _itemKeys.length) {
      _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
      _itemRects = const [];
      _hoveredIndex = null;
    } else if (widget.onValueChanged == null) {
      _hoveredIndex = null;
    } else if (_hoveredIndex != null &&
        (_hoveredIndex! >= widget.items.length ||
            widget.items[_hoveredIndex!].value == widget.selectedValue)) {
      _hoveredIndex = null;
    }

    if (widget.selectedValue != oldWidget.selectedValue) {
      schedulePillMeasure(animate: true, fromOverride: currentPillVisualRect());
    } else if (widget.items.length != oldWidget.items.length ||
        widget.expand != oldWidget.expand ||
        widget.spacing != oldWidget.spacing ||
        widget.variant != oldWidget.variant) {
      schedulePillMeasure(animate: false);
    }
  }

  @override
  void onMeasurePillIndicator({required bool animate, Rect? fromOverride}) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return;

    final measuredRects = <Rect>[];
    for (final key in _itemKeys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) {
        measuredRects.clear();
        break;
      }
      final topLeft = box.localToGlobal(Offset.zero, ancestor: stackBox);
      measuredRects.add(topLeft & box.size);
    }

    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    final Rect? targetRect =
        (selectedIndex >= 0 && selectedIndex < measuredRects.length)
        ? measuredRects[selectedIndex]
        : null;

    final Rect? trackBounds = measuredRects.isNotEmpty
        ? Rect.fromLTRB(
            measuredRects.first.left,
            measuredRects.first.top,
            measuredRects.last.right,
            measuredRects.last.bottom,
          )
        : null;

    applyPillTargetRect(
      targetRect,
      animate: animate,
      fromOverride: fromOverride,
      trackBounds: trackBounds,
      onStateUpdate: () => _itemRects = measuredRects,
      hasExtraChange: !listEquals(measuredRects, _itemRects),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final hasMeasured = _itemRects.length == widget.items.length && hasPillRect;

    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    final selectedItem = selectedIndex >= 0
        ? widget.items[selectedIndex]
        : null;
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final slotBase = AppSurfaceToneScope.controlFillOf(context);
    final fallbackBorder = context.surfaceBorderColor;
    final accent = selectedItem?.activeColor ?? colors.primary;
    final activeBackground = selectedItem?.activeColor == null
        ? context.flattenOn(colors.primaryTint, surfaceBase)
        : context.tintSurface(
            accent,
            alpha: AppOpacity.tintMedium,
            surface: surfaceBase,
          );

    final (Color activeBg, Color? activeBorder) = switch (widget.variant) {
      AppPillVariant.solid => (accent, null),
      AppPillVariant.soft => (activeBackground, null),
      AppPillVariant.underline => (Colors.transparent, accent),
    };

    final children = <Widget>[
      for (int i = 0; i < widget.items.length; i++) ...[
        if (i > 0) SizedBox(width: widget.spacing),
        _wrapExpanded(
          context,
          colors,
          disableAnimations,
          hasMeasured,
          i,
          widget.items[i],
          _itemKeys[i],
        ),
      ],
    ];

    final effectiveHoveredIndex =
        (widget.onValueChanged != null &&
            _hoveredIndex != null &&
            _hoveredIndex != selectedIndex)
        ? _hoveredIndex
        : null;

    final Widget stack = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        schedulePillMeasure(animate: false);
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: [
            if (hasMeasured && widget.variant != AppPillVariant.underline)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _PillSlotsBackgroundPainter(
                      rects: _itemRects,
                      radius: widget.radius,
                      fillColor: slotBase,
                      borderColor: fallbackBorder,
                      shadows: context.shadowControl,
                      selectedIndex: selectedIndex,
                      hoveredIndex: effectiveHoveredIndex,
                      hoverFillColor: context.controlHoverOver(slotBase),
                      hoverBorderColor: fallbackBorder != null
                          ? colors.borderHover
                          : null,
                    ),
                  ),
                ),
              ),
            if (hasMeasured)
              AnimatedBuilder(
                animation: pillAnimation,
                builder: (context, _) {
                  final rect = renderedPillRect;
                  if (rect == null) return const SizedBox.shrink();

                  if (widget.variant == AppPillVariant.underline) {
                    return Positioned(
                      left: rect.left,
                      top: (rect.bottom - 2).clamp(0.0, double.infinity),
                      width: rect.width.clamp(0.0, double.infinity),
                      height: 2,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: activeBorder,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                      ),
                    );
                  }

                  return Positioned(
                    left: rect.left,
                    top: rect.top,
                    width: rect.width.clamp(0.0, double.infinity),
                    height: rect.height.clamp(0.0, double.infinity),
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: activeBg,
                          borderRadius: BorderRadius.circular(widget.radius),
                          border: activeBorder != null
                              ? Border.all(color: activeBorder)
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              children: children,
            ),
          ],
        ),
      ),
    );

    final canHorizontalDrag =
        widget.enableDragSwitch &&
        widget.onValueChanged != null &&
        widget.items.length > 1;
    Widget result = stack;
    if (widget.scrollable) {
      result = _DesktopHorizontalScroller(
        padding: widget.scrollPadding,
        child: result,
      );
    } else if (canHorizontalDrag) {
      result = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _handleHorizontalDragStart,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        onHorizontalDragCancel: _handleHorizontalDragCancel,
        child: result,
      );
    }

    return Opacity(
      opacity: widget.onValueChanged == null ? AppOpacity.mutedHover : 1.0,
      child: result,
    );
  }

  /// expand 模式下用 Expanded 均分
  Widget _wrapExpanded(
    BuildContext context,
    AppColorsExtension colors,
    bool disableAnimations,
    bool hasMeasured,
    int index,
    AppSegmentedItem<T> item,
    GlobalKey itemKey,
  ) {
    final pill = _buildPillItem(
      context,
      colors,
      disableAnimations,
      hasMeasured,
      index,
      item,
      itemKey,
    );
    if (!widget.expand) return pill;
    return Expanded(child: pill);
  }

  Widget _buildPillItem(
    BuildContext context,
    AppColorsExtension colors,
    bool disableAnimations,
    bool hasMeasured,
    int index,
    AppSegmentedItem<T> item,
    GlobalKey itemKey,
  ) {
    final isSelected = item.value == widget.selectedValue;
    final isEnabled = widget.onValueChanged != null;
    final isHovered = isEnabled && !isSelected && _hoveredIndex == index;
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final slotBase = AppSurfaceToneScope.controlFillOf(context);
    final fallbackBorder = context.surfaceBorderColor;
    final accent = item.activeColor ?? colors.primary;
    final activeBackground = item.activeColor == null
        ? context.flattenOn(colors.primaryTint, surfaceBase)
        : context.tintSurface(
            accent,
            alpha: AppOpacity.tintMedium,
            surface: surfaceBase,
          );

    final unselectedHoverBg = context.controlHoverOver(slotBase);
    final Color? unselectedBorder = fallbackBorder != null
        ? (isHovered ? colors.borderHover : fallbackBorder)
        : null;
    final (Color bg, Color? border, Color fg) = switch (widget.variant) {
      AppPillVariant.solid => (
        isSelected ? accent : (isHovered ? unselectedHoverBg : slotBase),
        isSelected ? null : unselectedBorder,
        isSelected
            ? (item.activeColor == null
                  ? colors.onPrimary
                  : resolveOnPrimary(item.activeColor!))
            : (isHovered ? colors.textPrimary : colors.textSecondary),
      ),
      AppPillVariant.soft => (
        isSelected
            ? activeBackground
            : (isHovered ? unselectedHoverBg : slotBase),
        isSelected ? null : unselectedBorder,
        isSelected
            ? accent
            : (isHovered ? colors.textPrimary : colors.textSecondary),
      ),
      AppPillVariant.underline => (
        Colors.transparent,
        isSelected ? accent : Colors.transparent,
        isSelected
            ? colors.textPrimary
            : (isHovered ? colors.textSecondary : colors.textMuted),
      ),
    };

    final effectiveDuration = disableAnimations
        ? Duration.zero
        : AppMotionDurations.quick;

    final effectiveMinHeight = widget.minHeight > 0
        ? widget.minHeight
        : (widget.variant == AppPillVariant.underline ? 0.0 : 30.0);
    final pillRadius = BorderRadius.circular(widget.radius);
    final EdgeInsetsGeometry effectiveItemPadding;
    if (widget.itemPadding != null) {
      effectiveItemPadding = widget.itemPadding!;
    } else if (widget.variant != AppPillVariant.underline &&
        AppPillMetrics.isPillRadius(widget.radius)) {
      final hasText = item.label.isNotEmpty;
      final double? leadingIcon = item.icon != null ? 13.0 : null;
      final double? trailingIcon = !hasText
          ? leadingIcon
          : (item.badgeLabel != null ? 13.5 : (item.badge ? 5.0 : null));
      effectiveItemPadding = AppPillMetrics.paddingForContent(
        fontSize: 12.0,
        lineHeight: 1.2,
        vertical: 5.0,
        minHeight: effectiveMinHeight,
        normalHorizontal: AppSpacing.smMd,
        leadingIconSize: leadingIcon,
        trailingIconSize: trailingIcon,
      );
    } else {
      effectiveItemPadding = const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xsSm,
      );
    }

    Widget pill = AppTactilePressable(
      key: Key('segmented_pill_${item.value}'),
      tier: AppTactileTier.button,
      pressScale: 0.95,
      maxTiltDeg: 5.0,
      hapticTier: AppHapticTier.light,
      enabled: isEnabled,
      focusBorderRadius: pillRadius,
      onTap: isEnabled ? () => widget.onValueChanged!(item.value) : null,
      child: Container(
        key: itemKey,
        constraints: BoxConstraints(minHeight: effectiveMinHeight),
        padding: effectiveItemPadding,
        // 测量前后始终保留底部 2px 占位 (underline 模式)，避免首帧测得高度含底线、
        // 次帧撤掉 decoration 后 Row 缩窄 2px。
        decoration: hasMeasured
            ? (widget.variant == AppPillVariant.underline
                  ? const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Colors.transparent, width: 2),
                      ),
                    )
                  : null)
            : BoxDecoration(
                color: bg,
                borderRadius: widget.variant == AppPillVariant.underline
                    ? null
                    : pillRadius,
                border: widget.variant == AppPillVariant.underline
                    ? Border(
                        bottom: BorderSide(
                          color: border ?? Colors.transparent,
                          width: 2,
                        ),
                      )
                    : null,
                boxShadow:
                    widget.variant != AppPillVariant.underline && !isSelected
                    ? context.shadowControl
                    : null,
              ),
        foregroundDecoration:
            !hasMeasured &&
                widget.variant != AppPillVariant.underline &&
                border != null
            ? BoxDecoration(
                borderRadius: pillRadius,
                border: Border.all(color: border),
              )
            : null,
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: fg),
          duration: effectiveDuration,
          curve: AppMotionCurves.smoothOut,
          builder: (context, animatedFg, _) {
            final currentFg = animatedFg ?? fg;
            return Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (item.label.isNotEmpty)
                  Flexible(
                    child: AppIconLabel(
                      leading: item.icon != null
                          ? Icon(item.icon, size: 13, color: currentFg)
                          : null,
                      label: item.label,
                      minLabelWidth: widget.expand
                          ? null
                          : AppIconLabel.measureMaxTextWidth(
                              context,
                              labels: <String>[item.label],
                              style: TextStyle(
                                fontSize:
                                    widget.variant == AppPillVariant.underline
                                    ? 14
                                    : 12,
                                height: 1.2,
                              ),
                              maxFontWeight: FontWeight.w600,
                            ),
                      gap: 4,
                      style: TextStyle(
                        fontSize: widget.variant == AppPillVariant.underline
                            ? 14
                            : 12,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        // 字重瞬时切换，避免旧项在滑块离开后延迟停留在加粗态
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: currentFg,
                      ),
                    ),
                  )
                else if (item.icon != null)
                  Icon(item.icon, size: 13, color: currentFg),
                if (item.badge) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      // 未选中项的前景色是次级灰，徽点改用强调色，
                      // 后台流式输出在其它页签也能被看见
                      color: isSelected ? currentFg : accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                if (item.badgeLabel != null) ...[
                  const SizedBox(width: AppSpacing.xsSm),
                  AppBadge(
                    label: item.badgeLabel!,
                    shape: AppBadgeShape.pill,
                    fontSize: 10,
                    padding: AppPillMetrics.paddingForContent(
                      fontSize: 10.0,
                      lineHeight: 1.15,
                      vertical: 1.0,
                      normalHorizontal: AppSpacing.xs,
                    ),
                    customBackgroundColor: currentFg.withValues(
                      alpha: AppOpacity.tintMedium,
                    ),
                    customForegroundColor: currentFg,
                    customBorderColor: currentFg.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );

    pill = MouseRegion(
      onEnter: isEnabled
          ? (_) {
              if (!isSelected && _hoveredIndex != index) {
                setState(() => _hoveredIndex = index);
              }
            }
          : null,
      onExit: (_) {
        if (_hoveredIndex == index) {
          setState(() => _hoveredIndex = null);
        }
      },
      child: pill,
    );

    if (item.tooltip != null && item.tooltip!.isNotEmpty) {
      pill = AppTooltip(message: item.tooltip!, child: pill);
    }

    return Semantics(
      selected: isSelected,
      enabled: isEnabled,
      button: true,
      child: pill,
    );
  }
}

class _PillSlotsBackgroundPainter extends CustomPainter {
  final List<Rect> rects;
  final double radius;
  final Color fillColor;
  final Color? borderColor;
  final List<BoxShadow> shadows;
  final int selectedIndex;
  final int? hoveredIndex;
  final Color hoverFillColor;
  final Color? hoverBorderColor;

  const _PillSlotsBackgroundPainter({
    required this.rects,
    required this.radius,
    required this.fillColor,
    required this.borderColor,
    required this.shadows,
    required this.selectedIndex,
    this.hoveredIndex,
    required this.hoverFillColor,
    required this.hoverBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (var i = 0; i < rects.length; i++) {
      final isHovered = hoveredIndex == i;
      final isSelected = selectedIndex == i;
      final rrect = RRect.fromRectAndRadius(rects[i], Radius.circular(radius));

      if (!isSelected && shadows.isNotEmpty) {
        for (final shadow in shadows) {
          final shadowRRect = rrect
              .shift(shadow.offset)
              .inflate(shadow.spreadRadius);
          canvas.drawRRect(shadowRRect, shadow.toPaint());
        }
      }

      fillPaint.color = isHovered ? hoverFillColor : fillColor;
      canvas.drawRRect(rrect, fillPaint);

      final effectiveBorder = isHovered
          ? (hoverBorderColor ?? borderColor)
          : borderColor;
      if (!isSelected && effectiveBorder != null) {
        borderPaint.color = effectiveBorder;
        canvas.drawRRect(rrect.deflate(0.5), borderPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PillSlotsBackgroundPainter oldDelegate) {
    if (oldDelegate.radius != radius ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.hoverFillColor != hoverFillColor ||
        oldDelegate.hoverBorderColor != hoverBorderColor ||
        !listEquals(oldDelegate.shadows, shadows) ||
        oldDelegate.rects.length != rects.length) {
      return true;
    }
    for (var i = 0; i < rects.length; i++) {
      if (oldDelegate.rects[i] != rects[i]) return true;
    }
    return false;
  }
}

/// 通用平滑滑动选择指示器容器 (`AppSlidingSelectionBar`)
///
/// 负责测量选中子项的边界矩形，并以无过冲平滑曲线 (`AppMotionCurves.smoothOut`)
/// 将背景指示器平滑滑动到目标项位置（避免过冲冲出轨道边界被裁切）；
/// 供 [AppSegmentedCardBar] 与移动端导航栏复用。
class AppSlidingSelectionBar extends StatefulWidget {
  /// 当前选中的子项索引；小于 0 或越界时隐藏指示器
  final int selectedIndex;

  /// 子项列表
  final List<Widget> children;

  /// 子项之间的水平间距，默认 0.0
  final double spacing;

  /// 是否均分满宽排布，默认 false
  final bool expand;

  /// 是否允许横向滚动 (仅 [expand] 为 false 时生效)，默认 false
  final bool scrollable;

  /// 指示器装饰构建器 (传入当前选中的索引)
  final BoxDecoration Function(BuildContext context, int selectedIndex)
  indicatorDecorationBuilder;

  /// 滑移动画时长，默认 [AppMotionDurations.segmentGlide] (340ms)
  final Duration duration;

  /// 滑移动画曲线，默认 [AppMotionCurves.segmentSnap]
  final Curve curve;

  /// 水平拖拽跨档位回调 (仅非滚动模式启用方案 E 拖拽切换)
  final ValueChanged<int>? onDragIndexChanged;

  /// 横向滚动模式 (`scrollable: true`) 下的内容内边距
  final EdgeInsetsGeometry? scrollPadding;

  const AppSlidingSelectionBar({
    super.key,
    required this.selectedIndex,
    required this.children,
    required this.indicatorDecorationBuilder,
    this.spacing = 0.0,
    this.expand = false,
    this.scrollable = false,
    this.duration = AppMotionDurations.segmentGlide,
    this.curve = AppMotionCurves.segmentSnap,
    this.onDragIndexChanged,
    this.scrollPadding,
  });

  @override
  State<AppSlidingSelectionBar> createState() => _AppSlidingSelectionBarState();
}

class _AppSlidingSelectionBarState extends State<AppSlidingSelectionBar>
    with
        SingleTickerProviderStateMixin,
        SlidingPillIndicatorMixin<AppSlidingSelectionBar> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;

  @override
  Duration get pillSlideDuration => widget.duration;

  @override
  Curve get pillSlideCurve => widget.curve;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.children.length, (_) => GlobalKey());
    schedulePillMeasure(animate: false);
  }

  @override
  void didUpdateWidget(covariant AppSlidingSelectionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final childrenChanged = widget.children.length != oldWidget.children.length;
    final dragDisabled =
        widget.onDragIndexChanged == null ||
        (widget.scrollable && !widget.expand) ||
        widget.children.length <= 1;
    if (isPillDragging && (dragDisabled || childrenChanged)) {
      cancelPillDrag(snapToTarget: !childrenChanged);
    }
    if (widget.duration != oldWidget.duration ||
        widget.curve != oldWidget.curve) {
      updatePillAnimation(duration: widget.duration, curve: widget.curve);
    }
    if (widget.children.length != _itemKeys.length) {
      _itemKeys = List.generate(widget.children.length, (_) => GlobalKey());
    }

    if (widget.selectedIndex != oldWidget.selectedIndex) {
      schedulePillMeasure(animate: true, fromOverride: currentPillVisualRect());
    } else if (widget.children.length != oldWidget.children.length ||
        widget.expand != oldWidget.expand ||
        widget.spacing != oldWidget.spacing) {
      schedulePillMeasure(animate: false);
    }
  }

  @override
  void onMeasurePillIndicator({required bool animate, Rect? fromOverride}) {
    final rects = _measureAllChildRects();
    final index = widget.selectedIndex;
    final Rect? targetRect = (index >= 0 && index < rects.length)
        ? rects[index]
        : null;
    final Rect? trackBounds = rects.isNotEmpty
        ? Rect.fromLTRB(
            rects.first.left,
            rects.first.top,
            rects.last.right,
            rects.last.bottom,
          )
        : null;
    applyPillTargetRect(
      targetRect,
      animate: animate,
      fromOverride: fromOverride,
      trackBounds: trackBounds,
    );
  }

  @override
  Rect? measurePillTargetRect() {
    final index = widget.selectedIndex;
    if (index < 0 || index >= _itemKeys.length) {
      return null;
    }

    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _itemKeys[index].currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null ||
        itemBox == null ||
        !stackBox.hasSize ||
        !itemBox.hasSize) {
      return null;
    }

    final topLeft = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    return topLeft & itemBox.size;
  }

  List<Rect> _measureAllChildRects() {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return const <Rect>[];
    final rects = <Rect>[];
    for (var i = 0; i < _itemKeys.length; i++) {
      final box = _itemKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return const <Rect>[];
      final topLeft = box.localToGlobal(Offset.zero, ancestor: stackBox);
      rects.add(topLeft & box.size);
    }
    return rects;
  }

  int? _hitTestChildIndex(Offset localPosition, List<Rect> rects) {
    if (rects.isEmpty) return null;
    var bestIndex = -1;
    var bestDist = double.infinity;
    for (var i = 0; i < rects.length; i++) {
      final rect = rects[i];
      if (localPosition.dx >= rect.left && localPosition.dx <= rect.right) {
        return i;
      }
      final dist = (localPosition.dx - rect.center.dx).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestIndex = i;
      }
    }
    return bestIndex >= 0 ? bestIndex : null;
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    final onDrag = widget.onDragIndexChanged;
    if (onDrag == null) return;
    final rects = _measureAllChildRects();
    if (rects.isEmpty) return;
    final hitIndex = _hitTestChildIndex(details.localPosition, rects);
    final fallback = (hitIndex != null && hitIndex < rects.length)
        ? rects[hitIndex]
        : null;
    beginPillDrag(pointerDx: details.localPosition.dx, fallbackRect: fallback);
    if (hitIndex != null && hitIndex != widget.selectedIndex) {
      AppHaptics.selection();
      onDrag(hitIndex);
    }
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    final onDrag = widget.onDragIndexChanged;
    if (onDrag == null) return;
    final rects = _measureAllChildRects();
    if (rects.isEmpty) return;
    updatePillDrag(
      pointerDx: details.localPosition.dx,
      deltaDx: details.delta.dx,
      itemRects: rects,
    );
    final hitIndex = _hitTestChildIndex(details.localPosition, rects);
    if (hitIndex != null && hitIndex != widget.selectedIndex) {
      AppHaptics.selection();
      onDrag(hitIndex);
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    endPillDrag(snapTargetRect: measurePillTargetRect());
    if (widget.onDragIndexChanged != null) {
      AppHaptics.light();
    }
  }

  void _handleHorizontalDragCancel() {
    endPillDrag(snapTargetRect: measurePillTargetRect());
  }

  @override
  Widget build(BuildContext context) {
    final rowChildren = <Widget>[
      for (int i = 0; i < widget.children.length; i++) ...[
        if (i > 0 && widget.spacing > 0) SizedBox(width: widget.spacing),
        if (widget.expand)
          Expanded(
            child: KeyedSubtree(key: _itemKeys[i], child: widget.children[i]),
          )
        else
          KeyedSubtree(key: _itemKeys[i], child: widget.children[i]),
      ],
    ];

    final Widget stack = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        schedulePillMeasure(animate: false);
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: pillAnimation,
              builder: (context, _) {
                final rect = renderedPillRect;
                if (rect == null) return const SizedBox.shrink();

                return Positioned(
                  left: rect.left,
                  top: rect.top,
                  width: rect.width.clamp(0.0, double.infinity),
                  height: rect.height.clamp(0.0, double.infinity),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: widget.indicatorDecorationBuilder(
                        context,
                        widget.selectedIndex,
                      ),
                    ),
                  ),
                );
              },
            ),
            Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              children: rowChildren,
            ),
          ],
        ),
      ),
    );

    if (widget.scrollable && !widget.expand) {
      return _DesktopHorizontalScroller(
        padding: widget.scrollPadding,
        child: stack,
      );
    }
    if (widget.onDragIndexChanged != null && widget.children.length > 1) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _handleHorizontalDragStart,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        onHorizontalDragCancel: _handleHorizontalDragCancel,
        child: stack,
      );
    }
    return stack;
  }
}

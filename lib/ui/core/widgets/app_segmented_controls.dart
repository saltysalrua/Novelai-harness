import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';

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

  /// 单个胶囊的内边距，默认水平 12，垂直 5
  final EdgeInsetsGeometry itemPadding;

  /// 是否均分满宽排布 (每项等宽拉伸，适合两栏对半等对称场景)，默认 false
  final bool expand;

  /// 默认药丸圆角；导航等场景可复用应用标准小圆角。
  final double radius;

  /// 最小点击高度；触屏导航可设为 48，桌面紧凑控件保持原尺寸。
  final double minHeight;

  const AppSegmentedPillBar({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onValueChanged,
    this.variant = AppPillVariant.solid,
    this.scrollable = false,
    this.spacing = 6.0,
    this.itemPadding = const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    this.expand = false,
    this.radius = AppRadius.pill,
    this.minHeight = 0,
  });

  @override
  State<AppSegmentedPillBar<T>> createState() => _AppSegmentedPillBarState<T>();
}

class _AppSegmentedPillBarState<T> extends State<AppSegmentedPillBar<T>>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;
  late final AnimationController _slideController;
  late final CurvedAnimation _curvedAnimation;

  List<Rect> _itemRects = const [];
  Rect? _fromRect;
  Rect? _toRect;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
    _slideController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.segmentGlide,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _slideController,
      curve: AppMotionCurves.segmentSnap,
    );
    _scheduleMeasure(animate: false);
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

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.onValueChanged == null) return;
    final hitIndex = _hitTestSegmentIndex(details.localPosition);
    if (hitIndex == null || hitIndex >= widget.items.length) return;
    final targetValue = widget.items[hitIndex].value;
    if (targetValue != widget.selectedValue) {
      AppHaptics.selection();
      widget.onValueChanged!(targetValue);
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.onValueChanged != null) {
      AppHaptics.light();
    }
  }

  @override
  void didUpdateWidget(covariant AppSegmentedPillBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length != _itemKeys.length) {
      _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
      _itemRects = const [];
    }

    if (widget.selectedValue != oldWidget.selectedValue) {
      final currentVisualRect = _currentVisualRect();
      _scheduleMeasure(animate: true, fromOverride: currentVisualRect);
    } else if (widget.items.length != oldWidget.items.length ||
        widget.expand != oldWidget.expand ||
        widget.spacing != oldWidget.spacing ||
        widget.variant != oldWidget.variant) {
      _scheduleMeasure(animate: false);
    }
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _slideController.dispose();
    super.dispose();
  }

  Rect? _currentVisualRect() {
    if (_fromRect != null && _toRect != null && _slideController.isAnimating) {
      return Rect.lerp(_fromRect, _toRect, _curvedAnimation.value);
    }
    return _toRect;
  }

  void _scheduleMeasure({required bool animate, Rect? fromOverride}) {
    if (_measureScheduled && !animate) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      _syncIndicator(animate: animate, fromOverride: fromOverride);
    });
  }

  void _syncIndicator({required bool animate, Rect? fromOverride}) {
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

    if (targetRect == null) {
      if (_toRect != null || _fromRect != null || _itemRects.isNotEmpty) {
        setState(() {
          _itemRects = measuredRects;
          _fromRect = null;
          _toRect = null;
        });
      }
      return;
    }

    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final startRect = fromOverride ?? _toRect;

    if (!animate || disableAnimations || startRect == null) {
      _slideController.stop();
      setState(() {
        _itemRects = measuredRects;
        _fromRect = targetRect;
        _toRect = targetRect;
      });
      _slideController.value = 1.0;
      return;
    }

    if (startRect == targetRect) {
      if (measuredRects.length != _itemRects.length) {
        setState(() => _itemRects = measuredRects);
      }
      return;
    }

    setState(() {
      _itemRects = measuredRects;
      _fromRect = startRect;
      _toRect = targetRect;
    });
    _slideController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final hasMeasured =
        _itemRects.length == widget.items.length && _toRect != null;

    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    final selectedItem = selectedIndex >= 0
        ? widget.items[selectedIndex]
        : null;
    final accent = selectedItem?.activeColor ?? colors.primary;
    final activeBackground = selectedItem?.activeColor == null
        ? colors.primaryTint
        : accent.withValues(alpha: 0.12);

    final (Color activeBg, Color activeBorder) = switch (widget.variant) {
      AppPillVariant.solid => (accent, accent),
      AppPillVariant.soft => (activeBackground, accent.withValues(alpha: 0.35)),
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
          widget.items[i],
          _itemKeys[i],
        ),
      ],
    ];

    final Widget stack = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleMeasure(animate: false);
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
                      fillColor: colors.cardBackground,
                      borderColor: colors.borderDefault,
                    ),
                  ),
                ),
              ),
            if (hasMeasured)
              AnimatedBuilder(
                animation: _curvedAnimation,
                builder: (context, _) {
                  final rect = (_fromRect != null && _toRect != null)
                      ? Rect.lerp(_fromRect, _toRect, _curvedAnimation.value)
                      : _toRect;
                  if (rect == null) return const SizedBox.shrink();

                  if (widget.variant == AppPillVariant.underline) {
                    return Positioned(
                      left: rect.left,
                      top: (rect.bottom - 2).clamp(0.0, double.infinity),
                      width: rect.width.clamp(0.0, double.infinity),
                      height: 2,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: activeBorder),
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
                          border: Border.all(color: activeBorder),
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

    if (widget.scrollable) {
      return _DesktopHorizontalScroller(child: stack);
    }

    if (widget.onValueChanged != null && widget.items.length > 1) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        child: stack,
      );
    }

    return stack;
  }

  /// expand 模式下用 Expanded 均分
  Widget _wrapExpanded(
    BuildContext context,
    AppColorsExtension colors,
    bool disableAnimations,
    bool hasMeasured,
    AppSegmentedItem<T> item,
    GlobalKey itemKey,
  ) {
    final pill = _buildPillItem(
      context,
      colors,
      disableAnimations,
      hasMeasured,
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
    AppSegmentedItem<T> item,
    GlobalKey itemKey,
  ) {
    final isSelected = item.value == widget.selectedValue;
    final accent = item.activeColor ?? colors.primary;
    final activeBackground = item.activeColor == null
        ? colors.primaryTint
        : accent.withValues(alpha: 0.12);

    final (Color bg, Color border, Color fg) = switch (widget.variant) {
      AppPillVariant.solid => (
        isSelected ? accent : colors.cardBackground,
        isSelected ? accent : colors.borderDefault,
        isSelected
            ? (item.activeColor == null ? colors.onPrimary : Colors.white)
            : colors.textSecondary,
      ),
      AppPillVariant.soft => (
        isSelected ? activeBackground : colors.cardBackground,
        isSelected ? accent.withValues(alpha: 0.35) : colors.borderDefault,
        isSelected ? accent : colors.textSecondary,
      ),
      AppPillVariant.underline => (
        Colors.transparent,
        isSelected ? accent : Colors.transparent,
        isSelected ? colors.textPrimary : colors.textMuted,
      ),
    };

    final effectiveDuration = disableAnimations
        ? Duration.zero
        : AppMotionDurations.quick;

    Widget pill = AppTactilePressable(
      key: Key('segmented_pill_${item.value}'),
      tier: AppTactileTier.button,
      pressScale: 0.95,
      maxTiltDeg: 5.0,
      hapticTier: AppHapticTier.light,
      enabled: widget.onValueChanged != null,
      focusBorderRadius: BorderRadius.circular(widget.radius),
      onTap: widget.onValueChanged != null
          ? () => widget.onValueChanged!(item.value)
          : null,
      child: Container(
        key: itemKey,
        constraints: BoxConstraints(minHeight: widget.minHeight),
        padding: widget.itemPadding,
        // 测量前后始终保留同等边框占位 (1px 或底部 2px)，避免首帧测得高度含边框、
        // 次帧撤掉 decoration 后 Row 缩窄 2px，导致选中指示器底部描边被横向滚动视口裁掉 1~2px。
        decoration: hasMeasured
            ? BoxDecoration(
                border: widget.variant == AppPillVariant.underline
                    ? const Border(
                        bottom: BorderSide(color: Colors.transparent, width: 2),
                      )
                    : Border.all(color: Colors.transparent),
              )
            : BoxDecoration(
                color: bg,
                borderRadius: widget.variant == AppPillVariant.underline
                    ? null
                    : BorderRadius.circular(widget.radius),
                border: widget.variant == AppPillVariant.underline
                    ? Border(bottom: BorderSide(color: border, width: 2))
                    : Border.all(color: border),
              ),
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
                            : FontWeight.normal,
                        color: currentFg,
                      ),
                    ),
                  )
                else if (item.icon != null)
                  Icon(item.icon, size: 13, color: currentFg),
                if (item.badge) ...[
                  const SizedBox(width: 4),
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
                  const SizedBox(width: 5),
                  AppBadge(
                    label: item.badgeLabel!,
                    shape: AppBadgeShape.pill,
                    fontSize: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    customBackgroundColor: currentFg.withValues(alpha: 0.12),
                    customForegroundColor: currentFg,
                    customBorderColor: currentFg.withValues(alpha: 0.2),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );

    if (item.tooltip != null && item.tooltip!.isNotEmpty) {
      pill = Tooltip(message: item.tooltip!, child: pill);
    }

    return Semantics(selected: isSelected, button: true, child: pill);
  }
}

class _PillSlotsBackgroundPainter extends CustomPainter {
  final List<Rect> rects;
  final double radius;
  final Color fillColor;
  final Color borderColor;

  const _PillSlotsBackgroundPainter({
    required this.rects,
    required this.radius,
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final rect in rects) {
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect.deflate(0.5), borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PillSlotsBackgroundPainter oldDelegate) {
    if (oldDelegate.radius != radius ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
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
  });

  @override
  State<AppSlidingSelectionBar> createState() => _AppSlidingSelectionBarState();
}

class _AppSlidingSelectionBarState extends State<AppSlidingSelectionBar>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;
  late final AnimationController _slideController;
  late CurvedAnimation _curvedAnimation;

  Rect? _fromRect;
  Rect? _toRect;
  bool _measureScheduled = false;
  bool _pendingAnimate = false;
  Rect? _pendingFromOverride;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.children.length, (_) => GlobalKey());
    _slideController = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _slideController,
      curve: widget.curve,
    );
    _scheduleMeasure(animate: false);
  }

  @override
  void didUpdateWidget(covariant AppSlidingSelectionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _slideController.duration = widget.duration;
    }
    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: _slideController,
        curve: widget.curve,
      );
    }
    if (widget.children.length != _itemKeys.length) {
      _itemKeys = List.generate(widget.children.length, (_) => GlobalKey());
    }

    if (widget.selectedIndex != oldWidget.selectedIndex) {
      final currentVisualRect = _currentVisualRect();
      _scheduleMeasure(animate: true, fromOverride: currentVisualRect);
    } else if (widget.children.length != oldWidget.children.length ||
        widget.expand != oldWidget.expand ||
        widget.spacing != oldWidget.spacing) {
      _scheduleMeasure(animate: false);
    }
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _slideController.dispose();
    super.dispose();
  }

  Rect? _currentVisualRect() {
    if (_fromRect != null && _toRect != null && _slideController.isAnimating) {
      return Rect.lerp(_fromRect, _toRect, _curvedAnimation.value);
    }
    return _toRect;
  }

  void _scheduleMeasure({required bool animate, Rect? fromOverride}) {
    if (_measureScheduled) {
      if (animate) {
        _pendingAnimate = true;
        _pendingFromOverride = fromOverride;
      }
      return;
    }
    _measureScheduled = true;
    _pendingAnimate = animate;
    _pendingFromOverride = fromOverride;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shouldAnimate = _pendingAnimate;
      final overrideRect = _pendingFromOverride;
      _measureScheduled = false;
      _pendingAnimate = false;
      _pendingFromOverride = null;
      if (!mounted) return;
      _syncIndicator(animate: shouldAnimate, fromOverride: overrideRect);
    });
  }

  Rect? _measureSelectedRect() {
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

  void _syncIndicator({required bool animate, Rect? fromOverride}) {
    final targetRect = _measureSelectedRect();
    if (targetRect == null) {
      if (_toRect != null || _fromRect != null) {
        setState(() {
          _fromRect = null;
          _toRect = null;
        });
      }
      return;
    }

    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final startRect = fromOverride ?? _toRect;

    if (!animate || disableAnimations || startRect == null) {
      // 布局尺寸微调（如滚动条显隐）若发生在滑动动画进行中，仅修正终点矩形而不掐断动画
      if (!disableAnimations &&
          _slideController.isAnimating &&
          startRect != null) {
        if (_toRect != targetRect) {
          setState(() => _toRect = targetRect);
        }
        return;
      }
      _slideController.stop();
      setState(() {
        _fromRect = targetRect;
        _toRect = targetRect;
      });
      _slideController.value = 1.0;
      return;
    }

    if (startRect == targetRect) return;

    setState(() {
      _fromRect = startRect;
      _toRect = targetRect;
    });
    _slideController.forward(from: 0.0);
  }

  int? _hitTestChildIndex(Offset localPosition) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return null;

    var bestIndex = -1;
    var bestDist = double.infinity;
    for (var i = 0; i < _itemKeys.length; i++) {
      final box = _itemKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topLeft = box.localToGlobal(Offset.zero, ancestor: stackBox);
      final rect = topLeft & box.size;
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

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    final onDrag = widget.onDragIndexChanged;
    if (onDrag == null) return;
    final hitIndex = _hitTestChildIndex(details.localPosition);
    if (hitIndex != null && hitIndex != widget.selectedIndex) {
      AppHaptics.selection();
      onDrag(hitIndex);
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.onDragIndexChanged != null) {
      AppHaptics.light();
    }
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
        _scheduleMeasure(animate: false);
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: _curvedAnimation,
              builder: (context, _) {
                final rect = (_fromRect != null && _toRect != null)
                    ? Rect.lerp(_fromRect, _toRect, _curvedAnimation.value)
                    : _toRect;
                if (rect == null) return const SizedBox.shrink();

                return Positioned(
                  left: rect.left,
                  top: rect.top,
                  width: rect.width.clamp(0.0, double.infinity),
                  height: rect.height.clamp(0.0, double.infinity),
                  child: IgnorePointer(
                    child: Container(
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
      return _DesktopHorizontalScroller(child: stack);
    }
    if (widget.onDragIndexChanged != null && widget.children.length > 1) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        child: stack,
      );
    }
    return stack;
  }
}

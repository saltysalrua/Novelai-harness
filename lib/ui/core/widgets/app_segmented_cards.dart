part of 'app_segmented_controls.dart';

/// 统一水平圆角矩形分段单选条 (AppSegmentedCardBar)
///
/// 核心职责：
/// 覆盖横向选项切换、模式选择与标签页切换场景，外层以柔和灰底圆角矩形 (`AppRadius.md`)
/// 作为轨道容器包裹所有选项，选中项指示器在轨道内以弹性滑动 (`AppMotionCurves.bounce`)
/// 跟随切换，未选中项透明融入灰底轨道。
class AppSegmentedCardBar<T> extends StatelessWidget {
  /// 分段项列表
  final List<AppSegmentedItem<T>> items;

  /// 当前选中的值
  final T? selectedValue;

  /// 选中值改变回调
  final ValueChanged<T>? onValueChanged;

  /// 是否允许横向滚动 (项较多时适用)，默认 false
  final bool scrollable;

  /// 选项之间的水平间距，默认 3.0
  final double spacing;

  /// 轨道容器内边距，默认全向 [AppSpacing.xxs] (2.0)
  final EdgeInsetsGeometry trackPadding;

  /// 单个选项的内边距，默认水平 12，垂直 6
  final EdgeInsetsGeometry itemPadding;

  /// 是否均分满宽排布 (每项等宽拉伸)，默认 false
  final bool expand;

  /// 外层轨道圆角大小，默认 [AppRadius.md] (8.0)；内层选项自动按同心圆角收敛
  final double radius;

  /// 最小点击高度，默认 32.0 (配合 2px 轨道内边距总高 36px，与表单控件齐平)
  final double minHeight;

  /// 文字字号，默认 13.0
  final double fontSize;

  /// 图标尺寸，默认 14.0
  final double iconSize;

  /// 是否在未指定 [AppSegmentedItem.activeColor] 时，为选中项图标叠加主题主色高亮
  final bool highlightSelectedIcon;

  /// 是否允许交互；为 false 时呈现视觉禁用态且屏蔽点击
  final bool enabled;

  /// 是否启用轨道内横向拖拽切换档位；当外层容器自带全区域滑动切页手势时应关闭以免竞技场冲突
  final bool enableDragSwitch;

  const AppSegmentedCardBar({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onValueChanged,
    this.scrollable = false,
    this.spacing = 3.0,
    this.trackPadding = const EdgeInsets.all(AppSpacing.xxs),
    this.itemPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.xsSm,
    ),
    this.expand = false,
    this.radius = AppRadius.md,
    this.minHeight = 32.0,
    this.fontSize = 13.0,
    this.iconSize = 14.0,
    this.highlightSelectedIcon = false,
    this.enabled = true,
    this.enableDragSwitch = true,
  });

  bool get _isInteractive => enabled && onValueChanged != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final innerRadius = (radius - 2).clamp(2.0, radius);
    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final selectedIndex = items.indexWhere(
      (item) => item.value == selectedValue,
    );

    final Widget bar = Container(
      padding: trackPadding,
      decoration: BoxDecoration(
        color: colors.mutedBackground,
        borderRadius: BorderRadius.circular(radius),
        border: context.surfaceBorder,
        boxShadow: context.shadowControl,
      ),
      child: AppSlidingSelectionBar(
        selectedIndex: selectedIndex,
        spacing: spacing,
        expand: expand,
        scrollable: scrollable,
        onDragIndexChanged: (_isInteractive && enableDragSwitch)
            ? (index) {
                if (index >= 0 && index < items.length) {
                  onValueChanged?.call(items[index].value);
                }
              }
            : null,
        indicatorDecorationBuilder: (context, index) {
          final item = (index >= 0 && index < items.length)
              ? items[index]
              : null;
          final accent = item?.activeColor ?? colors.primary;
          final selectedBg = item?.activeColor != null
              ? context.tintSurface(
                  accent,
                  alpha: AppOpacity.selectedHoverTint,
                  surface: colors.mutedBackground,
                )
              : (isDark
                    ? context.flattenOn(
                        AppChromeColors.overlayGlassHighlight,
                        colors.mutedBackground,
                      )
                    : colors.cardBackground);

          return BoxDecoration(
            color: selectedBg,
            borderRadius: BorderRadius.circular(innerRadius),
            border: item?.activeColor == null ? context.surfaceBorder : null,
            boxShadow: item?.activeColor == null
                ? context.shadowSegmentedThumb
                : null,
          );
        },
        children: [
          for (final item in items)
            _SegmentedCardItem<T>(
              colors: colors,
              isDark: isDark,
              innerRadius: innerRadius,
              disableAnimations: disableAnimations,
              item: item,
              isSelected: item.value == selectedValue,
              interactive: _isInteractive,
              minHeight: minHeight,
              itemPadding: itemPadding,
              expand: expand,
              fontSize: fontSize,
              iconSize: iconSize,
              highlightSelectedIcon: highlightSelectedIcon,
              onTap: _isInteractive
                  ? () => onValueChanged?.call(item.value)
                  : null,
            ),
        ],
      ),
    );

    // 非 expand 模式下用 Align 放松父级紧宽度约束 (如 Column(crossAxisAlignment: stretch))，
    // 防止浅底轨道被拉满整行而在选项右侧露出大片空白轨道。
    final Widget fittedBar = expand
        ? bar
        : Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1.0,
            child: bar,
          );

    if (_isInteractive) return fittedBar;
    return Opacity(opacity: AppOpacity.mutedHover, child: fittedBar);
  }
}

class _SegmentedCardItem<T> extends StatefulWidget {
  final AppColorsExtension colors;
  final bool isDark;
  final double innerRadius;
  final bool disableAnimations;
  final AppSegmentedItem<T> item;
  final bool isSelected;
  final bool interactive;
  final double minHeight;
  final EdgeInsetsGeometry itemPadding;
  final bool expand;
  final double fontSize;
  final double iconSize;
  final bool highlightSelectedIcon;
  final VoidCallback? onTap;

  const _SegmentedCardItem({
    required this.colors,
    required this.isDark,
    required this.innerRadius,
    required this.disableAnimations,
    required this.item,
    required this.isSelected,
    required this.interactive,
    required this.minHeight,
    required this.itemPadding,
    required this.expand,
    required this.fontSize,
    required this.iconSize,
    required this.highlightSelectedIcon,
    required this.onTap,
  });

  @override
  State<_SegmentedCardItem<T>> createState() => _SegmentedCardItemState<T>();
}

class _SegmentedCardItemState<T> extends State<_SegmentedCardItem<T>> {
  bool _isHovered = false;

  @override
  void didUpdateWidget(covariant _SegmentedCardItem<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.interactive || widget.isSelected) && _isHovered) {
      _isHovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final item = widget.item;
    final isSelected = widget.isSelected;
    final interactive = widget.interactive;
    final showHover = interactive && !isSelected && _isHovered;
    final accent = item.activeColor ?? colors.primary;
    final unselectedFg = showHover ? colors.textPrimary : colors.textSecondary;
    final selectedFg = item.activeColor != null ? accent : colors.textPrimary;
    final selectedIconFg =
        (widget.highlightSelectedIcon && item.activeColor == null)
        ? colors.primary
        : selectedFg;
    final colorDuration = widget.disableAnimations
        ? Duration.zero
        : AppMotionDurations.quick;
    final hoverBg = widget.isDark
        ? AppChromeColors.white.withValues(alpha: AppOpacity.hoverSubtleDark)
        : colors.cardBackground.withValues(alpha: AppOpacity.mutedFill);

    Widget card = AppTactilePressable(
      key: item.key ?? Key('segmented_card_${item.value}'),
      tier: AppTactileTier.button,
      pressScale: 0.96,
      maxTiltDeg: 5.0,
      hapticTier: AppHapticTier.light,
      enabled: interactive,
      focusBorderRadius: BorderRadius.circular(widget.innerRadius),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: colorDuration,
        curve: AppMotionCurves.smoothOut,
        constraints: BoxConstraints(minHeight: widget.minHeight),
        padding: widget.itemPadding,
        decoration: BoxDecoration(
          // 保持同色相零透明起点，避免与 Colors.transparent (透明黑) 插值产生发灰闪烁
          color: showHover ? hoverBg : hoverBg.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(widget.innerRadius),
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: isSelected ? 1.0 : 0.0),
          duration: colorDuration,
          curve: AppMotionCurves.smoothOut,
          builder: (context, t, _) {
            final fg = Color.lerp(unselectedFg, selectedFg, t) ?? selectedFg;
            final iconFg =
                Color.lerp(unselectedFg, selectedIconFg, t) ?? selectedIconFg;
            return Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (item.label.isNotEmpty)
                  Flexible(
                    child: AppIconLabel(
                      leading: item.icon != null
                          ? Icon(
                              item.icon,
                              size: widget.iconSize,
                              color: iconFg,
                            )
                          : null,
                      label: item.label,
                      minLabelWidth: widget.expand
                          ? null
                          : AppIconLabel.measureMaxTextWidth(
                              context,
                              labels: <String>[item.label],
                              style: TextStyle(
                                fontSize: widget.fontSize,
                                height: 1.2,
                              ),
                              maxFontWeight: FontWeight.w600,
                            ),
                      gap: 5,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        // 字重瞬时切换，避免 AnimatedDefaultTextStyle 插值导致旧项在滑块离开后仍停留在加粗态
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  )
                else if (item.icon != null)
                  Icon(item.icon, size: widget.iconSize, color: iconFg),
                if (item.badge) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Color.lerp(accent, fg, t) ?? accent,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xsSm,
                      vertical: AppSpacing.xxs / 2,
                    ),
                    customBackgroundColor: fg.withValues(
                      alpha: AppOpacity.tintMedium,
                    ),
                    customForegroundColor: fg,
                    customBorderColor: fg.withValues(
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

    if (interactive) {
      card = MouseRegion(
        onEnter: (_) {
          if (!isSelected && !_isHovered) {
            setState(() => _isHovered = true);
          }
        },
        onExit: (_) {
          if (_isHovered) {
            setState(() => _isHovered = false);
          }
        },
        child: card,
      );
    }

    if (item.tooltip != null && item.tooltip!.isNotEmpty) {
      card = AppTooltip(message: item.tooltip!, child: card);
    }

    return Semantics(
      selected: isSelected,
      enabled: interactive,
      button: true,
      child: card,
    );
  }
}

/// 统一带标题与副标题的双行模式卡片 (AppOptionCard)
///
/// 代码证据出处：
/// - `inpaint_page.dart:109-141 & 450-493` (_buildModeOption 原图/生成背景/纯透明模式选择卡片)
///
/// 核心职责：
/// 统一标题+副标题双行布局的选项卡片，规范选中微蓝底 (10% tint)、蓝细边框、
/// 悬停高亮与平滑过渡，同时尊重系统减弱动画设置。
class AppOptionCard<T> extends StatefulWidget {
  /// 选项值
  final T value;

  /// 是否选中
  final bool isSelected;

  /// 主标题
  final String title;

  /// 副标题 / 详细说明文字 (可选)
  final String? subtitle;

  /// 选项前缀图标 (可选)
  final IconData? icon;

  /// 点击回调
  final VoidCallback? onTap;

  /// 选中值改变回调 (提供时可传入当前项的 value)
  final ValueChanged<T>? onSelected;

  /// 圆角大小，默认 [AppRadius.md] (8.0)
  final double radius;

  /// 内边距，默认水平 10，垂直 8
  final EdgeInsetsGeometry padding;

  const AppOptionCard({
    super.key,
    required this.value,
    required this.isSelected,
    required this.title,
    this.subtitle,
    this.icon,
    this.onTap,
    this.onSelected,
    this.radius = AppRadius.md,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.sm,
    ),
  });

  @override
  State<AppOptionCard<T>> createState() => _AppOptionCardState<T>();
}

class _AppOptionCardState<T> extends State<AppOptionCard<T>> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final controlBase = AppSurfaceToneScope.controlFillOf(context);
    final fallbackBorder = context.surfaceBorderColor;
    final cardRadius = BorderRadius.circular(widget.radius);

    final bgColor = widget.isSelected
        ? (_isHovered
              ? context.tintSurface(
                  colors.primary,
                  alpha: AppOpacity.tintStrong,
                  surface: surfaceBase,
                )
              : context.flattenOn(colors.primaryTint, surfaceBase))
        : (_isHovered ? context.controlHoverOver(controlBase) : controlBase);
    // 遵循全站「默认靠阴影，关闭阴影用描边」：
    // - 开启阴影时：未选态无框色阶 + 轻阴影，选中态为纯净品牌淡彩色块 (无粗硬框)
    // - 关闭阴影时：未选态回落 1px 中性描边，选中态回落 1px 柔和主色描边
    final Color? borderColor = fallbackBorder != null
        ? (widget.isSelected
              ? colors.primary.withValues(alpha: AppOpacity.borderActive)
              : (_isHovered ? colors.borderHover : fallbackBorder))
        : null;
    final titleColor = widget.isSelected ? colors.primary : colors.textPrimary;
    final subtitleColor = widget.isSelected
        ? colors.primary.withValues(alpha: AppOpacity.mutedHoverStrong)
        : colors.textSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AppTactilePressable(
        tier: AppTactileTier.card,
        pressScale: 0.95,
        maxTiltDeg: 8.0,
        hapticTier: AppHapticTier.light,
        focusBorderRadius: cardRadius,
        semanticContainer: true,
        semanticButton: true,
        semanticSelected: widget.isSelected,
        onTap: () {
          widget.onTap?.call();
          widget.onSelected?.call(widget.value);
        },
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotionCurves.smoothOut,
          padding: widget.padding,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: cardRadius,
            boxShadow: widget.isSelected
                ? const <BoxShadow>[]
                : (_isHovered ? context.shadowSubtle : context.shadowControl),
          ),
          foregroundDecoration: borderColor != null
              ? BoxDecoration(
                  borderRadius: cardRadius,
                  border: Border.all(color: borderColor),
                )
              : null,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: titleColor),
            duration: duration,
            curve: AppMotionCurves.smoothOut,
            builder: (context, animatedTitle, _) {
              final currentTitle = animatedTitle ?? titleColor;
              final currentSubtitle = widget.isSelected
                  ? currentTitle.withValues(alpha: AppOpacity.mutedHoverStrong)
                  : subtitleColor;
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 18, color: currentTitle),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  // Flexible 防溢出：字体回退 (测试环境 Ahem 等宽字形) 或超长文案时
                  // 允许文本列收缩换行，而不是把 Row 撑爆
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: widget.isSelected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: currentTitle,
                          ),
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            widget.subtitle!,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 11,
                              color: currentSubtitle,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 跨平台横向滚动包装：在桌面端同时支持鼠标左键拖拽与垂直滚轮横向滑动，
/// 在移动端保留原生触控惯性滚动，并在垂直方向与未溢出首尾端放开阴影裁剪区，
/// 防止胶囊多层投影被横向滚动视口边缘硬切。
class _DesktopHorizontalScroller extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const _DesktopHorizontalScroller({required this.child, this.padding});

  @override
  State<_DesktopHorizontalScroller> createState() =>
      _DesktopHorizontalScrollerState();
}

class _DesktopHorizontalScrollerState
    extends State<_DesktopHorizontalScroller> {
  static const Set<PointerDeviceKind> _allDragDevices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };
  static const double _verticalShadowBleed = 16.0;
  static const double _horizontalEdgeShadowBleed = 10.0;

  final ScrollController _controller = ScrollController();
  final ValueNotifier<int> _edgeBleedMask = ValueNotifier<int>(3);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateEdgeBleedMask);
  }

  @override
  void dispose() {
    _controller.removeListener(_updateEdgeBleedMask);
    _controller.dispose();
    _edgeBleedMask.dispose();
    super.dispose();
  }

  void _updateEdgeBleedMask() {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final atStart = pos.pixels <= 0.5;
    final atEnd =
        pos.maxScrollExtent <= 0.0 || pos.pixels >= pos.maxScrollExtent - 0.5;
    final nextMask = (atStart ? 1 : 0) | (atEnd ? 2 : 0);
    if (_edgeBleedMask.value != nextMask) {
      _edgeBleedMask.value = nextMask;
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    if (pos.maxScrollExtent <= 0) return;

    final delta = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;

    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() < 0.5) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!_controller.hasClients) return;
      _controller.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context)
        .copyWith(scrollbars: false, dragDevices: _allDragDevices);
    final resolvedPadding = widget.padding?.resolve(Directionality.of(context));
    final hasHorizontalInset =
        resolvedPadding != null &&
        (resolvedPadding.left > 0 || resolvedPadding.right > 0);
    final scroller = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _updateEdgeBleedMask();
        return false;
      },
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: widget.padding ?? EdgeInsets.zero,
        child: widget.child,
      ),
    );
    return Listener(
      onPointerSignal: _handlePointerSignal,
      child: ScrollConfiguration(
        behavior: behavior,
        child: hasHorizontalInset
            ? ClipRect(
                clipper: const _HorizontalScrollShadowClipper(
                  verticalBleed: _verticalShadowBleed,
                  leftBleed: 0.0,
                  rightBleed: 0.0,
                ),
                child: scroller,
              )
            : ValueListenableBuilder<int>(
                valueListenable: _edgeBleedMask,
                child: scroller,
                builder: (context, mask, cachedScroller) => ClipRect(
                  clipper: _HorizontalScrollShadowClipper(
                    verticalBleed: _verticalShadowBleed,
                    leftBleed: (mask & 1) != 0
                        ? _horizontalEdgeShadowBleed
                        : 0.0,
                    rightBleed: (mask & 2) != 0
                        ? _horizontalEdgeShadowBleed
                        : 0.0,
                  ),
                  child: cachedScroller,
                ),
              ),
      ),
    );
  }
}

/// 仅裁剪横向滚动视口左右溢出内容，上下方向（及未溢出首尾端）保留阴影扩散空间。
class _HorizontalScrollShadowClipper extends CustomClipper<Rect> {
  final double verticalBleed;
  final double leftBleed;
  final double rightBleed;

  const _HorizontalScrollShadowClipper({
    required this.verticalBleed,
    required this.leftBleed,
    required this.rightBleed,
  });

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -leftBleed,
    -verticalBleed,
    size.width + rightBleed,
    size.height + verticalBleed,
  );

  @override
  bool shouldReclip(covariant _HorizontalScrollShadowClipper oldClipper) =>
      oldClipper.verticalBleed != verticalBleed ||
      oldClipper.leftBleed != leftBleed ||
      oldClipper.rightBleed != rightBleed;
}

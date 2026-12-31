import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';

/// 统一标准卡片外壳与选区包装器 (Standard Card Shell)
///
/// 代码证据出处：
/// - `prompt_editor_card.dart:106-115` (主提示词输入卡片外框)
/// - `fixed_affixes_panel.dart:28-35` (前置/后置固定词缀卡片)
/// - `prompt_combo_card.dart:124-138` (词组合卡片外框，带选中高亮)
/// - `character_card_item.dart:158-168` (多角色卡片外框)
/// - `model_card.dart:68-76` (LLM 供应商模型卡)
/// - `skill_card.dart:90-100` 与 `tool_card.dart:95-105` (技能/工具卡)
/// - `inline_agent_question_card.dart:82-95` (智能体提问卡片)
///
/// 核心职责：
/// 统一卡片容器的白底/深底背景、统一 12px 大圆角、细边框与选中态高亮边框，
/// 支持可选悬浮阴影与点击/右击手势，消灭全工程手写 `BoxDecoration`。
class AppCard extends StatefulWidget {
  /// 卡片内主体内容
  final Widget child;

  /// 是否处于选中高亮态
  final bool isSelected;

  /// 点击回调；提供时具有鼠标手势与 Hover 悬停边框高亮
  final VoidCallback? onTap;

  /// 右键/长按菜单回调，坐标为指针全局位置。
  final ValueChanged<Offset>? onContextMenu;

  /// 卡片内边距，默认为空 (由子组件或业务决定)
  final EdgeInsetsGeometry? padding;

  /// 卡片外边距，默认为空
  final EdgeInsetsGeometry? margin;

  /// 圆角大小，默认 [AppRadius.lg] (12px)
  final double radius;

  /// 自定义背景色；未指定时默认使用 [AppColorsExtension.cardBackground]
  final Color? backgroundColor;

  /// 选中时的自定义背景色
  final Color? selectedBackgroundColor;

  /// 自定义边框颜色；未指定时默认使用 [AppColorsExtension.borderDefault]
  final Color? borderColor;

  /// 选中时的边框颜色；未指定时默认使用 [AppColorsExtension.primary]
  final Color? selectedBorderColor;

  /// 默认未选状态的边框粗细，默认 0.0 (无框色阶 + 阴影，关闭阴影时自动回落 1px 描边)
  final double borderWidth;

  /// 选中状态的边框粗细；为 null 时无框卡片开启阴影零硬框 (靠淡彩色块表达选中)、
  /// 关闭阴影回落 1.0px 柔和主题边，显式描边卡片默认 1.5px
  final double? selectedBorderWidth;

  /// 是否启用微投影质感 (如悬浮浮起态)，默认 false
  final bool elevated;

  /// 剪裁模式，默认 [Clip.antiAlias] 保证子组件圆角不溢出
  final Clip clipBehavior;

  const AppCard({
    super.key,
    required this.child,
    this.isSelected = false,
    this.onTap,
    this.onContextMenu,
    this.padding,
    this.margin,
    this.radius = AppRadius.lg,
    this.backgroundColor,
    this.selectedBackgroundColor,
    this.borderColor,
    this.selectedBorderColor,
    this.borderWidth = 0.0,
    this.selectedBorderWidth,
    this.elevated = false,
    this.clipBehavior = Clip.antiAlias,
  });

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> with WidgetsBindingObserver {
  bool _isHovered = false;
  bool _observingLifecycle = false;
  ScrollPosition? _scrollPosition;

  bool get _isInteractive =>
      widget.onTap != null || widget.onContextMenu != null;

  void _attachHoverObservers() {
    if (!_observingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
    }
    final next = Scrollable.maybeOf(context)?.position;
    if (!identical(_scrollPosition, next)) {
      _scrollPosition?.isScrollingNotifier.removeListener(_handleScrollState);
      _scrollPosition = next;
      _scrollPosition?.isScrollingNotifier.addListener(_handleScrollState);
    }
  }

  void _detachHoverObservers() {
    if (_scrollPosition != null) {
      _scrollPosition!.isScrollingNotifier.removeListener(_handleScrollState);
      _scrollPosition = null;
    }
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
  }

  void _setHovered(bool hovered) {
    if (_isHovered == hovered) return;
    if (hovered) {
      _attachHoverObservers();
    } else {
      _detachHoverObservers();
    }
    if (mounted) {
      setState(() => _isHovered = hovered);
    } else {
      _isHovered = hovered;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isHovered) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (!tickerEnabled || !routeCurrent) {
      _detachHoverObservers();
      _isHovered = false;
    } else {
      _attachHoverObservers();
    }
  }

  @override
  void didUpdateWidget(covariant AppCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isInteractive && _isHovered) {
      _detachHoverObservers();
      _isHovered = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _isHovered) {
      _setHovered(false);
    }
  }

  void _handleScrollState() {
    if ((_scrollPosition?.isScrollingNotifier.value ?? false) && _isHovered) {
      _setHovered(false);
    }
  }

  @override
  void dispose() {
    _detachHoverObservers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isInteractive = _isInteractive;

    final isDark = context.isDarkMode;
    final isBorderlessBase = widget.borderWidth <= 0;
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final defaultBg = isBorderlessBase
        ? AppSurfaceToneScope.controlFillOf(context)
        : colors.cardBackground;
    final defaultSelectedBg = isBorderlessBase
        ? context.flattenOn(colors.primaryTint, surfaceBase)
        : colors.cardBackground;
    final rawBgColor = widget.isSelected
        ? (widget.selectedBackgroundColor ?? defaultSelectedBg)
        : (widget.backgroundColor ?? defaultBg);
    // 半透明背景色先与承载面合成为实色，避免 BoxShadow 透过卡片本体显露成灰黑残影
    final baseBgColor = context.flattenOn(rawBgColor, surfaceBase);

    final fallbackBorder = context.flatFallbackBorderColor;
    final double resolvedBorderWidth = widget.isSelected
        ? (widget.selectedBorderWidth ??
              (isBorderlessBase ? (fallbackBorder != null ? 1.0 : 0.0) : 1.5))
        : widget.borderWidth;

    final isBorderlessHovered = isBorderlessBase && _isHovered && isInteractive;
    final bgColor = isBorderlessHovered
        ? context.neutralHoverOver(baseBgColor)
        : baseBgColor;

    final flatBorderColor = resolvedBorderWidth <= 0 && fallbackBorder != null
        ? (_isHovered && isInteractive ? colors.borderHover : fallbackBorder)
        : null;

    final resolvedBorderColor = widget.isSelected
        ? (widget.selectedBorderColor ??
              (isBorderlessBase
                  ? colors.primary.withValues(alpha: AppOpacity.borderActive)
                  : colors.primary))
        : (_isHovered && isInteractive
              ? colors.borderHover
              : (widget.borderColor ?? colors.borderDefault));

    List<BoxShadow>? shadows;
    if (isBorderlessBase) {
      if (widget.isSelected &&
          resolvedBorderWidth <= 0 &&
          !widget.elevated &&
          widget.selectedBackgroundColor == null) {
        shadows = const <BoxShadow>[];
      } else {
        shadows = widget.elevated
            ? context.shadowElevated
            : (isBorderlessHovered
                  ? context.shadowSurfaceHover
                  : context.shadowSurface);
      }
    } else if (widget.elevated) {
      shadows = context.shadowSubtle;
    } else if (!isDark && _isHovered && isInteractive) {
      shadows = context.shadowSubtle;
    }

    final borderRadius = BorderRadius.circular(widget.radius);
    final surfaceTone = baseBgColor == colors.elevatedBackground
        ? AppSurfaceTone.elevated
        : AppSurfaceTone.card;
    Widget inner = AppSurfaceToneScope(
      tone: surfaceTone,
      child: widget.padding != null
          ? Padding(padding: widget.padding!, child: widget.child)
          : widget.child,
    );
    if (widget.clipBehavior != Clip.none) {
      // 使用 ClipRRect 生成 ClipRRectLayer，避免 Container(clipBehavior) 触发开销更高的 ClipPathLayer
      final clipInset = isBorderlessBase ? 0.0 : resolvedBorderWidth;
      inner = ClipRRect(
        borderRadius: BorderRadius.circular(
          (widget.radius - clipInset).clamp(0.0, widget.radius),
        ),
        clipBehavior: widget.clipBehavior,
        child: inner,
      );
    }

    // 无框卡片的选中高亮与扁平兜底描边统一走 foregroundDecoration，避免在 0px 与 1.5px
    // 之间切换时 AnimatedContainer 改变内部 border padding 引起内容收缩抖动。
    final BoxBorder? foregroundBorder = isBorderlessBase
        ? (resolvedBorderWidth > 0
              ? Border.all(
                  color: resolvedBorderColor,
                  width: resolvedBorderWidth,
                )
              : (flatBorderColor != null
                    ? Border.all(color: flatBorderColor, width: 1.0)
                    : null))
        : null;

    Widget content = AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: borderRadius,
        border: !isBorderlessBase && resolvedBorderWidth > 0
            ? Border.all(color: resolvedBorderColor, width: resolvedBorderWidth)
            : null,
        boxShadow: shadows ?? const <BoxShadow>[],
      ),
      foregroundDecoration: foregroundBorder != null
          ? BoxDecoration(borderRadius: borderRadius, border: foregroundBorder)
          : null,
      child: inner,
    );

    content = MouseRegion(
      cursor: isInteractive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: isInteractive ? (_) => _setHovered(true) : null,
      onExit: (_) => _setHovered(false),
      child: AppContextMenuRegion(
        onShow: widget.onContextMenu,
        child: AppTactilePressable(
          tier: AppTactileTier.card,
          hapticTier: AppHapticTier.light,
          enabled: widget.onTap != null,
          focusBorderRadius: borderRadius,
          semanticButton: widget.onTap != null ? true : null,
          semanticSelected: widget.onTap != null ? widget.isSelected : null,
          onTap: widget.onTap,
          child: content,
        ),
      ),
    );

    if (widget.margin != null) {
      content = Padding(padding: widget.margin!, child: content);
    }

    return content;
  }
}

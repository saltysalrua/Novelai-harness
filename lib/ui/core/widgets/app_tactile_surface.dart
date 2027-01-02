import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';

typedef AppTactileSurfaceBuilder = Widget Function(
  BuildContext context,
  bool isHovered,
);

/// 轻量级悬停感知触感表面包装器（组合 [MouseRegion] + [AppTactilePressable]）
///
/// 核心职责：
/// - 为无状态按钮、列表行、胶囊、弹窗选项与卡片提供瞬时桌面端悬停反馈（与 [AppNavTile]
///   一致的零动画瞬切，避免鼠标快速扫过密集列表时连环闪烁）；
/// - 统一透传 [AppTactilePressable] 的按压深度、3D 倾斜、弹簧回正、分级触感、
///   `AppMotion.shouldReduceMotion` 降级与键盘焦点环；
/// - 保持最小表面语义，不与 [AppCard]、[AppNavTile] 或 [AppToolChip] 职责重叠。
class AppTactileSurface extends StatefulWidget {
  final Widget? child;
  final AppTactileSurfaceBuilder? builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHoverChanged;

  /// 触感层级预设，缺省为 [AppTactileTier.button]
  final AppTactileTier tier;

  /// 覆盖层级的按压缩放比例
  final double? pressScale;

  /// 覆盖层级的最大 3D 倾斜角度（度）；传 `0.0` 可禁用倾斜
  final double? maxTiltDeg;

  /// 覆盖层级的触感反馈档位
  final AppHapticTier? hapticTier;

  /// 是否启用交互
  final bool enabled;

  /// 表面圆角，同时作为 [focusBorderRadius] 的缺省值
  final BorderRadius? borderRadius;

  /// 键盘焦点环圆角（缺省复用 [borderRadius] 或 [AppRadius.md]）
  final BorderRadius? focusBorderRadius;

  /// 常态背景色（缺省透明）
  final Color? backgroundColor;

  /// 悬停态背景色（缺省使用 60% 透明度的 [AppColorsExtension.mutedBackground]）
  final Color? hoverColor;

  /// 常态边框色
  final Color? borderColor;

  /// 悬停态边框色（缺省沿用 [borderColor]）
  final Color? hoverBorderColor;

  /// 边框宽度，默认 1.0
  final double borderWidth;

  /// 常态阴影 (无边框触感卡片/胶囊可用多层阴影替代描边)
  final List<BoxShadow>? boxShadow;

  /// 悬停态阴影 (缺省沿用 [boxShadow])
  final List<BoxShadow>? hoverBoxShadow;

  /// 内部内边距
  final EdgeInsetsGeometry? padding;

  /// 子节点对齐方式
  final AlignmentGeometry? alignment;

  /// 可选固定宽度
  final double? width;

  /// 可选固定高度
  final double? height;

  /// 可选尺寸约束
  final BoxConstraints? constraints;

  /// 裁剪模式，默认 [Clip.none]
  final Clip clipBehavior;

  /// 鼠标指针样式
  final MouseCursor? cursor;

  /// 命中测试行为
  final HitTestBehavior hitTestBehavior;

  /// 可选外部焦点节点
  final FocusNode? focusNode;

  /// 是否自动获取焦点
  final bool autofocus;

  /// 焦点状态变化回调
  final ValueChanged<bool>? onFocusChange;

  /// 无障碍语义透传参数
  final String? semanticLabel;
  final String? semanticHint;
  final String? semanticValue;
  final bool? semanticButton;
  final bool? semanticSelected;
  final bool? semanticExpanded;
  final bool? semanticToggled;
  final bool semanticContainer;
  final bool excludeSemantics;

  const AppTactileSurface({
    super.key,
    this.child,
    this.builder,
    this.onTap,
    this.onLongPress,
    this.onHoverChanged,
    this.tier = AppTactileTier.button,
    this.pressScale,
    this.maxTiltDeg,
    this.hapticTier,
    this.enabled = true,
    this.borderRadius,
    this.focusBorderRadius,
    this.backgroundColor,
    this.hoverColor,
    this.borderColor,
    this.hoverBorderColor,
    this.borderWidth = 1.0,
    this.boxShadow,
    this.hoverBoxShadow,
    this.padding,
    this.alignment,
    this.width,
    this.height,
    this.constraints,
    this.clipBehavior = Clip.none,
    this.cursor,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.semanticLabel,
    this.semanticHint,
    this.semanticValue,
    this.semanticButton,
    this.semanticSelected,
    this.semanticExpanded,
    this.semanticToggled,
    this.semanticContainer = false,
    this.excludeSemantics = false,
  }) : assert(
         (child != null) != (builder != null),
         'Provide either child or builder, not both.',
       );

  @override
  State<AppTactileSurface> createState() => _AppTactileSurfaceState();
}

class _AppTactileSurfaceState extends State<AppTactileSurface> {
  bool _isHovered = false;

  bool get _isInteractive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _setHovered(bool hovered) {
    if (_isHovered == hovered) return;
    setState(() => _isHovered = hovered);
    widget.onHoverChanged?.call(hovered);
  }

  @override
  void didUpdateWidget(covariant AppTactileSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isInteractive && _isHovered) {
      _isHovered = false;
      if (widget.onHoverChanged != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _isHovered) return;
          widget.onHoverChanged?.call(false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInteractive = _isInteractive;
    final hovered = _isHovered && isInteractive;
    final resolvedRadius =
        widget.borderRadius ?? BorderRadius.circular(AppRadius.md);
    final resolvedFocusRadius = widget.focusBorderRadius ?? resolvedRadius;

    final hasBaseBg =
        widget.backgroundColor != null && widget.backgroundColor!.a > 0;
    final effectiveHoverColor =
        widget.hoverColor ??
        (hasBaseBg
            ? context.controlHoverOver(widget.backgroundColor!)
            : context.ghostHoverColor);
    final effectiveBg = hovered ? effectiveHoverColor : widget.backgroundColor;
    final hasVisibleBg = effectiveBg != null && effectiveBg.a > 0;

    final hasBorder =
        widget.borderColor != null || widget.hoverBorderColor != null;
    final effectiveBorderColor = hovered
        ? (widget.hoverBorderColor ?? widget.borderColor)
        : widget.borderColor;

    final effectiveShadows = hovered
        ? (widget.hoverBoxShadow ?? widget.boxShadow)
        : widget.boxShadow;
    final hasShadows =
        hasVisibleBg && effectiveShadows != null && effectiveShadows.isNotEmpty;
    // 带阴影表面必须先合成为 100% 不透明实色，防止底部阴影透过半透明背景显露成脏灰底
    final resolvedBg = hasShadows
        ? context.flattenOn(
            effectiveBg,
            AppSurfaceToneScope.surfaceColorOf(context),
          )
        : effectiveBg;

    final hasDecoration =
        hasVisibleBg ||
        hasBorder ||
        hasShadows ||
        widget.clipBehavior != Clip.none;
    final inner = widget.builder?.call(context, hovered) ?? widget.child!;

    // 始终保留非空 decoration，避免悬停态在 null 与 BoxDecoration 间切换时
    // Container 动态增删 DecoratedBox 节点，导致内部有状态子树（如 AppSuccessCheck）
    // 被卸载重挂载而意外重播入场动画。
    final surface = Container(
      width: widget.width,
      height: widget.height,
      constraints: widget.constraints,
      padding: widget.padding,
      alignment: widget.alignment,
      clipBehavior: widget.clipBehavior,
      decoration: hasDecoration
          ? BoxDecoration(
              color: hasVisibleBg ? resolvedBg : null,
              borderRadius: resolvedRadius,
              border: hasBorder
                  ? Border.all(
                      color: effectiveBorderColor ?? Colors.transparent,
                      width: widget.borderWidth,
                    )
                  : null,
              boxShadow: hasShadows ? effectiveShadows : null,
            )
          : const BoxDecoration(),
      child: inner,
    );

    return MouseRegion(
      cursor: MouseCursor.defer,
      onEnter: isInteractive ? (_) => _setHovered(true) : null,
      onExit: _isHovered ? (_) => _setHovered(false) : null,
      child: AppTactilePressable(
        tier: widget.tier,
        pressScale: widget.pressScale,
        maxTiltDeg: widget.maxTiltDeg,
        hapticTier: widget.hapticTier,
        enabled: widget.enabled,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        cursor: widget.cursor,
        hitTestBehavior: widget.hitTestBehavior,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onFocusChange: widget.onFocusChange,
        focusBorderRadius: resolvedFocusRadius,
        semanticLabel: widget.semanticLabel,
        semanticHint: widget.semanticHint,
        semanticValue: widget.semanticValue,
        semanticButton: widget.semanticButton,
        semanticSelected: widget.semanticSelected,
        semanticExpanded: widget.semanticExpanded,
        semanticToggled: widget.semanticToggled,
        semanticContainer: widget.semanticContainer,
        excludeSemantics: widget.excludeSemantics,
        child: surface,
      ),
    );
  }
}

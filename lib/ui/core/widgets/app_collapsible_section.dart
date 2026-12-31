import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';

/// 统一手风琴式可折叠面板 (Collapsible Section / Accordion, `21-accordion`)
///
/// 代码证据出处：
/// - `parameters_page.dart:705-784` (高级生成参数折叠，原采用 ExpansionTile 并临时 hack 清空分割线)
/// - `agent_chat_blocks.dart:42-88` (`_CollapsibleBlock`，智能体思考与工具调用结果块)
/// - `fixed_affixes_panel.dart:38-60` (前置/后置词缀折叠开关)
/// - `metadata_reader_dialog.dart:211-230` (原始 JSON 元数据折叠查看)
///
/// 核心职责：
/// 统一折叠展开动画曲线 (250ms `smoothOut`)、纵向翻转箭头微动效、主体淡入淡出、
/// 标题栏对齐及边框规范，支持受控与非受控双模式与系统减弱动画降级。
class AppCollapsibleSection extends StatefulWidget {
  /// 标题文字 (若提供了 [headerWidget] 则以自定义组件优先)
  final String? title;

  /// 自定义头部组件
  final Widget? headerWidget;

  /// 副标题文字 (可选)
  final String? subtitle;

  /// 头部右侧操作控件 (在展开箭头左侧展示)
  final Widget? trailing;

  /// 折叠面板主体展开内容
  final Widget child;

  /// 外部受控的展开状态；若为 null 则在内部自主维护
  final bool? isExpanded;

  /// 默认初始展开状态 (非受控模式下生效)，默认 false
  final bool initiallyExpanded;

  /// 展开状态变更通知回调
  final ValueChanged<bool>? onExpansionChanged;

  /// 是否以卡片容器形态呈现 (带背景与可选细边框)，默认为 true
  final bool isCard;

  /// 卡片形态是否显示外边框，默认 false (无框色阶 + L2 阴影，关闭阴影时自动回落 1px 描边)
  final bool outlined;

  /// 卡片形态自定义背景色；未指定时无框态自适应承载面，描边态使用 [AppColorsExtension.cardBackground]
  final Color? backgroundColor;

  /// 头部内边距，默认 [horizontal: 12, vertical: 8]
  final EdgeInsetsGeometry headerPadding;

  /// 内容体内部边距，默认 [horizontal: 12, vertical: 8]
  final EdgeInsetsGeometry contentPadding;

  /// 外边距，默认为空
  final EdgeInsetsGeometry? margin;

  /// 圆角大小，默认 [AppRadius.lg] (12px，与卡片/分组容器对齐)
  final double radius;

  const AppCollapsibleSection({
    super.key,
    this.title,
    this.headerWidget,
    this.subtitle,
    this.trailing,
    required this.child,
    this.isExpanded,
    this.initiallyExpanded = false,
    this.onExpansionChanged,
    this.isCard = true,
    this.outlined = false,
    this.backgroundColor,
    this.headerPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    this.contentPadding = const EdgeInsets.fromLTRB(
      AppSpacing.md,
      0,
      AppSpacing.md,
      AppSpacing.smMd,
    ),
    this.margin,
    this.radius = AppRadius.lg,
  }) : assert(
         title != null || headerWidget != null,
         '必须提供 title 或 headerWidget 其一',
       );

  @override
  State<AppCollapsibleSection> createState() => _AppCollapsibleSectionState();
}

class _AppCollapsibleSectionState extends State<AppCollapsibleSection>
    with SingleTickerProviderStateMixin {
  late bool _expanded;
  late final AnimationController _controller;
  late final CurvedAnimation _bodyCurved;
  late final CurvedAnimation _arrowCurved;
  bool _reduceMotion = false;
  bool _isHeaderHovered = false;

  bool get _isEffectiveExpanded => widget.isExpanded ?? _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.isExpanded ?? widget.initiallyExpanded;
    _controller = AnimationController(
      duration: AppMotionDurations.avatarHover,
      vsync: this,
    );
    _bodyCurved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.morphOut,
      reverseCurve: AppMotionCurves.morphOut.flipped,
    );
    _arrowCurved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.segmentSnap,
      reverseCurve: AppMotionCurves.smoothOut.flipped,
    );

    if (_isEffectiveExpanded) {
      _controller.value = 1.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = _isEffectiveExpanded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppCollapsibleSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isExpanded != null &&
        widget.isExpanded != oldWidget.isExpanded) {
      if (_reduceMotion) {
        _controller.value = widget.isExpanded! ? 1.0 : 0.0;
      } else if (widget.isExpanded!) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _bodyCurved.dispose();
    _arrowCurved.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleToggle() {
    final nextState = !_isEffectiveExpanded;
    if (widget.isExpanded == null) {
      setState(() {
        _expanded = nextState;
        if (_reduceMotion) {
          _controller.value = _expanded ? 1.0 : 0.0;
        } else if (_expanded) {
          _controller.forward();
        } else {
          _controller.reverse();
        }
      });
    }
    widget.onExpansionChanged?.call(nextState);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final Widget header =
        widget.headerWidget ??
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.title != null)
              Text(
                widget.title!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(
                widget.subtitle!,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ],
          ],
        );

    final hoverDuration = _reduceMotion
        ? Duration.zero
        : AppMotionDurations.quick;

    final Widget headerRow = MouseRegion(
      onEnter: (_) {
        if (!_isHeaderHovered) setState(() => _isHeaderHovered = true);
      },
      onExit: (_) {
        if (_isHeaderHovered) setState(() => _isHeaderHovered = false);
      },
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        maxTiltDeg: 0.0,
        hapticTier: AppHapticTier.selection,
        focusBorderRadius: BorderRadius.circular(widget.radius),
        semanticButton: true,
        semanticExpanded: _isEffectiveExpanded,
        onTap: _handleToggle,
        child: AnimatedContainer(
          duration: hoverDuration,
          curve: AppMotionCurves.smoothOut,
          padding: widget.headerPadding,
          decoration: BoxDecoration(
            // 保持同色相零透明起点，避免与 Colors.transparent (透明黑) 插值产生发灰闪烁
            color: _isHeaderHovered
                ? context.ghostHoverColor
                : context.ghostHoverColor.withValues(alpha: 0),
            borderRadius: widget.isCard
                ? null
                : BorderRadius.circular(widget.radius),
          ),
          child: Row(
            children: [
              Expanded(child: header),
              if (widget.trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                widget.trailing!,
              ],
              const SizedBox(width: AppSpacing.xs),
              AnimatedBuilder(
                animation: _arrowCurved,
                builder: (context, child) {
                  return Transform.rotate(
                    angle: math.pi * _arrowCurved.value,
                    child: child,
                  );
                },
                child: Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final Widget body = AnimatedBuilder(
      animation: _bodyCurved,
      builder: (context, child) {
        if (_controller.isDismissed && !_isEffectiveExpanded) {
          return const SizedBox.shrink();
        }
        final t = _bodyCurved.value.clamp(0.0, 1.0);
        final dy = _reduceMotion ? 0.0 : -6.0 * (1.0 - t);
        return ClipRect(
          clipBehavior: t >= 1.0 ? Clip.none : Clip.hardEdge,
          child: IgnorePointer(
            ignoring: !_isEffectiveExpanded,
            child: ExcludeFocus(
              excluding: !_isEffectiveExpanded,
              child: Align(
                alignment: Alignment.topLeft,
                heightFactor: t,
                child: Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, dy),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Padding(padding: widget.contentPadding, child: widget.child),
    );

    Widget panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [headerRow, body],
    );

    if (widget.isCard) {
      final cardRadius = BorderRadius.circular(widget.radius);
      final resolvedBg =
          widget.backgroundColor ??
          (widget.outlined
              ? colors.cardBackground
              : AppSurfaceToneScope.controlFillOf(context));
      final surfaceTone = resolvedBg == colors.cardBackground
          ? AppSurfaceTone.card
          : AppSurfaceTone.elevated;
      final cardBorder = widget.outlined
          ? Border.all(color: colors.borderDefault)
          : context.flatFallbackBorder;
      Widget cardChild = ClipRRect(
        borderRadius: cardRadius,
        clipBehavior: Clip.antiAlias,
        child: AppSurfaceToneScope(tone: surfaceTone, child: panel),
      );
      if (cardBorder != null) {
        cardChild = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: cardRadius,
            border: cardBorder,
          ),
          child: cardChild,
        );
      }
      panel = DecoratedBox(
        decoration: BoxDecoration(
          color: resolvedBg,
          borderRadius: cardRadius,
          boxShadow: widget.outlined ? null : context.shadowSurface,
        ),
        child: cardChild,
      );
    }

    if (widget.margin != null) {
      panel = Padding(padding: widget.margin!, child: panel);
    }

    return panel;
  }
}

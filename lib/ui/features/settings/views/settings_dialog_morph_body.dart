import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 设置页路由形变过渡主体：负责画布底幕透明度、窄屏滑入与宽屏侧栏/卡片同步形变。
class SettingsDialogMorphBody extends StatefulWidget {
  final Animation<double> routeAnimation;
  final Animation<double>? transitionAnimation;
  final bool reduceMotion;
  final bool isNarrow;
  final bool showCustomTitleBar;
  final double desktopSidebarWidth;
  final double startLeftInset;
  final Widget? titleBar;
  final Widget? narrowBody;
  final Widget? wideSidebar;
  final Widget? wideCardContent;

  const SettingsDialogMorphBody({
    super.key,
    required this.routeAnimation,
    required this.transitionAnimation,
    required this.reduceMotion,
    required this.isNarrow,
    required this.showCustomTitleBar,
    required this.desktopSidebarWidth,
    required this.startLeftInset,
    this.titleBar,
    required this.narrowBody,
    required this.wideSidebar,
    required this.wideCardContent,
  });

  @override
  State<SettingsDialogMorphBody> createState() =>
      _SettingsDialogMorphBodyState();
}

class _SettingsDialogMorphBodyState extends State<SettingsDialogMorphBody> {
  static const Interval _narrowBackdropInterval = Interval(
    0.0,
    0.60,
    curve: AppMotionCurves.out,
  );
  static const Interval _wideBackdropOpenInterval = Interval(
    0.0,
    0.28,
    curve: AppMotionCurves.out,
  );
  static const Interval _wideBackdropCloseInterval = Interval(
    0.0,
    0.42,
    curve: AppMotionCurves.inEase,
  );
  static const Interval _sidebarOpenInterval = Interval(
    0.14,
    0.78,
    curve: AppMotionCurves.out,
  );
  static const Interval _sidebarCloseInterval = Interval(
    0.28,
    0.85,
    curve: AppMotionCurves.out,
  );
  static const Interval _cardOpenInterval = Interval(
    0.0,
    0.24,
    curve: AppMotionCurves.out,
  );
  static const Interval _cardCloseInterval = Interval(
    0.0,
    0.36,
    curve: AppMotionCurves.inEase,
  );
  static const Interval _contentOpenInterval = Interval(
    0.26,
    0.88,
    curve: AppMotionCurves.out,
  );
  static const Interval _contentCloseInterval = Interval(
    0.52,
    0.96,
    curve: AppMotionCurves.out,
  );

  late Animation<double> _narrowOpacityAnimation;
  late Animation<double> _sidebarOpacityAnimation;
  late Animation<double> _contentOpacityAnimation;

  bool get _isClosing =>
      !widget.reduceMotion &&
      widget.transitionAnimation?.status == AnimationStatus.reverse;

  double _cardOpacity(double t, {required bool isClosing}) => isClosing
      ? _cardCloseInterval.transform(t)
      : _cardOpenInterval.transform(t);

  void _rebuildDerivedAnimations() {
    if (widget.reduceMotion) {
      _narrowOpacityAnimation = kAlwaysCompleteAnimation;
      _sidebarOpacityAnimation = kAlwaysCompleteAnimation;
      _contentOpacityAnimation = kAlwaysCompleteAnimation;
      return;
    }

    _narrowOpacityAnimation = _DerivedDoubleAnimation(
      parent: widget.routeAnimation,
      evaluate: (t) => t,
    );
    _sidebarOpacityAnimation = _DerivedDoubleAnimation(
      parent: widget.routeAnimation,
      evaluate: (t) => _isClosing
          ? _sidebarCloseInterval.transform(t)
          : _sidebarOpenInterval.transform(t),
    );
    _contentOpacityAnimation = _DerivedDoubleAnimation(
      parent: widget.routeAnimation,
      evaluate: (t) {
        final isClosing = _isClosing;
        final cardOpacity = _cardOpacity(t, isClosing: isClosing);
        final contentOpacity = isClosing
            ? _contentCloseInterval.transform(t)
            : _contentOpenInterval.transform(t);
        return cardOpacity * contentOpacity;
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _rebuildDerivedAnimations();
  }

  @override
  void didUpdateWidget(covariant SettingsDialogMorphBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.routeAnimation, widget.routeAnimation) ||
        !identical(oldWidget.transitionAnimation, widget.transitionAnimation) ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _rebuildDerivedAnimations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final wideSidebarChild = widget.isNarrow
        ? null
        : FadeTransition(
            opacity: _sidebarOpacityAnimation,
            child: widget.wideSidebar!,
          );
    final wideCardContentChild = widget.isNarrow
        ? null
        : FadeTransition(
            opacity: _contentOpacityAnimation,
            child: widget.wideCardContent!,
          );

    return AnimatedBuilder(
      animation: widget.routeAnimation,
      builder: (context, _) {
        final t = widget.reduceMotion
            ? 1.0
            : widget.routeAnimation.value.clamp(0.0, 1.0);
        final isClosing = _isClosing;
        final backdropOpacity = _backdropOpacity(t, isClosing: isClosing);

        return Stack(
          fit: StackFit.expand,
          children: [
            // 整页连续底幕覆盖至标题栏背后，避免非整数 DPR / UI 缩放下
            // CustomTitleBar 与下方内容区在透明 Scaffold 处出现 1px 亚像素透底缝隙。
            Positioned.fill(
              child: ColoredBox(
                color: colors.canvasBackground.withValues(
                  alpha: colors.canvasBackground.a * backdropOpacity,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.titleBar != null) widget.titleBar!,
                Expanded(
                  child: SafeArea(
                    top: !widget.showCustomTitleBar,
                    bottom: widget.isNarrow,
                    child: widget.isNarrow
                        ? FadeTransition(
                            opacity: _narrowOpacityAnimation,
                            child: Transform.translate(
                              offset: Offset(
                                AppMotionDistances.narrowSlide * (1.0 - t),
                                0,
                              ),
                              child: widget.narrowBody!,
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final finalCardInnerWidth = math.max(
                                0.0,
                                constraints.maxWidth -
                                    widget.desktopSidebarWidth -
                                    8.0 -
                                    2.0,
                              );
                              return _buildWideMorph(
                                context,
                                t: t,
                                isClosing: isClosing,
                                finalCardInnerWidth: finalCardInnerWidth,
                                wideSidebarChild: wideSidebarChild!,
                                wideCardContentChild: wideCardContentChild!,
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  double _backdropOpacity(double t, {required bool isClosing}) {
    if (widget.isNarrow) {
      return _narrowBackdropInterval.transform(t);
    }
    return isClosing
        ? _wideBackdropCloseInterval.transform(t)
        : _wideBackdropOpenInterval.transform(t);
  }

  Widget _buildWideMorph(
    BuildContext context, {
    required double t,
    required bool isClosing,
    required double finalCardInnerWidth,
    required Widget wideSidebarChild,
    required Widget wideCardContentChild,
  }) {
    final colors = context.colors;
    final isAtRest = t >= 1.0;
    final sidebarSlotWidth = ui.lerpDouble(
      widget.startLeftInset,
      widget.desktopSidebarWidth,
      t,
    )!;
    final cardOpacity = _cardOpacity(t, isClosing: isClosing);
    final cardRadius = ui.lerpDouble(AppRadius.lg, AppRadius.xl, t)!;
    final cardBorderRadius = BorderRadius.circular(cardRadius);
    final panelShadows = cardOpacity <= 0.01
        ? const <BoxShadow>[]
        : [
            for (final s in context.shadowPanel)
              s.copyWith(
                color: s.color.withValues(alpha: s.color.a * cardOpacity),
              ),
          ];
    final flatBorderColor = context.surfaceBorderColor;
    final flatBorder = cardOpacity <= 0.01 || flatBorderColor == null
        ? null
        : Border.all(
            color: flatBorderColor.withValues(
              alpha: flatBorderColor.a * cardOpacity,
            ),
          );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: sidebarSlotWidth,
          child: ClipRect(
            child: OverflowBox(
              minWidth: widget.desktopSidebarWidth,
              maxWidth: widget.desktopSidebarWidth,
              alignment: Alignment.centerRight,
              child: wideSidebarChild,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              0,
              AppSpacing.sm,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: colors.cardBackground.withValues(
                  alpha: colors.cardBackground.a * cardOpacity,
                ),
                borderRadius: cardBorderRadius,
                boxShadow: panelShadows,
              ),
              foregroundDecoration: flatBorder == null
                  ? null
                  : BoxDecoration(
                      borderRadius: cardBorderRadius,
                      border: flatBorder,
                    ),
              child: ClipRRect(
                borderRadius: cardBorderRadius,
                clipBehavior: Clip.antiAlias,
                child: OverflowBox(
                  minWidth: isAtRest ? null : finalCardInnerWidth,
                  maxWidth: isAtRest ? null : finalCardInnerWidth,
                  alignment: Alignment.topRight,
                  child: wideCardContentChild,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DerivedDoubleAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  @override
  final Animation<double> parent;
  final double Function(double t) evaluate;

  _DerivedDoubleAnimation({required this.parent, required this.evaluate});

  @override
  double get value => evaluate(parent.value.clamp(0.0, 1.0));
}

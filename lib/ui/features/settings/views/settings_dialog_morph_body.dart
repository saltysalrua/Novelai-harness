import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 设置页路由形变过渡主体：负责画布底幕透明度、窄屏滑入与宽屏侧栏/卡片同步形变。
class SettingsDialogMorphBody extends StatelessWidget {
  final Animation<double> routeAnimation;
  final Animation<double>? transitionAnimation;
  final bool reduceMotion;
  final bool isNarrow;
  final bool showCustomTitleBar;
  final double desktopSidebarWidth;
  final double startLeftInset;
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
    required this.narrowBody,
    required this.wideSidebar,
    required this.wideCardContent,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final finalCardInnerWidth = math.max(
          0.0,
          constraints.maxWidth - desktopSidebarWidth - 8.0 - 2.0,
        );

        return AnimatedBuilder(
          animation: routeAnimation,
          builder: (context, _) {
            final t = reduceMotion ? 1.0 : routeAnimation.value.clamp(0.0, 1.0);
            final isClosing =
                !reduceMotion &&
                transitionAnimation?.status == AnimationStatus.reverse;
            final backdropOpacity = _backdropOpacity(t, isClosing: isClosing);

            final foreground = isNarrow
                ? Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(18.0 * (1.0 - t), 0),
                      child: narrowBody!,
                    ),
                  )
                : _buildWideMorph(
                    context,
                    t: t,
                    isClosing: isClosing,
                    finalCardInnerWidth: finalCardInnerWidth,
                  );

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: backdropOpacity,
                    child: ColoredBox(color: colors.canvasBackground),
                  ),
                ),
                SafeArea(
                  top: !showCustomTitleBar,
                  bottom: isNarrow,
                  child: foreground,
                ),
              ],
            );
          },
        );
      },
    );
  }

  double _backdropOpacity(double t, {required bool isClosing}) {
    if (isNarrow) {
      return const Interval(0.0, 0.60, curve: AppMotionCurves.out).transform(t);
    }
    return isClosing
        ? const Interval(0.0, 0.42, curve: AppMotionCurves.inEase).transform(t)
        : const Interval(0.0, 0.28, curve: AppMotionCurves.out).transform(t);
  }

  Widget _buildWideMorph(
    BuildContext context, {
    required double t,
    required bool isClosing,
    required double finalCardInnerWidth,
  }) {
    final colors = context.colors;
    final sidebarSlotWidth = ui.lerpDouble(
      startLeftInset,
      desktopSidebarWidth,
      t,
    )!;
    final sidebarOpacity = isClosing
        ? const Interval(0.28, 0.85, curve: AppMotionCurves.out).transform(t)
        : const Interval(0.14, 0.78, curve: AppMotionCurves.out).transform(t);
    final cardOpacity = isClosing
        ? const Interval(0.0, 0.36, curve: AppMotionCurves.inEase).transform(t)
        : const Interval(0.0, 0.24, curve: AppMotionCurves.out).transform(t);
    final contentOpacity = isClosing
        ? const Interval(0.52, 0.96, curve: AppMotionCurves.out).transform(t)
        : const Interval(0.26, 0.88, curve: AppMotionCurves.out).transform(t);
    final cardRadius = ui.lerpDouble(AppRadius.lg, AppRadius.xl, t)!;
    final cardBorderColor = Color.lerp(
      colors.borderDefault,
      colors.borderSubtle,
      t,
    )!;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: sidebarSlotWidth,
          child: ClipRect(
            child: OverflowBox(
              minWidth: desktopSidebarWidth,
              maxWidth: desktopSidebarWidth,
              alignment: Alignment.centerRight,
              child: Opacity(opacity: sidebarOpacity, child: wideSidebar!),
            ),
          ),
        ),
        Expanded(
          child: Opacity(
            opacity: cardOpacity,
            child: Container(
              margin: const EdgeInsets.fromLTRB(
                0,
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(cardRadius),
                border: Border.all(color: cardBorderColor),
              ),
              clipBehavior: Clip.antiAlias,
              child: OverflowBox(
                minWidth: finalCardInnerWidth,
                maxWidth: finalCardInnerWidth,
                alignment: Alignment.topRight,
                child: Opacity(
                  opacity: contentOpacity,
                  child: wideCardContent!,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

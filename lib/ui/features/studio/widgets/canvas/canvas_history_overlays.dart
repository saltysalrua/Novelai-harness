import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_overlay_transition_shell.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';

/// 可选顶部悬浮控制栏 (如移动端 Stage A 顶部毛玻璃胶囊，位于历史浮岛层之下)
class CanvasTopOverlayWrapper extends StatelessWidget {
  final CurvedAnimation historyOpacityCurve;
  final Animation<double> opacityAnimation;
  final bool compact;
  final Widget child;

  const CanvasTopOverlayWrapper({
    super.key,
    required this.historyOpacityCurve,
    required this.opacityAnimation,
    required this.compact,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!compact) return child;
    return AnimatedBuilder(
      animation: historyOpacityCurve,
      builder: (context, innerChild) => IgnorePointer(
        ignoring: historyOpacityCurve.value > 0.05,
        child: innerChild,
      ),
      child: FadeTransition(opacity: opacityAnimation, child: child),
    );
  }
}

/// 右上角浮动 History 展开按键 (与浮岛同点锚定：点击 90ms 急速退场让位给浮岛原位绽放)
class CanvasHistoryButtonOverlay extends StatelessWidget {
  final Listenable revealListenable;
  final AnimationController historyController;
  final AnimationController buttonController;
  final CurvedAnimation buttonCurve;
  final bool showButton;
  final bool reduceMotion;
  final bool tickerEnabled;
  final double buttonRevealThreshold;
  final VoidCallback onOpenHistory;

  const CanvasHistoryButtonOverlay({
    super.key,
    required this.revealListenable,
    required this.historyController,
    required this.buttonController,
    required this.buttonCurve,
    required this.showButton,
    required this.reduceMotion,
    required this.tickerEnabled,
    required this.buttonRevealThreshold,
    required this.onOpenHistory,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: revealListenable,
      builder: (context, innerChild) {
        final canReveal =
            showButton &&
            (reduceMotion ||
                !tickerEnabled ||
                historyController.value <= buttonRevealThreshold);
        if (buttonController.isDismissed && !canReveal) {
          return const SizedBox.shrink();
        }
        final t = buttonCurve.value.clamp(0.0, 1.0);
        final interactive = showButton && historyController.isDismissed;
        return IgnorePointer(
          ignoring: !interactive,
          child: TooltipVisibility(
            visible: interactive,
            child: FadeTransition(
              opacity: buttonCurve,
              child: Transform.scale(
                scale: 0.88 + 0.12 * t,
                alignment: Alignment.topRight,
                child: innerChild!,
              ),
            ),
          ),
        );
      },
      child: HistoryToggleButton(onTap: onOpenHistory),
    );
  }
}

/// 移动端历史浮岛展开时的轻暗遮罩 (点击外部任意空白一键收起)
class CanvasHistoryScrimOverlay extends StatelessWidget {
  final CurvedAnimation historyOpacityCurve;
  final VoidCallback onDismiss;

  const CanvasHistoryScrimOverlay({
    super.key,
    required this.historyOpacityCurve,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: historyOpacityCurve,
      builder: (context, _) {
        final t = historyOpacityCurve.value.clamp(0.0, 1.0);
        if (t <= 0.001) return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onDismiss,
          child: ColoredBox(
            color: AppChromeColors.black.withValues(alpha: 0.18 * t),
          ),
        );
      },
    );
  }
}

/// 右上角悬浮毛玻璃历史速览浮岛 (从右上按钮/顶栏合并胶囊同点原点弹性绽放/收拢)
class CanvasHistoryTrayOverlay extends StatelessWidget {
  final AnimationController historyController;
  final CurvedAnimation historyOpacityCurve;
  final bool targetShowSidebar;
  final bool reduceMotion;
  final bool tickerEnabled;
  final Widget sidebarChild;

  const CanvasHistoryTrayOverlay({
    super.key,
    required this.historyController,
    required this.historyOpacityCurve,
    required this.targetShowSidebar,
    required this.reduceMotion,
    required this.tickerEnabled,
    required this.sidebarChild,
  });

  @override
  Widget build(BuildContext context) {
    return AppOverlayTransitionScope(
      animation: historyController,
      child: AnimatedBuilder(
        animation: historyController,
        builder: (context, innerChild) {
          final raw = historyController.value.clamp(0.0, 1.0);
          if (raw <= 0.001 && !targetShowSidebar) {
            return const SizedBox.shrink();
          }
          if (reduceMotion || !tickerEnabled) {
            return targetShowSidebar ? innerChild! : const SizedBox.shrink();
          }
          final isClosing =
              historyController.status == AnimationStatus.reverse ||
              !targetShowSidebar;
          final geoT = AppMotion.evaluateDirectionalCurve(
            raw,
            isClosing: isClosing,
            forwardCurve: AppMotionCurves.segmentSnap,
            exitCurve: AppMotionCurves.closeEaseReverse,
          );
          final isGlass = context.isGlassEffectEnabled;
          if (isGlass) {
            // 液态玻璃模式：从右上角按钮原点做非等比液态生长/收拢，
            // 内部 CanvasHistorySidebar 经 AppOverlayTransitionScope 同步驱动
            // 玻璃强度渐显消融 + 内容离焦聚焦，彻底消除首尾闪现与截断停顿感。
            final startScaleX = isClosing ? 0.42 : 0.48;
            final startScaleY = isClosing ? 0.28 : 0.34;
            final scaleX = (startScaleX + (1.0 - startScaleX) * geoT).clamp(
              0.24,
              1.08,
            );
            final scaleY = (startScaleY + (1.0 - startScaleY) * geoT).clamp(
              0.20,
              1.08,
            );
            return IgnorePointer(
              ignoring: !targetShowSidebar,
              child: Transform(
                alignment: Alignment.topRight,
                transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
                child: innerChild!,
              ),
            );
          }

          final startScale = isClosing ? 0.95 : 0.92;
          final scale = startScale + (1.0 - startScale) * geoT;
          return IgnorePointer(
            ignoring: !targetShowSidebar,
            child: FadeTransition(
              opacity: historyOpacityCurve,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topRight,
                child: innerChild!,
              ),
            ),
          );
        },
        child: RepaintBoundary(child: sidebarChild),
      ),
    );
  }
}

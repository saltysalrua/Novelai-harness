import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';

/// 可选顶部悬浮控制栏 (如移动端 Stage A 顶部毛玻璃胶囊，位于历史浮岛层之下)
class CanvasTopOverlayWrapper extends StatelessWidget {
  final AnimationController historyController;
  final bool compact;
  final Widget child;

  const CanvasTopOverlayWrapper({
    super.key,
    required this.historyController,
    required this.compact,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: AnimatedBuilder(
        animation: historyController,
        builder: (context, innerChild) {
          final t = compact
              ? AppMotionCurves.smoothOut
                    .transform(historyController.value)
                    .clamp(0.0, 1.0)
              : 0.0;
          return IgnorePointer(
            ignoring: t > 0.05,
            child: Opacity(
              opacity: (1.0 - t).clamp(0.0, 1.0),
              child: innerChild,
            ),
          );
        },
        child: child,
      ),
    );
  }
}

/// 右上角浮动 History 展开按键 (与浮岛同点锚定：点击 90ms 急速退场让位给浮岛原位绽放)
class CanvasHistoryButtonOverlay extends StatelessWidget {
  final double top;
  final double right;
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
    required this.top,
    required this.right,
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
    return Positioned(
      top: top,
      right: right,
      child: AnimatedBuilder(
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
              child: Opacity(
                opacity: t,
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
      ),
    );
  }
}

/// 移动端历史浮岛展开时的轻暗遮罩 (点击外部任意空白一键收起)
class CanvasHistoryScrimOverlay extends StatelessWidget {
  final AnimationController historyController;
  final VoidCallback onDismiss;

  const CanvasHistoryScrimOverlay({
    super.key,
    required this.historyController,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: historyController,
        builder: (context, _) {
          final t = AppMotionCurves.smoothOut
              .transform(historyController.value)
              .clamp(0.0, 1.0);
          if (t <= 0.001) return const SizedBox.shrink();
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.18 * t)),
          );
        },
      ),
    );
  }
}

/// 右上角悬浮毛玻璃历史速览浮岛 (从右上按钮/顶栏合并胶囊同点原点弹性绽放/收拢)
class CanvasHistoryTrayOverlay extends StatelessWidget {
  final double top;
  final double right;
  final double width;
  final AnimationController historyController;
  final CurvedAnimation historyOpacityCurve;
  final bool targetShowSidebar;
  final bool reduceMotion;
  final bool tickerEnabled;
  final Widget sidebarChild;

  const CanvasHistoryTrayOverlay({
    super.key,
    required this.top,
    required this.right,
    required this.width,
    required this.historyController,
    required this.historyOpacityCurve,
    required this.targetShowSidebar,
    required this.reduceMotion,
    required this.tickerEnabled,
    required this.sidebarChild,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top,
      right: right,
      width: width,
      child: AnimatedBuilder(
        animation: historyController,
        builder: (context, innerChild) {
          final raw = historyController.value;
          if (raw <= 0.001 && !targetShowSidebar) {
            return const SizedBox.shrink();
          }
          if (reduceMotion || !tickerEnabled) {
            return targetShowSidebar ? innerChild! : const SizedBox.shrink();
          }
          final isClosing =
              historyController.status == AnimationStatus.reverse ||
              !targetShowSidebar;
          // 透明度使用合成层 FadeTransition (稳态零 saveLayer)；几何缩放展开采用 segmentSnap、收起采用 closeEase
          final geoT =
              (isClosing
                      ? AppMotionCurves.closeEase
                      : AppMotionCurves.segmentSnap)
                  .transform(raw);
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

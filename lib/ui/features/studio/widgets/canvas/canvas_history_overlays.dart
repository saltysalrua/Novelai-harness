import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';

/// 可选顶部悬浮控制栏 (如移动端 Stage A 顶部毛玻璃胶囊，位于历史浮岛层之下)
class CanvasTopOverlayWrapper extends StatelessWidget {
  final bool targetShowSidebar;
  final Animation<double> opacityAnimation;
  final bool compact;
  final Widget child;

  const CanvasTopOverlayWrapper({
    super.key,
    required this.targetShowSidebar,
    required this.opacityAnimation,
    required this.compact,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!compact) return child;
    return IgnorePointer(
      ignoring: targetShowSidebar,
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

/// 移动端历史浮岛展开时的轻暗遮罩 (点击外部任意空白一键收起，纯合成层渐显零逐帧重建)
class CanvasHistoryScrimOverlay extends StatelessWidget {
  final AnimationController historyController;
  final CurvedAnimation historyOpacityCurve;
  final bool targetShowSidebar;
  final VoidCallback onDismiss;

  const CanvasHistoryScrimOverlay({
    super.key,
    required this.historyController,
    required this.historyOpacityCurve,
    required this.targetShowSidebar,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: historyController,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onDismiss,
        child: FadeTransition(
          opacity: historyOpacityCurve,
          child: ColoredBox(
            color: AppChromeColors.black.withValues(
              alpha: AppOpacity.tintStrong,
            ),
          ),
        ),
      ),
      builder: (context, cachedScrim) {
        if (historyController.value <= 0.001 && !targetShowSidebar) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(ignoring: !targetShowSidebar, child: cachedScrim!);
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
    return AnimatedBuilder(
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
        // 透明度使用合成层 FadeTransition (稳态零 saveLayer)；几何缩放展开采用 segmentSnap、收起采用翻转 closeEase
        final geoT = AppMotion.evaluateDirectionalCurve(
          raw,
          isClosing: isClosing,
          forwardCurve: AppMotionCurves.segmentSnap,
          exitCurve: AppMotionCurves.closeEaseReverse,
        );
        final startScale = isClosing ? 0.90 : 0.88;
        final scale = startScale + (1.0 - startScale) * geoT;
        final scaledChild = Transform.scale(
          scale: scale,
          alignment: Alignment.topRight,
          child: innerChild!,
        );

        // 开启玻璃效果时禁止在 BackdropFilter 外层套 FadeTransition/Opacity：
        // 动画期 OpacityLayer 会建立离屏 saveLayer 隔断画布背景采样，
        // 到达 1.0 撤销 saveLayer 时背景色会突然切回画布而闪烁；
        // 玻璃模式改为由 AppFloatingDock(revealOpacity) 内部同步淡显前景/阴影并衰减模糊半径。
        return IgnorePointer(
          ignoring: !targetShowSidebar,
          child: context.isGlassEffectEnabled
              ? scaledChild
              : FadeTransition(
                  opacity: historyOpacityCurve,
                  child: scaledChild,
                ),
        );
      },
      // 不在 BackdropFilter 外层额外套 RepaintBoundary，避免 Transform.scale 期间为无法缓存
      // 背景采样的模糊子树增加冗余 OffsetLayer；内容与外阴影由 AppFloatingDock 内部精准缓存。
      child: sidebarChild,
    );
  }
}

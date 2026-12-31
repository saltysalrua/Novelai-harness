import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

part 'transitions/app_content_transitions.dart';
part 'transitions/app_feedback_transitions.dart';
part 'transitions/app_motion_effects.dart';
part 'transitions/app_modal_routes.dart';

/// 在布局阶段 (`persistentCallbacks`) 中挂载循环动画时，将 `controller.repeat()`
/// 推迟到帧末再启动，避免在 `SliverMultiBoxAdaptorElement.createChild` 阶段直接触发帧调度。
/// 仅启动 Ticker 而不替换子树，确保不会在 KeepAlive/SelectionArea 下产生未布局节点。
void _startRepeatSafely({
  required AnimationController controller,
  required bool isPending,
  required VoidCallback markPending,
  required VoidCallback clearPending,
  required bool Function() canRepeat,
}) {
  if (controller.isAnimating) return;
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    if (isPending) return;
    markPending();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      clearPending();
      if (canRepeat() && !controller.isAnimating) {
        controller.repeat();
      }
    });
  } else {
    controller.repeat();
  }
}

/// 始终挂载 [ImageFiltered] 以保持 Element 树深度恒定，通过 `enabled` 在
/// `[enableBlur] && sigma > 0.05` 时启用高斯模糊，静态态零 `saveLayer` 开销。
Widget _maybeBlur({
  required bool enableBlur,
  required double sigma,
  required Widget child,
}) {
  final clamped = sigma.clamp(0.0, 24.0);
  return ImageFiltered(
    enabled: enableBlur && clamped > 0.05,
    imageFilter: ImageFilter.blur(sigmaX: clamped, sigmaY: clamped),
    child: child,
  );
}

/// 液态玻璃浮层内部内容「离焦聚焦」过渡原语：
/// - 展开阶段 (`0.0 -> 1.0`)：文字与图标先以高斯离焦雾化形态随玻璃容器生长，随后迅速聚焦清晰；
/// - 收起阶段 (`1.0 -> 0.0`)：首帧即触发内容雾化离焦并提前淡出，让收尾帧仅剩纯净液态玻璃壳融回锚点；
/// - 置于 `AppFloatingDock` 内部包裹内容层，避免外层 `Opacity` 破坏 `BackdropFilter` 采样导致闪屏；
/// - 静态态 (`progress >= 1.0`) 自动将 [ImageFiltered.enabled] 置为 `false`，零离屏缓存开销。
///
/// 所有模糊半径与透明度均严格使用无过冲曲线并钳制在 `[0.0, 1.0]`。
class AppLiquidContentReveal extends StatelessWidget {
  final double progress;
  final bool isClosing;
  final bool enabled;
  final double maxBlurSigma;
  final Widget child;

  const AppLiquidContentReveal({
    super.key,
    required this.progress,
    required this.isClosing,
    required this.child,
    this.enabled = true,
    this.maxBlurSigma = AppMotionBlurs.liquidPopoverDefocus,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final t = progress.clamp(0.0, 1.0);
    final double blurSigma;
    final double opacity;
    if (!isClosing && t >= 0.999) {
      blurSigma = 0.0;
      opacity = 1.0;
    } else if (isClosing) {
      final collapse = (1.0 - t).clamp(0.0, 1.0);
      final blurT = AppMotionCurves.out.transform(
        (collapse / 0.48).clamp(0.0, 1.0),
      );
      final fadeOutT = AppMotionCurves.inEase.transform(
        (collapse / 0.64).clamp(0.0, 1.0),
      );
      blurSigma = maxBlurSigma * blurT;
      opacity = (1.0 - fadeOutT).clamp(0.0, 1.0);
    } else {
      final focusT = AppMotionCurves.decelerate.transform(
        (t / 0.78).clamp(0.0, 1.0),
      );
      final fadeInT = AppMotionCurves.out.transform(
        ((t - 0.05) / 0.52).clamp(0.0, 1.0),
      );
      blurSigma = maxBlurSigma * (1.0 - focusT);
      opacity = fadeInT.clamp(0.0, 1.0);
    }

    // 始终保持恒定 Element 树深度 (Opacity -> ImageFiltered -> child)，
    // 防止浮层/弹窗动画结束瞬间卸载重建子树丢失输入框焦点与滚动状态；
    // opacity == 1.0 且 ImageFiltered.enabled == false 时引擎跳过 saveLayer 零开销。
    return Opacity(
      opacity: opacity,
      child: _maybeBlur(
        enableBlur: blurSigma > 0.05,
        sigma: blurSigma,
        child: child,
      ),
    );
  }
}

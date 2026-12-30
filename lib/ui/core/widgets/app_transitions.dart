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

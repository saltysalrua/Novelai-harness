import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 剪贴板复制反馈状态混入。
///
/// 统一封装复制成功态标记 [isCopied]、自动复位定时器、重复点击防抖重置、
/// `mounted` 守卫以及 [dispose] 清理逻辑，避免各复制组件重复手写状态机。
mixin AppCopyFeedbackMixin<T extends StatefulWidget> on State<T> {
  /// 默认复制成功反馈停留时长。
  static const Duration defaultDuration = AppMotionDurations.feedbackHold;

  bool _isCopied = false;
  Timer? _copyFeedbackTimer;

  /// 当前是否处于复制成功反馈态。
  bool get isCopied => _isCopied;

  /// 触发复制成功反馈，并在 [duration] 后自动复位。
  ///
  /// 连续快速点击会取消上一次定时器并重新开始完整计时窗口。
  void triggerCopyFeedback({Duration duration = defaultDuration}) {
    _copyFeedbackTimer?.cancel();
    if (!mounted) return;
    setState(() => _isCopied = true);
    _copyFeedbackTimer = Timer(duration, () {
      _copyFeedbackTimer = null;
      if (!mounted) return;
      setState(() => _isCopied = false);
    });
  }

  @override
  void dispose() {
    _copyFeedbackTimer?.cancel();
    _copyFeedbackTimer = null;
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/pending_undo_registry.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';

export 'package:novelai_harness/ui/core/pending_undo_registry.dart';

/// 软删 + 限时撤回弹窗协议。
///
/// - 调用方先在内存/UI 中执行软删；
/// - 展示带 2px 底部倒计时条的堆叠 Toast，5 秒内点击「撤回」取消提交并执行 [onUndo]；
/// - 倒计时结束、滑动关闭、被挤出队列或应用退出（经 [PendingUndoRegistry.flushAll]）时，
///   幂等执行一次 [onCommit] 完成真实持久化/磁盘删除。
VoidCallback showUndoToast(
  BuildContext context, {
  required String message,
  required VoidCallback onUndo,
  required FutureOr<void> Function() onCommit,
  Duration duration = const Duration(seconds: 5),
  String? actionLabel,
  Alignment alignment = Alignment.bottomCenter,
  EdgeInsetsGeometry margin = const EdgeInsets.all(AppSpacing.xxl),
}) {
  final registry = PendingUndoRegistry.instance;
  final taskId = registry.register(onCommit);
  final undoLabel = actionLabel ?? context.maybeL10n?.commonUndo ?? '撤回';

  return showAppToast(
    context,
    message: message,
    tone: AppToastTone.info,
    icon: Icons.delete_outline_rounded,
    usePrimaryAccent: true,
    duration: duration,
    actionLabel: undoLabel,
    showCountdownBar: true,
    isUndo: true,
    alignment: alignment,
    margin: margin,
    onAction: () {
      if (registry.cancel(taskId)) {
        onUndo();
      }
    },
    onExpire: () {
      unawaited(registry.commit(taskId));
    },
  );
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/models/app_toast_tone.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_layout_size_reporter.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

export 'package:novelai_harness/ui/core/models/app_toast_tone.dart';

part 'toast/app_toast_animated_item.dart';
part 'toast/app_toast_card.dart';
part 'toast/app_toast_center_anchor.dart';
part 'toast/app_toast_manager.dart';
part 'toast/app_toast_stack_host.dart';

/// Toast 停留展示时长语义令牌。
///
/// 与动效时长 [AppMotionDurations] 相互独立，不随系统「减弱动态效果」归零。
abstract final class AppToastDurations {
  /// 简短即时确认反馈（复制、增删、局部快捷操作）：1400ms
  static const Duration brief = AppMotionDurations.toastBrief;

  /// 常规短提示（普通操作结果、轻量错误）：2s
  static const Duration short = Duration(seconds: 2);

  /// 标准默认提示（需要阅读的提示或状态反馈）：3s
  static const Duration standard = Duration(seconds: 3);

  /// 长驻提示（包含操作按钮或重要待处理信息）：8s
  static const Duration long = Duration(seconds: 8);
}

/// 弹出非阻塞右上角浮层 Toast（支持最多 3 条景深堆叠、悬停展开暂停、去重与倒计时进度条）
///
/// 返回手动关闭回调，调用方也可忽略返回值。
VoidCallback showAppToast(
  BuildContext context, {
  required String message,
  String? title,
  AppToastTone tone = AppToastTone.info,
  IconData? icon,
  bool usePrimaryAccent = false,
  Duration duration = AppToastDurations.standard,
  String? actionLabel,
  VoidCallback? onAction,
  VoidCallback? onExpire,
  String? dedupeKey,
  bool showCountdownBar = false,
  bool isUndo = false,
  Alignment alignment = Alignment.topRight,
  EdgeInsetsGeometry? margin,
  bool enableBlur = true,
}) {
  return AppToastManager.instance.show(
    context,
    message: message,
    title: title,
    tone: tone,
    icon: icon,
    usePrimaryAccent: usePrimaryAccent,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    onExpire: onExpire,
    dedupeKey: dedupeKey,
    showCountdownBar: showCountdownBar,
    isUndo: isUndo,
    alignment: alignment,
    margin: margin,
    enableBlur: enableBlur,
  );
}

class _ToastEntryData {
  final String id;
  final String? dedupeKey;
  String message;
  String? title;
  AppToastTone tone;
  IconData? icon;
  bool usePrimaryAccent;
  Duration duration;
  String? actionLabel;
  VoidCallback? onAction;
  VoidCallback? onExpire;
  bool showCountdownBar;
  bool enableBlur;
  bool isUndo;
  Alignment alignment;
  EdgeInsetsGeometry? margin;

  final Stopwatch stopwatch = Stopwatch();
  Timer? timer;
  Duration remaining;
  bool actionTaken = false;
  bool settled = false;
  int revision = 0;

  _ToastEntryData({
    required this.id,
    required this.dedupeKey,
    required this.message,
    required this.title,
    required this.tone,
    required this.icon,
    required this.usePrimaryAccent,
    required this.duration,
    required this.actionLabel,
    required this.onAction,
    required this.onExpire,
    required this.showCountdownBar,
    required this.enableBlur,
    required this.isUndo,
    required this.alignment,
    required this.margin,
  }) : remaining = duration;

  double currentProgress() {
    if (duration <= Duration.zero) return 0.0;
    final left = stopwatch.isRunning
        ? remaining - stopwatch.elapsed
        : remaining;
    if (left <= Duration.zero) return 0.0;
    return (left.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
  }
}

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/models/app_toast_tone.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

export 'package:novelai_harness/ui/core/models/app_toast_tone.dart';

/// 统一的轻量化 Toast / Banner 卡片外观组件
class AppToastCard extends StatelessWidget {
  /// 主提示文案
  final String message;

  /// 可选标题 (多用于堆叠横幅)
  final String? title;

  /// 语义色调，默认 [AppToastTone.info]
  final AppToastTone tone;

  /// 自定义图标；为空时按 [tone] 自动选取
  final IconData? icon;

  /// 可选右侧操作按钮文案
  final String? actionLabel;

  /// 操作按钮回调
  final VoidCallback? onAction;

  /// 关闭按钮回调；非空时显示关闭按钮
  final VoidCallback? onDismiss;

  /// 最大宽度限制
  final double maxWidth;

  const AppToastCard({
    super.key,
    required this.message,
    this.title,
    this.tone = AppToastTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.maxWidth = 420,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (Color accentColor, IconData defaultIcon) = switch (tone) {
      AppToastTone.info => (colors.info, Icons.info_outline_rounded),
      AppToastTone.success => (
        colors.success,
        Icons.check_circle_outline_rounded,
      ),
      AppToastTone.warning => (colors.warning, Icons.warning_amber_rounded),
      AppToastTone.error => (colors.error, Icons.error_outline_rounded),
    };

    return Semantics(
      liveRegion: true,
      container: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.borderDefault),
              boxShadow: context.shadowElevated,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: title != null
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: title != null ? 1 : 0),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadius.sm + 2),
                    ),
                    child: Icon(
                      icon ?? defaultIcon,
                      size: 15,
                      color: accentColor,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null && title!.isNotEmpty) ...[
                        Text(
                          title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: title != null
                              ? colors.textSecondary
                              : colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppTactileSurface(
                    tier: AppTactileTier.button,
                    hapticTier: AppHapticTier.light,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    hoverColor: colors.primary.withValues(alpha: 0.12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    semanticContainer: true,
                    semanticButton: true,
                    semanticLabel: actionLabel,
                    onTap: onAction,
                    child: Text(
                      actionLabel!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ],
                if (onDismiss != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    variant: AppIconButtonVariant.ghost,
                    size: 24,
                    iconSize: 15,
                    iconColor: colors.textMuted,
                    semanticsLabel: context.maybeL10n?.close ?? 'Close',
                    onPressed: onDismiss,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Toast 停留展示时长语义令牌。
///
/// 与动效时长 [AppMotionDurations] 相互独立，不随系统「减弱动态效果」归零。
abstract final class AppToastDurations {
  /// 简短即时确认反馈（复制、增删、局部快捷操作）：1400ms
  static const Duration brief = Duration(milliseconds: 1400);

  /// 常规短提示（普通操作结果、轻量错误）：2s
  static const Duration short = Duration(seconds: 2);

  /// 标准默认提示（需要阅读的提示或状态反馈）：3s
  static const Duration standard = Duration(seconds: 3);

  /// 长驻提示（包含操作按钮或重要待处理信息）：8s
  static const Duration long = Duration(seconds: 8);
}

VoidCallback? _activeToastDismiss;

/// 弹出非阻塞底部浮层 Toast (`22-toast`)
///
/// 动画特征：
/// - 打开：350ms `smoothOut`，自下方 16px 升起 + `0.97 -> 1.0` 缩放 + 淡入 + 可选 2px 轻模糊；
/// - 关闭：250ms `smoothOut` 反向收起；
/// - 减弱动态效果开启时即时切换；自动替换上一条仍在显示的 Toast。
///
/// 返回手动关闭回调，调用方也可忽略返回值。
VoidCallback showAppToast(
  BuildContext context, {
  required String message,
  String? title,
  AppToastTone tone = AppToastTone.info,
  IconData? icon,
  Duration duration = AppToastDurations.standard,
  String? actionLabel,
  VoidCallback? onAction,
  Alignment alignment = Alignment.bottomCenter,
  EdgeInsetsGeometry margin = const EdgeInsets.all(AppSpacing.xxl),
  bool enableBlur = true,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return () {};

  _activeToastDismiss?.call();

  late OverlayEntry entry;
  var removed = false;
  final toastKey = GlobalKey<_AppToastOverlayState>();

  void removeEntry() {
    if (removed) return;
    removed = true;
    if (entry.mounted) {
      entry.remove();
    }
  }

  void dismiss() {
    if (removed) return;
    final state = toastKey.currentState;
    if (state != null) {
      state.dismiss();
    } else {
      removeEntry();
    }
  }

  _activeToastDismiss = dismiss;

  entry = OverlayEntry(
    builder: (overlayContext) => _AppToastOverlay(
      key: toastKey,
      message: message,
      title: title,
      tone: tone,
      icon: icon,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
      alignment: alignment,
      margin: margin,
      enableBlur: enableBlur,
      onDismissed: () {
        if (identical(_activeToastDismiss, dismiss)) {
          _activeToastDismiss = null;
        }
        removeEntry();
      },
    ),
  );

  overlay.insert(entry);
  final announcementParts = <String>[
    if (title != null && title.trim().isNotEmpty) title.trim(),
    if (message.trim().isNotEmpty) message.trim(),
  ];
  if (announcementParts.isNotEmpty) {
    final view = View.maybeOf(context);
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          announcementParts.join(': '),
          Directionality.of(context),
        ),
      );
    }
  }
  switch (tone) {
    case AppToastTone.success:
      AppHaptics.light();
    case AppToastTone.warning || AppToastTone.error:
      AppHaptics.medium();
    case AppToastTone.info:
      break;
  }
  return dismiss;
}

class _AppToastOverlay extends StatefulWidget {
  final String message;
  final String? title;
  final AppToastTone tone;
  final IconData? icon;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Alignment alignment;
  final EdgeInsetsGeometry margin;
  final bool enableBlur;
  final VoidCallback onDismissed;

  const _AppToastOverlay({
    super.key,
    required this.message,
    this.title,
    required this.tone,
    this.icon,
    required this.duration,
    this.actionLabel,
    this.onAction,
    required this.alignment,
    required this.margin,
    required this.enableBlur,
    required this.onDismissed,
  });

  @override
  State<_AppToastOverlay> createState() => _AppToastOverlayState();
}

class _AppToastOverlayState extends State<_AppToastOverlay>
    with SingleTickerProviderStateMixin {
  static const Duration _minResumeGrace = Duration(milliseconds: 600);

  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  final Stopwatch _timerStopwatch = Stopwatch();
  Timer? _autoDismissTimer;
  Duration _remainingDuration = Duration.zero;
  bool _isHovered = false;
  bool _reduceMotion = false;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _remainingDuration = widget.duration;
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.toastOpen,
      reverseDuration: AppMotionDurations.toastClose,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
    _controller.addStatusListener(_handleStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reduceMotion) {
        _controller.value = 1.0;
      } else {
        _controller.forward();
      }
      _startAutoTimer();
    });
  }

  void _startAutoTimer() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    if (_dismissing || _isHovered || _remainingDuration <= Duration.zero) {
      return;
    }
    _timerStopwatch
      ..reset()
      ..start();
    _autoDismissTimer = Timer(_remainingDuration, dismiss);
  }

  void _pauseAutoTimer() {
    if (_isHovered) return;
    _isHovered = true;
    if (_autoDismissTimer != null) {
      _autoDismissTimer!.cancel();
      _autoDismissTimer = null;
      _timerStopwatch.stop();
      final remaining = _remainingDuration - _timerStopwatch.elapsed;
      _remainingDuration = remaining > Duration.zero
          ? remaining
          : Duration.zero;
    }
  }

  void _resumeAutoTimer() {
    if (!_isHovered) return;
    _isHovered = false;
    if (_dismissing || widget.duration <= Duration.zero) {
      return;
    }
    if (_remainingDuration < _minResumeGrace) {
      _remainingDuration = widget.duration < _minResumeGrace
          ? widget.duration
          : _minResumeGrace;
    }
    _startAutoTimer();
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _dismissing) {
      widget.onDismissed();
    }
  }

  void dismiss() {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    _timerStopwatch.stop();
    if (_reduceMotion) {
      widget.onDismissed();
      return;
    }
    if (_controller.value <= 0.0) {
      widget.onDismissed();
    } else {
      _controller.reverse();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion && !_dismissing) {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _timerStopwatch.stop();
    _controller.removeStatusListener(_handleStatus);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = AppToastCard(
      message: widget.message,
      title: widget.title,
      tone: widget.tone,
      icon: widget.icon,
      actionLabel: widget.actionLabel,
      onAction: widget.onAction == null
          ? null
          : () {
              widget.onAction!();
              dismiss();
            },
      onDismiss: dismiss,
    );

    final Widget animatedCard = _reduceMotion
        ? card
        : AnimatedBuilder(
            animation: _curved,
            builder: (context, child) {
              final t = _curved.value.clamp(0.0, 1.0);
              final dy = AppMotionDistances.toast * (1.0 - t);
              final scale =
                  AppMotionScales.dropdown +
                  (1.0 - AppMotionScales.dropdown) * t;
              final sigma = AppMotionBlurs.small * (1.0 - t);
              Widget res = Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(scale: scale, child: child),
                ),
              );
              if (widget.enableBlur && sigma > 0.05) {
                res = ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                  child: res,
                );
              }
              return res;
            },
            child: card,
          );

    return SafeArea(
      child: IgnorePointer(
        ignoring: false,
        child: Align(
          alignment: widget.alignment,
          child: Padding(
            padding: widget.margin,
            child: MouseRegion(
              onEnter: (_) => _pauseAutoTimer(),
              onExit: (_) => _resumeAutoTimer(),
              child: animatedCard,
            ),
          ),
        ),
      ),
    );
  }
}

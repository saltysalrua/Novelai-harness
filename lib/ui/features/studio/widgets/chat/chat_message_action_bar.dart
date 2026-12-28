import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 悬停高亮消息外框 + 固定高度快捷操作栏共享容器：
/// 鼠标悬停仅更新局部 [ValueNotifier]，不重建正文 Markdown / 工具块 / 气泡内容。
class HoverableMessageActionScope extends StatefulWidget {
  final Widget Function(
    BuildContext context,
    ValueListenable<bool> hoveredListenable,
  )
  builder;

  const HoverableMessageActionScope({super.key, required this.builder});

  @override
  State<HoverableMessageActionScope> createState() =>
      _HoverableMessageActionScopeState();
}

class _HoverableMessageActionScopeState
    extends State<HoverableMessageActionScope> {
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        if (!_hovered.value) _hovered.value = true;
      },
      onExit: (_) {
        if (_hovered.value) _hovered.value = false;
      },
      child: widget.builder(context, _hovered),
    );
  }
}

/// 消息底部操作栏（Gemini 风格正圆 hover 细线图标按钮：复制 + 编辑/回退）：
/// 复用 [AppIconButton] 幽灵正圆变体，单键悬停显现柔和圆形底色，避免离屏 `saveLayer`。
class MessageActionBar extends StatelessWidget {
  final ValueListenable<bool> hoveredListenable;
  final String? copyText;
  final Key? copyKey;
  final String copyTooltip;
  final String copiedTooltip;
  final Key? rewindKey;
  final IconData rewindIcon;
  final double rewindIconSize;
  final String? rewindTooltip;
  final VoidCallback? onRewind;

  /// 从此条消息分叉出独立会话的按钮（可选）
  final Key? forkKey;
  final String? forkTooltip;
  final VoidCallback? onFork;

  /// 未悬停整条消息时的常态图标不透明度（助手回复常态清晰，用户气泡略柔和）
  final double restAlpha;

  const MessageActionBar({
    super.key,
    required this.hoveredListenable,
    required this.copyTooltip,
    required this.copiedTooltip,
    required this.rewindIcon,
    this.rewindIconSize = 16,
    this.copyText,
    this.copyKey,
    this.rewindKey,
    this.rewindTooltip,
    this.onRewind,
    this.forkKey,
    this.forkTooltip,
    this.onFork,
    this.restAlpha = 0.82,
  });

  static const double _buttonSize = 32;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: hoveredListenable,
      builder: (context, hovered, _) {
        final colors = context.colors;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: hovered ? 1.0 : restAlpha),
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.micro,
          ),
          curve: AppMotionCurves.smoothOut,
          builder: (context, alpha, _) {
            // 整行悬停时交回 AppIconButton 原生 ghost 色阶，单键 hover 自动提亮到 textPrimary
            final Color? idleIconColor = alpha >= 0.99
                ? null
                : colors.textSecondary.withValues(alpha: alpha);
            return SizedBox(
              height: _buttonSize,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (copyText != null)
                    MessageCopyButton(
                      key: copyKey,
                      text: copyText!,
                      size: _buttonSize,
                      iconColor: idleIconColor,
                      copyTooltip: copyTooltip,
                      copiedTooltip: copiedTooltip,
                    ),
                  if (copyText != null && onRewind != null)
                    const SizedBox(width: AppSpacing.xxs),
                  if (onRewind != null)
                    AppIconButton(
                      key: rewindKey,
                      icon: rewindIcon,
                      size: _buttonSize,
                      iconSize: rewindIconSize,
                      radius: AppRadius.pill,
                      iconColor: idleIconColor,
                      tooltip: rewindTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onRewind,
                    ),
                  if (onRewind != null && onFork != null)
                    const SizedBox(width: AppSpacing.xxs),
                  if (onRewind == null && copyText != null && onFork != null)
                    const SizedBox(width: AppSpacing.xxs),
                  if (onFork != null)
                    AppIconButton(
                      key: forkKey,
                      icon: Icons.alt_route_rounded,
                      size: _buttonSize,
                      iconSize: 17,
                      radius: AppRadius.pill,
                      iconColor: idleIconColor,
                      tooltip: forkTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onFork,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// 带即时复制成功反馈的正圆幽灵图标按钮
class MessageCopyButton extends StatefulWidget {
  final String text;
  final double size;
  final Color? iconColor;
  final String copyTooltip;
  final String copiedTooltip;

  const MessageCopyButton({
    super.key,
    required this.text,
    this.size = 32,
    required this.iconColor,
    required this.copyTooltip,
    required this.copiedTooltip,
  });

  @override
  State<MessageCopyButton> createState() => _MessageCopyButtonState();
}

class _MessageCopyButtonState extends State<MessageCopyButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tooltip = _copied ? widget.copiedTooltip : widget.copyTooltip;
    return AppIconButton(
      icon: Icons.content_copy_outlined,
      size: widget.size,
      iconSize: 15.5,
      radius: AppRadius.pill,
      iconColor: widget.iconColor,
      tooltip: tooltip,
      variant: AppIconButtonVariant.ghost,
      onPressed: _copy,
      contentBuilder: (context, fgColor, iconSize) => AppIconSwap(
        swapKey: _copied,
        enableBlur: false,
        duration: AppMotionDurations.quick,
        child: _copied
            ? AppSuccessCheck(
                key: const ValueKey(true),
                visible: true,
                size: 15,
                strokeWidth: 1.9,
                color: colors.success,
                bobDistance: 3.0,
              )
            : Icon(
                Icons.content_copy_outlined,
                key: const ValueKey(false),
                size: iconSize,
                color: fgColor,
              ),
      ),
    );
  }
}

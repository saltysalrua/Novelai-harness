import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';

/// 统一设置项/开关卡片组件 (用于设置弹窗与参数高级选项)
///
/// 统一设置项卡片，支持开关、按钮、自定义尾部控件
/// 以及下方可折叠/常驻扩展内容。
class AppSettingTile extends StatefulWidget {
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget control;
  final Widget? bottomChild;
  final EdgeInsets? padding;

  /// 外边距 (默认仅底部留 AppSpacing.sm 间距)
  final EdgeInsets? margin;

  /// 整行点击回调 (设置后整行可点击，光标变手型；开关行用于整行切换)
  final VoidCallback? onTap;

  /// 是否为开关类型项 (开关始终保持横向紧凑 Row 排版，不受窄屏断点折行影响)
  final bool isSwitch;

  /// 可选开关语义状态（由 [AppSettingTile.switchTile] 透传，避免与内部控件 onTap 语义冲突）
  final bool? semanticToggled;

  const AppSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    required this.control,
    this.bottomChild,
    this.padding,
    this.margin,
    this.onTap,
    this.isSwitch = false,
    this.semanticToggled,
  });

  /// Switch 开关便捷工厂 (整行可点击切换，内部使用 [AppSwitch] 弹簧开关)
  factory AppSettingTile.switchTile({
    Key? key,
    required String title,
    String? subtitle,
    Color? subtitleColor,
    required bool value,
    required ValueChanged<bool>? onChanged,
    Widget? bottomChild,
    EdgeInsets? margin,
  }) {
    return AppSettingTile(
      key: key,
      title: title,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      bottomChild: bottomChild,
      margin: margin,
      isSwitch: true,
      semanticToggled: value,
      onTap: onChanged == null ? null : () => onChanged(!value),
      control: ExcludeSemantics(
        child: AppSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: title,
          canRequestFocus: false,
        ),
      ),
    );
  }

  /// 按钮操作项便捷工厂
  factory AppSettingTile.actionTile({
    Key? key,
    required String title,
    String? subtitle,
    Color? subtitleColor,
    required String buttonLabel,
    required VoidCallback onPressed,
    IconData? buttonIcon,
    Widget? bottomChild,
  }) {
    return AppSettingTile(
      key: key,
      title: title,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      bottomChild: bottomChild,
      control: AppActionButton(
        icon: buttonIcon,
        label: buttonLabel,
        height: 36,
        onPressed: onPressed,
      ),
    );
  }

  @override
  State<AppSettingTile> createState() => _AppSettingTileState();
}

class _AppSettingTileState extends State<AppSettingTile> {
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant AppSettingTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _hovered) {
      _hovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final interactive = widget.onTap != null;
    final hoverDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );

    final isSwitchRow =
        widget.isSwitch ||
        widget.control is Switch ||
        widget.control is AppSwitch;
    final resolvedMargin =
        widget.margin ?? const EdgeInsets.only(bottom: AppSpacing.sm);

    final Widget card = AnimatedContainer(
      duration: hoverDuration,
      curve: AppMotionCurves.smoothOut,
      padding:
          widget.padding ??
          const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
      decoration: BoxDecoration(
        color: (interactive && _hovered)
            ? Color.alphaBlend(
                colors.mutedBackground.withValues(alpha: 0.72),
                colors.elevatedBackground,
              )
            : colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: (interactive && _hovered)
              ? colors.borderDefault
              : colors.borderSubtle,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 420;

          final titleColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.subtitleColor ?? colors.textSecondary,
                  ),
                ),
              ],
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isNarrow && !isSwitchRow) ...[
                titleColumn,
                const SizedBox(height: AppSpacing.sm),
                Align(alignment: Alignment.centerLeft, child: widget.control),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: titleColumn),
                    const SizedBox(width: AppSpacing.md),
                    widget.control,
                  ],
                ),
              if (widget.bottomChild != null) ...[
                const SizedBox(height: AppSpacing.sm),
                widget.bottomChild!,
              ],
            ],
          );
        },
      ),
    );

    // 整行可点击 (如开关行整行切换)；控件自身命中时由内部手势与 AppTactilePressable 优先接管，
    // 不会与外层点击形成双下沉或双触发
    Widget result = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        maxTiltDeg: 0.0,
        hapticTier: AppHapticTier.selection,
        enabled: interactive,
        focusBorderRadius: BorderRadius.circular(AppRadius.lg),
        semanticToggled: interactive ? widget.semanticToggled : null,
        onTap: widget.onTap,
        child: card,
      ),
    );

    if (resolvedMargin != EdgeInsets.zero) {
      result = Padding(padding: resolvedMargin, child: result);
    }

    if (isSwitchRow) {
      result = MergeSemantics(child: result);
    }

    return result;
  }
}

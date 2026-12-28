import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

/// 工具坞按钮视觉呈现风格
enum AppToolChipVariant {
  /// 实心主色填充模式 (选中态为 Primary 蓝底白字，未选为透明底深色字)
  filled,

  /// 浅色主色浸染模式 (选中态为 PrimaryTint 浅蓝底 + Primary 蓝字，未选为透明底深色字)
  tinted,
}

/// 统一工具坞小按钮与操作胶囊 (Tool Dock Chip / Toolbar Item)
///
/// 代码证据出处：
/// - `board_toolbar.dart:104-135` (`BoardToolbarItem`，选中态蓝底白字)
/// - `inpaint_canvas_overlay.dart:794-798` (`_DockChip` 与 `toolChip` 模式切换)
/// - `prompt_edit_actions.dart:45-75` (提示词编辑辅助微型操作钮)
///
/// 核心职责：
/// 统一画板工具栏、修图工具坞及操作面板内单选/动作小按钮的尺寸规范 (图标 14~16px，文字 12px)、
/// 选中态高亮与鼠标悬停反馈，消除业务组件各自复制 `InkWell + BoxDecoration`。
class AppToolChip extends StatefulWidget {
  /// 按钮图标
  final IconData? icon;

  /// 按钮文本标签
  final String label;

  /// 是否处于选中/激活状态
  final bool isSelected;

  /// 点击回调
  final VoidCallback? onTap;

  /// 呈现风格，默认 [AppToolChipVariant.filled]
  final AppToolChipVariant variant;

  /// 图标尺寸，默认 14.0
  final double iconSize;

  /// 文字字号，默认 12.0
  final double fontSize;

  /// 内部内边距，默认 [horizontal: 8, vertical: 6]
  final EdgeInsetsGeometry padding;

  /// 圆角大小，默认 [AppRadius.sm] (4px) 或 6px
  final double radius;

  /// 可选固定高度 (传入时垂直居中内容，便于与同排按钮等高对齐)
  final double? height;

  /// 未选中态自定义背景色 (默认为透明)
  final Color? unselectedBackgroundColor;

  /// 未选中且可用态自定义前景色 (如破坏性清空按钮用语义错误色)
  final Color? unselectedForegroundColor;

  /// 可选描边颜色 (未选中态使用此描边；选中态自动匹配主色)
  final Color? borderColor;

  /// 悬浮提示文案
  final String? tooltip;

  /// 可选移动端触感反馈档位，默认 [AppHapticTier.selection]
  final AppHapticTier hapticTier;

  const AppToolChip({
    super.key,
    this.icon,
    required this.label,
    this.isSelected = false,
    this.onTap,
    this.variant = AppToolChipVariant.filled,
    this.iconSize = 14.0,
    this.fontSize = 12.0,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: 6,
    ),
    this.radius = 6.0,
    this.height,
    this.unselectedBackgroundColor,
    this.unselectedForegroundColor,
    this.borderColor,
    this.tooltip,
    this.hapticTier = AppHapticTier.selection,
  });

  @override
  State<AppToolChip> createState() => _AppToolChipState();
}

class _AppToolChipState extends State<AppToolChip> {
  bool _isHovered = false;
  int _iconTriggerCount = 0;

  void _handleTap() {
    if (widget.onTap == null) return;
    if (widget.icon != null &&
        resolveTactileIconSemantic(widget.icon) !=
            AppTactileIconSemantic.none) {
      setState(() => _iconTriggerCount++);
    }
    widget.onTap!();
  }

  @override
  void didUpdateWidget(covariant AppToolChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _isHovered) {
      _isHovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSelected = widget.isSelected;
    final isEnabled = widget.onTap != null;

    final Color baseUnselectedBg =
        widget.unselectedBackgroundColor ??
        colors.borderSubtle.withValues(alpha: 0);
    final Color hoveredUnselectedBg = widget.unselectedBackgroundColor == null
        ? colors.borderSubtle
        : Color.alphaBlend(colors.borderSubtle, baseUnselectedBg);

    final Color bgColor = switch (widget.variant) {
      AppToolChipVariant.filled =>
        isSelected
            ? colors.primary
            : (_isHovered && isEnabled
                  ? hoveredUnselectedBg
                  : baseUnselectedBg),
      AppToolChipVariant.tinted =>
        isSelected
            ? colors.primaryTint
            : (_isHovered && isEnabled
                  ? hoveredUnselectedBg
                  : baseUnselectedBg),
    };

    final Color? effectiveBorderColor = widget.borderColor == null
        ? null
        : (isSelected
              ? (widget.variant == AppToolChipVariant.filled
                    ? colors.primary
                    : colors.primary.withValues(alpha: 0.35))
              : widget.borderColor);

    final Color enabledUnselectedFg =
        widget.unselectedForegroundColor ?? colors.textPrimary;
    final Color fgColor = switch (widget.variant) {
      AppToolChipVariant.filled =>
        isSelected
            ? colors.onPrimary
            : (isEnabled ? enabledUnselectedFg : colors.textMuted),
      AppToolChipVariant.tinted =>
        isSelected
            ? colors.primary
            : (isEnabled ? enabledUnselectedFg : colors.textMuted),
    };

    final animDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );

    final labelChild = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fgColor),
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      builder: (context, animatedFg, _) {
        final effectiveFg = animatedFg ?? fgColor;
        return AppIconLabel(
          leading: widget.icon != null
              ? AppTactileIconMotion(
                  icon: widget.icon,
                  triggerCount: _iconTriggerCount,
                  child: Icon(
                    widget.icon,
                    size: widget.iconSize,
                    color: effectiveFg,
                  ),
                )
              : null,
          label: widget.label,
          gap: 4,
          style: TextStyle(
            fontSize: widget.fontSize,
            height: 1.2,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: effectiveFg,
          ),
        );
      },
    );

    final hasVisibleBorder =
        effectiveBorderColor != null && effectiveBorderColor.a > 0;
    // 仅明确设置了实色未选底的无框芯片才附轻量阴影；透明工具栏芯片悬停绝不挂阴影，
    // 防止阴影透过半透明悬停底显露灰闪。
    final hasSurfaceShadow =
        !hasVisibleBorder &&
        widget.unselectedBackgroundColor != null &&
        bgColor.a > 0;
    final resolvedBg = (hasSurfaceShadow && bgColor.a < 1.0)
        ? Color.alphaBlend(bgColor, colors.cardBackground)
        : bgColor;

    final borderRadius = BorderRadius.circular(widget.radius);
    final BoxBorder? foregroundBorder = effectiveBorderColor != null
        ? Border.all(color: effectiveBorderColor)
        : (hasSurfaceShadow ? context.flatFallbackBorder : null);

    Widget content = AnimatedContainer(
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      height: widget.height,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: resolvedBg.a == 0 ? null : resolvedBg,
        borderRadius: borderRadius,
        boxShadow: hasSurfaceShadow
            ? context.shadowControl
            : const <BoxShadow>[],
      ),
      foregroundDecoration: foregroundBorder != null
          ? BoxDecoration(borderRadius: borderRadius, border: foregroundBorder)
          : null,
      child: widget.height != null
          ? Center(widthFactor: 1.0, child: labelChild)
          : labelChild,
    );

    content = Opacity(
      opacity: (!isEnabled && isSelected) ? 0.58 : 1.0,
      child: MouseRegion(
        cursor: isEnabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: isEnabled ? (_) => setState(() => _isHovered = true) : null,
        onExit: (_) {
          if (_isHovered) setState(() => _isHovered = false);
        },
        child: AppTactilePressable(
          tier: AppTactileTier.button,
          pressScale: 0.92,
          maxTiltDeg: 9.0,
          hapticTier: widget.hapticTier,
          enabled: isEnabled,
          focusBorderRadius: BorderRadius.circular(widget.radius),
          onTap: isEnabled ? _handleTap : null,
          child: content,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      content = AppTooltip(message: widget.tooltip!, child: content);
    }

    return content;
  }
}

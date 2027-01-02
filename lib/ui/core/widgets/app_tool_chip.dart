import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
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

  /// 内部内边距；未指定时圆角形态使用 [horizontal: 8, vertical: 6]，药丸圆角自动按同心圆光学公式推导
  final EdgeInsetsGeometry? padding;

  /// 圆角大小，默认 [AppRadius.md] (8.0)，与 [AppActionButton] / [AppIconButton] 保持同一标尺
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

  /// 按钮在不同切换态下可能展示的候选文案列表；
  /// 传入后按最宽候选文案与加粗字重锁定文本槽位宽，防止点击切换态宽度抖动。
  final List<String>? stableLabels;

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
    this.padding,
    this.radius = AppRadius.md,
    this.height,
    this.unselectedBackgroundColor,
    this.unselectedForegroundColor,
    this.borderColor,
    this.tooltip,
    this.stableLabels,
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
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final hasSurfaceFill = widget.unselectedBackgroundColor != null;

    final Color baseUnselectedBg =
        widget.unselectedBackgroundColor ??
        colors.textPrimary.withValues(alpha: 0);
    final Color hoveredUnselectedBg = hasSurfaceFill
        ? context.controlHoverOver(baseUnselectedBg)
        : context.ghostHoverColor;

    final Color bgColor = switch (widget.variant) {
      AppToolChipVariant.filled =>
        isSelected
            ? (_isHovered && isEnabled ? colors.primaryDark : colors.primary)
            : (_isHovered && isEnabled
                  ? hoveredUnselectedBg
                  : baseUnselectedBg),
      AppToolChipVariant.tinted =>
        isSelected
            ? (_isHovered && isEnabled
                  ? context.tintSurface(
                      colors.primary,
                      alpha: AppOpacity.tintStrong,
                      surface: surfaceBase,
                    )
                  : context.flattenOn(colors.primaryTint, surfaceBase))
            : (_isHovered && isEnabled
                  ? hoveredUnselectedBg
                  : baseUnselectedBg),
    };

    final Color? effectiveBorderColor = widget.borderColor == null
        ? null
        : (isSelected
              ? (widget.variant == AppToolChipVariant.filled
                    ? colors.primary
                    : colors.primary.withValues(alpha: AppOpacity.borderActive))
              : widget.borderColor);

    final Color enabledUnselectedFg =
        widget.unselectedForegroundColor ??
        (hasSurfaceFill
            ? colors.textPrimary
            : (_isHovered && isEnabled
                  ? colors.textPrimary
                  : colors.textSecondary));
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

    final labelCandidates = <String>[
      if (widget.label.isNotEmpty) widget.label,
      ...?widget.stableLabels,
    ];
    // 始终按选中态 FontWeight.w600 及候选文案锁定文本槽位宽，
    // 避免点击选中/取消选中或切换文案时按钮实际宽度抖动。
    final double? lockedLabelWidth = labelCandidates.isNotEmpty
        ? AppIconLabel.measureMaxTextWidth(
            context,
            labels: labelCandidates,
            style: TextStyle(fontSize: widget.fontSize, height: 1.2),
            maxFontWeight: FontWeight.w600,
          )
        : null;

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
          minLabelWidth: lockedLabelWidth,
          gap: AppSpacing.xs,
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
    // 仅明确设置了实色未选底且处于未选态的无框芯片才附 L1 表面阴影（关闭阴影自动回落 1px 描边）；
    // 选中态为纯语义色块，透明工具栏芯片悬停也不挂阴影，防止透底灰闪。
    final hasSurfaceShadow =
        !hasVisibleBorder && !isSelected && hasSurfaceFill && bgColor.a > 0;
    final resolvedBg = hasSurfaceShadow
        ? context.flattenOn(bgColor, surfaceBase)
        : bgColor;

    final borderRadius = BorderRadius.circular(widget.radius);
    final fallbackBorder = context.surfaceBorderColor;
    final BoxBorder? foregroundBorder = effectiveBorderColor != null
        ? Border.all(color: effectiveBorderColor)
        : (hasSurfaceShadow && fallbackBorder != null
              ? Border.all(
                  color: _isHovered && isEnabled
                      ? colors.borderHover
                      : fallbackBorder,
                )
              : null);

    final effectivePadding =
        widget.padding ??
        (AppPillMetrics.isPillRadius(widget.radius)
            ? AppPillMetrics.paddingForContent(
                fontSize: widget.fontSize,
                lineHeight: 1.2,
                vertical: widget.height != null ? 0.0 : AppSpacing.xsSm,
                minHeight: widget.height ?? 0.0,
                normalHorizontal: AppSpacing.sm,
                leadingIconSize: widget.icon != null ? widget.iconSize : null,
              )
            : const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xsSm,
              ));

    Widget content = AnimatedContainer(
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      height: widget.height,
      padding: effectivePadding,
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

import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// [AppActionButton] 的视觉变体
enum AppActionButtonVariant {
  /// 标准次级表面按钮 (开启阴影时无框色阶 + L1 阴影，关闭阴影时自动回落 1px 描边)
  outlined,

  /// 品牌主色高亮 (强行动，如 新建 / 保存)
  primary,

  /// 危险/破坏性操作高亮 (如 删除 / 强制覆盖)
  danger,

  /// 无边框轻量行动 (如 取消 / 退出批注)
  ghost,

  /// 柔和品牌淡彩色块 (无框无影，如 新建 / 添加模型，克制突出又不刺眼)
  tonal,
}

/// 统一紧凑型带图标标签操作按钮 (阶段 3 垂直切片沉淀)
///
/// 职责：收敛设置页/工具条散落的「图标 + 文案」小按钮重复实现。
/// 代码证据出处：
/// - settings_shared.dart:150-204 (SettingsActionButton 选择/立即更新/导入)
/// - models_settings_tab.dart / presets_settings_tab.dart 操作坞按钮群
///
/// 与 [AppIconButton] 的分工：本组件是**文字标签为主的宽按钮**；
/// AppIconButton 是**纯图标方形小按钮** (24~38px)。
///
/// 参数化驱动、无业务状态；取色一律 `context.colors` 语义色。
/// 接入方案 C (L2 级直压到底 + 3D 方向倾斜 + 弹簧回正)、分级触感反馈、
/// 图标/加载态切换动效 (`09-icon-swap`)、标签切换动效 (`04-text-states-swap`)
/// 以及图标语义微动。
class AppActionButton extends StatefulWidget {
  /// 按钮文案 (纯大白话，零营销词)
  final String label;

  /// 可选前缀图标
  final IconData? icon;

  final VoidCallback? onPressed;

  final AppActionButtonVariant variant;

  /// 图标字号 (默认 15，对齐旧 SettingsActionButton)
  final double iconSize;

  /// 圆角半径，默认 [AppRadius.md] (8.0)
  final double radius;

  /// 自定义内边距，未指定时使用紧凑默认内边距
  final EdgeInsetsGeometry? padding;

  /// 可选固定宽度 (传入时直接锁定按钮外框宽)
  final double? width;

  /// 可选固定高度 (传入时覆写默认最小高度，便于与同排胶囊按钮等高对齐)
  final double? height;

  /// 按钮在不同交互/加载态下可能展示的候选文案列表；
  /// 传入后自动按最宽候选文案与加粗字重锁定文本槽位宽，防止点击或动画期按钮伸缩。
  final List<String>? stableLabels;

  /// 是否显示加载态旋转指示器 (同时禁用点击)
  final bool isLoading;

  /// 可选覆盖移动端触感反馈档位 (缺省：primary=medium, danger=heavy, 其余=light)
  final AppHapticTier? hapticTier;

  /// 是否自动获取焦点 (默认 false)
  final bool autofocus;

  const AppActionButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = AppActionButtonVariant.outlined,
    this.iconSize = 15,
    this.radius = AppRadius.md,
    this.padding,
    this.width,
    this.height,
    this.stableLabels,
    this.isLoading = false,
    this.hapticTier,
    this.autofocus = false,
  });

  @override
  State<AppActionButton> createState() => _AppActionButtonState();
}

class _AppActionButtonState extends State<AppActionButton> {
  bool _isHovered = false;
  int _iconTriggerCount = 0;

  bool _isDirectionalChevron(IconData? icon) {
    return resolveTactileIconSemantic(icon) ==
        AppTactileIconSemantic.chevronRight;
  }

  bool _isDoneIcon(IconData? icon) {
    return icon == Icons.check ||
        icon == Icons.check_rounded ||
        icon == Icons.done ||
        icon == Icons.done_rounded;
  }

  AppHapticTier _resolveHapticTier() {
    if (widget.hapticTier != null) return widget.hapticTier!;
    return switch (widget.variant) {
      AppActionButtonVariant.primary => AppHapticTier.medium,
      AppActionButtonVariant.danger => AppHapticTier.heavy,
      AppActionButtonVariant.outlined ||
      AppActionButtonVariant.ghost ||
      AppActionButtonVariant.tonal => AppHapticTier.light,
    };
  }

  @override
  void didUpdateWidget(covariant AppActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final enabled = !widget.isLoading && widget.onPressed != null;
    if (!enabled && _isHovered) {
      _isHovered = false;
    }
  }

  void _handleTap() {
    if (widget.isLoading || widget.onPressed == null) return;
    if (widget.icon != null &&
        resolveTactileIconSemantic(widget.icon) !=
            AppTactileIconSemantic.none) {
      setState(() => _iconTriggerCount++);
    }
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final enabled = !widget.isLoading && widget.onPressed != null;
    final visuallyActive = enabled || widget.isLoading;

    final foreground = switch (widget.variant) {
      AppActionButtonVariant.outlined =>
        visuallyActive ? colors.textPrimary : colors.textMuted,
      AppActionButtonVariant.primary =>
        visuallyActive ? colors.onPrimary : colors.textMuted,
      AppActionButtonVariant.danger =>
        visuallyActive ? AppChromeColors.white : colors.textMuted,
      AppActionButtonVariant.ghost =>
        visuallyActive
            ? (_isHovered && enabled
                  ? colors.textPrimary
                  : colors.textSecondary)
            : colors.textMuted,
      AppActionButtonVariant.tonal =>
        visuallyActive ? colors.primary : colors.textMuted,
    };
    final tonalSurface = AppSurfaceToneScope.surfaceColorOf(context);
    final outlinedBase = AppSurfaceToneScope.controlFillOf(context);
    final background = switch (widget.variant) {
      AppActionButtonVariant.outlined =>
        visuallyActive
            ? (_isHovered && enabled
                  ? context.controlHoverOver(outlinedBase)
                  : outlinedBase)
            : context.tintSurface(
                colors.mutedBackground,
                alpha: AppOpacity.mutedFill,
                surface: tonalSurface,
              ),
      AppActionButtonVariant.primary =>
        visuallyActive
            ? (_isHovered && enabled ? colors.primaryDark : colors.primary)
            : colors.mutedBackground,
      AppActionButtonVariant.danger =>
        visuallyActive
            ? (_isHovered && enabled
                  ? context.tintSurface(
                      context.isDarkMode
                          ? AppChromeColors.white
                          : AppChromeColors.black,
                      alpha: AppOpacity.tintSubtle,
                      surface: colors.error,
                    )
                  : colors.error)
            : colors.mutedBackground,
      AppActionButtonVariant.ghost =>
        (_isHovered && enabled)
            ? context.ghostHoverColor
            : colors.textPrimary.withValues(alpha: 0),
      AppActionButtonVariant.tonal =>
        visuallyActive
            ? (_isHovered && enabled
                  ? context.tintSurface(
                      colors.primary,
                      alpha: AppOpacity.tintStrong,
                      surface: tonalSurface,
                    )
                  : context.flattenOn(colors.primaryTint, tonalSurface))
            : colors.mutedBackground,
    };
    final fallbackBorder = context.surfaceBorderColor;
    // 次级表面按钮遵循全站「默认靠阴影，关闭阴影用描边」规范；
    // 纯语义色块 (primary/danger/tonal) 与透明 ghost 均不画冗余描边。
    final Color? borderColor = switch (widget.variant) {
      AppActionButtonVariant.outlined when fallbackBorder != null =>
        visuallyActive
            ? (_isHovered && enabled ? colors.borderHover : fallbackBorder)
            : colors.borderSubtle,
      _ => null,
    };

    final textStyle = TextStyle(
      fontSize: 12,
      height: 1.2,
      leadingDistribution: TextLeadingDistribution.even,
      fontWeight:
          widget.variant == AppActionButtonVariant.primary ||
              widget.variant == AppActionButtonVariant.danger ||
              widget.variant == AppActionButtonVariant.tonal
          ? FontWeight.w600
          : FontWeight.w500,
      color: foreground,
    );

    final text = AppTextSwap(
      text: widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      alignment: Alignment.center,
      enableBlur: false,
      style: textStyle,
    );

    final double? lockedLabelWidth =
        widget.width == null &&
            widget.stableLabels != null &&
            widget.stableLabels!.isNotEmpty
        ? AppIconLabel.measureMaxTextWidth(
            context,
            labels: <String>[widget.label, ...widget.stableLabels!],
            style: textStyle,
            maxFontWeight: FontWeight.w600,
          )
        : null;

    Widget buildLoader() {
      final dotSize = (widget.iconSize * 0.15).clamp(1.2, 3.0);
      final gap = (widget.iconSize * 0.10).clamp(0.8, 2.0);
      return SizedBox(
        key: const ValueKey('loading'),
        width: widget.iconSize,
        height: widget.iconSize,
        child: Center(
          child: AppMatrixDotLoader(
            variant: AppMatrixDotVariant.orbit,
            rounded: true,
            dotSize: dotSize,
            gap: gap,
            activeColor: foreground,
            baseColor: foreground.withValues(alpha: AppOpacity.borderSubtle),
          ),
        ),
      );
    }

    Widget? leading;
    if (widget.icon != null) {
      final Widget rawIcon;
      if (widget.isLoading) {
        rawIcon = buildLoader();
      } else if (_isDoneIcon(widget.icon)) {
        rawIcon = AppSuccessCheck(
          key: ValueKey<IconData>(widget.icon!),
          size: widget.iconSize,
          strokeWidth: 2.0,
          color: foreground,
          bobDistance: 3.0,
        );
      } else {
        final iconWidget = Icon(
          widget.icon,
          key: ValueKey<IconData>(widget.icon!),
          size: widget.iconSize,
          color: foreground,
        );
        if (_isDirectionalChevron(widget.icon)) {
          final shiftDx = (_isHovered && enabled && !reduceMotion) ? 2.0 : 0.0;
          rawIcon = TweenAnimationBuilder<double>(
            key: ValueKey<IconData>(widget.icon!),
            tween: Tween<double>(end: shiftDx),
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            builder: (context, dx, child) {
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: iconWidget,
          );
        } else {
          rawIcon = iconWidget;
        }
      }

      leading = AppTactileIconMotion(
        icon: widget.isLoading ? null : widget.icon,
        triggerCount: _iconTriggerCount,
        child: AppIconSwap(
          swapKey: widget.isLoading ? 'loading' : widget.icon,
          enableBlur: false,
          child: rawIcon,
        ),
      );
    }

    final effectivePadding =
        widget.padding ??
        (AppPillMetrics.isPillRadius(widget.radius)
            ? AppPillMetrics.padding(
                height: widget.height ?? 32.0,
                normalHorizontal: AppSpacing.smMd,
                vertical: widget.height != null ? 0.0 : AppSpacing.sm,
                leadingIconSize: leading != null ? widget.iconSize : null,
              )
            : (widget.height != null
                  ? const EdgeInsets.symmetric(horizontal: AppSpacing.md)
                  : const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    )));

    final Widget textSlot = lockedLabelWidth != null && lockedLabelWidth > 0
        ? ConstrainedBox(
            constraints: BoxConstraints(minWidth: lockedLabelWidth),
            child: text,
          )
        : text;

    // 无图标按钮进入加载态时原地覆盖居中指示器，不动态插入前导槽位以免按钮突然变宽
    final Widget innerContent = leading != null
        ? AppIconLabel(
            leading: leading,
            label: widget.label,
            labelWidget: text,
            minLabelWidth: lockedLabelWidth,
            gap: AppSpacing.xs,
            style: textStyle,
          )
        : Stack(
            alignment: Alignment.center,
            children: [
              AnimatedOpacity(
                opacity: widget.isLoading ? 0.0 : 1.0,
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                child: textSlot,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: AppIconSwap(
                      swapKey: widget.isLoading,
                      enableBlur: false,
                      child: widget.isLoading
                          ? buildLoader()
                          : const SizedBox.shrink(key: ValueKey('idle')),
                    ),
                  ),
                ),
              ),
            ],
          );

    final List<BoxShadow> boxShadow = switch (widget.variant) {
      AppActionButtonVariant.outlined when visuallyActive =>
        context.shadowControl,
      _ => const <BoxShadow>[],
    };
    final borderRadius = BorderRadius.circular(widget.radius);

    final surface = AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      width: widget.width,
      height: widget.height,
      constraints: widget.height != null
          ? BoxConstraints(minHeight: widget.height!, maxHeight: widget.height!)
          : const BoxConstraints(minHeight: 32),
      padding: effectivePadding,
      decoration: BoxDecoration(
        color: background.a == 0 ? null : background,
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      foregroundDecoration: borderColor != null
          ? BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(color: borderColor),
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [Flexible(child: innerContent)],
      ),
    );

    Widget button = AppTactilePressable(
      tier: AppTactileTier.button,
      hapticTier: _resolveHapticTier(),
      enabled: enabled,
      autofocus: widget.autofocus,
      focusBorderRadius: BorderRadius.circular(widget.radius),
      onTap: enabled ? _handleTap : null,
      child: surface,
    );

    button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: enabled ? (_) => setState(() => _isHovered = true) : null,
      onExit: (_) {
        if (_isHovered) setState(() => _isHovered = false);
      },
      child: button,
    );

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: widget.label,
      child: button,
    );
  }
}

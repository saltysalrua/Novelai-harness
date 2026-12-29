import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// [AppIconButton] 的视觉变体
enum AppIconButtonVariant {
  /// 白底/卡片底轻描边 (标准操作按钮，如卡片右侧快捷操作)
  outlined,

  /// 浮层轻阴影 (悬浮于画布或半透明背景上的操作按钮)
  elevated,

  /// 品牌主色高亮 (主行动按钮，如发送或确定键)
  primary,

  /// 幽灵按钮/中性纯图标 (无外框无底色，仅 Hover 时显现背景)
  ghost,

  /// 无框浅底色阶按钮 (柔和浅底 `mutedBackground`，零描边，适合窄屏工具图标与弹窗关闭/返回圆钮)
  tonal,

  /// 独立毛玻璃悬浮圆钮 (整颗毛玻璃底盘/边框/阴影纳入按压缩放与 3D 倾斜)
  glass,

  /// 新款无框色阶悬浮圆钮 (实底色阶 + L2 自适应阴影，纯扁平模式自动回落 1px 细描边)
  floating,
}

/// 统一紧凑型方形操作按钮 (AppIconButton)
///
/// 代码证据出处：
/// - `prompt_combo_card.dart:90-111` (_ActionIconButton 28x28 / 32x32 白底描边)
/// - `model_card.dart:82-112` (28x28 模型操作键)
/// - `skill_card.dart:104-153` 与 `tool_card.dart:108-150` (26x26 技能/工具卡按钮)
/// - `canvas_overlays.dart:265-290` (HistoryToggleButton 38x38 浮层阴影按钮)
/// - `resolution_pad_picker.dart:178-237` (36x38 方向与宽高交换键)
/// - `agent_chat_card.dart:358-367` (28x28 对话卡操作按钮)
/// - `agent_chat_input_bar.dart:504-557` (36x36 附件与发送键)
/// - `settings_shared.dart:150-204` (SettingsActionButton 操作键)
///
/// 核心职责：
/// 统一全工程散落的 24/28/32/36/38px 紧凑方形图标按钮，
/// 提供白底描边、浮层阴影、主色高亮与幽灵无框四套视觉风格，内置 Tooltip 与禁用态。
class AppIconButton extends StatefulWidget {
  /// 按钮图标
  final IconData icon;

  /// 点击事件；为 null 时自动呈现禁用态
  final VoidCallback? onPressed;

  /// 悬停提示文字 (可选)
  final String? tooltip;

  /// 无障碍语义名称 (缺省回退至 [tooltip]，适合纯图标按钮提供简短语义名 + 详细悬停提示)
  final String? semanticsLabel;

  /// 按钮外观尺寸 (方形边长)，默认 28.0
  final double size;

  /// 图标大小；若未指定则自动按 [size] 的 0.54 等比缩放
  final double? iconSize;

  /// 视觉变体，默认 [AppIconButtonVariant.outlined]
  final AppIconButtonVariant variant;

  /// 自定义图标颜色 (覆盖变体预设)
  final Color? iconColor;

  /// 自定义背景色 (覆盖变体预设)
  final Color? backgroundColor;

  /// 自定义边框颜色 (覆盖变体预设)
  final Color? borderColor;

  /// 圆角半径，默认 [AppRadius.md] (8.0)
  final double radius;

  /// 是否启用按钮交互，默认 true
  final bool enabled;

  /// 是否处于忙碌/加载态 (供 [AppAsyncIconButton] 复用：禁止点击但保留非禁用底色与边框)
  final bool busy;

  /// 自定义内部内容构建器 (缺省渲染 [AppIconSwap] 图标)
  final Widget Function(BuildContext context, Color fgColor, double iconSize)?
  contentBuilder;

  /// 可选覆盖移动端触感反馈档位 (缺省：心形/主色按钮=medium，其余=light)
  final AppHapticTier? hapticTier;

  const AppIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.semanticsLabel,
    this.size = 28.0,
    this.iconSize,
    this.variant = AppIconButtonVariant.outlined,
    this.iconColor,
    this.backgroundColor,
    this.borderColor,
    this.radius = AppRadius.md,
    this.enabled = true,
    this.busy = false,
    this.contentBuilder,
    this.hapticTier,
  }) : assert(
         (semanticsLabel != null && semanticsLabel != '') ||
             (tooltip != null && tooltip != ''),
         'AppIconButton requires a non-empty semanticsLabel or tooltip for accessibility.',
       );

  @override
  State<AppIconButton> createState() => _AppIconButtonState();
}

class _AppIconButtonState extends State<AppIconButton> {
  bool _isHovered = false;
  int _iconTriggerCount = 0;

  AppHapticTier _resolveHapticTier() {
    if (widget.hapticTier != null) return widget.hapticTier!;
    if (widget.variant == AppIconButtonVariant.primary ||
        resolveTactileIconSemantic(widget.icon) ==
            AppTactileIconSemantic.favorite) {
      return AppHapticTier.medium;
    }
    return AppHapticTier.light;
  }

  void _handleTap() {
    if (!(widget.enabled && !widget.busy && widget.onPressed != null)) return;
    if (resolveTactileIconSemantic(widget.icon) !=
        AppTactileIconSemantic.none) {
      setState(() => _iconTriggerCount++);
    }
    widget.onPressed!();
  }

  @override
  void didUpdateWidget(covariant AppIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!(widget.enabled && !widget.busy && widget.onPressed != null) &&
        _isHovered) {
      _isHovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isInteractive =
        widget.enabled && !widget.busy && widget.onPressed != null;
    final showActiveSurface = isInteractive || widget.busy;

    final double effectiveIconSize =
        widget.iconSize ?? (widget.size * 0.54).clamp(12.0, 24.0);

    final fallbackBorder = context.flatFallbackBorderColor;
    final controlBase = AppSurfaceToneScope.controlFillOf(context);
    final surfaceBase = AppSurfaceToneScope.surfaceColorOf(context);
    final outlinedBase = widget.backgroundColor ?? controlBase;
    final elevatedBase = widget.backgroundColor ?? colors.cardBackground;
    final tonalBase = widget.backgroundColor ?? controlBase;
    // 计算各变体下的默认背景、边框、前景色与阴影
    final (
      Color bg,
      Color border,
      Color fg,
      List<BoxShadow>? shadow,
    ) = switch (widget.variant) {
      AppIconButtonVariant.outlined => (
        _isHovered && isInteractive
            ? context.controlHoverOver(outlinedBase)
            : outlinedBase,
        widget.borderColor ??
            (_isHovered && isInteractive
                ? colors.borderHover
                : colors.borderDefault),
        widget.iconColor ??
            (_isHovered && isInteractive
                ? colors.textPrimary
                : colors.textSecondary),
        isInteractive && _isHovered ? context.shadowSubtle : null,
      ),
      AppIconButtonVariant.elevated => (
        _isHovered && isInteractive
            ? context.controlHoverOver(elevatedBase)
            : elevatedBase,
        widget.borderColor ?? colors.borderSubtle,
        widget.iconColor ??
            (_isHovered && isInteractive ? colors.primary : colors.textPrimary),
        isInteractive ? context.shadowSubtle : null,
      ),
      AppIconButtonVariant.primary => (
        widget.backgroundColor ??
            (_isHovered && isInteractive ? colors.primaryDark : colors.primary),
        widget.borderColor ?? Colors.transparent,
        widget.iconColor ?? colors.onPrimary,
        isInteractive && _isHovered && !context.isDarkMode
            ? context.shadowSubtle
            : null,
      ),
      AppIconButtonVariant.ghost => (
        widget.backgroundColor ??
            (_isHovered && isInteractive
                ? context.ghostHoverColor
                : Colors.transparent),
        widget.borderColor ?? Colors.transparent,
        widget.iconColor ??
            (_isHovered && isInteractive
                ? colors.textPrimary
                : colors.textSecondary),
        null,
      ),
      AppIconButtonVariant.tonal => (
        _isHovered && isInteractive
            ? context.controlHoverOver(tonalBase)
            : tonalBase,
        widget.borderColor ??
            (fallbackBorder != null
                ? (_isHovered && isInteractive
                      ? colors.borderHover
                      : fallbackBorder)
                : colors.borderSubtle),
        widget.iconColor ??
            (_isHovered && isInteractive
                ? colors.textPrimary
                : colors.textSecondary),
        showActiveSurface ? context.shadowControl : null,
      ),
      AppIconButtonVariant.glass || AppIconButtonVariant.floating => (
        widget.backgroundColor ?? Colors.transparent,
        widget.borderColor ?? Colors.transparent,
        widget.iconColor ??
            (_isHovered && isInteractive
                ? colors.textPrimary
                : colors.textSecondary),
        null,
      ),
    };

    final isGhost = widget.variant == AppIconButtonVariant.ghost;
    final isGlass = widget.variant == AppIconButtonVariant.glass;
    final isFloating = widget.variant == AppIconButtonVariant.floating;
    final Color? rawBg = showActiveSurface
        ? (bg.a == 0 ? null : bg)
        : (isGhost || isGlass || isFloating
              ? null
              : context.tintSurface(
                  colors.mutedBackground,
                  alpha: AppOpacity.half,
                  surface: surfaceBase,
                ));
    final bool hasShadow = rawBg != null && shadow != null && shadow.isNotEmpty;
    final Color? effectiveBg = hasShadow
        ? context.flattenOn(rawBg, surfaceBase)
        : rawBg;
    final effectiveFg = showActiveSurface
        ? fg
        : colors.textMuted.withValues(alpha: AppOpacity.disabled);
    final effectiveBorder = showActiveSurface
        ? border
        : (isGhost || isGlass || isFloating
              ? Colors.transparent
              : colors.borderSubtle);

    final Widget iconChild = widget.contentBuilder != null
        ? widget.contentBuilder!(context, effectiveFg, effectiveIconSize)
        : AppIconSwap(
            swapKey: widget.icon,
            enableBlur: false,
            child: Icon(
              widget.icon,
              key: ValueKey<IconData>(widget.icon),
              size: effectiveIconSize,
              color: effectiveFg,
            ),
          );

    final Widget innerIcon = AppTactileIconMotion(
      icon: widget.busy ? null : widget.icon,
      triggerCount: _iconTriggerCount,
      child: iconChild,
    );

    final Widget surface;
    if (isGlass || isFloating) {
      // 悬浮独立按钮：将整颗底盘/阴影纳入 AppTactilePressable 内部，
      // 按下时整颗圆形底盘、阴影与图标一体缩放倾斜。
      final Color? floatingBg;
      if (isFloating) {
        final baseBg =
            widget.backgroundColor ??
            (context.isDarkMode
                ? colors.elevatedBackground
                : colors.cardBackground);
        floatingBg = _isHovered && isInteractive
            ? context.neutralHoverOver(
                baseBg,
                lightAlpha: AppOpacity.hoverLight,
                darkAlpha: AppOpacity.hoverDark,
              )
            : baseBg;
      } else {
        floatingBg =
            widget.backgroundColor ??
            (_isHovered && isInteractive
                ? context.tintSurface(
                    colors.mutedBackground,
                    alpha: AppOpacity.mutedSoft,
                  )
                : null);
      }
      surface = AppFloatingDock(
        surface: isFloating
            ? AppFloatingDockSurface.tonalPill
            : AppFloatingDockSurface.glassPill,
        radius: widget.radius,
        padding: EdgeInsets.zero,
        backgroundColor: floatingBg,
        borderColor: widget.borderColor,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Center(child: innerIcon),
        ),
      );
    } else {
      surface = AnimatedContainer(
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: effectiveBg,
          borderRadius: BorderRadius.circular(widget.radius),
          border: effectiveBorder.a > 0
              ? Border.all(color: effectiveBorder)
              : null,
          boxShadow: hasShadow ? shadow : null,
        ),
        alignment: Alignment.center,
        child: innerIcon,
      );
    }

    Widget button = AppTactilePressable(
      tier: AppTactileTier.micro,
      hapticTier: _resolveHapticTier(),
      enabled: isInteractive,
      focusBorderRadius: BorderRadius.circular(widget.radius),
      onTap: isInteractive ? _handleTap : null,
      child: surface,
    );

    button = MouseRegion(
      cursor: isInteractive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: isInteractive ? (_) => setState(() => _isHovered = true) : null,
      onExit: (_) {
        if (_isHovered) setState(() => _isHovered = false);
      },
      child: button,
    );

    button = AppMinHitTarget(minWidth: 24.0, minHeight: 24.0, child: button);

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      button = AppTooltip(
        message: widget.tooltip!,
        excludeFromSemantics: true,
        child: button,
      );
    }

    // A tooltip alone is help text on macOS, not the button's accessible name.
    return Semantics(
      container: true,
      button: true,
      enabled: isInteractive,
      label: widget.semanticsLabel ?? widget.tooltip,
      child: button,
    );
  }
}

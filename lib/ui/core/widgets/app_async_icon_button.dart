import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 统一带异步加载、成功绿色对勾与拦截连击指示的图标按钮 (复用于 [AppIconButton] 外壳)
///
/// 在 `isLoading == true` 时通过 [AppIconSwap] 平滑将图标过渡为微型
/// [AppMatrixDotLoader]，自动拦截重复连击与并发触发；在 `isSuccess == true` 时
/// 平滑切换为 [AppSuccessCheck] 绿色对勾路径描边动画。
class AppAsyncIconButton extends StatelessWidget {
  final bool isLoading;
  final bool isSuccess;
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final String? loadingTooltip;
  final double size;
  final double? iconSize;
  final double loadingIndicatorSize;
  final double loadingStrokeWidth;
  final AppIconButtonVariant variant;
  final Color? iconColor;
  final Color? loadingColor;
  final Color? successColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double radius;
  final bool enabled;

  const AppAsyncIconButton({
    super.key,
    required this.isLoading,
    this.isSuccess = false,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.loadingTooltip,
    this.size = 28.0,
    this.iconSize,
    this.loadingIndicatorSize = 14.0,
    this.loadingStrokeWidth = 2.0,
    this.variant = AppIconButtonVariant.outlined,
    this.iconColor,
    this.loadingColor,
    this.successColor,
    this.backgroundColor,
    this.borderColor,
    this.radius = AppRadius.md,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effectiveLoadingColor =
        loadingColor ??
        (variant == AppIconButtonVariant.primary
            ? colors.onPrimary
            : colors.primary);
    final effectiveSuccessColor = successColor ?? colors.success;
    final currentTooltip = isLoading ? (loadingTooltip ?? tooltip) : tooltip;
    final Object swapKey = isLoading
        ? 'loading'
        : (isSuccess ? 'success' : icon);

    return AppIconButton(
      icon: icon,
      onPressed: onPressed,
      tooltip: currentTooltip,
      size: size,
      iconSize: iconSize,
      variant: variant,
      iconColor: iconColor,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      radius: radius,
      enabled: enabled,
      busy: isLoading,
      contentBuilder: (_, fgColor, resolvedIconSize) => AppIconSwap(
        swapKey: swapKey,
        duration: AppMotionDurations.fast,
        enableBlur: false,
        child: isLoading
            ? SizedBox(
                key: const ValueKey('loading'),
                width: loadingIndicatorSize,
                height: loadingIndicatorSize,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: (loadingIndicatorSize * 0.15).clamp(1.2, 3.0),
                    gap: (loadingIndicatorSize * 0.10).clamp(0.8, 2.0),
                    activeColor: effectiveLoadingColor,
                    baseColor: effectiveLoadingColor.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                  ),
                ),
              )
            : (isSuccess
                  ? AppSuccessCheck(
                      key: const ValueKey('success'),
                      size: resolvedIconSize,
                      strokeWidth: 2.0,
                      color: effectiveSuccessColor,
                      bobDistance: 3.0,
                    )
                  : Icon(
                      icon,
                      key: ValueKey<IconData>(icon),
                      size: resolvedIconSize,
                      color: fgColor,
                    )),
      ),
    );
  }
}

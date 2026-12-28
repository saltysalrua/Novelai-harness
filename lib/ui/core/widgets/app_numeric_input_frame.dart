import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// Shared focus-aware container primitive for numeric input capsules.
///
/// Renders consistent border and fill tokens across `AppNumberSlider`, Studio
/// seed controls, and `_DimensionInputField`:
/// - Enabled & unfocused: `cardBackground` fill, `1.0`px `borderDefault` border.
/// - Enabled & focused: `cardBackground` fill, `1.5`px `borderFocus` border.
/// - Disabled: `mutedBackground` fill, `1.0`px `borderSubtle` border.
class AppNumericInputFrame extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry? alignment;
  final bool enabled;
  final bool isFocused;
  final double radius;

  const AppNumericInputFrame({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.alignment,
    this.enabled = true,
    this.isFocused = false,
    this.radius = AppRadius.md,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final showFocus = enabled && isFocused;
    final fillColor = enabled ? colors.cardBackground : colors.mutedBackground;
    final borderColor = !enabled
        ? colors.borderSubtle
        : (showFocus ? colors.borderFocus : colors.borderDefault);
    final borderWidth = showFocus ? 1.5 : 1.0;

    final borderRadius = BorderRadius.circular(radius);

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      width: width,
      height: height,
      padding: padding,
      alignment: alignment,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: borderRadius,
        border: Border.all(color: Colors.transparent, width: 1.0),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: child,
    );
  }
}

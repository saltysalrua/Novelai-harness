import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

/// 语义表面阴影层级：统一映射至 `context.shadowControl` / `shadowSurface` / `shadowPanel`。
enum AppSurfaceElevation {
  /// 无阴影（仅色阶底色或显式边框）
  none,

  /// L1 控件层轻量阴影 (`context.shadowControl`)
  control,

  /// L2 分组/卡片层贴地阴影 (`context.shadowSurface`)
  surface,

  /// L3 主面板层三层阴影 (`context.shadowPanel`)
  panel,
}

/// Notion 风格无框轻底分组容器 (`elevatedBackground` + 圆角 + 自适应扁平兜底边框 + 语义表面层级)。
///
/// 统一封装 `AppSurfaceToneScope`、`context.flatFallbackBorder` 与 `AppSurfaceElevation`，
/// 并在启用圆角裁剪 (`clipBehavior != Clip.none`) 时将边框绘制于 `foregroundDecoration` 防止子内容压边。
class AppSoftContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final BorderRadiusGeometry? borderRadius;
  final Color? backgroundColor;
  final AppSurfaceElevation elevation;
  final double? width;
  final BoxConstraints? constraints;
  final Clip clipBehavior;
  final BoxBorder? border;

  const AppSoftContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.margin,
    this.radius = AppRadius.lg,
    this.borderRadius,
    this.backgroundColor,
    this.elevation = AppSurfaceElevation.surface,
    this.width = double.infinity,
    this.constraints,
    this.clipBehavior = Clip.none,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final resolvedColor = backgroundColor ?? colors.elevatedBackground;
    final resolvedRadius = borderRadius ?? BorderRadius.circular(radius);
    final resolvedShadows = switch (elevation) {
      AppSurfaceElevation.none => null,
      AppSurfaceElevation.control => context.shadowControl,
      AppSurfaceElevation.surface => context.shadowSurface,
      AppSurfaceElevation.panel => context.shadowPanel,
    };
    final resolvedBorder =
        border ??
        (elevation != AppSurfaceElevation.none
            ? context.flatFallbackBorder
            : null);
    final tone = resolvedColor == colors.elevatedBackground
        ? AppSurfaceTone.elevated
        : AppSurfaceTone.card;
    final paintBorderInForeground =
        clipBehavior != Clip.none && resolvedBorder != null;

    return Container(
      width: width,
      margin: margin,
      padding: padding,
      constraints: constraints,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: resolvedColor,
        borderRadius: resolvedRadius,
        border: paintBorderInForeground ? null : resolvedBorder,
        boxShadow: resolvedShadows,
      ),
      foregroundDecoration: paintBorderInForeground
          ? BoxDecoration(borderRadius: resolvedRadius, border: resolvedBorder)
          : null,
      child: AppSurfaceToneScope(tone: tone, child: child),
    );
  }
}

/// 条件展开子项包装容器：与父选项左缘垂直对齐（零左侧缩进留空），
/// 避免手机端与多层条件展开时出现错位与额外空白。
class AppNestedGroup extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const AppNestedGroup({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    if (padding == null) return child;
    return Padding(padding: padding!, child: child);
  }
}

/// 统一响应式卡片网格 (自动按 270px 基准排布 1~4 列)
class AppResponsiveGrid extends StatelessWidget {
  final int itemCount;
  final Widget Function(int index, double cardWidth) itemBuilder;
  final double minCardWidth;
  final int maxColumns;
  final double spacing;

  const AppResponsiveGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.minCardWidth = 270.0,
    this.maxColumns = 4,
    this.spacing = 10.0,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / minCardWidth).floor().clamp(
          1,
          maxColumns,
        );
        final cardWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < itemCount; i++) itemBuilder(i, cardWidth),
          ],
        );
      },
    );
  }
}

/// 无套娃单行分组列表项：用于设置目录行、模型总览入口、默认模型摘要行等。
class AppGroupedRowTile extends StatelessWidget {
  final String title;
  final IconData? leadingIcon;
  final String? valueText;
  final bool valueMonospace;
  final Widget? trailing;
  final bool showChevron;
  final bool isSelected;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  const AppGroupedRowTile({
    super.key,
    required this.title,
    this.leadingIcon,
    this.valueText,
    this.valueMonospace = true,
    this.trailing,
    this.showChevron = true,
    this.isSelected = false,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);
    final fgColor = isSelected ? colors.primary : colors.textPrimary;

    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      constraints: const BoxConstraints(minHeight: 40),
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: padding,
      backgroundColor: isSelected ? colors.primaryTint : Colors.transparent,
      hoverColor: isSelected
          ? colors.primaryTint
          : context.groupedRowHoverColor,
      semanticButton: onTap != null,
      semanticSelected: isSelected ? true : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final titleStyle = TextStyle(
            fontSize: 13.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: fgColor,
          );
          final valueStyle = TextStyle(
            fontSize: 12,
            fontFamily: valueMonospace ? AppTheme.monoFontFamily : null,
            fontFamilyFallback: valueMonospace
                ? AppTheme.monoFontFamilyFallback
                : null,
            color: isSelected ? colors.primary : colors.textSecondary,
          );

          var useTwoLines = false;
          if (valueText != null &&
              constraints.maxWidth.isFinite &&
              constraints.maxWidth < 460) {
            final direction = Directionality.of(context);
            final scaler = MediaQuery.textScalerOf(context);
            final titlePainter = TextPainter(
              text: TextSpan(text: title, style: titleStyle),
              maxLines: 1,
              textDirection: direction,
              textScaler: scaler,
            )..layout();
            final valuePainter = TextPainter(
              text: TextSpan(text: valueText, style: valueStyle),
              maxLines: 1,
              textDirection: direction,
              textScaler: scaler,
            )..layout();
            final extraWidth =
                (leadingIcon != null ? 16.0 + AppSpacing.sm : 0.0) +
                AppSpacing.md +
                (showChevron ? AppSpacing.xs + 17.0 : 0.0);
            useTwoLines =
                titlePainter.width + valuePainter.width + extraWidth >
                constraints.maxWidth;
          }

          if (useTwoLines) {
            return Row(
              children: [
                if (leadingIcon != null) ...[
                  Icon(
                    leadingIcon,
                    size: 16,
                    color: isSelected ? colors.primary : colors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        valueText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  trailing!,
                ],
                if (showChevron) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: isSelected ? colors.primary : colors.textMuted,
                  ),
                ],
              ],
            );
          }

          return Row(
            children: [
              if (leadingIcon != null) ...[
                Icon(
                  leadingIcon,
                  size: 16,
                  color: isSelected ? colors.primary : colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Flexible(
                flex: valueText != null ? 0 : 1,
                fit: valueText != null ? FlexFit.loose : FlexFit.tight,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
              ),
              if (valueText != null) ...[
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    valueText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: valueStyle,
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.xs),
                trailing!,
              ],
              if (showChevron) ...[
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: isSelected ? colors.primary : colors.textMuted,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

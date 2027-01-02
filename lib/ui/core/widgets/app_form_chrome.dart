import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 表单行分段单选条：精确校准 36px 高度，用于 2~3 个短互斥枚举
/// (如主题模式 / 强调色来源 / 背景色模式 / RTX 倍率 / 历史图片保留策略)，
/// 让「少选项直接切换」的形式与功能精准匹配，免去多余的下拉弹层点击。
class AppFormSegmentedControl<T> extends StatelessWidget {
  final T selectedValue;
  final List<AppSegmentedItem<T>> items;
  final ValueChanged<T>? onValueChanged;
  final EdgeInsetsGeometry? itemPadding;

  /// 是否强制均分满宽排布；为 null 时仅在窄屏堆叠表单 (`AppFormStackedScope`) 且选项 <= 3 时均分铺满，
  /// 其余场景自动贴合选项内容宽度，不在右侧残留空轨道。
  final bool? expand;

  const AppFormSegmentedControl({
    super.key,
    required this.selectedValue,
    required this.items,
    required this.onValueChanged,
    this.itemPadding,
    this.expand,
  });

  @override
  Widget build(BuildContext context) {
    final shouldExpand =
        expand ?? (AppFormStackedScope.isStacked(context) && items.length <= 3);
    return AppSegmentedCardBar<T>(
      items: items,
      selectedValue: selectedValue,
      onValueChanged: onValueChanged,
      expand: shouldExpand,
      scrollable: !shouldExpand,
      radius: AppRadius.md,
      fontSize: 12,
      iconSize: 13.5,
      minHeight: 32,
      trackPadding: const EdgeInsets.all(AppSpacing.xxs),
      itemPadding:
          itemPadding ??
          EdgeInsets.symmetric(
            horizontal: shouldExpand ? AppSpacing.xs : AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
    );
  }
}

/// 统一内联状态反馈条 (连接测试 / 索引同步 / 错误提示复用)
class AppStatusBanner extends StatelessWidget {
  final bool isSuccess;
  final String message;

  const AppStatusBanner({
    super.key,
    required this.isSuccess,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = isSuccess ? colors.success : colors.error;
    return Row(
      children: [
        Icon(
          isSuccess
              ? Icons.check_circle_outline_rounded
              : Icons.error_outline_rounded,
          size: 14,
          color: color,
        ),
        const SizedBox(width: AppSpacing.xsSm),
        Expanded(
          child: Text(message, style: TextStyle(fontSize: 12, color: color)),
        ),
      ],
    );
  }
}

/// 语义提醒横幅等级（信息 / 成功 / 警告 / 错误）
enum AppNoticeTone { info, success, warning, error }

/// 统一语义提醒横幅（供云同步冲突/警告/错误横幅、Worker 部署反馈与引导页状态提示复用）
class AppNoticeBanner extends StatelessWidget {
  final AppNoticeTone tone;
  final String message;
  final String? monoDetail;
  final IconData? icon;
  final Widget? trailing;
  final bool selectable;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double iconSize;
  final double gap;
  final double fontSize;
  final double lineHeight;
  final FontWeight? fontWeight;
  final Color? textColor;
  final Color? borderColor;
  final CrossAxisAlignment contentAlignment;
  final double? stackTrailingBreakpoint;

  const AppNoticeBanner({
    super.key,
    required this.tone,
    required this.message,
    this.monoDetail,
    this.icon,
    this.trailing,
    this.selectable = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.sm,
    ),
    this.margin,
    this.borderRadius = AppRadius.md,
    this.iconSize = 15,
    this.gap = AppSpacing.sm,
    this.fontSize = 11.5,
    this.lineHeight = 1.35,
    this.fontWeight,
    this.textColor,
    this.borderColor,
    this.contentAlignment = CrossAxisAlignment.center,
    this.stackTrailingBreakpoint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (
      IconData defaultIcon,
      Color accent,
      Color background,
      Color defaultBorder,
    ) = switch (tone) {
      AppNoticeTone.info => (
        Icons.info_outline_rounded,
        colors.primary,
        colors.primaryTint,
        colors.primary.withValues(alpha: AppOpacity.borderSubtle),
      ),
      AppNoticeTone.success => (
        Icons.check_circle_outline_rounded,
        colors.success,
        colors.success.withValues(alpha: AppOpacity.tintSubtle),
        colors.success.withValues(alpha: AppOpacity.borderSubtle),
      ),
      AppNoticeTone.warning => (
        Icons.warning_amber_rounded,
        colors.warning,
        colors.warning.withValues(alpha: AppOpacity.tintSubtle),
        colors.warning.withValues(alpha: AppOpacity.borderActive),
      ),
      AppNoticeTone.error => (
        Icons.error_outline_rounded,
        colors.error,
        colors.errorSurface,
        colors.error.withValues(alpha: AppOpacity.borderActive),
      ),
    };

    final effectiveTextStyle = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      fontWeight: fontWeight,
      color: textColor ?? colors.textPrimary,
    );
    final hasMonoDetail = monoDetail != null && monoDetail!.isNotEmpty;

    Widget buildMessageText() => selectable
        ? SelectableText(message, style: effectiveTextStyle)
        : Text(message, style: effectiveTextStyle);

    Widget buildMainRow({required bool inlineTrailing}) => Row(
      crossAxisAlignment: contentAlignment,
      children: [
        if (contentAlignment == CrossAxisAlignment.start)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Icon(icon ?? defaultIcon, size: iconSize, color: accent),
          )
        else
          Icon(icon ?? defaultIcon, size: iconSize, color: accent),
        SizedBox(width: gap),
        Expanded(child: buildMessageText()),
        if (trailing != null && inlineTrailing) ...[
          const SizedBox(width: AppSpacing.sm),
          trailing!,
        ],
      ],
    );

    Widget buildBody({required bool stackTrailing}) {
      final row = buildMainRow(inlineTrailing: !stackTrailing);
      if (!hasMonoDetail && !stackTrailing) return row;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          if (hasMonoDetail) ...[
            const SizedBox(height: AppSpacing.xsSm),
            selectable
                ? SelectableText(
                    monoDetail!,
                    style: AppTheme.monoStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  )
                : Text(
                    monoDetail!,
                    style: AppTheme.monoStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
          ],
          if (stackTrailing && trailing != null) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Align(alignment: Alignment.centerRight, child: trailing!),
          ],
        ],
      );
    }

    final child = trailing != null && stackTrailingBreakpoint != null
        ? LayoutBuilder(
            builder: (context, constraints) => buildBody(
              stackTrailing: constraints.maxWidth < stackTrailingBreakpoint!,
            ),
          )
        : buildBody(stackTrailing: false);

    return Container(
      padding: padding,
      margin: margin,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor ?? defaultBorder),
      ),
      child: child,
    );
  }
}

/// 表单小节 / 字段标题行 (11.5px 半粗 muted 文字 + 可选右侧快捷操作)
class AppFieldLabel extends StatelessWidget {
  final String label;
  final Widget? trailing;

  const AppFieldLabel({super.key, required this.label, this.trailing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 轻量内联文字操作 (如全选、全不选、复制、格式化 JSON)
class AppInlineLink extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final Color? color;

  const AppInlineLink({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? context.colors.primary;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      focusBorderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: AppSpacing.xxs,
      ),
      semanticButton: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: effectiveColor),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: effectiveColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一可选卡片外框 (供 SkillCard / ToolCard 等列表项卡片共用)
class AppSelectableItemCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String description;
  final double descriptionLineHeight;
  final bool isSelected;
  final bool showCheckbox;
  final VoidCallback? onTap;
  final List<Widget> headerTrailing;
  final Widget? subtitleTrailing;
  final List<Widget> footerLeading;
  final List<Widget> footerTrailing;
  final double? width;
  final bool outlined;

  const AppSelectableItemCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.description,
    this.descriptionLineHeight = 1.35,
    required this.isSelected,
    this.showCheckbox = true,
    this.onTap,
    this.headerTrailing = const [],
    this.subtitleTrailing,
    this.footerLeading = const [],
    this.footerTrailing = const [],
    this.width = 270,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(context);
    final surfaceBase = isOnElevated
        ? colors.cardBackground
        : colors.elevatedBackground;
    final highlighted = showCheckbox && isSelected;
    final isMuted = showCheckbox && onTap == null;
    final hasSubtitle = subtitle.trim().isNotEmpty || subtitleTrailing != null;
    final hasFooter = footerLeading.isNotEmpty || footerTrailing.isNotEmpty;
    final baseBg = isMuted
        ? context.adaptiveTintSurface(
            colors.mutedBackground,
            lightAlpha: AppOpacity.mutedHover,
            darkAlpha: AppOpacity.disabled,
            surface: surfaceBase,
          )
        : surfaceBase;
    final selectedBg = context.adaptiveTintSurface(
      colors.primary,
      lightAlpha: isMuted ? AppOpacity.hoverSubtleDark : AppOpacity.tintSubtle,
      darkAlpha: isMuted ? AppOpacity.tintSubtle : AppOpacity.selectedHoverTint,
      surface: surfaceBase,
    );
    final selectedBorder = colors.primary.withValues(
      alpha: isMuted ? AppOpacity.borderSubtle : AppOpacity.borderActive,
    );
    final selectedBorderWidth = (outlined || context.showSurfaceBorders)
        ? 1.0
        : 0.0;
    final checkboxBorderColor = isSelected
        ? (isMuted
              ? colors.primary.withValues(alpha: AppOpacity.mutedSoft)
              : colors.primary)
        : (isMuted ? colors.borderSubtle : colors.borderDefault);
    final checkboxFillColor = isSelected
        ? (isMuted
              ? colors.primary.withValues(alpha: AppOpacity.mutedSoft)
              : colors.primary)
        : null;
    final titleColor = isMuted
        ? (highlighted ? colors.textSecondary : colors.textMuted)
        : (highlighted ? colors.primary : colors.textPrimary);
    final bodyColor = isMuted ? colors.textMuted : colors.textSecondary;

    final card = AppCard(
      isSelected: highlighted,
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        headerTrailing.isNotEmpty ? AppSpacing.sm : AppSpacing.md,
        footerTrailing.isNotEmpty ? AppSpacing.sm : AppSpacing.smMd,
      ),
      radius: AppRadius.lg,
      backgroundColor: baseBg,
      borderWidth: outlined ? 1.0 : 0.0,
      selectedBorderWidth: selectedBorderWidth,
      selectedBackgroundColor: selectedBg,
      selectedBorderColor: selectedBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (showCheckbox) ...[
                AnimatedContainer(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.quick,
                  ),
                  curve: AppMotionCurves.smoothOut,
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                    border: Border.all(color: checkboxBorderColor, width: 1.5),
                    color: checkboxFillColor,
                  ),
                  child: AppIconSwap(
                    swapKey: isSelected,
                    enableBlur: false,
                    child: isSelected
                        ? Icon(
                            Icons.check,
                            key: const ValueKey<bool>(true),
                            size: 11.5,
                            color: colors.onPrimary,
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    color: titleColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (headerTrailing.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xsSm),
                ...headerTrailing,
              ],
            ],
          ),
          if (hasSubtitle) ...[
            const SizedBox(height: AppSpacing.xxs),
            Row(
              children: [
                if (subtitle.trim().isNotEmpty)
                  Expanded(
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        color: bodyColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                else
                  const Spacer(),
                ?subtitleTrailing,
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.xsSm),
          Text(
            description,
            style: TextStyle(
              fontSize: 11.5,
              color: bodyColor,
              height: descriptionLineHeight,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (hasFooter) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (footerLeading.isNotEmpty)
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: footerLeading,
                    ),
                  )
                else
                  const Spacer(),
                if (footerTrailing.isNotEmpty) ...[
                  if (footerLeading.isNotEmpty)
                    const SizedBox(width: AppSpacing.xsSm),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < footerTrailing.length; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpacing.xxs),
                        footerTrailing[i],
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
    return width != null ? SizedBox(width: width, child: card) : card;
  }
}

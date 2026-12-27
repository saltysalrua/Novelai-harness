import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 标记当前处于 [AppSettingTile] 窄屏单列折行态：
/// 内部文本输入框、密钥框、组合行与分段单选条自动忽略桌面端限宽，等宽撑满整行，
/// 彻底消灭手机端「长短不一的锯齿输入框」与「歪在左边的短分段条」。
class AppFormStackedScope extends InheritedWidget {
  const AppFormStackedScope({super.key, required super.child});

  static bool isStacked(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppFormStackedScope>() != null;

  @override
  bool updateShouldNotify(covariant AppFormStackedScope oldWidget) => false;
}

/// 表单统一尺寸标尺：收拢输入框、下拉框、分段开关、行内按钮与工具栏控件高度，
/// 彻底消灭「一大一小」「输入框与按钮基线错位」「下拉宽参差不齐」问题。
abstract final class AppFormMetrics {
  /// 表单行主控高度：单行输入框 / 密钥框 / 行内下拉框 / 行内操作钮 / 分段单选条
  static const double controlHeight = 36.0;

  /// 工具栏与小节标题尾部的紧凑控件高度：搜索框 / 排序下拉 / 筛选芯片 / 标题栏按钮
  static const double toolbarHeight = 34.0;

  /// 标准下拉框宽度 (常规配置、默认参数等单下拉行)
  static const double dropdownWidth = 180.0;

  /// 较宽下拉框宽度 (长模型名等场景)
  static const double dropdownWidthWide = 220.0;

  /// 标准文本/密钥/地址输入框宽度
  static const double fieldWidth = 260.0;

  /// 短字段输入框宽度 (维度、命名空间等)
  static const double fieldWidthCompact = 120.0;

  /// 「输入框 + 右侧操作钮」组合行最大宽度
  static const double inputActionWidth = 340.0;
}

/// 统一表单输入框装饰 (圆角 8px、轻描边与 AppDropdown / AppActionButton 保持一致、聚焦主色高亮)。
///
/// [singleLine] 为 true 且无错误文案时锁定 36px 精确高度，与同行按钮/下拉框严格齐平。
InputDecoration appSoftInputDecoration(
  BuildContext context, {
  String? hintText,
  String? errorText,
  bool readOnly = false,
  bool outlined = false,
  bool singleLine = false,
  Color? fillColor,
  EdgeInsetsGeometry? contentPadding,
  Widget? suffixIcon,
  BoxConstraints? suffixIconConstraints,
  int? errorMaxLines,
}) {
  final colors = context.colors;
  final isDark = context.isDarkMode;
  final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(context);
  final resolvedFill =
      fillColor ??
      (readOnly
          ? (isOnElevated && isDark
                ? Color.alphaBlend(
                    colors.canvasBackground.withValues(alpha: 0.45),
                    colors.cardBackground,
                  )
                : Color.alphaBlend(
                    colors.mutedBackground.withValues(alpha: 0.65),
                    colors.cardBackground,
                  ))
          : (isOnElevated ? colors.cardBackground : colors.elevatedBackground));
  final idleSide = outlined
      ? BorderSide(
          color: readOnly ? colors.borderSubtle : colors.borderDefault,
          width: 1,
        )
      : context.flatFallbackBorderSide;
  return InputDecoration(
    isDense: true,
    hintText: hintText != null && hintText.isNotEmpty ? hintText : null,
    hintStyle: TextStyle(fontSize: 12, color: colors.textMuted),
    errorText: errorText,
    errorStyle: const TextStyle(fontSize: 10.5, height: 1.15),
    errorMaxLines: errorMaxLines,
    filled: true,
    fillColor: resolvedFill,
    hoverColor: readOnly
        ? resolvedFill
        : (isOnElevated
              ? (isDark
                    ? colors.canvasBackground.withValues(alpha: 0.55)
                    : colors.mutedBackground.withValues(alpha: 0.85))
              : colors.mutedBackground.withValues(alpha: 0.55)),
    contentPadding:
        contentPadding ??
        (singleLine
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 9)
            : const EdgeInsets.symmetric(horizontal: 11, vertical: 9)),
    suffixIcon: suffixIcon,
    suffixIconConstraints:
        suffixIconConstraints ??
        (suffixIcon != null
            ? const BoxConstraints.tightFor(
                width: 34,
                height: AppFormMetrics.controlHeight,
              )
            : null),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: idleSide,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: idleSide,
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: colors.borderSubtle, width: 1),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(
        color: readOnly ? colors.borderDefault : colors.primary,
        width: 1.5,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: colors.error, width: 1.2),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: colors.error, width: 1.5),
    ),
  );
}

/// 统一文本输入框：单行默认精确 36px 高度且垂直居中，
/// 彻底统一普通文本、等宽代码、数字与密钥框的视觉尺寸与描边风格。
class AppTextField extends StatelessWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String? hintText;
  final String? errorText;
  final bool readOnly;
  final bool enabled;
  final bool outlined;
  final bool obscureText;
  final bool monospace;
  final double? width;
  final double? maxWidth;
  final int? minLines;
  final int? maxLines;
  final Color? fillColor;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final Widget? suffixIcon;
  final BoxConstraints? suffixIconConstraints;
  final int? errorMaxLines;

  const AppTextField({
    super.key,
    this.fieldKey,
    required this.controller,
    this.hintText,
    this.errorText,
    this.readOnly = false,
    this.enabled = true,
    this.outlined = false,
    this.obscureText = false,
    this.monospace = false,
    this.width,
    this.maxWidth,
    this.minLines,
    this.maxLines = 1,
    this.fillColor,
    this.inputFormatters,
    this.keyboardType,
    this.onChanged,
    this.suffixIcon,
    this.suffixIconConstraints,
    this.errorMaxLines,
  });

  bool get _isSingleLine =>
      (maxLines == 1) && (minLines == null || minLines == 1);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final singleLine = _isSingleLine;
    Widget field = TextField(
      key: fieldKey,
      controller: controller,
      readOnly: readOnly,
      enabled: enabled,
      obscureText: obscureText,
      minLines: singleLine ? null : minLines,
      maxLines: maxLines,
      expands: false,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      textAlignVertical: singleLine
          ? TextAlignVertical.center
          : TextAlignVertical.top,
      strutStyle: singleLine
          ? const StrutStyle(
              fontSize: 12,
              height: 1.5,
              leadingDistribution: TextLeadingDistribution.even,
              forceStrutHeight: true,
            )
          : null,
      style: TextStyle(
        fontSize: 12,
        height: singleLine ? 1.5 : 1.45,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamily: monospace ? AppTheme.monoFontFamily : null,
        fontFamilyFallback: monospace ? AppTheme.monoFontFamilyFallback : null,
        color: enabled ? colors.textPrimary : colors.textMuted,
      ),
      decoration: appSoftInputDecoration(
        context,
        hintText: hintText,
        errorText: errorText,
        readOnly: readOnly,
        outlined: outlined,
        singleLine: singleLine,
        fillColor: fillColor,
        suffixIcon: suffixIcon,
        suffixIconConstraints: suffixIconConstraints,
        errorMaxLines: errorMaxLines,
        contentPadding: singleLine
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 9)
            : const EdgeInsets.all(10),
      ),
    );

    if (singleLine) {
      field = Theme(
        data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard),
        child: field,
      );
    }

    if (!outlined && errorText == null) {
      field = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          boxShadow: context.shadowControl,
        ),
        child: field,
      );
    }

    final isStacked = AppFormStackedScope.isStacked(context);
    if (isStacked) {
      return SizedBox(width: double.infinity, child: field);
    }
    if (width != null) {
      return SizedBox(width: width, child: field);
    }
    if (maxWidth != null) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth!),
        child: field,
      );
    }
    return field;
  }
}

/// 带可见性切换的密钥输入框 (与 [AppTextField] 完全等高 36px)
class AppKeyField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final double? width;
  final bool soft;
  final bool outlined;
  final Color? fillColor;

  const AppKeyField({
    super.key,
    required this.controller,
    required this.hintText,
    this.width = AppFormMetrics.fieldWidth,
    this.soft = true,
    this.outlined = false,
    this.fillColor,
  });

  @override
  State<AppKeyField> createState() => _AppKeyFieldState();
}

class _AppKeyFieldState extends State<AppKeyField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final suffix = Center(
      child: AppIconButton(
        icon: _obscure
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined,
        tooltip: _obscure
            ? l10n.settingsKeyFieldShowTooltip
            : l10n.settingsKeyFieldHideTooltip,
        size: 28,
        iconSize: 15,
        variant: AppIconButtonVariant.ghost,
        iconColor: colors.textMuted,
        onPressed: () => setState(() => _obscure = !_obscure),
      ),
    );

    return AppTextField(
      controller: widget.controller,
      hintText: widget.hintText,
      outlined: widget.outlined,
      obscureText: _obscure,
      maxWidth: widget.width,
      fillColor: widget.fillColor,
      suffixIcon: suffix,
    );
  }
}

/// 等高对齐的「输入框 + 行动按钮」组合行 (两者严格锁定 36px 高度与中轴对齐)
class AppInputActionRow extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final bool readOnly;
  final bool enabled;
  final bool monospace;
  final Color? fillColor;
  final double? maxWidth;
  final String? actionLabel;
  final IconData? actionIcon;
  final AppActionButtonVariant actionVariant;
  final bool actionLoading;
  final VoidCallback? onActionPressed;
  final bool showAction;

  const AppInputActionRow({
    super.key,
    required this.controller,
    required this.hintText,
    this.readOnly = false,
    this.enabled = true,
    this.monospace = false,
    this.fillColor,
    this.maxWidth = AppFormMetrics.inputActionWidth,
    this.actionLabel,
    this.actionIcon,
    this.actionVariant = AppActionButtonVariant.outlined,
    this.actionLoading = false,
    this.onActionPressed,
    this.showAction = true,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: AppTextField(
            controller: controller,
            hintText: hintText,
            readOnly: readOnly,
            enabled: enabled,
            monospace: monospace,
            fillColor: fillColor,
          ),
        ),
        if (showAction && actionLabel != null) ...[
          const SizedBox(width: AppSpacing.sm),
          AppActionButton(
            icon: actionIcon,
            label: actionLabel!,
            variant: actionVariant,
            height: AppFormMetrics.controlHeight,
            isLoading: actionLoading,
            onPressed: onActionPressed,
          ),
        ],
      ],
    );

    if (maxWidth == null || AppFormStackedScope.isStacked(context)) {
      return row;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: row,
    );
  }
}

/// 表单行分段单选条：精确校准 36px 高度，用于 2~3 个短互斥枚举
/// (如主题模式 / 强调色来源 / 背景色模式 / RTX 倍率 / 历史图片保留策略)，
/// 让「少选项直接切换」的形式与功能精准匹配，免去多余的下拉弹层点击。
class AppFormSegmentedControl<T> extends StatelessWidget {
  final T selectedValue;
  final List<AppSegmentedItem<T>> items;
  final ValueChanged<T>? onValueChanged;
  final EdgeInsetsGeometry? itemPadding;

  const AppFormSegmentedControl({
    super.key,
    required this.selectedValue,
    required this.items,
    required this.onValueChanged,
    this.itemPadding,
  });

  @override
  Widget build(BuildContext context) {
    final expandInStacked =
        AppFormStackedScope.isStacked(context) && items.length <= 3;
    return AppSegmentedCardBar<T>(
      items: items,
      selectedValue: selectedValue,
      onValueChanged: onValueChanged,
      expand: expandInStacked,
      scrollable: !expandInStacked,
      radius: AppRadius.md,
      fontSize: 12,
      iconSize: 13.5,
      minHeight: 30,
      trackPadding: const EdgeInsets.all(3),
      itemPadding:
          itemPadding ??
          EdgeInsets.symmetric(
            horizontal: expandInStacked ? AppSpacing.xs : AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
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
        const SizedBox(width: 6),
        Expanded(
          child: Text(message, style: TextStyle(fontSize: 12, color: color)),
        ),
      ],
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

/// Notion 风格无框轻底分组容器 (`elevatedBackground` + 圆角，零描边低噪)
class AppSoftContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  const AppSoftContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppRadius.lg,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final resolvedColor = color ?? colors.elevatedBackground;
    final tone = resolvedColor == colors.elevatedBackground
        ? AppSurfaceTone.elevated
        : AppSurfaceTone.card;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: resolvedColor,
        borderRadius: BorderRadius.circular(radius),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowSurface,
      ),
      child: AppSurfaceToneScope(tone: tone, child: child),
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
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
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
    this.width = 270,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(context);
    final surfaceBase = isOnElevated
        ? colors.cardBackground
        : colors.elevatedBackground;
    final highlighted = showCheckbox && isSelected;
    final isMuted = showCheckbox && onTap == null;
    final baseBg = isMuted
        ? Color.alphaBlend(
            colors.mutedBackground.withValues(alpha: isDark ? 0.45 : 0.6),
            surfaceBase,
          )
        : surfaceBase;
    final selectedBg = Color.alphaBlend(
      colors.primary.withValues(
        alpha: isMuted ? (isDark ? 0.08 : 0.05) : (isDark ? 0.14 : 0.08),
      ),
      surfaceBase,
    );
    final selectedBorder = colors.primary.withValues(
      alpha: isMuted ? (isDark ? 0.34 : 0.28) : (isDark ? 0.65 : 0.55),
    );
    final checkboxBorderColor = isSelected
        ? (isMuted ? colors.primary.withValues(alpha: 0.55) : colors.primary)
        : (isMuted ? colors.borderSubtle : colors.borderDefault);
    final checkboxFillColor = isSelected
        ? (isMuted ? colors.primary.withValues(alpha: 0.55) : colors.primary)
        : null;
    final titleColor = isMuted
        ? (highlighted ? colors.textSecondary : colors.textMuted)
        : (highlighted ? colors.primary : colors.textPrimary);
    final bodyColor = isMuted ? colors.textMuted : colors.textSecondary;

    final card = AppCard(
      isSelected: highlighted,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.sm, 10),
      radius: AppRadius.lg,
      backgroundColor: baseBg,
      borderWidth: outlined ? 1.0 : 0.0,
      selectedBorderWidth: isMuted ? 1.0 : 1.5,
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
                  width: 15,
                  height: 15,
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
                            size: 11,
                            color: colors.onPrimary,
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs * 2),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...headerTrailing,
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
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
              ),
              ?subtitleTrailing,
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            description,
            style: TextStyle(
              fontSize: 11,
              color: bodyColor,
              height: descriptionLineHeight,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
    return width != null ? SizedBox(width: width, child: card) : card;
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

/// 顶部快捷切换胶囊 (供供应商/预设等选择条共用)
class AppSelectionPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onTap;
  final bool outlined;

  const AppSelectionPill({
    super.key,
    required this.label,
    required this.isSelected,
    this.leading,
    this.trailing,
    required this.onTap,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(context);
    final radius = BorderRadius.circular(AppRadius.md);
    final unselectedBg = isOnElevated
        ? colors.cardBackground
        : colors.elevatedBackground;
    final unselectedHoverBg = isDark
        ? Color.alphaBlend(
            colors.textPrimary.withValues(alpha: 0.08),
            unselectedBg,
          )
        : colors.mutedBackground;
    final selectedHoverBg = Color.alphaBlend(
      colors.primary.withValues(alpha: isDark ? 0.22 : 0.14),
      colors.cardBackground,
    );
    final selectedBorderColor = colors.primary.withValues(
      alpha: isDark ? 0.6 : 0.5,
    );
    final selectedHoverBorderColor = colors.primary.withValues(
      alpha: isDark ? 0.75 : 0.65,
    );
    final fallbackBorder = context.flatFallbackBorderColor;
    final unselectedBorderColor = outlined
        ? colors.borderDefault
        : (fallbackBorder ?? Colors.transparent);
    final unselectedHoverBorderColor = outlined
        ? colors.borderHover
        : (fallbackBorder != null ? colors.borderHover : Colors.transparent);

    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      constraints: const BoxConstraints(minHeight: 34),
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      backgroundColor: isSelected ? colors.primaryTint : unselectedBg,
      hoverColor: isSelected ? selectedHoverBg : unselectedHoverBg,
      borderColor: isSelected ? selectedBorderColor : unselectedBorderColor,
      hoverBorderColor: isSelected
          ? selectedHoverBorderColor
          : unselectedHoverBorderColor,
      boxShadow: outlined ? null : context.shadowControl,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected ? colors.primary : colors.textPrimary,
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 6), trailing!],
        ],
      ),
    );
  }
}

/// 无框浅底分组列表容器：外层可选分组标签 + 圆角浅底容器，内部直排单行选项，
/// 以色阶层次替代 1px 描边分隔，统一设置目录、模型总览及分组表单的视觉语言。
class AppGroupedSection extends StatelessWidget {
  final String? title;
  final Widget? titleTrailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final double radius;
  final Color? backgroundColor;

  const AppGroupedSection({
    super.key,
    this.title,
    this.titleTrailing,
    required this.children,
    this.padding = const EdgeInsets.all(AppSpacing.xs),
    this.spacing = AppSpacing.xs,
    this.radius = AppRadius.lg,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || titleTrailing != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ?titleTrailing,
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        Container(
          padding: padding,
          decoration: BoxDecoration(
            color: backgroundColor ?? colors.elevatedBackground,
            borderRadius: BorderRadius.circular(radius),
            border: context.flatFallbackBorder,
            boxShadow: context.shadowSurface,
          ),
          child: AppSurfaceToneScope(
            tone:
                (backgroundColor ?? colors.elevatedBackground) ==
                    colors.elevatedBackground
                ? AppSurfaceTone.elevated
                : AppSurfaceTone.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0 && spacing > 0) SizedBox(height: spacing),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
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

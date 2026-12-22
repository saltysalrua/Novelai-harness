import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 支持变更通知的设置草稿最小接口。
abstract interface class NotifiableSettingsDraft {
  void notifyChanged();
}

/// 统一设置页分区 State 的草稿变更封装：`setState(fn)` 后同步通知草稿脏状态。
mixin SettingsDraftMutateMixin<T extends StatefulWidget> on State<T> {
  NotifiableSettingsDraft get settingsDraft;

  void mutateDraft(VoidCallback fn) {
    setState(fn);
    settingsDraft.notifyChanged();
  }
}

/// 设置页统一尺寸标尺：收拢输入框、下拉框、分段开关、行内按钮与工具栏控件高度，
/// 彻底消灭「一大一小」「输入框与按钮基线错位」「下拉宽参差不齐」问题。
abstract final class SettingsMetrics {
  /// 设置行主控高度：单行输入框 / 密钥框 / 行内下拉框 / 行内操作钮 / 分段单选条
  static const double controlHeight = 36.0;

  /// 工具栏与小节标题尾部的紧凑控件高度：搜索框 / 排序下拉 / 筛选芯片 / 标题栏按钮
  static const double toolbarHeight = 34.0;

  /// 标准下拉框宽度 (常规设置、默认参数等单下拉行)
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

/// 统一设置输入框装饰 (圆角 8px、轻描边与 AppDropdown / AppActionButton 保持一致、聚焦主色高亮)。
///
/// [singleLine] 为 true 且无错误文案时锁定 36px 精确高度，与同行按钮/下拉框严格齐平。
InputDecoration settingsSoftInputDecoration(
  BuildContext context, {
  String? hintText,
  String? errorText,
  bool readOnly = false,
  bool outlined = true,
  bool singleLine = false,
  Color? fillColor,
  EdgeInsetsGeometry? contentPadding,
  Widget? suffixIcon,
  BoxConstraints? suffixIconConstraints,
  int? errorMaxLines,
}) {
  final colors = context.colors;
  final resolvedFill =
      fillColor ??
      (readOnly
          ? colors.mutedBackground.withValues(alpha: 0.65)
          : colors.elevatedBackground);
  final idleSide = outlined
      ? BorderSide(
          color: readOnly ? colors.borderSubtle : colors.borderDefault,
          width: 1,
        )
      : BorderSide.none;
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
        : colors.mutedBackground.withValues(alpha: 0.55),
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
                height: SettingsMetrics.controlHeight,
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

/// 统一设置文本输入框：单行默认精确 36px 高度且垂直居中，
/// 彻底统一普通文本、等宽代码、数字与密钥框的视觉尺寸与描边风格。
class SettingsTextField extends StatelessWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String? hintText;
  final String? errorText;
  final bool readOnly;
  final bool enabled;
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
  final int? errorMaxLines;

  const SettingsTextField({
    super.key,
    this.fieldKey,
    required this.controller,
    this.hintText,
    this.errorText,
    this.readOnly = false,
    this.enabled = true,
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
        fontFamily: monospace ? 'monospace' : null,
        color: enabled ? colors.textPrimary : colors.textMuted,
      ),
      decoration: settingsSoftInputDecoration(
        context,
        hintText: hintText,
        errorText: errorText,
        readOnly: readOnly,
        singleLine: singleLine,
        fillColor: fillColor,
        suffixIcon: suffixIcon,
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

/// 带可见性切换的密钥输入框 (与 [SettingsTextField] 完全等高 36px)
class SettingsKeyField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final double? width;
  final bool soft;
  final Color? fillColor;

  const SettingsKeyField({
    super.key,
    required this.controller,
    required this.hintText,
    this.width = SettingsMetrics.fieldWidth,
    this.soft = true,
    this.fillColor,
  });

  @override
  State<SettingsKeyField> createState() => _SettingsKeyFieldState();
}

class _SettingsKeyFieldState extends State<SettingsKeyField> {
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

    return SettingsTextField(
      controller: widget.controller,
      hintText: widget.hintText,
      obscureText: _obscure,
      maxWidth: widget.width,
      fillColor: widget.fillColor,
      suffixIcon: suffix,
    );
  }
}

/// 等高对齐的「输入框 + 行动按钮」组合行 (两者严格锁定 36px 高度与中轴对齐)
class SettingsInputActionRow extends StatelessWidget {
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

  const SettingsInputActionRow({
    super.key,
    required this.controller,
    required this.hintText,
    this.readOnly = false,
    this.enabled = true,
    this.monospace = false,
    this.fillColor,
    this.maxWidth = SettingsMetrics.inputActionWidth,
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
          child: SettingsTextField(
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
            height: SettingsMetrics.controlHeight,
            isLoading: actionLoading,
            onPressed: onActionPressed,
          ),
        ],
      ],
    );

    if (maxWidth == null) return row;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: row,
    );
  }
}

/// 设置行专用分段单选条：精确校准 36px 高度，用于 2~3 个短互斥枚举
/// (如主题模式 / 强调色来源 / 背景色模式 / RTX 倍率 / 历史图片保留策略)，
/// 让「少选项直接切换」的形式与功能精准匹配，免去多余的下拉弹层点击。
class SettingsSegmentedControl<T> extends StatelessWidget {
  final T selectedValue;
  final List<AppSegmentedItem<T>> items;
  final ValueChanged<T>? onValueChanged;

  const SettingsSegmentedControl({
    super.key,
    required this.selectedValue,
    required this.items,
    required this.onValueChanged,
  });

  @override
  Widget build(BuildContext context) {
    return AppSegmentedCardBar<T>(
      items: items,
      selectedValue: selectedValue,
      onValueChanged: onValueChanged,
      scrollable: true,
      radius: AppRadius.md,
      fontSize: 12,
      iconSize: 13.5,
      minHeight: 28,
      trackPadding: const EdgeInsets.all(3),
      itemPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    );
  }
}

/// 逻辑子项缩进容器：用轻量左缩进表达「父开关/模式 → 依赖子项」的从属层级，
/// 保持 Notion 极简低噪观感，不叠加彩色竖线装饰。
class SettingsNestedGroup extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const SettingsNestedGroup({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? const EdgeInsets.only(left: 16),
      child: child,
    );
  }
}

/// 统一内联状态反馈条 (连接测试 / 索引同步 / 错误提示复用)
class SettingsStatusBanner extends StatelessWidget {
  final bool isSuccess;
  final String message;

  const SettingsStatusBanner({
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
class SettingsFieldLabel extends StatelessWidget {
  final String label;
  final Widget? trailing;

  const SettingsFieldLabel({super.key, required this.label, this.trailing});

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
class SettingsSoftContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  const SettingsSoftContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = AppRadius.lg,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? context.colors.elevatedBackground,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// 轻量内联文字操作 (如全选、全不选、复制、格式化 JSON)
class SettingsInlineLink extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final Color? color;

  const SettingsInlineLink({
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
            const SizedBox(width: 4),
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

/// 设置页统一可选卡片外框 (供 SkillCard / ToolCard 共用)
class SettingsSelectableItemCard extends StatelessWidget {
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

  const SettingsSelectableItemCard({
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
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highlighted = showCheckbox && isSelected;
    final card = AppCard(
      isSelected: highlighted,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      radius: AppRadius.lg,
      selectedBackgroundColor: colors.primary.withValues(alpha: 0.05),
      selectedBorderColor: colors.primary.withValues(alpha: 0.55),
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
                    border: Border.all(
                      color: isSelected ? colors.primary : colors.borderDefault,
                      width: 1.5,
                    ),
                    color: isSelected ? colors.primary : null,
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
                    color: highlighted ? colors.primary : colors.textPrimary,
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
                    fontFamily: 'monospace',
                    color: colors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ?subtitleTrailing,
            ],
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(
              fontSize: 11,
              color: colors.textSecondary,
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

/// 设置页统一响应式卡片网格 (自动按 270px 基准排布 1~4 列)
class SettingsResponsiveGrid extends StatelessWidget {
  final int itemCount;
  final Widget Function(int index, double cardWidth) itemBuilder;
  final double minCardWidth;
  final int maxColumns;
  final double spacing;

  const SettingsResponsiveGrid({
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

/// 设置页顶部快捷切换胶囊 (供供应商/预设选择条共用)
class SettingsSelectionPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onTap;

  const SettingsSelectionPill({
    super.key,
    required this.label,
    required this.isSelected,
    this.leading,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);

    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      backgroundColor: isSelected
          ? colors.primaryTint
          : colors.elevatedBackground,
      hoverColor: isSelected
          ? colors.primaryTint
          : colors.mutedBackground.withValues(alpha: 0.8),
      borderColor: isSelected
          ? colors.primary.withValues(alpha: 0.5)
          : colors.borderDefault,
      hoverBorderColor: isSelected
          ? colors.primary.withValues(alpha: 0.5)
          : colors.borderHover,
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

/// 响应式 ID / 名称 / 描述三段式表单块 (Skill 与 Tool 编辑器共用)
///
/// 窄屏 (`< 420`) 自动退化为上下堆叠，宽屏并排展示 ID 与名称。
class SettingsIdentityFormFields extends StatelessWidget {
  final TextEditingController idController;
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final String idLabel;
  final String idHint;
  final String nameLabel;
  final String nameHint;
  final String descriptionLabel;
  final String descriptionHint;
  final bool readOnlyId;

  const SettingsIdentityFormFields({
    super.key,
    required this.idController,
    required this.nameController,
    required this.descriptionController,
    required this.idLabel,
    required this.idHint,
    required this.nameLabel,
    required this.nameHint,
    required this.descriptionLabel,
    required this.descriptionHint,
    this.readOnlyId = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final idField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsFieldLabel(label: idLabel),
                const SizedBox(height: 6),
                SettingsTextField(
                  controller: idController,
                  enabled: !readOnlyId,
                  readOnly: readOnlyId,
                  monospace: true,
                  hintText: idHint,
                ),
              ],
            );
            final nameField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsFieldLabel(label: nameLabel),
                const SizedBox(height: 6),
                SettingsTextField(
                  controller: nameController,
                  hintText: nameHint,
                ),
              ],
            );
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [idField, const SizedBox(height: 10), nameField],
              );
            }
            return Row(
              children: [
                Expanded(child: idField),
                const SizedBox(width: 12),
                Expanded(child: nameField),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        SettingsFieldLabel(label: descriptionLabel),
        const SizedBox(height: 6),
        TextField(
          controller: descriptionController,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(fontSize: 12, height: 1.4),
          decoration: settingsSoftInputDecoration(
            context,
            hintText: descriptionHint,
          ),
        ),
      ],
    );
  }
}

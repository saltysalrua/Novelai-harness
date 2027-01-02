import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';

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
                ? context.tintSurface(
                    colors.canvasBackground,
                    alpha: AppOpacity.disabled,
                  )
                : context.tintSurface(
                    colors.mutedBackground,
                    alpha: AppOpacity.mutedFill,
                  ))
          : (isOnElevated ? colors.cardBackground : colors.elevatedBackground));
  final idleSide = outlined
      ? BorderSide(
          color: readOnly ? colors.borderSubtle : colors.borderDefault,
          width: 1,
        )
      : context.surfaceBorderSide;
  return InputDecoration(
    isDense: true,
    hintText: hintText != null && hintText.isNotEmpty ? hintText : null,
    hintStyle: TextStyle(fontSize: 12, color: colors.textMuted),
    errorText: errorText,
    errorStyle: const TextStyle(fontSize: 10.5, height: 1.15),
    errorMaxLines: errorMaxLines,
    filled: true,
    fillColor: resolvedFill,
    hoverColor: readOnly ? Colors.transparent : context.inputHoverOverlay,
    contentPadding:
        contentPadding ??
        (singleLine
            ? const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.sm + AppSpacing.xxs / 2,
              )
            : const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.smMd,
              )),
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
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? hintText;
  final String? errorText;
  final bool readOnly;
  final bool enabled;
  final bool outlined;
  final bool borderless;
  final bool expands;
  final bool obscureText;
  final bool monospace;
  final double? width;
  final double? maxWidth;
  final int? minLines;
  final int? maxLines;
  final Color? fillColor;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextAlign textAlign;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextStyle? style;
  final TextStyle? hintStyle;
  final EdgeInsetsGeometry? contentPadding;
  final Widget? suffixIcon;
  final BoxConstraints? suffixIconConstraints;
  final int? errorMaxLines;

  const AppTextField({
    super.key,
    this.fieldKey,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.autofocus = false,
    this.hintText,
    this.errorText,
    this.readOnly = false,
    this.enabled = true,
    this.outlined = false,
    this.borderless = false,
    this.expands = false,
    this.obscureText = false,
    this.monospace = false,
    this.width,
    this.maxWidth,
    this.minLines,
    this.maxLines = 1,
    this.fillColor,
    this.inputFormatters,
    this.keyboardType,
    this.textInputAction,
    this.textAlign = TextAlign.start,
    this.onChanged,
    this.onSubmitted,
    this.style,
    this.hintStyle,
    this.contentPadding,
    this.suffixIcon,
    this.suffixIconConstraints,
    this.errorMaxLines,
  }) : assert(
         controller != null || initialValue != null,
         'AppTextField requires either controller or initialValue.',
       ),
       assert(
         controller == null || initialValue == null,
         'AppTextField cannot specify both controller and initialValue.',
       );

  bool get _isSingleLine =>
      !expands && (maxLines == 1) && (minLines == null || minLines == 1);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final singleLine = _isSingleLine;
    final effectiveMinLines = expands ? null : (singleLine ? null : minLines);
    final effectiveMaxLines = expands ? null : maxLines;
    final effectiveTextAlignVertical = expands
        ? TextAlignVertical.top
        : (borderless
              ? null
              : (singleLine
                    ? TextAlignVertical.center
                    : TextAlignVertical.top));
    final effectiveStrutStyle = (!borderless && singleLine)
        ? const StrutStyle(
            fontSize: 12,
            height: 1.5,
            leadingDistribution: TextLeadingDistribution.even,
            forceStrutHeight: true,
          )
        : null;
    final effectiveStyle =
        style ??
        TextStyle(
          fontSize: 12,
          height: singleLine ? 1.5 : 1.45,
          leadingDistribution: TextLeadingDistribution.even,
          fontFamily: monospace ? AppTheme.monoFontFamily : null,
          fontFamilyFallback: monospace
              ? AppTheme.monoFontFamilyFallback
              : null,
          color: enabled ? colors.textPrimary : colors.textMuted,
        );
    final effectiveDecoration = borderless
        ? InputDecoration(
            hintText: hintText,
            hintStyle: hintStyle,
            errorText: errorText,
            errorMaxLines: errorMaxLines,
            suffixIcon: suffixIcon,
            suffixIconConstraints: suffixIconConstraints,
            isDense: true,
            filled: false,
            hoverColor: Colors.transparent,
            contentPadding: contentPadding ?? EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
          )
        : appSoftInputDecoration(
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
            contentPadding:
                contentPadding ??
                (singleLine
                    ? const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.sm + AppSpacing.xxs / 2,
                      )
                    : const EdgeInsets.all(AppSpacing.smMd)),
          );

    Widget field = initialValue != null
        ? TextFormField(
            key: fieldKey,
            initialValue: initialValue,
            focusNode: focusNode,
            autofocus: autofocus,
            readOnly: readOnly,
            enabled: enabled,
            obscureText: obscureText,
            minLines: effectiveMinLines,
            maxLines: effectiveMaxLines,
            expands: expands,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            textAlign: textAlign,
            inputFormatters: inputFormatters,
            onChanged: onChanged,
            onFieldSubmitted: onSubmitted,
            textAlignVertical: effectiveTextAlignVertical,
            strutStyle: effectiveStrutStyle,
            style: effectiveStyle,
            decoration: effectiveDecoration,
          )
        : TextField(
            key: fieldKey,
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            readOnly: readOnly,
            enabled: enabled,
            obscureText: obscureText,
            minLines: effectiveMinLines,
            maxLines: effectiveMaxLines,
            expands: expands,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            textAlign: textAlign,
            inputFormatters: inputFormatters,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            textAlignVertical: effectiveTextAlignVertical,
            strutStyle: effectiveStrutStyle,
            style: effectiveStyle,
            decoration: effectiveDecoration,
          );

    if (!borderless && singleLine) {
      field = Theme(
        data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard),
        child: field,
      );
    }

    if (!borderless && !outlined && errorText == null) {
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
  final bool enabled;
  final Color? fillColor;

  const AppKeyField({
    super.key,
    required this.controller,
    required this.hintText,
    this.width = AppFormMetrics.fieldWidth,
    this.soft = true,
    this.outlined = false,
    this.enabled = true,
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
        onPressed: widget.enabled
            ? () => setState(() => _obscure = !_obscure)
            : null,
      ),
    );

    return AppTextField(
      controller: widget.controller,
      hintText: widget.hintText,
      outlined: widget.outlined,
      enabled: widget.enabled,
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
  final List<String>? actionStableLabels;
  final double? actionWidth;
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
    this.actionStableLabels,
    this.actionWidth,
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
            width: actionWidth,
            height: AppFormMetrics.controlHeight,
            stableLabels: actionStableLabels,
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

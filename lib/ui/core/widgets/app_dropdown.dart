import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_hover_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_menu_navigation.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';

part 'dropdown/app_dropdown_menu_item.dart';
part 'dropdown/app_dropdown_popover_sheet.dart';
part 'dropdown/app_dropdown_row_tile.dart';
part 'dropdown/app_dropdown_trigger.dart';

/// 实测单行文本在当前上下文中的视觉宽度（严格释放 [TextPainter]）。
double measureSingleLinePopoverTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
) {
  if (text.isEmpty) return 0.0;
  final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
  final painter = TextPainter(
    text: TextSpan(text: text, style: effectiveStyle),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// 根据下拉选项实际文本与图标/尾部徽章长度测算最合适的弹层宽度。
double measureDropdownPopoverWidth<T>(
  BuildContext context,
  List<AppDropdownItem<T>> items, {
  required double fontSize,
  required bool showSearch,
  double minWidth = 128.0,
  double maxWidth = 420.0,
}) {
  final defaultStyle = DefaultTextStyle.of(context).style;
  final textStyle = defaultStyle.merge(
    TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600),
  );
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  var widestRow = 0.0;
  for (final item in items) {
    final painter = TextPainter(
      text: TextSpan(text: item.label, style: textStyle),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final labelWidth = painter.width;
    painter.dispose();

    // 外层左右 padding(12) + 行内左右 padding(20) + 边框与舍入缓冲(6)
    var rowWidth = labelWidth + 38.0;
    if (item.icon != null) {
      rowWidth += 21.0; // 14px icon + 7px gap
    }
    if (item.trailing != null) {
      rowWidth += 46.0; // 6px gap + 徽章/状态标签安全宽度
    } else {
      rowWidth += 23.0; // 8px gap + 15px 选中勾
    }
    if (rowWidth > widestRow) {
      widestRow = rowWidth;
    }
  }

  final searchFloor = showSearch ? 224.0 : 0.0;
  final desired = math.max(widestRow, searchFloor);
  final effectiveMax = math.max(minWidth, maxWidth);
  return desired.clamp(minWidth, effectiveMax).toDouble();
}

/// 下拉组件展示形态变体
enum AppDropdownVariant {
  /// 标准表单形态 (高 38px，带轻边框，圆角 8px，适合模型/采样器等主要表单)
  standard,

  /// 药丸胶囊形态 (高 28px，圆角 9999px，适合行内椭圆切换)
  pill,

  /// 紧凑芯片形态 (高 28px，圆角 6px，随表面色阶自适应无框微阴影，适合提示词卡工具条与 AppToolChip 并排)
  chip,

  /// 紧凑形态 (高 32px，圆角 8px，适合标题栏/工具条内嵌)
  compact,

  /// 无边框工具栏形态，嵌入已有卡片时避免多层描边。
  inline,

  /// 无边框浅底色阶形态 (高 34px，圆角 8px，浅底 `mutedBackground` 承载层级，适合筛选/分类下拉)
  tonal,
}

/// 下拉选项数据契约
class AppDropdownItem<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Widget? trailing;
  final String? tooltip;

  const AppDropdownItem({
    required this.value,
    required this.label,
    this.icon,
    this.trailing,
    this.tooltip,
  });
}

/// 防悬挂兜底：[value] 不在 [items] 中时自动前置「未识别」占位项并返回当前匹配项。
({List<AppDropdownItem<T>> effectiveItems, AppDropdownItem<T> currentItem})
_resolveDropdownSelection<T>(
  BuildContext context, {
  required T value,
  required List<AppDropdownItem<T>> items,
  required String? danglingLabel,
}) {
  final bool valueExists = items.any((item) => item.value == value);
  final List<AppDropdownItem<T>> effectiveItems = valueExists
      ? items
      : [
          AppDropdownItem<T>(
            value: value,
            label:
                danglingLabel ??
                context.maybeL10n?.commonUnrecognizedOption ??
                '未识别',
            icon: Icons.help_outline_rounded,
          ),
          ...items,
        ];
  final currentItem = effectiveItems.firstWhere(
    (item) => item.value == value,
    orElse: () => effectiveItems.first,
  );
  return (effectiveItems: effectiveItems, currentItem: currentItem);
}

class _AppDropdownChevron extends StatelessWidget {
  final bool isOpen;
  final Color color;

  const _AppDropdownChevron({required this.isOpen, required this.color});

  @override
  Widget build(BuildContext context) {
    final chevronDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.dropdownOpen,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: isOpen ? math.pi : 0.0),
      duration: chevronDuration,
      curve: AppMotionCurves.segmentSnap,
      builder: (context, angle, child) =>
          Transform.rotate(angle: angle, child: child),
      child: Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: color),
    );
  }
}

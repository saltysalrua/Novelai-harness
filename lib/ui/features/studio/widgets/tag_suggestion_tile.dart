import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 标签分类胶囊 (自动补全卡与标签灵感库共用)
class TagCategoryPill extends StatelessWidget {
  final DanbooruTagCategory category;
  final String? customLabel;
  final double fontSize;

  const TagCategoryPill({
    super.key,
    required this.category,
    this.customLabel,
    this.fontSize = 10,
  });

  String _customLabel(BuildContext context, String label) {
    final l10n = context.maybeL10n;
    if (l10n == null) return label;
    return switch (label) {
      'NAI·画质' => 'NAI·${l10n.tagGroupQuality}',
      'NAI·美学' => 'NAI·${l10n.tagGroupAesthetic}',
      'NAI·复杂度' => 'NAI·${l10n.tagGroupComplexity}',
      'NAI·年代' => 'NAI·${l10n.tagGroupYear}',
      'NAI·数据集' => 'NAI·${l10n.tagGroupDataset}',
      'NAI·透明通道' => 'NAI·${l10n.tagGroupAlpha}',
      'NAI·改名标签' => 'NAI·${l10n.tagGroupRenamed}',
      'NAI·其他' => 'NAI·${l10n.tagGroupOther}',
      _ => label,
    };
  }

  @override
  Widget build(BuildContext context) {
    // 分类展示文案：l10n 可用时走 UI 扩展层映射，否则回退数据域 zh label
    final l10n = context.maybeL10n;
    final label =
        (customLabel == null ? null : _customLabel(context, customLabel!)) ??
        (l10n != null ? tagCategoryLabelOf(l10n, category) : category.label);
    // 分类色统一事实源：context.tagCategoryColor (亮暗自适应)，
    // 数据模型固定色字段已在阶段 4C 删除
    final color = customLabel != null
        ? context
              .colors
              .primary // 词组合标识随主题主色
        : context.tagCategoryColor(category);

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: AppOpacity.tintMedium),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 标签热度计数文本 (等宽字体淡显)
class TagCountText extends StatelessWidget {
  final String formattedCount;
  final double fontSize;

  const TagCountText({
    super.key,
    required this.formattedCount,
    this.fontSize = 11,
  });

  @override
  Widget build(BuildContext context) {
    if (formattedCount.isEmpty) return const SizedBox.shrink();
    return Text(
      formattedCount,
      style: TextStyle(
        fontSize: fontSize,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
        fontWeight: FontWeight.w500,
        color: context.colors.textMuted,
      ),
    );
  }
}

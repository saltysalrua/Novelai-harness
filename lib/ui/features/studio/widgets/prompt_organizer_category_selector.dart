import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 允许后台整理助手拆分的分类多选胶囊（纯参数驱动，供词库弹窗与默认设置页共用）
class PromptOrganizerCategorySelector extends StatelessWidget {
  final Set<String> excludedCategories;
  final ValueChanged<String> onToggleCategory;

  const PromptOrganizerCategorySelector({
    super.key,
    required this.excludedCategories,
    required this.onToggleCategory,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final category in PromptComboCategories.defaults)
          Builder(
            builder: (context) {
              final allowed = !excludedCategories.contains(category);
              final label = comboCategoryLabelOf(l10n, category);
              return InkWell(
                key: Key('inbox_organizer_cat_$category'),
                onTap: () => onToggleCategory(category),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: AnimatedContainer(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.compactState,
                  ),
                  curve: AppMotion.resolveCurve(context, AppMotionCurves.out),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: allowed
                        ? colors.primaryTint.withValues(alpha: 0.7)
                        : colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: allowed
                          ? colors.primary.withValues(alpha: 0.55)
                          : colors.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        allowed ? Icons.check_rounded : Icons.block_rounded,
                        size: 13,
                        color: allowed ? colors.primary : colors.textMuted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: allowed
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: allowed ? colors.primary : colors.textMuted,
                          decoration: allowed
                              ? null
                              : TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 模型列表中的单个模型小卡片
///
/// 点击卡片切换为当前模型；右上角设置按钮进入模型参数编辑；
/// 能力胶囊 (思考 / 多模态 / 上下文) 直观展示模型档案。
class ModelCard extends StatelessWidget {
  final LlmModelConfig model;
  final bool isSelected;
  final ValueChanged<LlmModelConfig> onSelect;
  final ValueChanged<LlmModelConfig> onEdit;
  final VoidCallback? onDelete;

  const ModelCard({
    super.key,
    required this.model,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AppCard(
      isSelected: isSelected,
      onTap: () => onSelect(model),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.smMd,
        AppSpacing.xsSm,
        AppSpacing.smMd,
      ),
      radius: AppRadius.lg,
      backgroundColor: colors.elevatedBackground,
      selectedBackgroundColor: colors.primaryTint,
      borderWidth: 0,
      selectedBorderWidth: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // 选中态指示点
              AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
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
                          size: 10,
                          color: colors.onPrimary,
                        )
                      : const SizedBox.shrink(key: ValueKey<bool>(false)),
                ),
              ),
              const SizedBox(width: AppSpacing.xs * 2),
              Expanded(
                child: Text(
                  model.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? colors.primary : colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppIconButton(
                icon: Icons.settings_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.settingsModelSettings,
                onPressed: () => onEdit(model),
              ),
              if (onDelete != null)
                AppIconButton(
                  icon: Icons.close_rounded,
                  size: 28,
                  iconSize: 15,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.settingsDeleteModel,
                  onPressed: onDelete,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Text(
              model.id,
              style: TextStyle(
                fontSize: 11,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                color: colors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                if (model.supportsThinking)
                  AppBadge(
                    icon: Icons.psychology_outlined,
                    label: l10n.settingsModelBadgeThinking,
                    variant: AppBadgeVariant.primary,
                    fontSize: 10,
                  ),
                if (model.isMultimodal)
                  AppBadge(
                    icon: Icons.visibility_outlined,
                    label: l10n.settingsModelBadgeMultimodal,
                    variant: AppBadgeVariant.success,
                    fontSize: 10,
                  ),
                if (model.imageOutput)
                  AppBadge(
                    icon: Icons.auto_awesome,
                    label: l10n.settingsModelBadgeImageOutput,
                    variant: AppBadgeVariant.warning,
                    fontSize: 10,
                  ),
                AppBadge(
                  icon: Icons.straighten_outlined,
                  label: l10n.settingsModelBadgeContext(
                    _formatTokens(model.contextWindow),
                  ),
                  variant: AppBadgeVariant.neutral,
                  fontSize: 10,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatTokens(int tokens) {
    if (tokens >= 1000000) {
      final m = (tokens / 1000000).toStringAsFixed(
        tokens % 1000000 == 0 ? 0 : 1,
      );
      return '${m}M';
    }
    if (tokens >= 1000) return '${(tokens / 1000).round()}K';
    return '$tokens';
  }
}

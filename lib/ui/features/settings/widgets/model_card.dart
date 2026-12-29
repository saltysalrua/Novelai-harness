import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 模型列表中的单个模型小卡片
///
/// 点击卡片切换为当前模型；右上角设置按钮进入模型参数编辑；
/// 底部轻量元信息行展示模型上下文与能力档案。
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
          const SizedBox(height: AppSpacing.xsSm),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.smMd,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.settingsModelBadgeContext(
                    _formatTokens(model.contextWindow),
                  ),
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textMuted,
                  ),
                ),
                if (model.supportsThinking)
                  _ModelMetaTag(
                    icon: Icons.psychology_outlined,
                    label: l10n.settingsModelBadgeThinking,
                    color: colors.primary,
                  ),
                if (model.isMultimodal)
                  _ModelMetaTag(
                    icon: Icons.visibility_outlined,
                    label: l10n.settingsModelBadgeMultimodal,
                    color: colors.textSecondary,
                  ),
                if (model.imageOutput)
                  _ModelMetaTag(
                    icon: Icons.image_outlined,
                    label: l10n.settingsModelBadgeImageOutput,
                    color: colors.textSecondary,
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

class _ModelMetaTag extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _ModelMetaTag({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppIconLabel(
      leading: Icon(icon, size: 12, color: color),
      label: label,
      gap: AppSpacing.xxs,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: color),
    );
  }
}

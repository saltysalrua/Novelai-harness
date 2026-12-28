import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';

/// 计算当前局部修复参数是否满足 Opus 免费条件
bool resolveInpaintIsOpusFree({
  required bool geometryIsOpusFree,
  required NaiModel effectiveModel,
  required bool isMediumEffort,
  required int effectiveSteps,
}) {
  final steps = effectiveModel == NaiModel.v5Full && isMediumEffort
      ? NaiEffort.mediumSteps
      : effectiveSteps;
  return geometryIsOpusFree && steps <= 28;
}

/// 局部修复右上角 Opus 免费 / 消耗点数徽章（纯参数驱动）
class InpaintCostBadge extends StatelessWidget {
  final bool isFree;

  const InpaintCostBadge({super.key, required this.isFree});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppBadge(
      label: isFree ? l10n.opusFree : l10n.inpaintRequiresPoints,
      variant: isFree ? AppBadgeVariant.success : AppBadgeVariant.warning,
      shape: AppBadgeShape.pill,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xs,
      ),
      animate: false,
    );
  }
}

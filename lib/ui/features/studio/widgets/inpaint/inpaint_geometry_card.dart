import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_key_value_row.dart';

/// 焦点特写几何信息卡
class InpaintGeometryCard extends StatelessWidget {
  final InpaintGeometry geometry;

  const InpaintGeometryCard({super.key, required this.geometry});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppCollapsibleSection(
      isCard: true,
      outlined: false,
      backgroundColor: colors.elevatedBackground,
      radius: AppRadius.lg,
      initiallyExpanded: true,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      headerWidget: Row(
        children: [
          Icon(
            Icons.aspect_ratio_outlined,
            size: 14,
            color: colors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.xsSm),
          Expanded(
            child: Text(
              l10n.inpaintLatentFocusGeometry,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      trailing: AppBadge(
        label: geometry.isOpusFree ? l10n.opusFree : l10n.inpaintRequiresPoints,
        variant: geometry.isOpusFree
            ? AppBadgeVariant.success
            : AppBadgeVariant.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppKeyValueRow(
            label: l10n.inpaintTargetSelection,
            value:
                '${geometry.focusBounds.width.round()} × ${geometry.focusBounds.height.round()} px',
          ),
          AppKeyValueRow(
            label: l10n.inpaintContextCrop,
            value:
                '${geometry.contextCrop.width.round()} × ${geometry.contextCrop.height.round()} px',
          ),
          AppKeyValueRow(
            label: l10n.inpaintRequestResolution,
            value:
                '${geometry.requestWidth} × ${geometry.requestHeight} (${l10n.inpaintSupersample(geometry.scale.toStringAsFixed(2))})',
          ),
        ],
      ),
    );
  }
}

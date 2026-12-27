import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_image_table.dart';

/// 移动端/窄屏生图用量卡片列表 (替代宽表横向滚动)
class BillImageCardList extends StatelessWidget {
  final List<BillImageUsageRow> rows;
  final int totalCount;
  final String Function(AppLocalizations l10n, String source) sourceLabel;

  const BillImageCardList({
    super.key,
    required this.rows,
    required this.totalCount,
    required this.sourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          _BillImageMobileCard(
            row: rows[i],
            totalCount: totalCount,
            sourceLabel: sourceLabel,
          ),
        ],
      ],
    );
  }
}

class _BillImageMobileCard extends StatelessWidget {
  final BillImageUsageRow row;
  final int totalCount;
  final String Function(AppLocalizations l10n, String source) sourceLabel;

  const _BillImageMobileCard({
    required this.row,
    required this.totalCount,
    required this.sourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final share = totalCount > 0 ? row.count / totalCount : 0.0;
    final pct = '${(share * 100).toStringAsFixed(1)}%';
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowSurface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.model,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    AppBadge(
                      label: sourceLabel(l10n, row.source),
                      variant: billBadgeVariantForImageSource(row.source),
                      shape: AppBadgeShape.pill,
                      fontSize: 10.5,
                      animate: false,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                l10n.billImageCountUnit(row.count),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              height: 5,
              color: colors.mutedBackground,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: share.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.billMetricImageOpusFree}: ${row.opusFreeCount}  ·  ${l10n.billMetricImagePaidOrOther}: ${row.paidCount}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                pct,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

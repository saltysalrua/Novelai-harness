import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_usage_table_shell.dart';

/// 桌面端生图统计明细表格
class BillImageTable extends StatelessWidget {
  final List<BillImageUsageRow> rows;
  final int totalCount;
  final int totalOpusFree;
  final String Function(AppLocalizations l10n, String source) sourceLabel;

  const BillImageTable({
    super.key,
    required this.rows,
    required this.totalCount,
    required this.totalOpusFree,
    required this.sourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final headerStyle = billTableHeaderStyle(colors);
    final boldStyle = billTableCellStyle(colors, weight: FontWeight.w700);

    return BillUsageTableShell(
      columnWidths: const {
        0: FlexColumnWidth(2.4),
        1: FlexColumnWidth(1.2),
        2: FlexColumnWidth(0.9),
        3: FlexColumnWidth(1.0),
        4: FlexColumnWidth(1.3),
      },
      headerCells: [
        billTableTextCell(
          colors,
          l10n.paramsSectionModel,
          align: TextAlign.left,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderSource,
          align: TextAlign.left,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderCount,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billMetricImageOpusFree,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderShare,
          style: headerStyle,
        ),
      ],
      dataRows: [
        for (final row in rows)
          [
            billTableTextCell(
              colors,
              row.model,
              align: TextAlign.left,
              style: billTableCellStyle(colors, weight: FontWeight.w600),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xsSm,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AppBadge(
                  label: sourceLabel(l10n, row.source),
                  variant: billBadgeVariantForImageSource(row.source),
                  shape: AppBadgeShape.pill,
                  fontSize: 10.5,
                  animate: false,
                ),
              ),
            ),
            billTableTextCell(colors, row.count.toString(), style: boldStyle),
            billTableTextCell(
              colors,
              row.opusFreeCount > 0 ? '${row.opusFreeCount}' : '-',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.sm,
              ),
              child: _ShareBarCell(
                share: totalCount > 0 ? row.count / totalCount : 0,
              ),
            ),
          ],
      ],
      totalCells: [
        billTableTextCell(
          colors,
          l10n.billTableHeaderTotal,
          align: TextAlign.left,
          style: boldStyle,
        ),
        billTableTextCell(colors, '', align: TextAlign.left),
        billTableTextCell(colors, totalCount.toString(), style: boldStyle),
        billTableTextCell(
          colors,
          totalOpusFree > 0 ? '$totalOpusFree' : '-',
          style: boldStyle,
        ),
        billTableTextCell(
          colors,
          totalCount > 0 ? '100%' : '-',
          style: boldStyle,
        ),
      ],
    );
  }
}

class _ShareBarCell extends StatelessWidget {
  final double share;

  const _ShareBarCell({required this.share});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pct = '${(share * 100).toStringAsFixed(1)}%';
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              height: 5,
              color: colors.borderDefault,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: share.clamp(0.0, 1.0),
                child: Container(color: colors.primary),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        SizedBox(
          width: 42,
          child: Text(
            pct,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11.5,
              color: colors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

AppBadgeVariant billBadgeVariantForImageSource(String source) =>
    switch (source) {
      ImageGenSource.novelai => AppBadgeVariant.primary,
      ImageGenSource.inpaint => AppBadgeVariant.warning,
      ImageGenSource.upscale => AppBadgeVariant.success,
      ImageGenSource.comfyui => AppBadgeVariant.neutral,
      ImageGenSource.aiEdit => AppBadgeVariant.primary,
      ImageGenSource.preview => AppBadgeVariant.neutral,
      _ => AppBadgeVariant.neutral,
    };

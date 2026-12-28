import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_usage_table_shell.dart';

/// 桌面端 LLM 模型用量明细表格 (带金额列与等宽右对齐数字)
class BillModelTable extends StatelessWidget {
  static const _hitRateBadgeSize = 11.5;

  final List<BillModelUsage> rows;
  final int totalRequests;
  final TokenUsage totalUsage;
  final double totalCostUsd;
  final bool hasAnyPriced;

  const BillModelTable({
    super.key,
    required this.rows,
    required this.totalRequests,
    required this.totalUsage,
    required this.totalCostUsd,
    required this.hasAnyPriced,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final headerStyle = billTableHeaderStyle(colors);
    final boldStyle = billTableCellStyle(colors, weight: FontWeight.w700);

    return BillUsageTableShell(
      columnWidths: const {
        0: FlexColumnWidth(2.6),
        1: FlexColumnWidth(0.85),
        2: FlexColumnWidth(1.05),
        3: FlexColumnWidth(1.0),
        4: FlexColumnWidth(1.0),
        5: FlexColumnWidth(0.95),
        6: FlexColumnWidth(1.0),
        7: FlexColumnWidth(1.1),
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
          l10n.billTableHeaderRequests,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.cacheUsageInputUncached,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderOutput,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderCacheRead,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderHitRate,
          style: headerStyle,
        ),
        billTableTextCell(
          colors,
          l10n.billTableHeaderTotal,
          style: headerStyle,
        ),
        billTableTextCell(colors, l10n.billTableHeaderCost, style: headerStyle),
      ],
      dataRows: [
        for (final model in rows)
          () {
            final hasCost = model.costUsd != null;
            return [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      model.modelId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (model.provider.isNotEmpty)
                      Text(
                        model.provider,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              billTableTextCell(colors, model.requests.toString()),
              billTableTextCell(colors, formatTokenCount(model.usage.input)),
              billTableTextCell(colors, formatTokenCount(model.usage.output)),
              billTableTextCell(
                colors,
                model.usage.cacheReadReported || model.usage.cacheRead > 0
                    ? formatTokenCount(model.usage.cacheRead)
                    : '-',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.sm,
                ),
                child: Align(
                  alignment: Alignment.center,
                  child: BillCacheHitValue(
                    usage: model.usage,
                    textStyle: billTableCellStyle(colors),
                    badgeSize: _hitRateBadgeSize,
                    centerNumberWithBadge: true,
                  ),
                ),
              ),
              billTableTextCell(
                colors,
                formatTokenCount(model.usage.total),
                style: billTableCellStyle(colors, weight: FontWeight.w600),
              ),
              billTableTextCell(
                colors,
                hasCost
                    ? formatUsdAmount(model.costUsd!)
                    : l10n.billCostUnpriced,
                style: billTableCellStyle(
                  colors,
                  color: hasCost ? colors.primary : colors.textMuted,
                  weight: hasCost ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ];
          }(),
      ],
      totalCells: [
        billTableTextCell(
          colors,
          l10n.billTableHeaderTotal,
          align: TextAlign.left,
          style: boldStyle,
        ),
        billTableTextCell(colors, totalRequests.toString(), style: boldStyle),
        billTableTextCell(
          colors,
          formatTokenCount(totalUsage.input),
          style: boldStyle,
        ),
        billTableTextCell(
          colors,
          formatTokenCount(totalUsage.output),
          style: boldStyle,
        ),
        billTableTextCell(
          colors,
          totalUsage.cacheReadReported || totalUsage.cacheRead > 0
              ? formatTokenCount(totalUsage.cacheRead)
              : '-',
          style: boldStyle,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smMd,
            vertical: AppSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.center,
            child: BillCacheHitValue(
              usage: totalUsage,
              textStyle: boldStyle,
              badgeSize: _hitRateBadgeSize,
              centerNumberWithBadge: true,
            ),
          ),
        ),
        billTableTextCell(
          colors,
          formatTokenCount(totalUsage.total),
          style: boldStyle,
        ),
        billTableTextCell(
          colors,
          hasAnyPriced ? formatUsdAmount(totalCostUsd) : '-',
          style: billTableCellStyle(
            colors,
            color: hasAnyPriced ? colors.primary : colors.textMuted,
            weight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

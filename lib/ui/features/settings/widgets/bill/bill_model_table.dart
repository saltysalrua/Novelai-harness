import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';

/// 桌面端 LLM 模型用量明细表格 (带金额列与等宽右对齐数字)
class BillModelTable extends StatelessWidget {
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

  static const _tabular = [FontFeature.tabularFigures()];
  static const _hitRateBadgeSize = 11.5;

  TextStyle _headerStyle(AppColorsExtension colors) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: colors.textMuted,
  );

  TextStyle _cellStyle(
    AppColorsExtension colors, {
    Color? color,
    FontWeight? weight,
  }) => TextStyle(
    fontSize: 12,
    fontWeight: weight,
    color: color ?? colors.textPrimary,
    fontFeatures: _tabular,
  );

  Widget _textCell(
    AppColorsExtension colors,
    String text, {
    TextAlign align = TextAlign.center,
    TextStyle? style,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: AppSpacing.sm,
      ),
      child: Text(
        text,
        textAlign: align,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style ?? _cellStyle(colors),
      ),
    );
  }

  TableRow _buildHeaderRow(AppColorsExtension colors, AppLocalizations l10n) {
    final style = _headerStyle(colors);
    return TableRow(
      decoration: BoxDecoration(color: colors.mutedBackground),
      children: [
        _textCell(
          colors,
          l10n.paramsSectionModel,
          align: TextAlign.left,
          style: style,
        ),
        _textCell(colors, l10n.billTableHeaderRequests, style: style),
        _textCell(colors, l10n.cacheUsageInputUncached, style: style),
        _textCell(colors, l10n.billTableHeaderOutput, style: style),
        _textCell(colors, l10n.billTableHeaderCacheRead, style: style),
        _textCell(colors, l10n.billTableHeaderHitRate, style: style),
        _textCell(colors, l10n.billTableHeaderTotal, style: style),
        _textCell(colors, l10n.billTableHeaderCost, style: style),
      ],
    );
  }

  TableRow _buildDataRow(
    AppColorsExtension colors,
    AppLocalizations l10n,
    BillModelUsage model,
  ) {
    final hasCost = model.costUsd != null;
    return TableRow(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.borderSubtle, width: 0.5)),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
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
                  style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                ),
            ],
          ),
        ),
        _textCell(colors, model.requests.toString()),
        _textCell(colors, formatTokenCount(model.usage.input)),
        _textCell(colors, formatTokenCount(model.usage.output)),
        _textCell(
          colors,
          model.usage.cacheReadReported || model.usage.cacheRead > 0
              ? formatTokenCount(model.usage.cacheRead)
              : '-',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: AppSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.center,
            child: BillCacheHitValue(
              usage: model.usage,
              textStyle: _cellStyle(colors),
              badgeSize: _hitRateBadgeSize,
              centerNumberWithBadge: true,
            ),
          ),
        ),
        _textCell(
          colors,
          formatTokenCount(model.usage.total),
          style: _cellStyle(colors, weight: FontWeight.w600),
        ),
        _textCell(
          colors,
          hasCost ? formatUsdAmount(model.costUsd!) : l10n.billCostUnpriced,
          style: _cellStyle(
            colors,
            color: hasCost ? colors.primary : colors.textMuted,
            weight: hasCost ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
  }

  TableRow _buildTotalRow(AppColorsExtension colors, AppLocalizations l10n) {
    final bold = _cellStyle(colors, weight: FontWeight.w700);
    return TableRow(
      decoration: BoxDecoration(
        color: colors.mutedBackground,
        border: Border(top: BorderSide(color: colors.borderDefault)),
      ),
      children: [
        _textCell(
          colors,
          l10n.billTableHeaderTotal,
          align: TextAlign.left,
          style: bold,
        ),
        _textCell(colors, totalRequests.toString(), style: bold),
        _textCell(colors, formatTokenCount(totalUsage.input), style: bold),
        _textCell(colors, formatTokenCount(totalUsage.output), style: bold),
        _textCell(
          colors,
          totalUsage.cacheReadReported || totalUsage.cacheRead > 0
              ? formatTokenCount(totalUsage.cacheRead)
              : '-',
          style: bold,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: AppSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.center,
            child: BillCacheHitValue(
              usage: totalUsage,
              textStyle: bold,
              badgeSize: _hitRateBadgeSize,
              centerNumberWithBadge: true,
            ),
          ),
        ),
        _textCell(colors, formatTokenCount(totalUsage.total), style: bold),
        _textCell(
          colors,
          hasAnyPriced ? formatUsdAmount(totalCostUsd) : '-',
          style: _cellStyle(
            colors,
            color: hasAnyPriced ? colors.primary : colors.textMuted,
            weight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.borderDefault),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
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
        children: [
          _buildHeaderRow(colors, l10n),
          for (final model in rows) _buildDataRow(colors, l10n, model),
          _buildTotalRow(colors, l10n),
        ],
      ),
    );
  }
}

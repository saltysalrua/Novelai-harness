import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';

/// 移动端 LLM 模型用量卡片列表：无横向挤压，每张卡片清晰展示模型、供应商、金额与 6 项核心指标。
class BillModelCardList extends StatelessWidget {
  final List<BillModelUsage> rows;

  const BillModelCardList({super.key, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          _BillModelMobileCard(row: rows[i]),
        ],
      ],
    );
  }
}

class _BillModelMobileCard extends StatelessWidget {
  final BillModelUsage row;

  const _BillModelMobileCard({required this.row});

  Widget _buildHeader(AppColorsExtension colors, AppLocalizations l10n) {
    final hasCost = row.costUsd != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                row.modelId,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              if (row.provider.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                AppBadge(
                  label: row.provider,
                  variant: AppBadgeVariant.neutral,
                  shape: AppBadgeShape.pill,
                  fontSize: 10.5,
                  animate: false,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          hasCost ? formatUsdAmount(row.costUsd!) : l10n.billCostUnpriced,
          style: TextStyle(
            fontSize: hasCost ? 14.5 : 11.5,
            fontWeight: hasCost ? FontWeight.w700 : FontWeight.w500,
            color: hasCost ? colors.primary : colors.textMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsGrid(AppColorsExtension colors, AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.mutedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: l10n.billTableHeaderTotal,
                  value: formatTokenCount(row.usage.total),
                  bold: true,
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: l10n.billTableHeaderRequests,
                  value: row.requests.toString(),
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: l10n.billTableHeaderHitRate,
                  value: '',
                  valueBuilder: (_, style) =>
                      BillCacheHitValue(usage: row.usage, textStyle: style),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: l10n.cacheUsageInputUncached,
                  value: formatTokenCount(row.usage.input),
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: l10n.billTableHeaderOutput,
                  value: formatTokenCount(row.usage.output),
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: l10n.billTableHeaderCacheRead,
                  value: row.usage.cacheReadReported || row.usage.cacheRead > 0
                      ? formatTokenCount(row.usage.cacheRead)
                      : '-',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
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
          _buildHeader(colors, l10n),
          const SizedBox(height: 10),
          _buildMetricsGrid(colors, l10n),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;
  final Widget Function(BuildContext context, TextStyle style)? valueBuilder;
  final bool bold;

  const _MiniMetric({
    required this.label,
    required this.value,
    this.valueBuilder,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final valueStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
      color: colors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: colors.textMuted),
        ),
        const SizedBox(height: 2),
        if (valueBuilder != null)
          valueBuilder!(context, valueStyle)
        else
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: valueStyle,
          ),
      ],
    );
  }
}

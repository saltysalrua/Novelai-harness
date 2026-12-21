import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';

/// 账单页缓存命中率上报完整度
enum BillCacheReportStatus { complete, partial, unreported }

/// 账单页缓存命中率展示数据：未报告或部分报告的未报告部分按 0% 命中计入。
class BillCacheHitInfo {
  final String displayValue;
  final BillCacheReportStatus status;

  const BillCacheHitInfo({required this.displayValue, required this.status});

  bool get needsNotice => status != BillCacheReportStatus.complete;

  factory BillCacheHitInfo.fromUsage(TokenUsage usage) {
    if (usage.totalInput <= 0) {
      return const BillCacheHitInfo(
        displayValue: '-',
        status: BillCacheReportStatus.complete,
      );
    }
    final ratio = usage.cacheRead / usage.totalInput;
    final label = '${(ratio * 100).toStringAsFixed(1)}%';
    if (usage.cacheReadReported) {
      return BillCacheHitInfo(
        displayValue: label,
        status: BillCacheReportStatus.complete,
      );
    }
    return BillCacheHitInfo(
      displayValue: label,
      status: usage.cacheRead > 0
          ? BillCacheReportStatus.partial
          : BillCacheReportStatus.unreported,
    );
  }
}

/// 缓存命中率数值 + 右上角说明角标（桌面端悬停、移动端/桌面端点击均可查看原因）
class BillCacheHitValue extends StatelessWidget {
  final TokenUsage usage;
  final TextStyle textStyle;
  final double badgeSize;

  /// 在居中表格列中对称预留左右占位，确保纯数字本身严格居中对齐表头，不受右侧角标影响。
  final bool centerNumberWithBadge;

  const BillCacheHitValue({
    super.key,
    required this.usage,
    required this.textStyle,
    this.badgeSize = 11.5,
    this.centerNumberWithBadge = false,
  });

  static const double badgeGap = 2.0;

  @override
  Widget build(BuildContext context) {
    final info = BillCacheHitInfo.fromUsage(usage);
    final slotWidth = badgeGap + badgeSize;
    if (!info.needsNotice) {
      return Text(
        info.displayValue,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyle,
      );
    }

    final colors = context.colors;
    final l10n = context.l10n;
    final reason = switch (info.status) {
      BillCacheReportStatus.partial => l10n.billCacheHitPartialReason,
      BillCacheReportStatus.unreported => l10n.billCacheHitUnreportedReason,
      BillCacheReportStatus.complete => '',
    };
    final badgeColor = info.status == BillCacheReportStatus.partial
        ? colors.warning
        : colors.textMuted;

    return Tooltip(
      message: reason,
      triggerMode: TooltipTriggerMode.tap,
      waitDuration: const Duration(milliseconds: 200),
      showDuration: const Duration(seconds: 4),
      preferBelow: false,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (centerNumberWithBadge) SizedBox(width: slotWidth),
            Flexible(
              child: Text(
                info.displayValue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            const SizedBox(width: badgeGap),
            Icon(
              Icons.info_outline_rounded,
              size: badgeSize,
              color: badgeColor,
            ),
          ],
        ),
      ),
    );
  }
}

/// 账单页单个汇总指标数据
class BillKpiItem {
  final String label;
  final String value;
  final Widget Function(BuildContext context, TextStyle valueStyle)?
  valueBuilder;
  final String? footnote;
  final bool emphasize;

  const BillKpiItem({
    required this.label,
    required this.value,
    this.valueBuilder,
    this.footnote,
    this.emphasize = false,
  });
}

/// 账单页顶部汇总指标网格：桌面端 4 列横排，移动端自动切换为 2×2 卡片网格。
class BillKpiGrid extends StatelessWidget {
  final List<BillKpiItem> items;
  final bool isCompact;

  const BillKpiGrid({super.key, required this.items, required this.isCompact});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    if (!isCompact) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.sm),
              Expanded(child: _BillKpiCard(item: items[i])),
            ],
          ],
        ),
      );
    }

    // 移动端 2 列配对，每行等高
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: AppSpacing.sm));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _BillKpiCard(item: items[i])),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: i + 1 < items.length
                    ? _BillKpiCard(item: items[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _BillKpiCard extends StatelessWidget {
  final BillKpiItem item;

  const _BillKpiCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Builder(
            builder: (context) {
              final valueStyle = TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: item.emphasize ? colors.primary : colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              );
              if (item.valueBuilder != null) {
                return item.valueBuilder!(context, valueStyle);
              }
              return Text(
                item.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: valueStyle,
              );
            },
          ),
          if (item.footnote != null && item.footnote!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              item.footnote!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    const tabular = [FontFeature.tabularFigures()];
    const hitRateBadgeSize = 11.5;

    TextStyle headerStyle() => TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: colors.textMuted,
    );
    TextStyle cellStyle({Color? color, FontWeight? weight}) => TextStyle(
      fontSize: 12,
      fontWeight: weight,
      color: color ?? colors.textPrimary,
      fontFeatures: tabular,
    );

    String fmt(int v) => UsageLedgerService.formatTokens(v);

    Widget textCell(
      String text, {
      TextAlign align = TextAlign.center,
      TextStyle? style,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(
          text,
          textAlign: align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style ?? cellStyle(),
        ),
      );
    }

    TableRow buildDataRow(BillModelUsage model) {
      final hasCost = model.costUsd != null;
      return TableRow(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colors.borderSubtle, width: 0.5),
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
          textCell(model.requests.toString()),
          textCell(fmt(model.usage.input)),
          textCell(fmt(model.usage.output)),
          textCell(
            model.usage.cacheReadReported || model.usage.cacheRead > 0
                ? fmt(model.usage.cacheRead)
                : '-',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Align(
              alignment: Alignment.center,
              child: BillCacheHitValue(
                usage: model.usage,
                textStyle: cellStyle(),
                badgeSize: hitRateBadgeSize,
                centerNumberWithBadge: true,
              ),
            ),
          ),
          textCell(
            fmt(model.usage.total),
            style: cellStyle(weight: FontWeight.w600),
          ),
          textCell(
            hasCost
                ? UsageLedgerService.formatUsd(model.costUsd!)
                : l10n.billCostUnpriced,
            style: cellStyle(
              color: hasCost ? colors.primary : colors.textMuted,
              weight: hasCost ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      );
    }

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
          TableRow(
            decoration: BoxDecoration(color: colors.mutedBackground),
            children: [
              textCell(
                l10n.billTableHeaderModel,
                align: TextAlign.left,
                style: headerStyle(),
              ),
              textCell(l10n.billTableHeaderRequests, style: headerStyle()),
              textCell(l10n.cacheUsageInputUncached, style: headerStyle()),
              textCell(l10n.billTableHeaderOutput, style: headerStyle()),
              textCell(l10n.billTableHeaderCacheRead, style: headerStyle()),
              textCell(l10n.billTableHeaderHitRate, style: headerStyle()),
              textCell(l10n.billTableHeaderTotal, style: headerStyle()),
              textCell(l10n.billTableHeaderCost, style: headerStyle()),
            ],
          ),
          for (final model in rows) buildDataRow(model),
          TableRow(
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              border: Border(top: BorderSide(color: colors.borderDefault)),
            ),
            children: [
              textCell(
                l10n.billTableTotalRow,
                align: TextAlign.left,
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                totalRequests.toString(),
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                fmt(totalUsage.input),
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                fmt(totalUsage.output),
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                totalUsage.cacheReadReported || totalUsage.cacheRead > 0
                    ? fmt(totalUsage.cacheRead)
                    : '-',
                style: cellStyle(weight: FontWeight.w700),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Align(
                  alignment: Alignment.center,
                  child: BillCacheHitValue(
                    usage: totalUsage,
                    textStyle: cellStyle(weight: FontWeight.w700),
                    badgeSize: hitRateBadgeSize,
                    centerNumberWithBadge: true,
                  ),
                ),
              ),
              textCell(
                fmt(totalUsage.total),
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                hasAnyPriced ? UsageLedgerService.formatUsd(totalCostUsd) : '-',
                style: cellStyle(
                  color: hasAnyPriced ? colors.primary : colors.textMuted,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasCost = row.costUsd != null;
    String fmt(int v) => UsageLedgerService.formatTokens(v);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.borderDefault),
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
                      const SizedBox(height: 4),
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
                hasCost
                    ? UsageLedgerService.formatUsd(row.costUsd!)
                    : l10n.billCostUnpriced,
                style: TextStyle(
                  fontSize: hasCost ? 14.5 : 11.5,
                  fontWeight: hasCost ? FontWeight.w700 : FontWeight.w500,
                  color: hasCost ? colors.primary : colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                        value: fmt(row.usage.total),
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
                        valueBuilder: (_, style) => BillCacheHitValue(
                          usage: row.usage,
                          textStyle: style,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _MiniMetric(
                        label: l10n.cacheUsageInputUncached,
                        value: fmt(row.usage.input),
                      ),
                    ),
                    Expanded(
                      child: _MiniMetric(
                        label: l10n.billTableHeaderOutput,
                        value: fmt(row.usage.output),
                      ),
                    ),
                    Expanded(
                      child: _MiniMetric(
                        label: l10n.billTableHeaderCacheRead,
                        value:
                            row.usage.cacheReadReported ||
                                row.usage.cacheRead > 0
                            ? fmt(row.usage.cacheRead)
                            : '-',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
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
    const tabular = [FontFeature.tabularFigures()];

    TextStyle headerStyle() => TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: colors.textMuted,
    );
    TextStyle cellStyle({Color? color, FontWeight? weight}) => TextStyle(
      fontSize: 12,
      fontWeight: weight,
      color: color ?? colors.textPrimary,
      fontFeatures: tabular,
    );

    Widget textCell(
      String text, {
      TextAlign align = TextAlign.center,
      TextStyle? style,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(
          text,
          textAlign: align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style ?? cellStyle(),
        ),
      );
    }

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
          0: FlexColumnWidth(2.4),
          1: FlexColumnWidth(1.2),
          2: FlexColumnWidth(0.9),
          3: FlexColumnWidth(1.0),
          4: FlexColumnWidth(1.3),
        },
        children: [
          TableRow(
            decoration: BoxDecoration(color: colors.mutedBackground),
            children: [
              textCell(
                l10n.billTableHeaderModel,
                align: TextAlign.left,
                style: headerStyle(),
              ),
              textCell(
                l10n.billTableHeaderSource,
                align: TextAlign.left,
                style: headerStyle(),
              ),
              textCell(l10n.billTableHeaderCount, style: headerStyle()),
              textCell(l10n.billMetricImageOpusFree, style: headerStyle()),
              textCell(l10n.billTableHeaderShare, style: headerStyle()),
            ],
          ),
          for (final row in rows)
            TableRow(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colors.borderSubtle, width: 0.5),
                ),
              ),
              children: [
                textCell(
                  row.model,
                  align: TextAlign.left,
                  style: cellStyle(weight: FontWeight.w600),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AppBadge(
                      label: sourceLabel(l10n, row.source),
                      variant: _badgeVariantForSource(row.source),
                      shape: AppBadgeShape.pill,
                      fontSize: 10.5,
                      animate: false,
                    ),
                  ),
                ),
                textCell(
                  row.count.toString(),
                  style: cellStyle(weight: FontWeight.w700),
                ),
                textCell(row.opusFreeCount > 0 ? '${row.opusFreeCount}' : '-'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: _ShareBarCell(
                    share: totalCount > 0 ? row.count / totalCount : 0,
                  ),
                ),
              ],
            ),
          TableRow(
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              border: Border(top: BorderSide(color: colors.borderDefault)),
            ),
            children: [
              textCell(
                l10n.billTableTotalRow,
                align: TextAlign.left,
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell('', align: TextAlign.left),
              textCell(
                totalCount.toString(),
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                totalOpusFree > 0 ? '$totalOpusFree' : '-',
                style: cellStyle(weight: FontWeight.w700),
              ),
              textCell(
                totalCount > 0 ? '100%' : '-',
                style: cellStyle(weight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 移动端生图统计卡片列表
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
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          Builder(
            builder: (context) {
              final row = rows[i];
              final share = totalCount > 0 ? row.count / totalCount : 0.0;
              final pct = '${(share * 100).toStringAsFixed(1)}%';
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: colors.borderDefault),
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
                                variant: _badgeVariantForSource(row.source),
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
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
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
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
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
            },
          ),
        ],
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
              color: colors.mutedBackground,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: share.clamp(0.0, 1.0),
                child: Container(color: colors.primary),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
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

AppBadgeVariant _badgeVariantForSource(String source) => switch (source) {
  ImageGenSource.novelai => AppBadgeVariant.primary,
  ImageGenSource.inpaint => AppBadgeVariant.warning,
  ImageGenSource.upscale => AppBadgeVariant.success,
  ImageGenSource.comfyui => AppBadgeVariant.neutral,
  ImageGenSource.aiEdit => AppBadgeVariant.primary,
  ImageGenSource.preview => AppBadgeVariant.neutral,
  _ => AppBadgeVariant.neutral,
};

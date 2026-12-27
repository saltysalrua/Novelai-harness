import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';

/// 桌面端 LLM 模型用量明细表格 (带金额列与等宽右对齐数字)
class BillModelTable extends StatefulWidget {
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
  State<BillModelTable> createState() => _BillModelTableState();
}

class _BillModelTableState extends State<BillModelTable> {
  static const _tabular = [FontFeature.tabularFigures()];
  static const _hitRateBadgeSize = 11.5;

  int? _hoveredRowIndex;

  void _setHoveredRow(int index) {
    if (_hoveredRowIndex == index) return;
    setState(() => _hoveredRowIndex = index);
  }

  void _clearHoveredRow(int index) {
    if (_hoveredRowIndex != index) return;
    setState(() => _hoveredRowIndex = null);
  }

  Widget _hoverCell(int rowIndex, Widget child) {
    return MouseRegion(
      opaque: false,
      onEnter: (_) => _setHoveredRow(rowIndex),
      onExit: (_) => _clearHoveredRow(rowIndex),
      child: child,
    );
  }

  TextStyle _headerStyle(AppColorsExtension colors) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: colors.textSecondary,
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
    BuildContext context,
    AppColorsExtension colors,
    AppLocalizations l10n,
    BillModelUsage model,
    int index,
  ) {
    final hasCost = model.costUsd != null;
    final isHovered = _hoveredRowIndex == index;
    return TableRow(
      decoration: BoxDecoration(
        color: isHovered ? context.groupedRowHoverColor : null,
        border: Border(top: BorderSide(color: colors.borderSubtle, width: 0.5)),
      ),
      children: [
        _hoverCell(
          index,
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
        ),
        _hoverCell(index, _textCell(colors, model.requests.toString())),
        _hoverCell(
          index,
          _textCell(colors, formatTokenCount(model.usage.input)),
        ),
        _hoverCell(
          index,
          _textCell(colors, formatTokenCount(model.usage.output)),
        ),
        _hoverCell(
          index,
          _textCell(
            colors,
            model.usage.cacheReadReported || model.usage.cacheRead > 0
                ? formatTokenCount(model.usage.cacheRead)
                : '-',
          ),
        ),
        _hoverCell(
          index,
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
        ),
        _hoverCell(
          index,
          _textCell(
            colors,
            formatTokenCount(model.usage.total),
            style: _cellStyle(colors, weight: FontWeight.w600),
          ),
        ),
        _hoverCell(
          index,
          _textCell(
            colors,
            hasCost ? formatUsdAmount(model.costUsd!) : l10n.billCostUnpriced,
            style: _cellStyle(
              colors,
              color: hasCost ? colors.primary : colors.textMuted,
              weight: hasCost ? FontWeight.w600 : FontWeight.w400,
            ),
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
        _textCell(colors, widget.totalRequests.toString(), style: bold),
        _textCell(
          colors,
          formatTokenCount(widget.totalUsage.input),
          style: bold,
        ),
        _textCell(
          colors,
          formatTokenCount(widget.totalUsage.output),
          style: bold,
        ),
        _textCell(
          colors,
          widget.totalUsage.cacheReadReported || widget.totalUsage.cacheRead > 0
              ? formatTokenCount(widget.totalUsage.cacheRead)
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
              usage: widget.totalUsage,
              textStyle: bold,
              badgeSize: _hitRateBadgeSize,
              centerNumberWithBadge: true,
            ),
          ),
        ),
        _textCell(
          colors,
          formatTokenCount(widget.totalUsage.total),
          style: bold,
        ),
        _textCell(
          colors,
          widget.hasAnyPriced ? formatUsdAmount(widget.totalCostUsd) : '-',
          style: _cellStyle(
            colors,
            color: widget.hasAnyPriced ? colors.primary : colors.textMuted,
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
    final radius = BorderRadius.circular(AppRadius.lg);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: radius,
        border: context.flatFallbackBorder,
        boxShadow: context.shadowSurface,
      ),
      child: ClipRRect(
        borderRadius: radius,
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
            for (var i = 0; i < widget.rows.length; i++)
              _buildDataRow(context, colors, l10n, widget.rows[i], i),
            _buildTotalRow(colors, l10n),
          ],
        ),
      ),
    );
  }
}

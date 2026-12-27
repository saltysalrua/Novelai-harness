import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';

/// 桌面端生图统计明细表格
class BillImageTable extends StatefulWidget {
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
  State<BillImageTable> createState() => _BillImageTableState();
}

class _BillImageTableState extends State<BillImageTable> {
  static const _tabular = [FontFeature.tabularFigures()];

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
        _textCell(
          colors,
          l10n.billTableHeaderSource,
          align: TextAlign.left,
          style: style,
        ),
        _textCell(colors, l10n.billTableHeaderCount, style: style),
        _textCell(colors, l10n.billMetricImageOpusFree, style: style),
        _textCell(colors, l10n.billTableHeaderShare, style: style),
      ],
    );
  }

  TableRow _buildDataRow(
    BuildContext context,
    AppColorsExtension colors,
    AppLocalizations l10n,
    BillImageUsageRow row,
    int index,
  ) {
    final isHovered = _hoveredRowIndex == index;
    return TableRow(
      decoration: BoxDecoration(
        color: isHovered ? context.groupedRowHoverColor : null,
        border: Border(top: BorderSide(color: colors.borderSubtle, width: 0.5)),
      ),
      children: [
        _hoverCell(
          index,
          _textCell(
            colors,
            row.model,
            align: TextAlign.left,
            style: _cellStyle(colors, weight: FontWeight.w600),
          ),
        ),
        _hoverCell(
          index,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AppBadge(
                label: widget.sourceLabel(l10n, row.source),
                variant: billBadgeVariantForImageSource(row.source),
                shape: AppBadgeShape.pill,
                fontSize: 10.5,
                animate: false,
              ),
            ),
          ),
        ),
        _hoverCell(
          index,
          _textCell(
            colors,
            row.count.toString(),
            style: _cellStyle(colors, weight: FontWeight.w700),
          ),
        ),
        _hoverCell(
          index,
          _textCell(
            colors,
            row.opusFreeCount > 0 ? '${row.opusFreeCount}' : '-',
          ),
        ),
        _hoverCell(
          index,
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: AppSpacing.sm,
            ),
            child: _ShareBarCell(
              share: widget.totalCount > 0 ? row.count / widget.totalCount : 0,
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
        _textCell(colors, '', align: TextAlign.left),
        _textCell(colors, widget.totalCount.toString(), style: bold),
        _textCell(
          colors,
          widget.totalOpusFree > 0 ? '${widget.totalOpusFree}' : '-',
          style: bold,
        ),
        _textCell(colors, widget.totalCount > 0 ? '100%' : '-', style: bold),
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
            0: FlexColumnWidth(2.4),
            1: FlexColumnWidth(1.2),
            2: FlexColumnWidth(0.9),
            3: FlexColumnWidth(1.0),
            4: FlexColumnWidth(1.3),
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

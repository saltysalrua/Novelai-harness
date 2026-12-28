import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';

const List<FontFeature> _kBillTableTabular = [FontFeature.tabularFigures()];

TextStyle billTableHeaderStyle(AppColorsExtension colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  color: colors.textSecondary,
);

TextStyle billTableCellStyle(
  AppColorsExtension colors, {
  Color? color,
  FontWeight? weight,
}) => TextStyle(
  fontSize: 12,
  fontWeight: weight,
  color: color ?? colors.textPrimary,
  fontFeatures: _kBillTableTabular,
);

Widget billTableTextCell(
  AppColorsExtension colors,
  String text, {
  TextAlign align = TextAlign.center,
  TextStyle? style,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.sm,
    ),
    child: Text(
      text,
      textAlign: align,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style ?? billTableCellStyle(colors),
    ),
  );
}

/// 桌面端账单用量明细表通用外框：统一管理行悬停态、表头/汇总行视觉与圆角阴影壳层。
class BillUsageTableShell extends StatefulWidget {
  final Map<int, TableColumnWidth> columnWidths;
  final List<Widget> headerCells;
  final List<List<Widget>> dataRows;
  final List<Widget> totalCells;

  const BillUsageTableShell({
    super.key,
    required this.columnWidths,
    required this.headerCells,
    required this.dataRows,
    required this.totalCells,
  });

  @override
  State<BillUsageTableShell> createState() => _BillUsageTableShellState();
}

class _BillUsageTableShellState extends State<BillUsageTableShell> {
  int? _hoveredRowIndex;

  @override
  void didUpdateWidget(covariant BillUsageTableShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hoveredRowIndex != null &&
        _hoveredRowIndex! >= widget.dataRows.length) {
      _hoveredRowIndex = null;
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppSoftContainer(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: widget.columnWidths,
        children: [
          TableRow(
            decoration: BoxDecoration(color: colors.mutedBackground),
            children: widget.headerCells,
          ),
          for (var i = 0; i < widget.dataRows.length; i++)
            TableRow(
              decoration: BoxDecoration(
                color: _hoveredRowIndex == i
                    ? context.groupedRowHoverColor
                    : null,
                border: Border(
                  top: BorderSide(color: colors.borderSubtle, width: 0.5),
                ),
              ),
              children: [
                for (final cell in widget.dataRows[i]) _hoverCell(i, cell),
              ],
            ),
          TableRow(
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              border: Border(top: BorderSide(color: colors.borderDefault)),
            ),
            children: widget.totalCells,
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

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
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowSurface,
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
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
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

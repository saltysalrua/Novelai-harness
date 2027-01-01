import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_image_card_list.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_kpi_grid.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_model_card_list.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_usage_table_shell.dart';

@DevStory(
  id: 'settings.bill_usage',
  category: DevStoryCategory.settings,
  title: 'Bill KPI & Usage Views',
  subtitle: 'settings/widgets/bill/*',
  icon: Icons.receipt_long_outlined,
  estimatedHeight: 560,
  order: 10,
)
Widget buildSettingsBillStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _SettingsBillStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _SettingsBillStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _SettingsBillStory({required this.triggerAllEpoch});

  @override
  State<_SettingsBillStory> createState() => _SettingsBillStoryState();
}

class _SettingsBillStoryState extends State<_SettingsBillStory> {
  bool _billMobileMode = false;

  static const List<BillKpiItem> _kpiItems = <BillKpiItem>[
    BillKpiItem(
      label: 'Monthly Spend',
      value: r'$12.40',
      footnote: '+8% vs last mo',
      emphasize: true,
    ),
    BillKpiItem(label: 'Requests', value: '1,420', footnote: '99.4% ok'),
    BillKpiItem(label: 'Cache Hit', value: '68%', footnote: 'Prompt cache'),
    BillKpiItem(label: 'Tokens', value: '4.2M', footnote: 'In + Out'),
  ];

  static const List<BillModelUsage> _demoBillModels = <BillModelUsage>[
    BillModelUsage(
      name: 'anthropic/claude-sonnet-4',
      requests: 842,
      usage: TokenUsage(
        input: 620000,
        output: 190000,
        cacheRead: 1380000,
        cacheWrite: 120000,
        cacheReadReported: true,
      ),
      costUsd: 8.42,
    ),
    BillModelUsage(
      name: 'openai/gpt-4o-mini',
      requests: 578,
      usage: TokenUsage(
        input: 410000,
        output: 95000,
        cacheRead: 0,
        cacheReadReported: false,
      ),
      costUsd: 3.98,
    ),
  ];

  static const List<BillImageUsageRow> _demoBillImages = <BillImageUsageRow>[
    BillImageUsageRow(
      source: ImageGenSource.novelai,
      model: 'nai-diffusion-4-5-full',
      count: 148,
      opusFreeCount: 124,
      paidCount: 24,
    ),
    BillImageUsageRow(
      source: ImageGenSource.inpaint,
      model: 'nai-diffusion-4-5-full-inpainting',
      count: 32,
      opusFreeCount: 28,
      paidCount: 4,
    ),
  ];

  @override
  void didUpdateWidget(covariant _SettingsBillStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _billMobileMode = !_billMobileMode);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'BillKpiGrid (compact 2×2)'),
        const BillKpiGrid(items: _kpiItems, isCompact: true),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'BillUsageTableShell / Cards / CacheHit',
          trailing: AppSegmentedPillBar<bool>(
            selectedValue: _billMobileMode,
            variant: AppPillVariant.soft,
            items: const [
              AppSegmentedItem(value: false, label: 'Table'),
              AppSegmentedItem(value: true, label: 'Cards'),
            ],
            onValueChanged: (v) => setState(() => _billMobileMode = v),
          ),
        ),
        if (!_billMobileMode)
          BillUsageTableShell(
            columnWidths: const {
              0: FlexColumnWidth(2.2),
              1: FlexColumnWidth(1.0),
              2: FlexColumnWidth(1.2),
              3: FlexColumnWidth(1.0),
            },
            headerCells: [
              billTableTextCell(
                colors,
                'Model',
                align: TextAlign.left,
                style: billTableHeaderStyle(colors),
              ),
              billTableTextCell(
                colors,
                'Reqs',
                style: billTableHeaderStyle(colors),
              ),
              billTableTextCell(
                colors,
                'Cache',
                style: billTableHeaderStyle(colors),
              ),
              billTableTextCell(
                colors,
                'Cost',
                align: TextAlign.right,
                style: billTableHeaderStyle(colors),
              ),
            ],
            dataRows: [
              for (final row in _demoBillModels)
                [
                  billTableTextCell(colors, row.modelId, align: TextAlign.left),
                  billTableTextCell(colors, '${row.requests}'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.sm,
                    ),
                    child: Center(
                      child: BillCacheHitValue(
                        usage: row.usage,
                        textStyle: billTableCellStyle(colors),
                        centerNumberWithBadge: true,
                      ),
                    ),
                  ),
                  billTableTextCell(
                    colors,
                    formatUsdAmount(row.costUsd ?? 0),
                    align: TextAlign.right,
                    style: billTableCellStyle(colors, weight: FontWeight.w600),
                  ),
                ],
            ],
            totalCells: [
              billTableTextCell(
                colors,
                'Total',
                align: TextAlign.left,
                style: billTableCellStyle(colors, weight: FontWeight.w700),
              ),
              billTableTextCell(
                colors,
                '1420',
                style: billTableCellStyle(colors, weight: FontWeight.w700),
              ),
              billTableTextCell(
                colors,
                '54.1%',
                style: billTableCellStyle(colors, weight: FontWeight.w700),
              ),
              billTableTextCell(
                colors,
                r'$12.40',
                align: TextAlign.right,
                style: billTableCellStyle(
                  colors,
                  color: colors.primary,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          )
        else ...[
          const BillModelCardList(rows: _demoBillModels),
          const SizedBox(height: AppSpacing.sm),
          BillImageCardList(
            rows: _demoBillImages,
            totalCount: 180,
            sourceLabel: (_, src) => src.toUpperCase(),
          ),
        ],
      ],
    );
  }
}

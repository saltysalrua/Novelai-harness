import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill_metric_widgets.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 账单设置页内子分段
enum BillSettingsSegment { models, images }

class _ModelBillViewCache {
  final BillSummary summary;
  final int modelCount;
  final String selectedProvider;
  final String query;
  final List<String> providers;
  final String effectiveProvider;
  final List<BillModelUsage> filtered;
  final int filteredReqs;
  final TokenUsage filteredUsage;
  final double filteredCost;
  final int pricedCount;
  final int unpricedCount;
  final bool hasFilters;

  const _ModelBillViewCache({
    required this.summary,
    required this.modelCount,
    required this.selectedProvider,
    required this.query,
    required this.providers,
    required this.effectiveProvider,
    required this.filtered,
    required this.filteredReqs,
    required this.filteredUsage,
    required this.filteredCost,
    required this.pricedCount,
    required this.unpricedCount,
    required this.hasFilters,
  });

  bool matches(BillSummary nextSummary, String nextProvider, String nextQuery) {
    return identical(summary, nextSummary) &&
        modelCount == nextSummary.models.length &&
        selectedProvider == nextProvider &&
        query == nextQuery;
  }
}

class _ImageBillViewCache {
  final BillImageSummary summary;
  final int rowCount;
  final String selectedSource;
  final String query;
  final String localeName;
  final List<String> observedSources;
  final String effectiveSource;
  final List<BillImageUsageRow> filtered;
  final int filteredTotal;
  final int filteredOpusFree;
  final int filteredPaid;
  final String topSourceValue;
  final String? topSourceFootnote;
  final bool hasFilters;

  const _ImageBillViewCache({
    required this.summary,
    required this.rowCount,
    required this.selectedSource,
    required this.query,
    required this.localeName,
    required this.observedSources,
    required this.effectiveSource,
    required this.filtered,
    required this.filteredTotal,
    required this.filteredOpusFree,
    required this.filteredPaid,
    required this.topSourceValue,
    required this.topSourceFootnote,
    required this.hasFilters,
  });

  bool matches(
    BillImageSummary nextSummary,
    String nextSource,
    String nextQuery,
    String nextLocaleName,
  ) {
    return identical(summary, nextSummary) &&
        rowCount == nextSummary.rows.length &&
        selectedSource == nextSource &&
        query == nextQuery &&
        localeName == nextLocaleName;
  }
}

/// Bill 页：按周期与维度统计 LLM Token 费用账单及独立生图统计 (只读)
class BillSettingsTab extends StatefulWidget {
  final StudioViewModel viewModel;
  final SettingsController? controller;
  final BillSettingsSegment initialSegment;
  final ValueNotifier<BillSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const BillSettingsTab({
    super.key,
    required this.viewModel,
    this.controller,
    this.initialSegment = BillSettingsSegment.models,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<BillSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
    AppSegmentedItem(
      value: BillSettingsSegment.models,
      label: l10n.billTabModelUsage,
      icon: Icons.receipt_long_rounded,
    ),
    AppSegmentedItem(
      value: BillSettingsSegment.images,
      label: l10n.billTabImageStats,
      icon: Icons.photo_library_outlined,
    ),
  ];

  @override
  State<BillSettingsTab> createState() => _BillSettingsTabState();
}

class _BillSettingsTabState extends State<BillSettingsTab>
    with SettingsSegmentStateMixin<BillSettingsTab, BillSettingsSegment> {
  static const double _compactBreakpoint = 680.0;

  late final SettingsController _controller;
  late final bool _ownsController;

  BillPeriod _billPeriod = BillPeriod.today;

  @override
  BillSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<BillSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  String _selectedProvider = '';
  String _selectedImageSource = '';
  final ValueNotifier<String> _modelQueryNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> _imageModelQueryNotifier = ValueNotifier<String>(
    '',
  );

  late final TextEditingController _modelSearchController =
      TextEditingController();
  late final TextEditingController _imageSearchController =
      TextEditingController();
  late final SmoothWheelScrollController _modelScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _imageScrollController =
      SmoothWheelScrollController();

  late BillSummary _cachedSummary;
  late BillImageSummary _cachedImageSummary;
  _ModelBillViewCache? _modelViewCache;
  _ImageBillViewCache? _imageViewCache;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    _refreshSummaries();
    _warmCatalogIfNeeded();
  }

  @override
  void didUpdateWidget(covariant BillSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _refreshSummaries();
      _warmCatalogIfNeeded();
    }
  }

  @override
  void dispose() {
    _modelQueryNotifier.dispose();
    _imageModelQueryNotifier.dispose();
    _modelSearchController.dispose();
    _imageSearchController.dispose();
    _modelScrollController.dispose();
    _imageScrollController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _refreshSummaries() {
    _cachedSummary = widget.viewModel.buildBillSummary(_billPeriod);
    _cachedImageSummary = widget.viewModel.buildImageBillSummary(_billPeriod);
  }

  void _warmCatalogIfNeeded() {
    if (_cachedSummary.unpricedModelCount <= 0 ||
        _controller.isModelsDevCatalogLoaded) {
      return;
    }
    unawaited(
      _controller.ensureModelsDevCatalogLoaded().then((loaded) {
        if (!loaded || !mounted) return;
        setState(_refreshSummaries);
      }),
    );
  }

  void _selectPeriod(BillPeriod period) {
    if (_billPeriod == period) return;
    setState(() {
      _billPeriod = period;
      _refreshSummaries();
    });
    _warmCatalogIfNeeded();
  }

  void _resetModelFilters() {
    _modelSearchController.clear();
    _modelQueryNotifier.value = '';
    if (_selectedProvider.isNotEmpty) {
      setState(() => _selectedProvider = '');
    }
  }

  void _resetImageFilters() {
    _imageSearchController.clear();
    _imageModelQueryNotifier.value = '';
    if (_selectedImageSource.isNotEmpty) {
      setState(() => _selectedImageSource = '');
    }
  }

  String _periodLabel(AppLocalizations l10n, BillPeriod period) =>
      switch (period) {
        BillPeriod.today => l10n.billPeriodToday,
        BillPeriod.last7d => l10n.billPeriodLast7Days,
        BillPeriod.last30d => l10n.billPeriodLast30Days,
        BillPeriod.all => l10n.commonAll,
      };

  String _imageSourceLabel(AppLocalizations l10n, String source) =>
      switch (source) {
        ImageGenSource.novelai => l10n.comfyBackendNovelAI,
        ImageGenSource.inpaint => l10n.billImageSourceInpaint,
        ImageGenSource.upscale => l10n.billImageSourceUpscale,
        ImageGenSource.comfyui => l10n.comfyBackendComfyUI,
        ImageGenSource.aiEdit => l10n.inpaintModeAiEdit,
        ImageGenSource.preview => l10n.billImageSourcePreview,
        _ => source,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isCompact = width < _compactBreakpoint;
        final hPad = SettingsPageMetrics.horizontalPadding(
          width,
          maxContentWidth: SettingsPageMetrics.billMaxWidth,
        );

        final expandPeriod = isCompact && !widget.showSegmentBar;
        final periodBar = AppSegmentedCardBar<BillPeriod>(
          expand: expandPeriod,
          scrollable: !expandPeriod,
          fontSize: 12.5,
          itemPadding: expandPeriod
              ? const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xs,
                )
              : const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
          items: [
            for (final period in BillPeriod.values)
              AppSegmentedItem(
                value: period,
                label: _periodLabel(l10n, period),
              ),
          ],
          selectedValue: _billPeriod,
          onValueChanged: _selectPeriod,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpacing.md,
                  hPad,
                  AppSpacing.smMd,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSectionHeader(title: l10n.settingsSectionUsageBill),
                    AppControlFlow(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        AppSegmentedCardBar<BillSettingsSegment>(
                          scrollable: true,
                          items: BillSettingsTab.buildSegmentItems(l10n),
                          selectedValue: activeSegment,
                          onValueChanged: selectSegment,
                        ),
                        periodBar,
                      ],
                    ),
                  ],
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
                itemCount: BillSettingsSegment.values.length,
                itemBuilder: (context, index) => switch (BillSettingsSegment
                    .values[index]) {
                  BillSettingsSegment.models => _buildModelUsagePage(
                    context,
                    hPad: hPad,
                    isCompact: isCompact,
                    inlinePeriodBar: widget.showSegmentBar ? null : periodBar,
                  ),
                  BillSettingsSegment.images => _buildImageStatsPage(
                    context,
                    hPad: hPad,
                    isCompact: isCompact,
                    inlinePeriodBar: widget.showSegmentBar ? null : periodBar,
                  ),
                },
              ),
            ),
          ],
        );
      },
    );
  }

  _ModelBillViewCache _resolveModelBillView(BillSummary summary, String query) {
    final existing = _modelViewCache;
    if (existing != null &&
        existing.matches(summary, _selectedProvider, query)) {
      return existing;
    }

    final providers = <String>{
      for (final m in summary.models)
        if (m.provider.isNotEmpty) m.provider,
    }.toList()..sort();

    final effectiveProvider = providers.contains(_selectedProvider)
        ? _selectedProvider
        : '';
    final normalizedQuery = query.trim().toLowerCase();

    final filtered = summary.models
        .where((row) {
          if (effectiveProvider.isNotEmpty &&
              row.provider != effectiveProvider) {
            return false;
          }
          if (normalizedQuery.isNotEmpty &&
              !row.name.toLowerCase().contains(normalizedQuery) &&
              !row.modelId.toLowerCase().contains(normalizedQuery)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    var filteredReqs = 0;
    var filteredUsage = const TokenUsage();
    var filteredCost = 0.0;
    var pricedCount = 0;
    var unpricedCount = 0;
    for (final row in filtered) {
      filteredReqs += row.requests;
      filteredUsage = filteredUsage.add(row.usage);
      if (row.costUsd != null) {
        filteredCost += row.costUsd!;
        pricedCount++;
      } else {
        unpricedCount++;
      }
    }

    final cache = _ModelBillViewCache(
      summary: summary,
      modelCount: summary.models.length,
      selectedProvider: _selectedProvider,
      query: query,
      providers: providers,
      effectiveProvider: effectiveProvider,
      filtered: filtered,
      filteredReqs: filteredReqs,
      filteredUsage: filteredUsage,
      filteredCost: filteredCost,
      pricedCount: pricedCount,
      unpricedCount: unpricedCount,
      hasFilters: effectiveProvider.isNotEmpty || normalizedQuery.isNotEmpty,
    );
    _modelViewCache = cache;
    return cache;
  }

  _ImageBillViewCache _resolveImageBillView(
    BillImageSummary summary,
    AppLocalizations l10n,
    String query,
  ) {
    final existing = _imageViewCache;
    if (existing != null &&
        existing.matches(
          summary,
          _selectedImageSource,
          query,
          l10n.localeName,
        )) {
      return existing;
    }

    final observedSources = summary.bySource.keys.toList()
      ..sort((a, b) {
        final ia = ImageGenSource.knownOrder.indexOf(a);
        final ib = ImageGenSource.knownOrder.indexOf(b);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });

    final effectiveSource = observedSources.contains(_selectedImageSource)
        ? _selectedImageSource
        : '';
    final normalizedQuery = query.trim().toLowerCase();

    final filtered = summary.rows
        .where((row) {
          if (effectiveSource.isNotEmpty && row.source != effectiveSource) {
            return false;
          }
          if (normalizedQuery.isNotEmpty &&
              !row.model.toLowerCase().contains(normalizedQuery) &&
              !_imageSourceLabel(
                l10n,
                row.source,
              ).toLowerCase().contains(normalizedQuery)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    var filteredTotal = 0;
    var filteredOpusFree = 0;
    var filteredPaid = 0;
    final filteredBySource = <String, int>{};
    for (final row in filtered) {
      filteredTotal += row.count;
      filteredOpusFree += row.opusFreeCount;
      filteredPaid += row.paidCount;
      filteredBySource[row.source] =
          (filteredBySource[row.source] ?? 0) + row.count;
    }

    String topSourceValue = '-';
    String? topSourceFootnote;
    if (filteredBySource.isNotEmpty) {
      final topEntry = filteredBySource.entries.reduce(
        (a, b) => a.value >= b.value ? a : b,
      );
      topSourceValue = _imageSourceLabel(l10n, topEntry.key);
      topSourceFootnote = l10n.billImageCountUnit(topEntry.value);
    }

    final cache = _ImageBillViewCache(
      summary: summary,
      rowCount: summary.rows.length,
      selectedSource: _selectedImageSource,
      query: query,
      localeName: l10n.localeName,
      observedSources: observedSources,
      effectiveSource: effectiveSource,
      filtered: filtered,
      filteredTotal: filteredTotal,
      filteredOpusFree: filteredOpusFree,
      filteredPaid: filteredPaid,
      topSourceValue: topSourceValue,
      topSourceFootnote: topSourceFootnote,
      hasFilters: effectiveSource.isNotEmpty || normalizedQuery.isNotEmpty,
    );
    _imageViewCache = cache;
    return cache;
  }

  Widget _buildModelUsagePage(
    BuildContext context, {
    required double hPad,
    required bool isCompact,
    Widget? inlinePeriodBar,
  }) {
    final l10n = context.l10n;
    final summary = _cachedSummary;
    final providers = <String>{
      for (final m in summary.models)
        if (m.provider.isNotEmpty) m.provider,
    }.toList()..sort();
    final effectiveProvider = providers.contains(_selectedProvider)
        ? _selectedProvider
        : '';
    final topPad = SettingsPageMetrics.topPadding(
      showSegmentBar: widget.showSegmentBar,
    );

    return SingleChildScrollView(
      controller: _modelScrollController,
      padding: EdgeInsets.fromLTRB(
        hPad,
        topPad,
        hPad,
        SettingsPageMetrics.bottomScrollPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summary.models.isNotEmpty) ...[
            _buildToolbar(
              isCompact: isCompact,
              periodBar: inlinePeriodBar,
              dropdown: AppDropdown<String>(
                value: effectiveProvider,
                variant: AppDropdownVariant.compact,
                height: AppFormMetrics.toolbarHeight,
                items: [
                  AppDropdownItem(
                    value: '',
                    label: l10n.billFilterAllProviders,
                  ),
                  for (final p in providers)
                    AppDropdownItem(value: p, label: p),
                ],
                onChanged: (v) => setState(() => _selectedProvider = v),
              ),
              searchField: AppSearchField(
                controller: _modelSearchController,
                hintText: l10n.billFilterSearchHint,
                height: AppFormMetrics.toolbarHeight,
                onChanged: (v) => _modelQueryNotifier.value = v,
                onClear: () => _modelQueryNotifier.value = '',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            ValueListenableBuilder<String>(
              valueListenable: _modelQueryNotifier,
              builder: (context, query, _) {
                final view = _resolveModelBillView(summary, query);
                final filtered = view.filtered;
                final filteredReqs = view.filteredReqs;
                final filteredUsage = view.filteredUsage;
                final filteredCost = view.filteredCost;
                final pricedCount = view.pricedCount;
                final unpricedCount = view.unpricedCount;
                final hasFilters = view.hasFilters;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BillKpiGrid(
                      isCompact: isCompact,
                      items: [
                        BillKpiItem(
                          label: l10n.billMetricEstimatedCost,
                          value: pricedCount > 0
                              ? formatUsdAmount(filteredCost)
                              : '-',
                          footnote: unpricedCount > 0
                              ? l10n.billMetricUnpricedCount(unpricedCount)
                              : null,
                          emphasize: pricedCount > 0,
                        ),
                        BillKpiItem(
                          label: l10n.billTableHeaderRequests,
                          value: filteredReqs.toString(),
                        ),
                        BillKpiItem(
                          label: l10n.billMetricTotalTokens,
                          value: formatTokenCount(filteredUsage.total),
                        ),
                        BillKpiItem(
                          label: l10n.billMetricCacheHitRate,
                          value: '',
                          valueBuilder: (_, style) => BillCacheHitValue(
                            usage: filteredUsage,
                            textStyle: style,
                            badgeSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (filtered.isEmpty)
                      AppEmptyState(
                        icon: Icons.filter_list_off_rounded,
                        title: l10n.billFilterEmptyRecords,
                        isCompact: true,
                        action: hasFilters
                            ? AppActionButton(
                                label: l10n.billFilterReset,
                                variant: AppActionButtonVariant.tonal,
                                onPressed: _resetModelFilters,
                              )
                            : null,
                      )
                    else if (isCompact)
                      BillModelCardList(rows: filtered)
                    else
                      BillModelTable(
                        rows: filtered,
                        totalRequests: filteredReqs,
                        totalUsage: filteredUsage,
                        totalCostUsd: filteredCost,
                        hasAnyPriced: pricedCount > 0,
                      ),
                  ],
                );
              },
            ),
          ] else ...[
            if (inlinePeriodBar != null) ...[
              Align(alignment: Alignment.centerLeft, child: inlinePeriodBar),
              const SizedBox(height: AppSpacing.lg),
            ],
            AppEmptyState(
              icon: Icons.receipt_long_rounded,
              title: l10n.billEmptyRecords,
              isCompact: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageStatsPage(
    BuildContext context, {
    required double hPad,
    required bool isCompact,
    Widget? inlinePeriodBar,
  }) {
    final l10n = context.l10n;
    final summary = _cachedImageSummary;
    final observedSources = summary.bySource.keys.toList()
      ..sort((a, b) {
        final ia = ImageGenSource.knownOrder.indexOf(a);
        final ib = ImageGenSource.knownOrder.indexOf(b);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });
    final effectiveSource = observedSources.contains(_selectedImageSource)
        ? _selectedImageSource
        : '';
    final topPad = SettingsPageMetrics.topPadding(
      showSegmentBar: widget.showSegmentBar,
    );

    return SingleChildScrollView(
      controller: _imageScrollController,
      padding: EdgeInsets.fromLTRB(
        hPad,
        topPad,
        hPad,
        SettingsPageMetrics.bottomScrollPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summary.rows.isNotEmpty) ...[
            _buildToolbar(
              isCompact: isCompact,
              periodBar: inlinePeriodBar,
              dropdown: AppDropdown<String>(
                value: effectiveSource,
                variant: AppDropdownVariant.compact,
                height: AppFormMetrics.toolbarHeight,
                items: [
                  AppDropdownItem(value: '', label: l10n.billFilterAllSources),
                  for (final s in observedSources)
                    AppDropdownItem(
                      value: s,
                      label: _imageSourceLabel(l10n, s),
                    ),
                ],
                onChanged: (v) => setState(() => _selectedImageSource = v),
              ),
              searchField: AppSearchField(
                controller: _imageSearchController,
                hintText: l10n.billFilterSearchHint,
                height: AppFormMetrics.toolbarHeight,
                onChanged: (v) => _imageModelQueryNotifier.value = v,
                onClear: () => _imageModelQueryNotifier.value = '',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            ValueListenableBuilder<String>(
              valueListenable: _imageModelQueryNotifier,
              builder: (context, query, _) {
                final view = _resolveImageBillView(summary, l10n, query);
                final filtered = view.filtered;
                final filteredTotal = view.filteredTotal;
                final filteredOpusFree = view.filteredOpusFree;
                final filteredPaid = view.filteredPaid;
                final topSourceValue = view.topSourceValue;
                final topSourceFootnote = view.topSourceFootnote;
                final hasFilters = view.hasFilters;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BillKpiGrid(
                      isCompact: isCompact,
                      items: [
                        BillKpiItem(
                          label: l10n.billMetricImageTotal,
                          value: l10n.billImageCountUnit(filteredTotal),
                          emphasize: filteredTotal > 0,
                        ),
                        BillKpiItem(
                          label: l10n.billMetricImageOpusFree,
                          value: filteredOpusFree.toString(),
                          footnote: filteredTotal > 0
                              ? '${(filteredOpusFree * 100 / filteredTotal).toStringAsFixed(0)}%'
                              : null,
                        ),
                        BillKpiItem(
                          label: l10n.billMetricImagePaidOrOther,
                          value: filteredPaid.toString(),
                        ),
                        BillKpiItem(
                          label: l10n.billMetricImageTopSource,
                          value: topSourceValue,
                          footnote: topSourceFootnote,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (filtered.isEmpty)
                      AppEmptyState(
                        icon: Icons.filter_list_off_rounded,
                        title: l10n.billFilterEmptyRecords,
                        isCompact: true,
                        action: hasFilters
                            ? AppActionButton(
                                label: l10n.billFilterReset,
                                variant: AppActionButtonVariant.tonal,
                                onPressed: _resetImageFilters,
                              )
                            : null,
                      )
                    else if (isCompact)
                      BillImageCardList(
                        rows: filtered,
                        totalCount: filteredTotal,
                        sourceLabel: _imageSourceLabel,
                      )
                    else
                      BillImageTable(
                        rows: filtered,
                        totalCount: filteredTotal,
                        totalOpusFree: filteredOpusFree,
                        sourceLabel: _imageSourceLabel,
                      ),
                  ],
                );
              },
            ),
          ] else ...[
            if (inlinePeriodBar != null) ...[
              Align(alignment: Alignment.centerLeft, child: inlinePeriodBar),
              const SizedBox(height: AppSpacing.lg),
            ],
            AppEmptyState(
              icon: Icons.photo_library_outlined,
              title: l10n.billImageEmptyRecords,
              isCompact: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildToolbar({
    required bool isCompact,
    required Widget? periodBar,
    required Widget dropdown,
    required Widget searchField,
  }) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (periodBar != null) ...[
            Align(alignment: Alignment.centerLeft, child: periodBar),
            const SizedBox(height: AppSpacing.sm),
          ],
          dropdown,
          const SizedBox(height: AppSpacing.sm),
          searchField,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final filterControls = Row(
          children: [
            SizedBox(width: 180, child: dropdown),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: searchField),
          ],
        );
        if (periodBar == null) return filterControls;
        if (constraints.maxWidth >= 780) {
          return Row(
            children: [
              periodBar,
              const SizedBox(width: AppSpacing.md),
              Expanded(child: filterControls),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: periodBar),
            const SizedBox(height: AppSpacing.sm),
            filterControls,
          ],
        );
      },
    );
  }
}

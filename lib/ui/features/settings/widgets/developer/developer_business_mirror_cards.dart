import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/nai_generation_params.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_cache_hit_value.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_image_card_list.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_kpi_grid.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_model_card_list.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_usage_table_shell.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/shared/settings_master_rail.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_diff_dialog.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/shared/widgets/prompt_organizer_category_selector.dart';

/// 业务镜像节点 1：跨模块共享组件（CloudSync 与 Prompt 整理分类选择器）
class DeveloperSharedBusinessShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperSharedBusinessShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperSharedBusinessShowcase> createState() =>
      _DeveloperSharedBusinessShowcaseState();
}

class _DeveloperSharedBusinessShowcaseState
    extends State<DeveloperSharedBusinessShowcase> {
  bool _isSyncing = false;
  int _conflictCount = 1;
  Set<String> _excludedCategories = <String>{'other'};
  Timer? _syncDemoTimer;

  static final List<CloudSyncDiffItem> _demoDiffItems = <CloudSyncDiffItem>[
    CloudSyncDiffItem(
      id: 'diff_conflict_1',
      scope: CloudSyncScope.promptLibrary,
      itemKey: 'sunset-rooftop',
      title: 'Sunset Rooftop Preset',
      subtitle: 'Modified on both local & remote',
      action: CloudSyncDiffAction.conflict,
      localSummary: 'steps: 28, cfg: 5.5',
      remoteSummary: 'steps: 32, cfg: 6.0',
      fieldDiffs: const [
        CloudSyncFieldDiff(field: 'steps', localValue: '28', remoteValue: '32'),
        CloudSyncFieldDiff(field: 'cfg', localValue: '5.5', remoteValue: '6.0'),
      ],
      localUpdatedAt: DateTime(2026, 4, 15, 14, 28),
      remoteUpdatedAt: DateTime(2026, 4, 15, 14, 29),
      defaultResolution: CloudSyncResolution.keepLocal,
    ),
    CloudSyncDiffItem(
      id: 'diff_upload_1',
      scope: CloudSyncScope.preferences,
      itemKey: 'theme.shadowScale',
      title: 'Appearance Preferences',
      subtitle: 'Local newer than cloud',
      action: CloudSyncDiffAction.upload,
      localSummary: 'shadowScale: 1.0',
      defaultResolution: CloudSyncResolution.keepLocal,
    ),
  ];

  static final CloudSyncPlan _demoPlan = CloudSyncPlan(
    mode: PromptLibrarySyncMode.merge,
    items: _demoDiffItems,
    warnings: const ['1 conflict requires review before merge.'],
    workerProtocolVersion: 2,
    httpRequests: 2,
    dailyRequestsUsed: 128,
    dailyRequestBudget: 1000,
    generatedAt: DateTime(2026, 4, 15, 14, 30),
  );

  static final List<CloudSyncHistoryRecord> _demoHistory =
      <CloudSyncHistoryRecord>[
        CloudSyncHistoryRecord(
          id: 'hist_1',
          syncedAt: DateTime(2026, 4, 15, 14, 30),
          mode: PromptLibrarySyncMode.merge,
          isAuto: false,
          httpRequests: 3,
          uploadedBlobs: 1,
          downloadedBlobs: 2,
          pushedCount: 4,
          pulledCount: 9,
          deletedLocalCount: 0,
          deletedRemoteCount: 1,
          conflictResolvedCount: 1,
          skippedCount: 0,
          items: _demoDiffItems,
        ),
        CloudSyncHistoryRecord(
          id: 'hist_2',
          syncedAt: DateTime(2026, 4, 15, 10, 15),
          mode: PromptLibrarySyncMode.merge,
          isAuto: true,
          httpRequests: 1,
          uploadedBlobs: 0,
          downloadedBlobs: 1,
          pushedCount: 1,
          pulledCount: 2,
          deletedLocalCount: 0,
          deletedRemoteCount: 0,
          conflictResolvedCount: 0,
          skippedCount: 0,
        ),
      ];

  Future<void> _openFullHistoryModal() {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AppDialogScaffold(
        title: 'CloudSyncHistoryView (Full)',
        width: 760,
        maxHeight: 540,
        minimalChrome: true,
        onClose: () => Navigator.of(ctx).pop(),
        body: SizedBox(
          height: 440,
          child: CloudSyncHistoryView(history: _demoHistory),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant DeveloperSharedBusinessShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _runSyncDemo();
    }
  }

  @override
  void dispose() {
    _syncDemoTimer?.cancel();
    super.dispose();
  }

  void _runSyncDemo() {
    _syncDemoTimer?.cancel();
    setState(() => _isSyncing = true);
    _syncDemoTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _conflictCount = _conflictCount == 0 ? 1 : 0;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'CloudSyncStatusCard',
          trailing: AppActionButton(
            label: _isSyncing ? 'Syncing' : 'Simulate',
            variant: AppActionButtonVariant.ghost,
            onPressed: _runSyncDemo,
          ),
        ),
        CloudSyncStatusCard(
          isReady: true,
          isSyncing: _isSyncing,
          syncStage: _isSyncing ? 'Pulling remote snapshots…' : null,
          hostLabel: 'sync.example.workers.dev',
          lastSyncAt: DateTime(2026, 4, 15, 14, 30),
          dailyRequestsUsed: 128,
          dailyRequestBudget: 1000,
          pendingConflictCount: _conflictCount,
          e2eeActive: true,
          statusMessage: 'Delta sync healthy',
          onResolveConflicts: () => setState(() => _conflictCount = 0),
          embedded: true,
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'CloudSyncDeltaSummary & CloudSyncWarningBanner',
        ),
        const CloudSyncDeltaSummary(
          pushed: 4,
          pulled: 9,
          deleted: 1,
          runSpacing: AppSpacing.xs,
        ),
        const SizedBox(height: AppSpacing.sm),
        const CloudSyncWarningBanner(
          warnings: <String>[
            '1 local draft conflict waiting for manual merge.',
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'CloudSyncDiffDialog & CloudSyncHistoryView',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppActionButton(
                label: 'Diff',
                variant: AppActionButtonVariant.outlined,
                onPressed: () => unawaited(
                  CloudSyncDiffDialog.show(context, plan: _demoPlan),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                label: 'History',
                variant: AppActionButtonVariant.tonal,
                onPressed: () => unawaited(_openFullHistoryModal()),
              ),
            ],
          ),
        ),
        Container(
          height: 180,
          decoration: BoxDecoration(
            color: context.colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: context.colors.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: CloudSyncHistoryView(history: _demoHistory, compact: true),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'PromptOrganizerCategorySelector'),
        PromptOrganizerCategorySelector(
          excludedCategories: _excludedCategories,
          onToggleCategory: (category) {
            setState(() {
              final next = Set<String>.of(_excludedCategories);
              if (!next.add(category)) {
                next.remove(category);
              }
              _excludedCategories = next;
            });
          },
        ),
      ],
    );
  }
}

/// 业务镜像节点 2：设置域业务卡片（账单 KPI、模型卡与技能/工具卡片预览）
class DeveloperSettingsBusinessShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperSettingsBusinessShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperSettingsBusinessShowcase> createState() =>
      _DeveloperSettingsBusinessShowcaseState();
}

class _DeveloperSettingsBusinessShowcaseState
    extends State<DeveloperSettingsBusinessShowcase> {
  String _selectedModelId = 'claude-sonnet-4';
  bool _skillEnabled = true;
  bool _skillPinned = true;
  bool _toolEnabled = false;
  bool _billMobileMode = false;
  String _selectedRailId = 'anthropic';

  static const List<String> _railProviders = <String>[
    'anthropic',
    'openai',
    'google',
    'deepseek',
    'openrouter',
    'local-vllm',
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

  static const List<LlmModelConfig> _demoModels = <LlmModelConfig>[
    LlmModelConfig(
      id: 'claude-sonnet-4',
      name: 'Claude Sonnet 4',
      reasoning: true,
      input: <String>['text', 'image'],
      contextWindow: 200000,
    ),
    LlmModelConfig(
      id: 'gpt-4o-mini',
      name: 'GPT-4o Mini',
      input: <String>['text', 'image'],
      contextWindow: 128000,
    ),
  ];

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

  @override
  void didUpdateWidget(covariant DeveloperSettingsBusinessShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _selectedModelId = _selectedModelId == 'claude-sonnet-4'
            ? 'gpt-4o-mini'
            : 'claude-sonnet-4';
        _skillEnabled = !_skillEnabled;
        _toolEnabled = !_toolEnabled;
        _billMobileMode = !_billMobileMode;
        final nextRailIdx =
            (_railProviders.indexOf(_selectedRailId) + 1) %
            _railProviders.length;
        _selectedRailId = _railProviders[nextRailIdx];
      });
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
          title: 'Bill Usage (TableShell / Cards / CacheHit)',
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
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'ModelCard'),
        for (var i = 0; i < _demoModels.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          ModelCard(
            model: _demoModels[i],
            isSelected: _selectedModelId == _demoModels[i].id,
            onSelect: (m) => setState(() => _selectedModelId = m.id),
            onEdit: (_) {},
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'Skill & Tool Cards (AppSelectableItemCard)',
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSelectableItemCard(
              width: null,
              title: 'nai5-art-direction',
              subtitle: '',
              description:
                  'Use when the user wants emotional or symbolic visual expression.',
              isSelected: _skillEnabled,
              onTap: () => setState(() => _skillEnabled = !_skillEnabled),
              footerLeading: [
                AppIconLabel(
                  leading: Icon(
                    Icons.folder_zip_outlined,
                    size: 12,
                    color: colors.textMuted,
                  ),
                  label: '4 个文件',
                  gap: AppSpacing.xxs,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
              ],
              footerTrailing: [
                if (_skillEnabled)
                  AppIconButton(
                    icon: _skillPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 30,
                    iconSize: 16,
                    variant: _skillPinned
                        ? AppIconButtonVariant.tonal
                        : AppIconButtonVariant.ghost,
                    backgroundColor: _skillPinned ? colors.primaryTint : null,
                    iconColor: _skillPinned ? colors.primary : null,
                    tooltip: 'Pin skill',
                    onPressed: () =>
                        setState(() => _skillPinned = !_skillPinned),
                  ),
                AppIconButton(
                  icon: Icons.download_rounded,
                  size: 30,
                  iconSize: 16,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Export skill',
                  onPressed: () {},
                ),
                AppIconButton(
                  icon: Icons.edit_outlined,
                  size: 30,
                  iconSize: 16,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Edit skill',
                  onPressed: () {},
                ),
                AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  size: 30,
                  iconSize: 16,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Delete skill',
                  onPressed: () {},
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppSelectableItemCard(
              width: null,
              title: 'Danbooru Lookup',
              subtitle: 'tool.mcp',
              description: 'Queries canonical tag aliases offline.',
              isSelected: _toolEnabled,
              onTap: () => setState(() => _toolEnabled = !_toolEnabled),
              headerTrailing: [
                const AppBadge(
                  label: 'Custom',
                  variant: AppBadgeVariant.success,
                  fontSize: 10,
                  animate: false,
                ),
                const SizedBox(width: AppSpacing.xs),
                AppIconButton(
                  icon: Icons.code_rounded,
                  size: 26,
                  iconSize: 14,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Inspect schema',
                  onPressed: () {},
                ),
                AppIconButton(
                  icon: Icons.edit_outlined,
                  size: 26,
                  iconSize: 14,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Edit tool',
                  onPressed: () {},
                ),
                AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  size: 26,
                  iconSize: 14,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: 'Delete tool',
                  onPressed: () {},
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            DeveloperSectionLabel(
              title: 'SettingsMasterRail & SwitchBottomSheet',
              trailing: AppActionButton(
                label: 'Sheet',
                variant: AppActionButtonVariant.outlined,
                onPressed: () => unawaited(
                  showModalBottomSheet<void>(
                    context: context,
                    backgroundColor: colors.cardBackground,
                    builder: (ctx) => Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: SettingsSwitchBottomSheet<String>(
                        items: _railProviders,
                        isSelected: (p) => p == _selectedRailId,
                        searchHintText: 'Filter providers…',
                        matchesQuery: (p, q) =>
                            p.toLowerCase().contains(q.toLowerCase()),
                        titleOf: (p) => p,
                        onSelect: (p) {
                          setState(() => _selectedRailId = p);
                          Navigator.of(ctx).pop();
                        },
                        onAddNew: () => Navigator.of(ctx).pop(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 184,
              child: SettingsMasterRail(
                width: double.infinity,
                topMargin: 0,
                title: 'Providers',
                newButtonLabel: 'Add',
                onAddNew: () {},
                itemCount: 3,
                itemBuilder: (ctx, i) {
                  final id = _railProviders[i];
                  return SettingsMasterRailRow(
                    title: id,
                    isSelected: _selectedRailId == id,
                    onTap: () => setState(() => _selectedRailId = id),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 业务镜像节点 3：Studio 交互表面镜像（纯本地状态与 core 原语，零 Studio 业务依赖）
class DeveloperStudioMirrorShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperStudioMirrorShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperStudioMirrorShowcase> createState() =>
      _DeveloperStudioMirrorShowcaseState();
}

class _DeveloperStudioMirrorShowcaseState
    extends State<DeveloperStudioMirrorShowcase> {
  final TextEditingController _composerController = TextEditingController(
    text: 'Draft a twilight rooftop scene with warm rim lighting',
  );
  bool _thinkingExpanded = true;
  int _branchIndex = 1;
  int _brushTool = 0;
  int _widthPx = 832;
  int _heightPx = 1216;
  int _steps = 28;
  bool _isStreaming = false;
  int _questionChoice = 0;
  int _mobileDockTab = 0;
  List<String> _queuedMessages = <String>[
    'Shift lighting to dusk magenta',
    'Increase background bokeh',
  ];
  Timer? _streamTimer;

  bool get _isOpusFree => NaiGenerationParams(
    prompt: '',
    width: _widthPx,
    height: _heightPx,
    steps: _steps,
  ).isOpusFree;

  @override
  void didUpdateWidget(covariant DeveloperStudioMirrorShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _simulateSend();
    }
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _composerController.dispose();
    super.dispose();
  }

  void _simulateSend() {
    _streamTimer?.cancel();
    setState(() {
      _isStreaming = true;
      _thinkingExpanded = true;
    });
    _streamTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _isStreaming = false;
        _branchIndex = _branchIndex >= 3 ? 1 : _branchIndex + 1;
        _questionChoice = (_questionChoice + 1) % 2;
        _mobileDockTab = (_mobileDockTab + 1) % 3;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'Agent Chat · Thinking Timeline & Branch Switcher',
        ),
        AppCollapsibleSection(
          title: _isStreaming ? 'Thinking (streaming…)' : 'Thinking · 1.2s',
          isExpanded: _thinkingExpanded,
          onExpansionChanged: (v) => setState(() => _thinkingExpanded = v),
          child: Text(
            '1. Inspect active canvas dimensions\n'
            '2. Keep character tags balanced\n'
            '3. Emit structured prompt update',
            style: AppTheme.monoStyle(
              fontSize: 11,
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.smMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppIconButton(
                    icon: Icons.chevron_left_rounded,
                    size: 24,
                    tooltip: 'Previous branch',
                    variant: AppIconButtonVariant.ghost,
                    onPressed: () => setState(
                      () => _branchIndex = _branchIndex <= 1
                          ? 3
                          : _branchIndex - 1,
                    ),
                  ),
                  Text(
                    '$_branchIndex / 3',
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                  AppIconButton(
                    icon: Icons.chevron_right_rounded,
                    size: 24,
                    tooltip: 'Next branch',
                    variant: AppIconButtonVariant.ghost,
                    onPressed: () => setState(
                      () => _branchIndex = _branchIndex >= 3
                          ? 1
                          : _branchIndex + 1,
                    ),
                  ),
                  const Spacer(),
                  AppBadge(
                    label: _isStreaming ? 'Streaming' : 'Ready',
                    variant: _isStreaming
                        ? AppBadgeVariant.primary
                        : AppBadgeVariant.success,
                    shape: AppBadgeShape.pill,
                    animate: false,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _composerController,
                      hintText: 'Ask Agent…',
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xsSm),
                  AppIconButton(
                    icon: _isStreaming
                        ? Icons.stop_rounded
                        : Icons.arrow_upward_rounded,
                    tooltip: _isStreaming ? 'Stop' : 'Send',
                    size: 34,
                    variant: AppIconButtonVariant.primary,
                    onPressed: _simulateSend,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'Inpaint Dock & Opus Free/Paid Badge',
          trailing: AppBadge(
            label: _isOpusFree ? 'Opus Free' : 'Paid Anlas',
            variant: _isOpusFree
                ? AppBadgeVariant.success
                : AppBadgeVariant.warning,
            shape: AppBadgeShape.pill,
            animate: false,
          ),
        ),
        AppFloatingDock(
          surface: AppFloatingDockSurface.tonalDock,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: [
              AppToolChip(
                icon: Icons.brush_outlined,
                label: 'Mask',
                isSelected: _brushTool == 0,
                onTap: () => setState(() => _brushTool = 0),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppToolChip(
                icon: Icons.cleaning_services_outlined,
                label: 'Erase',
                isSelected: _brushTool == 1,
                onTap: () => setState(() => _brushTool = 1),
              ),
              const Spacer(),
              Text(
                '$_widthPx×$_heightPx',
                style: AppTheme.monoStyle(
                  fontSize: 11,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          selectedValue: _widthPx == 832 ? 0 : 1,
          variant: AppPillVariant.soft,
          scrollable: true,
          items: const <AppSegmentedItem<int>>[
            AppSegmentedItem(value: 0, label: '832×1216 (Free)'),
            AppSegmentedItem(value: 1, label: '1216×1600 (Paid)'),
          ],
          onValueChanged: (v) => setState(() {
            if (v == 0) {
              _widthPx = 832;
              _heightPx = 1216;
            } else {
              _widthPx = 1216;
              _heightPx = 1600;
            }
          }),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppNumberSlider.integer(
          title: 'Steps',
          value: _steps,
          min: 10,
          max: 50,
          onChanged: (v) => setState(() => _steps = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'InlineAgentQuestionCard & ChatModelErrorCard (Mirror)',
        ),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.smMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Which framing should I apply to the character?',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xsSm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppToolChip(
                    label: 'Cowboy Shot',
                    isSelected: _questionChoice == 0,
                    onTap: () => setState(() => _questionChoice = 0),
                  ),
                  AppToolChip(
                    label: 'Full Body',
                    isSelected: _questionChoice == 1,
                    onTap: () => setState(() => _questionChoice = 1),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        Container(
          padding: const EdgeInsets.all(AppSpacing.smMd),
          decoration: BoxDecoration(
            color: colors.errorSurface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: colors.error.withValues(alpha: AppOpacity.borderActive),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 16, color: colors.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '429 Rate Limited · Retry in 3s',
                  style: TextStyle(fontSize: 11.5, color: colors.error),
                ),
              ),
              AppActionButton(
                label: 'Retry',
                variant: AppActionButtonVariant.danger,
                onPressed: _simulateSend,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'QueuedMessagesStrip & MobileStudioFloatingDock (Mirror)',
        ),
        if (_queuedMessages.isNotEmpty)
          AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _queuedMessages.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == _queuedMessages.length - 1
                          ? 0
                          : AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        AppBadge(
                          label: '#${i + 1}',
                          variant: AppBadgeVariant.neutral,
                          shape: AppBadgeShape.pill,
                          animate: false,
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        Expanded(
                          child: Text(
                            _queuedMessages[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        AppIconButton(
                          icon: Icons.close_rounded,
                          size: 22,
                          iconSize: 13,
                          variant: AppIconButtonVariant.ghost,
                          tooltip: 'Remove queued',
                          onPressed: () => setState(() {
                            _queuedMessages = List<String>.of(_queuedMessages)
                              ..removeAt(i);
                          }),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        else
          AppActionButton(
            label: 'Restore Queued Strip',
            variant: AppActionButtonVariant.ghost,
            onPressed: () => setState(
              () => _queuedMessages = <String>[
                'Shift lighting to dusk magenta',
                'Increase background bokeh',
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: AppFloatingDock(
            surface: AppFloatingDockSurface.glassDock,
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppToolChip(
                  icon: Icons.image_outlined,
                  label: 'Canvas',
                  isSelected: _mobileDockTab == 0,
                  onTap: () => setState(() => _mobileDockTab = 0),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppToolChip(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'Chat',
                  isSelected: _mobileDockTab == 1,
                  onTap: () => setState(() => _mobileDockTab = 1),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppToolChip(
                  icon: Icons.bookmarks_outlined,
                  label: 'Library',
                  isSelected: _mobileDockTab == 2,
                  onTap: () => setState(() => _mobileDockTab = 2),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 业务镜像节点 4：Studio 2D 控件、提示词组合卡与移动端双行词库工具栏镜像（零 Studio 依赖）
class DeveloperStudioControlsLibraryShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperStudioControlsLibraryShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperStudioControlsLibraryShowcase> createState() =>
      _DeveloperStudioControlsLibraryShowcaseState();
}

class _DemoLibraryMirrorEntry {
  final String id;
  final String category;
  final String Function(AppLocalizations l10n) labelOf;

  const _DemoLibraryMirrorEntry({
    required this.id,
    required this.category,
    required this.labelOf,
  });
}

class _DeveloperStudioControlsLibraryShowcaseState
    extends State<DeveloperStudioControlsLibraryShowcase> {
  final TextEditingController _libSearchController = TextEditingController();
  Offset _resNorm = const Offset(0.35, 0.65);
  Offset _watermarkNorm = const Offset(0.85, 0.88);
  double _watermarkOpacity = 0.45;
  String _categoryFilter = 'all';
  String _searchQuery = '';
  bool _sortAscending = true;
  bool _comboApplied = false;
  int _inboxPending = 3;
  int _customEntryCounter = 0;
  late List<_DemoLibraryMirrorEntry> _demoEntries = <_DemoLibraryMirrorEntry>[
    _DemoLibraryMirrorEntry(
      id: 'sunset',
      category: 'style',
      labelOf: (l10n) => l10n.devBoardMirrorSampleEntrySunset,
    ),
    _DemoLibraryMirrorEntry(
      id: 'portrait',
      category: 'character',
      labelOf: (l10n) => l10n.devBoardMirrorSampleEntryPortrait,
    ),
    _DemoLibraryMirrorEntry(
      id: 'rim_light',
      category: 'style',
      labelOf: (l10n) => l10n.devBoardMirrorSampleEntryRimLight,
    ),
  ];

  int get _resWidth => 512 + (_resNorm.dx * 1024).round() ~/ 64 * 64;
  int get _resHeight => 512 + (_resNorm.dy * 1024).round() ~/ 64 * 64;
  bool get _isOpusFree => NaiGenerationParams(
    prompt: '',
    width: _resWidth,
    height: _resHeight,
  ).isOpusFree;

  void _toggleSortOrder() {
    setState(() => _sortAscending = !_sortAscending);
  }

  void _addDemoEntry() {
    setState(() {
      _customEntryCounter++;
      final entryIndex = _customEntryCounter;
      final category = _categoryFilter == 'character' ? 'character' : 'style';
      _demoEntries = <_DemoLibraryMirrorEntry>[
        ..._demoEntries,
        _DemoLibraryMirrorEntry(
          id: 'custom_$entryIndex',
          category: category,
          labelOf: (l10n) => l10n.devBoardMirrorEntryCounter(entryIndex),
        ),
      ];
    });
  }

  List<_DemoLibraryMirrorEntry> _visibleDemoEntries(AppLocalizations l10n) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _demoEntries
        .where((entry) {
          if (_categoryFilter != 'all' && entry.category != _categoryFilter) {
            return false;
          }
          if (q.isEmpty) return true;
          return entry.labelOf(l10n).toLowerCase().contains(q);
        })
        .toList(growable: false);
    filtered.sort((a, b) {
      final cmp = a
          .labelOf(l10n)
          .toLowerCase()
          .compareTo(b.labelOf(l10n).toLowerCase());
      return _sortAscending ? cmp : -cmp;
    });
    return filtered;
  }

  @override
  void didUpdateWidget(
    covariant DeveloperStudioControlsLibraryShowcase oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _resNorm = _resNorm.dx < 0.5
            ? const Offset(0.72, 0.42)
            : const Offset(0.35, 0.65);
        _watermarkNorm = _watermarkNorm.dx > 0.5
            ? const Offset(0.15, 0.85)
            : const Offset(0.85, 0.88);
        _comboApplied = !_comboApplied;
        _sortAscending = !_sortAscending;
      });
    }
  }

  @override
  void dispose() {
    _libSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final visibleEntries = _visibleDemoEntries(l10n);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: l10n.devBoardMirrorResolutionWatermarkTitle,
          trailing: AppBadge(
            label:
                '$_resWidth×$_resHeight · ${_isOpusFree ? l10n.opusFree : l10n.inpaintRequiresPoints}',
            variant: _isOpusFree
                ? AppBadgeVariant.success
                : AppBadgeVariant.warning,
            shape: AppBadgeShape.pill,
            animate: false,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  const h = 92.0;
                  return AppPanGestureRegion(
                    onTapUp: (d) => setState(() {
                      _resNorm = Offset(
                        (d.localPosition.dx / w).clamp(0.0, 1.0),
                        (d.localPosition.dy / h).clamp(0.0, 1.0),
                      );
                    }),
                    onPanUpdate: (d) => setState(() {
                      _resNorm = Offset(
                        (d.localPosition.dx / w).clamp(0.0, 1.0),
                        (d.localPosition.dy / h).clamp(0.0, 1.0),
                      );
                    }),
                    child: Container(
                      height: h,
                      decoration: BoxDecoration(
                        color: colors.elevatedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: colors.borderDefault),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: _resNorm.dx * w - 6,
                            top: _resNorm.dy * h - 6,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          Positioned(
                            left: AppSpacing.xsSm,
                            bottom: AppSpacing.xs,
                            child: Text(
                              l10n.devBoardMirrorResolutionPadLabel,
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  const h = 92.0;
                  return AppPanGestureRegion(
                    onTapUp: (d) => setState(() {
                      _watermarkNorm = Offset(
                        (d.localPosition.dx / w).clamp(0.0, 1.0),
                        (d.localPosition.dy / h).clamp(0.0, 1.0),
                      );
                    }),
                    onPanUpdate: (d) => setState(() {
                      _watermarkNorm = Offset(
                        (d.localPosition.dx / w).clamp(0.0, 1.0),
                        (d.localPosition.dy / h).clamp(0.0, 1.0),
                      );
                    }),
                    child: Container(
                      height: h,
                      decoration: BoxDecoration(
                        color: colors.elevatedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: colors.borderDefault),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: _watermarkNorm.dx * w - 6,
                            top: _watermarkNorm.dy * h - 6,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: colors.info.withValues(
                                  alpha: _watermarkOpacity.clamp(0.25, 1.0),
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.xs,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: AppSpacing.xsSm,
                            bottom: AppSpacing.xs,
                            child: Text(
                              l10n.devBoardMirrorWatermarkPadLabel(
                                (_watermarkNorm.dx * 100).round(),
                                (_watermarkNorm.dy * 100).round(),
                              ),
                              style: AppTheme.monoStyle(
                                fontSize: 9.5,
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xsSm),
        AppNumberSlider(
          title: l10n.devBoardMirrorWatermarkOpacity,
          value: _watermarkOpacity,
          min: 0.1,
          max: 1.0,
          fractionDigits: 2,
          step: 0.05,
          onChanged: (v) => setState(() => _watermarkOpacity = v),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(title: l10n.devBoardMirrorPromptComboTitle),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.smMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.devBoardMirrorPromptComboSampleName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  AppBadge(
                    label: l10n.devBoardMirrorCategoryStyle,
                    variant: AppBadgeVariant.primary,
                    shape: AppBadgeShape.pill,
                    animate: false,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'backlighting, warm rim light, lens flare, floating dust particles',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.monoStyle(
                  fontSize: 11,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppActionButton(
                    label: _comboApplied
                        ? l10n.devBoardMirrorApplied
                        : l10n.devBoardMirrorApplyCombo,
                    icon: _comboApplied
                        ? Icons.check_rounded
                        : Icons.auto_awesome_outlined,
                    variant: _comboApplied
                        ? AppActionButtonVariant.tonal
                        : AppActionButtonVariant.primary,
                    onPressed: () =>
                        setState(() => _comboApplied = !_comboApplied),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: l10n.devBoardMirrorLibraryToolbarTitle,
          trailing: AppBadge(
            label: l10n.devBoardMirrorInboxCount(_inboxPending),
            variant: _inboxPending > 0
                ? AppBadgeVariant.warning
                : AppBadgeVariant.neutral,
            shape: AppBadgeShape.pill,
            animate: false,
          ),
        ),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppSearchField(
                      controller: _libSearchController,
                      hintText: l10n.devBoardMirrorSearchHint,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      onClear: () => setState(() => _searchQuery = ''),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.inbox_outlined,
                    size: 32,
                    variant: AppIconButtonVariant.tonal,
                    tooltip: l10n.devBoardMirrorOrganizeInbox,
                    onPressed: () => setState(
                      () => _inboxPending = _inboxPending > 0 ? 0 : 3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              Row(
                children: [
                  Expanded(
                    child: AppDropdown<String>(
                      value: _categoryFilter,
                      variant: AppDropdownVariant.chip,
                      items: [
                        AppDropdownItem(
                          value: 'all',
                          label: l10n.devBoardMirrorCategoryAll,
                        ),
                        AppDropdownItem(
                          value: 'style',
                          label: l10n.devBoardMirrorCategoryStyle,
                        ),
                        AppDropdownItem(
                          value: 'character',
                          label: l10n.devBoardMirrorCategoryCharacter,
                        ),
                      ],
                      onChanged: (v) => setState(() => _categoryFilter = v),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: _sortAscending
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 28,
                    variant: AppIconButtonVariant.tonal,
                    tooltip: _sortAscending
                        ? l10n.devBoardMirrorSortAsc
                        : l10n.devBoardMirrorSortDesc,
                    onPressed: _toggleSortOrder,
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  AppIconButton(
                    icon: Icons.add_rounded,
                    size: 28,
                    variant: AppIconButtonVariant.primary,
                    tooltip: l10n.devBoardMirrorNewEntry,
                    onPressed: _addDemoEntry,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              if (visibleEntries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Text(
                    l10n.devBoardMirrorEmptyMatches,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                )
              else
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final entry in visibleEntries)
                      AppBadge(
                        label: entry.labelOf(l10n),
                        variant: entry.category == 'style'
                            ? AppBadgeVariant.primary
                            : AppBadgeVariant.neutral,
                        shape: AppBadgeShape.pill,
                        animate: false,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

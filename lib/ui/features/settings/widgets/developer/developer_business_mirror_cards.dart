import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill/bill_kpi_grid.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_card.dart';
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
                if (_skillEnabled && _skillPinned)
                  const AppBadge(
                    label: '常驻',
                    variant: AppBadgeVariant.primary,
                    fontSize: 10.5,
                    animate: false,
                  ),
                const AppBadge(
                  icon: Icons.folder_zip_outlined,
                  label: '4 个文件',
                  variant: AppBadgeVariant.neutral,
                  fontSize: 10.5,
                  iconSize: 11.5,
                  animate: false,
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
  Timer? _streamTimer;

  bool get _isOpusFree => _widthPx * _heightPx <= 1048576 && _steps <= 28;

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
      ],
    );
  }
}

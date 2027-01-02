import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_editor_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_panel_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_resize_handle.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 宽屏收起左侧栏时，从画板左上角快捷悬浮条弹出的精简版提示词面板浮窗。
///
/// 聚焦高频核心编辑：正向/负向提示词（含自动补全、权重快捷操作、Token 计数与预设芯片）、
/// 存在多角色时的折叠快捷编辑，以及一键生图 / 展开完整侧栏入口。
class CompactPromptPopover extends StatefulWidget {
  final StudioViewModel viewModel;

  const CompactPromptPopover({super.key, required this.viewModel});

  /// 在触发按钮下方弹出精简提示词面板浮窗。
  static Future<void> show(
    BuildContext anchorContext, {
    required StudioViewModel viewModel,
  }) {
    return showAnchoredPopover<void>(
      context: anchorContext,
      preferAbove: false,
      gap: 6,
      minWidth: 380,
      maxWidth: 420,
      maxHeight: 580,
      builder: (_) => CompactPromptPopover(viewModel: viewModel),
    );
  }

  @override
  State<CompactPromptPopover> createState() => _CompactPromptPopoverState();
}

typedef _CompactEditorConfig = ({
  bool isComfyUi,
  bool enableTagAutocomplete,
  bool showTagTranslations,
  bool showTagCategoryColors,
  NaiModel model,
  String qualityPreset,
  bool transparentBg,
  String ucPresetKey,
  bool isMediumEffort,
});

class _CompactPromptPopoverState extends State<CompactPromptPopover> {
  late final RichPromptTextController _promptController;
  late final RichPromptTextController _negativeController;
  final PromptTokenUsageResolver _tokenResolver = PromptTokenUsageResolver();
  late final ValueNotifier<_CompactEditorConfig> _editorConfigNotifier;
  late final ValueNotifier<bool> _hasCharactersNotifier;
  late Listenable _clearLinkListenable;
  late Listenable _tokenUsageListenable;
  bool? _lastCategoryColors;
  int _activeTab = 0; // 0: 正向提示词, 1: 负向提示词

  _CompactEditorConfig _readEditorConfig() {
    final vm = widget.viewModel;
    final params = vm.params;
    return (
      isComfyUi: vm.isComfyUiMode,
      enableTagAutocomplete: vm.config.enableTagAutocomplete,
      showTagTranslations: vm.config.showTagTranslations,
      showTagCategoryColors: vm.config.showTagCategoryColors,
      model: params.model,
      qualityPreset: params.qualityPreset,
      transparentBg: params.transparentBg,
      ucPresetKey: params.ucPresetKey,
      isMediumEffort: params.isMediumEffort,
    );
  }

  Listenable _buildClearLinkListenable() => Listenable.merge([
    widget.viewModel.workbench.promptTextNotifier,
    _editorConfigNotifier,
  ]);

  Listenable _buildTokenUsageListenable() => Listenable.merge([
    widget.viewModel.workbench,
    widget.viewModel.workbench.promptTextNotifier,
    widget.viewModel.workbench.promptTokenCounterReadyRevision,
    _tokenResolver.tick,
  ]);

  @override
  void initState() {
    super.initState();
    final params = widget.viewModel.params;
    _promptController = RichPromptTextController(text: params.prompt);
    _negativeController = RichPromptTextController(text: params.negativePrompt);
    _editorConfigNotifier = ValueNotifier<_CompactEditorConfig>(
      _readEditorConfig(),
    );
    _hasCharactersNotifier = ValueNotifier<bool>(
      params.characterPrompts.isNotEmpty,
    );
    _clearLinkListenable = _buildClearLinkListenable();
    _tokenUsageListenable = _buildTokenUsageListenable();
    _attachListeners(widget.viewModel);
    _syncHighlightOptions();
    _maybePrecacheTokenizers();
  }

  void _attachListeners(StudioViewModel vm) {
    vm.workbench.promptTextNotifier.addListener(_syncFromViewModel);
    vm.addListener(_onModelOrConfigChanged);
    vm.workbench.addListener(_onModelOrConfigChanged);
  }

  void _detachListeners(StudioViewModel vm) {
    vm.workbench.promptTextNotifier.removeListener(_syncFromViewModel);
    vm.removeListener(_onModelOrConfigChanged);
    vm.workbench.removeListener(_onModelOrConfigChanged);
  }

  @override
  void didUpdateWidget(covariant CompactPromptPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _detachListeners(oldWidget.viewModel);
      _attachListeners(widget.viewModel);
      _clearLinkListenable = _buildClearLinkListenable();
      _tokenUsageListenable = _buildTokenUsageListenable();
    }
    _syncFromViewModel();
    _onModelOrConfigChanged();
  }

  void _syncFromViewModel() {
    final params = widget.viewModel.params;
    if (_promptController.text != params.prompt) {
      _promptController.text = params.prompt;
    }
    if (_negativeController.text != params.negativePrompt) {
      _negativeController.text = params.negativePrompt;
    }
  }

  void _syncHighlightOptions() {
    final showCategoryColors = widget.viewModel.config.showTagCategoryColors;
    if (_lastCategoryColors == showCategoryColors) return;
    _lastCategoryColors = showCategoryColors;
    _promptController.setHighlightOptions(categoryColors: showCategoryColors);
    _negativeController.setHighlightOptions(categoryColors: showCategoryColors);
  }

  void _maybePrecacheTokenizers() {
    final vm = widget.viewModel;
    final model = vm.params.model;
    if (!vm.isComfyUiMode && !vm.workbench.isPromptTokenCounterReady(model)) {
      unawaited(vm.workbench.precachePromptTokenizers(model));
    }
  }

  void _onModelOrConfigChanged() {
    _syncHighlightOptions();
    _maybePrecacheTokenizers();
    final nextConfig = _readEditorConfig();
    if (_editorConfigNotifier.value != nextConfig) {
      _editorConfigNotifier.value = nextConfig;
    }
    final nextHasCharacters =
        widget.viewModel.params.characterPrompts.isNotEmpty;
    if (_hasCharactersNotifier.value != nextHasCharacters) {
      _hasCharactersNotifier.value = nextHasCharacters;
    }
  }

  @override
  void dispose() {
    _detachListeners(widget.viewModel);
    _editorConfigNotifier.dispose();
    _hasCharactersNotifier.dispose();
    _tokenResolver.dispose();
    _promptController.dispose();
    _negativeController.dispose();
    super.dispose();
  }

  void _updatePrompt(String value) {
    widget.viewModel.updateParams(
      widget.viewModel.params.copyWith(prompt: value),
    );
  }

  void _updateNegative(String value) {
    widget.viewModel.updateParams(
      widget.viewModel.params.copyWith(negativePrompt: value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final l10n = context.l10n;
    final isPromptTab = _activeTab == 0;

    const double topHeaderReserve = 46.0;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.smMd,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.xsSm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: AppSegmentedCardBar<String>(
              scrollable: true,
              items: [
                AppSegmentedItem(
                  value: 'prompt',
                  label: l10n.promptsPositiveTitle,
                ),
                AppSegmentedItem(
                  value: 'undesired',
                  label: l10n.promptsNegativeTitle,
                ),
              ],
              selectedValue: isPromptTab ? 'prompt' : 'undesired',
              onValueChanged: (v) {
                setState(() => _activeTab = v == 'prompt' ? 0 : 1);
              },
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: _clearLinkListenable,
                builder: (context, _) {
                  final current = viewModel.params;
                  final hasClearableText = isPromptTab
                      ? current.prompt.trim().isNotEmpty
                      : (!current.isMediumEffort &&
                            current.negativePrompt.trim().isNotEmpty);
                  if (!hasClearableText) {
                    return const SizedBox.shrink();
                  }
                  return ClearTextLink(
                    onTap: () {
                      if (isPromptTab) {
                        _promptController.clear();
                        _updatePrompt('');
                      } else {
                        _negativeController.clear();
                        _updateNegative('');
                      }
                    },
                  );
                },
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                key: const Key('compact_prompt_open_full_button'),
                icon: Icons.view_sidebar_outlined,
                size: 26,
                iconSize: 15,
                radius: 6,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.quickPromptOpenFullTooltip,
                onPressed: () {
                  Navigator.of(context).pop();
                  viewModel.layout.setActiveSidebarTab(
                    StudioSidebarTab.prompts,
                    expandSidebar: true,
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );

    return KeyedSubtree(
      key: const Key('compact_prompt_popover'),
      child: AppFloatingHeaderScrimShell(
        scrimHeight: topHeaderReserve + 14,
        header: header,
        // 主体滚动区：全出血滚入顶部柔和渐隐遮罩下（无硬分割线）
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: topHeaderReserve),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ValueListenableBuilder<_CompactEditorConfig>(
                valueListenable: _editorConfigNotifier,
                builder: (context, editorConfig, _) {
                  return AppPageSideBySide(
                    index: _activeTab,
                    enableBlur: false,
                    child: isPromptTab
                        ? PromptEditorCard(
                            key: const Key('compact_prompt_positive_card'),
                            controller: _promptController,
                            onChanged: _updatePrompt,
                            hintText: l10n.promptsTabbedPromptHint,
                            minLines: 4,
                            maxLines: 10,
                            minHeight: 96,
                            maxHeight: 280,
                            embedded: true,
                            toolbar: buildPositivePromptToolbar(
                              context,
                              viewModel,
                              _promptController,
                            ),
                            enableAutocomplete:
                                editorConfig.enableTagAutocomplete,
                            showTranslation: editorConfig.showTagTranslations,
                            tokenUsageListenable: _tokenUsageListenable,
                            tokenUsageBuilder: () => _tokenResolver
                                .resolvePositive(viewModel, viewModel.params),
                          )
                        : PromptEditorCard(
                            key: const Key('compact_prompt_negative_card'),
                            controller: _negativeController,
                            onChanged: _updateNegative,
                            readOnly: editorConfig.isMediumEffort,
                            hintText: editorConfig.isMediumEffort
                                ? l10n.promptsMediumUcLocked
                                : l10n.promptsTabbedUndesiredHint,
                            minLines: 4,
                            maxLines: 10,
                            minHeight: 96,
                            maxHeight: 280,
                            embedded: true,
                            toolbar: buildNegativePromptToolbar(
                              context,
                              viewModel,
                            ),
                            enableAutocomplete:
                                editorConfig.enableTagAutocomplete,
                            showTranslation: editorConfig.showTagTranslations,
                            tokenUsageListenable: _tokenUsageListenable,
                            tokenUsageBuilder: () => _tokenResolver
                                .resolveNegative(viewModel, viewModel.params),
                          ),
                  );
                },
              ),

              ValueListenableBuilder<bool>(
                valueListenable: _hasCharactersNotifier,
                builder: (context, hasCharacters, _) {
                  if (!hasCharacters) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.smMd,
                      AppSpacing.xs,
                      AppSpacing.smMd,
                      AppSpacing.smMd,
                    ),
                    child: _CompactCharacterSection(
                      viewModel: viewModel,
                      editorConfigListenable: _editorConfigNotifier,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 精简浮窗中的多角色提示词折叠区 (默认收起，首次展开后再实例化编辑器并保留折叠收起动效)。
class _CompactCharacterSection extends StatefulWidget {
  final StudioViewModel viewModel;
  final ValueListenable<_CompactEditorConfig> editorConfigListenable;

  const _CompactCharacterSection({
    required this.viewModel,
    required this.editorConfigListenable,
  });

  @override
  State<_CompactCharacterSection> createState() =>
      _CompactCharacterSectionState();
}

class _CompactCharacterSectionState extends State<_CompactCharacterSection> {
  bool _expanded = false;
  bool _hasEverExpanded = false;
  late Listenable _listenable;

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel.workbench,
    widget.editorConfigListenable,
  ]);

  @override
  void initState() {
    super.initState();
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant _CompactCharacterSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel) ||
        !identical(
          oldWidget.editorConfigListenable,
          widget.editorConfigListenable,
        )) {
      _listenable = _buildListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewModel = widget.viewModel;

    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final characters = viewModel.params.characterPrompts;
        final enabledCount = characters.where((c) => c.enabled).length;
        final editorConfig = widget.editorConfigListenable.value;

        return AppCollapsibleSection(
          title: l10n.charPromptDeckTabCharacter,
          outlined: false,
          backgroundColor: context.colors.elevatedBackground,
          trailing: AppBadge(
            label: l10n.quickPromptCharactersCount(
              enabledCount,
              characters.length,
            ),
            variant: enabledCount > 0
                ? AppBadgeVariant.primary
                : AppBadgeVariant.neutral,
            fontSize: 10.5,
          ),
          isExpanded: _expanded,
          onExpansionChanged: (expanded) {
            if (_expanded != expanded) {
              setState(() {
                _expanded = expanded;
                if (expanded) _hasEverExpanded = true;
              });
            }
          },
          headerPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smMd,
            vertical: AppSpacing.mdLg / 2,
          ),
          contentPadding: const EdgeInsets.fromLTRB(
            AppSpacing.smMd,
            0,
            AppSpacing.smMd,
            AppSpacing.smMd,
          ),
          child: _hasEverExpanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < characters.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppSpacing.sm),
                      _CompactCharacterItem(
                        key: ValueKey<String>(characters[i].id),
                        character: characters[i],
                        index: i,
                        viewModel: viewModel,
                        editorConfig: editorConfig,
                      ),
                    ],
                  ],
                )
              : const SizedBox.shrink(),
        );
      },
    );
  }
}

class _CompactCharacterItem extends StatefulWidget {
  final NaiCharacterPrompt character;
  final int index;
  final StudioViewModel viewModel;
  final _CompactEditorConfig editorConfig;

  const _CompactCharacterItem({
    super.key,
    required this.character,
    required this.index,
    required this.viewModel,
    required this.editorConfig,
  });

  @override
  State<_CompactCharacterItem> createState() => _CompactCharacterItemState();
}

class _CompactCharacterItemState extends State<_CompactCharacterItem> {
  late final RichPromptTextController _controller;

  @override
  void initState() {
    super.initState();
    _controller = RichPromptTextController(text: widget.character.prompt);
  }

  @override
  void didUpdateWidget(covariant _CompactCharacterItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character.id == widget.character.id &&
        _controller.text != widget.character.prompt) {
      _controller.text = widget.character.prompt;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final character = widget.character;
    final viewModel = widget.viewModel;
    final title = character.name.trim().isNotEmpty
        ? character.name.trim()
        : l10n.charPromptDefaultName(widget.index + 1);

    _controller.setHighlightOptions(
      categoryColors: widget.editorConfig.showTagCategoryColors,
    );

    final borderRadius = BorderRadius.circular(AppRadius.md);
    final flatBorder = context.surfaceBorder;

    return Container(
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: borderRadius,
        boxShadow: context.shadowControl,
      ),
      foregroundDecoration: flatBorder != null
          ? BoxDecoration(borderRadius: borderRadius, border: flatBorder)
          : null,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: AppSurfaceToneScope(
          tone: AppSurfaceTone.card,
          child: Opacity(
            opacity: character.enabled ? 1.0 : AppOpacity.mutedHover,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.sm,
                    AppSpacing.smMd / 2,
                    AppSpacing.xsSm,
                    AppSpacing.smMd / 2,
                  ),
                  child: Row(
                    children: [
                      AppBadge(
                        label: '${widget.index + 1}',
                        fontSize: 10,
                        variant: AppBadgeVariant.neutral,
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      AppToolChip(
                        isSelected: character.enabled,
                        icon: character.enabled
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                        label: character.enabled
                            ? l10n.charPromptEnable
                            : l10n.charPromptDisable,
                        stableLabels: <String>[
                          l10n.charPromptEnable,
                          l10n.charPromptDisable,
                        ],
                        fontSize: 11,
                        iconSize: 12,
                        height: 24,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xsSm,
                        ),
                        onTap: () => viewModel.workbench.updateCharacterPrompt(
                          character.copyWith(enabled: !character.enabled),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: colors.borderSubtle),
                ResizableTextField(
                  controller: _controller,
                  onChanged: (value) => viewModel.workbench
                      .updateCharacterPrompt(character.copyWith(prompt: value)),
                  hintText: l10n.charPromptPromptHint,
                  defaultHeight: 54,
                  minHeight: 44,
                  maxHeight: 140,
                  enableAutocomplete: widget.editorConfig.enableTagAutocomplete,
                  showTranslation: widget.editorConfig.showTagTranslations,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xsSm,
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.42,
                    color: colors.textPrimary,
                  ),
                  hintStyle: TextStyle(
                    fontSize: 12,
                    height: 1.42,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

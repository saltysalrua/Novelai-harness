import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_position_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_edit_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_resize_handle.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';

/// 单个角色编辑卡：一体化卡片容器 (无嵌套边框) + 名称/启停/位置 + 正负提示词独立垂直拖拽调节。
///
/// 位置胶囊点击直接打开中间画板进行拖拽定位；编辑模式下悬停卡片滚轮可
/// 循环切换选中角色 (140ms 节流)，键盘方向键切换由 StudioView 全局处理。
class CharacterCardItem extends StatefulWidget {
  final NaiCharacterPrompt character;
  final int index;
  final int enabledTotal;
  final StudioViewModel viewModel;

  const CharacterCardItem({
    super.key,
    required this.character,
    required this.index,
    required this.enabledTotal,
    required this.viewModel,
  });

  @override
  State<CharacterCardItem> createState() => _CharacterCardItemState();
}

class _CharacterCardItemState extends State<CharacterCardItem> {
  static const double _defaultPromptHeight = 76.0;
  static const double _defaultNegativeHeight = 54.0;

  late final TextEditingController _nameController;
  late final RichPromptTextController _promptController;
  late final RichPromptTextController _negativeController;
  bool _isExpanded = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.character.name);
    _promptController = RichPromptTextController(text: widget.character.prompt);
    _negativeController = RichPromptTextController(
      text: widget.character.negativePrompt,
    );
  }

  @override
  void didUpdateWidget(covariant CharacterCardItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    final character = widget.character;
    if (oldWidget.character.id != character.id) return;
    if (_nameController.text != character.name) {
      _nameController.text = character.name;
    }
    if (_promptController.text != character.prompt) {
      _promptController.text = character.prompt;
    }
    if (_negativeController.text != character.negativePrompt) {
      _negativeController.text = character.negativePrompt;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _promptController.dispose();
    _negativeController.dispose();
    super.dispose();
  }

  void _update(NaiCharacterPrompt updated) {
    widget.viewModel.workbench.updateCharacterPrompt(updated);
  }

  void _saveToLibrary() {
    final character = widget.character;
    final title = character.name.trim().isNotEmpty
        ? character.name.trim()
        : context.l10n.charPromptDefaultName(widget.index + 1);
    unawaited(
      PromptComboEditDialog.show(
        context,
        viewModel: widget.viewModel,
        initialEntry: PromptComboEntry(
          id: '',
          title: title,
          category: PromptComboCategories.character,
          prompt: character.prompt.trim(),
          negativePrompt: character.negativePrompt.trim(),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ),
    );
  }

  /// 位置标签：AI 自动布局时显示 AI；自定义定位在 V5 显示百分比 (如 50%, 50%)，在 V4/V4.5 显示网格参考 (如 B2)
  String get _positionLabel {
    final c = widget.character;
    final model = widget.viewModel.params.model;
    if (!widget.viewModel.params.characterAiPosition) {
      final x = c.useCustomPosition ? c.positionX : _autoX();
      final y = c.useCustomPosition ? c.positionY : _autoY();
      if (model.supportsFreeCharacterPositioning) {
        final pctX = (x * 100).round();
        final pctY = (y * 100).round();
        return '$pctX%, $pctY%';
      }
      return _gridLabel(x, y);
    }
    return 'AI';
  }

  double _autoX() {
    final list = widget.viewModel.params.characterPrompts
        .where((x) => x.enabled)
        .toList();
    final idx = list.indexWhere((x) => x.id == widget.character.id);
    return NaiCharacterPositionLayout.positionForIndex(
      idx < 0 ? widget.index : idx,
      widget.enabledTotal,
    ).x;
  }

  double _autoY() {
    final list = widget.viewModel.params.characterPrompts
        .where((x) => x.enabled)
        .toList();
    final idx = list.indexWhere((x) => x.id == widget.character.id);
    return NaiCharacterPositionLayout.positionForIndex(
      idx < 0 ? widget.index : idx,
      widget.enabledTotal,
    ).y;
  }

  String _gridLabel(double x, double y) {
    final col = (x * 4).round().clamp(0, 4);
    final row = (y * 4).round().clamp(0, 4);
    return '${String.fromCharCode('A'.codeUnitAt(0) + col)}${row + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    // 同步设置项：标签分类着色开关 (设置弹窗保存后 viewModel 通知重建)
    final showCategoryColors = widget.viewModel.config.showTagCategoryColors;
    _promptController.setHighlightOptions(categoryColors: showCategoryColors);
    _negativeController.setHighlightOptions(categoryColors: showCategoryColors);

    final character = widget.character;
    final viewModel = widget.viewModel;
    final customMode = !viewModel.params.characterAiPosition;
    final isSelectedInCanvas =
        viewModel.workbench.isEditingCharacterPositions &&
        viewModel.workbench.selectedCharacterId == character.id;

    final animDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final card = AnimatedContainer(
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: isSelectedInCanvas
            ? context.tintSurface(
                colors.primaryTint,
                alpha: AppOpacity.disabled,
                surface: colors.elevatedBackground,
              )
            : colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: isSelectedInCanvas
            ? Border.all(color: colors.primary, width: 1.8)
            : context.surfaceBorder,
        boxShadow: context.shadowSurface,
      ),
      child: AppSurfaceToneScope(
        tone: AppSurfaceTone.elevated,
        child: AnimatedOpacity(
          duration: animDuration,
          curve: AppMotionCurves.smoothOut,
          opacity: character.enabled ? 1.0 : 0.55,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 第一行：轻量等宽序号 + 可编辑角色名 + 折叠/保存到词库/删除
              Row(
                children: [
                  Text(
                    '#${widget.index + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isSelectedInCanvas
                          ? colors.primary
                          : colors.textMuted,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppTextField(
                      controller: _nameController,
                      borderless: true,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                      hintText: l10n.charPromptNameHint,
                      hintStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.normal,
                        color: colors.textMuted,
                      ),
                      onChanged: (value) =>
                          _update(character.copyWith(name: value)),
                      onSubmitted: (value) =>
                          _update(character.copyWith(name: value.trim())),
                    ),
                  ),
                  AppMorphVisibility(
                    visible: !_isExpanded,
                    leadingGap: AppSpacing.xs,
                    child: _PositionPill(
                      label: _positionLabel,
                      isCustom: customMode,
                      isSelected: isSelectedInCanvas,
                      onTap: () {
                        if (viewModel.params.characterAiPosition) {
                          viewModel.workbench.setCharacterAiPosition(false);
                        }
                        viewModel.workbench.selectCharacterId(character.id);
                        viewModel.workbench.setEditingCharacterPositions(true);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.bookmark_add_outlined,
                    tooltip: l10n.charPromptSaveToLibraryTooltip,
                    variant: AppIconButtonVariant.ghost,
                    size: 26,
                    iconSize: 15,
                    radius: AppRadius.pill,
                    onPressed: _saveToLibrary,
                  ),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    tooltip: l10n.charPromptDeleteTooltip,
                    variant: AppIconButtonVariant.ghost,
                    size: 26,
                    iconSize: 15,
                    radius: AppRadius.pill,
                    onPressed: () {
                      final wb = viewModel.workbench;
                      final snapshot = wb.removeCharacterPromptWithUndo(
                        character.id,
                      );
                      if (snapshot == null) return;
                      showUndoToast(
                        context,
                        message: l10n.undoDeletedCharacter(character.name),
                        onUndo: () => wb.restoreCharacterPrompt(
                          snapshot.character,
                          snapshot.index,
                          previousSelectedId: snapshot.previousSelectedId,
                        ),
                        onCommit: wb.flushPendingParameterSave,
                      );
                    },
                  ),
                  AppIconButton(
                    icon: _isExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    tooltip: _isExpanded
                        ? l10n.charPromptCollapseTooltip
                        : l10n.charPromptExpandTooltip,
                    variant: AppIconButtonVariant.ghost,
                    size: 26,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    onPressed: () => setState(() => _isExpanded = !_isExpanded),
                    contentBuilder: (_, iconColor, iconSize) => AppIconSwap(
                      swapKey: _isExpanded,
                      enableBlur: false,
                      child: Icon(
                        _isExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        key: ValueKey<bool>(_isExpanded),
                        size: iconSize,
                        color: iconColor,
                      ),
                    ),
                  ),
                ],
              ),
              AppPanelReveal(
                visible: _isExpanded,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.sm),
                    // 第二行：启停开关 + 右侧坐标定位入口
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppSwitch(
                              value: character.enabled,
                              onChanged: (v) =>
                                  _update(character.copyWith(enabled: v)),
                            ),
                            const SizedBox(width: AppSpacing.xsSm),
                            Text(
                              character.enabled
                                  ? l10n.charPromptEnable
                                  : l10n.charPromptDisable,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: character.enabled
                                    ? colors.textSecondary
                                    : colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        _PositionPill(
                          label: _positionLabel,
                          isCustom: customMode,
                          isSelected: isSelectedInCanvas,
                          onTap: () {
                            if (viewModel.params.characterAiPosition) {
                              viewModel.workbench.setCharacterAiPosition(false);
                            }
                            viewModel.workbench.selectCharacterId(character.id);
                            viewModel.workbench.setEditingCharacterPositions(
                              true,
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    // 正向提示词输入区（多层轻投影卡片底块，零硬线框）
                    AppSoftContainer(
                      padding: EdgeInsets.zero,
                      radius: AppRadius.md,
                      backgroundColor: colors.cardBackground,
                      elevation: AppSurfaceElevation.control,
                      clipBehavior: Clip.antiAlias,
                      child: ResizableTextField(
                        controller: _promptController,
                        onChanged: (value) =>
                            _update(character.copyWith(prompt: value)),
                        hintText: l10n.charPromptPromptHint,
                        defaultHeight: _defaultPromptHeight,
                        initialHeight: viewModel.layout.characterPromptHeight,
                        onHeightChanged:
                            viewModel.layout.updateCharacterPromptHeight,
                        minHeight: 44,
                        maxHeight: 400,
                        resizeTooltip: l10n.charPromptResizePromptTooltip,
                        enableAutocomplete:
                            viewModel.config.enableTagAutocomplete,
                        showTranslation: viewModel.config.showTagTranslations,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.48,
                          color: colors.textPrimary,
                        ),
                        hintStyle: TextStyle(
                          fontSize: 13,
                          height: 1.48,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    // 负面提示词输入区（多层轻投影卡片底块，零硬线框）
                    AppSoftContainer(
                      padding: EdgeInsets.zero,
                      radius: AppRadius.md,
                      backgroundColor: colors.cardBackground,
                      elevation: AppSurfaceElevation.control,
                      clipBehavior: Clip.antiAlias,
                      child: ResizableTextField(
                        controller: _negativeController,
                        onChanged: (value) =>
                            _update(character.copyWith(negativePrompt: value)),
                        readOnly: widget.viewModel.params.isMediumEffort,
                        hintText: widget.viewModel.params.isMediumEffort
                            ? l10n.promptsMediumUcLocked
                            : l10n.charPromptNegativePromptHint,
                        defaultHeight: _defaultNegativeHeight,
                        initialHeight:
                            viewModel.layout.characterNegativePromptHeight,
                        onHeightChanged: viewModel
                            .layout
                            .updateCharacterNegativePromptHeight,
                        minHeight: 36,
                        maxHeight: 300,
                        resizeTooltip: l10n.charPromptResizeNegativeTooltip,
                        enableAutocomplete:
                            !widget.viewModel.params.isMediumEffort &&
                            viewModel.config.enableTagAutocomplete,
                        showTranslation: viewModel.config.showTagTranslations,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: colors.textSecondary,
                        ),
                        hintStyle: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // 编辑模式下悬停卡片滚轮可切换选中角色 (带节流)
    return CharacterWheelCycleListener(
      viewModel: viewModel,
      throttle: const Duration(milliseconds: 140),
      child: card,
    );
  }
}

/// 位置胶囊 (点击直接打开中间画板进行位置拖拽定位)
class _PositionPill extends StatelessWidget {
  final String label;
  final bool isCustom;
  final bool isSelected;
  final VoidCallback onTap;

  const _PositionPill({
    required this.label,
    required this.isCustom,
    this.isSelected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: l10n.charPromptEnterCanvasEditTooltip,
      child: AppTactileSurface(
        tier: AppTactileTier.button,
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        semanticButton: true,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          padding: AppPillMetrics.paddingForContent(
            fontSize: 11.0,
            vertical: 3.5,
            normalHorizontal: AppSpacing.xsSm,
            leadingIconSize: 12.0,
          ),
          decoration: BoxDecoration(
            color: isSelected ? colors.primary : colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            boxShadow: context.shadowControl,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.my_location_rounded,
                size: 12,
                color: isSelected
                    ? colors.onPrimary
                    : (isCustom ? colors.primary : colors.textMuted),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isSelected
                      ? colors.onPrimary
                      : (isCustom ? colors.primary : colors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

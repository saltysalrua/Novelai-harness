import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_card_item.dart';
import 'package:novelai_harness/ui/features/studio/widgets/fixed_affixes_card_content.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_edit_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

String _genderLabel(AppLocalizations l10n, NaiCharacterGender gender) =>
    switch (gender) {
      NaiCharacterGender.female => l10n.charPromptGenderFemale,
      NaiCharacterGender.male => l10n.charPromptGenderMale,
      NaiCharacterGender.other => l10n.charPromptGenderOther,
    };

/// 判断指针落点是否命中可编辑文本 (多角色/固定词缀输入框等)
bool _pointerDownHitsEditableText(PointerDownEvent event) {
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(result, event.position, event.viewId);
  return result.path.any((entry) => entry.target is RenderEditable);
}

/// 甲板滑动切页专用横向拖拽识别器。
///
/// 覆写 [addPointer]：
/// 1. 指针落点命中可编辑文本 (RenderEditable) 时直接不加入手势竞技场，
///    鼠标在输入框内框选文本完全交给输入框自身处理，杜绝「拖选文字被抢成滑动切页」；
/// 2. 可选提供 [canAcceptPointer]（窄屏下限制仅顶部切换头响应，避免与外层 PageView 横滑冲突）。
class _DeckSwipeRecognizer extends HorizontalDragGestureRecognizer {
  bool Function(Offset globalPosition)? canAcceptPointer;

  @override
  void addPointer(PointerDownEvent event) {
    if (_pointerDownHitsEditableText(event)) return;
    if (canAcceptPointer != null && !canAcceptPointer!(event.position)) {
      return;
    }
    super.addPointer(event);
  }
}

/// 提示词扩展甲板：将多角色提示词 (Character Prompts) 与固定词缀 (Fixed Affixes)
/// 合并为同一个支持左右手势滑动与点击切换的一体化卡片容器。
/// 顶部为全宽自适应分段指示栏，下层为流式自适应工具栏，彻底消除窄屏下的像素溢出与文字截断。
class PromptExtensionDeck extends StatefulWidget {
  final StudioViewModel viewModel;
  final TextEditingController prefixController;
  final TextEditingController suffixController;

  const PromptExtensionDeck({
    super.key,
    required this.viewModel,
    required this.prefixController,
    required this.suffixController,
  });

  @override
  State<PromptExtensionDeck> createState() => _PromptExtensionDeckState();
}

class _PromptExtensionDeckState extends State<PromptExtensionDeck> {
  int _activeTabIndex = 0; // 0: Character Prompts, 1: Fixed Affixes
  double _horizontalDragAccumulated = 0;

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.viewModel.layout.deckActiveTab;
  }

  @override
  void didUpdateWidget(covariant PromptExtensionDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_activeTabIndex != widget.viewModel.layout.deckActiveTab) {
      _activeTabIndex = widget.viewModel.layout.deckActiveTab;
    }
  }

  void _switchTab(int index) {
    if (_activeTabIndex == index) return;
    setState(() {
      _activeTabIndex = index;
    });
    widget.viewModel.layout.setDeckActiveTab(index);
  }

  /// 横向滑动切页：速度优先，位移回退兼容慢速拖拽
  void _handleSwipeEnd(DragEndDetails details) {
    final vx = details.primaryVelocity ?? 0;
    if ((vx < -80 || _horizontalDragAccumulated < -30) &&
        _activeTabIndex == 0) {
      // 向左滑 -> 切换到 Fixed Affixes
      _switchTab(1);
    } else if ((vx > 80 || _horizontalDragAccumulated > 30) &&
        _activeTabIndex == 1) {
      // 向右滑 -> 切换到 Character Prompts
      _switchTab(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewModel = widget.viewModel;
    final params = viewModel.params;
    final characters = params.characterPrompts;
    final limit = viewModel.workbench.characterPromptLimit;
    final supported = limit > 0;
    final isFull = viewModel.workbench.isCharacterPromptFull;
    final isAffixesEnabled = params.applyFixedPrompts;
    final isNarrow = MediaQuery.sizeOf(context).width < 900;

    return RawGestureDetector(
      key: const ValueKey('deck_swipe_detector'),
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        _DeckSwipeRecognizer:
            GestureRecognizerFactoryWithHandlers<_DeckSwipeRecognizer>(
              _DeckSwipeRecognizer.new,
              (recognizer) {
                recognizer
                  ..canAcceptPointer = isNarrow
                      ? (globalPos) {
                          final box = context.findRenderObject() as RenderBox?;
                          if (box == null || !box.hasSize) return true;
                          return box.globalToLocal(globalPos).dy <= 44.0;
                        }
                      : null
                  ..onStart = (_) {
                    _horizontalDragAccumulated = 0;
                  }
                  ..onUpdate = (d) {
                    _horizontalDragAccumulated += d.delta.dx;
                  }
                  ..onEnd = _handleSwipeEnd;
              },
            ),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. 顶部全宽分段指示栏 (复用 AppSegmentedCardBar，与上方正/负面提示词切换保持一致)
          AppSegmentedCardBar<int>(
            expand: true,
            enableDragSwitch: false,
            selectedValue: _activeTabIndex,
            onValueChanged: _switchTab,
            items: [
              AppSegmentedItem<int>(
                value: 0,
                label: l10n.charPromptDeckTabCharacter,
                badgeLabel: characters.isNotEmpty
                    ? '${characters.length}/$limit'
                    : null,
              ),
              AppSegmentedItem<int>(
                value: 1,
                label: l10n.charPromptDeckTabAffixes,
                badgeLabel: isAffixesEnabled ? l10n.charPromptEnabled : null,
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.sm),

          // 2. 二级操作栏 + 内容区合并为同一侧滑入场容器，避免上下动画脱节与工具栏交叉叠影
          AppPageSideBySide(
            index: _activeTabIndex,
            duration: AppMotionDurations.quick,
            curve: AppMotionCurves.smoothOut,
            slideDistance: AppMotionDistances.base,
            enableBlur: false,
            child: Column(
              key: ValueKey<int>(_activeTabIndex),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _activeTabIndex == 0
                    ? _buildCharacterPromptsToolbar(
                        viewModel: viewModel,
                        characters: characters,
                        supported: supported,
                        isFull: isFull,
                        params: params,
                        l10n: l10n,
                      )
                    : _buildFixedAffixesToolbar(
                        viewModel: viewModel,
                        isAffixesEnabled: isAffixesEnabled,
                        params: params,
                      ),
                const SizedBox(height: AppSpacing.smMd),
                _activeTabIndex == 0
                    ? _buildCharacterPromptsContent(viewModel, l10n)
                    : _buildFixedAffixesContent(viewModel),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 角色提示词二级操作工具栏：统一 36px 等高按钮 + 右侧 116px 对齐列 + 舒展定位概览条
  Widget _buildCharacterPromptsToolbar({
    required StudioViewModel viewModel,
    required List<NaiCharacterPrompt> characters,
    required bool supported,
    required bool isFull,
    required NaiGenerationParams params,
    required AppLocalizations l10n,
  }) {
    final colors = context.colors;
    final addButton = _buildAddCharacterButtons(viewModel, supported, isFull);
    if (characters.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('char_toolbar'),
        child: Align(alignment: Alignment.centerRight, child: addButton),
      );
    }

    final enabledChars = characters.where((c) => c.enabled).toList();
    final isFreeCoords = params.model.supportsFreeCharacterPositioning;
    final isAiMode = params.characterAiPosition;

    return KeyedSubtree(
      key: const ValueKey('char_toolbar'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppSegmentedCardBar<bool>(
                items: [
                  AppSegmentedItem(
                    value: true,
                    label: l10n.charPromptPositionAi,
                  ),
                  AppSegmentedItem(value: false, label: l10n.commonCustom),
                ],
                selectedValue: isAiMode,
                minHeight: 30,
                fontSize: 12,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                onValueChanged: (isAi) =>
                    viewModel.workbench.setCharacterAiPosition(isAi),
              ),
              const Spacer(),
              addButton,
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          // 舒展定位概览条：迷你 2D 预览点阵 + 简洁两行摘要 + 右侧等宽等高「画板编辑」键
          AppSoftContainer(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            radius: AppRadius.md,
            child: Row(
              children: [
                _MiniPositionPreviewBox(
                  characters: enabledChars,
                  isAiMode: isAiMode,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isAiMode
                            ? l10n.charPromptPositionAi
                            : (isFreeCoords
                                  ? 'V5 ${l10n.commonCustom}'
                                  : l10n.commonCustom),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        l10n.charPromptPositionedCount(enabledChars.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _CanvasEditDeckButton(
                  isCanvasEditing:
                      viewModel.workbench.isEditingCharacterPositions,
                  onTap: () => viewModel.workbench.setEditingCharacterPositions(
                    !viewModel.workbench.isEditingCharacterPositions,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 添加角色入口：合并官方三预设 (女/男/其他) 为单个下拉选项按钮，禁用时降级为上限芯片
  Widget _buildAddCharacterButtons(
    StudioViewModel viewModel,
    bool supported,
    bool isFull,
  ) {
    final enabled = supported && !isFull;
    if (!enabled) {
      return const _AddCharacterLimitChip();
    }
    return _AddCharacterMenuButton(
      onSelected: (gender) =>
          viewModel.workbench.addCharacterPrompt(gender: gender),
    );
  }

  /// 固定词缀二级操作工具栏 (统一 36px 无框浅底按钮：画风库 / 存为画风 / 启用开关)
  Widget _buildFixedAffixesToolbar({
    required StudioViewModel viewModel,
    required bool isAffixesEnabled,
    required NaiGenerationParams params,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    return KeyedSubtree(
      key: const ValueKey('affix_toolbar'),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StyleLibraryPickerButton(viewModel: viewModel),
                const SizedBox(width: AppSpacing.sm),
                AppToolChip(
                  icon: Icons.bookmark_add_outlined,
                  label: l10n.affixSaveStyleLabel,
                  tooltip: l10n.affixSaveStyleTooltip,
                  height: 36,
                  radius: AppRadius.md,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  unselectedBackgroundColor: colors.elevatedBackground,
                  borderColor: Colors.transparent,
                  onTap: () => _openSaveStyleDialog(viewModel),
                ),
              ],
            ),
            AppToolChip(
              icon: isAffixesEnabled
                  ? Icons.check_rounded
                  : Icons.close_rounded,
              label:
                  '${l10n.charPromptDeckTabAffixes}: ${isAffixesEnabled ? l10n.charPromptEnabled : l10n.charPromptDisabled}',
              stableLabels: <String>[
                '${l10n.charPromptDeckTabAffixes}: ${l10n.charPromptEnabled}',
                '${l10n.charPromptDeckTabAffixes}: ${l10n.charPromptDisabled}',
              ],
              isSelected: isAffixesEnabled,
              height: 36,
              radius: AppRadius.md,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              unselectedBackgroundColor: colors.elevatedBackground,
              borderColor: Colors.transparent,
              onTap: () => viewModel.updateParams(
                params.copyWith(applyFixedPrompts: !isAffixesEnabled),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openSaveStyleDialog(StudioViewModel viewModel) {
    final l10n = context.l10n;
    final params = viewModel.params;
    final prefix = (params.prefixPrompt ?? '').trim();
    final suffix = (params.suffixPrompt ?? '').trim();
    final negative = params.negativePrompt.trim();
    if (prefix.isEmpty && suffix.isEmpty && negative.isEmpty) {
      showAppToast(
        context,
        message: l10n.affixSaveStyleEmptyNotice,
        tone: AppToastTone.info,
        duration: AppToastDurations.brief,
      );
      return;
    }
    final now = DateTime.now();
    unawaited(
      PromptComboEditDialog.show(
        context,
        viewModel: viewModel,
        initialEntry: PromptComboEntry(
          id: '',
          title: '',
          category: PromptComboCategories.style,
          prefixPrompt: prefix,
          suffixPrompt: suffix,
          negativePrompt: negative,
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
  }

  /// 角色提示词内容视图
  Widget _buildCharacterPromptsContent(
    StudioViewModel viewModel,
    AppLocalizations l10n,
  ) {
    final colors = context.colors;
    final params = viewModel.params;
    final characters = params.characterPrompts;
    final limit = viewModel.workbench.characterPromptLimit;
    final supported = limit > 0;

    if (!supported) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        backgroundColor: colors.elevatedBackground,
        borderWidth: 0,
        child: Text(
          l10n.charPromptUnsupportedModel,
          style: TextStyle(
            fontSize: 12,
            color: colors.warning.withValues(alpha: 0.9),
          ),
        ),
      );
    }

    if (characters.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.mdLg,
          vertical: AppSpacing.lg,
        ),
        backgroundColor: colors.elevatedBackground,
        borderWidth: 0,
        child: AppEmptyState(
          icon: Icons.people_outline_rounded,
          title: l10n.charPromptEmptyTitle,
          description: l10n.charPromptEmptyDescription,
          isCompact: true,
          iconSize: 28,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < characters.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.smMd),
          CharacterCardItem(
            key: ValueKey(characters[i].id),
            character: characters[i],
            index: i,
            enabledTotal: characters.where((c) => c.enabled).length,
            viewModel: viewModel,
          ),
        ],
      ],
    );
  }

  /// 固定词缀内容视图
  Widget _buildFixedAffixesContent(StudioViewModel viewModel) {
    return FixedAffixesCardContent(
      viewModel: viewModel,
      prefixController: widget.prefixController,
      suffixController: widget.suffixController,
    );
  }
}

/// 迷你 2D 角色坐标点阵预览方块（36×36）
class _MiniPositionPreviewBox extends StatelessWidget {
  final List<NaiCharacterPrompt> characters;
  final bool isAiMode;

  const _MiniPositionPreviewBox({
    required this.characters,
    required this.isAiMode,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.smMd),
      ),
      child: Stack(
        children: [
          for (var i = 0; i < characters.length && i < 6; i++)
            () {
              final c = characters[i];
              final pos = (!isAiMode && c.useCustomPosition)
                  ? (x: c.positionX, y: c.positionY)
                  : NaiCharacterPositionLayout.positionForIndex(
                      i,
                      characters.length,
                    );
              final dotColor = i == 0
                  ? colors.primary
                  : (i == 1 ? colors.warning : colors.success);
              return Positioned(
                left: (pos.x.clamp(0.1, 0.9) * 36) - 3,
                top: (pos.y.clamp(0.1, 0.9) * 36) - 3,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// 画板位置编辑统一芯片按钮 (36px 等高 + 116px 固定最小宽，与上方「添加角色」垂直对齐)
class _CanvasEditDeckButton extends StatelessWidget {
  final bool isCanvasEditing;
  final VoidCallback onTap;

  const _CanvasEditDeckButton({
    required this.isCanvasEditing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 116),
      child: AppToolChip(
        icon: Icons.open_with_rounded,
        label: isCanvasEditing
            ? l10n.charPromptCanvasEditing
            : l10n.charPromptCanvasEdit,
        stableLabels: <String>[
          l10n.charPromptCanvasEdit,
          l10n.charPromptCanvasEditing,
        ],
        isSelected: isCanvasEditing,
        height: 36,
        radius: AppRadius.md,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        unselectedBackgroundColor: colors.cardBackground,
        borderColor: Colors.transparent,
        tooltip: isCanvasEditing
            ? l10n.charPromptExitCanvasEditTooltip
            : l10n.charPromptEnterCanvasEditTooltip,
        onTap: onTap,
      ),
    );
  }
}

/// 合并后的添加角色下拉选项按钮 (点击弹出 女 / 男 / 其他 预设菜单)
class _AddCharacterMenuButton extends StatefulWidget {
  final ValueChanged<NaiCharacterGender> onSelected;

  const _AddCharacterMenuButton({required this.onSelected});

  @override
  State<_AddCharacterMenuButton> createState() =>
      _AddCharacterMenuButtonState();
}

class _AddCharacterMenuButtonState extends State<_AddCharacterMenuButton> {
  bool _isOpen = false;

  static Color _genderColor(NaiCharacterGender gender) =>
      characterGenderColor(gender);

  static IconData _genderIcon(NaiCharacterGender gender) => switch (gender) {
    NaiCharacterGender.female => Icons.female_rounded,
    NaiCharacterGender.male => Icons.male_rounded,
    NaiCharacterGender.other => Icons.transgender_rounded,
  };

  static String _genderTooltip(
    AppLocalizations l10n,
    NaiCharacterGender gender,
  ) => switch (gender) {
    NaiCharacterGender.female => l10n.charPromptAddFemaleTooltip,
    NaiCharacterGender.male => l10n.charPromptAddMaleTooltip,
    NaiCharacterGender.other => l10n.charPromptAddOtherTooltip,
  };

  Future<void> _openMenu(BuildContext triggerContext) async {
    final l10n = context.l10n;
    final renderBox = triggerContext.findRenderObject() as RenderBox?;
    final triggerWidth = (renderBox != null && renderBox.hasSize)
        ? renderBox.size.width
        : 120.0;
    final menuMinWidth = math.max(triggerWidth, 120.0);
    final menuMaxWidth = math.max(triggerWidth, 180.0);

    setState(() => _isOpen = true);
    try {
      final selected = await showAnchoredPopover<NaiCharacterGender>(
        context: triggerContext,
        preferAbove: false,
        gap: 4,
        minWidth: menuMinWidth,
        maxWidth: menuMaxWidth,
        builder: (popoverContext) {
          final colors = popoverContext.colors;
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.xsSm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final gender in NaiCharacterGender.values)
                  AppTooltip(
                    triggerMode: TooltipTriggerMode.longPress,
                    message: _genderTooltip(l10n, gender),
                    waitDuration: AppMotionDurations.verySlow,
                    child: AppTactileSurface(
                      tier: AppTactileTier.row,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      focusBorderRadius: BorderRadius.circular(AppRadius.md),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.sm,
                      ),
                      semanticButton: true,
                      onTap: () => Navigator.of(popoverContext).pop(gender),
                      child: Row(
                        children: [
                          Icon(
                            _genderIcon(gender),
                            size: 15,
                            color: _genderColor(gender),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              _genderLabel(l10n, gender),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );
      if (selected != null) {
        widget.onSelected(selected);
      }
    } finally {
      if (mounted) {
        setState(() => _isOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final chevronDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.dropdownOpen,
    );

    return Builder(
      builder: (triggerContext) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 116),
        child: AppTactileSurface(
          tier: AppTactileTier.button,
          onTap: () => _openMenu(triggerContext),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          borderRadius: BorderRadius.circular(AppRadius.md),
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          backgroundColor: colors.primaryTint,
          hoverColor: colors.primary.withValues(alpha: AppOpacity.tintStrong),
          borderColor: context.flatFallbackBorderColor,
          boxShadow: context.shadowControl,
          semanticButton: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 15, color: colors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text(
                l10n.charPromptAddCharacter,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: _isOpen ? -1.0 : 1.0),
                duration: chevronDuration,
                curve: AppMotionCurves.smoothOut,
                builder: (context, scaleY, child) {
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(1.0, scaleY, 1.0),
                    child: child,
                  );
                },
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 不支持或已达上限时的禁用芯片 (与添加角色按钮同 36px 等高同 116px 宽)
class _AddCharacterLimitChip extends StatelessWidget {
  const _AddCharacterLimitChip();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      height: 36,
      constraints: const BoxConstraints(minWidth: 116),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.mutedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowControl,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.person_add_alt_rounded, size: 14, color: colors.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Text(
            l10n.charPromptLimitReached,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// 词库画风快速选择下拉按钮 (点击弹出「风格」条目浮层，一键填入前后缀与负面词)
class _StyleLibraryPickerButton extends StatelessWidget {
  final StudioViewModel viewModel;

  const _StyleLibraryPickerButton({required this.viewModel});

  Future<void> _openPopover(BuildContext triggerContext) async {
    final l10n = triggerContext.l10n;
    final styleEntries = viewModel.library.entries
        .where((e) => e.isStyle)
        .toList(growable: false);

    final selected = await showAnchoredPopover<PromptComboEntry>(
      context: triggerContext,
      preferAbove: false,
      gap: 4,
      minWidth: 220,
      maxWidth: 320,
      maxHeight: 340,
      builder: (popoverContext) {
        if (styleEntries.isEmpty) {
          return AppEmptyState(
            isCompact: true,
            icon: Icons.palette_outlined,
            title: l10n.affixStylePresetsEmpty,
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xsSm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in styleEntries)
                _StylePresetPopoverItem(
                  entry: entry,
                  onTap: () => Navigator.of(popoverContext).pop(entry),
                ),
            ],
          ),
        );
      },
    );

    if (selected != null && triggerContext.mounted) {
      viewModel.library.applyCombo(selected, asStyle: true, replace: true);
      showAppToast(
        triggerContext,
        message: l10n.affixAppliedStyleNotice(selected.title),
        tone: AppToastTone.success,
        duration: AppToastDurations.brief,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: viewModel.promptLibraryNotifier,
      builder: (context, _) {
        final styleCount = viewModel.library.entries
            .where((e) => e.isStyle)
            .length;
        final label = styleCount > 0
            ? '${l10n.affixStylePresetsLabel} ($styleCount)'
            : l10n.affixStylePresetsLabel;
        return Builder(
          builder: (triggerContext) => AppToolChip(
            icon: Icons.palette_outlined,
            label: label,
            tooltip: l10n.affixStylePresetsTooltip,
            height: 36,
            radius: AppRadius.md,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            unselectedBackgroundColor: colors.elevatedBackground,
            borderColor: Colors.transparent,
            onTap: () => _openPopover(triggerContext),
          ),
        );
      },
    );
  }
}

class _StylePresetPopoverItem extends StatelessWidget {
  final PromptComboEntry entry;
  final VoidCallback onTap;

  const _StylePresetPopoverItem({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rawPath = entry.previewImagePath?.trim();
    final hasThumb =
        rawPath != null &&
        rawPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(rawPath);
    final summary = entry.displayPromptSummary.replaceAll('\n', ' · ');

    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 7,
      ),
      semanticButton: true,
      child: Row(
        children: [
          if (hasThumb) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: SizedBox(
                width: 28,
                height: 28,
                child: Image(
                  image: localFileImageProvider(
                    rawPath,
                    cacheWidth: 64,
                    cacheHeight: 64,
                    policy: ResizeImagePolicy.fit,
                  ),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.palette_outlined,
                    size: 16,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ] else ...[
            Icon(Icons.palette_outlined, size: 15, color: colors.primary),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (summary.isNotEmpty)
                  Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

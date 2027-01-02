import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/mobile_dock_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas/canvas_quick_docks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/mobile_composer_dock_switcher.dart';

/// 移动端 Stage A 底部融合悬浮主胶囊 (L1 Glass Dock + L2 Circle Icons + L1 Pill CTA)：
/// 左侧三合一创作入口 (短按进上次退出页 / 长按呼出 [提示词 | 参数 | 参考] 拖选或点选) + 分隔线 +
/// 导入图片 + 单图快捷动作 [修复 | 保存 | 更多] (有图时展开) + 右侧主生成胶囊。
class MobileStudioFloatingDock extends StatefulWidget {
  final StudioViewModel viewModel;
  final NaiGeneratedImage? selectedImage;
  final StudioSidebarTab activeComposerTab;
  final ValueChanged<StudioSidebarTab?>? onOpenComposer;
  final VoidCallback? onInpaintPressed;

  const MobileStudioFloatingDock({
    super.key,
    required this.viewModel,
    required this.selectedImage,
    this.activeComposerTab = StudioSidebarTab.prompts,
    this.onOpenComposer,
    this.onInpaintPressed,
  });

  @override
  State<MobileStudioFloatingDock> createState() =>
      _MobileStudioFloatingDockState();
}

class _MobileStudioFloatingDockState extends State<MobileStudioFloatingDock> {
  late Listenable _listenable;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.workbench,
    ]);
  }

  @override
  void didUpdateWidget(covariant MobileStudioFloatingDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = Listenable.merge([
        widget.viewModel,
        widget.viewModel.workbench,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final selectedImage = widget.selectedImage;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final colors = context.colors;
        final isComfy = viewModel.isComfyUiMode;
        final hasActiveRef =
            !isComfy && viewModel.workbench.hasActiveReferenceGuide;
        final dockConfig = viewModel.config.mobileDockConfig.normalized();
        final configuredItems = <MobileDockItem>[
          for (final item in dockConfig.items)
            if (!(isComfy && item == MobileDockItem.reference)) item,
        ];
        final effectiveComposerTab =
            (isComfy && widget.activeComposerTab == StudioSidebarTab.reference)
            ? StudioSidebarTab.prompts
            : widget.activeComposerTab;
        final dividerSlotIndex = _computeMobileDockDividerSlotIndex(
          configuredItems,
        );
        final dividerIndex = _computeMobileDockDividerIndex(
          configuredItems,
          selectedImage,
        );
        final showDivider = dividerIndex != null;
        final hasAnyVisibleLeftItem = configuredItems.any(
          (item) => _isMobileDockItemVisible(item, selectedImage),
        );

        return AppFloatingDock(
          key: const Key('mobile_studio_floating_dock'),
          surface: AppFloatingDockSurface.glassDock,
          radius: AppRadius.pill,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xsSm,
            AppSpacing.smMd / 2,
            AppSpacing.smMd / 2,
            AppSpacing.smMd / 2,
          ),
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < configuredItems.length; i++) ...[
                  if (dividerSlotIndex == i)
                    AppMorphVisibility(
                      visible: showDivider,
                      hiddenScale: 1.0,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                        ),
                        child: Container(
                          width: 1,
                          height: 18,
                          color: colors.borderSubtle,
                        ),
                      ),
                    ),
                  _MobileDockSlotWidget(
                    item: configuredItems[i],
                    leadingGap: (i == 0 || dividerSlotIndex == i) ? 0 : 1,
                    viewModel: viewModel,
                    selectedImage: selectedImage,
                    isComfy: isComfy,
                    hasActiveRef: hasActiveRef,
                    effectiveComposerTab: effectiveComposerTab,
                    onOpenComposer: widget.onOpenComposer,
                    onInpaintPressed: widget.onInpaintPressed,
                  ),
                ],
                AppMorphVisibility(
                  visible: hasAnyVisibleLeftItem,
                  hiddenScale: 1.0,
                  child: const SizedBox(width: AppSpacing.smMd / 2),
                ),
                AppCardResize(
                  duration: AppMotionDurations.quick,
                  alignment: Alignment.center,
                  child: CanvasQuickGenerateButton(
                    viewModel: viewModel,
                    compact: true,
                    pillEmbedded: true,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

bool _isMobileDockItemVisible(
  MobileDockItem item,
  NaiGeneratedImage? selectedImage,
) => switch (item) {
  MobileDockItem.inpaint || MobileDockItem.more => selectedImage != null,
  MobileDockItem.save => selectedImage != null && selectedImage.isUnsaved,
  _ => true,
};

int? _computeMobileDockDividerSlotIndex(List<MobileDockItem> configuredItems) {
  if (configuredItems.length < 2) return null;
  var firstAction = -1;
  for (var i = 0; i < configuredItems.length; i++) {
    if (!configuredItems[i].isComposerEntry) {
      firstAction = i;
      break;
    }
  }
  if (firstAction <= 0) return null;
  final isPureGrouped = configuredItems
      .skip(firstAction)
      .every((e) => !e.isComposerEntry);
  return isPureGrouped ? firstAction : null;
}

int? _computeMobileDockDividerIndex(
  List<MobileDockItem> configuredItems,
  NaiGeneratedImage? selectedImage,
) {
  final firstAction = _computeMobileDockDividerSlotIndex(configuredItems);
  if (firstAction == null) return null;
  final hasLeftVisible = configuredItems
      .take(firstAction)
      .any((item) => _isMobileDockItemVisible(item, selectedImage));
  final hasRightVisible = configuredItems
      .skip(firstAction)
      .any((item) => _isMobileDockItemVisible(item, selectedImage));
  return (hasLeftVisible && hasRightVisible) ? firstAction : null;
}

class _MobileDockSlotWidget extends StatelessWidget {
  const _MobileDockSlotWidget({
    required this.item,
    required this.leadingGap,
    required this.viewModel,
    required this.selectedImage,
    required this.isComfy,
    required this.hasActiveRef,
    required this.effectiveComposerTab,
    required this.onOpenComposer,
    required this.onInpaintPressed,
  });

  final MobileDockItem item;
  final double leadingGap;
  final StudioViewModel viewModel;
  final NaiGeneratedImage? selectedImage;
  final bool isComfy;
  final bool hasActiveRef;
  final StudioSidebarTab effectiveComposerTab;
  final ValueChanged<StudioSidebarTab?>? onOpenComposer;
  final VoidCallback? onInpaintPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final img = selectedImage;
    switch (item) {
      case MobileDockItem.composer:
        return Padding(
          padding: EdgeInsets.only(left: leadingGap),
          child: MobileComposerDockSwitcher(
            activeTab: effectiveComposerTab,
            options: _buildComposerOptions(context),
            showBadge: hasActiveRef,
            onSelect: onOpenComposer,
          ),
        );
      case MobileDockItem.prompts:
        return Padding(
          padding: EdgeInsets.only(left: leadingGap),
          child: AppIconButton(
            key: const Key('mobile_open_composer_button'),
            icon: Icons.edit_note_rounded,
            size: 36,
            iconSize: 19.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.tabPrompts,
            onPressed: onOpenComposer != null
                ? () => onOpenComposer!(StudioSidebarTab.prompts)
                : null,
          ),
        );
      case MobileDockItem.parameters:
        return Padding(
          padding: EdgeInsets.only(left: leadingGap),
          child: AppIconButton(
            key: const Key('mobile_dock_parameters_button'),
            icon: Icons.tune_rounded,
            size: 36,
            iconSize: 18.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.sidebarTabParameters,
            onPressed: onOpenComposer != null
                ? () => onOpenComposer!(StudioSidebarTab.parameters)
                : null,
          ),
        );
      case MobileDockItem.reference:
        return Padding(
          padding: EdgeInsets.only(left: leadingGap),
          child: _MobileDockReferenceButton(
            hasActiveRef: hasActiveRef,
            onPressed: onOpenComposer != null
                ? () => onOpenComposer!(StudioSidebarTab.reference)
                : null,
          ),
        );
      case MobileDockItem.importImage:
        return Padding(
          padding: EdgeInsets.only(left: leadingGap),
          child: AppIconButton(
            key: const Key('mobile_canvas_import_button'),
            icon: Icons.add_photo_alternate_outlined,
            size: 36,
            iconSize: 18.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.importImageDialogTitle,
            onPressed: () => pickAndImportImage(
              context,
              viewModel,
              onSwitchToStudioPanel: () {
                final tab = viewModel.layout.activeSidebarTab;
                if (tab == StudioSidebarTab.inpaint) {
                  onInpaintPressed?.call();
                } else if (tab == StudioSidebarTab.prompts ||
                    tab == StudioSidebarTab.parameters ||
                    tab == StudioSidebarTab.reference) {
                  onOpenComposer?.call(tab);
                }
              },
            ),
          ),
        );
      case MobileDockItem.inpaint:
        return AppMorphVisibility(
          visible: img != null,
          leadingGap: leadingGap,
          child: AppIconButton(
            key: const Key('mobile_canvas_inpaint_button'),
            icon: Icons.auto_fix_high_outlined,
            size: 36,
            iconSize: 18.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.sidebarTabInpaint,
            onPressed: img != null
                ? () {
                    viewModel.inpaint.sendImage(img);
                    onInpaintPressed?.call();
                  }
                : null,
          ),
        );
      case MobileDockItem.save:
        return AppMorphVisibility(
          visible: img != null && img.isUnsaved,
          leadingGap: leadingGap,
          child: ValueListenableBuilder<Set<String>>(
            valueListenable: viewModel.canvas.savingImageIdsNotifier,
            builder: (context, saving, _) => AppAsyncIconButton(
              isLoading: saving.contains(img?.id),
              key: const Key('mobile_canvas_save_button'),
              icon: Icons.download_rounded,
              size: 36,
              iconSize: 18.5,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              iconColor: colors.primary,
              backgroundColor: colors.primaryTint,
              tooltip: l10n.save,
              onPressed: img != null
                  ? () {
                      if (viewModel.canvas.selectedImage?.id != img.id) {
                        viewModel.canvas.selectImage(img);
                      }
                      unawaited(
                        saveOrExportSelectedCanvasImage(context, viewModel),
                      );
                    }
                  : null,
            ),
          ),
        );
      case MobileDockItem.more:
        return AppMorphVisibility(
          visible: img != null,
          leadingGap: leadingGap,
          child: AppIconButton(
            key: const Key('mobile_canvas_more_button'),
            icon: Icons.more_horiz_rounded,
            size: 36,
            iconSize: 18.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onPressed: img != null
                ? () => showMobileImageActionSheet(
                    context,
                    viewModel: viewModel,
                    image: img,
                  )
                : null,
          ),
        );
    }
  }

  List<MobileComposerDockOption> _buildComposerOptions(BuildContext context) {
    final l10n = context.l10n;
    return <MobileComposerDockOption>[
      MobileComposerDockOption(
        tab: StudioSidebarTab.prompts,
        buttonKey: const Key('mobile_dock_prompts_button'),
        icon: Icons.edit_note_rounded,
        activeIcon: Icons.edit_note_rounded,
        label: l10n.tabPrompts,
      ),
      MobileComposerDockOption(
        tab: StudioSidebarTab.parameters,
        buttonKey: const Key('mobile_dock_parameters_button'),
        icon: Icons.tune_rounded,
        activeIcon: Icons.tune_rounded,
        label: l10n.sidebarTabParameters,
      ),
      if (!isComfy)
        MobileComposerDockOption(
          tab: StudioSidebarTab.reference,
          buttonKey: const Key('mobile_dock_reference_button'),
          icon: Icons.style_outlined,
          activeIcon: Icons.style_rounded,
          label: l10n.sidebarTabReference,
          showBadge: hasActiveRef,
        ),
    ];
  }
}

class _MobileDockReferenceButton extends StatelessWidget {
  const _MobileDockReferenceButton({
    required this.hasActiveRef,
    required this.onPressed,
  });

  final bool hasActiveRef;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AppIconButton(
          key: const Key('mobile_dock_reference_button'),
          icon: hasActiveRef ? Icons.style_rounded : Icons.style_outlined,
          size: 36,
          iconSize: 18.5,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.ghost,
          iconColor: hasActiveRef ? colors.primary : null,
          tooltip: context.l10n.sidebarTabReference,
          onPressed: onPressed,
        ),
        if (hasActiveRef)
          Positioned(
            top: 5,
            right: 5,
            child: IgnorePointer(
              child: Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: context.isDarkMode
                        ? colors.elevatedBackground
                        : colors.cardBackground,
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

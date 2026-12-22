import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/mobile_dock_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/compact_prompt_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/mobile_composer_dock_switcher.dart';
import 'package:novelai_harness/ui/features/studio/widgets/notification_center_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 紧凑短模型名 (用于移动端顶部状态胶囊与底栏摘要)
String shortNaiModelLabel(NaiModel model) => switch (model) {
  NaiModel.v5Full => 'V5',
  NaiModel.v5Curated => 'V5·C',
  NaiModel.v45Full => 'V4.5',
  NaiModel.v45Curated => 'V4.5·C',
  NaiModel.v4Full => 'V4',
  NaiModel.v4Curated => 'V4·C',
  NaiModel.v3 => 'V3',
  NaiModel.v3Furry => 'V3·F',
};

/// 画板浮层通用白底徽章装饰 (兼容外部调用；桌面悬浮件优先使用毛玻璃药丸)
BoxDecoration canvasBadgeDecoration([BuildContext? context]) {
  final bg = context != null
      ? context.colors.cardBackground
      : AppColorsExtension.light.cardBackground;
  final border = context != null
      ? context.colors.borderDefault
      : AppColorsExtension.light.borderDefault;
  final shadows = context != null
      ? context.shadowSubtle
      : AppShadows.subtle(Colors.black, brightness: Brightness.light);

  return BoxDecoration(
    color: bg,
    borderRadius: BorderRadius.circular(AppRadius.pill),
    border: Border.all(color: border),
    boxShadow: shadows,
  );
}

/// 左下角悬浮参数徽章：尺寸 + 种子 (种子点击复制) + 批注按钮 (L1 轻质毛玻璃胶囊)
class CanvasParamBadges extends StatelessWidget {
  final NaiGeneratedImage image;
  final StudioViewModel? viewModel;

  const CanvasParamBadges({super.key, required this.image, this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppCardResize(
      duration: AppMotionDurations.fast,
      curve: AppMotionCurves.smoothOut,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 尺寸胶囊
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
            child: SizedBox(
              height: 36,
              child: Center(
                child: Text(
                  '${image.params.width}  ×  ${image.params.height}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // 种子胶囊 (点击可直接复制，非导入参考图时展示)
          if (!image.isImportedReference) ...[
            _SeedCopyBadge(seed: image.seed, compact: false),
            const SizedBox(width: 8),
          ],

          // 批注快捷胶囊
          if (viewModel != null)
            Tooltip(
              message: l10n.canvasEnterAnnotationTooltip,
              child: AppTactilePressable(
                tier: AppTactileTier.button,
                hapticTier: AppHapticTier.light,
                onTap: () => viewModel!.board.setAnnotatingImage(
                  true,
                  targetImageId: image.id,
                ),
                child: AppFloatingDock(
                  surface: AppFloatingDockSurface.glassPill,
                  radius: AppRadius.pill,
                  padding: EdgeInsets.zero,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          size: 16.5,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 5),
                        AppTextSwap(
                          text: image.annotations.isEmpty
                              ? l10n.canvasAnnotate
                              : l10n.canvasAnnotateWithCount(
                                  image.annotations.length,
                                ),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 可复用种子复制徽章：点击复制后图标平滑切换为绿色勾 (`09` + `10`)
class _SeedCopyBadge extends StatefulWidget {
  final int seed;
  final bool compact;

  const _SeedCopyBadge({required this.seed, required this.compact});

  @override
  State<_SeedCopyBadge> createState() => _SeedCopyBadgeState();
}

class _SeedCopyBadgeState extends State<_SeedCopyBadge> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _handleCopy() {
    copyTextWithSnackBar(
      context,
      '${widget.seed}',
      context.l10n.canvasCopiedSeed,
    );
    _resetTimer?.cancel();
    if (!_copied) {
      setState(() => _copied = true);
    }
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final iconSize = widget.compact ? 12.0 : 15.5;

    final innerRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconSwap(
          swapKey: _copied,
          child: _copied
              ? AppSuccessCheck(
                  key: const ValueKey<String>('seed-copied'),
                  size: iconSize,
                  color: colors.success,
                )
              : Icon(
                  Icons.eco_rounded,
                  key: const ValueKey<String>('seed-icon'),
                  size: iconSize,
                  color: colors.primary,
                ),
        ),
        SizedBox(width: widget.compact ? 4 : 6),
        Text(
          '${widget.seed}',
          style: TextStyle(
            fontSize: widget.compact ? 11 : 12.5,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
            color: widget.compact ? colors.textSecondary : colors.textPrimary,
          ),
        ),
      ],
    );

    if (widget.compact) {
      return Tooltip(
        message: l10n.canvasCopySeedTooltip,
        child: AppTactilePressable(
          tier: AppTactileTier.button,
          hapticTier: AppHapticTier.light,
          onTap: _handleCopy,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: innerRow,
          ),
        ),
      );
    }

    return Tooltip(
      message: l10n.canvasCopySeedTooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.button,
        hapticTier: AppHapticTier.light,
        onTap: _handleCopy,
        child: AppFloatingDock(
          surface: AppFloatingDockSurface.glassPill,
          radius: AppRadius.pill,
          padding: EdgeInsets.zero,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: innerRow,
          ),
        ),
      ),
    );
  }
}

/// 右下角手动保存按钮 (自动保存关闭且当前图为未保存缓存图时展示，L1 毛玻璃胶囊)
class CanvasSaveButton extends StatelessWidget {
  final StudioViewModel viewModel;

  const CanvasSaveButton({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Tooltip(
      message: l10n.canvasSaveButtonTooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.button,
        hapticTier: AppHapticTier.light,
        onTap: () => saveOrExportSelectedCanvasImage(context, viewModel),
        child: AppFloatingDock(
          surface: AppFloatingDockSurface.glassPill,
          radius: AppRadius.pill,
          padding: EdgeInsets.zero,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.save_rounded, size: 16.5, color: colors.primary),
                const SizedBox(width: 6),
                Text(
                  l10n.canvasSaveImage,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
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

/// 顶部浮动提示：有新图片生成且用户正在浏览历史时显示，点击回到最新
class UnseenLatestBanner extends StatelessWidget {
  final VoidCallback onViewLatest;
  final VoidCallback onDismiss;

  const UnseenLatestBanner({
    super.key,
    required this.onViewLatest,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      tier: AppTactileTier.button,
      hapticTier: AppHapticTier.light,
      onTap: onViewLatest,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: colors.primary.withValues(alpha: 0.5),
            width: 1.2,
          ),
          boxShadow: context.isDarkMode
              ? context.shadowElevated
              : [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: colors.primaryTint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.arrow_upward_rounded,
                size: 13,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              context.l10n.canvasUnseenLatestBanner,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            AppTactilePressable(
              tier: AppTactileTier.micro,
              pressScale: 0.80,
              hapticTier: AppHapticTier.light,
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(2.0),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右上角浮动 History 展开按键 (仅在侧边栏收回状态时显示，L2 正圆形单图标原子动作)
class HistoryToggleButton extends StatelessWidget {
  final VoidCallback onTap;

  const HistoryToggleButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      key: const Key('canvas_open_history_button'),
      icon: Icons.history_rounded,
      size: 36,
      iconSize: 19,
      radius: AppRadius.pill,
      variant: AppIconButtonVariant.glass,
      tooltip: context.l10n.canvasOpenHistoryTooltip,
      onPressed: () {
        Tooltip.dismissAllToolTips();
        onTap();
      },
    );
  }
}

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
    final onOpenComposer = widget.onOpenComposer;
    final onInpaintPressed = widget.onInpaintPressed;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final colors = context.colors;
        final l10n = context.l10n;
        final isComfy = viewModel.isComfyUiMode;
        final hasActiveRef =
            !isComfy && viewModel.workbench.hasActiveReferenceGuide;
        final img = selectedImage;
        final dockConfig = viewModel.config.mobileDockConfig.normalized();
        final configuredItems = <MobileDockItem>[
          for (final item in dockConfig.items)
            if (!(isComfy && item == MobileDockItem.reference)) item,
        ];
        final composerOptions = <MobileComposerDockOption>[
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
        final effectiveComposerTab =
            (isComfy && widget.activeComposerTab == StudioSidebarTab.reference)
            ? StudioSidebarTab.prompts
            : widget.activeComposerTab;

        bool isItemCurrentlyVisible(MobileDockItem item) => switch (item) {
          MobileDockItem.inpaint || MobileDockItem.more => img != null,
          MobileDockItem.save => img != null && img.isUnsaved,
          _ => true,
        };

        // 仅当创作入口与画板动作自然分界、且两侧均有当前可见图标时展示轻分隔线
        int? dividerIndex;
        if (configuredItems.length >= 2) {
          var firstAction = -1;
          for (var i = 0; i < configuredItems.length; i++) {
            if (!configuredItems[i].isComposerEntry) {
              firstAction = i;
              break;
            }
          }
          if (firstAction > 0) {
            final isPureGrouped = configuredItems
                .skip(firstAction)
                .every((e) => !e.isComposerEntry);
            final hasLeftVisible = configuredItems
                .take(firstAction)
                .any(isItemCurrentlyVisible);
            final hasRightVisible = configuredItems
                .skip(firstAction)
                .any(isItemCurrentlyVisible);
            if (isPureGrouped && hasLeftVisible && hasRightVisible) {
              dividerIndex = firstAction;
            }
          }
        }
        final hasAnyVisibleLeftItem = configuredItems.any(
          isItemCurrentlyVisible,
        );

        Widget buildDockItem(
          MobileDockItem item, {
          required double leadingGap,
        }) {
          switch (item) {
            case MobileDockItem.composer:
              return Padding(
                padding: EdgeInsets.only(left: leadingGap),
                child: MobileComposerDockSwitcher(
                  activeTab: effectiveComposerTab,
                  options: composerOptions,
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
                      ? () => onOpenComposer(StudioSidebarTab.prompts)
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
                      ? () => onOpenComposer(StudioSidebarTab.parameters)
                      : null,
                ),
              );
            case MobileDockItem.reference:
              return Padding(
                padding: EdgeInsets.only(left: leadingGap),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppIconButton(
                      key: const Key('mobile_dock_reference_button'),
                      icon: hasActiveRef
                          ? Icons.style_rounded
                          : Icons.style_outlined,
                      size: 36,
                      iconSize: 18.5,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.ghost,
                      iconColor: hasActiveRef ? colors.primary : null,
                      tooltip: l10n.sidebarTabReference,
                      onPressed: onOpenComposer != null
                          ? () => onOpenComposer(StudioSidebarTab.reference)
                          : null,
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
                                color: colors.cardBackground,
                                width: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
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
                child: AppIconButton(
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
                          saveOrExportSelectedCanvasImage(context, viewModel);
                        }
                      : null,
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

        return AppFloatingDock(
          key: const Key('mobile_studio_floating_dock'),
          surface: AppFloatingDockSurface.glassDock,
          radius: AppRadius.pill,
          padding: const EdgeInsets.fromLTRB(6, 5, 5, 5),
          child: SizedBox(
            height: 40,
            child: AppCardResize(
              duration: AppMotionDurations.fast,
              curve: AppMotionCurves.smoothOut,
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < configuredItems.length; i++) ...[
                    if (dividerIndex == i)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Container(
                          width: 1,
                          height: 18,
                          color: colors.borderDefault,
                        ),
                      ),
                    buildDockItem(
                      configuredItems[i],
                      leadingGap: (i == 0 || dividerIndex == i) ? 0 : 1,
                    ),
                  ],
                  if (hasAnyVisibleLeftItem) const SizedBox(width: 5),

                  // 右侧 L1 药丸主 CTA (生成 / 生成中可终止)
                  CanvasQuickGenerateButton(
                    viewModel: viewModel,
                    compact: true,
                    pillEmbedded: true,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 画板空状态占位 (无历史图且未在生成时展示)
class CanvasEmptyState extends StatelessWidget {
  final StudioViewModel? viewModel;

  const CanvasEmptyState({super.key, this.viewModel});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.palette_outlined,
      title: l10n.canvasEmptyTitle,
      description: l10n.canvasEmptyDescription,
      iconSize: 54,
      actionLabel: viewModel != null ? l10n.canvasActionReadMetadata : null,
      actionIcon: viewModel != null ? Icons.image_search_outlined : null,
      onActionPressed: viewModel != null
          ? () => pickAndInspectImageMetadata(context, viewModel!)
          : null,
    );
  }
}

/// 画板快捷生成 / 终止按钮 (窄屏融合底栏 CTA 与宽屏收起左卡片时复用，统一 L1 药丸主 CTA)
class CanvasQuickGenerateButton extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final bool iconOnly;
  final bool pillEmbedded;

  const CanvasQuickGenerateButton({
    super.key,
    required this.viewModel,
    this.compact = false,
    this.iconOnly = false,
    this.pillEmbedded = false,
  });

  @override
  State<CanvasQuickGenerateButton> createState() =>
      _CanvasQuickGenerateButtonState();
}

class _CanvasQuickGenerateButtonState extends State<CanvasQuickGenerateButton> {
  late Listenable _listenable;

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.liveProgressController,
  ]);

  @override
  void initState() {
    super.initState();
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant CanvasQuickGenerateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = _buildListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final compact = widget.compact;
    final iconOnly = widget.iconOnly;
    final pillEmbedded = widget.pillEmbedded;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final isGenerating = viewModel.isGenerating;
        final estimatedCost = viewModel.estimatedGenerationCost;
        final bgColor = resolveGenerateActionColor(
          context,
          isGenerating: isGenerating,
          estimatedCost: estimatedCost,
        );
        final fullTooltip = resolveGenerateActionLabel(
          context,
          isGenerating: isGenerating,
          currentStep: viewModel.liveCurrentStep,
          totalSteps: viewModel.liveTotalSteps,
          estimatedCost: estimatedCost,
          compact: false,
        );
        final label = resolveGenerateActionLabel(
          context,
          isGenerating: isGenerating,
          currentStep: viewModel.liveCurrentStep,
          totalSteps: viewModel.liveTotalSteps,
          estimatedCost: estimatedCost,
          compact: compact,
        );
        // 桌面端外高 38px，与左侧参数胶囊 / 保存按钮 (36px 内高 + 1px*2 描边) 像素级等高齐平
        final height = pillEmbedded ? 40.0 : (compact ? 40.0 : 38.0);
        const radius = AppRadius.pill;
        final fgColor = (!isGenerating && estimatedCost == 0)
            ? context.colors.onPrimary
            : Colors.white;

        return Tooltip(
          message: fullTooltip,
          child: Semantics(
            container: true,
            button: true,
            label: fullTooltip,
            child: AppTactilePressable(
              key: const Key('canvas_quick_generate_button'),
              tier: iconOnly ? AppTactileTier.micro : AppTactileTier.button,
              hapticTier: AppHapticTier.medium,
              onTap: isGenerating
                  ? () => viewModel.abortGeneration()
                  : () => viewModel.generateImage(),
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: iconOnly ? height : null,
                height: height,
                padding: iconOnly
                    ? EdgeInsets.zero
                    : EdgeInsets.symmetric(
                        horizontal: pillEmbedded ? 14 : (compact ? 13 : 15),
                      ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: fgColor.withValues(alpha: 0.14)),
                  boxShadow: pillEmbedded ? null : context.shadowSubtle,
                ),
                child: iconOnly
                    ? AppIconSwap(
                        swapKey: isGenerating,
                        enableBlur: false,
                        child: Icon(
                          isGenerating
                              ? Icons.stop_circle_outlined
                              : Icons.auto_awesome,
                          key: ValueKey<bool>(isGenerating),
                          size: 18,
                          color: fgColor,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconSwap(
                            swapKey: isGenerating,
                            enableBlur: false,
                            child: Icon(
                              isGenerating
                                  ? Icons.stop_circle_outlined
                                  : Icons.auto_awesome,
                              key: ValueKey<bool>(isGenerating),
                              size: 15.5,
                              color: fgColor,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: compact ? 12.5 : 13,
                              fontWeight: FontWeight.w600,
                              color: fgColor,
                              fontFeatures: isGenerating
                                  ? const [FontFeature.tabularFigures()]
                                  : null,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 宽屏收起左侧栏与左卡片时，画板左上角的轻量快捷悬浮条 (L1 毛玻璃药丸胶囊)：
/// 展开左侧栏 + 弹出精简提示词浮窗 + 不拉出左卡片直达「词库」「设置」。
class CanvasCollapsedQuickDock extends StatefulWidget {
  final StudioViewModel viewModel;

  const CanvasCollapsedQuickDock({super.key, required this.viewModel});

  @override
  State<CanvasCollapsedQuickDock> createState() =>
      _CanvasCollapsedQuickDockState();
}

class _CanvasCollapsedQuickDockState extends State<CanvasCollapsedQuickDock> {
  bool _isPromptPopoverOpen = false;

  Future<void> _openCompactPromptPopover(BuildContext anchorContext) async {
    if (_isPromptPopoverOpen) return;
    setState(() => _isPromptPopoverOpen = true);
    try {
      await CompactPromptPopover.show(
        anchorContext,
        viewModel: widget.viewModel,
      );
    } finally {
      if (mounted) {
        setState(() => _isPromptPopoverOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final viewModel = widget.viewModel;

    return AppFloatingDock(
      key: const Key('canvas_collapsed_quick_dock'),
      surface: AppFloatingDockSurface.glassPill,
      radius: AppRadius.pill,
      // 30px 内部控件 + 3px*2 垂直内边距 + 1px*2 边框 = 38px，与右上角 36px+2px 历史键像素级等高；
      // 水平放宽至 6px 为药丸半圆两端预留舒适呼吸留白
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            key: const Key('canvas_expand_sidebar_button'),
            icon: Icons.keyboard_double_arrow_right_rounded,
            size: 30,
            iconSize: 17,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.sidebarExpandTooltip,
            onPressed: () {
              Tooltip.dismissAllToolTips();
              viewModel.layout.toggleLeftSidebarCollapsed();
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Container(width: 1, height: 18, color: colors.borderSubtle),
          ),
          AppToolChip(
            key: const Key('canvas_collapsed_library_button'),
            icon: Icons.collections_bookmark_outlined,
            label: l10n.tabLibrary,
            tooltip: l10n.tabLibrary,
            variant: AppToolChipVariant.tinted,
            fontSize: 12,
            iconSize: 14,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            radius: AppRadius.pill,
            onTap: () => viewModel.layout.setActiveSidebarTab(
              StudioSidebarTab.library,
              expandSidebar: false,
            ),
          ),
          const SizedBox(width: 4),
          Builder(
            builder: (buttonContext) => AppIconButton(
              key: const Key('canvas_collapsed_prompts_button'),
              icon: Icons.edit_note_outlined,
              size: 30,
              iconSize: 17,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              backgroundColor: _isPromptPopoverOpen ? colors.primaryTint : null,
              iconColor: _isPromptPopoverOpen ? colors.primary : null,
              tooltip: l10n.canvasQuickPromptTooltip,
              onPressed: () => _openCompactPromptPopover(buttonContext),
            ),
          ),
          const SizedBox(width: 4),
          NotificationBellButton(
            key: const Key('canvas_collapsed_notifications_button'),
            viewModel: viewModel,
            size: 30,
            iconSize: 16,
          ),
          const SizedBox(width: 4),
          AppIconButton(
            key: const Key('canvas_collapsed_settings_button'),
            icon: Icons.settings_outlined,
            size: 30,
            iconSize: 16,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.settings,
            onPressed: () => SettingsDialog.show(context, viewModel),
          ),
        ],
      ),
    );
  }
}

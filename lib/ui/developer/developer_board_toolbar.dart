import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';

/// 开发者画板顶部居中浮动工具坞（零业务耦合，纯参数与回调驱动）。
class DeveloperBoardTopToolbar extends StatelessWidget {
  final bool compact;
  final bool isPanMode;
  final DevStoryCategory? activeCategory;
  final List<DevStoryEntry> allStories;
  final TransformationController transformController;
  final ValueChanged<bool> onPanModeChanged;
  final ValueChanged<DevStoryCategory?> onCategorySelected;
  final ValueChanged<DevStoryEntry> onFocusStory;
  final ValueChanged<double> onZoomByFactor;
  final VoidCallback onResetZoomToOne;
  final VoidCallback onFitAll;
  final VoidCallback onResetLayout;

  const DeveloperBoardTopToolbar({
    super.key,
    required this.compact,
    required this.isPanMode,
    required this.activeCategory,
    required this.allStories,
    required this.transformController,
    required this.onPanModeChanged,
    required this.onCategorySelected,
    required this.onFocusStory,
    required this.onZoomByFactor,
    required this.onResetZoomToOne,
    required this.onFitAll,
    required this.onResetLayout,
  });

  void _cycleShadowScaleOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.shadowScaleOverride;
    final current = notifier.value;
    notifier.value = switch (current) {
      null => 0.0,
      <= 0.0 => 1.0,
      < 1.5 => 1.75,
      _ => null,
    };
  }

  void _toggleSurfaceBordersOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier =
        AppDeveloperDebugController.instance.surfaceBordersOverride;
    final effective = notifier.value ?? context.showSurfaceBorders;
    notifier.value = !effective;
  }

  void _toggleGlassEffectOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.glassEffectOverride;
    final effective = notifier.value ?? context.isGlassEffectEnabled;
    notifier.value = !effective;
  }

  Future<void> _openJumpMenuPopover(BuildContext anchorContext) async {
    AppHaptics.selection();
    final rows = <_JumpPopoverEntry>[
      const _JumpPopoverFilterRow(null),
      for (final category in DevStoryCategory.values)
        if (allStories.any((s) => s.category == category)) ...[
          _JumpPopoverCategoryHeader(category),
          for (final story in allStories)
            if (story.category == category) _JumpPopoverStoryItem(story),
        ],
    ];

    final selected = await showAnchoredPopover<_JumpPopoverResult>(
      context: anchorContext,
      preferAbove: false,
      minWidth: 264,
      maxWidth: 320,
      maxHeight: 460,
      builder: (popoverContext) {
        final colors = popoverContext.colors;
        final l10n = popoverContext.l10n;
        return AppPopoverListView(
          itemCount: rows.length,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          itemBuilder: (context, index) {
            final entry = rows[index];
            return switch (entry) {
              _JumpPopoverFilterRow(:final category) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                ),
                child: AppTactileSurface(
                  tier: AppTactileTier.row,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xsSm,
                  ),
                  onTap: () =>
                      Navigator.of(popoverContext)
                          .pop(_JumpFilterResult(category)),
                  child: Row(
                    children: [
                      Icon(
                        Icons.apps_rounded,
                        size: 15,
                        color: activeCategory == category
                            ? colors.primary
                            : colors.textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          '${l10n.devBoardCategoryAll} (${allStories.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: activeCategory == category
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: activeCategory == category
                                ? colors.primary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _JumpPopoverCategoryHeader(:final category) => Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs,
                  AppSpacing.sm,
                  AppSpacing.xs,
                  AppSpacing.xxs,
                ),
                child: AppTactileSurface(
                  tier: AppTactileTier.row,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  onTap: () =>
                      Navigator.of(popoverContext)
                          .pop(_JumpFilterResult(category)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          category.labelOf(l10n),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: activeCategory == category
                                ? colors.primary
                                : colors.textMuted,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      if (activeCategory == category)
                        Icon(
                          Icons.filter_alt_rounded,
                          size: 12,
                          color: colors.primary,
                        ),
                    ],
                  ),
                ),
              ),
              _JumpPopoverStoryItem(:final story) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                ),
                child: AppTactileSurface(
                  tier: AppTactileTier.row,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xsSm,
                  ),
                  onTap: () =>
                      Navigator.of(popoverContext)
                          .pop(_JumpFocusStoryResult(story)),
                  child: Row(
                    children: [
                      Icon(story.icon, size: 15, color: colors.textSecondary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          story.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            };
          },
        );
      },
    );

    if (selected == null) return;
    switch (selected) {
      case _JumpFilterResult(:final category):
        onCategorySelected(category);
      case _JumpFocusStoryResult(:final story):
        onFocusStory(story);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final debug = AppDeveloperDebugController.instance;
    final jumpLabel = activeCategory == null
        ? l10n.devBoardJumpMenu
        : activeCategory!.labelOf(l10n);

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: AppScrollFadeEdge(
        axis: Axis.horizontal,
        height: AppEdgeScrim.heightXs,
        useAlphaMask: true,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (compact) ...[
                AppIconButton(
                  icon: Icons.near_me_outlined,
                  tooltip: l10n.devBoardPointerTool,
                  size: 28,
                  variant: !isPanMode
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => onPanModeChanged(false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppIconButton(
                  icon: Icons.pan_tool_outlined,
                  tooltip: l10n.devBoardPanTool,
                  size: 28,
                  variant: isPanMode
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => onPanModeChanged(true),
                ),
              ] else ...[
                AppToolChip(
                  icon: Icons.near_me_outlined,
                  label: l10n.devBoardPointerTool,
                  isSelected: !isPanMode,
                  onTap: () => onPanModeChanged(false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppToolChip(
                  icon: Icons.pan_tool_outlined,
                  label: l10n.devBoardPanTool,
                  isSelected: isPanMode,
                  onTap: () => onPanModeChanged(true),
                ),
              ],
              _ToolbarDivider(color: colors.borderDefault),
              Builder(
                builder: (anchorContext) => AppToolChip(
                  icon: Icons.explore_outlined,
                  label: jumpLabel,
                  isSelected: activeCategory != null,
                  variant: AppToolChipVariant.tinted,
                  onTap: () => _openJumpMenuPopover(anchorContext),
                ),
              ),
              _ToolbarDivider(color: colors.borderDefault),
              AppIconButton(
                icon: Icons.remove_rounded,
                tooltip: l10n.devBoardZoomOut,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                onPressed: () => onZoomByFactor(0.84),
              ),
              ValueListenableBuilder<Matrix4>(
                valueListenable: transformController,
                builder: (context, matrix, _) {
                  final percent = (matrix.storage[0] * 100).round();
                  return AppToolChip(
                    label: '$percent%',
                    variant: AppToolChipVariant.tinted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xsSm,
                      vertical: AppSpacing.xs,
                    ),
                    onTap: onResetZoomToOne,
                  );
                },
              ),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: l10n.devBoardZoomIn,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                onPressed: () => onZoomByFactor(1.18),
              ),
              _ToolbarDivider(color: colors.borderDefault),
              ListenableBuilder(
                listenable: debug.listenable,
                builder: (context, _) {
                  final previewReduceMotion =
                      debug.boardReduceMotionPreview.value;
                  final glassActive =
                      debug.glassEffectOverride.value ??
                      context.isGlassEffectEnabled;
                  final bordersActive =
                      debug.surfaceBordersOverride.value ??
                      context.showSurfaceBorders;
                  final shadowOverride = debug.shadowScaleOverride.value;
                  final shadowLabel = shadowOverride == null
                      ? l10n.devBoardToggleShadow
                      : '${shadowOverride.toStringAsFixed(shadowOverride == 1.75 ? 2 : 1)}×';

                  if (compact) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          icon: Icons.blur_on_rounded,
                          tooltip: l10n.aboutRuntimeGlassEffectOverride,
                          size: 28,
                          variant: glassActive
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () => _toggleGlassEffectOverride(context),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.border_outer_rounded,
                          tooltip: l10n.aboutRuntimeSurfaceBordersOverride,
                          size: 28,
                          variant: bordersActive
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () =>
                              _toggleSurfaceBordersOverride(context),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.layers_outlined,
                          tooltip:
                              '${l10n.aboutRuntimeShadowScaleOverride} ($shadowLabel)',
                          size: 28,
                          variant: shadowOverride != null
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: _cycleShadowScaleOverride,
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.motion_photos_off_outlined,
                          tooltip: l10n.devBoardReduceMotionPreview,
                          size: 28,
                          variant: previewReduceMotion
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () {
                            debug.boardReduceMotionPreview.value =
                                !previewReduceMotion;
                          },
                        ),
                      ],
                    );
                  }

                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppToolChip(
                        icon: Icons.blur_on_rounded,
                        label: l10n.devBoardToggleGlass,
                        isSelected: glassActive,
                        onTap: () => _toggleGlassEffectOverride(context),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.border_outer_rounded,
                        label: l10n.devBoardToggleBorders,
                        isSelected: bordersActive,
                        onTap: () => _toggleSurfaceBordersOverride(context),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.layers_outlined,
                        label: shadowLabel,
                        isSelected: shadowOverride != null,
                        onTap: _cycleShadowScaleOverride,
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.motion_photos_off_outlined,
                        label: l10n.devBoardReduceMotionPreview,
                        isSelected: previewReduceMotion,
                        onTap: () {
                          debug.boardReduceMotionPreview.value =
                              !previewReduceMotion;
                        },
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(width: AppSpacing.xxs),
              AppIconButton(
                icon: Icons.center_focus_strong_outlined,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.devBoardResetView,
                onPressed: onFitAll,
              ),
              AppIconButton(
                icon: Icons.grid_view_rounded,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.devBoardResetLayout,
                onPressed: onResetLayout,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

sealed class _JumpPopoverEntry {
  const _JumpPopoverEntry();
}

final class _JumpPopoverFilterRow extends _JumpPopoverEntry {
  final DevStoryCategory? category;
  const _JumpPopoverFilterRow(this.category);
}

final class _JumpPopoverCategoryHeader extends _JumpPopoverEntry {
  final DevStoryCategory category;
  const _JumpPopoverCategoryHeader(this.category);
}

final class _JumpPopoverStoryItem extends _JumpPopoverEntry {
  final DevStoryEntry story;
  const _JumpPopoverStoryItem(this.story);
}

sealed class _JumpPopoverResult {
  const _JumpPopoverResult();
}

final class _JumpFilterResult extends _JumpPopoverResult {
  final DevStoryCategory? category;
  const _JumpFilterResult(this.category);
}

final class _JumpFocusStoryResult extends _JumpPopoverResult {
  final DevStoryEntry story;
  const _JumpFocusStoryResult(this.story);
}

class _ToolbarDivider extends StatelessWidget {
  final Color color;

  const _ToolbarDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xsSm),
      color: color,
    );
  }
}

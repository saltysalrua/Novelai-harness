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
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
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

  void _cycleThemeModeOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.themeModeOverride;
    notifier.value = switch (notifier.value) {
      null => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
      ThemeMode.system => null,
    };
  }

  void _cycleLocaleOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.localeOverride;
    notifier.value = switch (notifier.value?.languageCode) {
      null => const Locale('zh'),
      'zh' => const Locale('en'),
      _ => null,
    };
  }

  Future<void> _openJumpMenuPopover(BuildContext anchorContext) async {
    AppHaptics.selection();
    final selected = await showAnchoredPopover<_JumpPopoverResult>(
      context: anchorContext,
      preferAbove: false,
      minWidth: 280,
      maxWidth: 340,
      maxHeight: 480,
      builder: (popoverContext) => _JumpMenuPopoverContent(
        allStories: allStories,
        activeCategory: activeCategory,
        onSelect: (result) => Navigator.of(popoverContext).pop(result),
      ),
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
                  final themeOverride = debug.themeModeOverride.value;
                  final themeIcon = switch (themeOverride) {
                    ThemeMode.light => Icons.light_mode_outlined,
                    ThemeMode.dark => Icons.dark_mode_outlined,
                    ThemeMode.system || null => Icons.brightness_auto_outlined,
                  };
                  final themeLabel = switch (themeOverride) {
                    ThemeMode.light => l10n.themeModeLight,
                    ThemeMode.dark => l10n.themeModeDark,
                    ThemeMode.system => l10n.themeModeSystem,
                    null => l10n.devBoardToggleTheme,
                  };
                  final localeOverride = debug.localeOverride.value;
                  final localeLabel = switch (localeOverride?.languageCode) {
                    'zh' => 'ZH',
                    'en' => 'EN',
                    _ => l10n.devBoardToggleLocale,
                  };

                  if (compact) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          icon: themeIcon,
                          tooltip:
                              '${l10n.aboutRuntimeThemeModeOverride} ($themeLabel)',
                          size: 28,
                          variant: themeOverride != null
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: _cycleThemeModeOverride,
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.translate_rounded,
                          tooltip:
                              '${l10n.aboutRuntimeLocaleOverride} ($localeLabel)',
                          size: 28,
                          variant: localeOverride != null
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: _cycleLocaleOverride,
                        ),
                        const SizedBox(width: AppSpacing.xxs),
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
                        icon: themeIcon,
                        label: themeLabel,
                        isSelected: themeOverride != null,
                        onTap: _cycleThemeModeOverride,
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.translate_rounded,
                        label: localeLabel,
                        isSelected: localeOverride != null,
                        onTap: _cycleLocaleOverride,
                      ),
                      const SizedBox(width: AppSpacing.xxs),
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

class _JumpMenuPopoverContent extends StatefulWidget {
  final List<DevStoryEntry> allStories;
  final DevStoryCategory? activeCategory;
  final ValueChanged<_JumpPopoverResult> onSelect;

  const _JumpMenuPopoverContent({
    required this.allStories,
    required this.activeCategory,
    required this.onSelect,
  });

  @override
  State<_JumpMenuPopoverContent> createState() =>
      _JumpMenuPopoverContentState();
}

class _JumpMenuPopoverContentState extends State<_JumpMenuPopoverContent> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final normalizedQuery = _query.trim().toLowerCase();

    final entries = <_JumpPopoverEntry>[];
    if (normalizedQuery.isEmpty) {
      entries.add(const _JumpPopoverFilterRow(null));
      for (final category in DevStoryCategory.values) {
        entries.add(_JumpPopoverFilterRow(category));
      }
      for (final category in DevStoryCategory.values) {
        final stories = widget.allStories
            .where((story) => story.category == category)
            .toList(growable: false);
        if (stories.isEmpty) continue;
        entries.add(_JumpPopoverCategoryHeader(category));
        for (final story in stories) {
          entries.add(_JumpPopoverStoryItem(story));
        }
      }
    } else {
      for (final category in DevStoryCategory.values) {
        final categoryLabel = category.labelOf(l10n).toLowerCase();
        final matches = widget.allStories
            .where((story) {
              if (story.category != category) return false;
              final title = story.titleOf(l10n).toLowerCase();
              final subtitle = (story.subtitle ?? '').toLowerCase();
              final id = story.id.toLowerCase();
              return title.contains(normalizedQuery) ||
                  subtitle.contains(normalizedQuery) ||
                  id.contains(normalizedQuery) ||
                  categoryLabel.contains(normalizedQuery);
            })
            .toList(growable: false);
        if (matches.isEmpty) continue;
        entries.add(_JumpPopoverCategoryHeader(category));
        for (final story in matches) {
          entries.add(_JumpPopoverStoryItem(story));
        }
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.xs,
          ),
          child: AppSearchField(
            controller: _searchController,
            hintText: l10n.devBoardSearchStoriesHint,
            debounceDuration: Duration.zero,
            autofocus: true,
            onChanged: (value) => setState(() => _query = value),
            onClear: () => setState(() => _query = ''),
          ),
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.lg,
            ),
            child: Text(
              l10n.devBoardSearchNoMatches,
              style: TextStyle(fontSize: 12, color: colors.textMuted),
              textAlign: TextAlign.center,
            ),
          )
        else
          Flexible(
            child: AppPopoverListView(
              itemCount: entries.length,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xsSm,
              ),
              itemBuilder: (itemContext, index) {
                final entry = entries[index];
                return switch (entry) {
                  _JumpPopoverFilterRow(:final category) => _buildFilterRow(
                    itemContext,
                    category,
                  ),
                  _JumpPopoverCategoryHeader(:final category) => Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.smMd,
                      AppSpacing.smMd,
                      AppSpacing.smMd,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      category.labelOf(l10n),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                  _JumpPopoverStoryItem(:final story) => _buildStoryRow(
                    itemContext,
                    story,
                  ),
                };
              },
            ),
          ),
      ],
    );
  }

  Widget _buildFilterRow(BuildContext context, DevStoryCategory? category) {
    final l10n = context.l10n;
    final colors = context.colors;
    final isSelected = widget.activeCategory == category;
    final label = category == null
        ? l10n.devBoardCategoryAll
        : category.labelOf(l10n);
    final count = category == null
        ? widget.allStories.length
        : widget.allStories.where((s) => s.category == category).length;

    return AppTactileSurface(
      borderRadius: BorderRadius.circular(AppRadius.md),
      backgroundColor: isSelected
          ? colors.primary.withValues(alpha: AppOpacity.selectedTint)
          : Colors.transparent,
      hoverColor: isSelected
          ? colors.primary.withValues(alpha: AppOpacity.selectedHoverTint)
          : colors.mutedBackground.withValues(alpha: AppOpacity.mutedHover),
      onTap: () => widget.onSelect(_JumpFilterResult(category)),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      ),
      child: Row(
        children: [
          Icon(
            category == null
                ? Icons.dashboard_outlined
                : Icons.filter_list_rounded,
            size: 15,
            color: isSelected ? colors.primary : colors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              color: isSelected ? colors.primary : colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoryRow(BuildContext context, DevStoryEntry story) {
    final l10n = context.l10n;
    final colors = context.colors;
    return AppTactileSurface(
      borderRadius: BorderRadius.circular(AppRadius.md),
      backgroundColor: Colors.transparent,
      hoverColor: colors.mutedBackground.withValues(
        alpha: AppOpacity.mutedHover,
      ),
      onTap: () => widget.onSelect(_JumpFocusStoryResult(story)),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      ),
      child: Row(
        children: [
          Icon(Icons.my_location_rounded, size: 14, color: colors.textMuted),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  story.titleOf(l10n),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (story.subtitle case final subtitle?
                    when subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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

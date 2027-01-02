import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/mobile_dock_config.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 移动端 Stage A 底部悬浮栏可视化定制区块（纯参数驱动）：
/// 1. 创作入口行为切换（合并长按 / 平铺展开）；
/// 2. 所见即所得实时底部栏预览；
/// 3. 可拖拽排序与快捷前移/后移/隐藏的已启用图标列表；
/// 4. 点按即可加回的未启用图标池。
class MobileDockSettingsSection extends StatelessWidget {
  final MobileDockConfig config;
  final ValueChanged<MobileDockConfig> onChanged;

  const MobileDockSettingsSection({
    super.key,
    required this.config,
    required this.onChanged,
  });

  static IconData iconOf(MobileDockItem item) => switch (item) {
    MobileDockItem.composer => Icons.edit_note_rounded,
    MobileDockItem.prompts => Icons.edit_note_rounded,
    MobileDockItem.parameters => Icons.tune_rounded,
    MobileDockItem.reference => Icons.style_outlined,
    MobileDockItem.importImage => Icons.add_photo_alternate_outlined,
    MobileDockItem.inpaint => Icons.auto_fix_high_outlined,
    MobileDockItem.save => Icons.download_rounded,
    MobileDockItem.more => Icons.more_horiz_rounded,
  };

  static String labelOf(AppLocalizations l10n, MobileDockItem item) =>
      switch (item) {
        MobileDockItem.composer => l10n.settingsMobileDockItemComposer,
        MobileDockItem.prompts => l10n.tabPrompts,
        MobileDockItem.parameters => l10n.sidebarTabParameters,
        MobileDockItem.reference => l10n.sidebarTabReference,
        MobileDockItem.importImage => l10n.importImageDialogTitle,
        MobileDockItem.inpaint => l10n.sidebarTabInpaint,
        MobileDockItem.save => l10n.save,
        MobileDockItem.more => l10n.settingsMobileDockItemMore,
      };

  static String? conditionBadgeOf(AppLocalizations l10n, MobileDockItem item) =>
      switch (item) {
        MobileDockItem.inpaint ||
        MobileDockItem.more => l10n.settingsMobileDockItemConditionImage,
        MobileDockItem.save => l10n.settingsMobileDockItemConditionUnsaved,
        _ => null,
      };

  /// 计算是否应在已启用图标列表中插入创作区与画板动作区的自然分隔线。
  /// 当左侧连续为创作入口且右侧连续为画板动作时返回分界索引，混排时不强插分隔线。
  static int? naturalDividerIndex(List<MobileDockItem> items) {
    if (items.length < 2) return null;
    var firstNonComposer = -1;
    for (var i = 0; i < items.length; i++) {
      if (!items[i].isComposerEntry) {
        firstNonComposer = i;
        break;
      }
    }
    if (firstNonComposer <= 0) return null;
    for (var i = firstNonComposer; i < items.length; i++) {
      if (items[i].isComposerEntry) return null;
    }
    return firstNonComposer;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final hidden = config.hiddenItems;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSettingGroup(
          title: l10n.settingsSectionDockPreview,
          trailing: config.isDefault
              ? null
              : AppActionButton(
                  key: const Key('settings_mobile_dock_reset_button'),
                  icon: Icons.restart_alt_rounded,
                  label: l10n.commonReset,
                  variant: AppActionButtonVariant.ghost,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  onPressed: () => onChanged(const MobileDockConfig()),
                ),
          children: [
            AppSettingTile(
              title: l10n.settingsMobileDockBehaviorTitle,
              control: AppFormSegmentedControl<MobileDockComposerMode>(
                selectedValue: config.composerMode,
                items: [
                  AppSegmentedItem(
                    key: const Key('settings_mobile_dock_mode_merged'),
                    value: MobileDockComposerMode.merged,
                    label: l10n.settingsMobileDockModeMerged,
                  ),
                  AppSegmentedItem(
                    key: const Key('settings_mobile_dock_mode_expanded'),
                    value: MobileDockComposerMode.expanded,
                    label: l10n.settingsMobileDockModeExpanded,
                  ),
                ],
                onValueChanged: (mode) =>
                    onChanged(config.withComposerMode(mode)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: _DockLivePreview(config: config),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSettingGroup(
          title: l10n.settingsSectionDockItems,
          padding: const EdgeInsets.all(AppSpacing.md),
          spacing: AppSpacing.md,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: AppSpacing.xsSm,
                    left: AppSpacing.xs,
                  ),
                  child: Text(
                    l10n.settingsMobileDockVisibleTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                AppSoftContainer(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.xs,
                    horizontal: AppSpacing.xsSm,
                  ),
                  radius: AppRadius.md,
                  backgroundColor: colors.cardBackground,
                  elevation: AppSurfaceElevation.control,
                  child: config.items.isEmpty
                      ? AppEmptyState(
                          icon: Icons.dock_rounded,
                          title: l10n.settingsMobileDockEmptyHint,
                          isCompact: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.smMd,
                            vertical: AppSpacing.mdLg,
                          ),
                        )
                      : ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: config.items.length,
                          onReorderItem: (oldIndex, newIndex) {
                            AppHaptics.selection();
                            onChanged(config.moveItem(oldIndex, newIndex));
                          },
                          proxyDecorator: (child, index, animation) {
                            final reduceMotion = AppMotion.shouldReduceMotion(
                              context,
                            );
                            final surfaceBorder = context.surfaceBorder;
                            final shadows = context.isFlatShadowMode
                                ? null
                                : context.shadowSurface;
                            return AnimatedBuilder(
                              animation: animation,
                              builder: (context, proxyChild) {
                                final t = reduceMotion
                                    ? 1.0
                                    : AppMotionCurves.smoothOut.transform(
                                        animation.value,
                                      );
                                return Transform.scale(
                                  scale: reduceMotion ? 1.0 : 1.0 + 0.015 * t,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.elevatedBackground,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      border: surfaceBorder,
                                      boxShadow: shadows,
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      child: proxyChild,
                                    ),
                                  ),
                                );
                              },
                              child: child,
                            );
                          },
                          itemBuilder: (context, index) {
                            final item = config.items[index];
                            return _ActiveDockItemRow(
                              key: ValueKey(
                                'mobile_dock_order_${item.storageValue}',
                              ),
                              index: index,
                              total: config.items.length,
                              item: item,
                              onMoveUp: index > 0
                                  ? () => onChanged(
                                      config.moveItem(index, index - 1),
                                    )
                                  : null,
                              onMoveDown: index < config.items.length - 1
                                  ? () => onChanged(
                                      config.moveItem(index, index + 1),
                                    )
                                  : null,
                              onHide: () => onChanged(config.removeItem(item)),
                            );
                          },
                        ),
                ),
              ],
            ),
            AppPanelReveal(
              visible: hidden.isNotEmpty,
              enableBlur: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppSpacing.xsSm,
                      left: AppSpacing.xs,
                    ),
                    child: Text(
                      l10n.settingsMobileDockHiddenTitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in hidden)
                        _HiddenDockItemChip(
                          key: ValueKey('mobile_dock_add_${item.storageValue}'),
                          item: item,
                          onAdd: () => onChanged(config.addItem(item)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 所见即所得实时底部栏预览容器
class _DockLivePreview extends StatelessWidget {
  final MobileDockConfig config;

  const _DockLivePreview({required this.config});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final dividerIdx = MobileDockSettingsSection.naturalDividerIndex(
      config.items,
    );

    return AppSoftContainer(
      key: const Key('settings_mobile_dock_preview'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.mdLg,
        vertical: AppSpacing.xl,
      ),
      radius: AppRadius.md,
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.control,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AppFloatingDock(
            surface: AppFloatingDockSurface.glassDock,
            radius: AppRadius.pill,
            padding: const EdgeInsets.fromLTRB(AppSpacing.xsSm, 5, 5, 5),
            child: SizedBox(
              height: 40,
              child: AppCardResize(
                duration: AppMotionDurations.fast,
                curve: AppMotionCurves.smoothOut,
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < config.items.length; i++) ...[
                      if (dividerIdx == i)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: Container(
                            width: 1,
                            height: 18,
                            color: colors.borderDefault,
                          ),
                        )
                      else if (i > 0)
                        const SizedBox(width: 1),
                      _PreviewDockIcon(item: config.items[i]),
                    ],
                    if (config.items.isNotEmpty) const SizedBox(width: 5),
                    // 右侧常驻主生成胶囊占位
                    Container(
                      height: 36,
                      padding: AppPillMetrics.padding(
                        height: 36.0,
                        normalHorizontal: AppSpacing.smMd,
                        leadingIconSize: 15.0,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Center(
                        child: AppIconLabel(
                          leading: Icon(
                            Icons.play_arrow_rounded,
                            size: 15,
                            color: colors.onPrimary,
                          ),
                          label: l10n.generateImage,
                          gap: 5,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewDockIcon extends StatelessWidget {
  final MobileDockItem item;

  const _PreviewDockIcon({required this.item});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSave = item == MobileDockItem.save;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: isSave ? colors.primaryTint : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Center(
        child: Icon(
          MobileDockSettingsSection.iconOf(item),
          size: 18,
          color: isSave ? colors.primary : colors.textPrimary,
        ),
      ),
    );
  }
}

class _ActiveDockItemRow extends StatelessWidget {
  final int index;
  final int total;
  final MobileDockItem item;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onHide;

  const _ActiveDockItemRow({
    super.key,
    required this.index,
    required this.total,
    required this.item,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final label = MobileDockSettingsSection.labelOf(l10n, item);
    final condition = MobileDockSettingsSection.conditionBadgeOf(l10n, item);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        border: index < total - 1
            ? Border(
                bottom: BorderSide(
                  color: colors.borderSubtle.withValues(
                    alpha: AppOpacity.mutedHover,
                  ),
                ),
              )
            : null,
      ),
      child: Row(
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xs,
                ),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Center(
              child: Icon(
                MobileDockSettingsSection.iconOf(item),
                size: 16,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (condition != null) ...[
                  const SizedBox(width: AppSpacing.xsSm),
                  AppBadge.pill(
                    label: condition,
                    variant: AppBadgeVariant.neutral,
                    fontSize: 10,
                  ),
                ],
              ],
            ),
          ),
          AppIconButton(
            key: ValueKey('mobile_dock_up_${item.storageValue}'),
            icon: Icons.keyboard_arrow_up_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.settingsMobileDockMoveUpTooltip,
            onPressed: onMoveUp,
          ),
          const SizedBox(width: AppSpacing.xxs),
          AppIconButton(
            key: ValueKey('mobile_dock_down_${item.storageValue}'),
            icon: Icons.keyboard_arrow_down_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.settingsMobileDockMoveDownTooltip,
            onPressed: onMoveDown,
          ),
          const SizedBox(width: AppSpacing.xxs),
          AppIconButton(
            key: ValueKey('mobile_dock_hide_${item.storageValue}'),
            icon: Icons.remove_circle_outline_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.settingsMobileDockHideTooltip,
            onPressed: onHide,
          ),
        ],
      ),
    );
  }
}

class _HiddenDockItemChip extends StatelessWidget {
  final MobileDockItem item;
  final VoidCallback onAdd;

  const _HiddenDockItemChip({
    super.key,
    required this.item,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onAdd,
      constraints: const BoxConstraints(minHeight: 34),
      borderRadius: BorderRadius.circular(AppRadius.pill),
      backgroundColor: colors.cardBackground,
      borderColor: context.surfaceBorderColor,
      boxShadow: context.shadowControl,
      padding: AppPillMetrics.paddingForContent(
        fontSize: 12.0,
        vertical: AppSpacing.xsSm,
        minHeight: 34.0,
        normalHorizontal: AppSpacing.smMd,
        leadingIconSize: 14.0,
      ),
      semanticButton: true,
      child: AppIconLabel(
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_rounded, size: 14, color: colors.primary),
            const SizedBox(width: 3),
            Icon(
              MobileDockSettingsSection.iconOf(item),
              size: 14.5,
              color: colors.textSecondary,
            ),
          ],
        ),
        label: MobileDockSettingsSection.labelOf(l10n, item),
        gap: 5,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.textPrimary,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

/// 宽屏左侧无框设置主轨 (Master Rail)，供模型供应商与助手预设分页共用。
class SettingsMasterRail extends StatelessWidget {
  final String title;
  final String newButtonLabel;
  final VoidCallback onAddNew;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double topMargin;
  final Widget? footer;
  final double width;

  const SettingsMasterRail({
    super.key,
    required this.title,
    required this.newButtonLabel,
    required this.onAddNew,
    required this.itemCount,
    required this.itemBuilder,
    this.topMargin = AppSpacing.md,
    this.footer,
    this.width = 212,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppSoftContainer(
      width: width,
      margin: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        topMargin,
        0,
        AppSpacing.xxl * 3,
      ),
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppActionButton(
                  icon: Icons.add_rounded,
                  label: newButtonLabel,
                  iconSize: 13,
                  height: 28,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  variant: AppActionButtonVariant.tonal,
                  onPressed: onAddNew,
                ),
              ],
            ),
          ),
          Expanded(
            child: AppScrollFadeEdge(
              scrimColor: colors.elevatedBackground,
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: itemCount,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.xs),
                itemBuilder: itemBuilder,
              ),
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

/// 桌面左侧无框设置主轨可选列表行。
class SettingsMasterRailRow extends StatelessWidget {
  final String title;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? trailing;

  const SettingsMasterRailRow({
    super.key,
    required this.title,
    required this.isSelected,
    required this.onTap,
    this.leading,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: isSelected ? colors.primaryTint : Colors.transparent,
      hoverColor: isSelected ? colors.primaryTint : colors.cardBackground,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpacing.xs),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.xs),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 窄屏可搜索切换底栏 Sheet（对齐账号切换抽屉：轻盈无块感行、柔和主色高亮、按需搜索与底部新建）。
class SettingsSwitchBottomSheet<T> extends StatefulWidget {
  final List<T> items;
  final bool Function(T item) isSelected;
  final String searchHintText;
  final bool Function(T item, String query) matchesQuery;
  final String Function(T item) titleOf;
  final Widget? Function(BuildContext context, T item, bool isSelected)?
  leadingBuilder;
  final Widget? Function(BuildContext context, T item, bool isSelected)?
  subtitleBuilder;
  final Widget? Function(BuildContext context, T item, bool isSelected)?
  trailingBuilder;
  final BoxConstraints? itemConstraints;
  final ValueChanged<T> onSelect;
  final VoidCallback? onAddNew;
  final int searchThreshold;

  const SettingsSwitchBottomSheet({
    super.key,
    required this.items,
    required this.isSelected,
    required this.searchHintText,
    required this.matchesQuery,
    required this.titleOf,
    this.leadingBuilder,
    this.subtitleBuilder,
    this.trailingBuilder,
    this.itemConstraints,
    required this.onSelect,
    this.onAddNew,
    this.searchThreshold = 6,
  });

  @override
  State<SettingsSwitchBottomSheet<T>> createState() =>
      _SettingsSwitchBottomSheetState<T>();
}

class _SettingsSwitchBottomSheetState<T>
    extends State<SettingsSwitchBottomSheet<T>> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showSearch = widget.items.length >= widget.searchThreshold;
    final filtered = _query.isEmpty
        ? widget.items
        : widget.items
              .where((item) => widget.matchesQuery(item, _query))
              .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSearch) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppSearchField(
                hintText: widget.searchHintText,
                debounceDuration: const Duration(milliseconds: 120),
                onChanged: (q) =>
                    setState(() => _query = q.trim().toLowerCase()),
              ),
            ),
          ],
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xl,
              ),
              child: Text(
                l10n.commonNoMatchingOptions,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
            )
          else
            Flexible(
              child: AppScrollFadeEdge(
                scrimColor: colors.cardBackground,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in filtered)
                        _SettingsSwitchOptionRow<T>(
                          item: item,
                          title: widget.titleOf(item),
                          isSelected: widget.isSelected(item),
                          leading: widget.leadingBuilder?.call(
                            context,
                            item,
                            widget.isSelected(item),
                          ),
                          subtitle: widget.subtitleBuilder?.call(
                            context,
                            item,
                            widget.isSelected(item),
                          ),
                          trailing: widget.trailingBuilder?.call(
                            context,
                            item,
                            widget.isSelected(item),
                          ),
                          constraints: widget.itemConstraints,
                          onTap: () => widget.onSelect(item),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.onAddNew != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppTactileSurface(
              tier: AppTactileTier.row,
              hapticTier: AppHapticTier.light,
              onTap: widget.onAddNew,
              backgroundColor: colors.cardBackground,
              hoverColor: colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              semanticButton: true,
              child: AppIconLabel(
                leading: Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: colors.textSecondary,
                ),
                label: l10n.commonNew,
                gap: AppSpacing.sm,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingsSwitchOptionRow<T> extends StatelessWidget {
  final T item;
  final String title;
  final bool isSelected;
  final Widget? leading;
  final Widget? subtitle;
  final Widget? trailing;
  final BoxConstraints? constraints;
  final VoidCallback onTap;

  const _SettingsSwitchOptionRow({
    required this.item,
    required this.title,
    required this.isSelected,
    this.leading,
    this.subtitle,
    this.trailing,
    this.constraints,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final baseBgColor = isSelected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.09),
            colors.cardBackground,
          )
        : colors.cardBackground;
    final hoverBgColor = isSelected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.14),
            colors.cardBackground,
          )
        : colors.mutedBackground;

    final titleRow = Row(
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: AppSpacing.xs),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected ? colors.primary : colors.textPrimary,
            ),
          ),
        ),
      ],
    );

    return AppTactileSurface(
      tier: AppTactileTier.row,
      hapticTier: AppHapticTier.selection,
      onTap: onTap,
      backgroundColor: baseBgColor,
      hoverColor: hoverBgColor,
      borderRadius: BorderRadius.circular(AppRadius.md),
      constraints: constraints,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        children: [
          Expanded(
            child: subtitle == null
                ? titleRow
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      titleRow,
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: subtitle!,
                      ),
                    ],
                  ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.md),
            trailing!,
          ],
          if (isSelected) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.check_rounded, size: 15, color: colors.primary),
          ],
        ],
      ),
    );
  }
}

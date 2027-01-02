part of '../app_dropdown.dart';

class _AppDropdownMenuItemTile<T> extends StatelessWidget {
  final GlobalKey rowKey;
  final AppDropdownItem<T> item;
  final bool isSelected;
  final bool isHighlighted;
  final bool isLast;
  final double fontSize;
  final bool multilineMenu;
  final PointerHoverEventListener onHover;
  final VoidCallback onTap;

  const _AppDropdownMenuItemTile({
    required this.rowKey,
    required this.item,
    required this.isSelected,
    required this.isHighlighted,
    required this.isLast,
    required this.fontSize,
    required this.multilineMenu,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rowBg = isSelected
        ? context.tintSurface(
            colors.primary,
            alpha: isHighlighted
                ? AppOpacity.selectedHoverTint
                : AppOpacity.selectedTint,
          )
        : (isHighlighted ? colors.mutedBackground : Colors.transparent);

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0.0 : AppSpacing.xxs),
      child: MouseRegion(
        key: rowKey,
        onHover: onHover,
        child: AppTooltip(
          triggerMode: TooltipTriggerMode.longPress,
          message: item.tooltip ?? item.label,
          waitDuration: AppMotionDurations.verySlow,
          excludeFromSemantics: true,
          child: AppTactilePressable(
            tier: AppTactileTier.row,
            hapticTier: AppHapticTier.light,
            focusBorderRadius: BorderRadius.circular(AppRadius.md),
            semanticContainer: true,
            semanticButton: true,
            semanticSelected: isSelected,
            semanticLabel: item.label,
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: rowBg,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: DropdownMenuItem<T>(
                value: item.value,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      if (item.icon != null) ...[
                        Icon(
                          item.icon,
                          size: 14,
                          color: isSelected ? colors.primary : colors.textMuted,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      Expanded(
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                          maxLines: multilineMenu ? 2 : 1,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isSelected
                                ? colors.primary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                      if (item.trailing != null) ...[
                        const SizedBox(width: AppSpacing.xsSm),
                        item.trailing!,
                      ] else if (isSelected) ...[
                        const SizedBox(width: AppSpacing.sm),
                        Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: colors.primary,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

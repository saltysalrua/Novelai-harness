part of 'settings_dialog.dart';

extension _SettingsDialogLayout on _SettingsDialogState {
  /// 窄屏顶部横向滚动分类胶囊栏 (无分隔线，直接融入柔和画布底)
  Widget _buildHorizontalTabs(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: AppSegmentedPillBar<int>(
        scrollable: true,
        variant: AppPillVariant.soft,
        selectedValue: _activeTabIndex,
        onValueChanged: (index) => _mutateState(() => _activeTabIndex = index),
        items: [
          for (var i = 0; i < _SettingsDialogState._settingsTabIcons.length; i++)
            AppSegmentedItem<int>(
              value: i,
              label: _SettingsDialogState._settingsTabLabel(l10n, i),
              icon: _SettingsDialogState._settingsTabIcons[i],
            ),
        ],
      ),
    );
  }

  /// 左侧导航栏 (融入 canvasBackground，无硬分隔线与边框)
  Widget _buildSidebar(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      width: _SettingsDialogState._desktopSidebarWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
            child: _SettingsBackBar(
              title: l10n.settings,
              tooltip: l10n.close,
              onTap: () {
                Tooltip.dismissAllToolTips();
                Navigator.of(context).pop();
              },
            ),
          ),

          // 导航选项卡 (与窄屏顶部胶囊栏共用同一份分类清单)
          for (var i = 0; i < _SettingsDialogState._settingsTabIcons.length; i++)
            _buildSidebarItem(
              index: i,
              icon: _SettingsDialogState._settingsTabIcons[i],
              label: _SettingsDialogState._settingsTabLabel(l10n, i),
            ),
        ],
      ),
    );
  }

  Widget _buildSidebarItem({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: AppNavTile(
        title: label,
        icon: icon,
        isSelected: _activeTabIndex == index,
        radius: AppRadius.lg,
        activeBackgroundColor: colors.primaryTint,
        activeBorderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        onTap: () => _mutateState(() => _activeTabIndex = index),
      ),
    );
  }

  /// 右侧顶部开放式标头 (零底部分隔线，移除重复的右上角关闭按钮)
  Widget _buildContentHeader(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = _SettingsDialogState._settingsTabLabel(l10n, _activeTabIndex);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrow ? 12 : 32,
        isNarrow ? 10 : 22,
        isNarrow ? 12 : 32,
        isNarrow ? 8 : 10,
      ),
      child: Row(
        children: [
          if (isNarrow)
            Expanded(
              child: _SettingsBackBar(
                title: title,
                tooltip: l10n.close,
                fontSize: 18,
                iconSize: 18,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                onTap: () {
                Tooltip.dismissAllToolTips();
                Navigator.of(context).pop();
              },
              ),
            )
          else
            Expanded(
              child: AppTextSwap(
                text: title,
                distance: AppMotionDistances.micro,
                enableBlur: false,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 按需浮现的右下角悬浮保存胶囊：仅存在未保存更改时平滑弹出，无更改时彻底隐藏。
  Widget _buildFloatingSaveBar(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.fast,
    );

    return Positioned(
      right: isNarrow ? 20 : 28,
      bottom: isNarrow ? 20 : 22,
      child: ValueListenableBuilder<bool>(
        valueListenable: _hasUnsavedChangesNotifier,
        builder: (context, hasChanges, _) {
          return IgnorePointer(
            ignoring: !hasChanges,
            child: AnimatedSlide(
              duration: duration,
              curve: AppMotionCurves.smoothOut,
              offset: hasChanges ? Offset.zero : const Offset(0, 0.35),
              child: AnimatedOpacity(
                duration: duration,
                curve: AppMotionCurves.smoothOut,
                opacity: hasChanges ? 1.0 : 0.0,
                child: Container(
                  key: const ValueKey('settings_floating_save_bar'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: colors.borderDefault),
                    boxShadow: context.shadowElevated,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppActionButton(
                        label: l10n.settingsDiscardChanges,
                        variant: AppActionButtonVariant.ghost,
                        radius: AppRadius.pill,
                        height: SettingsMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onPressed: hasChanges ? _handleDiscardChanges : null,
                      ),
                      const SizedBox(width: 6),
                      AppActionButton(
                        label: l10n.settingsSaveButton,
                        variant: AppActionButtonVariant.primary,
                        radius: AppRadius.pill,
                        height: SettingsMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        onPressed: hasChanges ? _handleSave : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 整行可点击的设置页返回标题条：热区覆盖箭头与文字整条区域，图标与中文字形视觉居中对齐
class _SettingsBackBar extends StatefulWidget {
  final String title;
  final String tooltip;
  final VoidCallback onTap;
  final double fontSize;
  final double iconSize;
  final EdgeInsetsGeometry padding;

  const _SettingsBackBar({
    required this.title,
    required this.tooltip,
    required this.onTap,
    this.fontSize = 15,
    this.iconSize = 17,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
  });

  @override
  State<_SettingsBackBar> createState() => _SettingsBackBarState();
}

class _SettingsBackBarState extends State<_SettingsBackBar> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Semantics(
      container: true,
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: AppTactilePressable(
              tier: AppTactileTier.button,
              hapticTier: AppHapticTier.light,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                padding: widget.padding,
                decoration: BoxDecoration(
                  color: _isHovered
                      ? colors.mutedBackground.withValues(alpha: 0.7)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: AppIconLabel(
                  leading: Icon(
                    Icons.arrow_back_rounded,
                    size: widget.iconSize,
                    color: _isHovered
                        ? colors.textPrimary
                        : colors.textSecondary,
                  ),
                  label: widget.title,
                  gap: 10,
                  style: TextStyle(
                    fontSize: widget.fontSize,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.2,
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

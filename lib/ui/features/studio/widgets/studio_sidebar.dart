import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/notification_center_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 桌面端最左侧悬浮导航窄轨 (Plan C：去壳融入画布底 + 悬浮卡片滑动指示器)
///
/// 布局层级分三段：
/// 1. 顶部紧凑收起图标按钮 (`AppIconButtonVariant.ghost`)；
/// 2. 中部 5 个主工作区导航页签 (`AppNavTile(axis: Axis.vertical)` + 平滑滑动卡片滑块)；
/// 3. 底部 3 个全局工具纯图标入口 (通知 / 云同步 / 设置)，与主导航明确区分权重。
class StudioSidebar extends StatefulWidget {
  final StudioViewModel viewModel;
  final StudioSidebarTab activeTab;
  final ValueChanged<StudioSidebarTab> onTabChanged;
  final bool connectedToCard;
  final VoidCallback? onToggleCollapse;

  const StudioSidebar({
    super.key,
    required this.viewModel,
    required this.activeTab,
    required this.onTabChanged,
    this.connectedToCard = false,
    this.onToggleCollapse,
  });

  @override
  State<StudioSidebar> createState() => _StudioSidebarState();
}

class _StudioSidebarState extends State<StudioSidebar>
    with SingleTickerProviderStateMixin {
  static const List<StudioSidebarTab> _tabOrder = [
    StudioSidebarTab.parameters,
    StudioSidebarTab.prompts,
    StudioSidebarTab.reference,
    StudioSidebarTab.inpaint,
    StudioSidebarTab.library,
  ];
  static const double _itemRadius = 10.0;
  static const double _railMinContentWidth = 52.0;
  static const double _iconButtonSize = 38.0;
  static const double _iconSize = 18.0;

  final GlobalKey _tabStackKey = GlobalKey();
  late final List<GlobalKey> _tabKeys;
  late final AnimationController _slideController;
  late final CurvedAnimation _curvedAnimation;

  Rect? _fromRect;
  Rect? _toRect;
  bool _measureScheduled = false;
  bool _pendingAnimate = false;
  Rect? _pendingFromOverride;

  @override
  void initState() {
    super.initState();
    _tabKeys = List<GlobalKey>.generate(_tabOrder.length, (_) => GlobalKey());
    _slideController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _slideController,
      curve: AppMotionCurves.smoothOut,
    );
    _scheduleMeasure(animate: false);
  }

  @override
  void didUpdateWidget(covariant StudioSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeTab != oldWidget.activeTab) {
      _scheduleMeasure(animate: true, fromOverride: _currentVisualRect());
    }
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _slideController.dispose();
    super.dispose();
  }

  Rect? _currentVisualRect() {
    if (_fromRect != null && _toRect != null) {
      return Rect.lerp(_fromRect, _toRect, _curvedAnimation.value);
    }
    return _toRect;
  }

  void _scheduleMeasure({required bool animate, Rect? fromOverride}) {
    if (animate) _pendingAnimate = true;
    if (fromOverride != null) _pendingFromOverride = fromOverride;
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      final shouldAnimate = _pendingAnimate;
      final override = _pendingFromOverride;
      _pendingAnimate = false;
      _pendingFromOverride = null;
      if (!mounted) return;
      _syncIndicator(animate: shouldAnimate, fromOverride: override);
    });
  }

  void _syncIndicator({required bool animate, Rect? fromOverride}) {
    final stackBox =
        _tabStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize || stackBox.size.isEmpty) return;

    final selectedIndex = _tabOrder.indexOf(widget.activeTab);
    if (selectedIndex < 0 || selectedIndex >= _tabKeys.length) return;

    final itemBox =
        _tabKeys[selectedIndex].currentContext?.findRenderObject()
            as RenderBox?;
    if (itemBox == null || !itemBox.hasSize || itemBox.size.isEmpty) return;

    final topLeft = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    final targetRect = topLeft & itemBox.size;

    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final startRect = fromOverride ?? _toRect;

    if (!animate || disableAnimations || startRect == null) {
      _slideController.stop();
      if (_fromRect != targetRect || _toRect != targetRect) {
        setState(() {
          _fromRect = targetRect;
          _toRect = targetRect;
        });
      }
      _slideController.value = 1.0;
      return;
    }

    if (startRect == targetRect) return;

    setState(() {
      _fromRect = startRect;
      _toRect = targetRect;
    });
    _slideController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasMeasured = _toRect != null;

    final Color indicatorBg = isDark
        ? colors.elevatedBackground
        : colors.cardBackground;
    final Color indicatorBorder = isDark
        ? colors.borderDefault
        : colors.borderSubtle;
    final List<BoxShadow>? indicatorShadow = isDark
        ? null
        : context.shadowSubtle;

    final Color hoverWash = colors.textPrimary.withValues(
      alpha: isDark ? 0.06 : 0.045,
    );

    final Widget railColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部收起图标按钮 (与右侧「参数设置」标题行及收起后画板左上角展开按钮同轴对齐)
        if (widget.onToggleCollapse != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: AppIconButton(
              key: const Key('sidebar_collapse_button'),
              icon: Icons.keyboard_double_arrow_left_rounded,
              variant: AppIconButtonVariant.ghost,
              size: _iconButtonSize,
              iconSize: _iconSize,
              radius: _itemRadius,
              tooltip: l10n.sidebarCollapseTooltip,
              semanticsLabel: l10n.sidebarCollapse,
              onPressed: () {
                Tooltip.dismissAllToolTips();
                widget.onToggleCollapse?.call();
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // 主工作区 5 个导航页签 + 悬浮卡片滑动指示器
        NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _scheduleMeasure(animate: false);
            return false;
          },
          child: SizeChangedLayoutNotifier(
            child: Stack(
              key: _tabStackKey,
              clipBehavior: Clip.none,
              children: [
                if (hasMeasured)
                  AnimatedBuilder(
                    animation: _curvedAnimation,
                    builder: (context, _) {
                      final rect =
                          Rect.lerp(
                            _fromRect ?? _toRect!,
                            _toRect!,
                            _curvedAnimation.value,
                          ) ??
                          _toRect!;
                      return Positioned(
                        left: rect.left,
                        top: rect.top,
                        width: rect.width,
                        height: rect.height,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: indicatorBg,
                              borderRadius: BorderRadius.circular(_itemRadius),
                              border: Border.all(color: indicatorBorder),
                              boxShadow: indicatorShadow,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTabItem(
                      index: 0,
                      icon: Icons.tune_outlined,
                      activeIcon: Icons.tune_rounded,
                      label: l10n.sidebarTabParameters,
                      tooltip: l10n.sidebarTabParameters,
                      tab: StudioSidebarTab.parameters,
                      hasMeasured: hasMeasured,
                      fallbackActiveBg: indicatorBg,
                      fallbackActiveBorder: indicatorBorder,
                      hoverWash: hoverWash,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _buildTabItem(
                      index: 1,
                      icon: Icons.edit_note_outlined,
                      activeIcon: Icons.edit_note_rounded,
                      label: l10n.tabPrompts,
                      tooltip: l10n.tabPrompts,
                      tab: StudioSidebarTab.prompts,
                      hasMeasured: hasMeasured,
                      fallbackActiveBg: indicatorBg,
                      fallbackActiveBorder: indicatorBorder,
                      hoverWash: hoverWash,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _buildTabItem(
                      index: 2,
                      key: const Key('sidebar_tab_reference'),
                      icon: Icons.style_outlined,
                      activeIcon: Icons.style_rounded,
                      label: l10n.sidebarTabReference,
                      tooltip: l10n.tabReference,
                      tab: StudioSidebarTab.reference,
                      showBadgeDot:
                          !widget.viewModel.isComfyUiMode &&
                          widget.viewModel.workbench.hasActiveReferenceGuide,
                      hasMeasured: hasMeasured,
                      fallbackActiveBg: indicatorBg,
                      fallbackActiveBorder: indicatorBorder,
                      hoverWash: hoverWash,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _buildTabItem(
                      index: 3,
                      icon: Icons.auto_fix_high_outlined,
                      activeIcon: Icons.auto_fix_high_rounded,
                      label: l10n.sidebarTabInpaint,
                      tooltip: l10n.sidebarTabInpaint,
                      tab: StudioSidebarTab.inpaint,
                      showBadgeDot:
                          widget.viewModel.inpaint.isExecutingInpaint ||
                          widget.viewModel.inpaint.isExecutingAiEdit,
                      hasMeasured: hasMeasured,
                      fallbackActiveBg: indicatorBg,
                      fallbackActiveBorder: indicatorBorder,
                      hoverWash: hoverWash,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _buildTabItem(
                      index: 4,
                      icon: Icons.collections_bookmark_outlined,
                      activeIcon: Icons.collections_bookmark_rounded,
                      label: l10n.tabLibrary,
                      tooltip: l10n.tabLibrary,
                      tab: StudioSidebarTab.library,
                      hasMeasured: hasMeasured,
                      fallbackActiveBg: indicatorBg,
                      fallbackActiveBorder: indicatorBorder,
                      hoverWash: hoverWash,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const Spacer(),

        // 底部全局工具纯图标入口 (通知 / 云同步 / 设置)
        Center(
          child: Builder(
            builder: (buttonContext) => _buildUtilityIcon(
              key: const Key('sidebar_notifications_button'),
              icon: Icons.notifications_none_rounded,
              tooltip: l10n.notificationsTooltip,
              semanticsLabel: l10n.notifications,
              showBadgeDot: widget.viewModel.unreadNotificationCount > 0,
              badgeColor: colors.error,
              onPressed: () => NotificationCenterPopover.show(
                buttonContext,
                viewModel: widget.viewModel,
                preferAbove: true,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),

        // 全局云同步快捷入口 (局部监听 cloudSyncNotifier，不触发整棵侧栏外重建)
        Center(
          child: ListenableBuilder(
            listenable: widget.viewModel.cloudSyncNotifier,
            builder: (context, _) {
              final ctrl = widget.viewModel.cloudSync;
              final hasError =
                  ctrl.lastSyncError != null && ctrl.lastSyncError!.isNotEmpty;
              final hasConflicts = ctrl.hasPendingConflicts;
              final tooltip = ctrl.isSyncing
                  ? (ctrl.syncStage ?? l10n.librarySyncingLabel)
                  : hasError
                  ? l10n.librarySyncStatusError
                  : hasConflicts
                  ? l10n.cloudSyncDiffFilterConflict(ctrl.pendingConflictCount)
                  : l10n.cloudSyncSidebarTooltip;
              return _buildUtilityIcon(
                key: const Key('sidebar_cloud_sync_button'),
                icon: ctrl.isSyncing
                    ? Icons.sync_rounded
                    : Icons.cloud_sync_outlined,
                tooltip: tooltip,
                semanticsLabel: l10n.cloudSyncSidebarLabel,
                showBadgeDot: ctrl.isSyncing || hasError || hasConflicts,
                badgeColor: hasError
                    ? colors.error
                    : hasConflicts
                    ? colors.warning
                    : colors.primary,
                onPressed: () => CloudSyncQuickDialog.show(
                  context,
                  viewModel: widget.viewModel,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xs),

        // 底部全局设置按钮 (弹窗形式打开)
        Center(
          child: _buildUtilityIcon(
            key: const Key('sidebar_settings_button'),
            icon: Icons.settings_outlined,
            tooltip: l10n.sidebarSettingsTooltip,
            semanticsLabel: l10n.settings,
            onPressed: () => SettingsDialog.show(context, widget.viewModel),
          ),
        ),
      ],
    );

    if (widget.connectedToCard) {
      return Material(
        type: MaterialType.transparency,
        child: IntrinsicWidth(
          child: Container(
            constraints: const BoxConstraints(minWidth: 62),
            margin: const EdgeInsets.fromLTRB(8, 8, 0, 8),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(
              color: colors.cardBackground,
              shape: StudioPanelShapeBorder(
                outerSide: BorderSide(color: colors.borderDefault),
                rightDividerSide: BorderSide(color: colors.borderSubtle),
                radius: AppRadius.lg,
                roundLeft: true,
                roundRight: false,
              ),
            ),
            child: railColumn,
          ),
        ),
      );
    }

    // 方案 C 默认形态：彻底去壳，直接融入 canvasBackground 暖纸/暗灰画布底
    // 外层左侧留白 8px，与右侧工作台/词库卡片的 8px 外边距完全对称；内容区独立保底 52px 宽
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.sm,
          0,
          AppSpacing.sm,
        ),
        child: IntrinsicWidth(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: _railMinContentWidth),
            child: railColumn,
          ),
        ),
      ),
    );
  }

  Widget _buildTabItem({
    required int index,
    Key? key,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required String tooltip,
    required StudioSidebarTab tab,
    bool showBadgeDot = false,
    required bool hasMeasured,
    required Color fallbackActiveBg,
    required Color fallbackActiveBorder,
    required Color hoverWash,
  }) {
    final colors = context.colors;
    final isSelected = widget.activeTab == tab;

    final navTile = AppNavTile(
      key: key,
      axis: Axis.vertical,
      icon: isSelected ? activeIcon : icon,
      title: label,
      isSelected: isSelected,
      activeColor: colors.textPrimary,
      activeIconColor: colors.primary,
      activeBackgroundColor: hasMeasured
          ? Colors.transparent
          : fallbackActiveBg,
      activeBorderColor: hasMeasured
          ? Colors.transparent
          : fallbackActiveBorder,
      hoverBackgroundColor: hoverWash,
      radius: _itemRadius,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      enableSplash: false,
      onTap: () => widget.onTabChanged(tab),
    );

    return KeyedSubtree(
      key: _tabKeys[index],
      child: Semantics(
        container: true,
        button: true,
        selected: isSelected,
        child: Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.passthrough,
            children: [
              navTile,
              if (showBadgeDot)
                Positioned(
                  top: 5,
                  right: 7,
                  child: IgnorePointer(
                    child: ExcludeSemantics(child: const StudioBadgePopDot()),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUtilityIcon({
    Key? key,
    required IconData icon,
    required String tooltip,
    String? semanticsLabel,
    bool showBadgeDot = false,
    Color? badgeColor,
    required VoidCallback onPressed,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AppIconButton(
          key: key,
          icon: icon,
          variant: AppIconButtonVariant.ghost,
          size: _iconButtonSize,
          iconSize: _iconSize,
          radius: _itemRadius,
          tooltip: tooltip,
          semanticsLabel: semanticsLabel,
          onPressed: onPressed,
        ),
        if (showBadgeDot)
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: StudioBadgePopDot(color: badgeColor),
              ),
            ),
          ),
      ],
    );
  }
}

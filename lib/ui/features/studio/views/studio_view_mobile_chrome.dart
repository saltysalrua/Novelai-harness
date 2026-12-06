part of 'studio_view.dart';

/// 移动端底栏状态指示点 (`03-notification-badge`)
class _BottomBarPopDot extends StatefulWidget {
  const _BottomBarPopDot();

  @override
  State<_BottomBarPopDot> createState() => _BottomBarPopDotState();
}

class _BottomBarPopDotState extends State<_BottomBarPopDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.verySlow,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = 1.0;
      _initialized = true;
    } else if (!_initialized) {
      _initialized = true;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: colors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: colors.cardBackground, width: 1),
      ),
    );
    if (_reduceMotion) return dot;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final v = _controller.value;
        if (v >= 1.0) return child!;
        final slideT = AppMotionCurves.smoothOut
            .transform((v / 0.52).clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
        final popT = AppMotionCurves.bounce.transform(v);
        final fadeT = AppMotionCurves.smoothOut
            .transform((v / 0.80).clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
        return Opacity(
          opacity: fadeT,
          child: Transform.translate(
            offset: Offset(-4.0 * (1.0 - slideT), 6.0 * (1.0 - slideT)),
            child: Transform.scale(scale: popT, child: child),
          ),
        );
      },
      child: dot,
    );
  }
}

/// 移动端 / 窄屏顶部上下文子导航栏：
///
/// - 生图页 (Page 0)：呈现 [参数 | 提示词 | 局部修复] 二级分段切换条；
/// - 画板/助手/词库：呈现当前视图图标与标题 (+ 画板页选中图像时的快捷修复动作)；
/// - 右侧常驻「通知」与「设置」入口，桌面窄屏窗口额外保留窗口拖拽与三键控制。
class _MobileTopBar extends StatefulWidget {
  final int activeIndex;
  final bool isLibraryTab;
  final StudioSidebarTab activeSidebarTab;
  final bool isEditingPositions;
  final bool isEditingWatermarkPosition;
  final bool isAnnotating;
  final bool hasSelectedImage;
  final bool hasActiveReference;
  final int unreadNotificationCount;
  final Listenable cloudSyncNotifier;
  final bool Function() isCloudSyncing;
  final bool Function() hasCloudSyncError;
  final ValueChanged<StudioSidebarTab> onStudioTabSelected;
  final ValueChanged<BuildContext> onOpenNotifications;
  final VoidCallback onOpenCloudSync;
  final VoidCallback onOpenSettings;
  final VoidCallback? onReadImageMetadata;
  final VoidCallback? onQuickInpaint;

  const _MobileTopBar({
    required this.activeIndex,
    required this.isLibraryTab,
    required this.activeSidebarTab,
    required this.isEditingPositions,
    required this.isEditingWatermarkPosition,
    required this.isAnnotating,
    required this.hasSelectedImage,
    this.hasActiveReference = false,
    required this.unreadNotificationCount,
    required this.cloudSyncNotifier,
    required this.isCloudSyncing,
    required this.hasCloudSyncError,
    required this.onStudioTabSelected,
    required this.onOpenNotifications,
    required this.onOpenCloudSync,
    required this.onOpenSettings,
    this.onReadImageMetadata,
    this.onQuickInpaint,
  });

  @override
  State<_MobileTopBar> createState() => _MobileTopBarState();
}

class _MobileTopBarState extends WindowControlsState<_MobileTopBar> {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final height = isDesktopWindow ? 34.0 : 42.0;
    final btnSize = isDesktopWindow ? 26.0 : 32.0;

    return SizedBox(
      key: const ValueKey('mobile_top_bar'),
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.cardBackground,
          border: Border(
            bottom: BorderSide(color: colors.borderDefault, width: 1),
          ),
        ),
        child: buildWindowDragArea(
          child: Row(
            children: [
              Expanded(child: _buildLeadingContext(context, l10n)),

              if (!widget.isLibraryTab &&
                  widget.activeIndex == 1 &&
                  !widget.isEditingPositions &&
                  !widget.isAnnotating &&
                  widget.onReadImageMetadata != null)
                AppIconButton(
                  key: const Key('mobile_topbar_read_metadata_button'),
                  icon: Icons.image_search_outlined,
                  variant: AppIconButtonVariant.ghost,
                  size: btnSize,
                  tooltip: l10n.canvasActionReadMetadata,
                  onPressed: widget.onReadImageMetadata,
                ),

              if (!widget.isLibraryTab &&
                  widget.activeIndex == 1 &&
                  !widget.isEditingPositions &&
                  !widget.isAnnotating &&
                  widget.hasSelectedImage &&
                  widget.onQuickInpaint != null)
                AppIconButton(
                  key: const Key('mobile_topbar_inpaint_button'),
                  icon: Icons.auto_fix_high_outlined,
                  variant: AppIconButtonVariant.ghost,
                  size: btnSize,
                  tooltip: l10n.canvasActionSendToInpaint,
                  onPressed: widget.onQuickInpaint,
                ),

              Stack(
                clipBehavior: Clip.none,
                children: [
                  Builder(
                    builder: (buttonContext) => AppIconButton(
                      key: const Key('mobile_nav_notifications'),
                      icon: Icons.notifications_none_rounded,
                      variant: AppIconButtonVariant.ghost,
                      size: btnSize,
                      tooltip: l10n.notificationsTooltip,
                      onPressed: () =>
                          widget.onOpenNotifications(buttonContext),
                    ),
                  ),
                  if (widget.unreadNotificationCount > 0)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: IgnorePointer(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.error,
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

              ListenableBuilder(
                listenable: widget.cloudSyncNotifier,
                builder: (context, _) {
                  final syncing = widget.isCloudSyncing();
                  final hasError = widget.hasCloudSyncError();
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AppIconButton(
                        key: const Key('mobile_nav_cloud_sync'),
                        icon: syncing
                            ? Icons.sync_rounded
                            : Icons.cloud_sync_outlined,
                        variant: AppIconButtonVariant.ghost,
                        size: btnSize,
                        tooltip: l10n.cloudSyncSidebarTooltip,
                        onPressed: widget.onOpenCloudSync,
                      ),
                      if (syncing || hasError)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IgnorePointer(
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: hasError
                                    ? colors.error
                                    : colors.primary,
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
                  );
                },
              ),

              Padding(
                padding: EdgeInsets.only(
                  right: showCustomWindowControls ? 2 : 6,
                ),
                child: AppIconButton(
                  key: const Key('mobile_nav_settings'),
                  icon: Icons.settings_outlined,
                  variant: AppIconButtonVariant.ghost,
                  size: btnSize,
                  tooltip: l10n.settings,
                  onPressed: widget.onOpenSettings,
                ),
              ),

              if (showCustomWindowControls) ...[
                AppWindowButton(
                  icon: Icons.remove,
                  iconSize: 11,
                  height: height,
                  width: 24,
                  tooltip: l10n.windowMinimize,
                  onPressed: minimizeWindow,
                ),
                AppWindowButton(
                  icon: windowIsMaximized
                      ? Icons.filter_none_rounded
                      : Icons.crop_square_rounded,
                  iconSize: windowIsMaximized ? 10 : 11,
                  height: height,
                  width: 24,
                  tooltip: windowIsMaximized
                      ? l10n.windowRestore
                      : l10n.windowMaximize,
                  onPressed: toggleMaximizeWindow,
                ),
                AppWindowButton(
                  icon: Icons.close_rounded,
                  iconSize: 12,
                  height: height,
                  width: 24,
                  tooltip: l10n.close,
                  isClose: true,
                  onPressed: closeAppWindow,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeadingContext(BuildContext context, AppLocalizations l10n) {
    final colors = context.colors;

    if (!widget.isLibraryTab && widget.activeIndex == 0) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final available = (constraints.maxWidth - 16).clamp(
            0.0,
            double.infinity,
          );
          // 四项并排时按可用宽自适应：
          // - >= 320px：图标 + 完整文字；
          // - 190~319px：隐藏图标让位文字，避免窄屏把中文/英文标签挤没；
          // - < 190px：自动退化为横向轻滑，杜绝零宽裁剪。
          final showIcons = available >= 320;
          final useScrollable = available < 190;

          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: isDesktopWindow ? 3 : 5,
            ),
            child: AppSegmentedCardBar<StudioSidebarTab>(
              items: [
                AppSegmentedItem(
                  key: const Key('mobile_nav_parameters'),
                  value: StudioSidebarTab.parameters,
                  icon: showIcons ? Icons.tune_outlined : null,
                  label: l10n.sidebarTabParameters,
                  tooltip: l10n.tabParameters,
                ),
                AppSegmentedItem(
                  key: const Key('mobile_nav_prompts'),
                  value: StudioSidebarTab.prompts,
                  icon: showIcons ? Icons.edit_note_outlined : null,
                  label: l10n.tabPrompts,
                  tooltip: l10n.tabPrompts,
                ),
                AppSegmentedItem(
                  key: const Key('mobile_nav_reference'),
                  value: StudioSidebarTab.reference,
                  icon: showIcons ? Icons.style_outlined : null,
                  label: l10n.sidebarTabReference,
                  tooltip: l10n.tabReference,
                  badge: widget.hasActiveReference,
                ),
                AppSegmentedItem(
                  key: const Key('mobile_nav_inpaint'),
                  value: StudioSidebarTab.inpaint,
                  icon: showIcons ? Icons.auto_fix_high_outlined : null,
                  label: l10n.sidebarTabInpaint,
                  tooltip: l10n.tabInpaint,
                ),
              ],
              selectedValue: widget.activeSidebarTab,
              expand: !useScrollable,
              scrollable: useScrollable,
              spacing: 2,
              trackPadding: const EdgeInsets.all(2),
              itemPadding: EdgeInsets.symmetric(
                horizontal: showIcons ? 6 : 4,
                vertical: isDesktopWindow ? 1 : 3,
              ),
              fontSize: isDesktopWindow ? 11.5 : 12.0,
              iconSize: isDesktopWindow ? 13 : 14,
              highlightSelectedIcon: true,
              onValueChanged: widget.onStudioTabSelected,
            ),
          );
        },
      );
    }

    IconData icon;
    String title;
    String? modeBadge;
    if (widget.isLibraryTab) {
      icon = Icons.collections_bookmark_outlined;
      title = l10n.tabLibrary;
    } else if (widget.activeIndex == 1) {
      title = l10n.mobileTabCanvas;
      if (widget.isAnnotating) {
        icon = Icons.draw_rounded;
        modeBadge = l10n.canvasAnnotate;
      } else if (widget.isEditingWatermarkPosition) {
        icon = Icons.open_with_rounded;
        modeBadge = l10n.watermarkPositionTitle;
      } else if (widget.isEditingPositions) {
        icon = Icons.open_with_rounded;
        modeBadge = l10n.charPromptCanvasEdit;
      } else {
        icon = Icons.palette_outlined;
      }
    } else {
      icon = Icons.chat_bubble_outline_rounded;
      title = l10n.mobileTabChat;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: colors.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (modeBadge != null) ...[
            const SizedBox(width: 8),
            AppBadge.pill(
              label: modeBadge,
              variant: AppBadgeVariant.primary,
              fontSize: 10,
            ),
          ],
        ],
      ),
    );
  }
}

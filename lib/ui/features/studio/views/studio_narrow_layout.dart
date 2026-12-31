import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_keep_alive_page.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameter_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_view.dart';

/// 移动端 / 窄屏 3-Shape 双舞台架构 (宽度 < wideLayoutMinWidth)：
/// 1. 水平 2 页全出血 PageView (Stage A 画布瀑布流 ↔ Stage B AI 助手)；
/// 2. 底部极简双圆点指示器；
/// 3. 三个全屏覆盖子视图 (创作页、独立局部修复页、全屏词库) 保活挂载不丢失滚动与输入。
class StudioNarrowLayout extends StatelessWidget {
  final StudioViewModel viewModel;
  final PageController mobilePageController;
  final ValueNotifier<int> mobilePageIndexNotifier;
  final GlobalKey<AgentChatCardState> chatCardKey;
  final GlobalKey<MobileUnifiedInpaintWorkspaceState> mobileInpaintKey;
  final bool isLibraryTab;
  final bool isMobileComposerOpen;
  final bool hasMountedMobileComposer;
  final StudioSidebarTab mobileComposerTab;
  final bool isChatTextSelected;
  final Widget stageATopBar;
  final Widget stageIndicator;
  final Widget composerHeader;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenCloudSyncSettings;
  final ValueChanged<int> onMobilePageSettled;
  final VoidCallback onOpenMobileInpaintFromStage;
  final ValueChanged<StudioSidebarTab?> onOpenMobileComposer;
  final VoidCallback onEscape;
  final VoidCallback onChatOverlayViewChanged;
  final ValueChanged<bool> onChatSelectionActiveChanged;
  final VoidCallback onExitInpaintFromNarrow;
  final VoidCallback onLibrarySentToChat;
  final VoidCallback onCloseMobileLibrary;

  const StudioNarrowLayout({
    super.key,
    required this.viewModel,
    required this.mobilePageController,
    required this.mobilePageIndexNotifier,
    required this.chatCardKey,
    required this.mobileInpaintKey,
    required this.isLibraryTab,
    required this.isMobileComposerOpen,
    required this.hasMountedMobileComposer,
    required this.mobileComposerTab,
    required this.isChatTextSelected,
    required this.stageATopBar,
    required this.stageIndicator,
    required this.composerHeader,
    required this.onOpenSettings,
    required this.onOpenCloudSyncSettings,
    required this.onMobilePageSettled,
    required this.onOpenMobileInpaintFromStage,
    required this.onOpenMobileComposer,
    required this.onEscape,
    required this.onChatOverlayViewChanged,
    required this.onChatSelectionActiveChanged,
    required this.onExitInpaintFromNarrow,
    required this.onLibrarySentToChat,
    required this.onCloseMobileLibrary,
  });

  @override
  Widget build(BuildContext context) {
    final mobilePageIndex = mobilePageIndexNotifier.value;
    final isEditingPositions =
        viewModel.workbench.isEditingCharacterPositions ||
        viewModel.canvas.isEditingWatermarkPosition;
    final isAnnotating = viewModel.board.isAnnotatingImage;
    final isInpaintOverlay =
        !isLibraryTab &&
        viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint &&
        !isEditingPositions;
    final showComposerOverlay =
        !isLibraryTab && !isInpaintOverlay && isMobileComposerOpen;
    final hasAnyFullOverlay =
        isLibraryTab || isInpaintOverlay || showComposerOverlay;
    final isMobileHistoryOpen =
        mobilePageIndex == 0 && viewModel.layout.canvasHistoryOpen;
    final isChatOverlayOpen =
        mobilePageIndex == 1 &&
        (chatCardKey.currentState?.hasOverlayView ?? false);
    final lockHorizontalPageSwipe =
        hasAnyFullOverlay ||
        isAnnotating ||
        isMobileHistoryOpen ||
        isChatOverlayOpen ||
        (isChatTextSelected && mobilePageIndex == 1) ||
        (isEditingPositions && mobilePageIndex == 0);
    final showStageChrome =
        !isAnnotating &&
        !isEditingPositions &&
        !isMobileHistoryOpen &&
        !isChatOverlayOpen;

    final showDesktopTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Windows/Linux 窄屏桌面窗口统一复用 CustomTitleBar，背景色随双舞台/覆盖层实时无缝融合；
        // Android/iOS/macOS 零占用，保持移动端 100% 全出血。
        if (showDesktopTitleBar)
          AnimatedBuilder(
            animation: mobilePageController,
            builder: (context, _) {
              final colors = context.colors;
              final Color bgColor;
              if (hasAnyFullOverlay) {
                bgColor = colors.canvasBackground;
              } else {
                final page = mobilePageController.positions.length == 1
                    ? (mobilePageController.page ?? mobilePageIndex.toDouble())
                    : mobilePageIndex.toDouble();
                bgColor = Color.lerp(
                  colors.canvasBackground,
                  colors.cardBackground,
                  page.clamp(0.0, 1.0),
                )!;
              }
              return CustomTitleBar(
                backgroundColor: bgColor,
                onCloseWindow: viewModel.closeWindow,
              );
            },
          ),

        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. 底层双舞台全出血 PageView (Stage A 画布瀑布流 ↔ Stage B AI 助手)
              Visibility(
                visible: !hasAnyFullOverlay,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                maintainInteractivity: false,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollEndNotification &&
                        notification.depth == 0) {
                      final settled = mobilePageController.page?.round() ?? 0;
                      onMobilePageSettled(settled);
                    }
                    return false;
                  },
                  child: PageView(
                    controller: mobilePageController,
                    onPageChanged: onMobilePageSettled,
                    physics: lockHorizontalPageSwipe
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(
                            parent: PageScrollPhysics(),
                          ),
                    children: [
                      // Stage A (Page 0): 全出血画布瀑布流 + 顶部无背景毛玻璃胶囊
                      RepaintBoundary(
                        child: AppKeepAlivePage(
                          active: !hasAnyFullOverlay,
                          pageIndexListenable: mobilePageIndexNotifier,
                          pageController: mobilePageController,
                          pageIndex: 0,
                          child: ImageCanvasCard(
                            compact: true,
                            viewModel: viewModel,
                            onSentToInpaint: onOpenMobileInpaintFromStage,
                            activeComposerTab: mobileComposerTab,
                            onOpenComposer: onOpenMobileComposer,
                            topOverlay: SafeArea(
                              bottom: false,
                              child: stageATopBar,
                            ),
                          ),
                        ),
                      ),

                      // Stage B (Page 1): 全出血 AI 助手
                      RepaintBoundary(
                        child: AppKeepAlivePage(
                          active: !hasAnyFullOverlay,
                          pageIndexListenable: mobilePageIndexNotifier,
                          pageController: mobilePageController,
                          pageIndex: 1,
                          child: KeyedSubtree(
                            key: const ValueKey<String>('narrow_page_chat'),
                            child: AgentChatCard(
                              key: chatCardKey,
                              compact: true,
                              viewModel: viewModel,
                              onEscape: onEscape,
                              onOverlayViewChanged: onChatOverlayViewChanged,
                              onSelectionActiveChanged:
                                  onChatSelectionActiveChanged,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. 底部双圆点舞台指示器 (软键盘展开/批注/覆盖层时自动让出)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Builder(
                  builder: (dotContext) {
                    final isVisible =
                        !hasAnyFullOverlay &&
                        showStageChrome &&
                        MediaQuery.viewInsetsOf(dotContext).bottom <= 0;
                    return IgnorePointer(
                      ignoring: !isVisible,
                      child: AppPanelReveal(
                        visible: isVisible,
                        animateSize: false,
                        openDuration: AppMotionDurations.fast,
                        closeDuration: AppMotionDurations.quick,
                        slideOffset: AppMotionDistances.base,
                        enableBlur: false,
                        child: SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xs,
                            ),
                            child: Center(child: stageIndicator),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // 3. 覆盖层 A：移动端全屏创作页 (首次打开后永久保活，保留提示词/参数/参考滚动与输入)
              if (hasMountedMobileComposer)
                IgnorePointer(
                  ignoring: !showComposerOverlay,
                  child: AppPanelReveal(
                    visible: showComposerOverlay,
                    animateSize: false,
                    maintainState: true,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.medium,
                    enableBlur: false,
                    child: ColoredBox(
                      color: context.colors.canvasBackground,
                      child: SafeArea(
                        bottom: false,
                        child: AppScrollGlassTracker(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ParameterCard(
                                compact: true,
                                topContentInset: 54,
                                viewModel: viewModel,
                                activeTab: mobileComposerTab,
                                onExitInpaint: onExitInpaintFromNarrow,
                              ),
                              Positioned.fill(
                                child: AppFloatingHeaderScrim(
                                  scrimHeight: 68,
                                  scrimColor: context.colors.canvasBackground,
                                  smooth: true,
                                  useSafeArea: false,
                                  header: composerHeader,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 4. 覆盖层 B：独立局部修复沉浸页 (全出血画板 + 悬浮毛玻璃工具坞 + 浮层参数抽屉)
              IgnorePointer(
                ignoring: !isInpaintOverlay,
                child: AppPanelReveal(
                  visible: isInpaintOverlay,
                  animateSize: false,
                  maintainState: isInpaintOverlay,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.medium,
                  enableBlur: false,
                  child: ColoredBox(
                    key: const ValueKey('mobile_inpaint_overlay'),
                    color: context.colors.canvasBackground,
                    child: MobileUnifiedInpaintWorkspace(
                      key: mobileInpaintKey,
                      viewModel: viewModel,
                      onExitInpaint: onExitInpaintFromNarrow,
                    ),
                  ),
                ),
              ),

              // 5. 覆盖层 C：全屏词库管理器 (紧凑两行融合顶栏 + 瀑布流画廊)
              IgnorePointer(
                ignoring: !isLibraryTab,
                child: AppPanelReveal(
                  visible: isLibraryTab,
                  animateSize: false,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.medium,
                  enableBlur: false,
                  child: ColoredBox(
                    color: context.colors.canvasBackground,
                    child: SafeArea(
                      bottom: false,
                      child: PromptLibraryView(
                        compact: true,
                        viewModel: viewModel,
                        onSentToChat: onLibrarySentToChat,
                        onClose: onCloseMobileLibrary,
                        onOpenSettings: onOpenSettings,
                        onOpenCloudSyncSettings: onOpenCloudSyncSettings,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

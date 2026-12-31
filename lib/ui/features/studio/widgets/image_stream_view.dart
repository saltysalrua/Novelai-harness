import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_position_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';

part 'canvas/image_stream_cards.dart';

/// 瀑布流卡片之间的固定分隔高度 (上下各 20px padding + 8px 圆点)
const double kCanvasStreamSeparatorExtent = 48.0;

/// 依据图片纵横比与画板约束计算卡片在瀑布流中的精确高度 (含上下各 2px 边框)
double canvasStreamCardHeight(
  NaiGenerationParams params,
  double maxCardWidth,
  double maxCardHeight,
) {
  final aspect = imageAspectRatioOf(params);
  if (aspect <= 0) return 400.0;
  const borderThickness = 4.0; // _canvasCardDecoration 上下各 2px border
  final innerWidth = math.max(0.0, maxCardWidth - borderThickness);
  final naturalHeight = innerWidth / aspect + borderThickness;
  return naturalHeight.clamp(0.0, maxCardHeight);
}

/// 让某张卡片在视口中垂直居中所需的上下内边距
double canvasStreamCenteringPadding(
  double viewportHeight,
  NaiGenerationParams params,
  double maxCardWidth,
  double maxCardHeight,
) {
  final cardHeight = canvasStreamCardHeight(
    params,
    maxCardWidth,
    maxCardHeight,
  );
  return ((viewportHeight - cardHeight) / 2).clamp(
    24.0,
    (viewportHeight / 2).clamp(24.0, 500.0),
  );
}

/// 画板垂直图像流的滚动协调器：
/// 持有滚动控制器与每张图的锚点 Key，供图像流、历史侧边栏与浮动横幅共同驱动滚动定位。
class CanvasStreamController {
  final ScrollController scrollController = SmoothWheelScrollController();
  final GlobalKey generatingCardKey = GlobalKey();
  final Map<String, GlobalKey> _itemKeys = {};

  StudioViewModel? _viewModel;
  double _viewportHeight = 0;
  double _maxCardWidth = 0;
  double _maxCardHeight = 0;
  bool _compact = false;
  double _compactTopReserve = 66.0;
  double _compactBottomReserve = 154.0;
  int _anchorEpoch = 0;

  /// 是否正在程序化调整滚动锚点 (期间暂停"居中图自动选中"检测)
  bool isAdjustingAnchor = false;

  GlobalKey keyFor(String id) => _itemKeys.putIfAbsent(id, GlobalKey.new);

  void pruneKeys(Set<String> validIds) {
    if (_itemKeys.isEmpty) return;
    _itemKeys.removeWhere((id, _) => !validIds.contains(id));
  }

  /// 同步当前视口与卡片布局约束，供跳转定位与卡片列表共享单一高度事实源
  void attachLayout({
    required StudioViewModel viewModel,
    required double viewportHeight,
    required double maxCardWidth,
    required double maxCardHeight,
    required bool compact,
    double compactTopReserve = 66.0,
    double compactBottomReserve = 154.0,
  }) {
    _viewModel = viewModel;
    _viewportHeight = viewportHeight;
    _maxCardWidth = maxCardWidth;
    _maxCardHeight = maxCardHeight;
    _compact = compact;
    _compactTopReserve = compactTopReserve;
    _compactBottomReserve = compactBottomReserve;
  }

  /// 基于所有历史图真实宽高比计算目标卡片居中的精确滚动偏移
  double? computeCenterOffsetForImage(
    String imageId, {
    int? fallbackGalleryIndex,
  }) {
    final vm = _viewModel;
    if (vm == null || _viewportHeight <= 0 || _maxCardWidth <= 0) return null;
    final gallery = vm.canvas.gallery;
    if (gallery.isEmpty) return null;

    var galleryIndex = gallery.indexWhere((item) => item.id == imageId);
    if (galleryIndex < 0) {
      if (fallbackGalleryIndex != null &&
          fallbackGalleryIndex >= 0 &&
          fallbackGalleryIndex < gallery.length) {
        galleryIndex = fallbackGalleryIndex;
      } else {
        return null;
      }
    }

    final isGenerating = vm.isGenerating;
    final selectedImage =
        vm.canvas.selectedImage ?? (gallery.isNotEmpty ? gallery.first : null);
    final isEditingPositions =
        vm.workbench.isEditingCharacterPositions ||
        vm.canvas.isEditingWatermarkPosition;
    final targetAspect = imageAspectRatioOf(vm.params);
    final selectedAspect = selectedImage != null
        ? imageAspectRatioOf(selectedImage.params)
        : 0.0;
    final isAspectMatching =
        selectedImage != null && (targetAspect - selectedAspect).abs() < 0.01;
    final showPositionPlaceholder = isEditingPositions && !isAspectMatching;

    final itemParams = <NaiGenerationParams>[
      if (isGenerating) vm.params,
      if (showPositionPlaceholder) vm.params,
      for (final item in gallery) item.params,
    ];
    final headerCount =
        (isGenerating ? 1 : 0) + (showPositionPlaceholder ? 1 : 0);
    final cardIndex = headerCount + galleryIndex;
    if (cardIndex < 0 || cardIndex >= itemParams.length) return null;
    if (itemParams.length <= 1) return 0.0;

    final calculatedTopPadding = canvasStreamCenteringPadding(
      _viewportHeight,
      itemParams.first,
      _maxCardWidth,
      _maxCardHeight,
    );
    final topPadding = _compact
        ? math.max(_compactTopReserve, calculatedTopPadding)
        : calculatedTopPadding;
    final calculatedBottomPadding = canvasStreamCenteringPadding(
      _viewportHeight,
      itemParams.last,
      _maxCardWidth,
      _maxCardHeight,
    );
    final bottomPadding = _compact
        ? math.max(_compactBottomReserve, calculatedBottomPadding)
        : calculatedBottomPadding;

    var offset = topPadding;
    double? targetCardCenter;
    for (var i = 0; i < itemParams.length; i++) {
      final cardHeight = canvasStreamCardHeight(
        itemParams[i],
        _maxCardWidth,
        _maxCardHeight,
      );
      if (i == cardIndex) {
        targetCardCenter = offset + cardHeight / 2.0;
      }
      offset += cardHeight;
      if (i < itemParams.length - 1) {
        offset += kCanvasStreamSeparatorExtent;
      }
    }
    if (targetCardCenter == null) return null;

    final totalContentHeight = offset + bottomPadding;
    final maxExtent = math.max(0.0, totalContentHeight - _viewportHeight);
    return (targetCardCenter - _viewportHeight / 2.0).clamp(0.0, maxExtent);
  }

  void scrollToTop() {
    if (!scrollController.hasClients) return;
    _animateAnchor(
      AppMotion.scrollTo(
        scrollController,
        0.0,
        duration: AppMotionDurations.medium,
        curve: AppMotionCurves.smoothOut,
      ),
    );
  }

  void scrollToItem(int index, String imageId) {
    if (!scrollController.hasClients) return;
    final targetOffset = computeCenterOffsetForImage(
      imageId,
      fallbackGalleryIndex: index,
    );
    if (targetOffset != null) {
      final epoch = ++_anchorEpoch;
      isAdjustingAnchor = true;
      final pos = scrollController.position;
      final clampedTarget = targetOffset.clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      unawaited(
        AppMotion.scrollTo(
          scrollController,
          clampedTarget,
          duration: AppMotionDurations.medium,
          curve: AppMotionCurves.smoothOut,
        ).whenComplete(() {
          if (_anchorEpoch != epoch) return;
          final ctx = _itemKeys[imageId]?.currentContext;
          if (ctx != null && ctx.mounted && scrollController.hasClients) {
            final renderBox = ctx.findRenderObject() as RenderBox?;
            final scrollRender =
                scrollController.position.context.notificationContext
                        ?.findRenderObject()
                    as RenderBox?;
            if (renderBox != null &&
                renderBox.hasSize &&
                scrollRender != null &&
                scrollRender.hasSize) {
              final itemCenter = renderBox
                  .localToGlobal(Offset(0, renderBox.size.height / 2))
                  .dy;
              final viewportCenter = scrollRender
                  .localToGlobal(Offset(0, scrollRender.size.height / 2))
                  .dy;
              if ((itemCenter - viewportCenter).abs() > 1.0) {
                unawaited(
                  _ensureItemVisible(
                    ctx,
                    duration: Duration.zero,
                    alignment: 0.5,
                  ).whenComplete(() {
                    if (_anchorEpoch == epoch) {
                      isAdjustingAnchor = false;
                    }
                  }),
                );
                return;
              }
            }
          }
          isAdjustingAnchor = false;
        }),
      );
      return;
    }

    final itemContext = _itemKeys[imageId]?.currentContext;
    if (itemContext != null) {
      _animateAnchor(
        _ensureItemVisible(
          itemContext,
          duration: AppMotionDurations.medium,
          curve: AppMotionCurves.smoothOut,
          alignment: 0.5,
        ),
      );
      return;
    }
    // 布局未附着时的兜底：先按估算高度滚到附近，等卡片挂载后再二次居中
    final fallbackOffset = (index * 750.0).clamp(
      0.0,
      scrollController.position.maxScrollExtent,
    );
    final epoch = ++_anchorEpoch;
    isAdjustingAnchor = true;
    unawaited(
      AppMotion.scrollTo(
        scrollController,
        fallbackOffset,
        duration: AppMotionDurations.medium,
        curve: AppMotionCurves.smoothOut,
      ).whenComplete(() {
        if (_anchorEpoch != epoch) return;
        final ctx = _itemKeys[imageId]?.currentContext;
        if (ctx == null || !ctx.mounted) {
          isAdjustingAnchor = false;
          return;
        }
        unawaited(
          _ensureItemVisible(
            ctx,
            duration: AppMotionDurations.fast,
            curve: AppMotionCurves.smoothOut,
            alignment: 0.5,
          ).whenComplete(() {
            if (_anchorEpoch == epoch) {
              isAdjustingAnchor = false;
            }
          }),
        );
      }),
    );
  }

  /// 无动画锚定到指定图 (保持用户正在浏览的历史图视野不动)
  void anchorToItemSilently(String imageId) {
    if (!scrollController.hasClients) return;
    final targetOffset = computeCenterOffsetForImage(imageId);
    if (targetOffset != null) {
      isAdjustingAnchor = true;
      final pos = scrollController.position;
      scrollController.jumpTo(
        targetOffset.clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
      isAdjustingAnchor = false;
      return;
    }
    final itemContext = _itemKeys[imageId]?.currentContext;
    if (itemContext == null) return;
    isAdjustingAnchor = true;
    unawaited(
      _ensureItemVisible(itemContext, duration: Duration.zero, alignment: 0.5),
    );
    isAdjustingAnchor = false;
  }

  /// 只滚动画板自己的纵向视口，不能用 Scrollable.ensureVisible：
  /// 后者会继续滚动祖先 PageView，使窄屏参数页短暂滑入画板。
  Future<void> _ensureItemVisible(
    BuildContext itemContext, {
    Duration duration = Duration.zero,
    Curve curve = AppMotionCurves.smoothOut,
    double alignment = 0.5,
  }) async {
    if (!scrollController.hasClients || !itemContext.mounted) return;
    final target = itemContext.findRenderObject();
    if (target == null || !target.attached) return;
    final storageContext = scrollController.position.context.storageContext;
    await scrollController.position.ensureVisible(
      target,
      duration: AppMotion.resolveDuration(storageContext, duration),
      curve: AppMotion.resolveCurve(storageContext, curve),
      alignment: alignment,
    );
  }

  void _animateAnchor(Future<void> future) {
    final epoch = ++_anchorEpoch;
    isAdjustingAnchor = true;
    unawaited(
      future.whenComplete(() {
        if (_anchorEpoch == epoch) {
          isAdjustingAnchor = false;
        }
      }),
    );
  }

  void dispose() {
    scrollController.dispose();
    _itemKeys.clear();
  }
}

/// 中间核心画板：上下滑动的垂直图像瀑布流
/// (空态/单图自适应居中 / 多图瀑布流 + 生成占位符 + 居中图自动选中)
class ImageStreamView extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasStreamController controller;
  final bool compact;

  const ImageStreamView({
    super.key,
    required this.viewModel,
    required this.controller,
    this.compact = false,
  });

  @override
  State<ImageStreamView> createState() => _ImageStreamViewState();
}

class _ImageStreamViewState extends State<ImageStreamView> {
  int _lastGalleryLength = 0;
  String? _lastFirstImageId;
  bool _lastIsGenerating = false;
  bool _selectionScheduled = false;
  double _lastViewportHeight = 0;
  double _lastMaxCardWidth = 0;
  double _lastMaxCardHeight = 0;
  bool _resizeReanchorScheduled = false;
  bool _pendingReanchorToTop = false;
  String? _pendingReanchorImageId;

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final controller = widget.controller;
    final gallery = viewModel.canvas.gallery;
    final isGenerating = viewModel.isGenerating;
    final selectedImage =
        viewModel.canvas.selectedImage ??
        (gallery.isNotEmpty ? gallery.first : null);

    _handleAutoScrollAnchoring(viewModel, gallery, selectedImage);

    final isEditingPositions =
        viewModel.workbench.isEditingCharacterPositions ||
        viewModel.canvas.isEditingWatermarkPosition;
    final targetAspect = viewModel.params.width / viewModel.params.height;
    final selectedAspect = selectedImage != null
        ? (selectedImage.params.width / selectedImage.params.height)
        : 0.0;
    final isAspectMatching =
        selectedImage != null && (targetAspect - selectedAspect).abs() < 0.01;

    // 当且仅当正在编辑角色/水印位置，且当前选中的图与目标比例不匹配(或画板无图)时展示临时占位符
    final showPositionPlaceholder = isEditingPositions && !isAspectMatching;

    final mediaPadding = MediaQuery.paddingOf(context);
    final compactTopReserve = mediaPadding.top + 66.0;
    final compactBottomReserve = mediaPadding.bottom + 154.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxCardHeight = (constraints.maxHeight - 64).clamp(240.0, 1600.0);
        final rawMaxCardWidth = (constraints.maxWidth - 48).clamp(
          240.0,
          1200.0,
        );
        final listInnerWidth = math.max(0.0, constraints.maxWidth - 40);
        final maxCardWidth = math.min(rawMaxCardWidth, listInnerWidth);

        controller.attachLayout(
          viewModel: viewModel,
          viewportHeight: constraints.maxHeight,
          maxCardWidth: maxCardWidth,
          maxCardHeight: maxCardHeight,
          compact: widget.compact,
          compactTopReserve: compactTopReserve,
          compactBottomReserve: compactBottomReserve,
        );

        final totalItemCount =
            (isGenerating ? 1 : 0) +
            (showPositionPlaceholder ? 1 : 0) +
            gallery.length;
        _handleLayoutResizeReanchor(
          controller: controller,
          viewportHeight: constraints.maxHeight,
          maxCardWidth: maxCardWidth,
          maxCardHeight: maxCardHeight,
          totalItemCount: totalItemCount,
          anchorToTop:
              (isGenerating && viewModel.canvas.isViewingGeneratingPreview) ||
              showPositionPlaceholder,
          selectedImageId: selectedImage?.id,
        );

        final firstCardParams = (isGenerating || showPositionPlaceholder)
            ? viewModel.params
            : (gallery.isNotEmpty ? gallery.first.params : viewModel.params);
        final lastCardParams = gallery.isNotEmpty
            ? gallery.last.params
            : viewModel.params;

        // 精准动态上下内边距：使顶部第一张图与底部最后一张图在视口中能够 100% 垂直居中展示，
        // 移动端全出血瀑布流额外避让顶部与底部毛玻璃悬浮胶囊。
        final calculatedTopPadding = canvasStreamCenteringPadding(
          constraints.maxHeight,
          firstCardParams,
          maxCardWidth,
          maxCardHeight,
        );
        final topPadding = widget.compact
            ? math.max(compactTopReserve, calculatedTopPadding)
            : calculatedTopPadding;
        final calculatedBottomPadding = canvasStreamCenteringPadding(
          constraints.maxHeight,
          lastCardParams,
          maxCardWidth,
          maxCardHeight,
        );
        final bottomPadding = widget.compact
            ? math.max(compactBottomReserve, calculatedBottomPadding)
            : calculatedBottomPadding;

        // 单元素 (首张生成占位符 / 临时位置占位卡片 / 仅一张历史图)：整体居中展示
        if (totalItemCount == 1) {
          final Widget card;
          if (isGenerating) {
            card = CanvasGeneratingCard(
              viewModel: viewModel,
              cardKey: controller.generatingCardKey,
              maxCardWidth: maxCardWidth,
              maxCardHeight: maxCardHeight,
            );
          } else if (showPositionPlaceholder) {
            card = CanvasPositionPlaceholderCard(
              viewModel: viewModel,
              maxCardWidth: maxCardWidth,
              maxCardHeight: maxCardHeight,
            );
          } else {
            card = CanvasImageCard(
              viewModel: viewModel,
              controller: controller,
              item: gallery.first,
              isSelected: true,
              maxCardWidth: maxCardWidth,
              maxCardHeight: maxCardHeight,
              compact: widget.compact,
            );
          }
          final singleTop = widget.compact ? compactTopReserve : 24.0;
          final singleBottom = widget.compact ? compactBottomReserve : 24.0;
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.xl,
              singleTop,
              AppSpacing.xl,
              singleBottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - singleTop - singleBottom)
                    .clamp(0.0, double.infinity),
              ),
              child: Center(child: card),
            ),
          );
        }

        final headerCount =
            (isGenerating ? 1 : 0) + (showPositionPlaceholder ? 1 : 0);
        final totalSliverCount = totalItemCount * 2 - 1;

        NaiGenerationParams cardParamsAt(int cardIndex) {
          if (cardIndex < headerCount) return viewModel.params;
          return gallery[cardIndex - headerCount].params;
        }

        // 多张图片 (或已有图片并在生成新图/展示临时位置卡片)：
        // 使用带精确 itemExtentBuilder 的变高列表，消除混排不同分辨率图片时
        // 懒加载高度估算失真造成的跳转偏移误差。
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // 滚动帧只移动画布；停止后才同步选中图与全局面板。
            // 不逐帧扫描整个历史列表，也不让 notifyListeners 打断滑行。
            if (notification.depth == 0 &&
                !controller.isAdjustingAnchor &&
                notification is ScrollEndNotification) {
              _scheduleActiveImageSelection();
            }
            return false;
          },
          child: ListView.builder(
            controller: controller.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            scrollCacheExtent: rendering.ScrollCacheExtent.pixels(
              widget.compact ? 360 : 1200,
            ),
            addAutomaticKeepAlives: false,
            padding: EdgeInsets.only(
              left: AppSpacing.xl,
              right: AppSpacing.xl,
              top: topPadding,
              bottom: bottomPadding,
            ),
            itemCount: totalSliverCount,
            itemExtentBuilder: (sliverIndex, _) {
              if (sliverIndex < 0 || sliverIndex >= totalSliverCount) {
                return null;
              }
              if (sliverIndex.isOdd) return kCanvasStreamSeparatorExtent;
              final cardIndex = sliverIndex ~/ 2;
              return canvasStreamCardHeight(
                cardParamsAt(cardIndex),
                maxCardWidth,
                maxCardHeight,
              );
            },
            itemBuilder: (context, sliverIndex) {
              if (sliverIndex.isOdd) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.colors.textMuted.withValues(
                          alpha: AppOpacity.borderSubtle,
                        ),
                      ),
                    ),
                  ),
                );
              }
              var adjustedIndex = sliverIndex ~/ 2;
              if (isGenerating) {
                if (adjustedIndex == 0) {
                  return CanvasGeneratingCard(
                    viewModel: viewModel,
                    cardKey: controller.generatingCardKey,
                    maxCardWidth: maxCardWidth,
                    maxCardHeight: maxCardHeight,
                  );
                }
                adjustedIndex -= 1;
              }
              if (showPositionPlaceholder) {
                if (adjustedIndex == 0) {
                  return CanvasPositionPlaceholderCard(
                    viewModel: viewModel,
                    maxCardWidth: maxCardWidth,
                    maxCardHeight: maxCardHeight,
                  );
                }
                adjustedIndex -= 1;
              }
              final item = gallery[adjustedIndex];
              final isSelectingGenerating =
                  isGenerating && viewModel.canvas.isViewingGeneratingPreview;
              final isSelected =
                  !isSelectingGenerating &&
                  !showPositionPlaceholder &&
                  selectedImage?.id == item.id;
              return CanvasImageCard(
                viewModel: viewModel,
                controller: controller,
                item: item,
                isSelected: isSelected,
                maxCardWidth: maxCardWidth,
                maxCardHeight: maxCardHeight,
                compact: widget.compact,
              );
            },
          ),
        );
      },
    );
  }

  /// 画板宽度或高度变化（如展开/收起侧边栏、拖动分栏条、缩放窗口）时，
  /// 所有卡片高度按新宽度等比变化；若保持原滚动像素偏移不变，视野会被挤到其他图片。
  /// 此处立即锁住锚定标志并在帧末静默把当前选中图重锚回视口中心。
  void _handleLayoutResizeReanchor({
    required CanvasStreamController controller,
    required double viewportHeight,
    required double maxCardWidth,
    required double maxCardHeight,
    required int totalItemCount,
    required bool anchorToTop,
    required String? selectedImageId,
  }) {
    final hasPrev = _lastMaxCardWidth > 0 && _lastViewportHeight > 0;
    final layoutChanged =
        hasPrev &&
        ((maxCardWidth - _lastMaxCardWidth).abs() > 0.5 ||
            (maxCardHeight - _lastMaxCardHeight).abs() > 0.5 ||
            (viewportHeight - _lastViewportHeight).abs() > 0.5);

    _lastViewportHeight = viewportHeight;
    _lastMaxCardWidth = maxCardWidth;
    _lastMaxCardHeight = maxCardHeight;

    if (!layoutChanged || totalItemCount <= 1) return;
    if (!anchorToTop && selectedImageId == null) return;

    _pendingReanchorToTop = anchorToTop;
    _pendingReanchorImageId = selectedImageId;
    controller.isAdjustingAnchor = true;
    if (_resizeReanchorScheduled) return;
    _resizeReanchorScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resizeReanchorScheduled = false;
      final reanchorTop = _pendingReanchorToTop;
      final targetId = _pendingReanchorImageId;
      _pendingReanchorToTop = false;
      _pendingReanchorImageId = null;
      if (!mounted) {
        controller.isAdjustingAnchor = false;
        return;
      }
      try {
        if (!controller.scrollController.hasClients) return;
        if (reanchorTop) {
          controller.scrollController.jumpTo(0.0);
        } else if (targetId != null) {
          controller.anchorToItemSilently(targetId);
        }
      } finally {
        controller.isAdjustingAnchor = false;
      }
    });
  }

  void _scheduleActiveImageSelection() {
    if (_selectionScheduled) return;
    _selectionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionScheduled = false;
      if (!mounted) return;
      final controller = widget.controller;
      final scroll = controller.scrollController;
      // 连续滚轮重启滑行时也会发出短暂的 ScrollEnd，下一帧确认真正停下。
      if (!scroll.hasClients ||
          scroll.position.isScrollingNotifier.value ||
          controller.isAdjustingAnchor) {
        return;
      }
      _updateActiveVisibleImage(
        widget.viewModel,
        widget.viewModel.canvas.gallery,
      );
    });
  }

  /// 新图插入/生成状态切换时自动调整滚动：
  /// - 查看最新态 -> 平滑滚回顶部看新图或占位符
  /// - 浏览历史态且刚开始生成 -> 静默锚定保持历史图视野不动
  void _handleAutoScrollAnchoring(
    StudioViewModel viewModel,
    List<NaiGeneratedImage> gallery,
    NaiGeneratedImage? selectedImage,
  ) {
    final controller = widget.controller;
    final firstImageId = gallery.firstOrNull?.id;
    final isNewItemPrepend =
        _lastFirstImageId != null &&
        firstImageId != _lastFirstImageId &&
        gallery.length > _lastGalleryLength;
    final isGeneratingChanged = _lastIsGenerating != viewModel.isGenerating;

    if (isGeneratingChanged || isNewItemPrepend) {
      if (isGeneratingChanged && viewModel.isGenerating) {
        if (viewModel.canvas.isViewingGeneratingPreview) {
          // 发起生成且处于最新预览态：平滑滚动到顶部看占位符/流式预览
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) controller.scrollToTop();
          });
        } else if (selectedImage != null) {
          // 用户正在查看历史图且新图刚开始生成：静默无动画锚定保持历史图视野不动
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) controller.anchorToItemSilently(selectedImage.id);
          });
        }
      } else if (isNewItemPrepend) {
        if (viewModel.canvas.isViewingLatest &&
            !viewModel.canvas.isViewingGeneratingPreview) {
          // 新图插入首位且自动聚焦最新图：平滑滚动到顶部看新图
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) controller.scrollToTop();
          });
        } else if (selectedImage != null) {
          // 新图插入首位但用户仍停留在历史图：静默锚定避免视野偏移
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) controller.anchorToItemSilently(selectedImage.id);
          });
        }
      } else if (isGeneratingChanged &&
          !viewModel.isGenerating &&
          selectedImage != null) {
        // 生成结束/中止移除顶部占位卡后，静默重锚到当前选中图，防止视口跳动
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) controller.anchorToItemSilently(selectedImage.id);
        });
      }
    }

    if (gallery.length != _lastGalleryLength ||
        firstImageId != _lastFirstImageId) {
      controller.pruneKeys(gallery.map((item) => item.id).toSet());
    }
    _lastGalleryLength = gallery.length;
    _lastFirstImageId = firstImageId;
    _lastIsGenerating = viewModel.isGenerating;
  }

  /// 滚动停止时把"最接近视口中心"的图选为当前图
  /// (带 60px 滞后死区，避免分界点抖动)
  void _updateActiveVisibleImage(
    StudioViewModel viewModel,
    List<NaiGeneratedImage> gallery,
  ) {
    final controller = widget.controller;
    final isGenerating = viewModel.isGenerating;
    if (controller.isAdjustingAnchor || (gallery.isEmpty && !isGenerating)) {
      return;
    }

    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final viewportHeight = renderBox.size.height;
    final viewportCenterY =
        renderBox.localToGlobal(Offset.zero).dy + viewportHeight / 2;

    final currentViewingGenerating =
        isGenerating && viewModel.canvas.isViewingGeneratingPreview;
    final currentSelected = viewModel.canvas.selectedImage;
    double currentDistance = double.infinity;
    bool closestIsGenerating = false;
    NaiGeneratedImage? closestImage;
    double minDistance = double.infinity;

    if (isGenerating) {
      final genContext = controller.generatingCardKey.currentContext;
      if (genContext != null) {
        final genBox = genContext.findRenderObject() as RenderBox?;
        if (genBox != null && genBox.hasSize) {
          final genCenterY =
              genBox.localToGlobal(Offset.zero).dy + genBox.size.height / 2;
          final distance = (genCenterY - viewportCenterY).abs();
          if (currentViewingGenerating) {
            currentDistance = distance;
          }
          if (distance < minDistance) {
            minDistance = distance;
            closestIsGenerating = true;
            closestImage = null;
          }
        }
      }
    }

    for (final item in gallery) {
      final itemContext = controller.keyFor(item.id).currentContext;
      if (itemContext != null) {
        final itemBox = itemContext.findRenderObject() as RenderBox?;
        if (itemBox != null && itemBox.hasSize) {
          final itemCenterY =
              itemBox.localToGlobal(Offset.zero).dy + itemBox.size.height / 2;
          final distance = (itemCenterY - viewportCenterY).abs();
          if (!currentViewingGenerating && item.id == currentSelected?.id) {
            currentDistance = distance;
          }
          if (distance < minDistance) {
            minDistance = distance;
            closestIsGenerating = false;
            closestImage = item;
          }
        }
      }
    }

    // 滞后死区 (Hysteresis): 新目标必须比当前选中项更靠近中心至少 60px 才切换
    final passesHysteresis =
        currentDistance - minDistance > 60.0 ||
        currentDistance == double.infinity;
    if (!passesHysteresis) return;

    if (closestIsGenerating) {
      if (!currentViewingGenerating) {
        viewModel.canvas.selectGeneratingPreview();
      }
    } else if (closestImage != null &&
        (currentViewingGenerating || closestImage.id != currentSelected?.id)) {
      viewModel.canvas.selectImage(closestImage);
    }
  }
}

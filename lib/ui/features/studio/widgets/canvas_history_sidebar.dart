import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_thumbnail_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/history_thumbnail_slot.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_stream_view.dart';

/// 右上角悬浮毛玻璃历史速览浮岛：2 列真实比例瀑布流缩略图墙，点击快速定位主画布，右键弹出同款菜单。
class CanvasHistorySidebar extends StatefulWidget {
  final StudioViewModel viewModel;
  final NaiGeneratedImage? selectedImage;
  final CanvasStreamController stream;
  final VoidCallback onClose;

  /// 浮岛最大可用高度 (由画布视口动态传入，内容少时自适应贴合，内容多时内部滚动)
  final double maxHeight;

  /// 是否处于窄屏移动端紧凑模式（收紧虚拟化缓冲并降低实时模糊半径以保证满帧展开）
  final bool compact;

  /// 可选展开/收起渐显动画；开启玻璃效果时在内部驱动合成层渐显，
  /// 避免外层 `FadeTransition` 创建离屏 `saveLayer` 隔断 `BackdropFilter` 背景采样导致动画结束闪烁。
  final Animation<double>? revealOpacity;

  const CanvasHistorySidebar({
    super.key,
    required this.viewModel,
    required this.selectedImage,
    required this.stream,
    required this.onClose,
    this.maxHeight = 520.0,
    this.compact = false,
    this.revealOpacity,
  });

  @override
  State<CanvasHistorySidebar> createState() => _CanvasHistorySidebarState();
}

class _HistoryMasonrySlot {
  final int galleryIndex;
  final NaiGeneratedImage? image; // null 表示生成中实时预览占位槽
  final double aspectRatio;
  final double topY;
  final double bottomY;

  const _HistoryMasonrySlot({
    required this.galleryIndex,
    required this.image,
    required this.aspectRatio,
    required this.topY,
    required this.bottomY,
  });
}

class _CanvasHistorySidebarState extends State<CanvasHistorySidebar> {
  static const int _crossAxisCount = 2;
  static const int _virtualizeThreshold = 8;
  static const double _scrollBucketExtent = 200.0;
  static const double _compactPreloadExtent = 180.0;
  static const double _desktopPreloadExtent = 320.0;
  static const double _compactGlassBlurSigma = 10.0;
  static const double _headerHeight = 36.0;
  static const double _gridHorizontalPadding = 10.0;
  static const double _gridTopPadding = 4.0;
  static const double _gridBottomPadding = 10.0;
  static const double _gridSpacing = 8.0;
  static const double _thumbRadius = 10.0;
  static const double _emptyStateHeight = 124.0;

  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final ValueNotifier<bool> _hasScrolledNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> _scrollBucket = ValueNotifier<int>(0);
  bool _didAutoScrollToSelected = false;
  double? _pendingSelectedTopY;
  bool _isVirtualizationActive = false;
  bool _deferThumbDecode = false;

  // 瀑布流布局缓存：仅当画廊内容、选中项、生成态或列宽变化时才重算两列几何
  ({
    List<List<_HistoryMasonrySlot>> columns,
    double contentHeight,
    double? selectedTopY,
  })?
  _cachedLayout;
  List<NaiGeneratedImage>? _cachedGalleryRef;
  int _cachedGalleryLength = -1;
  String? _cachedFirstId;
  String? _cachedLastId;
  bool _cachedIsGenerating = false;
  String? _cachedSelectedId;
  bool _cachedViewingGeneratingPreview = false;
  double _cachedColumnWidth = -1.0;
  double _cachedGeneratingAspect = -1.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
    _attachRevealStatusListener(widget.revealOpacity);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToSelectedIfNeeded();
    });
  }

  @override
  void didUpdateWidget(covariant CanvasHistorySidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.revealOpacity, widget.revealOpacity)) {
      oldWidget.revealOpacity?.removeStatusListener(_onRevealStatusChanged);
      _attachRevealStatusListener(widget.revealOpacity);
    }
  }

  @override
  void dispose() {
    widget.revealOpacity?.removeStatusListener(_onRevealStatusChanged);
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    _hasScrolledNotifier.dispose();
    _scrollBucket.dispose();
    super.dispose();
  }

  void _attachRevealStatusListener(Animation<double>? anim) {
    _deferThumbDecode = anim != null && anim.status == AnimationStatus.forward;
    anim?.addStatusListener(_onRevealStatusChanged);
  }

  void _onRevealStatusChanged(AnimationStatus status) {
    final nextDefer = status == AnimationStatus.forward;
    if (_deferThumbDecode != nextDefer && mounted) {
      setState(() => _deferThumbDecode = nextDefer);
    }
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final scrolled = offset > 2.0;
    if (_hasScrolledNotifier.value != scrolled) {
      _hasScrolledNotifier.value = scrolled;
    }
    if (!_isVirtualizationActive) return;
    final bucket = (offset / _scrollBucketExtent).floor();
    if (_scrollBucket.value != bucket) {
      _scrollBucket.value = bucket;
    }
  }

  void _scrollToSelectedIfNeeded() {
    if (_didAutoScrollToSelected || !_scrollController.hasClients) return;
    _didAutoScrollToSelected = true;

    final topY = _pendingSelectedTopY;
    if (topY == null || topY <= 40.0) return;

    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;

    final targetOffset = (topY - 40.0).clamp(0.0, position.maxScrollExtent);
    if (targetOffset > 0) {
      _scrollController.jumpTo(targetOffset);
    }
  }

  double _computeColumnWidth(double containerWidth) {
    final innerWidth = math.max(
      0.0,
      containerWidth -
          _gridHorizontalPadding * 2 -
          _gridSpacing * (_crossAxisCount - 1),
    );
    return innerWidth / _crossAxisCount;
  }

  /// 按真实宽高比贪心分配到两列瀑布流，精确对齐 AppThumbnailCard 渲染高度
  ({
    List<List<_HistoryMasonrySlot>> columns,
    double contentHeight,
    double? selectedTopY,
  })
  _layoutMasonry({
    required List<NaiGeneratedImage> gallery,
    required bool isGenerating,
    required double columnWidth,
  }) {
    final selectedId = widget.selectedImage?.id;
    final viewingGenerating =
        isGenerating && widget.viewModel.canvas.isViewingGeneratingPreview;
    final firstId = gallery.isNotEmpty ? gallery.first.id : null;
    final lastId = gallery.isNotEmpty ? gallery.last.id : null;
    final generatingAspect = isGenerating
        ? imageAspectRatioOf(widget.viewModel.params)
        : 0.0;
    final cached = _cachedLayout;
    if (cached != null &&
        identical(_cachedGalleryRef, gallery) &&
        _cachedGalleryLength == gallery.length &&
        _cachedFirstId == firstId &&
        _cachedLastId == lastId &&
        _cachedIsGenerating == isGenerating &&
        _cachedSelectedId == selectedId &&
        _cachedViewingGeneratingPreview == viewingGenerating &&
        (_cachedColumnWidth - columnWidth).abs() < 0.01 &&
        (_cachedGeneratingAspect - generatingAspect).abs() < 0.001) {
      return cached;
    }

    final columns = List<List<_HistoryMasonrySlot>>.generate(
      _crossAxisCount,
      (_) => <_HistoryMasonrySlot>[],
      growable: false,
    );
    final colHeights = List<double>.filled(_crossAxisCount, 0.0);
    final selectingGenerating = viewingGenerating;
    double? selectedTopY;

    void placeItem({
      required int galleryIndex,
      required NaiGeneratedImage? image,
      required double aspectRatio,
      required bool isSelected,
    }) {
      var targetCol = 0;
      for (var c = 1; c < _crossAxisCount; c++) {
        if (colHeights[c] < colHeights[targetCol]) {
          targetCol = c;
        }
      }
      final clampedAspect = aspectRatio.clamp(0.5, 2.0);
      final innerWidth = math.max(0.0, columnWidth - 2.0);
      final cardHeight = innerWidth / clampedAspect + 2.0;
      final topY = colHeights[targetCol];
      final bottomY = topY + cardHeight;
      columns[targetCol].add(
        _HistoryMasonrySlot(
          galleryIndex: galleryIndex,
          image: image,
          aspectRatio: clampedAspect,
          topY: topY,
          bottomY: bottomY,
        ),
      );
      if (isSelected) {
        selectedTopY = topY;
      }
      colHeights[targetCol] = bottomY + _gridSpacing;
    }

    if (isGenerating) {
      placeItem(
        galleryIndex: -1,
        image: null,
        aspectRatio: imageAspectRatioOf(widget.viewModel.params),
        isSelected: selectingGenerating,
      );
    }

    for (var i = 0; i < gallery.length; i++) {
      final item = gallery[i];
      final isSelected =
          !selectingGenerating && selectedId != null && selectedId == item.id;
      placeItem(
        galleryIndex: i,
        image: item,
        aspectRatio: imageAspectRatioOf(item.params),
        isSelected: isSelected,
      );
    }

    double maxColHeight = 0.0;
    for (final col in columns) {
      if (col.isNotEmpty && col.last.bottomY > maxColHeight) {
        maxColHeight = col.last.bottomY;
      }
    }

    final result = (
      columns: columns,
      contentHeight: maxColHeight,
      selectedTopY: selectedTopY,
    );
    _cachedLayout = result;
    _cachedGalleryRef = gallery;
    _cachedGalleryLength = gallery.length;
    _cachedFirstId = firstId;
    _cachedLastId = lastId;
    _cachedIsGenerating = isGenerating;
    _cachedSelectedId = selectedId;
    _cachedViewingGeneratingPreview = viewingGenerating;
    _cachedColumnWidth = columnWidth;
    _cachedGeneratingAspect = generatingAspect;
    return result;
  }

  Widget _buildSlotWidget(
    _HistoryMasonrySlot slot, {
    required bool isGenerating,
    required int galleryLength,
  }) {
    final item = slot.image;
    if (item == null) {
      return _GeneratingHistoryThumb(
        key: const ValueKey<String>('__generating__'),
        viewModel: widget.viewModel,
        stream: widget.stream,
        aspectRatio: slot.aspectRatio,
        radius: _thumbRadius,
      );
    }
    final isSelected =
        !(isGenerating && widget.viewModel.canvas.isViewingGeneratingPreview) &&
        widget.selectedImage?.id == item.id;
    return _ImageHistoryThumb(
      key: ValueKey<String>(item.id),
      viewModel: widget.viewModel,
      stream: widget.stream,
      item: item,
      galleryIndex: slot.galleryIndex,
      aspectRatio: slot.aspectRatio,
      isSelected: isSelected,
      radius: _thumbRadius,
      deferLoad: _deferThumbDecode,
      // 单图且未生成时已在画板居中，无需滚动定位
      scrollToStream: isGenerating || galleryLength > 1,
    );
  }

  Widget _buildMasonryColumn(
    List<_HistoryMasonrySlot> col, {
    required bool useVirtualization,
    required double renderTop,
    required double renderBottom,
    required bool isGenerating,
    required int galleryLength,
  }) {
    if (col.isEmpty) return const SizedBox.shrink();
    if (!useVirtualization) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < col.length; i++) ...[
            if (i > 0) const SizedBox(height: _gridSpacing),
            _buildSlotWidget(
              col[i],
              isGenerating: isGenerating,
              galleryLength: galleryLength,
            ),
          ],
        ],
      );
    }

    final totalH = col.last.bottomY;
    var firstIdx = 0;
    while (firstIdx < col.length && col[firstIdx].bottomY < renderTop) {
      firstIdx++;
    }
    var lastIdx = col.length - 1;
    while (lastIdx >= firstIdx && col[lastIdx].topY > renderBottom) {
      lastIdx--;
    }
    if (firstIdx > lastIdx) {
      return SizedBox(height: totalH);
    }

    final topSpacer = col[firstIdx].topY;
    final bottomSpacer = math.max(0.0, totalH - col[lastIdx].bottomY);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (topSpacer > 0) SizedBox(height: topSpacer),
        for (var i = firstIdx; i <= lastIdx; i++) ...[
          if (i > firstIdx) const SizedBox(height: _gridSpacing),
          _buildSlotWidget(
            col[i],
            isGenerating: isGenerating,
            galleryLength: galleryLength,
          ),
        ],
        if (bottomSpacer > 0) SizedBox(height: bottomSpacer),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = widget.viewModel.canvas.gallery;
    final isGenerating = widget.viewModel.isGenerating;
    final itemCount = isGenerating ? gallery.length + 1 : gallery.length;
    final useVirtualization = itemCount > _virtualizeThreshold;
    _isVirtualizationActive = useVirtualization;
    final maxGridHeight = math.max(96.0, widget.maxHeight - _headerHeight);

    final innerContent = LayoutBuilder(
      builder: (context, constraints) {
        final columnWidth = _computeColumnWidth(constraints.maxWidth);
        final Widget body;
        if (itemCount == 0) {
          _pendingSelectedTopY = null;
          body = SizedBox(
            height: math.min(_emptyStateHeight, maxGridHeight),
            child: const _HistoryEmptyState(),
          );
        } else {
          final layout = _layoutMasonry(
            gallery: gallery,
            isGenerating: isGenerating,
            columnWidth: columnWidth,
          );
          _pendingSelectedTopY = layout.selectedTopY;

          final naturalGridHeight =
              _gridTopPadding + _gridBottomPadding + layout.contentHeight;
          final viewportHeight = math.min(naturalGridHeight, maxGridHeight);

          Widget buildGridRow({
            required double renderTop,
            required double renderBottom,
          }) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < _crossAxisCount; c++) ...[
                  if (c > 0) const SizedBox(width: _gridSpacing),
                  Expanded(
                    child: _buildMasonryColumn(
                      layout.columns[c],
                      useVirtualization: useVirtualization,
                      renderTop: renderTop,
                      renderBottom: renderBottom,
                      isGenerating: isGenerating,
                      galleryLength: gallery.length,
                    ),
                  ),
                ],
              ],
            );
          }

          body = SizedBox(
            height: viewportHeight,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(
                _gridHorizontalPadding,
                _gridTopPadding,
                _gridHorizontalPadding,
                _gridBottomPadding,
              ),
              child: useVirtualization
                  ? ValueListenableBuilder<int>(
                      valueListenable: _scrollBucket,
                      builder: (context, bucket, _) {
                        final effectiveBucket = _scrollController.hasClients
                            ? (_scrollController.offset / _scrollBucketExtent)
                                  .floor()
                            : bucket;
                        final approxOffset =
                            effectiveBucket * _scrollBucketExtent;
                        final preloadExtent = widget.compact
                            ? _compactPreloadExtent
                            : _desktopPreloadExtent;
                        final renderTop = approxOffset - preloadExtent;
                        final renderBottom =
                            approxOffset + viewportHeight + preloadExtent;
                        return buildGridRow(
                          renderTop: renderTop,
                          renderBottom: renderBottom,
                        );
                      },
                    )
                  : buildGridRow(
                      renderTop: double.negativeInfinity,
                      renderBottom: double.infinity,
                    ),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: _hasScrolledNotifier,
              builder: (context, hasScrolled, _) {
                return HistorySidebarHeader(
                  galleryCount: gallery.length,
                  showBottomDivider: hasScrolled,
                  onCollapse: widget.onClose,
                );
              },
            ),
            AppCardResize(
              duration: AppMotionDurations.fast,
              curve: AppMotionCurves.smoothOut,
              alignment: Alignment.topCenter,
              child: body,
            ),
          ],
        );
      },
    );

    final revealOpacity = widget.revealOpacity;
    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: AppRadius.xl,
      padding: EdgeInsets.zero,
      blurSigma: widget.compact ? _compactGlassBlurSigma : null,
      groupedBackdrop: false,
      revealOpacity: context.isGlassEffectEnabled ? revealOpacity : null,
      child: innerContent,
    );
  }
}

/// 历史浮岛紧凑顶栏 (图标 + 标题 + 胶囊计数 + 圆形关闭键，静止时无硬分隔线，滚动时显现轻底边)
class HistorySidebarHeader extends StatelessWidget {
  final int galleryCount;
  final bool showBottomDivider;
  final VoidCallback? onCollapse;

  const HistorySidebarHeader({
    super.key,
    required this.galleryCount,
    this.showBottomDivider = false,
    this.onCollapse,
  });

  void _handleCollapse() {
    AppTooltipCoordinator.dismissAll();
    onCollapse?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.out,
      // 内高 36px + AppFloatingDock 顶部 1px 边框 + 3px 右内边距 + 30px 圆形关闭键：
      // 按钮中心距浮岛右上角精确 (19, 19)，与桌面 38px 历史圆钮及窄屏合并胶囊最右端历史键 0px 同心重合
      height: 36,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.xsSm / 2,
        0,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: showBottomDivider
                ? colors.borderSubtle
                : colors.borderSubtle.withValues(alpha: 0),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: AppIconLabel(
                    leading: Icon(
                      Icons.history_rounded,
                      size: 15,
                      color: colors.textSecondary,
                    ),
                    label: context.l10n.history,
                    gap: 6,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (galleryCount > 0) ...[
                  const SizedBox(width: AppSpacing.xsSm),
                  AppBadge(
                    label: '$galleryCount',
                    variant: AppBadgeVariant.neutral,
                    shape: AppBadgeShape.pill,
                    fontSize: 10.5,
                    animate: false,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          AppIconButton(
            key: const Key('canvas_collapse_history_button'),
            icon: Icons.close_rounded,
            size: 30,
            iconSize: 16.5,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: context.l10n.sidebarCollapse,
            onPressed: onCollapse != null ? _handleCollapse : null,
          ),
        ],
      ),
    );
  }
}

/// 历史图缩略图 (按原图真实长宽比呈现，点击选中并定位画板流，右键同款菜单)
class _ImageHistoryThumb extends StatelessWidget {
  final StudioViewModel viewModel;
  final CanvasStreamController stream;
  final NaiGeneratedImage item;
  final int galleryIndex;
  final double aspectRatio;
  final bool isSelected;
  final double radius;
  final bool deferLoad;
  final bool scrollToStream;

  const _ImageHistoryThumb({
    super.key,
    required this.viewModel,
    required this.stream,
    required this.item,
    required this.galleryIndex,
    required this.aspectRatio,
    required this.isSelected,
    required this.radius,
    this.deferLoad = false,
    required this.scrollToStream,
  });

  @override
  Widget build(BuildContext context) {
    return HistoryThumbnailSlot(
      viewModel: viewModel,
      item: item,
      deferLoad: deferLoad,
      builder: (context, thumb) {
        return AppThumbnailCard(
          isSelected: isSelected,
          aspectRatio: aspectRatio,
          radius: radius,
          imageBytes: thumb,
          imageWidget: thumb == null
              ? const AppSkeletonBox(
                  width: double.infinity,
                  height: double.infinity,
                  radius: 0,
                )
              : null,
          cacheWidth: 280,
          badgeLabel: historyBadgeLabelOf(context.l10n, item.provenance),
          badgeColor: AppChromeColors.overlayPillBackdrop,
          onTap: () {
            viewModel.canvas.selectImage(item);
            if (scrollToStream) stream.scrollToItem(galleryIndex, item.id);
          },
          onContextMenu: (position) => showImageContextMenu(
            context,
            position: position,
            viewModel: viewModel,
            image: item,
          ),
        );
      },
    );
  }
}

/// 生成中实时预览缩略图 (按目标画幅真实比例展示去噪中间步 + 步数，点击回到最新)
class _GeneratingHistoryThumb extends StatelessWidget {
  final StudioViewModel viewModel;
  final CanvasStreamController stream;
  final double aspectRatio;
  final double radius;

  const _GeneratingHistoryThumb({
    super.key,
    required this.viewModel,
    required this.stream,
    required this.aspectRatio,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    return AppThumbnailCard(
      isSelected: viewModel.canvas.isViewingGeneratingPreview,
      aspectRatio: aspectRatio,
      radius: radius,
      onTap: () {
        viewModel.canvas.selectGeneratingPreview();
        stream.scrollToTop();
      },
      // 去噪中间帧仅在缩略图内部局部重绘，生成期间浮岛零重建
      imageWidget: ListenableBuilder(
        listenable: viewModel.liveProgressController,
        builder: (context, _) {
          final previewBytes = viewModel.livePreviewBytes;
          return previewBytes != null
              ? AppBoundedImage(
                  bytes: previewBytes,
                  fit: BoxFit.cover,
                  // 预览帧每步全量重解码，按缩略图尺寸解码降低 UI 线程压力并在新帧落地后驱逐旧帧
                  cacheWidth: 280,
                )
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppMatrixDotLoader(
                        dotSize: 2.5,
                        gap: 2.0,
                        variant: AppMatrixDotVariant.pulse,
                        activeColor: context.colors.primary,
                      ),
                      if (viewModel.liveTotalSteps > 0 &&
                          viewModel.liveCurrentStep > 0) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '${viewModel.liveCurrentStep}/${viewModel.liveTotalSteps}',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: context.colors.textSecondary,
                            fontFamily: AppTheme.monoFontFamily,
                            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
        },
      ),
    );
  }
}

class _HistoryEmptyState extends StatelessWidget {
  const _HistoryEmptyState();

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.history_rounded,
      title: context.l10n.canvasHistoryEmpty,
      isCompact: true,
    );
  }
}

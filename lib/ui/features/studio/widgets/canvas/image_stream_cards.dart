part of '../image_stream_view.dart';

/// 生图过程占位符卡片 (渲染去噪中间步与流式进度，点击切回流式预览)
class CanvasGeneratingCard extends StatelessWidget {
  final StudioViewModel viewModel;
  final Key? cardKey;
  final double maxCardWidth;
  final double maxCardHeight;

  const CanvasGeneratingCard({
    super.key,
    required this.viewModel,
    this.cardKey,
    required this.maxCardWidth,
    required this.maxCardHeight,
  });

  @override
  Widget build(BuildContext context) {
    final params = viewModel.params;
    final isSelected = viewModel.canvas.isViewingGeneratingPreview;
    final aspectRatio = imageAspectRatioOf(params);
    // 按实际显示物理像素尺寸解码 (与 AppUiZoomScope 缩放后的 dpr 同步，避免 1x 过解或高分屏发糊)
    final displayWidth = maxCardWidth < maxCardHeight * aspectRatio
        ? maxCardWidth
        : maxCardHeight * aspectRatio;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final previewCacheWidth = (((displayWidth * dpr) / 256.0).ceil() * 256)
        .clamp(256, 4096);

    return RepaintBoundary(
      child: Center(
        child: MouseRegion(
          key: cardKey,
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => viewModel.canvas.selectGeneratingPreview(),
            child: Container(
              constraints: BoxConstraints(
                maxWidth: maxCardWidth,
                maxHeight: maxCardHeight,
              ),
              padding: const EdgeInsets.all(AppSpacing.xxs / 2),
              decoration: _canvasCardDecoration(context, isSelected),
              foregroundDecoration: _canvasCardForegroundDecoration(
                context,
                isSelected,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md - 1.0),
                child: AspectRatio(
                  aspectRatio: aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 去噪中间帧仅在本占位卡内部局部重绘，
                      // 生图期间主工作台零重建
                      ListenableBuilder(
                        listenable: viewModel.liveProgressController,
                        builder: (context, _) {
                          final previewBytes = viewModel.livePreviewBytes;
                          if (previewBytes != null) {
                            return AppBoundedImage(
                              bytes: previewBytes,
                              cacheWidth: previewCacheWidth,
                              fit: BoxFit.contain,
                            );
                          }
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              const AppSkeletonBox(
                                width: double.infinity,
                                height: double.infinity,
                                radius: 0,
                              ),
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppMatrixDotLoader(
                                      dotSize: 4.0,
                                      gap: 3.0,
                                      variant: AppMatrixDotVariant.orbit,
                                      activeColor: context.colors.primary,
                                    ),
                                    if (viewModel.liveTotalSteps > 0 &&
                                        viewModel.liveCurrentStep > 0) ...[
                                      const SizedBox(height: AppSpacing.smMd),
                                      Text(
                                        '${viewModel.liveCurrentStep} / ${viewModel.liveTotalSteps}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: context.colors.textSecondary,
                                          fontFamily: AppTheme.monoFontFamily,
                                          fontFamilyFallback:
                                              AppTheme.monoFontFamilyFallback,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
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

/// 画板流中的单张历史图卡片 (点击选中、双击看大图、右键菜单)
class CanvasImageCard extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasStreamController controller;
  final NaiGeneratedImage item;
  final bool isSelected;
  final double maxCardWidth;
  final double maxCardHeight;
  final bool compact;

  const CanvasImageCard({
    super.key,
    required this.viewModel,
    required this.controller,
    required this.item,
    required this.isSelected,
    required this.maxCardWidth,
    required this.maxCardHeight,
    this.compact = false,
  });

  @override
  State<CanvasImageCard> createState() => _CanvasImageCardState();
}

class _CanvasImageCardState extends State<CanvasImageCard> {
  // 保持当前卡片已解码的宽高水位，微调分割线时不抖动重解码，大幅缩窄时允许降档释放内存
  int _retainedCacheWidth = 0;
  int _retainedCacheHeight = 0;

  @override
  void didUpdateWidget(covariant CanvasImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.compact != widget.compact) {
      _retainedCacheWidth = 0;
      _retainedCacheHeight = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final controller = widget.controller;
    final item = widget.item;
    final isSelected = widget.isSelected;
    final maxCardWidth = widget.maxCardWidth;
    final maxCardHeight = widget.maxCardHeight;
    final compact = widget.compact;

    final isEditingPositions =
        viewModel.workbench.isEditingCharacterPositions ||
        viewModel.canvas.isEditingWatermarkPosition;
    final targetAspect = viewModel.params.width / viewModel.params.height;
    final itemAspect = imageAspectRatioOf(item.params);
    final isAspectMatching = (targetAspect - itemAspect).abs() < 0.01;
    final isPositionOverlayActive =
        isEditingPositions && isSelected && isAspectMatching;

    // 按实际显示尺寸计算宽高解码边界：移动端限制有效 DPR <= 2.0 且上限 900px，
    // 采用 256px 步进与滞回降档（缩小 >= 512px 时降档），避免竖图过解与分割线抖动重解码
    final displayWidth = maxCardWidth < maxCardHeight * itemAspect
        ? maxCardWidth
        : maxCardHeight * itemAspect;
    final displayHeight = itemAspect > 0
        ? displayWidth / itemAspect
        : maxCardHeight;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveDpr = compact ? (dpr > 2.0 ? 2.0 : dpr) : dpr;
    final maxCacheSide = compact ? 900 : 4096;
    int quantizeCacheSide(double logicalPx) {
      if (!logicalPx.isFinite || logicalPx <= 0) return 256;
      return (((logicalPx * effectiveDpr) / 256.0).ceil() * 256).clamp(
        256,
        maxCacheSide,
      );
    }

    final neededCacheWidth = quantizeCacheSide(displayWidth);
    final neededCacheHeight = quantizeCacheSide(displayHeight);
    final cacheWidth =
        (_retainedCacheWidth == 0 ||
            neededCacheWidth >= _retainedCacheWidth ||
            _retainedCacheWidth - neededCacheWidth >= 512)
        ? neededCacheWidth
        : _retainedCacheWidth;
    final cacheHeight =
        (_retainedCacheHeight == 0 ||
            neededCacheHeight >= _retainedCacheHeight ||
            _retainedCacheHeight - neededCacheHeight >= 512)
        ? neededCacheHeight
        : _retainedCacheHeight;
    _retainedCacheWidth = cacheWidth;
    _retainedCacheHeight = cacheHeight;
    final diskPath = item.displayFilePath;
    final useDiskFirst =
        item.bytes.isEmpty && diskPath != null && diskPath.isNotEmpty;

    return RepaintBoundary(
      child: Center(
        child: AppContextMenuRegion(
          key: controller.keyFor(item.id),
          onShow: isPositionOverlayActive
              ? null
              : (position) {
                  if (compact) {
                    unawaited(
                      showMobileImageActionSheet(
                        context,
                        viewModel: viewModel,
                        image: item,
                      ),
                    );
                  } else {
                    showImageContextMenu(
                      context,
                      position: position,
                      viewModel: viewModel,
                      image: item,
                    );
                  }
                },
          child: MouseRegion(
            cursor: isPositionOverlayActive
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => viewModel.canvas.selectImage(item),
              onDoubleTap: isPositionOverlayActive
                  ? null
                  : () => showImageLightbox(
                      context,
                      item,
                      loader: () => viewModel.canvas.ensureImageLoaded(item),
                    ),
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: maxCardWidth,
                  maxHeight: maxCardHeight,
                ),
                padding: const EdgeInsets.all(AppSpacing.xxs / 2),
                decoration: _canvasCardDecoration(
                  context,
                  isSelected,
                  compact: compact,
                ),
                foregroundDecoration: _canvasCardForegroundDecoration(
                  context,
                  isSelected,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md - 1.0),
                  child: AspectRatio(
                    aspectRatio: imageAspectRatioOf(item.params),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (useDiskFirst)
                          SizedBox.expand(
                            child: LocalFileImage(
                              path: diskPath,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              cacheWidth: cacheWidth,
                              cacheHeight: cacheHeight,
                              frameBuilder: (context, child, frame, wasSync) {
                                if (wasSync || frame != null) return child;
                                final thumb = viewModel.canvas
                                    .getThumbnailBytes(item);
                                if (thumb != null && thumb.isNotEmpty) {
                                  return Image.memory(
                                    thumb,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  );
                                }
                                return const AppSkeletonBox(
                                  width: double.infinity,
                                  height: double.infinity,
                                  radius: 0,
                                );
                              },
                            ),
                          )
                        else
                          _CanvasImageBytesSlot(
                            viewModel: viewModel,
                            item: item,
                            isSelected: isSelected,
                            diskPath: diskPath,
                            cacheWidth: cacheWidth,
                            cacheHeight: cacheHeight,
                          ),
                        if (isPositionOverlayActive)
                          if (viewModel.canvas.isEditingWatermarkPosition)
                            WatermarkPositionOverlay(
                              controller: viewModel.canvas,
                            )
                          else
                            CharacterPositionOverlay(viewModel: viewModel),
                      ],
                    ),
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

/// 仅当当前卡片自身 [item.id] 对应字节变更时才触发重建的局部订阅槽，
/// 避免共享 `imageBytesNotifier` 更新一张图时引发流中全部可见卡片联动重建。
class _CanvasImageBytesSlot extends StatefulWidget {
  final StudioViewModel viewModel;
  final NaiGeneratedImage item;
  final bool isSelected;
  final String? diskPath;
  final int cacheWidth;
  final int cacheHeight;

  const _CanvasImageBytesSlot({
    required this.viewModel,
    required this.item,
    required this.isSelected,
    required this.diskPath,
    required this.cacheWidth,
    required this.cacheHeight,
  });

  @override
  State<_CanvasImageBytesSlot> createState() => _CanvasImageBytesSlotState();
}

class _CanvasImageBytesSlotState extends State<_CanvasImageBytesSlot> {
  Uint8List? _cachedBytes;

  ValueListenable<Map<String, Uint8List>> get _notifier =>
      widget.viewModel.canvas.imageBytesNotifier;

  Uint8List? _resolveBytes() {
    if (widget.item.bytes.isNotEmpty) {
      return widget.item.bytes;
    }
    return _notifier.value[widget.item.id];
  }

  void _onBytesMapChanged() {
    final nextBytes = _resolveBytes();
    if (!identical(_cachedBytes, nextBytes)) {
      setState(() => _cachedBytes = nextBytes);
    }
  }

  @override
  void initState() {
    super.initState();
    _cachedBytes = _resolveBytes();
    _notifier.addListener(_onBytesMapChanged);
  }

  @override
  void didUpdateWidget(covariant _CanvasImageBytesSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldNotifier = oldWidget.viewModel.canvas.imageBytesNotifier;
    if (!identical(oldNotifier, _notifier)) {
      oldNotifier.removeListener(_onBytesMapChanged);
      _notifier.addListener(_onBytesMapChanged);
    }
    _cachedBytes = _resolveBytes();
  }

  @override
  void dispose() {
    _notifier.removeListener(_onBytesMapChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fullBytes = _cachedBytes;
    final thumb = widget.viewModel.canvas.getThumbnailBytes(widget.item);
    final displayBytes = (fullBytes != null && fullBytes.isNotEmpty)
        ? fullBytes
        : ((thumb != null && thumb.isNotEmpty) ? thumb : null);

    final canLoadFromDisk =
        widget.diskPath != null && widget.diskPath!.isNotEmpty;
    if (widget.isSelected &&
        canLoadFromDisk &&
        (fullBytes == null || fullBytes.isEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(widget.viewModel.canvas.ensureImageLoaded(widget.item));
      });
    }

    final hasImage = displayBytes != null;
    if (!hasImage && !canLoadFromDisk) {
      return ColoredBox(
        color: context.colors.cardBackground,
        child: Center(
          child: Icon(
            Icons.image_outlined,
            size: 28,
            color: context.colors.textSecondary.withValues(
              alpha: AppOpacity.disabled,
            ),
          ),
        ),
      );
    }
    return AppSkeletonReveal(
      isLoaded: hasImage,
      enableBlur: false,
      skeleton: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const AppSkeletonBox(
              width: double.infinity,
              height: double.infinity,
              radius: 0,
            ),
            Center(
              child: AppMatrixDotLoader(
                dotSize: 3.5,
                gap: 2.5,
                variant: AppMatrixDotVariant.pulse,
                activeColor: context.colors.primary,
              ),
            ),
          ],
        ),
      ),
      child: hasImage
          ? SizedBox.expand(
              child: AppBoundedImage(
                bytes: displayBytes,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                evictOnDispose: false,
                cacheWidth: widget.cacheWidth,
                cacheHeight: widget.cacheHeight,
              ),
            )
          : const SizedBox.expand(),
    );
  }
}

/// 画板流卡片的统一白底选中态装饰
BoxDecoration _canvasCardDecoration(
  BuildContext context,
  bool isSelected, {
  bool compact = false,
}) {
  final colors = context.colors;
  return BoxDecoration(
    color: colors.cardBackground,
    borderRadius: BorderRadius.circular(AppRadius.md),
    boxShadow: AppShadows.streamCard(
      primaryColor: colors.primary,
      brightness: context.themeBrightness,
      isSelected: isSelected,
      compact: compact,
      scale: colors.shadowScale,
    ),
  );
}

/// 画板流卡片的前景描边装饰 (叠于内层圆角裁剪之上，防止内容区直角覆盖选中圆角边框)
BoxDecoration _canvasCardForegroundDecoration(
  BuildContext context,
  bool isSelected,
) {
  final colors = context.colors;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(AppRadius.md),
    border: Border.all(
      color: isSelected ? colors.primary : colors.borderDefault,
      width: isSelected ? 2.0 : 1.0,
    ),
  );
}

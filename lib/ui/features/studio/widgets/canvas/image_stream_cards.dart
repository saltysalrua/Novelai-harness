part of '../image_stream_view.dart';

/// 生图过程占位符卡片 (渲染去噪中间步与流式进度，点击回到最新)
class CanvasGeneratingCard extends StatelessWidget {
  final StudioViewModel viewModel;
  final double maxCardWidth;
  final double maxCardHeight;

  const CanvasGeneratingCard({
    super.key,
    required this.viewModel,
    required this.maxCardWidth,
    required this.maxCardHeight,
  });

  @override
  Widget build(BuildContext context) {
    final params = viewModel.params;
    final isSelected = viewModel.canvas.isViewingLatest;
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
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => viewModel.canvas.selectLatestImage(),
            child: Container(
              constraints: BoxConstraints(
                maxWidth: maxCardWidth,
                maxHeight: maxCardHeight,
              ),
              padding: const EdgeInsets.all(1.0),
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
                                      const SizedBox(height: 10),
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
  // 保持当前卡片已解码的高水位宽度，拖拽分割线缩窄画板时不降档重解码
  int _retainedCacheWidth = 0;

  @override
  void didUpdateWidget(covariant CanvasImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.compact != widget.compact) {
      _retainedCacheWidth = 0;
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

    // 按实际显示尺寸解码：移动端限制有效 DPR <= 2.0 且 cacheWidth <= 900，
    // 采用 256px 步进 + 挂载期高水位保留，避免拖拽分页线反复跨档重解码
    final displayWidth = maxCardWidth < maxCardHeight * itemAspect
        ? maxCardWidth
        : maxCardHeight * itemAspect;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveDpr = compact ? (dpr > 2.0 ? 2.0 : dpr) : dpr;
    final maxCacheWidth = compact ? 900 : 4096;
    final neededCacheWidth =
        (((displayWidth * effectiveDpr) / 256.0).ceil() * 256).clamp(
          256,
          maxCacheWidth,
        );
    final cacheWidth = math
        .max(_retainedCacheWidth, neededCacheWidth)
        .clamp(256, maxCacheWidth);
    _retainedCacheWidth = cacheWidth;
    final diskPath = item.displayFilePath;
    final useDiskFirst =
        item.bytes.isEmpty && diskPath != null && diskPath.isNotEmpty;

    return RepaintBoundary(
      child: Center(
        child: StudioContextMenuRegion(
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
                padding: const EdgeInsets.all(1.0),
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
                              frameBuilder: (context, child, frame, wasSync) {
                                if (wasSync || frame != null) return child;
                                final thumb = item.thumbnailBytes;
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

  const _CanvasImageBytesSlot({
    required this.viewModel,
    required this.item,
    required this.isSelected,
    required this.diskPath,
    required this.cacheWidth,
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
    final thumb = widget.item.thumbnailBytes;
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
            color: context.colors.textSecondary.withValues(alpha: 0.4),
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
              child: Image.memory(
                displayBytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                cacheWidth: widget.cacheWidth,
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
    boxShadow: compact
        ? [
            BoxShadow(
              color: context.isDarkMode
                  ? Colors.black.withValues(alpha: 0.24)
                  : Colors.black.withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ]
        : [
            BoxShadow(
              color: isSelected && !context.isDarkMode
                  ? colors.primary.withValues(alpha: 0.12)
                  : (context.isDarkMode
                        ? Colors.black.withValues(alpha: 0.32)
                        : Colors.black.withValues(alpha: 0.05)),
              blurRadius: isSelected ? 20 : 12,
              offset: const Offset(0, 4),
            ),
          ],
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

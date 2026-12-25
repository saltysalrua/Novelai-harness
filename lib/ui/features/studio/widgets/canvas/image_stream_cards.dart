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
    final previewCacheWidth = (((displayWidth * dpr) / 128.0).ceil() * 128)
        .clamp(128, 4096);

    return Center(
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
                          return _LivePreviewFrameImage(
                            bytes: previewBytes,
                            cacheWidth: previewCacheWidth,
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
    );
  }
}

/// 画板流中的单张历史图卡片 (点击选中、双击看大图、右键菜单)
class CanvasImageCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isEditingPositions =
        viewModel.workbench.isEditingCharacterPositions ||
        viewModel.canvas.isEditingWatermarkPosition;
    final targetAspect = viewModel.params.width / viewModel.params.height;
    final itemAspect = imageAspectRatioOf(item.params);
    final isAspectMatching = (targetAspect - itemAspect).abs() < 0.01;
    final isPositionOverlayActive =
        isEditingPositions && isSelected && isAspectMatching;

    // 按实际显示尺寸解码：移动端限制有效 DPR <= 2.0 且 cacheWidth <= 900，
    // 单张纹理内存减少约 55%，避免多图滚动时的纹理抖动与 OOM
    final displayWidth = maxCardWidth < maxCardHeight * itemAspect
        ? maxCardWidth
        : maxCardHeight * itemAspect;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveDpr = compact ? (dpr > 2.0 ? 2.0 : dpr) : dpr;
    final maxCacheWidth = compact ? 900 : 4096;
    final cacheWidth = (((displayWidth * effectiveDpr) / 128.0).ceil() * 128)
        .clamp(128, maxCacheWidth);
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
                            child: Image.file(
                              File(diskPath),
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
                          ValueListenableBuilder<Map<String, Uint8List>>(
                            valueListenable:
                                viewModel.canvas.imageBytesNotifier,
                            builder: (context, bytesMap, _) {
                              final fullBytes = item.bytes.isNotEmpty
                                  ? item.bytes
                                  : bytesMap[item.id];
                              final thumb = item.thumbnailBytes;
                              final displayBytes =
                                  (fullBytes != null && fullBytes.isNotEmpty)
                                  ? fullBytes
                                  : ((thumb != null && thumb.isNotEmpty)
                                        ? thumb
                                        : null);

                              final canLoadFromDisk =
                                  diskPath != null && diskPath.isNotEmpty;
                              if (isSelected &&
                                  canLoadFromDisk &&
                                  (fullBytes == null || fullBytes.isEmpty)) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  unawaited(
                                    viewModel.canvas.ensureImageLoaded(item),
                                  );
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
                                      color: context.colors.textSecondary
                                          .withValues(alpha: 0.4),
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
                                          cacheWidth: cacheWidth,
                                        ),
                                      )
                                    : const SizedBox.expand(),
                              );
                            },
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

/// 去噪流式预览帧展示组件：新帧到达或卸载时主动从全局 ImageCache 驱逐旧帧，
/// 防止单次生图 5~14 张中间帧长期占据内存预算。
class _LivePreviewFrameImage extends StatefulWidget {
  final Uint8List bytes;
  final int cacheWidth;

  const _LivePreviewFrameImage({required this.bytes, required this.cacheWidth});

  @override
  State<_LivePreviewFrameImage> createState() => _LivePreviewFrameImageState();
}

class _LivePreviewFrameImageState extends State<_LivePreviewFrameImage> {
  late ImageProvider _provider;

  ImageProvider _createProvider(Uint8List bytes, int cacheWidth) =>
      ResizeImage(MemoryImage(bytes), width: cacheWidth);

  @override
  void initState() {
    super.initState();
    _provider = _createProvider(widget.bytes, widget.cacheWidth);
  }

  @override
  void didUpdateWidget(covariant _LivePreviewFrameImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes) ||
        oldWidget.cacheWidth != widget.cacheWidth) {
      final stale = _provider;
      _provider = _createProvider(widget.bytes, widget.cacheWidth);
      // 延迟至下一帧微任务驱逐旧帧，避免与 gaplessPlayback 切换瞬间抢占
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PaintingBinding.instance.imageCache.evict(stale);
      });
    }
  }

  @override
  void dispose() {
    PaintingBinding.instance.imageCache.evict(_provider);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Image(image: _provider, fit: BoxFit.contain, gaplessPlayback: true);
  }
}

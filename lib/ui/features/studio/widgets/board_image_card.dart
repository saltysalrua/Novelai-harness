import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board/board_annotation_overlays.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_annotation_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';

/// 浅色模式下参考图顶栏与缩放手柄的深炭色标识铬
const Color _lightReferenceChromeColor =
    AppChromeColors.boardLightReferenceChrome;

/// 自由大画布上的图片节点卡片：
/// 顶栏拖拽移动 + 连线端口 + 图片主体圈选批注 + 选区/图钉本地拖拽
///
/// 批注 (圈选/图钉) 仅主图支持；参考图是纯图片卡 (仅拖动/连线/删除)。
class BoardImageCard extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final AnnotationToolMode toolMode;
  final bool isPanMode;
  final ValueListenable<bool> isWireDragging;
  final BoardLiveApi live;
  final double decodeScale;

  /// 从顶栏端口拉出连线 (参数为端口在画布坐标系中的锚点)
  final ValueChanged<Offset> onStartWireFromImage;

  /// 拖拽连线过程中指针的全局坐标 (由大画布统一转换为画布坐标)
  final ValueChanged<Offset> onUpdateWire;

  /// 松手结束连线 (由大画布统一做落点命中测试)
  final VoidCallback onEndWire;

  const BoardImageCard({
    super.key,
    required this.viewModel,
    required this.imageNode,
    required this.toolMode,
    required this.isPanMode,
    required this.isWireDragging,
    required this.live,
    this.decodeScale = 1,
    required this.onStartWireFromImage,
    required this.onUpdateWire,
    required this.onEndWire,
  });

  @override
  State<BoardImageCard> createState() => _BoardImageCardState();
}

class _BoardImageCardState extends State<BoardImageCard> {
  // 圈选创建中的起止点 (归一化，作用域 ValueNotifier 仅重建预览层)
  final ValueNotifier<({Offset start, Offset current})?> _creatingSelection =
      ValueNotifier<({Offset start, Offset current})?>(null);

  // 卡片本地拖拽增量 (经 Transform.translate 合批渲染，零逐帧 setState)
  final ValueNotifier<Offset> _dragDelta = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<bool> _isCardDragging = ValueNotifier<bool>(false);

  // 卡片本地缩放尺寸 (作用域 ValueNotifier 驱动，拖拽期间冻结解码边界)
  final ValueNotifier<Size?> _liveCardSize = ValueNotifier<Size?>(null);
  Size? _resizeStartSize;
  Offset? _resizeAccumDelta;
  ({int width, int height})? _frozenCacheSize;

  // 图片主体 Stack 的全局键 (把指针全局坐标换算为归一化画布坐标)
  final GlobalKey _canvasStackKey = GlobalKey();

  @override
  void dispose() {
    _creatingSelection.dispose();
    _dragDelta.dispose();
    _isCardDragging.dispose();
    _liveCardSize.dispose();
    super.dispose();
  }

  ({int width, int height}) _computeCacheSize(
    BuildContext context,
    Size displaySize,
  ) {
    final image = widget.imageNode.image;
    final platform = context.platform;
    final isDesktop =
        !kIsWeb &&
        (platform == TargetPlatform.windows ||
            platform == TargetPlatform.linux ||
            platform == TargetPlatform.macOS);
    final rawDpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveDpr = isDesktop ? rawDpr : math.min(rawDpr, 2.0);
    final maxDecodeSide = isDesktop ? 4096 : 2048;

    int quantize(double logicalExtent, int nativeMax) {
      final upper = math.min(nativeMax, maxDecodeSide).clamp(1, maxDecodeSide);
      final rawPx = logicalExtent * widget.decodeScale * effectiveDpr;
      if (!rawPx.isFinite || rawPx <= 0) return math.min(128, upper);
      return (((rawPx.ceil() + 127) ~/ 128) * 128).clamp(1, upper);
    }

    return (
      width: quantize(displaySize.width, image.params.width),
      height: quantize(displaySize.height, image.params.height),
    );
  }

  Widget _buildImage(BuildContext context, Size size) {
    final image = widget.imageNode.image;
    final cacheSize = _frozenCacheSize ?? _computeCacheSize(context, size);
    Widget fallback() {
      final thumb = widget.viewModel.canvas.getThumbnailBytes(image);
      return thumb != null && thumb.isNotEmpty
          ? Image.memory(thumb, fit: BoxFit.contain, gaplessPlayback: true)
          : const Center(child: Icon(Icons.broken_image_outlined));
    }

    final path = image.displayFilePath;
    final hasFile = path != null && path.isNotEmpty;
    if (hasFile || image.bytes.isNotEmpty) {
      return AppBoundedImage(
        filePath: hasFile ? path : null,
        bytes: hasFile ? null : image.bytes,
        cacheWidth: cacheSize.width,
        cacheHeight: cacheSize.height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        evictOnDispose: false,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    return fallback();
  }

  @override
  Widget build(BuildContext context) {
    final imgNode = widget.imageNode;
    final viewModel = widget.viewModel;
    final annotations = imgNode.annotations;
    final activeId = viewModel.board.activeAnnotationId;
    final isMain = imgNode.isMain;
    final colors = context.colors;
    final isDark = context.isDarkMode;

    return Positioned(
      left: imgNode.offset.dx,
      top: imgNode.offset.dy,
      child: RepaintBoundary(
        child: ValueListenableBuilder<Offset>(
          valueListenable: _dragDelta,
          builder: (context, delta, child) =>
              Transform.translate(offset: delta, child: child),
          child: ValueListenableBuilder<Size?>(
            valueListenable: _liveCardSize,
            builder: (context, liveSize, child) {
              final cardSize = liveSize ?? Size(imgNode.width, imgNode.height);
              return SizedBox(
                width: cardSize.width,
                height: cardSize.height + 32,
                child: child,
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 卡片顶部拖拽手柄条 + 连线端口 (仅参考图可拉线)
                _BoardImageCardHeader(
                  imageNode: imgNode,
                  isDragging: _isCardDragging,
                  onPanStart: () => _isCardDragging.value = true,
                  onPanUpdate: _updateCardDrag,
                  onPanEnd: _commitCardDrag,
                  onStartWire: () => widget.onStartWireFromImage(
                    widget.imageNode.offset +
                        _dragDelta.value +
                        const Offset(14, 14),
                  ),
                  onUpdateWire: widget.onUpdateWire,
                  onEndWire: widget.onEndWire,
                  onRemove: () => viewModel.board.removeImageNode(imgNode.id),
                ),

                // 2. 图片主体与圈选交互层 (批注仅主图支持，参考图为纯图片)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppChromeColors.black,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(AppRadius.md),
                      ),
                      boxShadow: context.isFlatShadowMode
                          ? const <BoxShadow>[]
                          : AppShadows.boardCard,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final canvasSize = constraints.biggest;
                        return Stack(
                          key: _canvasStackKey,
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            _buildImage(context, canvasSize),
                            if (isMain && !widget.isPanMode)
                              Positioned.fill(
                                child: _BoardAnnotationDrawLayer(
                                  viewModel: viewModel,
                                  imageNode: imgNode,
                                  toolMode: widget.toolMode,
                                  canvasSize: canvasSize,
                                  isWireDragging: widget.isWireDragging,
                                  creatingSelection: _creatingSelection,
                                ),
                              ),
                            if (isMain)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child:
                                      ValueListenableBuilder<
                                        ({Offset start, Offset current})?
                                      >(
                                        valueListenable: _creatingSelection,
                                        builder: (context, creating, _) {
                                          if (creating == null) {
                                            return const SizedBox.shrink();
                                          }
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              _buildCreatingRectPreview(
                                                creating.start,
                                                creating.current,
                                                canvasSize,
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                ),
                              ),
                            if (isMain)
                              for (var i = 0; i < annotations.length; i++)
                                _buildAnnotationElement(
                                  annotations[i],
                                  i,
                                  canvasSize,
                                  isActive: annotations[i].id == activeId,
                                ),
                            if (!widget.isPanMode)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: widget.isWireDragging,
                                  builder: (context, isWireDragging, child) =>
                                      isWireDragging
                                      ? const SizedBox.shrink()
                                      : child!,
                                  child: BoardCardResizeHandle(
                                    tooltip:
                                        context.l10n.boardImageResizeTooltip,
                                    color: isMain
                                        ? colors.primary
                                        : (isDark
                                              ? colors.borderHover
                                              : _lightReferenceChromeColor),
                                    onPanStart: () =>
                                        _startCardResize(context, canvasSize),
                                    onPanUpdate: _updateCardResize,
                                    onPanEnd: _commitCardResize,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _updateCardDrag(Offset delta) {
    if (!_isCardDragging.value) return;
    final nextDelta = _dragDelta.value + delta;
    _dragDelta.value = nextDelta;
    widget.live.setNodeOffset(
      widget.imageNode.id,
      widget.imageNode.offset + nextDelta,
    );
  }

  /// 卡片拖拽结束：一次性提交到 ViewModel 并清空本地实时位置
  void _commitCardDrag() {
    if (!_isCardDragging.value && _dragDelta.value == Offset.zero) return;
    _isCardDragging.value = false;
    final delta = _dragDelta.value;
    if (delta != Offset.zero) {
      widget.viewModel.board.moveImageNode(
        widget.imageNode.id,
        widget.imageNode.offset + delta,
      );
    }
    _dragDelta.value = Offset.zero;
    widget.live.clearNodeOffset(widget.imageNode.id);
  }

  // ------------------------- 卡片缩放 -------------------------

  void _startCardResize(BuildContext context, Size currentCanvasSize) {
    final startSize =
        _liveCardSize.value ??
        Size(widget.imageNode.width, widget.imageNode.height);
    _resizeStartSize = startSize;
    _resizeAccumDelta = Offset.zero;
    _frozenCacheSize = _computeCacheSize(context, currentCanvasSize);
  }

  /// 卡片本地缩放：累积指针增量计算新尺寸 (Shift 锁定宽高比)
  void _updateCardResize(Offset delta) {
    final start =
        _resizeStartSize ??
        Size(widget.imageNode.width, widget.imageNode.height);
    final accum = (_resizeAccumDelta ?? Offset.zero) + delta;
    _resizeAccumDelta = accum;

    final newW = (start.width + accum.dx).clamp(
      kBoardImageCardMinWidth,
      kBoardCardMaxSize,
    );
    var newH = (start.height + accum.dy).clamp(
      kBoardImageCardMinHeight,
      kBoardCardMaxSize,
    );

    if (HardwareKeyboard.instance.isShiftPressed) {
      final aspect = start.width / start.height;
      newH = (newW / aspect).clamp(kBoardImageCardMinHeight, kBoardCardMaxSize);
    }

    final next = Size(newW, newH);
    _liveCardSize.value = next;
    widget.live.setNodeSize(widget.imageNode.id, next);
  }

  /// 卡片缩放结束：一次性提交到 ViewModel 并清空本地实时尺寸，解冻解码边界
  void _commitCardResize() {
    if (_resizeStartSize == null &&
        _liveCardSize.value == null &&
        _frozenCacheSize == null) {
      return;
    }
    final finalSize = _liveCardSize.value;
    _resizeStartSize = null;
    _resizeAccumDelta = null;
    _frozenCacheSize = null;
    if (finalSize != null) {
      widget.viewModel.board.resizeImageNode(
        widget.imageNode.id,
        finalSize.width,
        finalSize.height,
      );
    }
    _liveCardSize.value = null;
    widget.live.clearNodeSize(widget.imageNode.id);
  }

  Widget _buildCreatingRectPreview(
    Offset start,
    Offset current,
    Size canvasSize,
  ) {
    final rect = Rect.fromPoints(start, current);
    return Positioned(
      left: rect.left * canvasSize.width,
      top: rect.top * canvasSize.height,
      width: rect.width * canvasSize.width,
      height: rect.height * canvasSize.height,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: context.colors.primary.withValues(alpha: 0.22),
            border: Border.all(color: context.colors.primary, width: 2.0),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationElement(
    ImageAnnotation ann,
    int index,
    Size canvasSize, {
    required bool isActive,
  }) {
    if (ann.type == AnnotationType.rect && ann.rect != null) {
      return BoardRectAnnotationOverlay(
        key: ValueKey(ann.id),
        viewModel: widget.viewModel,
        imageNode: widget.imageNode,
        annotation: ann,
        index: index,
        canvasSize: canvasSize,
        canvasStackKey: _canvasStackKey,
        isActive: isActive,
        isPanMode: widget.isPanMode,
        isWireDragging: widget.isWireDragging,
        live: widget.live,
      );
    }

    if (ann.type == AnnotationType.point && ann.point != null) {
      return BoardPointAnnotationOverlay(
        key: ValueKey(ann.id),
        viewModel: widget.viewModel,
        imageNode: widget.imageNode,
        annotation: ann,
        index: index,
        canvasSize: canvasSize,
        isActive: isActive,
        live: widget.live,
      );
    }

    return const SizedBox.shrink();
  }
}

/// 图片卡片顶部拖拽条：支持整体拖拽移动、参考图拉线端口与关闭按钮
class _BoardImageCardHeader extends StatelessWidget {
  final CanvasImageNode imageNode;
  final ValueListenable<bool> isDragging;
  final VoidCallback onPanStart;
  final ValueChanged<Offset> onPanUpdate;
  final VoidCallback onPanEnd;
  final VoidCallback onStartWire;
  final ValueChanged<Offset> onUpdateWire;
  final VoidCallback onEndWire;
  final VoidCallback onRemove;

  const _BoardImageCardHeader({
    required this.imageNode,
    required this.isDragging,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
    required this.onStartWire,
    required this.onUpdateWire,
    required this.onEndWire,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final isMain = imageNode.isMain;
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final headerForeground = isMain
        ? colors.onPrimary
        : (isDark ? colors.textPrimary : AppChromeColors.white);

    return ValueListenableBuilder<bool>(
      valueListenable: isDragging,
      builder: (context, dragging, child) => MouseRegion(
        cursor: dragging
            ? SystemMouseCursors.grabbing
            : SystemMouseCursors.grab,
        child: child,
      ),
      child: GestureDetector(
        onPanStart: (_) => onPanStart(),
        onPanUpdate: (details) => onPanUpdate(details.delta),
        onPanEnd: (_) => onPanEnd(),
        onPanCancel: onPanEnd,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          decoration: BoxDecoration(
            color: isMain
                ? colors.primary
                : (isDark
                      ? colors.elevatedBackground
                      : _lightReferenceChromeColor),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.md),
            ),
            boxShadow: context.isFlatShadowMode
                ? const <BoxShadow>[]
                : AppShadows.boardToolbar,
          ),
          child: Row(
            children: [
              if (!isMain) ...[
                BoardWireSourcePort(
                  color: colors.primary,
                  onPanStart: onStartWire,
                  onPanUpdate: onUpdateWire,
                  onPanEnd: onEndWire,
                ),
                const SizedBox(width: AppSpacing.xsSm),
              ],
              Icon(
                isMain ? Icons.star_rounded : Icons.image_outlined,
                size: 13,
                color: headerForeground,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  isMain
                      ? context.l10n.boardImageCardMainTitle
                      : context.l10n.boardImageCardRefTitle(
                          imageNode.image.params.width,
                          imageNode.image.params.height,
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: headerForeground,
                  ),
                ),
              ),
              if (!isMain)
                AppIconButton(
                  icon: Icons.close_rounded,
                  tooltip: context.l10n.boardImageCardRemoveTooltip,
                  size: 24,
                  iconSize: 14,
                  variant: AppIconButtonVariant.ghost,
                  iconColor: isDark
                      ? colors.textSecondary
                      : AppChromeColors.onDarkOverlayMuted,
                  onPressed: onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主图上的圈选/锚点绘制手势层 (连线拖拽期间自动让位)
class _BoardAnnotationDrawLayer extends StatelessWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final AnnotationToolMode toolMode;
  final Size canvasSize;
  final ValueListenable<bool> isWireDragging;
  final ValueNotifier<({Offset start, Offset current})?> creatingSelection;

  const _BoardAnnotationDrawLayer({
    required this.viewModel,
    required this.imageNode,
    required this.toolMode,
    required this.canvasSize,
    required this.isWireDragging,
    required this.creatingSelection,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: isWireDragging,
      builder: (context, dragging, child) =>
          dragging ? const SizedBox.shrink() : child!,
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            if (toolMode != AnnotationToolMode.rect) return;
            final norm = normalizeBoardPoint(details.localPosition, canvasSize);
            creatingSelection.value = (start: norm, current: norm);
          },
          onPanUpdate: (details) {
            final creating = creatingSelection.value;
            if (creating == null) return;
            creatingSelection.value = (
              start: creating.start,
              current: normalizeBoardPoint(details.localPosition, canvasSize),
            );
          },
          onPanEnd: (_) {
            final creating = creatingSelection.value;
            if (creating != null) {
              final rect = Rect.fromPoints(creating.start, creating.current);
              final pxW = rect.width * canvasSize.width;
              final pxH = rect.height * canvasSize.height;
              if (pxW >= 10.0 && pxH >= 10.0) {
                final nextIdx = imageNode.annotations.length;
                final newAnn = ImageAnnotation.rect(
                  normalizedRect: rect,
                  colorIndex: nextIdx % kAnnotationPalette.length,
                );
                unawaited(
                  viewModel.board.addAnnotationToImageNode(
                    imageNode.id,
                    newAnn,
                  ),
                );
              }
            }
            creatingSelection.value = null;
          },
          onPanCancel: () => creatingSelection.value = null,
          onTapUp: (details) {
            if (toolMode != AnnotationToolMode.point) return;
            final norm = normalizeBoardPoint(details.localPosition, canvasSize);
            final nextIdx = imageNode.annotations.length;
            final newAnn = ImageAnnotation.point(
              normalizedPoint: norm,
              colorIndex: nextIdx % kAnnotationPalette.length,
            );
            unawaited(
              viewModel.board.addAnnotationToImageNode(imageNode.id, newAnn),
            );
          },
        ),
      ),
    );
  }
}

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/board_dot_grid_painter.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_annotation_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_image_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_note_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';

/// 自由画板无限画布核心交互表面：
/// 网格底图、单/双指漫游缩放、视口裁剪后的图片与便签节点层、以及独立重绘的连线前景层。
class BoardCanvasSurface extends StatelessWidget {
  final StudioViewModel viewModel;
  final CanvasBoardData boardData;
  final TransformationController transformController;
  final double canvasSize;
  final double minScale;
  final double maxScale;
  final AnnotationToolMode toolMode;
  final bool isPanMode;
  final ValueListenable<bool> isSpacePressed;
  final ValueListenable<bool> isBoardDragging;
  final Listenable panCursorListenable;
  final ValueListenable<bool> isWireDragging;
  final ValueListenable<({Rect bounds, double scale})> imageViewport;
  final ValueNotifier<BoardLiveOverrides> liveOverlays;
  final ValueNotifier<BoardWireDragState?> wireDrag;
  final Listenable wireRepaintListenable;
  final BoardLiveApi liveApi;
  final Set<String> focusedNoteIds;
  final void Function(PointerSignalEvent) onPointerSignal;
  final PointerDownEventListener onPointerDown;
  final PointerMoveEventListener onPointerMove;
  final PointerUpEventListener onPointerUp;
  final PointerCancelEventListener onPointerCancel;
  final GestureScaleStartCallback onScaleStart;
  final GestureScaleUpdateCallback onScaleUpdate;
  final GestureScaleEndCallback onScaleEnd;
  final void Function(String imageId, Offset anchor) onStartWireFromImage;
  final void Function(String noteId, Offset anchor) onStartWireFromNote;
  final ValueChanged<Offset> onUpdateWire;
  final VoidCallback onEndWire;

  const BoardCanvasSurface({
    super.key,
    required this.viewModel,
    required this.boardData,
    required this.transformController,
    required this.canvasSize,
    required this.minScale,
    required this.maxScale,
    required this.toolMode,
    required this.isPanMode,
    required this.isSpacePressed,
    required this.isBoardDragging,
    required this.panCursorListenable,
    required this.isWireDragging,
    required this.imageViewport,
    required this.liveOverlays,
    required this.wireDrag,
    required this.wireRepaintListenable,
    required this.liveApi,
    required this.focusedNoteIds,
    required this.onPointerSignal,
    required this.onPointerDown,
    required this.onPointerMove,
    required this.onPointerUp,
    required this.onPointerCancel,
    required this.onScaleStart,
    required this.onScaleUpdate,
    required this.onScaleEnd,
    required this.onStartWireFromImage,
    required this.onStartWireFromNote,
    required this.onUpdateWire,
    required this.onEndWire,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ListenableBuilder(
      listenable: panCursorListenable,
      builder: (context, child) {
        final cursor = isBoardDragging.value
            ? SystemMouseCursors.grabbing
            : (isPanMode || isSpacePressed.value)
            ? SystemMouseCursors.grab
            : MouseCursor.defer;
        return MouseRegion(cursor: cursor, child: child);
      },
      child: Listener(
        onPointerSignal: onPointerSignal,
        onPointerDown: onPointerDown,
        onPointerMove: onPointerMove,
        onPointerUp: onPointerUp,
        onPointerCancel: onPointerCancel,
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 网格点阵放入视口尺寸的独立 RepaintBoundary 背景层，恢复视口裁剪并隔离节点重绘
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      painter: BoardDotGridPainter(
                        dotColor: colors.borderHover,
                        transformListenable: transformController,
                        canvasSize: canvasSize,
                      ),
                    ),
                  ),
                ),
              ),

              InteractiveViewer(
                transformationController: transformController,
                // 关键：不把子树压到视口大小，否则 6000x6000 画布内
                // 所有节点的命中测试全部失效 (卡片不可拖/删/圈选)
                constrained: false,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                minScale: minScale,
                maxScale: maxScale,
                panEnabled: false,
                scaleEnabled: false,
                child: AppScaleGestureRegion(
                  multitouchOnly: true,
                  onScaleStart: onScaleStart,
                  onScaleUpdate: onScaleUpdate,
                  onScaleEnd: onScaleEnd,
                  child: SizedBox(
                    width: canvasSize,
                    height: canvasSize,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // 背景保留单指漫游 → 加指捏合的连续手势。
                        // 节点上的双指则交给上层 multitouchOnly 入口；
                        // 二者通过竞技场互斥，不重复写入矩阵。
                        Positioned.fill(
                          child: AppScaleGestureRegion(
                            onTap: () =>
                                viewModel.board.selectAnnotationId(null),
                            onScaleStart: onScaleStart,
                            onScaleUpdate: onScaleUpdate,
                            onScaleEnd: onScaleEnd,
                            child: const SizedBox.expand(),
                          ),
                        ),

                        ValueListenableBuilder<({Rect bounds, double scale})>(
                          valueListenable: imageViewport,
                          builder: (context, viewport, _) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              for (final imgNode in boardData.imageNodes)
                                if (viewport.bounds.overlaps(
                                      Rect.fromLTWH(
                                        imgNode.offset.dx,
                                        imgNode.offset.dy,
                                        imgNode.width,
                                        imgNode.height + 32,
                                      ),
                                    ) ||
                                    liveOverlays.value.nodeOffsets.containsKey(
                                      imgNode.id,
                                    ) ||
                                    liveOverlays.value.nodeSizes.containsKey(
                                      imgNode.id,
                                    ))
                                  BoardImageCard(
                                    key: ValueKey(imgNode.id),
                                    viewModel: viewModel,
                                    imageNode: imgNode,
                                    decodeScale: viewport.scale,
                                    toolMode: toolMode,
                                    isPanMode: isPanMode,
                                    isWireDragging: isWireDragging,
                                    live: liveApi,
                                    onStartWireFromImage: (anchor) =>
                                        onStartWireFromImage(
                                          imgNode.id,
                                          anchor,
                                        ),
                                    onUpdateWire: onUpdateWire,
                                    onEndWire: onEndWire,
                                  ),

                              // 便利贴节点渲染 (与图片卡共用视口裁剪，拖拽/缩放/聚焦时保活)
                              for (final noteNode in boardData.noteNodes)
                                if (viewport.bounds.overlaps(
                                      Rect.fromLTWH(
                                        noteNode.offset.dx,
                                        noteNode.offset.dy,
                                        noteNode.width,
                                        noteNode.height,
                                      ),
                                    ) ||
                                    liveOverlays.value.nodeOffsets.containsKey(
                                      noteNode.id,
                                    ) ||
                                    liveOverlays.value.nodeSizes.containsKey(
                                      noteNode.id,
                                    ) ||
                                    focusedNoteIds.contains(noteNode.id))
                                  BoardNoteCard(
                                    key: ValueKey(noteNode.id),
                                    controller: viewModel.board,
                                    noteNode: noteNode,
                                    live: liveApi,
                                    onFocusChanged: (hasFocus) {
                                      if (hasFocus) {
                                        focusedNoteIds.add(noteNode.id);
                                      } else {
                                        focusedNoteIds.remove(noteNode.id);
                                      }
                                    },
                                    onStartWireFromNote: (anchor) =>
                                        onStartWireFromNote(
                                          noteNode.id,
                                          anchor,
                                        ),
                                    onUpdateWire: onUpdateWire,
                                    onEndWire: onEndWire,
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 连线前景层隔离在视口尺寸的独立 RepaintBoundary，拖拽与漫游时仅绘制可见连线
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: BoardWirePainter(
                        boardData: boardData,
                        transformListenable: transformController,
                        liveOverlays: liveOverlays,
                        wireDrag: wireDrag,
                        dragColor: colors.primary,
                        repaint: wireRepaintListenable,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_image_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_note_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/metadata_reader_dialog.dart';

/// 画布中心基准点 (6000x6000 视口高性能画板)
const double kBoardCanvasSize = 6000.0;
const double kBoardCenterOrigin = 3000.0;

/// 缩放范围 (鼠标光标不动点缩放与 InteractiveViewer 保持一致)
const double kBoardMinScale = 0.15;
const double kBoardMaxScale = 3.0;

/// 自由大画布 (ComfyUI 风格动态连线 + Miro/PureRef 风格多参考图便签画板)
///
/// 交互模型：
/// - 空白区域拖拽直接漫游 (无需切换工具)；中键/右键/按住空格同样漫游；触摸屏双指捏合缩放/双指平移
/// - 图片卡/便签卡自身可拖拽移动与删除，选区图钉可拉出连线
/// - 滚轮以光标为不动点缩放；Ctrl+V 粘贴图片 (携带元数据时优先弹窗检查)；拖入文件导入参考图
class FreeformAnnotationBoard extends StatefulWidget {
  final StudioViewModel viewModel;

  const FreeformAnnotationBoard({super.key, required this.viewModel});

  @override
  State<FreeformAnnotationBoard> createState() =>
      _FreeformAnnotationBoardState();
}

class _FreeformAnnotationBoardState extends State<FreeformAnnotationBoard> {
  final TransformationController _transformController =
      TransformationController();
  AnnotationToolMode _toolMode = AnnotationToolMode.rect;
  bool _isPanMode = false;
  bool _isDraggingExternalOver = false;

  // 连线拖拽与实时覆盖层 (ValueNotifier 驱动连线层局部重绘，拖拽过程不重建整棵工作台)
  final ValueNotifier<BoardWireDragState?> _wireDrag =
      ValueNotifier<BoardWireDragState?>(null);
  final ValueNotifier<bool> _isWireDragging = ValueNotifier<bool>(false);
  final ValueNotifier<BoardLiveOverrides> _liveOverlays =
      ValueNotifier<BoardLiveOverrides>(BoardLiveOverrides.empty);
  final Set<String> _focusedNoteIds = {};
  late final Listenable _wireRepaintListenable = Listenable.merge([
    _liveOverlays,
    _wireDrag,
  ]);
  late final BoardLiveApi _liveApi = BoardLiveApi(_liveOverlays);
  bool _isSpacePressed = false;
  bool _isBoardDragging = false;
  final Set<int> _boardPointers = {};

  // 触摸/拖拽漫游与捏合缩放的手势基准 (对齐大图灯箱的手势状态机)：
  // 手指数变化只重建基准，不把质心跳变误算成平移或缩放
  Offset _lastViewportFocal = Offset.zero;
  double _lastGestureScale = 1;
  int _gesturePointerCount = 0;

  // 记录鼠标在画板上的全局坐标
  Offset _lastPointerLocal = const Offset(400, 300);
  bool _hasInitialCentered = false;
  Size _viewportSize = Size.zero;
  final ValueNotifier<({Rect bounds, double scale})> _imageViewport =
      ValueNotifier((bounds: Rect.zero, scale: 1));

  void _updateImageViewport() {
    if (_viewportSize.isEmpty) return;
    final matrix = _transformController.value;
    final scale = matrix.getMaxScaleOnAxis();
    if (!scale.isFinite || scale <= 0) return;
    final bounds = MatrixUtils.transformRect(
      Matrix4.inverted(matrix),
      Offset.zero & _viewportSize,
    );
    final lod = math.pow(2, (math.log(scale) / math.ln2).ceil()).toDouble();
    final previous = _imageViewport.value;
    final safe = previous.bounds.deflate(120 / scale);
    if (previous.scale == lod &&
        safe.contains(bounds.topLeft) &&
        safe.contains(bounds.bottomRight)) {
      return;
    }
    // 预取边缘 + 滞后区；漫游矩阵每帧更新，节点层只在跨边界/缩放档位时更新。
    _imageViewport.value = (bounds: bounds.inflate(300 / scale), scale: lod);
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    // 视口矩阵同步到 ViewModel (防抖落盘到 canvas_board.json)
    _transformController.addListener(_syncViewport);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _transformController.removeListener(_syncViewport);
    _imageViewport.dispose();
    _isWireDragging.dispose();
    _wireDrag.dispose();
    _liveOverlays.dispose();
    _transformController.dispose();
    super.dispose();
  }

  /// 把当前视口矩阵 (缩放/平移) 同步给 ViewModel 用于恢复布局
  void _syncViewport() {
    _updateImageViewport();
    final m = _transformController.value;
    widget.viewModel.board.updateBoardViewport(
      m.storage[0],
      m.storage[12],
      m.storage[13],
    );
  }

  /// 首帧定位：保存过视口则原样还原，否则居中到内容包围盒
  void _applyInitialViewport(Size viewSize) {
    final bData = widget.viewModel.board.boardData;
    if (bData.hasSavedViewport) {
      _transformController.value = Matrix4.identity()
        ..storage[0] = bData.viewScale
        ..storage[5] = bData.viewScale
        ..storage[10] = 1.0
        ..storage[12] = bData.viewTx
        ..storage[13] = bData.viewTy
        ..storage[15] = 1.0;
    } else {
      _centerViewport(viewSize);
    }
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!mounted || !widget.viewModel.board.isAnnotatingImage) return false;
    // 空格漫游与 Ctrl+V 粘贴仅在非文本输入状态下接管
    if (isEditingTextFocus()) return false;
    if (event.logicalKey == LogicalKeyboardKey.space) {
      final isDown = event is KeyDownEvent || event is KeyRepeatEvent;
      if (_isSpacePressed != isDown) {
        setState(() => _isSpacePressed = isDown);
      }
      return true;
    }
    if (event is KeyDownEvent &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) &&
        event.logicalKey == LogicalKeyboardKey.keyV) {
      _handlePaste();
      return true;
    }
    // Delete/Backspace 删除当前选中的选区/锚点
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.delete ||
            event.logicalKey == LogicalKeyboardKey.backspace)) {
      final activeId = widget.viewModel.board.activeAnnotationId;
      if (activeId != null) {
        widget.viewModel.board.removeAnnotationById(activeId);
        return true;
      }
    }
    return false;
  }

  /// 鼠标滚轮以光标为不动点精准缩放 (Focal Point Zoom，对齐 ComfyUI / Miro)
  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final scrollDelta = event.scrollDelta.dy;
    if (scrollDelta == 0) return;

    // 缩放步进：向上滚放大，向下滚缩小
    final zoomFactor = scrollDelta < 0 ? 1.08 : 0.92;

    final currentMatrix = _transformController.value;
    final currentScale = currentMatrix.storage[0];
    final targetScale = (currentScale * zoomFactor).clamp(
      kBoardMinScale,
      kBoardMaxScale,
    );
    final actualFactor = targetScale / currentScale;

    if ((actualFactor - 1.0).abs() < 0.001) return;

    final mousePos = event.localPosition;

    // 计算鼠标光标在当前画布中的绝对坐标
    final inverse = Matrix4.inverted(currentMatrix);
    final boardPoint = MatrixUtils.transformPoint(inverse, mousePos);

    // 以鼠标光标位置为不动点重新计算平移量
    final newTx = mousePos.dx - boardPoint.dx * targetScale;
    final newTy = mousePos.dy - boardPoint.dy * targetScale;

    final newMatrix = Matrix4.identity()
      ..storage[0] = targetScale
      ..storage[5] = targetScale
      ..storage[10] = 1.0
      ..storage[12] = newTx
      ..storage[13] = newTy
      ..storage[15] = 1.0;

    _transformController.value = newMatrix;
  }

  void _centerViewport(Size viewSize) {
    if (viewSize.width <= 0 || viewSize.height <= 0) return;
    final bData = widget.viewModel.board.boardData;
    double minX = kBoardCenterOrigin;
    double minY = kBoardCenterOrigin;
    double maxX = kBoardCenterOrigin + 360;
    double maxY = kBoardCenterOrigin + 480;

    if (bData.imageNodes.isNotEmpty) {
      final xs = bData.imageNodes.map((n) => n.offset.dx);
      final ys = bData.imageNodes.map((n) => n.offset.dy);
      final maxXs = bData.imageNodes.map((n) => n.offset.dx + n.width);
      final maxYs = bData.imageNodes.map((n) => n.offset.dy + n.height);
      minX = xs.reduce((a, b) => a < b ? a : b);
      minY = ys.reduce((a, b) => a < b ? a : b);
      maxX = maxXs.reduce((a, b) => a > b ? a : b);
      maxY = maxYs.reduce((a, b) => a > b ? a : b);
    }
    for (final note in bData.noteNodes) {
      if (note.offset.dx < minX) minX = note.offset.dx;
      if (note.offset.dy < minY) minY = note.offset.dy;
      if (note.offset.dx + note.width > maxX) {
        maxX = note.offset.dx + note.width;
      }
      if (note.offset.dy + 120 > maxY) maxY = note.offset.dy + 120;
    }

    final contentCenterX = (minX + maxX) / 2;
    final contentCenterY = (minY + maxY) / 2;

    final tx = viewSize.width / 2 - contentCenterX;
    final ty = viewSize.height / 2 - contentCenterY;
    _transformController.value = Matrix4.translationValues(tx, ty, 0);
  }

  Offset _localToBoard(Offset localPos) {
    final inverse = Matrix4.inverted(_transformController.value);
    return MatrixUtils.transformPoint(inverse, localPos);
  }

  /// 把指针全局坐标转换为视口 (未缩放) 坐标 —— 平移量与缩放焦点都在视口空间，
  /// 不能用 scale 手势的 localFocalPoint (那是被画布矩阵变换过的坐标)
  Offset _viewportFocalOf(Offset globalPos) {
    final box = context.findRenderObject() as RenderBox?;
    return box != null ? box.globalToLocal(globalPos) : globalPos;
  }

  /// 以视口焦点为不动点缩放画布矩阵 (nextAnchor 随双指质心同步平移)
  Matrix4 _boardScaleAround(
    double targetScale,
    Offset anchor, {
    Offset? nextAnchor,
  }) {
    final current = _transformController.value;
    final scale = targetScale.clamp(kBoardMinScale, kBoardMaxScale);
    final scenePoint = MatrixUtils.transformPoint(
      Matrix4.inverted(current),
      anchor,
    );
    final destination = nextAnchor ?? anchor;
    return Matrix4.identity()
      ..storage[0] = scale
      ..storage[5] = scale
      ..storage[10] = 1.0
      ..storage[12] = destination.dx - scenePoint.dx * scale
      ..storage[13] = destination.dy - scenePoint.dy * scale
      ..storage[15] = 1.0;
  }

  /// 全画板双指手势开始：图片、便签与空白背景共用同一入口。
  void _handleBoardScaleStart(ScaleStartDetails details) {
    // Listener 的中键/右键/空格/漫游工具路径已接管平移时不重复应用
    if (_isBoardDragging || _wireDrag.value != null) return;
    _lastViewportFocal = _viewportFocalOf(details.focalPoint);
    _lastGestureScale = 1;
    _gesturePointerCount = details.pointerCount;
  }

  /// 双指捏合以质心为不动点缩放，质心移动即双指平移。
  /// 不丢弃微小增量，否则缓慢捏合时每帧都低于阈值会导致完全不缩放。
  void _handleBoardScaleUpdate(ScaleUpdateDetails details) {
    if (_isBoardDragging || _wireDrag.value != null) return;
    if (!details.scale.isFinite || details.scale <= 0) return;
    final viewportFocal = _viewportFocalOf(details.focalPoint);
    if (_gesturePointerCount == details.pointerCount) {
      _transformController.value = _boardScaleAround(
        _transformController.value.storage[0] *
            details.scale /
            _lastGestureScale,
        _lastViewportFocal,
        nextAnchor: viewportFocal,
      );
    }
    _lastViewportFocal = viewportFocal;
    _lastGestureScale = details.scale;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleBoardScaleEnd(ScaleEndDetails details) {
    _gesturePointerCount = 0;
    _lastGestureScale = 1;
  }

  Offset _globalToBoard(Offset globalPos) {
    final box = context.findRenderObject() as RenderBox?;
    final local = box != null ? box.globalToLocal(globalPos) : globalPos;
    return _localToBoard(local);
  }

  Future<void> _handlePaste() async {
    try {
      final (imageBytes, fileName) = await widget.viewModel.canvas
          .readClipboardImage();
      if (imageBytes == null || imageBytes.isEmpty) return;

      // 与工作台全局 Ctrl+V 行为对齐：携带 NovelAI 元数据则优先弹窗检查，
      // 而不是直接落成画板参考图节点
      final metadata = await widget.viewModel.canvas.parseImageMetadata(
        imageBytes,
      );
      if (metadata != null && metadata.hasData && mounted) {
        await MetadataReaderDialog.show(
          context,
          metadata: metadata,
          imageBytes: imageBytes,
          fileName: fileName ?? context.l10n.studioClipboardImageDefaultName,
          viewModel: widget.viewModel,
        );
        return;
      }

      final boardPos = _localToBoard(_lastPointerLocal);
      await widget.viewModel.board.importReferenceImageFromBytes(
        imageBytes,
        fileName: fileName,
        dropPosition: boardPos,
      );
      if (mounted) {
        showCanvasSnackBar(context, context.l10n.boardPastedImage);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;

    return ListenableBuilder(
      listenable: viewModel.board,
      builder: (context, _) {
        final boardData = viewModel.board.boardData;
        if (_focusedNoteIds.isNotEmpty) {
          _focusedNoteIds.removeWhere(
            (id) => !boardData.noteNodes.any((n) => n.id == id),
          );
        }
        final colors = context.colors;

        return LayoutBuilder(
          builder: (context, constraints) {
            if (_viewportSize != constraints.biggest) {
              _viewportSize = constraints.biggest;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _updateImageViewport();
              });
            }
            if (!_hasInitialCentered &&
                constraints.maxWidth > 0 &&
                constraints.maxHeight > 0) {
              _hasInitialCentered = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _applyInitialViewport(constraints.biggest);
              });
            }

            final canAcceptDrop =
                (ModalRoute.of(context)?.isCurrent ?? true) &&
                TickerMode.valuesOf(context).enabled;
            return DropTarget(
              enable: canAcceptDrop,
              onDragEntered: (_) {
                if (!canAcceptDrop) return;
                setState(() => _isDraggingExternalOver = true);
              },
              onDragExited: (_) =>
                  setState(() => _isDraggingExternalOver = false),
              onDragDone: (details) async {
                setState(() => _isDraggingExternalOver = false);
                if (!canAcceptDrop) return;
                final dropPos = _localToBoard(details.localPosition);
                for (final file in details.files) {
                  final bytes = await file.readAsBytes();
                  if (bytes.isNotEmpty) {
                    await viewModel.board.importReferenceImageFromBytes(
                      bytes,
                      fileName: file.name,
                      dropPosition: dropPos,
                    );
                    if (context.mounted) {
                      showCanvasSnackBar(
                        context,
                        context.l10n.boardImportedReferenceNamed(file.name),
                      );
                    }
                    break;
                  }
                }
              },
              child: DragTarget<NaiGeneratedImage>(
                onAcceptWithDetails: (details) {
                  final boardPos = _globalToBoard(details.offset);
                  viewModel.board.addImageNodeToBoard(
                    details.data,
                    position: boardPos,
                  );
                  showCanvasSnackBar(
                    context,
                    context.l10n.boardAddedHistoryImage,
                  );
                },
                builder: (context, candidateData, rejectedData) {
                  final isInternalDragOver = candidateData.isNotEmpty;

                  return MouseRegion(
                    onHover: (e) => _lastPointerLocal = e.localPosition,
                    child: Container(
                      color: colors.canvasBackground,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // 1. 无限大画布 InteractiveViewer (支持全向无界漫游与鼠标光标不动点缩放)
                          Listener(
                            onPointerSignal: _handlePointerSignal,
                            onPointerDown: (e) {
                              _boardPointers.add(e.pointer);
                              if (_boardPointers.length > 1) {
                                // 漫游工具也必须让双指交给 scale，而非叠加两份位移。
                                _isBoardDragging = false;
                              } else if (e.buttons == kSecondaryMouseButton ||
                                  e.buttons == kMiddleMouseButton ||
                                  _isSpacePressed ||
                                  _isPanMode) {
                                _isBoardDragging = true;
                              }
                            },
                            onPointerMove: (e) {
                              if (_isBoardDragging && _wireDrag.value == null) {
                                final currentMatrix =
                                    _transformController.value;
                                final newMatrix = Matrix4.copy(currentMatrix);
                                newMatrix.storage[12] += e.localDelta.dx;
                                newMatrix.storage[13] += e.localDelta.dy;
                                _transformController.value = newMatrix;
                              }
                            },
                            onPointerUp: (e) {
                              _boardPointers.remove(e.pointer);
                              _isBoardDragging = false;
                            },
                            onPointerCancel: (e) {
                              _boardPointers.remove(e.pointer);
                              _isBoardDragging = false;
                            },
                            child: InteractiveViewer(
                              transformationController: _transformController,
                              // 关键：不把子树压到视口大小，否则 6000x6000 画布内
                              // 所有节点的命中测试全部失效 (卡片不可拖/删/圈选)
                              constrained: false,
                              boundaryMargin: const EdgeInsets.all(
                                double.infinity,
                              ),
                              minScale: kBoardMinScale,
                              maxScale: kBoardMaxScale,
                              panEnabled: false,
                              scaleEnabled: false,
                              child: AppScaleGestureRegion(
                                multitouchOnly: true,
                                onScaleStart: _handleBoardScaleStart,
                                onScaleUpdate: _handleBoardScaleUpdate,
                                onScaleEnd: _handleBoardScaleEnd,
                                child: Container(
                                  width: kBoardCanvasSize,
                                  height: kBoardCanvasSize,
                                  color: colors.canvasBackground,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      // 网格点阵放入独立 RepaintBoundary 兄弟层，拖拽/缩放卡片时不再标脏重绘网格
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: RepaintBoundary(
                                            child: CustomPaint(
                                              isComplex: true,
                                              painter: BoardGridPainter(
                                                dotColor: colors.borderHover,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      // 背景保留单指漫游 → 加指捏合的连续手势。
                                      // 节点上的双指则交给上层 multitouchOnly 入口；
                                      // 二者通过竞技场互斥，不重复写入矩阵。
                                      Positioned.fill(
                                        child: AppScaleGestureRegion(
                                          onTap: () => viewModel.board
                                              .selectAnnotationId(null),
                                          onScaleStart: _handleBoardScaleStart,
                                          onScaleUpdate:
                                              _handleBoardScaleUpdate,
                                          onScaleEnd: _handleBoardScaleEnd,
                                          child: const SizedBox.expand(),
                                        ),
                                      ),

                                      ValueListenableBuilder<
                                        ({Rect bounds, double scale})
                                      >(
                                        valueListenable: _imageViewport,
                                        builder: (context, viewport, _) => Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            for (final imgNode
                                                in boardData.imageNodes)
                                              if (viewport.bounds.overlaps(
                                                    Rect.fromLTWH(
                                                      imgNode.offset.dx,
                                                      imgNode.offset.dy,
                                                      imgNode.width,
                                                      imgNode.height + 32,
                                                    ),
                                                  ) ||
                                                  _liveOverlays
                                                      .value
                                                      .nodeOffsets
                                                      .containsKey(
                                                        imgNode.id,
                                                      ) ||
                                                  _liveOverlays.value.nodeSizes
                                                      .containsKey(imgNode.id))
                                                BoardImageCard(
                                                  key: ValueKey(imgNode.id),
                                                  viewModel: viewModel,
                                                  imageNode: imgNode,
                                                  decodeScale: viewport.scale,
                                                  toolMode: _toolMode,
                                                  isPanMode: _isPanMode,
                                                  isWireDragging:
                                                      _isWireDragging,
                                                  live: _liveApi,
                                                  onStartWireFromImage:
                                                      (anchor) =>
                                                          _beginWireDragFromImage(
                                                            imgNode.id,
                                                            anchor,
                                                          ),
                                                  onUpdateWire:
                                                      _updateWireFromGlobal,
                                                  onEndWire: _endWireDrag,
                                                ),

                                            // 1.2 便利贴节点渲染 (与图片卡共用视口裁剪，拖拽/缩放/聚焦时保活)
                                            for (final noteNode
                                                in boardData.noteNodes)
                                              if (viewport.bounds.overlaps(
                                                    Rect.fromLTWH(
                                                      noteNode.offset.dx,
                                                      noteNode.offset.dy,
                                                      noteNode.width,
                                                      noteNode.height,
                                                    ),
                                                  ) ||
                                                  _liveOverlays
                                                      .value
                                                      .nodeOffsets
                                                      .containsKey(
                                                        noteNode.id,
                                                      ) ||
                                                  _liveOverlays.value.nodeSizes
                                                      .containsKey(
                                                        noteNode.id,
                                                      ) ||
                                                  _focusedNoteIds.contains(
                                                    noteNode.id,
                                                  ))
                                                BoardNoteCard(
                                                  key: ValueKey(noteNode.id),
                                                  controller: viewModel.board,
                                                  noteNode: noteNode,
                                                  live: _liveApi,
                                                  onFocusChanged: (hasFocus) {
                                                    if (hasFocus) {
                                                      _focusedNoteIds.add(
                                                        noteNode.id,
                                                      );
                                                    } else {
                                                      _focusedNoteIds.remove(
                                                        noteNode.id,
                                                      );
                                                    }
                                                  },
                                                  onStartWireFromNote:
                                                      (anchor) =>
                                                          _beginWireDragFromNote(
                                                            noteNode.id,
                                                            anchor,
                                                          ),
                                                  onUpdateWire:
                                                      _updateWireFromGlobal,
                                                  onEndWire: _endWireDrag,
                                                ),
                                          ],
                                        ),
                                      ),

                                      // 1.3 连线前景层隔离在独立 RepaintBoundary，拖拽时零波及卡片/网格
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: RepaintBoundary(
                                            child: CustomPaint(
                                              painter: BoardWirePainter(
                                                boardData: boardData,
                                                liveOverlays: _liveOverlays,
                                                wireDrag: _wireDrag,
                                                dragColor: colors.primary,
                                                repaint: _wireRepaintListenable,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 2. 拖入高亮指示器 (外部文件或内部 History 拖入)
                          AppDropTargetOverlay(
                            isDragging:
                                _isDraggingExternalOver || isInternalDragOver,
                            title: isInternalDragOver
                                ? context.l10n.boardDropInternalHint
                                : context.l10n.boardDropExternalHint,
                          ),

                          // 3. 顶部居中浮动工具坞
                          Positioned(
                            top: 14,
                            left: 12,
                            right: 12,
                            child: Center(
                              child: BoardAnnotationToolbar(
                                toolMode: _toolMode,
                                isPanMode: _isPanMode,
                                onToolModeChanged: (mode) {
                                  setState(() {
                                    _toolMode = mode;
                                    _isPanMode = false;
                                  });
                                },
                                onPanModeToggled: () {
                                  setState(() {
                                    _isPanMode = !_isPanMode;
                                  });
                                },
                                onResetView: () =>
                                    _centerViewport(constraints.biggest),
                                onAddNote: () {
                                  final pos = _localToBoard(
                                    Offset(
                                      constraints.maxWidth / 2 + 100,
                                      constraints.maxHeight / 2 - 50,
                                    ),
                                  );
                                  viewModel.board.addNoteNode(position: pos);
                                },
                                onImportImage: () =>
                                    pickAndImportReferenceImage(
                                      context,
                                      viewModel,
                                      dropPosition: _localToBoard(
                                        const Offset(400, 300),
                                      ),
                                    ),
                                onPasteImage: _handlePaste,
                                onPickHistoryReference:
                                    MediaQuery.sizeOf(context).width < 900
                                    ? () => _showMobileHistoryReferenceSheet(
                                        context,
                                      )
                                    : null,
                              ),
                            ),
                          ),

                          // 4. 底部右下角操作浮动坞
                          Positioned(
                            bottom: 18,
                            right: 18,
                            child: AppFloatingDock(
                              padding: const EdgeInsets.all(4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppActionButton(
                                    icon: Icons.close_rounded,
                                    label: context.l10n.boardExitAnnotation,
                                    variant: AppActionButtonVariant.ghost,
                                    onPressed: () => viewModel.board
                                        .setAnnotatingImage(false),
                                  ),
                                  const SizedBox(width: 6),
                                  AppActionButton(
                                    icon: Icons.smart_toy_outlined,
                                    label: context.l10n.boardSendAllToAi,
                                    variant: AppActionButtonVariant.primary,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    onPressed: () =>
                                        viewModel.board.sendAnnotationsToChat(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------- 窄屏历史参考图选择器 -------------------------

  Future<void> _showMobileHistoryReferenceSheet(BuildContext context) {
    final gallery = widget.viewModel.canvas.gallery;
    final selectedId = widget.viewModel.canvas.selectedImage?.id;
    final colors = context.colors;
    final l10n = context.l10n;

    return showAppBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.65,
      header: Row(
        children: [
          Icon(Icons.collections_outlined, size: 16, color: colors.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              l10n.annotHistoryTitle.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppBadge.pill(
            label: '${gallery.length}',
            variant: AppBadgeVariant.primary,
            fontSize: 11,
          ),
        ],
      ),
      builder: (sheetContext) {
        if (gallery.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            child: AppEmptyState(
              icon: Icons.photo_library_outlined,
              title: l10n.annotHistoryEmpty,
              isCompact: true,
            ),
          );
        }
        return GridView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.85,
          ),
          itemCount: gallery.length,
          itemBuilder: (_, index) {
            final item = gallery[index];
            final isSelected = item.id == selectedId;
            final thumb =
                item.thumbnailBytes ??
                (item.bytes.isNotEmpty ? item.bytes : null);
            return AppTactileSurface(
              tier: AppTactileTier.card,
              onTap: () {
                widget.viewModel.board.addImageNodeToBoard(item);
                Navigator.of(sheetContext).pop();
                showCanvasSnackBar(context, l10n.annotHistoryAddedAsReference);
              },
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Container(
                padding: const EdgeInsets.all(1.0),
                decoration: BoxDecoration(
                  color: colors.mutedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: isSelected ? colors.primary : colors.borderDefault,
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.sm - 1.0),
                  child: thumb != null && thumb.isNotEmpty
                      ? Image.memory(
                          thumb,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          cacheWidth: 240,
                        )
                      : Icon(Icons.image_outlined, color: colors.textMuted),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------- 连线拖拽与落点命中 -------------------------

  /// 从便利贴端口开始拉线 (锚点由便签卡计算传入)
  void _beginWireDragFromNote(String noteId, Offset anchorBoardPos) {
    _wireDrag.value = BoardWireDragState(
      noteId: noteId,
      startBoardPos: anchorBoardPos,
    );
    _isWireDragging.value = true;
  }

  /// 从图片卡片顶栏端口开始拉线 (锚点由图片卡计算传入)
  void _beginWireDragFromImage(String imageId, Offset anchorBoardPos) {
    _wireDrag.value = BoardWireDragState(
      imageId: imageId,
      startBoardPos: anchorBoardPos,
    );
    _isWireDragging.value = true;
  }

  /// 拖拽连线中：把指针全局坐标转换为画布坐标，仅重绘连线层
  void _updateWireFromGlobal(Offset globalPos) {
    final drag = _wireDrag.value;
    if (drag == null) return;
    _wireDrag.value = drag.withCurrent(_globalToBoard(globalPos));
  }

  /// 松手结束连线：对落点做命中测试 (选区/图钉)，未命中则取消
  void _endWireDrag() {
    final drag = _wireDrag.value;
    if (drag == null) return;
    _wireDrag.value = null;
    _isWireDragging.value = false;

    final viewModel = widget.viewModel;
    final hit = _findWireDropAnnotation(drag.currentBoardPos);

    if (drag.noteId != null) {
      if (hit != null) {
        viewModel.board.connectNoteToAnnotation(
          drag.noteId!,
          hit.imageId,
          hit.annotationId,
        );
      } else {
        // 落空取消连线，不误断既有连接 (断开请用便签顶栏的断开按钮)
        if (mounted) {
          showCanvasSnackBar(context, context.l10n.boardWireMissedTarget);
        }
      }
      return;
    }

    if (drag.imageId != null) {
      if (hit != null) {
        // 参考图连线到选区/锚点：重复拖到同一目标即断开 (toggle)，支持一对多
        viewModel.board.toggleImageLinkToAnnotation(
          drag.imageId!,
          hit.imageId,
          hit.annotationId,
        );
      } else {
        if (mounted) {
          showCanvasSnackBar(context, context.l10n.boardWireMissedTarget);
        }
      }
    }
  }

  /// 连线落点命中测试：优先命中小目标 (图钉锚点)，再命中选框选区
  _WireDropTarget? _findWireDropAnnotation(Offset boardPos) {
    final bData = widget.viewModel.board.boardData;
    final live = _liveOverlays.value;
    for (var i = bData.imageNodes.length - 1; i >= 0; i--) {
      final imgNode = bData.imageNodes[i];

      // 1. 图钉锚点 (半径容差命中)
      for (final ann in imgNode.annotations) {
        if (ann.type == AnnotationType.point && ann.point != null) {
          final anchor = boardAnnotationAnchor(imgNode, ann, live: live);
          if ((boardPos - anchor).distance <= 22) {
            return _WireDropTarget(
              imageId: imgNode.id,
              annotationId: ann.id,
              annotation: ann,
            );
          }
        }
      }

      // 2. 选框选区 (包围盒命中，带少量外扩容差)
      for (final ann in imgNode.annotations) {
        if (ann.type == AnnotationType.rect && ann.rect != null) {
          final bounds = boardAnnotationRectBounds(imgNode, ann, live: live);
          if (bounds != null && bounds.inflate(6).contains(boardPos)) {
            return _WireDropTarget(
              imageId: imgNode.id,
              annotationId: ann.id,
              annotation: ann,
            );
          }
        }
      }
    }
    return null;
  }
}

/// 连线落点命中结果
class _WireDropTarget {
  final String imageId;
  final String annotationId;
  final ImageAnnotation annotation;

  const _WireDropTarget({
    required this.imageId,
    required this.annotationId,
    required this.annotation,
  });
}

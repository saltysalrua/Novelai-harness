import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/annotation_overlay_renderer.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/safe_change_notifier_mixin.dart';

part 'board_controller_actions.dart';

/// 自由大画布领域控制器的宿主回调接口。
///
/// 阶段 4D 试点契约 (plans/stage_4d_controller_decision_gate.md §7)：
/// Controller 不持有 StudioViewModel 全貌，仅经本接口触达宿主。
/// 其中 [boardSelectedImage] / [onBoardSelectedImageChanged] /
/// [ensureBoardImageLoaded] / [boardImagePersistenceEnabled] /
/// [boardSaveDirectory] 属宿主共享底座 (决策门 §8：Controller 不得私有化复制)，
/// 其余为决策门点名的最小回调三项 (sendChatMessage / onBoardStatus /
/// requestGlobalNotify)。跨画布模式互斥由底层 [CanvasModeController] 统一承载。
abstract interface class BoardControllerHost {
  /// 宿主当前选中的图片 (共享底座只读)
  NaiGeneratedImage? get boardSelectedImage;

  /// 批注模式需要切换选中图片时回写宿主 (仅回写引用，不加载字节、不广播)
  void onBoardSelectedImageChanged(NaiGeneratedImage image);

  /// 确保大图字节已载入内存 (走宿主共享字节缓存 imageBytesNotifier)
  Future<Uint8List?> ensureBoardImageLoaded(NaiGeneratedImage image);

  /// 发送对话消息到 Agent 对话流 (sendAnnotationsToChat 出口)
  Future<void> sendChatMessage(String text, {List<AgentMessageImage>? images});

  /// 大画布状态消息通道 (宿主侧生成展示；当前预留)
  void onBoardStatus(String message);

  /// 图片持久化开关 (布局落盘判定)
  bool get boardImagePersistenceEnabled;

  /// 存储根目录 (布局落盘判定)
  String get boardSaveDirectory;

  /// 借用宿主全局广播刷新 UI (试点期通知策略，决策门 §4-3 推荐方案)
  void requestGlobalNotify();
}

/// 自由大画布领域控制器：图片节点 / 便利贴 / 批注选区 / 连线与布局持久化。
///
/// 阶段 4D 批准的唯一拆分试点，整域自 studio_vm_annotations.dart (930 行)
/// 平移而来，方法签名保持不变；宿主经 [BoardControllerHost] 最小接口交互。
///
/// 通知策略：
/// - 画板内部节点/连线/选区/便签等变更仅经 [notifyListeners] 触发局部 `super.notifyListeners()`，
///   由 [FreeformAnnotationBoard] 局部重建消费，不触发宿主全局刷新；
/// - 批注模式开关切换或宿主选中图片历史批注变更时经 [_broadcastShell] 同步触发
///   局部通知与 [BoardControllerHost.requestGlobalNotify]。
///
/// 迟到写入防护：dispose 后所有广播与宿主回调用 [isAlive] 卫语句拦截，
/// 异步链 (await 仓库落盘 / 字节解码) 在恢复执行前必须复查存活状态。
abstract class _BoardControllerBase extends ChangeNotifier
    with SafeChangeNotifierMixin {
  _BoardControllerBase({
    required this._host,
    required this._repository,
    CanvasModeController? canvasMode,
  }) : _canvasMode = canvasMode ?? CanvasModeController(),
       _ownsCanvasMode = canvasMode == null {
    _wasAnnotating = _canvasMode.isBoardAnnotating;
    _canvasMode.addListener(_onCanvasModeChanged);
  }

  final BoardControllerHost _host;
  final NovelAiRepository _repository;
  final CanvasModeController _canvasMode;
  final bool _ownsCanvasMode;

  /// 上一次观测到的批注态（用于识别被其他画布模式抢占退出）
  bool _wasAnnotating = false;

  /// 当前高亮选中的批注 ID
  String? _activeAnnotationId;

  /// 当前自由大画布上的完整节点与连接数据
  CanvasBoardData? _boardData;

  /// 大画布布局持久化防抖计时器 (拖拽/缩放/移动后延迟落盘)
  Timer? _boardSaveDebounceTimer;

  /// 连线便利贴打字时同步主图批注的防抖计时器 (避免每次击键写盘)
  Timer? _annotationPersistDebounceTimer;
  ({String imageId, List<ImageAnnotation> annotations})?
  _pendingAnnotationPersist;

  /// 是否正在画板上批注当前选中的图片
  bool get isAnnotatingImage => _canvasMode.isBoardAnnotating;

  void _onCanvasModeChanged() {
    final nowAnnotating = _canvasMode.isBoardAnnotating;
    final exitedExternally = _wasAnnotating && !nowAnnotating;
    _wasAnnotating = nowAnnotating;
    if (exitedExternally) {
      _activeAnnotationId = null;
      notifyListeners();
    }
  }

  /// 当前高亮选中的批注 ID (用于高亮选区与卡片定位)
  String? get activeAnnotationId => _activeAnnotationId;

  /// 当前大画布完整数据 (无数据时按当前选中/历史首图懒初始化)
  CanvasBoardData get boardData {
    if (_boardData == null) {
      _initBoardData();
    }
    return _boardData!;
  }

  // ------------------------- 宿主交互封装 -------------------------

  /// 同步触发局部通知与宿主壳全局广播 (批注模式切换、历史选图批注变更等)
  void _broadcastShell() {
    if (!isAlive) return;
    notifyListeners();
    _host.requestGlobalNotify();
  }

  /// 当前大画布布局防抖落盘 (仅图片持久化开启时生效)
  void _scheduleBoardSave() {
    if (!_host.boardImagePersistenceEnabled ||
        _host.boardSaveDirectory.isEmpty) {
      return;
    }
    _boardSaveDebounceTimer?.cancel();
    _boardSaveDebounceTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_flushBoardSave());
    });
  }

  /// 立即写入当前大画布布局 (dispose 与退出持久化时调用)
  Future<void> _flushBoardSave() async {
    final bData = _boardData;
    if (bData == null) return;
    await _repository.saveBoardLayout(
      bData,
      saveDir: _host.boardSaveDirectory,
      enabled: _host.boardImagePersistenceEnabled,
    );
  }

  void _scheduleAnnotationPersist(
    String imageId,
    List<ImageAnnotation> annotations,
  ) {
    final pending = _pendingAnnotationPersist;
    if (pending != null && pending.imageId != imageId) {
      unawaited(_flushAnnotationPersist());
    }
    _pendingAnnotationPersist = (imageId: imageId, annotations: annotations);
    _annotationPersistDebounceTimer?.cancel();
    _annotationPersistDebounceTimer = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_flushAnnotationPersist()),
    );
  }

  Future<void> _flushAnnotationPersist() async {
    _annotationPersistDebounceTimer?.cancel();
    _annotationPersistDebounceTimer = null;
    final pending = _pendingAnnotationPersist;
    if (pending == null) return;
    _pendingAnnotationPersist = null;
    await _repository.updateImageAnnotations(
      imageId: pending.imageId,
      annotations: pending.annotations,
      saveDir: _host.boardSaveDirectory,
      enablePersistence: _host.boardImagePersistenceEnabled,
    );
  }

  /// 仅当存在未落盘的大画布/批注防抖修改时立即冲刷，无修改时零写盘。
  Future<void> flushPendingSaves() async {
    final tasks = <Future<void>>[];
    final boardTimer = _boardSaveDebounceTimer;
    if (boardTimer != null && boardTimer.isActive) {
      boardTimer.cancel();
      _boardSaveDebounceTimer = null;
      tasks.add(_flushBoardSave());
    }
    final annotationTimer = _annotationPersistDebounceTimer;
    if (annotationTimer != null && annotationTimer.isActive) {
      annotationTimer.cancel();
      _annotationPersistDebounceTimer = null;
      tasks.add(_flushAnnotationPersist());
    }
    if (tasks.isNotEmpty) {
      await Future.wait(tasks);
    }
  }

  // ------------------------- 生命周期 -------------------------

  @override
  void dispose() {
    markDisposed();
    // 仅当存在未落盘的大画布/批注防抖修改时立即冲刷，避免无修改或已 flush 后重复写盘
    final hasPendingBoardSave = _boardSaveDebounceTimer?.isActive ?? false;
    _boardSaveDebounceTimer?.cancel();
    _boardSaveDebounceTimer = null;
    final hasPendingAnnotationSave =
        (_annotationPersistDebounceTimer?.isActive ?? false) ||
        _pendingAnnotationPersist != null;
    _annotationPersistDebounceTimer?.cancel();
    _annotationPersistDebounceTimer = null;
    if (hasPendingBoardSave) {
      unawaited(_flushBoardSave());
    }
    if (hasPendingAnnotationSave) {
      unawaited(_flushAnnotationPersist());
    }
    _canvasMode.removeListener(_onCanvasModeChanged);
    if (_ownsCanvasMode) {
      _canvasMode.dispose();
    }
    super.dispose();
  }

  /// 宿主启动时注入持久化恢复的画布布局 (init 流程)
  void restoreLayout(CanvasBoardData data) {
    _boardData = data;
  }

  /// 宿主关闭图片持久化时丢弃内存布局 (不删除磁盘文件，重开开关后可再恢复)
  void discardLayout() {
    _boardData = null;
  }

  /// 历史图片删除/清空后同步大画布：
  /// 移除指向已删历史图片的节点 (主图节点可选替换为新选中图)、
  /// 解绑指向已删节点的便签连接与参考图连线。
  void pruneHistoryNodes(
    Set<String> historyImageIds, {
    NaiGeneratedImage? mainReplacement,
  }) {
    final bData = _boardData;
    if (bData == null) return;
    final hasMatch = bData.imageNodes.any(
      (n) => historyImageIds.contains(n.image.id),
    );
    if (!hasMatch) return;

    final remainingNodes = <CanvasImageNode>[];
    for (final node in bData.imageNodes) {
      if (historyImageIds.contains(node.image.id)) {
        if (node.isMain && mainReplacement != null) {
          remainingNodes.add(
            node.copyWith(
              image: mainReplacement,
              annotations: mainReplacement.annotations,
            ),
          );
        }
        // 非主图节点或无替代图时直接移除
      } else {
        remainingNodes.add(node);
      }
    }

    final removedNodeIds = bData.imageNodes
        .where((n) => !remainingNodes.any((rem) => rem.id == n.id))
        .map((n) => n.id)
        .toSet();

    final updatedNotes = bData.noteNodes.map((n) {
      if (removedNodeIds.contains(n.targetImageId)) {
        return n.copyWith(clearConnection: true);
      }
      return n;
    }).toList();

    final updatedLinks = bData.imageLinks
        .where(
          (l) =>
              !removedNodeIds.contains(l.sourceImageId) &&
              !removedNodeIds.contains(l.targetImageId),
        )
        .toList();

    _boardData = bData.copyWith(
      imageNodes: remainingNodes,
      noteNodes: updatedNotes,
      imageLinks: updatedLinks,
    );
    _scheduleBoardSave();
  }

  // ------------------------- 批注模式 -------------------------

  /// 初始化或重置大画布数据 (依据宿主选中图或历史首图)
  void _initBoardData() {
    final mainImg =
        _host.boardSelectedImage ??
        (_repository.history.isNotEmpty ? _repository.history.first : null);

    final imageNodes = <CanvasImageNode>[];
    final noteNodes = <CanvasNoteNode>[];

    if (mainImg != null) {
      final imgW = (mainImg.params.width).toDouble();
      final imgH = (mainImg.params.height).toDouble();
      final scale = 480.0 / (imgH > 0 ? imgH : 1024.0);
      final displayW = imgW * scale;
      final displayH = 480.0;

      final mainNode = CanvasImageNode(
        id: 'main-${mainImg.id}',
        image: _boardImageSnapshot(mainImg),
        offset: const Offset(3000, 3000),
        width: displayW,
        height: displayH,
        isMain: true,
        annotations: mainImg.annotations,
      );
      imageNodes.add(mainNode);

      // 为既有批注自动创建对应的便利贴
      var noteY = 3000.0;
      for (var i = 0; i < mainImg.annotations.length; i++) {
        final ann = mainImg.annotations[i];
        noteNodes.add(
          CanvasNoteNode(
            id: 'note-${ann.id}',
            text: ann.note,
            offset: Offset(3000 + displayW + 60, noteY),
            colorIndex: ann.colorIndex,
            targetImageId: mainNode.id,
            targetAnnotationId: ann.id,
          ),
        );
        noteY += 140.0;
      }
    }

    _boardData = CanvasBoardData(
      imageNodes: imageNodes,
      noteNodes: noteNodes,
      viewScale: 1.0,
      viewTx: 0.0,
      viewTy: 0.0,
    );
    _scheduleBoardSave();
  }

  /// 开启或退出批注模式 (可指定切换到特定图片)
  ///
  /// 退出时保留大画布数据，下次进入原样恢复；仅当画布不存在或
  /// 目标主图发生变化时才重建，避免清空用户手工摆放的布局。
  void setAnnotatingImage(bool annotating, {String? targetImageId}) {
    if (!isAlive) return;
    NaiGeneratedImage? target;
    if (targetImageId != null) {
      target = _repository.history
          .where((img) => img.id == targetImageId)
          .firstOrNull;
      if (target != null) {
        _host.onBoardSelectedImageChanged(target);
      }
    }
    if (isAnnotatingImage == annotating && targetImageId == null) return;

    // 经由底层 CanvasModeController 统一切换，自动互斥退出水印/角色定位模式
    if (annotating) {
      _wasAnnotating = true;
      _canvasMode.enter(CanvasInteractionMode.boardAnnotation);
      final bData = _boardData;
      final mainImg = target ?? _host.boardSelectedImage;
      final currentMainId = bData?.imageNodes
          .where((n) => n.isMain)
          .firstOrNull
          ?.image
          .id;
      final needsRebuild =
          bData == null || mainImg == null || currentMainId != mainImg.id;
      if (needsRebuild) {
        _initBoardData();
      }
    } else {
      // 保留画布数据供下次进入恢复，仅清理选中高亮
      _wasAnnotating = false;
      _canvasMode.exit(CanvasInteractionMode.boardAnnotation);
      _activeAnnotationId = null;
    }
    _broadcastShell();
  }

  /// 记录大画布视口矩阵 (InteractiveViewer 平移/缩放，仅更新数据并防抖落盘，
  /// 不触发广播 —— 视口由画板自身控制)
  void updateBoardViewport(double scale, double tx, double ty) {
    final bData = _boardData;
    if (bData == null) return;
    if (bData.viewScale == scale && bData.viewTx == tx && bData.viewTy == ty) {
      return;
    }
    _boardData = bData.copyWith(viewScale: scale, viewTx: tx, viewTy: ty);
    _scheduleBoardSave();
  }

  /// 选中指定批注 (用于高亮选区与卡片定位)
  void selectAnnotationId(String? id) {
    if (_activeAnnotationId == id) return;
    _activeAnnotationId = id;
    notifyListeners();
  }

  // ==================== 大画布节点与便利贴 CRUD ====================

  NaiGeneratedImage _boardImageSnapshot(NaiGeneratedImage image) =>
      image.displayFilePath == null
      ? image
      : image.copyWith(bytes: Uint8List(0));

  /// 添加一张参考图卡片到自由大画布中
  void addImageNodeToBoard(NaiGeneratedImage image, {Offset? position}) {
    if (_boardData == null) _initBoardData();
    final curData = boardData;
    final imgW = (image.params.width).toDouble();
    final imgH = (image.params.height).toDouble();
    final scale = 360.0 / (imgH > 0 ? imgH : 1024.0);
    final displayW = imgW * scale;
    final displayH = 360.0;

    final defaultPos =
        position ??
        Offset(
          curData.imageNodes.isEmpty
              ? 3000
              : curData.imageNodes.last.offset.dx +
                    curData.imageNodes.last.width +
                    60,
          curData.imageNodes.isEmpty ? 3000 : curData.imageNodes.last.offset.dy,
        );

    final newNode = CanvasImageNode(
      id: 'ref-${image.id}-${DateTime.now().millisecondsSinceEpoch}',
      image: _boardImageSnapshot(image),
      offset: defaultPos,
      width: displayW,
      height: displayH,
      // 参考卡片永远不占主图位：主图节点只由 _initBoardData 依据当前
      // 选中/生成图创建，画布无主图时也保持纯参考布局
      isMain: false,
      annotations: image.annotations,
    );

    _boardData = curData.copyWith(imageNodes: [...curData.imageNodes, newNode]);
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 调整图片卡片尺寸 (右下角缩放手柄拖拽结束的提交入口)
  void resizeImageNode(String nodeId, double width, double height) {
    if (_boardData == null) return;
    final w = width.clamp(kBoardImageCardMinWidth, kBoardCardMaxSize);
    final h = height.clamp(kBoardImageCardMinHeight, kBoardCardMaxSize);
    final updated = _boardData!.imageNodes.map((node) {
      if (node.id == nodeId) {
        return node.copyWith(width: w, height: h);
      }
      return node;
    }).toList();

    _boardData = _boardData!.copyWith(imageNodes: updated);
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 移动图片卡片位置
  void moveImageNode(String nodeId, Offset newOffset) {
    if (_boardData == null) return;
    final updated = _boardData!.imageNodes.map((node) {
      if (node.id == nodeId) {
        return node.copyWith(offset: newOffset);
      }
      return node;
    }).toList();

    _boardData = _boardData!.copyWith(imageNodes: updated);
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 移除图片卡片 (主图不可删除)
  void removeImageNode(String nodeId) {
    if (_boardData == null) return;
    final updated = _boardData!.imageNodes
        .where((n) => n.id != nodeId || n.isMain)
        .toList();

    // 同时解绑关联到该图片的便利贴与参考图连线
    final updatedNotes = _boardData!.noteNodes.map((n) {
      if (n.targetImageId == nodeId) {
        return n.copyWith(clearConnection: true);
      }
      return n;
    }).toList();

    final updatedLinks = _boardData!.imageLinks
        .where((l) => l.sourceImageId != nodeId && l.targetImageId != nodeId)
        .toList();

    _boardData = _boardData!.copyWith(
      imageNodes: updated,
      noteNodes: updatedNotes,
      imageLinks: updatedLinks,
    );
    notifyListeners();
    _scheduleBoardSave();
  }
}

class BoardController extends _BoardControllerBase
    with _BoardControllerActionsMixin {
  BoardController({
    required super.host,
    required super.repository,
    super.canvasMode,
  });
}

part of 'board_controller.dart';

/// 自由大画布批注、便签、连线与参考图导入操作分部
mixin _BoardControllerActionsMixin on _BoardControllerBase {
  /// 在指定图片节点上添加批注
  Future<void> addAnnotationToImageNode(
    String imageNodeId,
    ImageAnnotation annotation,
  ) async {
    if (_boardData == null) _initBoardData();
    CanvasImageNode? targetNode;

    final updatedNodes = _boardData!.imageNodes.map((node) {
      if (node.id == imageNodeId) {
        final newAnnList = [...node.annotations, annotation];
        targetNode = node.copyWith(annotations: newAnnList);
        return targetNode!;
      }
      return node;
    }).toList();

    // 自动为该选区生成一张相连的便利贴
    CanvasNoteNode? autoNote;
    if (targetNode != null) {
      final noteOffset = Offset(
        targetNode!.offset.dx + targetNode!.width + 40,
        targetNode!.offset.dy +
            (annotation.type == AnnotationType.rect && annotation.rect != null
                ? annotation.rect!.top * targetNode!.height
                : (annotation.point?.dy ?? 0.5) * targetNode!.height),
      );
      autoNote = CanvasNoteNode(
        id: 'note-${annotation.id}',
        text: annotation.note,
        offset: noteOffset,
        colorIndex: annotation.colorIndex,
        targetImageId: targetNode!.id,
        targetAnnotationId: annotation.id,
      );
    }

    _boardData = _boardData!.copyWith(
      imageNodes: updatedNodes,
      noteNodes: autoNote != null
          ? [..._boardData!.noteNodes, autoNote]
          : _boardData!.noteNodes,
    );

    // 先同步刷新 UI (避免选区/图钉松手时闪回旧位置)，再落盘
    _activeAnnotationId = annotation.id;
    notifyListeners();
    _scheduleBoardSave();

    // 同步到持久化仓库 (若为主图)
    if (targetNode != null && targetNode!.isMain) {
      await _repository.updateImageAnnotations(
        imageId: targetNode!.image.id,
        annotations: targetNode!.annotations,
        saveDir: _host.boardSaveDirectory,
        enablePersistence: _host.boardImagePersistenceEnabled,
      );
      if (!isAlive) return;
    }
  }

  /// 更新图片节点上的批注 (例如移动选区/锚点)
  Future<void> updateAnnotationInImageNode(
    String imageNodeId,
    ImageAnnotation annotation, {
    bool broadcast = true,
    bool debouncePersist = false,
  }) async {
    if (_boardData == null) return;
    CanvasImageNode? targetNode;

    final updatedNodes = _boardData!.imageNodes.map((node) {
      if (node.id == imageNodeId) {
        final updatedList = node.annotations.map((a) {
          if (a.id == annotation.id) return annotation;
          return a;
        }).toList();
        targetNode = node.copyWith(annotations: updatedList);
        return targetNode!;
      }
      return node;
    }).toList();

    _boardData = _boardData!.copyWith(imageNodes: updatedNodes);

    // 先同步刷新 UI (避免选区/图钉拖拽结束时闪回旧位置)，再落盘
    if (broadcast) {
      notifyListeners();
    }
    _scheduleBoardSave();

    // 同步到持久化仓库 (若为主图)
    if (targetNode != null && targetNode!.isMain) {
      if (debouncePersist) {
        _scheduleAnnotationPersist(
          targetNode!.image.id,
          targetNode!.annotations,
        );
        return;
      }
      if (_pendingAnnotationPersist?.imageId == targetNode!.image.id) {
        _annotationPersistDebounceTimer?.cancel();
        _annotationPersistDebounceTimer = null;
        _pendingAnnotationPersist = null;
      } else if (_pendingAnnotationPersist != null) {
        await _flushAnnotationPersist();
      }
      await _repository.updateImageAnnotations(
        imageId: targetNode!.image.id,
        annotations: targetNode!.annotations,
        saveDir: _host.boardSaveDirectory,
        enablePersistence: _host.boardImagePersistenceEnabled,
      );
      if (!isAlive) return;
    }
  }

  /// 软删除图片节点上的批注（返回恢复快照，到期由 [commitAnnotationRemoval] 落盘）
  ({
    ImageAnnotation annotation,
    int index,
    List<CanvasNoteNode> previousNotes,
    List<CanvasImageLink> previousLinks,
  })?
  softRemoveAnnotationFromImageNode(String imageNodeId, String annotationId) {
    if (_boardData == null) return null;
    ImageAnnotation? removed;
    var removedIndex = -1;
    final previousNotes = List<CanvasNoteNode>.of(_boardData!.noteNodes);
    final previousLinks = List<CanvasImageLink>.of(_boardData!.imageLinks);

    final updatedNodes = _boardData!.imageNodes.map((node) {
      if (node.id == imageNodeId) {
        final idx = node.annotations.indexWhere((a) => a.id == annotationId);
        if (idx >= 0) {
          removed = node.annotations[idx];
          removedIndex = idx;
          final updatedList = List<ImageAnnotation>.of(node.annotations)
            ..removeAt(idx);
          return node.copyWith(annotations: updatedList);
        }
      }
      return node;
    }).toList();

    if (removed == null) return null;

    final updatedNotes = _boardData!.noteNodes.map((n) {
      if (n.targetImageId == imageNodeId &&
          n.targetAnnotationId == annotationId) {
        return n.copyWith(clearConnection: true);
      }
      return n;
    }).toList();

    final updatedLinks = _boardData!.imageLinks
        .where(
          (l) =>
              !(l.targetImageId == imageNodeId &&
                  l.targetAnnotationId == annotationId),
        )
        .toList();

    _boardData = _boardData!.copyWith(
      imageNodes: updatedNodes,
      noteNodes: updatedNotes,
      imageLinks: updatedLinks,
    );
    if (_activeAnnotationId == annotationId) {
      _activeAnnotationId = null;
    }
    notifyListeners();
    return (
      annotation: removed!,
      index: removedIndex,
      previousNotes: previousNotes,
      previousLinks: previousLinks,
    );
  }

  /// 撤回软删除的批注
  void restoreAnnotationToImageNode(
    String imageNodeId, {
    required ImageAnnotation annotation,
    required int index,
    required List<CanvasNoteNode> previousNotes,
    required List<CanvasImageLink> previousLinks,
  }) {
    if (_boardData == null) return;
    final updatedNodes = _boardData!.imageNodes.map((node) {
      if (node.id == imageNodeId &&
          !node.annotations.any((a) => a.id == annotation.id)) {
        final list = List<ImageAnnotation>.of(node.annotations);
        list.insert(index.clamp(0, list.length), annotation);
        return node.copyWith(annotations: list);
      }
      return node;
    }).toList();

    // 仅恢复原连接到该批注且当前仍存在的便签连线与参考图连线
    final currentNoteMap = {for (final n in _boardData!.noteNodes) n.id: n};
    final restoredNoteConnections = {
      for (final n in previousNotes)
        if (n.targetImageId == imageNodeId &&
            n.targetAnnotationId == annotation.id)
          n.id: n,
    };
    final updatedNotes = _boardData!.noteNodes.map((n) {
      final prev = restoredNoteConnections[n.id];
      if (prev != null && n.targetAnnotationId == null) {
        return n.copyWith(
          targetImageId: prev.targetImageId,
          targetAnnotationId: prev.targetAnnotationId,
        );
      }
      return n;
    }).toList();

    final existingLinkKeys = {
      for (final l in _boardData!.imageLinks)
        '${l.sourceImageId}:${l.targetImageId}:${l.targetAnnotationId}',
    };
    final restoredLinks = [
      ..._boardData!.imageLinks,
      for (final l in previousLinks)
        if (l.targetImageId == imageNodeId &&
            l.targetAnnotationId == annotation.id &&
            !existingLinkKeys.contains(
              '${l.sourceImageId}:${l.targetImageId}:${l.targetAnnotationId}',
            ))
          l,
    ];
    if (currentNoteMap.isNotEmpty) {
      _boardData = _boardData!.copyWith(
        imageNodes: updatedNodes,
        noteNodes: updatedNotes,
        imageLinks: restoredLinks,
      );
    } else {
      _boardData = _boardData!.copyWith(
        imageNodes: updatedNodes,
        imageLinks: restoredLinks,
      );
    }
    _activeAnnotationId = annotation.id;
    notifyListeners();
  }

  /// 提交批注删除（落盘大画布与主图持久化批注索引）
  Future<void> commitAnnotationRemoval(String imageNodeId) async {
    if (_boardData == null) return;
    _scheduleBoardSave();
    CanvasImageNode? targetNode;
    for (final node in _boardData!.imageNodes) {
      if (node.id == imageNodeId) {
        targetNode = node;
        break;
      }
    }
    if (targetNode != null && targetNode.isMain) {
      await _repository.updateImageAnnotations(
        imageId: targetNode.image.id,
        annotations: targetNode.annotations,
        saveDir: _host.boardSaveDirectory,
        enablePersistence: _host.boardImagePersistenceEnabled,
      );
    }
  }

  /// 删除图片节点上的批注
  Future<void> removeAnnotationFromImageNode(
    String imageNodeId,
    String annotationId,
  ) async {
    if (_boardData == null) return;
    CanvasImageNode? targetNode;

    final updatedNodes = _boardData!.imageNodes.map((node) {
      if (node.id == imageNodeId) {
        final updatedList = node.annotations
            .where((a) => a.id != annotationId)
            .toList();
        targetNode = node.copyWith(annotations: updatedList);
        return targetNode!;
      }
      return node;
    }).toList();

    // 同时解绑关联到该批注的便利贴与参考图连线
    final updatedNotes = _boardData!.noteNodes.map((n) {
      if (n.targetImageId == imageNodeId &&
          n.targetAnnotationId == annotationId) {
        return n.copyWith(clearConnection: true);
      }
      return n;
    }).toList();

    final updatedLinks = _boardData!.imageLinks
        .where(
          (l) =>
              !(l.targetImageId == imageNodeId &&
                  l.targetAnnotationId == annotationId),
        )
        .toList();

    _boardData = _boardData!.copyWith(
      imageNodes: updatedNodes,
      noteNodes: updatedNotes,
      imageLinks: updatedLinks,
    );
    if (_activeAnnotationId == annotationId) {
      _activeAnnotationId = null;
    }

    // 先同步刷新 UI，再落盘
    notifyListeners();
    _scheduleBoardSave();

    // 同步到持久化仓库 (若为主图)
    if (targetNode != null && targetNode!.isMain) {
      await _repository.updateImageAnnotations(
        imageId: targetNode!.image.id,
        annotations: targetNode!.annotations,
        saveDir: _host.boardSaveDirectory,
        enablePersistence: _host.boardImagePersistenceEnabled,
      );
      if (!isAlive) return;
    }
  }

  // ==================== 便利贴 (Sticky Notes) 操作 ====================

  /// 添加一张新的便利贴
  void addNoteNode({
    String text = '',
    Offset? position,
    int colorIndex = 0,
    String? targetImageId,
    String? targetAnnotationId,
  }) {
    if (_boardData == null) _initBoardData();
    final newId = 'note-${DateTime.now().millisecondsSinceEpoch}';
    final defaultPos = position ?? const Offset(3600, 3000);

    final newNote = CanvasNoteNode(
      id: newId,
      text: text,
      offset: defaultPos,
      colorIndex: colorIndex,
      targetImageId: targetImageId,
      targetAnnotationId: targetAnnotationId,
    );

    _boardData = _boardData!.copyWith(
      noteNodes: [..._boardData!.noteNodes, newNote],
    );
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 更新便利贴 (文本内容、位置、尺寸、颜色或连接关系)
  ///
  /// [broadcast] 为 false 时仅静默更新内存模型与防抖落盘（适用于便利贴内输入框打字，
  /// 避免每次击键重建整张大画布）。
  void updateNoteNode(
    String noteId, {
    String? text,
    Offset? offset,
    double? width,
    double? height,
    int? colorIndex,
    String? targetImageId,
    String? targetAnnotationId,
    bool clearConnection = false,
    bool broadcast = true,
  }) {
    if (_boardData == null) return;
    final updated = _boardData!.noteNodes.map((node) {
      if (node.id == noteId) {
        return node.copyWith(
          text: text,
          offset: offset,
          width: width,
          height: height,
          colorIndex: colorIndex,
          targetImageId: targetImageId,
          targetAnnotationId: targetAnnotationId,
          clearConnection: clearConnection,
        );
      }
      return node;
    }).toList();

    _boardData = _boardData!.copyWith(noteNodes: updated);

    // 若已连接到批注，同步更新对应批注的文字
    if (text != null) {
      final targetNote = updated.where((n) => n.id == noteId).firstOrNull;
      if (targetNote != null && targetNote.isConnected) {
        final imgNode = _boardData!.imageNodes
            .where((img) => img.id == targetNote.targetImageId)
            .firstOrNull;
        if (imgNode != null) {
          final ann = imgNode.annotations
              .where((a) => a.id == targetNote.targetAnnotationId)
              .firstOrNull;
          if (ann != null && ann.note != text) {
            unawaited(
              updateAnnotationInImageNode(
                imgNode.id,
                ann.copyWith(note: text),
                broadcast: false,
                debouncePersist: true,
              ),
            );
          }
        }
      }
    }

    if (broadcast) {
      notifyListeners();
    }
    _scheduleBoardSave();
  }

  /// 软删除便利贴（返回恢复快照，到期时调用 [commitNoteRemoval] 落盘）
  ({CanvasNoteNode note, int index})? softRemoveNoteNode(String noteId) {
    if (_boardData == null) return null;
    final idx = _boardData!.noteNodes.indexWhere((node) => node.id == noteId);
    if (idx < 0) return null;
    final removed = _boardData!.noteNodes[idx];
    final updated = List<CanvasNoteNode>.of(_boardData!.noteNodes)
      ..removeAt(idx);
    _boardData = _boardData!.copyWith(noteNodes: updated);
    notifyListeners();
    return (note: removed, index: idx);
  }

  /// 撤回软删除的便利贴
  void restoreNoteNode(CanvasNoteNode note, int index) {
    if (_boardData == null) return;
    if (_boardData!.noteNodes.any((n) => n.id == note.id)) return;
    final updated = List<CanvasNoteNode>.of(_boardData!.noteNodes);
    updated.insert(index.clamp(0, updated.length), note);
    _boardData = _boardData!.copyWith(noteNodes: updated);
    notifyListeners();
  }

  /// 提交便利贴删除（调度大画布落盘）
  void commitNoteRemoval() {
    _scheduleBoardSave();
  }

  /// 删除便利贴
  void removeNoteNode(String noteId) {
    if (_boardData == null) return;
    final updated = _boardData!.noteNodes
        .where((node) => node.id != noteId)
        .toList();
    _boardData = _boardData!.copyWith(noteNodes: updated);
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 连接便利贴到指定图片的批注选区
  void connectNoteToAnnotation(
    String noteId,
    String imageId,
    String annotationId,
  ) {
    updateNoteNode(
      noteId,
      targetImageId: imageId,
      targetAnnotationId: annotationId,
    );
  }

  /// 断开便利贴与选区的连接
  void disconnectNote(String noteId) {
    updateNoteNode(noteId, clearConnection: true);
  }

  /// 切换参考图与批注选区/锚点的连线 (重复拖到同一目标即断开，支持一对多)
  void toggleImageLinkToAnnotation(
    String sourceImageId,
    String targetImageId,
    String targetAnnotationId,
  ) {
    if (_boardData == null) return;
    final exists = _boardData!.imageLinks.any(
      (l) => l.matches(sourceImageId, targetImageId, targetAnnotationId),
    );
    final updated = exists
        ? _boardData!.imageLinks
              .where(
                (l) => !l.matches(
                  sourceImageId,
                  targetImageId,
                  targetAnnotationId,
                ),
              )
              .toList()
        : [
            ..._boardData!.imageLinks,
            CanvasImageLink(
              sourceImageId: sourceImageId,
              targetImageId: targetImageId,
              targetAnnotationId: targetAnnotationId,
            ),
          ];

    _boardData = _boardData!.copyWith(imageLinks: updated);
    notifyListeners();
    _scheduleBoardSave();
  }

  /// 按批注 ID 删除 (Delete/Backspace 快捷键入口，反查所属图片节点)
  Future<void> removeAnnotationById(String annotationId) async {
    if (_boardData == null) return;
    for (final node in _boardData!.imageNodes) {
      if (node.annotations.any((a) => a.id == annotationId)) {
        await removeAnnotationFromImageNode(node.id, annotationId);
        return;
      }
    }
  }

  // ==================== Agent 批注工具统一写入口 ====================

  /// 全量替换某张历史图片的批注：仓库持久化 + 大画布节点同步 + 选图引用刷新。
  /// Agent 的 add/update/remove/clear 批注工具都经由这一个入口写入。
  Future<bool> replaceImageAnnotations(
    String imageId,
    List<ImageAnnotation> annotations,
  ) async {
    final index = _repository.history.indexWhere((img) => img.id == imageId);
    if (index < 0) return false;

    await _repository.updateImageAnnotations(
      imageId: imageId,
      annotations: annotations,
      saveDir: _host.boardSaveDirectory,
      enablePersistence: _host.boardImagePersistenceEnabled,
    );
    if (!isAlive) return false;

    // 同步大画布上的对应节点 (批注模式打开时即时可见)
    final bData = _boardData;
    if (bData != null) {
      final hasNode = bData.imageNodes.any((n) => n.image.id == imageId);
      if (hasNode) {
        final annIds = annotations.map((a) => a.id).toSet();
        final affectedNodeIds = bData.imageNodes
            .where((n) => n.image.id == imageId)
            .map((n) => n.id)
            .toSet();
        final updated = bData.imageNodes.map((node) {
          if (node.image.id == imageId) {
            return node.copyWith(annotations: annotations);
          }
          return node;
        }).toList();
        // Agent 删除/替换批注后，解绑指向已不存在批注的便签与参考图连线，
        // 避免便签变成既不在批注列表也不在自由便签里的"幽灵连接"
        final updatedNotes = bData.noteNodes.map((n) {
          if (affectedNodeIds.contains(n.targetImageId) &&
              !annIds.contains(n.targetAnnotationId)) {
            return n.copyWith(clearConnection: true);
          }
          return n;
        }).toList();
        final updatedLinks = bData.imageLinks
            .where(
              (l) =>
                  !(affectedNodeIds.contains(l.targetImageId) &&
                      !annIds.contains(l.targetAnnotationId)),
            )
            .toList();
        _boardData = bData.copyWith(
          imageNodes: updated,
          noteNodes: updatedNotes,
          imageLinks: updatedLinks,
        );
        _scheduleBoardSave();
      }
    }

    // 刷新选图引用，让普通画板立即反映新批注
    if (_host.boardSelectedImage?.id == imageId) {
      _host.onBoardSelectedImageChanged(_repository.history[index]);
    }
    _broadcastShell();
    return true;
  }

  // ==================== 导入外部参考图 ====================

  /// 导入外部参考图片 (拖拽、剪贴板粘贴或文件选择) 并自动放置在大画布中作为参考卡片
  /// (纯画布卡片，不污染 NovelAI 历史生图记录；开启图片持久化时字节同步写入
  /// board_refs 子目录，供重启后重建画布布局)
  Future<NaiGeneratedImage?> importReferenceImageFromBytes(
    Uint8List bytes, {
    String? fileName,
    Offset? dropPosition,
  }) async {
    if (bytes.isEmpty) return null;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (!isAlive) return null;
    final refId = 'ref-${DateTime.now().millisecondsSinceEpoch}';

    // 参考图字节落盘 board_refs 目录 (仅画布使用，不进生图历史)
    final ext = fileName != null && fileName.contains('.')
        ? fileName.substring(fileName.lastIndexOf('.'))
        : '.png';
    final refFilePath = _host.boardImagePersistenceEnabled
        ? await _repository.writeBoardReferenceImageAsync(
            bytes,
            saveDir: _host.boardSaveDirectory,
            imageId: refId,
            ext: ext,
          )
        : null;

    final refImage = NaiGeneratedImage(
      id: refId,
      bytes: bytes,
      localFilePath: refFilePath,
      params: NaiGenerationParams(
        prompt: fileName ?? 'Reference Image',
        width: dims?.width ?? 1024,
        height: dims?.height ?? 1024,
      ),
      seed: 0,
      isOpusFree: false,
      createdAt: DateTime.now(),
    );

    final wasAnnotating = isAnnotatingImage;
    if (wasAnnotating) {
      addImageNodeToBoard(refImage, position: dropPosition);
    } else {
      // 进入批注模式展示参考图，但绝不占据主图位、不劫持当前选中图：
      // 主图仍为当前选中/最新生成图 (无历史时画布仅含参考卡片)，
      // 导入的外部图只作为纯参考卡片落位
      _wasAnnotating = true;
      _canvasMode.enter(CanvasInteractionMode.boardAnnotation);
      final bData = _boardData;
      final mainImg =
          _host.boardSelectedImage ??
          (_repository.history.isNotEmpty ? _repository.history.first : null);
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
      addImageNodeToBoard(refImage, position: dropPosition);
    }
    if (wasAnnotating) {
      notifyListeners();
    } else {
      _broadcastShell();
    }
    return refImage;
  }

  // ==================== 发送全部大画布批注与便利贴到 Agent ====================

  /// 发送大画布上的所有批注与便利贴到 Agent 对话流
  Future<void> sendAnnotationsToChat() async {
    final bData = boardData;
    if (bData.imageNodes.isEmpty && bData.noteNodes.isEmpty) return;

    final buffer = StringBuffer();
    buffer.writeln('【画板视觉批注与修改需求】');
    buffer.writeln('我在自由大画布上整理了以下批注与参考信息：\n');

    var totalIndex = 1;
    for (var i = 0; i < bData.imageNodes.length; i++) {
      final imgNode = bData.imageNodes[i];
      final tag = imgNode.isMain ? '主图 (当前生成图)' : '参考图 $i';
      buffer.writeln('---');
      buffer.writeln(
        '📌 [$tag]: 尺寸 ${imgNode.image.params.width}x${imgNode.image.params.height} px',
      );

      if (imgNode.annotations.isEmpty) {
        buffer.writeln('• 该图片暂无独立圈选选区');
      } else {
        for (final ann in imgNode.annotations) {
          final summary = ann.formatCoordinateSummary(
            imgNode.image.params.width,
            imgNode.image.params.height,
          );
          final connectedNote = bData.noteNodes
              .where(
                (n) =>
                    n.targetImageId == imgNode.id &&
                    n.targetAnnotationId == ann.id,
              )
              .firstOrNull;
          final noteText = (connectedNote?.text.trim().isNotEmpty ?? false)
              ? connectedNote!.text.trim()
              : ann.note.trim();

          buffer.writeln('  【批注 $totalIndex】[${ann.type.label}]');
          if (noteText.isNotEmpty) {
            buffer.writeln('  • 批注描述: "$noteText"');
          }
          buffer.writeln('  • 坐标位置: $summary');

          // 关联参考图连线 (一对多)
          final linkedRefs = bData.imageLinks
              .where(
                (l) =>
                    l.targetImageId == imgNode.id &&
                    l.targetAnnotationId == ann.id,
              )
              .map(
                (l) => bData.imageNodes
                    .where((n) => n.id == l.sourceImageId)
                    .firstOrNull,
              )
              .whereType<CanvasImageNode>()
              .toList();
          if (linkedRefs.isNotEmpty) {
            final names = linkedRefs
                .map(
                  (n) =>
                      '参考图 ${bData.imageNodes.indexOf(n)} (${n.image.params.width}x${n.image.params.height})',
                )
                .join('、');
            buffer.writeln('  • 关联参考图: $names (该选区参考对应图片的对应区域)');
          }

          totalIndex++;
        }
      }
      buffer.writeln('');
    }

    // 自由便利贴 (未连接特定选区的全局便签)
    final freeNotes = bData.noteNodes.where((n) => !n.isConnected).toList();
    if (freeNotes.isNotEmpty) {
      buffer.writeln('---');
      buffer.writeln('📝 [全局便签 / 独立修改意见]:');
      for (var j = 0; j < freeNotes.length; j++) {
        final text = freeNotes[j].text.trim();
        if (text.isNotEmpty) {
          buffer.writeln('• 便签 ${j + 1}: "$text"');
        }
      }
      buffer.writeln('');
    }

    buffer.writeln('请结合上述多图圈选选区、像素坐标与便利贴修改意见，帮我更新提示词并进行下一轮生成。');

    // 准备首张主图或合成图作为视觉附件，并附带被连线引用的参考图 (上限共 4 张)
    final messageImages = <AgentMessageImage>[];
    final mainNode =
        bData.imageNodes.where((n) => n.isMain).firstOrNull ??
        bData.imageNodes.firstOrNull;
    if (mainNode != null) {
      final mainBytes =
          await _host.ensureBoardImageLoaded(mainNode.image) ??
          mainNode.image.uint8Bytes;
      if (!isAlive) return;
      try {
        final renderRes = await renderImageWithAnnotationOverlay(
          mainBytes,
          mainNode.annotations,
          maxDimension: kVisionImageMaxSide,
          whiteBackground: true,
        );
        if (!isAlive) return;
        final overlayImage = await AgentMessageImage.fromBytesAsync(
          bytes: renderRes.bytes,
          mimeType: 'image/png',
        );
        if (!isAlive) return;
        messageImages.add(overlayImage);
      } catch (_) {
        final payload = await compressVisionImage(mainBytes);
        if (!isAlive) return;
        final fallbackImage = await AgentMessageImage.fromBytesAsync(
          bytes: payload.bytes,
          mimeType: payload.mimeType,
        );
        if (!isAlive) return;
        messageImages.add(fallbackImage);
      }
    }

    final linkedRefIds = <String>{};
    for (final link in bData.imageLinks) {
      if (messageImages.length >= 4) break;
      if (linkedRefIds.contains(link.sourceImageId)) continue;
      final refNode = bData.imageNodes
          .where((n) => n.id == link.sourceImageId)
          .firstOrNull;
      if (refNode == null) continue;
      linkedRefIds.add(link.sourceImageId);
      final refBytes =
          await _host.ensureBoardImageLoaded(refNode.image) ??
          refNode.image.uint8Bytes;
      if (!isAlive) return;
      final payload = await compressVisionImage(refBytes);
      if (!isAlive) return;
      final refImage = await AgentMessageImage.fromBytesAsync(
        bytes: payload.bytes,
        mimeType: payload.mimeType,
      );
      if (!isAlive) return;
      messageImages.add(refImage);
    }

    // 退出批注模式并发送对话
    _wasAnnotating = false;
    _canvasMode.exit(CanvasInteractionMode.boardAnnotation);
    _broadcastShell();

    await _host.sendChatMessage(
      buffer.toString(),
      images: messageImages.isNotEmpty ? messageImages : null,
    );
  }
}

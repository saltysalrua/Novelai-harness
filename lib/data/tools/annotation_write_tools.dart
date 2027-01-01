part of 'annotation_tools.dart';

const String _kDefaultAnnotationTargetError = '图片索引超出范围或画板没有历史图片。';

HistoryImageSelection _resolveAnnotationTargetImage({
  required String toolCallId,
  required CanvasHistoryGetter getHistory,
  required Map<String, dynamic> args,
  String? emptyHistoryMessage,
  String Function(int index, int historyLength)? outOfRangeMessage,
}) {
  return resolveHistoryImageSelection(
    toolCallId: toolCallId,
    history: getHistory(),
    rawIndex: args['index'],
    emptyHistoryMessage: emptyHistoryMessage ?? _kDefaultAnnotationTargetError,
    outOfRangeMessage:
        outOfRangeMessage ?? (_, _) => _kDefaultAnnotationTargetError,
  );
}

Future<ToolResult?> _persistAnnotations({
  required String toolCallId,
  required ImageAnnotationWriter writeAnnotations,
  required String imageId,
  required List<ImageAnnotation> annotations,
}) async {
  final ok = await writeAnnotations(imageId, annotations);
  if (ok) return null;
  return ToolResult.error(toolCallId: toolCallId, content: '批注写入失败，图片可能已被移除。');
}

/// 在历史图片上添加批注工具：支持矩形选区 / 图钉锚点 / 整图意见三种类型
class AddImageAnnotationTool extends AgentTool {
  final CanvasHistoryGetter getHistory;
  final ImageAnnotationWriter writeAnnotations;

  AddImageAnnotationTool({
    required this.getHistory,
    required this.writeAnnotations,
  }) : super(
         name: 'add_image_annotation',
         label: '添加图片批注',
         executionMode: ToolExecutionMode.sequential,
         description:
             '在画板历史图片上添加一条批注。type=rect 时需要 x/y/w/h 四个百分比坐标'
             '（左上角与宽高，0~100）；type=point 时需要 x/y 两个百分比坐标；'
             'type=global 表示整图修改意见，无需坐标。百分比也接受 0~1 小数写法。',
         parameters: const {
           'type': 'object',
           'properties': {
             'index': {
               'type': 'integer',
               'description': '图片索引（从新到旧，0 表示最新/当前图片，默认 0）。',
             },
             'type': {
               'type': 'string',
               'enum': ['rect', 'point', 'global'],
               'description': '批注类型：rect=矩形选区，point=图钉锚点，global=整图意见。',
             },
             'x': {'type': 'number', 'description': '选区左上角或锚点的横向百分比 (0~100)。'},
             'y': {'type': 'number', 'description': '选区左上角或锚点的纵向百分比 (0~100)。'},
             'w': {'type': 'number', 'description': '选区宽度百分比 (0~100)。'},
             'h': {'type': 'number', 'description': '选区高度百分比 (0~100)。'},
             'note': {'type': 'string', 'description': '批注文字内容（修改意见或描述）。'},
             'color_index': {
               'type': 'integer',
               'description': '颜色索引 0~5（默认自动按顺序取色）。',
             },
             'annotations': {
               'type': 'array',
               'description':
                   '批量添加多条批注：每项字段与顶层同名参数一致 (type 必填)，本次调用内一次全部写入，不要逐条多次调用',
               'items': {
                 'type': 'object',
                 'properties': {
                   'type': {
                     'type': 'string',
                     'enum': ['rect', 'point', 'global'],
                   },
                   'x': {'type': 'number'},
                   'y': {'type': 'number'},
                   'w': {'type': 'number'},
                   'h': {'type': 'number'},
                   'note': {'type': 'string'},
                   'color_index': {'type': 'integer'},
                 },
                 'required': ['type'],
               },
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final selection = _resolveAnnotationTargetImage(
      toolCallId: toolCallId,
      getHistory: getHistory,
      args: args,
      emptyHistoryMessage: '画板当前没有已生成的图片历史，无法添加批注。',
      outOfRangeMessage: (_, length) =>
          '图片索引超出范围。当前共 $length 张历史图片，有效索引为 0 到 ${length - 1}。',
    );
    if (selection.error != null) return selection.error!;

    final index = selection.index!;
    final target = selection.image!;
    final resolved = _resolveAnnotationSpecs(args);
    if (resolved.error case final String error) {
      return ToolResult.error(toolCallId: toolCallId, content: error);
    }

    // 单条与批量共用同一构建流程；批量时按既有条数顺序自动取色
    final built = <ImageAnnotation>[];
    for (var i = 0; i < resolved.specs.length; i++) {
      final result = _buildAnnotationFromSpec(
        resolved.specs[i],
        target.annotations.length + i,
      );
      if (result.annotation == null) {
        return ToolResult.error(toolCallId: toolCallId, content: result.error!);
      }
      built.add(result.annotation!);
    }

    final updatedList = [...target.annotations, ...built];
    final writeError = await _persistAnnotations(
      toolCallId: toolCallId,
      writeAnnotations: writeAnnotations,
      imageId: target.id,
      annotations: updatedList,
    );
    if (writeError != null) return writeError;

    final dims = await AnlasCalculator.decodeImageDimensions(target.bytes);
    final width = dims?.width ?? target.params.width;
    final height = dims?.height ?? target.params.height;
    final summaries = [
      for (var i = 0; i < built.length; i++)
        _describeAnnotation(
          built[i],
          target.annotations.length + i + 1,
          width,
          height,
        ),
    ];

    return ToolResult(
      toolCallId: toolCallId,
      toolName: 'add_image_annotation',
      content:
          '已在图片 (索引 $index) 上添加批注，当前共 ${updatedList.length} 条：\n'
          '${summaries.join('\n')}\n'
          '批注已持久化，并在批注画板打开时实时同步显示。',
    );
  }
}

/// 更新图片批注工具：修改既有批注的文字、坐标或颜色
class UpdateImageAnnotationTool extends AgentTool {
  final CanvasHistoryGetter getHistory;
  final ImageAnnotationWriter writeAnnotations;

  UpdateImageAnnotationTool({
    required this.getHistory,
    required this.writeAnnotations,
  }) : super(
         name: 'update_image_annotation',
         label: '修改图片批注',
         executionMode: ToolExecutionMode.sequential,
         description:
             '修改画板历史图片上的既有批注。用 annotation (1 起编号) 或 annotation_id 定位；'
             '可更新 note 文字、x/y/w/h 百分比坐标 (0~100) 与颜色索引。未提供的字段保持不变。'
             '一次修改复数批注时用 updates 数组，避免逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'index': {
               'type': 'integer',
               'description': '图片索引（从新到旧，0 表示最新/当前图片，默认 0）。',
             },
             'annotation': {
               'type': 'integer',
               'description': '要修改的批注编号（1 起顺序编号）。',
             },
             'annotation_id': {
               'type': 'string',
               'description': '要修改的批注 ID（与 annotation 二选一，优先使用）。',
             },
             'note': {'type': 'string', 'description': '新的批注文字内容。'},
             'x': {'type': 'number', 'description': '新的横向百分比 (0~100)。'},
             'y': {'type': 'number', 'description': '新的纵向百分比 (0~100)。'},
             'w': {'type': 'number', 'description': '矩形选区新的宽度百分比 (0~100)。'},
             'h': {'type': 'number', 'description': '矩形选区新的高度百分比 (0~100)。'},
             'color_index': {'type': 'integer', 'description': '新的颜色索引 0~5。'},
             'updates': {
               'type': 'array',
               'description':
                   '批量修改多条批注：每项用 annotation 或 annotation_id 定位，字段名与顶层同名参数一致，本次调用内一次全部应用',
               'items': {
                 'type': 'object',
                 'properties': {
                   'annotation': {'type': 'integer'},
                   'annotation_id': {'type': 'string'},
                   'note': {'type': 'string'},
                   'x': {'type': 'number'},
                   'y': {'type': 'number'},
                   'w': {'type': 'number'},
                   'h': {'type': 'number'},
                   'color_index': {'type': 'integer'},
                 },
               },
             },
           },
           'required': ['index'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final selection = _resolveAnnotationTargetImage(
      toolCallId: toolCallId,
      getHistory: getHistory,
      args: args,
    );
    if (selection.error != null) return selection.error!;
    final index = selection.index!;
    final target = selection.image!;
    final batch = args['updates'] != null;
    final resolved = _resolveAnnotationSpecs(args, key: 'updates');
    if (resolved.error case final String error) {
      return ToolResult.error(toolCallId: toolCallId, content: error);
    }

    final updatedList = [...target.annotations];
    final applied = <({int number, String summary})>[];
    final failed = <String>[];
    for (final spec in resolved.specs) {
      final ann = _findAnnotations(updatedList, spec).firstOrNull;
      if (ann == null) {
        failed.add(
          '未找到批注 ${spec['annotation_id'] ?? spec['annotation'] ?? '(未指定编号)'}',
        );
        continue;
      }
      final updated = _applyAnnotationUpdate(ann, spec);
      final position = updatedList.indexWhere((a) => a.id == updated.id);
      updatedList[position] = updated;
      applied.add((
        number: position + 1,
        summary: _describeAnnotation(
          updated,
          position + 1,
          target.params.width,
          target.params.height,
        ),
      ));
    }

    if (applied.isEmpty) {
      if (batch) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '未修改任何批注：${failed.join('；')}。该图片共 ${target.annotations.length} 条批注。',
        );
      }
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '未找到指定批注。该图片共 ${target.annotations.length} 条批注，编号有效范围 1 到 ${target.annotations.length}。',
      );
    }

    final writeError = await _persistAnnotations(
      toolCallId: toolCallId,
      writeAnnotations: writeAnnotations,
      imageId: target.id,
      annotations: updatedList,
    );
    if (writeError != null) return writeError;

    final buffer = StringBuffer(
      applied.length == 1
          ? '已更新图片 (索引 $index) 的批注 ${applied.first.number}：\n${applied.first.summary}'
          : '已更新图片 (索引 $index) 的 ${applied.length} 条批注：\n'
                '${applied.map((e) => e.summary).join('\n')}',
    );
    if (failed.isNotEmpty) buffer.write('\n未修改：${failed.join('；')}。');
    return ToolResult(
      toolCallId: toolCallId,
      toolName: 'update_image_annotation',
      content: buffer.toString(),
    );
  }
}

/// 删除图片批注工具：按编号或 ID 移除一条批注
class RemoveImageAnnotationTool extends AgentTool {
  final CanvasHistoryGetter getHistory;
  final ImageAnnotationWriter writeAnnotations;

  RemoveImageAnnotationTool({
    required this.getHistory,
    required this.writeAnnotations,
  }) : super(
         name: 'remove_image_annotation',
         label: '删除图片批注',
         executionMode: ToolExecutionMode.sequential,
         description:
             '删除画板历史图片上的既有批注。用 annotation (1 起编号) 或 annotation_id 定位；'
             '删除复数批注时用 annotations / annotation_ids 数组一次完成，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'index': {
               'type': 'integer',
               'description': '图片索引（从新到旧，0 表示最新/当前图片，默认 0）。',
             },
             'annotation': {
               'type': 'integer',
               'description': '要删除的单个批注编号（1 起顺序编号）。',
             },
             'annotation_id': {
               'type': 'string',
               'description': '要删除的单个批注 ID（与 annotation 二选一，优先使用）。',
             },
             'annotations': {
               'type': 'array',
               'items': {'type': 'integer'},
               'description': '批量删除的批注编号列表（1 起顺序编号，与单数参数可并用）',
             },
             'annotation_ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的批注 ID 列表（与单数参数可并用）',
             },
           },
           'required': ['index'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final selection = _resolveAnnotationTargetImage(
      toolCallId: toolCallId,
      getHistory: getHistory,
      args: args,
    );
    if (selection.error != null) return selection.error!;
    final index = selection.index!;
    final target = selection.image!;
    final targets = _findAnnotations(target.annotations, args);
    if (targets.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到指定批注。该图片共 ${target.annotations.length} 条批注。',
      );
    }

    final removedIds = targets.map((a) => a.id).toSet();
    final updatedList = target.annotations
        .where((a) => !removedIds.contains(a.id))
        .toList();
    final writeError = await _persistAnnotations(
      toolCallId: toolCallId,
      writeAnnotations: writeAnnotations,
      imageId: target.id,
      annotations: updatedList,
    );
    if (writeError != null) return writeError;

    final described = targets
        .map(
          (ann) =>
              '「[${ann.type.label}] ${ann.note.trim().isEmpty ? '（无文字）' : ann.note.trim()}」',
        )
        .join('、');
    return ToolResult(
      toolCallId: toolCallId,
      toolName: 'remove_image_annotation',
      content:
          '已删除图片 (索引 $index) 的 ${targets.length} 条批注：$described。当前剩余 ${updatedList.length} 条批注。',
    );
  }
}

/// 清空图片批注工具：移除某张历史图片上的全部批注
class ClearImageAnnotationsTool extends AgentTool {
  final CanvasHistoryGetter getHistory;
  final ImageAnnotationWriter writeAnnotations;

  ClearImageAnnotationsTool({
    required this.getHistory,
    required this.writeAnnotations,
  }) : super(
         name: 'clear_image_annotations',
         label: '清空图片批注',
         executionMode: ToolExecutionMode.sequential,
         description: '清空画板历史图片上的全部批注（选区、锚点与整图意见一并移除）。此操作不可撤销。',
         parameters: const {
           'type': 'object',
           'properties': {
             'index': {
               'type': 'integer',
               'description': '图片索引（从新到旧，0 表示最新/当前图片，默认 0）。',
             },
           },
           'required': ['index'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final selection = _resolveAnnotationTargetImage(
      toolCallId: toolCallId,
      getHistory: getHistory,
      args: args,
    );
    if (selection.error != null) return selection.error!;
    final index = selection.index!;
    final target = selection.image!;
    if (target.annotations.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        toolName: 'clear_image_annotations',
        content: '该图片当前没有批注，无需清空。',
      );
    }

    final count = target.annotations.length;
    final writeError = await _persistAnnotations(
      toolCallId: toolCallId,
      writeAnnotations: writeAnnotations,
      imageId: target.id,
      annotations: const [],
    );
    if (writeError != null) return writeError;

    return ToolResult(
      toolCallId: toolCallId,
      toolName: 'clear_image_annotations',
      content: '已清空图片 (索引 $index) 的 $count 条批注。',
    );
  }
}

/// 统一画板图片批注管理工具（合并 view / add / update / remove / clear 为单工具 action 调度）
class ImageAnnotationsTool extends AgentTool {
  final ViewImageAnnotationsTool _viewTool;
  final AddImageAnnotationTool _addTool;
  final UpdateImageAnnotationTool _updateTool;
  final RemoveImageAnnotationTool _removeTool;
  final ClearImageAnnotationsTool _clearTool;

  ImageAnnotationsTool({
    required List<NaiGeneratedImage> Function() getHistory,
    required Future<Uint8List?> Function(NaiGeneratedImage image)
    loadImageBytes,
    required bool Function() isModelMultimodal,
    AnnotationOverlayRenderFn? renderOverlay,
    required Future<bool> Function(
      String imageId,
      List<ImageAnnotation> nextAnnotations,
    )
    writeAnnotations,
  }) : _viewTool = ViewImageAnnotationsTool(
         getHistory: getHistory,
         loadImageBytes: loadImageBytes,
         isModelMultimodal: isModelMultimodal,
         renderOverlay: renderOverlay,
       ),
       _addTool = AddImageAnnotationTool(
         getHistory: getHistory,
         writeAnnotations: writeAnnotations,
       ),
       _updateTool = UpdateImageAnnotationTool(
         getHistory: getHistory,
         writeAnnotations: writeAnnotations,
       ),
       _removeTool = RemoveImageAnnotationTool(
         getHistory: getHistory,
         writeAnnotations: writeAnnotations,
       ),
       _clearTool = ClearImageAnnotationsTool(
         getHistory: getHistory,
         writeAnnotations: writeAnnotations,
       ),
       super(
         name: 'image_annotations',
         label: '图片批注管理',
         executionMode: ToolExecutionMode.sequential,
         description:
             '管理画板图片批注。action：view(看清单与叠层图) | add(单条或 annotations) | '
             'update(annotation/annotation_id 或 updates) | remove(id/ids) | clear。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['view', 'add', 'update', 'remove', 'clear'],
               'description': '操作类型',
             },
             'image_index': {'type': 'integer', 'description': '历史图索引（默认 0）'},
             'include_image': {
               'type': 'boolean',
               'description': 'view 附叠层图（默认 true）',
             },
             'with_overlay': {
               'type': 'boolean',
               'description': 'view 是否绘制批注叠层（默认 true）',
             },
             'full_resolution': {
               'type': 'boolean',
               'description': 'view 是否返回原始分辨率图像（默认 false）',
             },
             'id': {'type': 'string', 'description': '批注 ID (update/remove)'},
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量批注 ID (remove)',
             },
             'type': {
               'type': 'string',
               'enum': ['rect', 'point', 'global'],
               'description': '形状类型 (add/update)',
             },
             'text': {'type': 'string', 'description': '批注文字 (add/update)'},
             'rect': {'description': '矩形 [ymin,xmin,ymax,xmax] (0~1 或 0~100)'},
             'point': {'description': '图钉 [y,x]'},
             'color': {'type': 'string', 'description': '十六进制颜色'},
             'annotations': {
               'type': 'array',
               'items': {
                 'type': 'object',
                 'properties': {
                   'type': {
                     'type': 'string',
                     'enum': ['rect', 'point', 'global'],
                   },
                   'x': {'type': 'number'},
                   'y': {'type': 'number'},
                   'w': {'type': 'number'},
                   'h': {'type': 'number'},
                   'note': {'type': 'string'},
                   'color_index': {'type': 'integer'},
                 },
                 'required': ['type'],
               },
               'description': '批量新增的批注数组 (add)',
             },
             'updates': {
               'type': 'array',
               'items': {
                 'type': 'object',
                 'properties': {
                   'annotation': {'type': 'integer'},
                   'annotation_id': {'type': 'string'},
                   'note': {'type': 'string'},
                   'x': {'type': 'number'},
                   'y': {'type': 'number'},
                   'w': {'type': 'number'},
                   'h': {'type': 'number'},
                   'color_index': {'type': 'integer'},
                 },
               },
               'description':
                   '批量修改的批注数组，每项需含 annotation 或 annotation_id (update)',
             },
           },
           'required': ['action'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = parseTextArg(args['action']).toLowerCase();
    final normalized = _normalizeArgs(args);
    if (normalized.error != null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: normalized.error!,
      );
    }
    final effectiveArgs = normalized.args;
    return switch (action) {
      'view' ||
      'list' ||
      'get' ||
      'read' => _viewTool.execute(toolCallId, effectiveArgs),
      'add' => _addTool.execute(toolCallId, effectiveArgs),
      'update' => _updateTool.execute(toolCallId, effectiveArgs),
      'remove' || 'delete' => _removeTool.execute(toolCallId, effectiveArgs),
      'clear' => _clearTool.execute(toolCallId, effectiveArgs),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：image_annotations 的 action 必须是 view / add / update / remove / clear。',
      ),
    };
  }

  static ({Map<String, dynamic> args, String? error}) _normalizeArgs(
    Map<String, dynamic> rawArgs,
  ) {
    final copy = Map<String, dynamic>.of(rawArgs);
    if (copy['index'] == null && copy['image_index'] != null) {
      copy['index'] = copy['image_index'];
    }
    if (copy['with_image'] == null && copy['include_image'] != null) {
      copy['with_image'] = copy['include_image'];
    }
    if (copy['annotation_ids'] == null && copy['ids'] != null) {
      copy['annotation_ids'] = copy['ids'];
    }

    final topError = _normalizeSpecInPlace(copy);
    if (topError != null) return (args: copy, error: topError);

    final rawAnnotations = copy['annotations'];
    if (rawAnnotations is List) {
      final normalizedList = <Object?>[];
      for (final item in rawAnnotations) {
        if (item is Map<Object?, Object?>) {
          final itemCopy = Map<String, dynamic>.from(item);
          final itemError = _normalizeSpecInPlace(itemCopy);
          if (itemError != null) return (args: copy, error: itemError);
          normalizedList.add(itemCopy);
        } else {
          normalizedList.add(item);
        }
      }
      copy['annotations'] = normalizedList;
    }

    final rawUpdates = copy['updates'];
    if (rawUpdates is List) {
      final normalizedList = <Object?>[];
      for (final item in rawUpdates) {
        if (item is Map<Object?, Object?>) {
          final itemCopy = Map<String, dynamic>.from(item);
          final itemError = _normalizeSpecInPlace(itemCopy);
          if (itemError != null) return (args: copy, error: itemError);
          normalizedList.add(itemCopy);
        } else {
          normalizedList.add(item);
        }
      }
      copy['updates'] = normalizedList;
    }

    return (args: copy, error: null);
  }

  static String? _normalizeSpecInPlace(Map<String, dynamic> spec) {
    if (spec['annotation_id'] == null && spec['id'] != null) {
      spec['annotation_id'] = spec['id'];
    }
    if (spec['note'] == null && spec['text'] != null) {
      spec['note'] = spec['text'];
    }
    if (spec['color_index'] == null && spec['color'] is String) {
      final idx = _nearestPaletteIndex(spec['color'] as String);
      if (idx != null) {
        spec['color_index'] = idx;
      }
    }

    final hasNativeRect =
        spec['x'] != null ||
        spec['y'] != null ||
        spec['w'] != null ||
        spec['h'] != null;
    if (!hasNativeRect && spec['rect'] != null) {
      final parsed = _parseRectBounds(spec['rect']);
      if (parsed.error != null) return parsed.error;
      spec['x'] = parsed.x;
      spec['y'] = parsed.y;
      spec['w'] = parsed.w;
      spec['h'] = parsed.h;
      spec[_kPreScaledPercentKey] = true;
    }

    final hasNativePoint = spec['x'] != null || spec['y'] != null;
    if (!hasNativePoint && spec['point'] != null) {
      final parsed = _parsePointCoords(spec['point']);
      if (parsed.error != null) return parsed.error;
      spec['x'] = parsed.x;
      spec['y'] = parsed.y;
      spec[_kPreScaledPercentKey] = true;
    }

    return null;
  }

  static ({double x, double y, double w, double h, String? error})
  _parseRectBounds(Object? raw) {
    if (raw is! List || raw.length != 4) {
      return (
        x: 0,
        y: 0,
        w: 0,
        h: 0,
        error: '错误：rect 必须是包含 4 个数值的数组 [ymin, xmin, ymax, xmax]。',
      );
    }
    final values = <double>[];
    for (final entry in raw) {
      if (entry is! num || !entry.isFinite) {
        return (
          x: 0,
          y: 0,
          w: 0,
          h: 0,
          error: '错误：rect 数组元素必须为有限数值 [ymin, xmin, ymax, xmax]。',
        );
      }
      values.add(entry.toDouble());
    }
    final isNormalized = values.every((v) => v >= 0.0 && v <= 1.0);
    final scale = isNormalized ? 100.0 : 1.0;
    final ymin = values[0] * scale;
    final xmin = values[1] * scale;
    final ymax = values[2] * scale;
    final xmax = values[3] * scale;
    if (ymin < 0 || xmin < 0 || ymax > 100 || xmax > 100) {
      return (x: 0, y: 0, w: 0, h: 0, error: '错误：rect 坐标超出有效范围 (0~1 或 0~100)。');
    }
    if (ymax <= ymin || xmax <= xmin) {
      return (
        x: 0,
        y: 0,
        w: 0,
        h: 0,
        error: '错误：rect 边界无效，需满足 ymax > ymin 且 xmax > xmin。',
      );
    }
    return (x: xmin, y: ymin, w: xmax - xmin, h: ymax - ymin, error: null);
  }

  static ({double x, double y, String? error}) _parsePointCoords(Object? raw) {
    if (raw is! List || raw.length != 2) {
      return (x: 0, y: 0, error: '错误：point 必须是包含 2 个数值的数组 [y, x]。');
    }
    final rawY = raw[0];
    final rawX = raw[1];
    if (rawY is! num || !rawY.isFinite || rawX is! num || !rawX.isFinite) {
      return (x: 0, y: 0, error: '错误：point 数组元素必须为有限数值 [y, x]。');
    }
    final yd = rawY.toDouble();
    final xd = rawX.toDouble();
    final isNormalized = yd >= 0.0 && yd <= 1.0 && xd >= 0.0 && xd <= 1.0;
    final scale = isNormalized ? 100.0 : 1.0;
    final y = yd * scale;
    final x = xd * scale;
    if (y < 0 || y > 100 || x < 0 || x > 100) {
      return (x: 0, y: 0, error: '错误：point 坐标超出有效范围 (0~1 或 0~100)。');
    }
    return (x: x, y: y, error: null);
  }

  static int? _nearestPaletteIndex(String rawHex) {
    var cleaned = rawHex.trim();
    if (cleaned.startsWith('#')) {
      cleaned = cleaned.substring(1);
    } else if (cleaned.toLowerCase().startsWith('0x')) {
      cleaned = cleaned.substring(2);
    }
    if (cleaned.length == 3) {
      cleaned =
          '${cleaned[0]}${cleaned[0]}${cleaned[1]}${cleaned[1]}${cleaned[2]}${cleaned[2]}';
    } else if (cleaned.length == 8) {
      cleaned = cleaned.substring(2);
    }
    if (cleaned.length != 6) return null;
    final rgb = int.tryParse(cleaned, radix: 16);
    if (rgb == null) return null;
    final r = (rgb >> 16) & 0xFF;
    final g = (rgb >> 8) & 0xFF;
    final b = rgb & 0xFF;

    var bestIdx = 0;
    var bestDist = 1 << 30;
    for (var i = 0; i < kAnnotationPalette.length; i++) {
      final argb = kAnnotationPalette[i].toARGB32();
      final dr = r - ((argb >> 16) & 0xFF);
      final dg = g - ((argb >> 8) & 0xFF);
      final db = b - (argb & 0xFF);
      final dist = dr * dr + dg * dg + db * db;
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}

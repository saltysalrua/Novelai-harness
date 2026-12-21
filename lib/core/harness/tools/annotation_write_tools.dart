part of 'annotation_tools.dart';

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
    final history = getHistory();
    if (history.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '画板当前没有已生成的图片历史，无法添加批注。',
        isError: true,
      );
    }
    final index = _resolveImageIndexArg(args, history.length);
    if (index < 0) {
      return ToolResult(
        toolCallId: toolCallId,
        content:
            '图片索引超出范围。当前共 ${history.length} 张历史图片，有效索引为 0 到 ${history.length - 1}。',
        isError: true,
      );
    }

    final target = history[index];
    final resolved = _resolveAnnotationSpecs(args);
    if (resolved.error case final String error) {
      return ToolResult(toolCallId: toolCallId, content: error, isError: true);
    }

    // 单条与批量共用同一构建流程；批量时按既有条数顺序自动取色
    final built = <ImageAnnotation>[];
    for (var i = 0; i < resolved.specs.length; i++) {
      final result = _buildAnnotationFromSpec(
        resolved.specs[i],
        target.annotations.length + i,
      );
      if (result.annotation == null) {
        return ToolResult(
          toolCallId: toolCallId,
          content: result.error!,
          isError: true,
        );
      }
      built.add(result.annotation!);
    }

    final updatedList = [...target.annotations, ...built];
    final ok = await writeAnnotations(target.id, updatedList);
    if (!ok) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '批注写入失败，图片可能已被移除。',
        isError: true,
      );
    }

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
    final history = getHistory();
    final index = _resolveImageIndexArg(args, history.length);
    if (history.isEmpty || index < 0) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '图片索引超出范围或画板没有历史图片。',
        isError: true,
      );
    }
    final target = history[index];
    final batch = args['updates'] != null;
    final resolved = _resolveAnnotationSpecs(args, key: 'updates');
    if (resolved.error case final String error) {
      return ToolResult(toolCallId: toolCallId, content: error, isError: true);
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
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '未修改任何批注：${failed.join('；')}。该图片共 ${target.annotations.length} 条批注。',
          isError: true,
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content:
            '未找到指定批注。该图片共 ${target.annotations.length} 条批注，编号有效范围 1 到 ${target.annotations.length}。',
        isError: true,
      );
    }

    final ok = await writeAnnotations(target.id, updatedList);
    if (!ok) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '批注写入失败，图片可能已被移除。',
        isError: true,
      );
    }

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
    final history = getHistory();
    final index = _resolveImageIndexArg(args, history.length);
    if (history.isEmpty || index < 0) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '图片索引超出范围或画板没有历史图片。',
        isError: true,
      );
    }
    final target = history[index];
    final targets = _findAnnotations(target.annotations, args);
    if (targets.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '未找到指定批注。该图片共 ${target.annotations.length} 条批注。',
        isError: true,
      );
    }

    final removedIds = targets.map((a) => a.id).toSet();
    final updatedList = target.annotations
        .where((a) => !removedIds.contains(a.id))
        .toList();
    final ok = await writeAnnotations(target.id, updatedList);
    if (!ok) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '批注写入失败，图片可能已被移除。',
        isError: true,
      );
    }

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
    final history = getHistory();
    final index = _resolveImageIndexArg(args, history.length);
    if (history.isEmpty || index < 0) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '图片索引超出范围或画板没有历史图片。',
        isError: true,
      );
    }
    final target = history[index];
    if (target.annotations.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        toolName: 'clear_image_annotations',
        content: '该图片当前没有批注，无需清空。',
      );
    }

    final count = target.annotations.length;
    final ok = await writeAnnotations(target.id, const []);
    if (!ok) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '批注写入失败，图片可能已被移除。',
        isError: true,
      );
    }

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
             '统一查看与管理画板图片上的矩形选区/图钉/全局批注。通过 action 选择操作：\n'
             '- view: 查看批注清单（可选附带批注叠层图）；\n'
             '- add: 添加单条或批量批注（annotations 数组）；\n'
             '- update: 按 id 或 updates 数组批量修改批注；\n'
             '- remove: 按 id 或 ids 数组批量删除批注；\n'
             '- clear: 清空目标图片上的全部批注。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['view', 'add', 'update', 'remove', 'clear'],
               'description': '操作类型：view / add / update / remove / clear',
             },
             'image_index': {
               'type': 'integer',
               'description': '历史图片索引（0 表示最新图，默认 0）',
             },
             'include_image': {
               'type': 'boolean',
               'description': 'view 时是否附带标注叠层图，默认 true',
             },
             'id': {'type': 'string', 'description': '批注 ID (update / remove)'},
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的批注 ID 列表 (remove)',
             },
             'type': {
               'type': 'string',
               'enum': ['rect', 'point', 'global'],
               'description': '批注形状类型 (add / update)',
             },
             'text': {'type': 'string', 'description': '批注说明文本 (add / update)'},
             'rect': {
               'description':
                   '矩形选区 [ymin, xmin, ymax, xmax] (0~1 归一化或 0~100 百分比)',
             },
             'point': {'description': '图钉锚点 [y, x]'},
             'color': {'type': 'string', 'description': '批注颜色十六进制'},
             'annotations': {
               'type': 'array',
               'items': {'type': 'object'},
               'description': '批量新增的批注数组 (add)',
             },
             'updates': {
               'type': 'array',
               'items': {'type': 'object'},
               'description': '批量修改的批注数组，每项需含 id (update)',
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
    final action = (args['action'] as String?)?.trim().toLowerCase() ?? '';
    return switch (action) {
      'view' ||
      'list' ||
      'get' ||
      'read' => _viewTool.execute(toolCallId, args),
      'add' => _addTool.execute(toolCallId, args),
      'update' => _updateTool.execute(toolCallId, args),
      'remove' || 'delete' => _removeTool.execute(toolCallId, args),
      'clear' => _clearTool.execute(toolCallId, args),
      _ => ToolResult(
        toolCallId: toolCallId,
        content:
            '错误：image_annotations 的 action 必须是 view / add / update / remove / clear。',
        isError: true,
      ),
    };
  }
}

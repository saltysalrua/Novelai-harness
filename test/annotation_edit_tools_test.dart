import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/harness_tool_executor.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/describe_tools_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_aliases.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/tools/annotation_tools.dart';

import 'helpers/test_png_fixtures.dart';

NaiGeneratedImage _makeImage() {
  return NaiGeneratedImage(
    id: 'img-1',
    bytes: kTestPngBytes,
    params: const NaiGenerationParams(
      prompt: '1girl',
      width: 832,
      height: 1216,
    ),
    seed: 42,
    isOpusFree: true,
    createdAt: DateTime.now(),
    annotations: [
      ImageAnnotation.rect(
        id: 'ann-A',
        normalizedRect: const Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
        note: '旧选区',
        colorIndex: 0,
      ),
      ImageAnnotation.point(
        id: 'ann-B',
        normalizedPoint: const Offset(0.6, 0.7),
        note: '旧锚点',
        colorIndex: 1,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Agent 批注增删改查工具四件套', () {
    test('add_image_annotation 按百分比坐标添加矩形选区', () async {
      var history = [_makeImage()];
      final tool = AddImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (imageId, anns) async {
          if (imageId != 'img-1') return false;
          history = [
            history.first.copyWith(annotations: anns),
            ...history.skip(1),
          ];
          return true;
        },
      );

      final result = await tool.execute('t1', {
        'type': 'rect',
        'x': 10,
        'y': 20,
        'w': 30,
        'h': 40,
        'note': '修改发型高光',
      });

      expect(result.isError, isFalse);
      expect(result.content, contains('修改发型高光'));
      final anns = history.first.annotations;
      expect(anns.length, 3);
      final added = anns.last;
      expect(added.type, AnnotationType.rect);
      expect(added.rect!.left, closeTo(0.1, 0.001));
      expect(added.rect!.top, closeTo(0.2, 0.001));
      expect(added.rect!.width, closeTo(0.3, 0.001));
      expect(added.rect!.height, closeTo(0.4, 0.001));
      expect(added.note, '修改发型高光');
    });

    test('add_image_annotation 兼容 0~1 归一化坐标添加锚点', () async {
      var history = [_makeImage()];
      final tool = AddImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (imageId, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final result = await tool.execute('t2', {
        'type': 'point',
        'x': 0.5,
        'y': 0.75,
        'note': '增加蝴蝶结',
      });

      expect(result.isError, isFalse);
      final added = history.first.annotations.last;
      expect(added.type, AnnotationType.point);
      expect(added.point!.dx, closeTo(0.5, 0.001));
      expect(added.point!.dy, closeTo(0.75, 0.001));
    });

    test('add_image_annotation 缺坐标或索引越界返回错误', () async {
      final history = [_makeImage()];
      final tool = AddImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, _) async => true,
      );

      final missing = await tool.execute('t3', {'type': 'rect'});
      expect(missing.isError, isTrue);
      expect(missing.content, contains('x/y/w/h'));

      final badIndex = await tool.execute('t4', {'type': 'global', 'index': 9});
      expect(badIndex.isError, isTrue);
      expect(badIndex.content, contains('超出范围'));
    });

    test('update_image_annotation 按编号修改文字与坐标', () async {
      var history = [_makeImage()];
      final tool = UpdateImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (imageId, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      // 按编号 (1 起) 修改第一条批注的文字与坐标
      final result = await tool.execute('t5', {
        'index': 0,
        'annotation': 1,
        'note': '新选区意见',
        'x': 20,
        'y': 30,
        'w': 50,
        'h': 40,
      });

      expect(result.isError, isFalse);
      final updated = history.first.annotations.first;
      expect(updated.id, 'ann-A');
      expect(updated.note, '新选区意见');
      expect(updated.rect!.left, closeTo(0.2, 0.001));
      expect(updated.rect!.top, closeTo(0.3, 0.001));
      expect(updated.rect!.width, closeTo(0.5, 0.001));
      expect(updated.rect!.height, closeTo(0.4, 0.001));
      // 第二条批注不受影响
      expect(history.first.annotations[1].note, '旧锚点');
    });

    test('update_image_annotation 按 annotation_id 修改颜色', () async {
      var history = [_makeImage()];
      final tool = UpdateImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final result = await tool.execute('t6', {
        'annotation_id': 'ann-B',
        'color_index': 3,
      });

      expect(result.isError, isFalse);
      expect(history.first.annotations[1].colorIndex, 3);
      // 未提供 note 时保持原文字
      expect(history.first.annotations[1].note, '旧锚点');
    });

    test('remove_image_annotation 按编号删除指定批注', () async {
      var history = [_makeImage()];
      final tool = RemoveImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final result = await tool.execute('t7', {'index': 0, 'annotation': 1});
      expect(result.isError, isFalse);
      expect(history.first.annotations.length, 1);
      expect(history.first.annotations.first.id, 'ann-B');
    });

    test('clear_image_annotations 清空全部批注', () async {
      var history = [_makeImage()];
      final tool = ClearImageAnnotationsTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final result = await tool.execute('t8', {'index': 0});
      expect(result.isError, isFalse);
      expect(history.first.annotations, isEmpty);

      // 再次清空不报错
      final again = await tool.execute('t9', {'index': 0});
      expect(again.isError, isFalse);
      expect(again.content, contains('无需清空'));
    });

    test('批量批注: annotations 数组一次写入复数批注', () async {
      var history = [_makeImage()];
      var writes = 0;
      final tool = AddImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          writes++;
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final result = await tool.execute('t10', {
        'annotations': [
          {'type': 'rect', 'x': 10, 'y': 10, 'w': 20, 'h': 20, 'note': '选区一'},
          {'type': 'point', 'x': 50, 'y': 60, 'note': '锚点一'},
          {'type': 'global', 'note': '整图意见'},
        ],
      });

      expect(result.isError, isFalse);
      // 三条批注只落盘一次
      expect(writes, 1);
      expect(history.first.annotations.length, 5);
      expect(result.content, contains('选区一'));
      expect(result.content, contains('锚点一'));
      expect(result.content, contains('整图意见'));
    });

    test('批量批注: 任一规格非法则整体拒绝且不落盘', () async {
      final history = [_makeImage()];
      var writes = 0;
      final tool = AddImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, _) async {
          writes++;
          return true;
        },
      );

      final result = await tool.execute('t11', {
        'annotations': [
          {'type': 'rect', 'x': 10, 'y': 10, 'w': 20, 'h': 20},
          {'type': 'rect', 'x': 10},
        ],
      });

      expect(result.isError, isTrue);
      expect(writes, 0);
      expect(history.first.annotations.length, 2);
    });

    test('批量批注: updates 与复数删除一次完成', () async {
      var history = [_makeImage()];
      final updateTool = UpdateImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );

      final updated = await updateTool.execute('t12', {
        'updates': [
          {'annotation': 1, 'note': '改过的选区'},
          {'annotation_id': 'ann-B', 'color_index': 4},
        ],
      });
      expect(updated.isError, isFalse);
      expect(history.first.annotations[0].note, '改过的选区');
      expect(history.first.annotations[1].colorIndex, 4);

      final removeTool = RemoveImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, anns) async {
          history = [history.first.copyWith(annotations: anns)];
          return true;
        },
      );
      final removed = await removeTool.execute('t13', {
        'annotations': [1, 2],
      });
      expect(removed.isError, isFalse);
      expect(history.first.annotations, isEmpty);
    });

    test('批量批注: remove 全部未命中时按错误返回', () async {
      final history = [_makeImage()];
      final tool = RemoveImageAnnotationTool(
        getHistory: () => history,
        writeAnnotations: (_, _) async => true,
      );
      final result = await tool.execute('t14', {
        'annotations': [9],
        'annotation_ids': ['nope'],
      });
      expect(result.isError, isTrue);
      expect(history.first.annotations.length, 2);
    });
  });

  group('PresetToolKeys 批注工具白名单', () {
    test('统一批注工具键在内置常量表中，且旧键自动迁移', () {
      expect(
        PresetToolKeys.labels.containsKey(PresetToolKeys.imageAnnotations),
        isTrue,
      );
      expect(
        PresetToolKeys.migrateLegacyToolNames([
          'view_image_annotations',
          'add_image_annotation',
          'update_image_annotation',
          'remove_image_annotation',
          'clear_image_annotations',
        ]),
        equals([PresetToolKeys.imageAnnotations]),
      );
    });
  });

  group('ImageAnnotationsTool 统一参数规范化与旧别名路由', () {
    test(
      'add/update/remove/clear 均支持 image_index、id/ids、text、rect、point、color 且不修改入参',
      () async {
        var history = [
          _makeImage(),
          _makeImage().copyWith(id: 'img-2', annotations: const []),
        ];
        final tool = ImageAnnotationsTool(
          getHistory: () => history,
          loadImageBytes: (img) async => img.bytes,
          isModelMultimodal: () => true,
          writeAnnotations: (imageId, anns) async {
            history = [
              for (final item in history)
                if (item.id == imageId)
                  item.copyWith(annotations: anns)
                else
                  item,
            ];
            return true;
          },
        );

        final addArgs = <String, dynamic>{
          'action': 'add',
          'image_index': 1,
          'type': 'rect',
          'rect': [20, 10, 60, 40],
          'text': 'Fix hair',
          'color': '#2383E2',
        };
        final addRes = await tool.execute('u1', addArgs);
        expect(addRes.isError, isFalse);
        // 入参未被原地修改
        expect(addArgs.containsKey('index'), isFalse);
        expect(addArgs.containsKey('x'), isFalse);
        // 图 0 未变，图 1 新增预期矩形批注
        expect(history[0].annotations, hasLength(2));
        expect(history[1].annotations, hasLength(1));
        final addedRect = history[1].annotations.single;
        expect(addedRect.rect!.left, closeTo(0.1, 0.001));
        expect(addedRect.rect!.top, closeTo(0.2, 0.001));
        expect(addedRect.rect!.width, closeTo(0.3, 0.001));
        expect(addedRect.rect!.height, closeTo(0.4, 0.001));
        expect(addedRect.note, 'Fix hair');
        expect(addedRect.colorIndex, 0);

        // point [y, x] -> x=60, y=70
        final pointRes = await tool.execute('u2', {
          'action': 'add',
          'image_index': 1,
          'type': 'point',
          'point': [70, 60],
          'text': 'Add bow',
          'color': '#0F7B6C',
        });
        expect(pointRes.isError, isFalse);
        final addedPoint = history[1].annotations.last;
        expect(addedPoint.point!.dx, closeTo(0.6, 0.001));
        expect(addedPoint.point!.dy, closeTo(0.7, 0.001));
        expect(addedPoint.note, 'Add bow');
        expect(addedPoint.colorIndex, 4);

        // update 使用 id / text / rect / color 修改图 1 的第一条批注
        final updateRes = await tool.execute('u3', {
          'action': 'update',
          'image_index': 1,
          'id': addedRect.id,
          'text': 'Updated hair',
          'rect': [0.1, 0.2, 0.5, 0.7],
          'color': '#D9730D',
        });
        expect(updateRes.isError, isFalse);
        final updated = history[1].annotations.first;
        expect(updated.note, 'Updated hair');
        expect(updated.colorIndex, 3);
        expect(updated.rect!.left, closeTo(0.2, 0.001));
        expect(updated.rect!.top, closeTo(0.1, 0.001));
        expect(updated.rect!.width, closeTo(0.5, 0.001));
        expect(updated.rect!.height, closeTo(0.4, 0.001));

        // 原生键优先于统一键
        final precedenceRes = await tool.execute('u4', {
          'action': 'update',
          'image_index': 1,
          'id': addedRect.id,
          'note': '原生优先',
          'text': '统一键被忽略',
        });
        expect(precedenceRes.isError, isFalse);
        expect(history[1].annotations.first.note, '原生优先');

        // 非法倒置 rect 返回错误
        final badRect = await tool.execute('u5', {
          'action': 'add',
          'image_index': 1,
          'type': 'rect',
          'rect': [60, 10, 20, 40],
        });
        expect(badRect.isError, isTrue);

        // remove 支持 id 与 ids
        final removeRes = await tool.execute('u6', {
          'action': 'remove',
          'image_index': 1,
          'ids': [addedRect.id],
        });
        expect(removeRes.isError, isFalse);
        expect(history[1].annotations.map((a) => a.id), [addedPoint.id]);
        expect(history[0].annotations, hasLength(2));

        // clear 仅清空 image_index: 1
        final clearRes = await tool.execute('u7', {
          'action': 'clear',
          'image_index': 1,
        });
        expect(clearRes.isError, isFalse);
        expect(history[1].annotations, isEmpty);
        expect(history[0].annotations, hasLength(2));
      },
    );

    test(
      '旧批注工具名在 ToolAliases、HarnessToolExecutor、PipelineTool 与 DescribeToolsTool 均映射到 image_annotations',
      () async {
        expect(
          legacyImageAnnotationActionForToolName('view_image_annotations'),
          'view',
        );
        expect(
          legacyImageAnnotationActionForToolName('add_image_annotation'),
          'add',
        );
        expect(
          legacyImageAnnotationActionForToolName('update_image_annotation'),
          'update',
        );
        expect(
          legacyImageAnnotationActionForToolName('remove_image_annotation'),
          'remove',
        );
        expect(
          legacyImageAnnotationActionForToolName('clear_image_annotations'),
          'clear',
        );

        var history = [_makeImage()];
        final unifiedTool = ImageAnnotationsTool(
          getHistory: () => history,
          loadImageBytes: (img) async => img.bytes,
          isModelMultimodal: () => false,
          writeAnnotations: (_, anns) async {
            history = [history.first.copyWith(annotations: anns)];
            return true;
          },
        );
        final registry = ToolRegistry()..register(unifiedTool);

        // DescribeToolsTool 映射旧名到 image_annotations
        final describeTool = DescribeToolsTool(registry: registry);
        final described = await describeTool.execute('d1', {
          'names': ['add_image_annotation', 'view_image_annotations'],
        });
        expect(described.isError, isFalse);
        expect(described.content, contains('"name":"image_annotations"'));

        // HarnessToolExecutor 路由旧名 add_image_annotation
        final events = await HarnessToolExecutor.executeBatch(
          toolCalls: const [
            ToolCall(
              id: 'c1',
              name: 'add_image_annotation',
              arguments: {'type': 'global', 'note': '旧工具写入'},
            ),
          ],
          truncatedReason: null,
          tools: registry,
          allowedToolNames: const {'image_annotations'},
          getCurrentPreset: () => BuiltinPresets.v5Architect,
          sendEpoch: 1,
          isCancelled: () => false,
          waitCancellable: <T>(Future<T> f) => f,
          onToolMessage: (_) {},
        ).toList();
        final execResult = events.whereType<ToolResultEvent>().single.result;
        expect(execResult.isError, isFalse);
        expect(history.first.annotations.last.note, '旧工具写入');

        // PipelineTool 路由旧名 clear_image_annotations
        final pipeline = RunPipelineTool(registry: registry);
        final pipeRes = await pipeline.execute('p1', {
          'steps': [
            {
              'id': 's1',
              'tool': 'clear_image_annotations',
              'args': {'index': 0},
            },
          ],
        });
        expect(pipeRes.isError, isFalse);
        expect(history.first.annotations, isEmpty);
      },
    );

    test(
      'joint coordinate resolution avoids double-scaling rect/point and preserves small percentages',
      () async {
        var history = [_makeImage()];
        final unifiedTool = ImageAnnotationsTool(
          getHistory: () => history,
          loadImageBytes: (img) async => img.bytes,
          isModelMultimodal: () => false,
          writeAnnotations: (_, anns) async {
            history = [history.first.copyWith(annotations: anns)];
            return true;
          },
        );

        // 1) rect [ymin, xmin, ymax, xmax] with sub-1% coords must NOT double-scale
        final rawArgs = <String, dynamic>{
          'action': 'add',
          'annotations': [
            {
              'type': 'rect',
              'rect': [0.005, 0.01, 0.505, 0.51],
              'note': 'near-edge rect',
            },
            {
              'type': 'rect',
              'rect': [0.002, 0.002, 0.01, 0.01],
              'note': 'tiny rect',
            },
            {
              'type': 'point',
              'point': [0.8, 0.005],
              'note': 'near-left point',
            },
          ],
        };
        final res = await unifiedTool.execute('c_scale_1', rawArgs);
        expect(res.isError, isFalse, reason: res.content);

        // Input map must not be mutated with internal marker keys
        final itemsList = rawArgs['annotations'] as List;
        for (final item in itemsList) {
          expect((item as Map).containsKey('__pre_scaled_percent'), isFalse);
        }

        final added = history.first.annotations.skip(2).toList();
        expect(added, hasLength(3));

        // Near-edge rect: xmin=0.01, ymin=0.005, w=0.5, h=0.5
        expect(added[0].rect!.left, closeTo(0.01, 1e-6));
        expect(added[0].rect!.top, closeTo(0.005, 1e-6));
        expect(added[0].rect!.width, closeTo(0.5, 1e-6));
        expect(added[0].rect!.height, closeTo(0.5, 1e-6));

        // Tiny rect: xmin=0.002, ymin=0.002, w=0.008, h=0.008
        expect(added[1].rect!.left, closeTo(0.002, 1e-6));
        expect(added[1].rect!.top, closeTo(0.002, 1e-6));
        expect(added[1].rect!.width, closeTo(0.008, 1e-6));
        expect(added[1].rect!.height, closeTo(0.008, 1e-6));

        // Near-left point: [y=0.8, x=0.005] -> dx=0.005, dy=0.8
        expect(added[2].point!.dx, closeTo(0.005, 1e-6));
        expect(added[2].point!.dy, closeTo(0.8, 1e-6));

        // 2) Legacy AddImageAnnotationTool with percentage x=1, y=1, w=30, h=30
        final legacyAdd = AddImageAnnotationTool(
          getHistory: () => history,
          writeAnnotations: (_, anns) async {
            history = [history.first.copyWith(annotations: anns)];
            return true;
          },
        );
        final legacyPctRes = await legacyAdd.execute('c_scale_2', {
          'type': 'rect',
          'x': 1,
          'y': 1,
          'w': 30,
          'h': 30,
          'note': '1% margin rect',
        });
        expect(legacyPctRes.isError, isFalse);
        final pctRect = history.first.annotations.last.rect!;
        expect(pctRect.left, closeTo(0.01, 1e-6));
        expect(pctRect.top, closeTo(0.01, 1e-6));
        expect(pctRect.width, closeTo(0.30, 1e-6));
        expect(pctRect.height, closeTo(0.30, 1e-6));

        // 3) Legacy normalized point: all coords in [0, 1] -> scaled to 0..100 -> 0.5, 0.75
        final legacyNormRes = await legacyAdd.execute('c_scale_3', {
          'type': 'point',
          'x': 0.5,
          'y': 0.75,
          'note': 'normalized point',
        });
        expect(legacyNormRes.isError, isFalse);
        final normPt = history.first.annotations.last.point!;
        expect(normPt.dx, closeTo(0.5, 1e-6));
        expect(normPt.dy, closeTo(0.75, 1e-6));

        // 4) Single-field update: {x: 1} stays 1% (0.01), while {x: 0.25} scales to 25% (0.25)
        final legacyUpdate = UpdateImageAnnotationTool(
          getHistory: () => history,
          writeAnnotations: (_, anns) async {
            history = [history.first.copyWith(annotations: anns)];
            return true;
          },
        );
        final upd1 = await legacyUpdate.execute('c_scale_4', {
          'annotation_id': 'ann-A',
          'x': 1,
        });
        expect(upd1.isError, isFalse, reason: upd1.content);
        expect(
          history.first.annotations
              .firstWhere((a) => a.id == 'ann-A')
              .rect!
              .left,
          closeTo(0.01, 1e-6),
        );

        final upd2 = await legacyUpdate.execute('c_scale_5', {
          'annotation_id': 'ann-A',
          'x': 0.25,
        });
        expect(upd2.isError, isFalse, reason: upd2.content);
        expect(
          history.first.annotations
              .firstWhere((a) => a.id == 'ann-A')
              .rect!
              .left,
          closeTo(0.25, 1e-6),
        );
      },
    );
  });
}

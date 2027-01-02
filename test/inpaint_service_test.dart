import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/inpaint_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 构造纯色 RGBA 缓冲
  Uint8List solidRgba(int w, int h, int r, int g, int b) {
    final buf = Uint8List(w * h * 4);
    for (var i = 0; i < buf.length; i += 4) {
      buf[i] = r;
      buf[i + 1] = g;
      buf[i + 2] = b;
      buf[i + 3] = 255;
    }
    return buf;
  }

  Future<Uint8List> solidPng(int w, int h, int r, int g, int b) {
    return encodeRawRgbaToPng(solidRgba(w, h, r, g, b), w, h);
  }

  group('InpaintService 几何与图像处理算法测试', () {
    test('resolveGeometry 正常选区正确扩展外延上下文并等比放大至 1MP 潜空间', () {
      // 原图 1024x1024，选区在中心 (400, 400, 200, 200)
      final geometry = InpaintService.resolveGeometry(
        sourceWidth: 1024,
        sourceHeight: 1024,
        selectionRect: const Rect.fromLTWH(400, 400, 200, 200),
        contextPadding: 64.0,
      );

      expect(geometry.focusBounds, const Rect.fromLTWH(400, 400, 200, 200));
      // 上下文扩展 64px: cropW = 200 + 128 = 328, cropH = 328
      // cx = 500, cy = 500 -> cropX = 500 - 164 = 336, cropY = 336
      expect(geometry.contextCrop.left, 336.0);
      expect(geometry.contextCrop.top, 336.0);
      expect(geometry.contextCrop.width, 328.0);
      expect(geometry.contextCrop.height, 328.0);

      // 请求尺寸必须对齐 64 网格且总像素 <= 1048576
      expect(geometry.requestWidth % 64, 0);
      expect(geometry.requestHeight % 64, 0);
      expect(geometry.requestArea, lessThanOrEqualTo(1048576));
      expect(geometry.isOpusFree, isTrue);
      expect(geometry.scale, greaterThan(1.0));
    });

    test('resolveGeometry 边界选区自动受限在原图边界内', () {
      // 选区贴在左上角 (0, 0, 100, 100)
      final geometry = InpaintService.resolveGeometry(
        sourceWidth: 1024,
        sourceHeight: 1024,
        selectionRect: const Rect.fromLTWH(0, 0, 100, 100),
        contextPadding: 64.0,
      );

      expect(geometry.contextCrop.left, 0.0);
      expect(geometry.contextCrop.top, 0.0);
      expect(geometry.contextCrop.right, lessThanOrEqualTo(1024.0));
      expect(geometry.contextCrop.bottom, lessThanOrEqualTo(1024.0));
      expect(geometry.requestWidth % 64, 0);
      expect(geometry.requestHeight % 64, 0);
    });

    test(
      'prepareFocusedRequestData 与 compositeFocusedResult 完整回贴流水线测试',
      () async {
        // 构造一张 512x512 的红色测试图
        final sourceBytes = await solidPng(512, 512, 255, 0, 0);

        final geometry = InpaintService.resolveGeometry(
          sourceWidth: 512,
          sourceHeight: 512,
          selectionRect: const Rect.fromLTWH(100, 100, 100, 100),
          contextPadding: 32.0,
        );

        // 准备请求数据
        final reqData = await InpaintService.prepareFocusedRequestData(
          sourceImageBytes: sourceBytes,
          geometry: geometry,
        );

        final decodedReqSource = await decodeToRawRgba(reqData.sourceBytes);
        final decodedReqMask = await decodeToRawRgba(reqData.maskBytes);

        expect(decodedReqSource, isNotNull);
        expect(decodedReqSource!.width, geometry.requestWidth);
        expect(decodedReqSource.height, geometry.requestHeight);

        expect(decodedReqMask, isNotNull);
        expect(decodedReqMask!.width, geometry.requestWidth);
        expect(decodedReqMask.height, geometry.requestHeight);

        // 模拟生成的潜空间图像 (全绿图像)
        final patchBytes = await solidPng(
          geometry.requestWidth,
          geometry.requestHeight,
          0,
          255,
          0,
        );

        // 执行无损贴回原图
        final compositedBytes = await InpaintService.compositeFocusedResult(
          originalSourceBytes: sourceBytes,
          generatedPatchBytes: patchBytes,
          geometry: geometry,
        );

        final decodedComposited = await decodeToRawRgba(compositedBytes);
        expect(decodedComposited, isNotNull);
        expect(decodedComposited!.width, 512);
        expect(decodedComposited.height, 512);

        // 验证未裁剪区域仍为红色 (例如原图坐标 10, 10)
        final uncropped =
            decodedComposited.rgba[decodedComposited.offsetOf(10, 10)];
        expect(uncropped, 255);
        expect(
          decodedComposited.rgba[decodedComposited.offsetOf(10, 10) + 1],
          0,
        );

        // 验证裁剪回贴区域中心为绿色 (例如原图坐标 150, 150)
        expect(decodedComposited.rgba[decodedComposited.offsetOf(150, 150)], 0);
        expect(
          decodedComposited.rgba[decodedComposited.offsetOf(150, 150) + 1],
          255,
        );
      },
    );

    for (final withMask in [false, true]) {
      for (final patchSize in [(256, 192), (128, 96)]) {
        test('焦点回贴保持裁剪框和图案位置 mask=$withMask patch=$patchSize', () async {
          const width = 240;
          const height = 180;
          const crop = Rect.fromLTWH(24, 32, 80, 48);
          const geometry = InpaintGeometry(
            focusBounds: crop,
            contextCrop: crop,
            requestWidth: 256,
            requestHeight: 192,
            scale: 4,
          );
          final source = await solidPng(width, height, 30, 30, 30);
          final (pw, ph) = patchSize;
          final patch = solidRgba(pw, ph, 0, 200, 0);
          // 左半绿、右半蓝：不能只验证纯色中心，否则拉伸错位也会通过。
          for (var y = 0; y < ph; y++) {
            for (var x = pw ~/ 2; x < pw; x++) {
              final i = (y * pw + x) * 4;
              patch[i + 1] = 0;
              patch[i + 2] = 200;
            }
          }
          final result = (await decodeToRawRgba(
            await InpaintService.compositeFocusedResult(
              originalSourceBytes: source,
              generatedPatchBytes: await encodeRawRgbaToPng(patch, pw, ph),
              geometry: geometry,
              sourceMask: withMask
                  ? InpaintService.buildSourceMask(
                      sourceWidth: width,
                      sourceHeight: height,
                    )
                  : null,
            ),
          ))!;
          expect(result.width, width);
          expect(result.height, height);
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              final i = result.offsetOf(x, y);
              if (!crop.contains(Offset(x.toDouble(), y.toDouble()))) {
                expect(result.rgba.sublist(i, i + 4), [
                  30,
                  30,
                  30,
                  255,
                ], reason: '裁剪框外 ($x,$y) 不应改变');
              }
            }
          }
          expect(result.rgba[result.offsetOf(44, 56) + 1], 200);
          expect(result.rgba[result.offsetOf(84, 56) + 2], 200);
        });
      }
    }

    test('焦点羽化保持不透明且同色回贴无白环', () async {
      final source = await solidPng(256, 192, 32, 32, 32);
      const geometry = InpaintGeometry(
        focusBounds: Rect.fromLTWH(72, 64, 48, 32),
        contextCrop: Rect.fromLTWH(40, 32, 112, 96),
        requestWidth: 448,
        requestHeight: 384,
        scale: 4,
      );
      final result = (await decodeToRawRgba(
        await InpaintService.compositeFocusedResult(
          originalSourceBytes: source,
          generatedPatchBytes: await solidPng(448, 384, 32, 32, 32),
          geometry: geometry,
          sourceMask: InpaintService.buildSourceMask(
            sourceWidth: 256,
            sourceHeight: 192,
            selectionRect: const Rect.fromLTWH(
              72 / 256,
              64 / 192,
              48 / 256,
              32 / 192,
            ),
          ),
        ),
      ))!;
      for (var i = 0; i < result.rgba.length; i += 4) {
        expect(result.rgba[i + 3], 255, reason: '羽化不得降低原图 alpha');
        for (var c = 0; c < 3; c++) {
          expect(result.rgba[i + c], closeTo(32, 1));
        }
      }
    });

    test('InpaintParams JSON 往返序列化正确', () {
      const params = InpaintParams(
        mode: InpaintMode.focus,
        selectionRect: Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
        contextPadding: 80.0,
        strength: 0.85,
        noise: 0.10,
        customPrompt: 'masterpiece, glowing eyes',
        useMainPrompt: false,
      );

      final json = params.toJson();
      final fromJson = InpaintParams.fromJson(json);

      expect(fromJson.mode, InpaintMode.focus);
      expect(fromJson.selectionRect!.left, closeTo(0.1, 1e-5));
      expect(fromJson.selectionRect!.top, closeTo(0.2, 1e-5));
      expect(fromJson.selectionRect!.width, closeTo(0.3, 1e-5));
      expect(fromJson.selectionRect!.height, closeTo(0.4, 1e-5));
      expect(fromJson.contextPadding, 80.0);
      expect(fromJson.strength, 0.85);
      expect(fromJson.noise, 0.10);
      expect(fromJson.customPrompt, 'masterpiece, glowing eyes');
      expect(fromJson.useMainPrompt, isFalse);
    });

    test('InpaintParams 画笔描边 JSON 往返与生效选区', () {
      const params = InpaintParams(
        brushStrokes: [
          InpaintBrushStroke(
            points: [Offset(0.2, 0.2), Offset(0.4, 0.2)],
            radius: 0.05,
          ),
          InpaintBrushStroke(
            points: [Offset(0.6, 0.6), Offset(0.8, 0.6)],
            radius: 0.03,
          ),
        ],
        brushRadius: 0.07,
      );

      final restored = InpaintParams.fromJson(params.toJson());
      expect(restored.hasBrushMask, isTrue);
      expect(restored.brushStrokes.length, 2);
      expect(restored.brushStrokes[0].points, [
        const Offset(0.2, 0.2),
        const Offset(0.4, 0.2),
      ]);
      expect(restored.brushStrokes[1].radius, 0.03);
      expect(restored.brushRadius, 0.07);

      // 生效选区为描边包围盒外扩最大半径
      final eff = restored.effectiveSelectionRect;
      expect(eff.left, closeTo(0.15, 1e-5));
      expect(eff.top, closeTo(0.15, 1e-5));
      expect(eff.right, closeTo(0.85, 1e-5));
      expect(eff.bottom, closeTo(0.65, 1e-5));

      // 无描边时回退到矩形选区默认居中半幅
      expect(
        const InpaintParams().effectiveSelectionRect,
        const Rect.fromLTWH(0.25, 0.25, 0.5, 0.5),
      );
    });

    test('buildSourceMask 矩形选区与画笔描边栅格化', () {
      // 矩形选区：仅选区内为白
      final rectMask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 100,
        selectionRect: const Rect.fromLTWH(0.25, 0.25, 0.5, 0.5),
      );
      expect(rectMask.width, 200);
      expect(rectMask.height, 100);
      expect(rectMask.rgba[rectMask.offsetOf(100, 50)], 255);
      expect(rectMask.rgba[rectMask.offsetOf(10, 10)], 0);

      // 无选区无描边：整图全白
      final fullMask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 100,
      );
      expect(fullMask.rgba[fullMask.offsetOf(10, 10)], 255);

      // 画笔描边：轨迹中心为白，远端为黑
      final strokeMask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 200,
        brushStrokes: const [
          InpaintBrushStroke(points: [Offset(0.5, 0.5)], radius: 0.05),
        ],
      );
      expect(strokeMask.rgba[strokeMask.offsetOf(100, 100)], 255);
      expect(strokeMask.rgba[strokeMask.offsetOf(10, 10)], 0);
    });

    test('compositeFocusedResult 带蒙版回贴：外延环保留原图像素', () async {
      // 构造 512x512 红色原图，选区 (100,100,100,100)，蒙版为该选区矩形
      final sourceBytes = await solidPng(512, 512, 255, 0, 0);

      final geometry = InpaintService.resolveGeometry(
        sourceWidth: 512,
        sourceHeight: 512,
        selectionRect: const Rect.fromLTWH(100, 100, 100, 100),
        contextPadding: 32.0,
      );

      final sourceMask = InpaintService.buildSourceMask(
        sourceWidth: 512,
        sourceHeight: 512,
        selectionRect: const Rect.fromLTWH(
          0.1953125,
          0.1953125,
          0.1953125,
          0.1953125,
        ),
      );

      // 生成的补丁为全绿
      final patchBytes = await solidPng(
        geometry.requestWidth,
        geometry.requestHeight,
        0,
        255,
        0,
      );

      final compositedBytes = await InpaintService.compositeFocusedResult(
        originalSourceBytes: sourceBytes,
        generatedPatchBytes: patchBytes,
        geometry: geometry,
        sourceMask: sourceMask,
      );
      final result = (await decodeToRawRgba(compositedBytes))!;

      // 选区中心 (蒙版内) 为绿色
      expect(result.rgba[result.offsetOf(150, 150) + 1], 255);
      expect(result.rgba[result.offsetOf(150, 150)], 0);

      // 外延环境带内 (裁剪框内但蒙版外) 保留红色原图
      final crop = geometry.contextCrop;
      final ringX = (crop.left + 4).round();
      final ringY = (crop.top + 4).round();
      expect(result.rgba[result.offsetOf(ringX, ringY)], 255);
      expect(result.rgba[result.offsetOf(ringX, ringY) + 1], 0);

      // 裁剪框外不受影响
      expect(result.rgba[result.offsetOf(10, 10)], 255);

      // 潜空间量化边缘：蒙版外但在膨胀羽化范围内的像素同样被补丁覆盖
      // (服务端按 8px 格子重绘，硬按原蒙版回贴会残留原图色环)
      final edgePixel = result.rgba[result.offsetOf(97, 150)];
      expect(edgePixel, lessThan(200));
    });

    test('buildSourceMask 反向画笔 (橡皮) 在蒙版上打黑抵消先前笔迹', () {
      final mask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 200,
        brushStrokes: const [
          InpaintBrushStroke(points: [Offset(0.5, 0.5)], radius: 0.10),
          InpaintBrushStroke(
            points: [Offset(0.5, 0.5)],
            radius: 0.05,
            isEraser: true,
          ),
        ],
      );
      // 中心被反向画笔擦回黑
      expect(mask.rgba[mask.offsetOf(100, 100)], 0);
      // 外环 (正向半径内、橡皮半径外) 仍为白
      expect(mask.rgba[mask.offsetOf(100, 85)], 255);
      // 远处为黑
      expect(mask.rgba[mask.offsetOf(5, 5)], 0);
    });

    test('buildSourceMask 只有橡皮描边时回退矩形选区', () {
      final mask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 200,
        brushStrokes: const [
          InpaintBrushStroke(
            points: [Offset(0.5, 0.5)],
            radius: 0.20,
            isEraser: true,
          ),
        ],
        selectionRect: const Rect.fromLTWH(0.1, 0.1, 0.3, 0.3),
      );
      // 没有任何正向描边 → 蒙版回退矩形选区，而不是被橡皮栅格化成全黑空转
      expect(mask.rgba[mask.offsetOf(30, 30)], 255);
      expect(mask.rgba[mask.offsetOf(100, 100)], 0);
    });

    test('buildSourceMask 稀疏快刷轨迹插值连续不出现断层圆点', () {
      // 两点相距 160px，笔刷半径仅 4px：必须连续连通而非只在两端盖章
      final mask = InpaintService.buildSourceMask(
        sourceWidth: 200,
        sourceHeight: 200,
        brushStrokes: const [
          InpaintBrushStroke(
            points: [Offset(0.1, 0.5), Offset(0.9, 0.5)],
            radius: 0.02,
          ),
        ],
      );
      for (var x = 20; x <= 180; x += 4) {
        expect(
          mask.rgba[mask.offsetOf(x, 100)],
          255,
          reason: '连线中段 ($x, 100) 不应断开',
        );
      }
      // 上下远离笔迹处保持黑
      expect(mask.rgba[mask.offsetOf(100, 80)], 0);
      expect(mask.rgba[mask.offsetOf(100, 120)], 0);
    });

    test('quantizeMaskToLatentGrid 按格中心采样量化到 8px 整格', () {
      final buf = Uint8List(64 * 64 * 4);
      for (var i = 0; i < buf.length; i += 4) {
        buf[i + 3] = 255;
      }
      // 1px 竖线 x=20，贯穿格 2 (16..23) 的中心 (20)
      for (var y = 0; y < 64; y++) {
        final i = (y * 64 + 20) * 4;
        buf[i] = 255;
        buf[i + 1] = 255;
        buf[i + 2] = 255;
      }
      final q = InpaintService.quantizeMaskToLatentGrid(
        RawRgbaImage(rgba: buf, width: 64, height: 64),
      );
      // 被采样命中的格整格涂白
      expect(q.rgba[q.offsetOf(16, 32)], 255);
      expect(q.rgba[q.offsetOf(23, 32)], 255);
      // 未命中格保持黑
      expect(q.rgba[q.offsetOf(8, 32)], 0);
      expect(q.rgba[q.offsetOf(24, 32)], 0);
    });

    test('resolveStandardRequestSize 对齐源图尺寸到 64 网格并限制上限', () {
      // 正好对齐
      expect(InpaintService.resolveStandardRequestSize(1024, 1024), (
        width: 1024,
        height: 1024,
      ));
      // 非对齐尺寸四舍五入到 64 网格
      final odd = InpaintService.resolveStandardRequestSize(833, 1217);
      expect(odd.width % 64, 0);
      expect(odd.height % 64, 0);
      // 超大源图 (如 2x 超分 2432x3328) 等比收敛到 3MP 内
      final huge = InpaintService.resolveStandardRequestSize(2432, 3328);
      expect(huge.width * huge.height, lessThanOrEqualTo(3145728));
      expect(huge.width % 64, 0);
      expect(huge.height % 64, 0);
    });

    test('computeStrokeMaskBounds 正向描边返回含半径的归一化包围盒', () {
      final bounds = InpaintService.computeStrokeMaskBounds(const [
        InpaintBrushStroke(points: [Offset(0.5, 0.5)], radius: 0.10),
      ]);
      expect(bounds, isNotNull);
      // 中心 0.5 ± 半径 0.1，256 栅格下误差 <= 1/256
      expect(bounds!.left, closeTo(0.40, 0.01));
      expect(bounds.top, closeTo(0.40, 0.01));
      expect(bounds.right, closeTo(0.60, 0.01));
      expect(bounds.bottom, closeTo(0.60, 0.01));
    });

    test('computeStrokeMaskBounds 橡皮擦除后包围盒收缩到剩余蒙版', () {
      // 两个分离圆点，右侧那个被橡皮完全擦掉 → 包围盒只剩左侧
      final bounds = InpaintService.computeStrokeMaskBounds(const [
        InpaintBrushStroke(points: [Offset(0.2, 0.5)], radius: 0.05),
        InpaintBrushStroke(points: [Offset(0.8, 0.5)], radius: 0.05),
        InpaintBrushStroke(
          points: [Offset(0.8, 0.5)],
          radius: 0.06,
          isEraser: true,
        ),
      ]);
      expect(bounds, isNotNull);
      expect(bounds!.right, lessThan(0.35));
      expect(bounds.left, closeTo(0.15, 0.01));
    });

    test('computeStrokeMaskBounds 全被擦掉返回 Rect.zero，无正向描边返回 null', () {
      expect(
        InpaintService.computeStrokeMaskBounds(const [
          InpaintBrushStroke(points: [Offset(0.5, 0.5)], radius: 0.10),
          InpaintBrushStroke(
            points: [Offset(0.5, 0.5)],
            radius: 0.12,
            isEraser: true,
          ),
        ]),
        Rect.zero,
      );
      expect(
        InpaintService.computeStrokeMaskBounds(const [
          InpaintBrushStroke(
            points: [Offset(0.5, 0.5)],
            radius: 0.10,
            isEraser: true,
          ),
        ]),
        isNull,
      );
    });

    test('InpaintParams.effectiveSelectionRect 优先栅格化包围盒并回退', () {
      const strokes = [
        InpaintBrushStroke(points: [Offset(0.2, 0.5)], radius: 0.05),
        InpaintBrushStroke(points: [Offset(0.8, 0.5)], radius: 0.05),
      ];
      // 无 maskBounds (旧数据) → 几何并集，右缘接近 0.85
      final legacy = InpaintParams(brushStrokes: strokes);
      expect(legacy.effectiveSelectionRect.right, greaterThan(0.8));

      // 有 maskBounds (提交时计算，右侧已被擦掉) → 收缩
      final shrunk = InpaintParams(
        brushStrokes: strokes,
        maskBounds: const Rect.fromLTWH(0.15, 0.45, 0.10, 0.10),
      );
      expect(
        shrunk.effectiveSelectionRect,
        const Rect.fromLTWH(0.15, 0.45, 0.10, 0.10),
      );

      // maskBounds 为 Rect.zero (全被擦掉) → 回退矩形选区
      const sel = Rect.fromLTWH(0.1, 0.1, 0.3, 0.3);
      final erased = InpaintParams(
        brushStrokes: strokes,
        maskBounds: Rect.zero,
        selectionRect: sel,
      );
      expect(erased.effectiveSelectionRect, sel);
    });

    test('InpaintParams JSON 往返保留 maskBounds', () {
      const params = InpaintParams(
        brushStrokes: [
          InpaintBrushStroke(points: [Offset(0.2, 0.5)], radius: 0.05),
        ],
        maskBounds: Rect.fromLTWH(0.15, 0.45, 0.10, 0.10),
      );
      final restored = InpaintParams.fromJson(params.toJson());
      expect(restored.maskBounds, params.maskBounds);
      expect(restored.effectiveSelectionRect, params.maskBounds);

      // 清空蒙版时 copyWith 应一并清除 maskBounds
      final cleared = params.copyWith(
        clearBrushStrokes: true,
        clearMaskBounds: true,
      );
      expect(cleared.maskBounds, isNull);
      expect(cleared.brushStrokes, isEmpty);
    });
  });
}

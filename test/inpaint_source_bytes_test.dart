import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_novelai_repository.dart';

import 'helpers/test_png_fixtures.dart';

Uint8List _png(int red, int green, int blue) =>
    encodeSolidTestPng(width: 64, height: 64, r: red, g: green, b: blue);

void _expectColor(Uint8List png, int red, int green, int blue) {
  final decoded = img.decodeImage(png);
  expect(decoded, isNotNull);
  final pixel = decoded!.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
  expect(pixel.r.toInt(), red);
  expect(pixel.g.toInt(), green);
  expect(pixel.b.toInt(), blue);
}

NaiGeneratedImage _image({
  required String id,
  required Uint8List bytes,
  String? path,
}) {
  return NaiGeneratedImage(
    id: id,
    bytes: bytes,
    originalFilePath: path,
    params: const NaiGenerationParams(prompt: 'repair', width: 64, height: 64),
    seed: 7,
    isOpusFree: false,
    createdAt: DateTime(2026, 5, 1),
  );
}

class _InfillService extends NovelAiService {
  _InfillService(this.result, {List<Uint8List>? results})
    : _results = results ?? [result];

  final Uint8List result;
  final List<Uint8List> _results;
  Uint8List? received;
  int calls = 0;
  final List<int> seeds = <int>[];

  Uint8List _nextResult() =>
      _results[(calls - 1).clamp(0, _results.length - 1)];

  void _record(Uint8List source) {
    calls++;
    received = Uint8List.fromList(source);
  }

  @override
  Future<List<Uint8List>> generateInfill({
    required String apiKey,
    required NaiGenerationParams params,
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
  }) async {
    _record(sourceBytes);
    seeds.add(params.seed);
    return [_nextResult()];
  }

  @override
  Stream<NaiStreamProgress> generateInfillStream({
    required String apiKey,
    required NaiGenerationParams params,
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
  }) async* {
    _record(sourceBytes);
    seeds.add(params.seed);
    yield NaiStreamProgress.finalResult(finalImage: _nextResult());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('inpaint_source_bytes_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('换图发送后，缓存命中的空历史对象仍把原图送去焦点和常规修复', () async {
    const red = 20, green = 40, blue = 60;
    final bytes = _png(red, green, blue);
    final file = File(p.join(temp.path, 'cached.png'));
    await file.writeAsBytes(bytes);
    final service = _InfillService(_png(1, 2, 3));
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(
      _image(id: 'cached', bytes: bytes, path: file.path),
    );
    final history = repo.history.first;
    expect(history.bytes, isEmpty);
    expect(repo.lruImageCache[history.id], bytes);

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    vm.inpaint.setSelectionRect(const Rect.fromLTWH(0.25, 0.25, 0.5, 0.5));

    for (final mode in [InpaintMode.focus, InpaintMode.standard]) {
      for (final stream in [false, true]) {
        await vm.updateConfig(
          vm.config.copyWith(
            novelAiKey: 'test-key',
            enableImagePersistence: false,
            enableStreamPreview: stream,
            autoSaveImages: false,
          ),
        );
        vm.inpaint.setMode(mode);
        final before = service.calls;
        vm.inpaint.sendImage(history);
        expect(vm.inpaint.sourceImage!.bytes, isEmpty);
        expect(identical(vm.inpaint.sourceImage, history), isTrue);

        await vm.inpaint.executeInpaint();

        expect(vm.errorMessage, isNull);
        expect(vm.inpaint.isExecutingInpaint, isFalse);
        expect(service.calls, before + 1);
        expect(history.bytes, isEmpty);
        _expectColor(service.received!, red, green, blue);
      }
    }
    expect(repo.historyImageLoadCalls, 0);
  });

  test('缓存没有原图时，从文件载入后再修复，不把空 bytes 送出去', () async {
    const red = 9, green = 80, blue = 200;
    final bytes = _png(red, green, blue);
    final file = File(p.join(temp.path, 'disk.png'));
    await file.writeAsBytes(bytes);
    final service = _InfillService(_png(4, 5, 6));
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(
      _image(id: 'disk', bytes: Uint8List(0), path: file.path),
    );
    final history = repo.history.first;
    expect(history.bytes, isEmpty);
    expect(repo.lruImageCache.containsKey(history.id), isFalse);

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    await vm.updateConfig(
      vm.config.copyWith(
        novelAiKey: 'test-key',
        enableImagePersistence: false,
        enableStreamPreview: false,
        autoSaveImages: false,
      ),
    );
    vm.inpaint.setMode(InpaintMode.standard);
    vm.inpaint.sendImage(history);

    await vm.inpaint.executeInpaint();

    expect(vm.errorMessage, isNull);
    expect(service.calls, 1);
    expect(repo.historyImageLoadCalls, 1);
    expect(history.bytes, isEmpty);
    _expectColor(service.received!, red, green, blue);
  });

  test('原图字节和文件都缺失时，请求发出前结束', () async {
    final service = _InfillService(_png(1, 1, 1));
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(_image(id: 'missing', bytes: Uint8List(0)));
    final history = repo.history.first;
    expect(history.bytes, isEmpty);

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    await vm.updateConfig(
      vm.config.copyWith(
        novelAiKey: 'test-key',
        enableImagePersistence: false,
        enableStreamPreview: true,
        autoSaveImages: false,
      ),
    );
    vm.inpaint.setMode(InpaintMode.standard);
    vm.inpaint.sendImage(history);

    await vm.inpaint.executeInpaint();

    expect(service.calls, 0);
    expect(repo.historyImageLoadCalls, 1);
    expect(vm.inpaint.isExecutingInpaint, isFalse);
    expect(vm.errorMessage, vm.vmL10n.vmInpaintNoImage);
    expect(vm.errorMessage, isNot(contains('无法解码')));
  });

  test('加载尚未完成时改发送另一张图，这次修复仍使用开始时的那张', () async {
    const red = 180, green = 30, blue = 70;
    final bytesA = _png(red, green, blue);
    final service = _InfillService(_png(8, 8, 8));
    final pending = <String, Completer<Uint8List?>>{};
    final repo = FakeNovelAiRepository(
      service: service,
      onLoadHistoryImageBytes: (image) =>
          pending.putIfAbsent(image.id, Completer<Uint8List?>.new).future,
    );
    repo.addImageForTesting(
      _image(id: 'b', bytes: Uint8List(0), path: p.join(temp.path, 'b.png')),
    );
    repo.addImageForTesting(
      _image(id: 'a', bytes: Uint8List(0), path: p.join(temp.path, 'a.png')),
    );
    final sentA = repo.history.firstWhere((image) => image.id == 'a');
    final sentB = repo.history.firstWhere((image) => image.id == 'b');
    expect(sentA.bytes, isEmpty);
    expect(sentB.bytes, isEmpty);

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    await vm.updateConfig(
      vm.config.copyWith(
        novelAiKey: 'test-key',
        enableImagePersistence: false,
        enableStreamPreview: true,
        autoSaveImages: false,
      ),
    );
    vm.inpaint.setMode(InpaintMode.focus);
    vm.inpaint.setSelectionRect(const Rect.fromLTWH(0.2, 0.2, 0.4, 0.4));
    vm.inpaint.sendImage(sentA);

    final operation = vm.inpaint.executeInpaint();
    expect(pending.containsKey('a'), isTrue);
    vm.inpaint.sendImage(sentB);
    expect(vm.inpaint.sourceImage!.id, 'b');
    expect(vm.inpaint.sourceImage!.bytes, isEmpty);

    pending['a']!.complete(bytesA);
    await operation;

    expect(vm.errorMessage, isNull);
    expect(service.calls, 1);
    expect(pending.containsKey('b'), isFalse);
    _expectColor(service.received!, red, green, blue);
    expect(sentA.bytes, isEmpty);
    expect(sentB.bytes, isEmpty);
  });

  test('空 bytes 的历史快照也能成功发送到精准参考、Vibe Transfer 与图生图', () async {
    final bytes = _png(64, 128, 220);
    final file = File(p.join(temp.path, 'ref_source.png'));
    await file.writeAsBytes(bytes);
    final service = _InfillService(_png(1, 1, 1));
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(
      _image(id: 'hist-ref', bytes: Uint8List(0), path: file.path),
    );
    final history = repo.history.first;
    expect(history.bytes, isEmpty);

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);

    final preciseOk = await vm.workbench.sendImageToPreciseReference(history);
    expect(preciseOk, isTrue);
    expect(vm.workbench.preciseReferences.length, equals(1));
    expect(vm.workbench.preciseReferences.first.imageBytes, equals(bytes));

    final vibeOk = await vm.workbench.sendImageToVibeTransfer(history);
    expect(vibeOk, isTrue);
    expect(vm.workbench.vibeReferences.length, equals(1));
    expect(vm.workbench.vibeReferences.first.rawImageBytes, equals(bytes));

    final img2imgOk = await vm.workbench.sendImageToImg2Img(history);
    expect(img2imgOk, isTrue);
    expect(vm.workbench.img2imgReference, isNotNull);
    expect(vm.workbench.img2imgReference!.imageBytes, equals(bytes));
  });

  test('连续修复默认保留干净原底图，支持候选切换对比并显式设为新底图', () async {
    final origBytes = _png(10, 20, 30);
    final res1Bytes = _png(100, 110, 120);
    final res2Bytes = _png(200, 210, 220);
    final res3Bytes = _png(50, 60, 70);
    final service = _InfillService(
      res1Bytes,
      results: [res1Bytes, res2Bytes, res3Bytes],
    );
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(_image(id: 'orig', bytes: origBytes));
    final orig = repo.history.first;

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    await vm.updateConfig(
      vm.config.copyWith(
        novelAiKey: 'test-key',
        enableImagePersistence: false,
        enableStreamPreview: false,
        autoSaveImages: false,
      ),
    );
    vm.inpaint.setMode(InpaintMode.standard);
    vm.inpaint.setSelectionRect(const Rect.fromLTWH(0.2, 0.2, 0.5, 0.5));
    vm.inpaint.sendImage(orig);

    // 第 1 次修复：送出原图，完成后原底图保持不变，自动进入结果检视态
    await vm.inpaint.executeInpaint();
    expect(vm.errorMessage, isNull);
    expect(vm.inpaint.sourceImage!.id, 'orig');
    expect(vm.inpaint.resultCount, 1);
    expect(vm.inpaint.isReviewingResult, isTrue);
    final firstResult = vm.inpaint.activeResult!;
    _expectColor(service.received!, 10, 20, 30);

    // 第 2 次直接重绘：依然送出干净原底图 (不拿第 1 次成品反复重绘损伤画质)
    await vm.inpaint.executeInpaint();
    expect(vm.inpaint.sourceImage!.id, 'orig');
    expect(vm.inpaint.resultCount, 2);
    expect(vm.inpaint.activeResultIndex, 1);
    _expectColor(service.received!, 10, 20, 30);

    // 切回第 1 张候选结果并切到分屏对比态
    vm.inpaint.selectPreviousResult();
    expect(vm.inpaint.activeResultIndex, 0);
    expect(vm.inpaint.activeResult!.id, firstResult.id);
    vm.inpaint.setCompareViewMode(InpaintCompareViewMode.split);
    expect(vm.inpaint.compareViewMode, InpaintCompareViewMode.split);

    // 显式「设为底图」：采用第 1 张候选作为新底图，清空候选并清理旧蒙版 (可撤销)
    vm.inpaint.adoptActiveResultAsSource();
    expect(vm.inpaint.sourceImage!.id, firstResult.id);
    expect(vm.inpaint.hasResults, isFalse);
    expect(vm.inpaint.isReviewingResult, isFalse);
    expect(vm.inpaint.params.selectionRect, isNull);
    expect(vm.inpaint.canUndoMask, isTrue);

    // 撤销恢复选区后执行第 3 次修复：此时送出的是新底图 (res1) 的像素
    vm.inpaint.undoMask();
    expect(vm.inpaint.params.selectionRect, isNotNull);
    await vm.inpaint.executeInpaint();
    expect(vm.inpaint.sourceImage!.id, firstResult.id);
    expect(vm.inpaint.resultCount, 1);
    _expectColor(service.received!, 100, 110, 120);
  });

  test('连续修复沿用工作台种子控制，未设为底图也会推进种子', () async {
    final service = _InfillService(_png(1, 2, 3));
    final repo = FakeNovelAiRepository(service: service);
    repo.addImageForTesting(_image(id: 'seed-source', bytes: _png(10, 20, 30)));
    final source = repo.history.first;

    final vm = StudioViewModel(repository: repo);
    addTearDown(vm.dispose);
    await vm.updateConfig(
      vm.config.copyWith(
        novelAiKey: 'test-key',
        enableImagePersistence: false,
        enableStreamPreview: false,
        autoSaveImages: false,
      ),
    );
    vm.updateParams(
      vm.params.copyWith(
        seed: 100,
        seedMode: NaiSeedMode.increase,
        seedTiming: NaiSeedTiming.before,
      ),
    );
    vm.inpaint.setMode(InpaintMode.standard);
    vm.inpaint.setSelectionRect(const Rect.fromLTWH(0.2, 0.2, 0.5, 0.5));
    vm.inpaint.sendImage(source);

    await vm.inpaint.executeInpaint();
    await vm.inpaint.executeInpaint();

    expect(service.seeds, [101, 102]);
    expect(vm.params.seed, 102);

    vm.updateParams(
      vm.params.copyWith(
        seed: 200,
        seedMode: NaiSeedMode.increase,
        seedTiming: NaiSeedTiming.after,
      ),
    );
    await vm.inpaint.executeInpaint();
    await vm.inpaint.executeInpaint();

    expect(service.seeds, [101, 102, 200, 201]);
    expect(vm.params.seed, 202);
  });
}

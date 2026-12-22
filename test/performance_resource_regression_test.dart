import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('后台词库在首次加载和串行热替换后不保留主线程完整词条表', () async {
    final service = TagDictionaryService.instance;
    await service.ensureLoaded(rawTsvContent: 'old_tag\t100\t旧词\t\t0');
    expect(service.retainedMainEntryCount, 0);
    expect((await service.search('old tag')).first.tag, 'old tag');
    await Future.wait([
      service.replaceWithContent('intermediate_tag\t100\t中间词\t\t0'),
      service.replaceWithContent('new_tag\t100\t新词\t\t0'),
    ]);
    expect(service.retainedMainEntryCount, 0);
    expect(service.translationOf('new tag'), '新词');
    expect((await service.search('new tag')).first.tag, 'new tag');
    expect(await service.search('old tag'), isEmpty);
  });

  test('大图缓存同时按字节预算和张数淘汰，历史不旁路保留原图', () {
    final repo = NovelAiRepository();
    for (var i = 0; i < 3; i++) {
      repo.addImageForTesting(
        NaiGeneratedImage(
          id: '$i',
          bytes: Uint8List(32 * 1024 * 1024),
          localFilePath: 'image_$i.png',
          params: const NaiGenerationParams(prompt: ''),
          createdAt: DateTime.now(),
          seed: 0,
          isOpusFree: true,
        ),
      );
    }
    expect(repo.cachedImageByteCount, NovelAiRepository.maxLruCacheBytes);
    expect(repo.lruImageCache.keys, ['1', '2']);
    expect(repo.imageBytesNotifier.value.keys, ['1', '2']);
    expect(repo.history.every((image) => image.bytes.isEmpty), isTrue);
  });

  test('并行读取同一原图合并为一次加载，共用相同字节缓冲', () async {
    final dir = await Directory.systemTemp.createTemp('nai_image_load_');
    try {
      final file = File('${dir.path}/image.png');
      await file.writeAsBytes([1, 2, 3]);
      final image = NaiGeneratedImage(
        id: 'coalesce',
        bytes: Uint8List(0),
        localFilePath: file.path,
        params: const NaiGenerationParams(prompt: ''),
        createdAt: DateTime.now(),
        seed: 0,
        isOpusFree: true,
      );
      final repo = NovelAiRepository();
      final bytes = await Future.wait([
        repo.loadHistoryImageBytes(image),
        repo.loadHistoryImageBytes(image),
      ]);
      expect(identical(bytes[0], bytes[1]), isTrue);
      expect(repo.cachedImageByteCount, 3);
      await repo.flushPendingImageLoads();
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('缩略图缓存命中不重解码，损坏与原图变更时重建，删除时清理', () async {
    final dir = await Directory.systemTemp.createTemp('nai_thumbnail_');
    try {
      final image = img.Image(width: 1024, height: 768);
      img.fill(image, color: img.ColorRgb8(240, 100, 40));
      final source = File('${dir.path}/original.png');
      await source.writeAsBytes(img.encodePng(image));
      final cacheDir = '${dir.path}/thumbs';
      Future<Uint8List?> load({Uint8List? bytes}) => ImageThumbnailService.load(
        sourcePath: source.path,
        cacheDirectory: cacheDir,
        sourceBytes: bytes,
      );
      final first = (await load())!;
      final decoded = img.decodePng(first)!;
      expect(decoded.width, 240);
      expect(decoded.height, 180);
      // 传入无法解码的缓冲，已有缓存仍应直接命中。
      expect(await load(bytes: Uint8List(0)), first);
      var caches = await Directory(cacheDir).list().toList();
      expect(caches, hasLength(1));
      await File(caches.single.path).writeAsBytes([0]);
      expect(await load(), first);
      await source.setLastModified(
        DateTime.now().add(const Duration(seconds: 2)),
      );
      expect(await load(), first);
      caches = await Directory(cacheDir).list().toList();
      expect(caches, hasLength(1));
      await ImageThumbnailService.remove(source.path, cacheDir);
      expect(await Directory(cacheDir).list().toList(), isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  group('ViewModel 领域控制器隔离与 updateConfig 脏检查回归', () {
    test('updateConfig 修改无关配置时不重建 Harness/Provider', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = LlmProviderConfig(
        id: 'p1',
        name: 'TestProvider',
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-key',
        models: const [LlmModelConfig(id: 'm1', name: 'M1')],
        activeModelId: 'm1',
      );
      final initial = AppConfig(
        llmProviders: [provider],
        activeLlmProviderId: 'p1',
      );
      final vm = StudioViewModel(initialConfig: initial);
      await vm.init();
      final beforeProvider = vm.providerForTesting;
      expect(beforeProvider, isNotNull);

      await vm.updateConfig(
        vm.config.copyWith(
          stripMetadata: !vm.config.stripMetadata,
          enableWatermark: !vm.config.enableWatermark,
        ),
      );
      expect(identical(vm.providerForTesting, beforeProvider), isTrue);

      await vm.updateConfig(
        vm.config.copyWith(agentMaxTurns: vm.config.agentMaxTurns + 5),
      );
      expect(identical(vm.providerForTesting, beforeProvider), isFalse);

      vm.dispose();
    });

    test('工作台参数、修复蒙版与词库排序修改仅触发各自领域控制器，不引发全局广播', () async {
      SharedPreferences.setMockInitialValues({});
      final vm = StudioViewModel(initialConfig: const AppConfig());
      await vm.init();

      var globalCalls = 0;
      var promptTextCalls = 0;
      var workbenchCalls = 0;
      var inpaintCalls = 0;
      var libraryCalls = 0;
      var chatCalls = 0;
      var canvasCalls = 0;
      vm.addListener(() => globalCalls++);
      vm.workbench.promptTextNotifier.addListener(() => promptTextCalls++);
      vm.workbench.addListener(() => workbenchCalls++);
      vm.inpaint.addListener(() => inpaintCalls++);
      vm.library.addListener(() => libraryCalls++);
      vm.chat.addListener(() => chatCalls++);
      vm.canvas.addListener(() => canvasCalls++);

      // 1. 纯提示词编辑仅通知 promptTextNotifier；结构性生图参数变更通知 workbench
      vm.updatePrompt('1girl, solo, silver hair');
      expect(promptTextCalls, 1);
      expect(workbenchCalls, 0);
      vm.updateParams(vm.params.copyWith(steps: 24, scale: 6.5));
      expect(workbenchCalls, 1);
      expect(globalCalls, 0);

      // 2. 修复参数/工具/描边变更仅通知 inpaint
      vm.inpaint.setStrength(0.65);
      vm.inpaint.setTool(InpaintTool.brush);
      vm.inpaint.commitStroke(const [Offset(0.2, 0.2), Offset(0.4, 0.4)]);
      expect(inpaintCalls, 3);
      expect(globalCalls, 0);

      // 3. 词库排序变更仅通知 library
      await vm.library.setSortMode(PromptLibrarySortMode.titleAsc);
      expect(libraryCalls, 1);
      expect(globalCalls, 0);

      // 4. 对话思考展开切换仅通知 chat
      vm.chat.toggleThinkingExpanded();
      expect(chatCalls, 1);
      expect(globalCalls, 0);

      // 5. 画板未读横幅与水印开关仅通知 canvas
      vm.canvas.dismissUnseenBanner();
      vm.canvas.setStripMetadata(!vm.canvas.stripMetadata);
      expect(canvasCalls, 2);
      expect(globalCalls, 0);

      vm.dispose();
    });
  });
}

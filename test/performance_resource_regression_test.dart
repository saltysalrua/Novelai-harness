import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _SyntheticNovelAiService extends NovelAiService {
  final Uint8List payload;

  _SyntheticNovelAiService(this.payload);

  @override
  Future<List<Uint8List>> generateImage({
    required String apiKey,
    required NaiGenerationParams params,
  }) async => [payload];
}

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
        vm.config.copyWith(agentMaxRetries: vm.config.agentMaxRetries + 2),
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

  group('In-memory history bounds & LRU-only byte retention (Part 2)', () {
    test(
      '30 synthetic 4 MB PNGs with persistence disabled and empty saveDir stay bounded in count and preserve diskless bytes beyond LRU',
      () async {
        final syntheticBytes = Uint8List(4 * 1024 * 1024);
        final repo = NovelAiRepository(
          service: _SyntheticNovelAiService(syntheticBytes),
        );
        addTearDown(repo.dispose);

        const maxImages = 10;
        for (var i = 0; i < 30; i++) {
          await repo.generate(
            apiKey: 'CANARY_NAI_KEY',
            params: const NaiGenerationParams(prompt: '1girl', seed: 1),
            persistence: const ImagePersistenceOptions(
              saveDir: '',
              enablePersistence: false,
              maxImages: maxImages,
              autoSave: false,
            ),
          );
          expect(repo.history.length, lessThanOrEqualTo(maxImages));
          expect(
            repo.cachedImageByteCount,
            lessThanOrEqualTo(NovelAiRepository.maxLruCacheBytes),
          );
        }

        expect(repo.history, hasLength(maxImages));
        // Diskless entries have no file backing, so retained history entries
        // preserve their bytes so images beyond the 5-image LRU remain recoverable.
        expect(repo.history.every((img) => img.bytes.isNotEmpty), isTrue);
        expect(
          repo.lruImageCache.length,
          lessThanOrEqualTo(NovelAiRepository.maxLruCacheSize),
        );
        expect(
          repo.cachedImageByteCount,
          lessThanOrEqualTo(NovelAiRepository.maxLruCacheBytes),
        );
      },
    );

    test(
      'persistence disabled with saveDir trims history and deletes cache files without writing image_history.json',
      () async {
        final dir = await Directory.systemTemp.createTemp('nai_no_persist_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final sampleImg = img.Image(width: 16, height: 16);
        img.fill(sampleImg, color: img.ColorRgb8(120, 180, 220));
        final pngBytes = Uint8List.fromList(img.encodePng(sampleImg));

        final repo = NovelAiRepository(
          service: _SyntheticNovelAiService(pngBytes),
        );
        addTearDown(repo.dispose);

        for (var i = 0; i < 6; i++) {
          await repo.generate(
            apiKey: 'CANARY_NAI_KEY',
            params: NaiGenerationParams(prompt: 'test $i', seed: i + 1),
            persistence: ImagePersistenceOptions(
              saveDir: dir.path,
              enablePersistence: false,
              maxImages: 3,
              autoSave: false,
            ),
          );
        }

        expect(repo.history, hasLength(3));
        expect(repo.history.every((e) => e.bytes.isEmpty), isTrue);
        expect(
          File(p.join(dir.path, 'image_history.json')).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'concurrent generate and trimHistory calls serialize cleanly under _historyPersistLock',
      () async {
        final syntheticBytes = Uint8List(64 * 1024);
        final repo = NovelAiRepository(
          service: _SyntheticNovelAiService(syntheticBytes),
        );
        addTearDown(repo.dispose);

        await Future.wait([
          for (var i = 0; i < 12; i++)
            repo.generate(
              apiKey: 'CANARY_NAI_KEY',
              params: NaiGenerationParams(prompt: 'p$i', seed: i + 1),
              persistence: const ImagePersistenceOptions(
                saveDir: '',
                enablePersistence: false,
                maxImages: 5,
                autoSave: false,
              ),
            ),
          for (var i = 0; i < 6; i++) repo.trimHistory(maxImages: 4),
        ]);

        expect(repo.history.length, lessThanOrEqualTo(5));
        expect(repo.history.every((e) => e.bytes.isNotEmpty), isTrue);
        final historyIds = repo.history.map((e) => e.id).toSet();
        expect(repo.lruImageCache.keys.every(historyIds.contains), isTrue);
      },
    );

    test(
      'StudioViewModel.updateConfig trims in-memory history when persistence is disabled and maxPersistentImages shrinks',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = NovelAiRepository();
        for (var i = 0; i < 8; i++) {
          repo.addImageForTesting(
            NaiGeneratedImage(
              id: 'diskless_$i',
              bytes: Uint8List(1024),
              params: const NaiGenerationParams(prompt: 'test'),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }
        final vm = StudioViewModel(
          repository: repo,
          initialConfig: const AppConfig(
            enableImagePersistence: false,
            maxPersistentImages: 10,
            saveDirectory: '',
          ),
        );
        await vm.init();
        addTearDown(vm.dispose);

        expect(repo.history, hasLength(8));
        await vm.updateConfig(vm.config.copyWith(maxPersistentImages: 3));
        expect(repo.history, hasLength(3));
        expect(repo.history.every((e) => e.bytes.isNotEmpty), isTrue);
      },
    );
  });

  group('Indexed thumbnail cache & bounded concurrent loading (Part 4)', () {
    setUp(ImageThumbnailService.clearIndexForTesting);
    tearDown(ImageThumbnailService.clearIndexForTesting);

    test(
      'loading N distinct images into empty cache directory lists directory at most once and leaves no .tmp files',
      () async {
        final dir = await Directory.systemTemp.createTemp('nai_thumb_index_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final cacheDir = p.join(dir.path, 'thumbs');
        final sample = img.Image(width: 64, height: 64);
        img.fill(sample, color: img.ColorRgb8(60, 140, 220));
        final pngBytes = Uint8List.fromList(img.encodePng(sample));

        const count = 20;
        final paths = <String>[];
        for (var i = 0; i < count; i++) {
          final file = File(p.join(dir.path, 'img_$i.png'));
          await file.writeAsBytes(pngBytes);
          paths.add(file.path);
        }

        for (final path in paths) {
          final thumb = await ImageThumbnailService.load(
            sourcePath: path,
            cacheDirectory: cacheDir,
          );
          expect(thumb, isNotNull);
        }

        // Empty cacheDir didn't exist initially -> 0 listings, or at most 1 if pre-created.
        expect(
          ImageThumbnailService.debugDirectoryListCount,
          lessThanOrEqualTo(1),
        );

        final entries = await Directory(cacheDir).list().toList();
        expect(entries, hasLength(count));
        expect(entries.any((e) => e.path.endsWith('.tmp')), isFalse);

        // Removing via index requires zero additional directory listings.
        final listsBeforeRemove = ImageThumbnailService.debugDirectoryListCount;
        await ImageThumbnailService.remove(paths.first, cacheDir);
        expect(
          ImageThumbnailService.debugDirectoryListCount,
          equals(listsBeforeRemove),
        );
        expect(await Directory(cacheDir).list().toList(), hasLength(count - 1));
      },
    );

    test(
      'loadHistoryThumbnails loads concurrently, emits progressive onUpdated, and respects _cacheEpoch cancellation',
      () async {
        final dir = await Directory.systemTemp.createTemp('nai_thumb_pool_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final sample = img.Image(width: 64, height: 64);
        img.fill(sample, color: img.ColorRgb8(200, 90, 110));
        final pngBytes = Uint8List.fromList(img.encodePng(sample));

        final repo = NovelAiRepository();
        addTearDown(repo.dispose);

        for (var i = 0; i < 10; i++) {
          final file = File(p.join(dir.path, 'hist_$i.png'));
          await file.writeAsBytes(pngBytes);
          repo.addImageForTesting(
            NaiGeneratedImage(
              id: 'hist_$i',
              bytes: Uint8List(0),
              localFilePath: file.path,
              params: const NaiGenerationParams(prompt: ''),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }

        var updateCallbacks = 0;
        await repo.loadHistoryThumbnails(
          saveDir: dir.path,
          onUpdated: () => updateCallbacks++,
        );

        expect(repo.history.every((e) => e.thumbnailBytes != null), isTrue);
        // 10 items -> batch at 4, 8, and trailing remainder 2 => 3 callbacks
        expect(updateCallbacks, equals(3));

        // Cancellation via cancelPendingImageLoads stops in-flight work cleanly.
        final repo2 = NovelAiRepository();
        addTearDown(repo2.dispose);
        for (var i = 0; i < 10; i++) {
          repo2.addImageForTesting(
            NaiGeneratedImage(
              id: 'cancel_$i',
              bytes: Uint8List(0),
              localFilePath: p.join(dir.path, 'hist_$i.png'),
              params: const NaiGenerationParams(prompt: ''),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }
        var cancelledUpdates = 0;
        final loadFuture = repo2.loadHistoryThumbnails(
          saveDir: dir.path,
          onUpdated: () => cancelledUpdates++,
        );
        repo2.cancelPendingImageLoads();
        await loadFuture;
        expect(cancelledUpdates, equals(0));
      },
    );

    test(
      'thumbnail LRU cache bounds entries/bytes, supports limit preload, evicts on pause, and reloads lazily',
      () async {
        final dir = await Directory.systemTemp.createTemp('nai_thumb_lru_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final sample = img.Image(width: 64, height: 64);
        img.fill(sample, color: img.ColorRgb8(80, 140, 210));
        final pngBytes = Uint8List.fromList(img.encodePng(sample));

        final repo = NovelAiRepository();
        addTearDown(repo.dispose);

        const total = 70;
        for (var i = 0; i < total; i++) {
          final file = File(p.join(dir.path, 'lru_$i.png'));
          await file.writeAsBytes(pngBytes);
          repo.addImageForTesting(
            NaiGeneratedImage(
              id: 'lru_$i',
              bytes: Uint8List(0),
              localFilePath: file.path,
              params: const NaiGenerationParams(prompt: ''),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }

        // Initial startup preload respects limit window.
        await repo.loadHistoryThumbnails(
          saveDir: dir.path,
          limit: NovelAiRepository.initialThumbnailPreloadCount,
        );
        expect(
          repo.lruThumbnailCache.length,
          equals(NovelAiRepository.initialThumbnailPreloadCount),
        );

        // Loading all 70 items stays strictly bounded by maxThumbnailCacheSize (64).
        await repo.loadHistoryThumbnails(saveDir: dir.path);
        expect(
          repo.lruThumbnailCache.length,
          lessThanOrEqualTo(NovelAiRepository.maxThumbnailCacheSize),
        );
        expect(
          repo.cachedThumbnailByteCount,
          lessThanOrEqualTo(NovelAiRepository.maxThumbnailCacheBytes),
        );
        final retainedInHistory = repo.history
            .where((e) => e.thumbnailBytes != null)
            .length;
        expect(
          retainedInHistory,
          lessThanOrEqualTo(NovelAiRepository.maxThumbnailCacheSize),
        );

        // Evicting cache (pause / memory pressure) drops all disk-backed thumbnails.
        repo.evictImageCache();
        expect(repo.lruThumbnailCache, isEmpty);
        expect(repo.cachedThumbnailByteCount, equals(0));
        expect(repo.history.every((e) => e.thumbnailBytes == null), isTrue);

        // On-demand lazy reload repopulates a visible thumbnail.
        final target = repo.history.first;
        final reloaded = await repo.loadThumbnailBytes(
          target,
          saveDir: dir.path,
        );
        expect(reloaded, isNotNull);
        expect(reloaded, isNotEmpty);
        expect(repo.getThumbnailBytes(target), isNotNull);
      },
    );

    test(
      'unbacked history entries spill to recoverable temp files under memory cap and preserve bytes on write failure',
      () async {
        final repo = NovelAiRepository();

        // Exact 6 x 11 MiB scenario: 6th image pushes oldest out of both the
        // 5-item LRU cache and the 64 MiB unbacked memory cap.
        const elevenMiB = 11 * 1024 * 1024;
        final payloads = <String, Uint8List>{};
        for (var i = 0; i < 6; i++) {
          final bytes = Uint8List(elevenMiB);
          bytes[0] = i + 1;
          bytes[bytes.length - 1] = (i + 1) * 17;
          final id = 'unbacked_$i';
          payloads[id] = bytes;
          repo.addImageForTesting(
            NaiGeneratedImage(
              id: id,
              bytes: bytes,
              thumbnailBytes: Uint8List.fromList([1, 2, 3, i]),
              params: const NaiGenerationParams(prompt: 'diskless'),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }

        final totalUnbackedBytes = repo.history.fold<int>(
          0,
          (sum, e) => sum + e.bytes.lengthInBytes,
        );
        expect(
          totalUnbackedBytes,
          lessThanOrEqualTo(NovelAiRepository.maxLruCacheBytes),
        );
        expect(repo.history, hasLength(6));
        expect(repo.history.first.bytes.lengthInBytes, equals(elevenMiB));
        expect(repo.history.every((e) => e.thumbnailBytes != null), isTrue);

        // Oldest entry (unbacked_0) was evicted from both RAM and full-image LRU,
        // yet its bytes must remain recoverable from the spilled temp file.
        final oldest = repo.history.last;
        expect(oldest.id, equals('unbacked_0'));
        expect(oldest.bytes, isEmpty);
        expect(repo.lruImageCache.containsKey(oldest.id), isFalse);
        expect(oldest.originalFilePath, isNotNull);
        final spillFile = File(oldest.originalFilePath!);
        expect(spillFile.existsSync(), isTrue);

        final recovered = await repo.loadHistoryImageBytes(oldest);
        expect(recovered, isNotNull);
        expect(recovered!.lengthInBytes, equals(elevenMiB));
        expect(recovered[0], equals(payloads['unbacked_0']![0]));
        expect(
          recovered[recovered.length - 1],
          equals(payloads['unbacked_0']![elevenMiB - 1]),
        );

        // Disposing the repository cleans up spilled temp files.
        repo.dispose();
        expect(spillFile.existsSync(), isFalse);

        // If spilling fails, the original bytes must be retained in memory.
        final failingRepo = NovelAiRepository();
        addTearDown(failingRepo.dispose);
        failingRepo.spillUnbackedWriterForTesting = (_, _) =>
            throw const FileSystemException('disk full');

        for (var i = 0; i < 6; i++) {
          final bytes = Uint8List(elevenMiB);
          bytes[0] = 100 + i;
          failingRepo.addImageForTesting(
            NaiGeneratedImage(
              id: 'fail_$i',
              bytes: bytes,
              thumbnailBytes: Uint8List.fromList([9, 8, 7, i]),
              params: const NaiGenerationParams(prompt: 'diskless_fail'),
              createdAt: DateTime.now(),
              seed: i,
              isOpusFree: true,
            ),
          );
        }

        final retainedOldest = failingRepo.history.last;
        expect(retainedOldest.id, equals('fail_0'));
        expect(retainedOldest.originalFilePath, isNull);
        expect(retainedOldest.bytes.lengthInBytes, equals(elevenMiB));
        final loadedRetained = await failingRepo.loadHistoryImageBytes(
          retainedOldest,
        );
        expect(loadedRetained, isNotNull);
        expect(loadedRetained![0], equals(100));
      },
    );
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/tools/novelai_tools.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_config_service.dart';
import 'helpers/fake_novelai_repository.dart';

FakeConfigService _seedConfig(bool stream) => FakeConfigService(
  initialConfig: AppConfig(
    novelAiKey: 'mock-only',
    enableStreamPreview: stream,
    enableImagePersistence: false,
    enableTagDictionaryAutoUpdate: false,
    autoSaveImages: false,
  ),
);

FakeNovelAiRepository _seedRepository({bool fail = false}) =>
    FakeNovelAiRepository(
      stubGeneration: true,
      onFetchAccountInfo: (_) async => NaiAccountInfo.fromJson({
        'subscription': {'tier': 3, 'active': true},
      }),
    )..failGeneration = fail;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('agent-seed-test-');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  for (final stream in [false, true]) {
    for (final mode in NaiSeedMode.values) {
      for (final timing in NaiSeedTiming.values) {
        test('Agent seed: stream=$stream, ${mode.id}, ${timing.id}', () async {
          final config = _seedConfig(stream);
          final repository = _seedRepository();
          final vm = StudioViewModel(
            configService: config,
            repository: repository,
            sessionLogBaseDir: temp.path,
          );
          addTearDown(vm.dispose);
          await vm.init();
          vm.updateParams(
            vm.params.copyWith(
              prompt: 'landscape',
              seed: 100,
              seedMode: mode,
              seedTiming: timing,
            ),
          );
          final tool = vm.availableTools
              .whereType<NovelAiGenerateTool>()
              .single;
          for (var i = 0; i < 2; i++) {
            final result = await tool.execute('generate-$i', {});
            expect(result.isError, isFalse, reason: result.content);
            expect(
              result.content,
              contains('随机种子: ${repository.generationRequests.last.seed}'),
            );
          }
          final seeds = repository.generationRequests
              .map((p) => p.seed)
              .toList();
          switch (mode) {
            case NaiSeedMode.fixed:
              expect(seeds, [100, 100]);
              expect(vm.params.seed, 100);
            case NaiSeedMode.increase:
              expect(
                seeds,
                timing == NaiSeedTiming.before ? [101, 102] : [100, 101],
              );
              expect(vm.params.seed, 102);
            case NaiSeedMode.random:
              expect(seeds[1], isNot(seeds[0]));
              if (timing == NaiSeedTiming.before) {
                expect(seeds[0], isNot(100));
                expect(vm.params.seed, seeds.last);
              } else {
                expect(seeds[0], 100);
                expect(vm.params.seed, isNot(seeds.last));
              }
          }
          await vm.flushPendingSaves();
          final saved = await config.loadStudioParameters(
            const NaiGenerationParams(prompt: ''),
          );
          expect(saved.generation.seed, vm.params.seed);
          expect(saved.generation.seedMode, mode);
          expect(saved.generation.seedTiming, timing);
        });
      }
    }

    test(
      'failed Agent generation does not advance after seed ($stream)',
      () async {
        final repository = _seedRepository(fail: true);
        final vm = StudioViewModel(
          configService: _seedConfig(stream),
          repository: repository,
          sessionLogBaseDir: temp.path,
        );
        addTearDown(vm.dispose);
        await vm.init();
        vm.updateParams(
          vm.params.copyWith(
            prompt: 'landscape',
            seed: 100,
            seedMode: NaiSeedMode.increase,
            seedTiming: NaiSeedTiming.after,
          ),
        );
        final tool = vm.availableTools.whereType<NovelAiGenerateTool>().single;
        expect((await tool.execute('fail', {})).isError, isTrue);
        expect(vm.params.seed, 100);
        await vm.flushPendingSaves();
      },
    );
  }

  test(
    'rejected paid generation never mutates seed or reaches repository',
    () async {
      final repository = _seedRepository();
      var beforeCalled = false;
      final tool = NovelAiGenerateTool(
        repository: repository,
        configService: _seedConfig(false),
        getCurrentParams: () => const NaiGenerationParams(
          prompt: 'landscape',
          seed: 100,
          width: 2048,
          height: 2048,
        ),
        getAccountInfo: () => NaiAccountInfo.fromJson({}),
        onBeforeGenerate: () => beforeCalled = true,
        onConfirmPaidGeneration:
            ({required params, required estimatedCost}) async => false,
      );
      expect((await tool.execute('cancel', {})).isError, isTrue);
      expect(beforeCalled, isFalse);
      expect(repository.generationRequests, isEmpty);
    },
  );
}

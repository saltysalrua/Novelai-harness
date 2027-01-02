import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/tools/novelai_tools.dart';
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

Future<NaiAccountInfo> _opusAccount(String _) async => NaiAccountInfo.fromJson({
  'subscription': {'tier': 3, 'active': true},
});

FakeNovelAiRepository _seedRepository({bool fail = false}) =>
    FakeNovelAiRepository(
      stubGeneration: true,
      onFetchAccountInfo: _opusAccount,
    )..failGeneration = fail;

class _PendingStreamRepository extends FakeNovelAiRepository {
  _PendingStreamRepository(this._pending)
    : super(stubGeneration: true, onFetchAccountInfo: _opusAccount);

  final Stream<NaiStreamProgress> _pending;
  bool _first = true;

  @override
  Stream<NaiStreamProgress> generateStream({
    required String apiKey,
    required NaiGenerationParams params,
    required ImagePersistenceOptions persistence,
  }) {
    if (_first) {
      _first = false;
      return _pending;
    }
    return super.generateStream(
      apiKey: apiKey,
      params: params,
      persistence: persistence,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('agent-seed-test-');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test(
    'aborting a preview releases the Studio queue after stream cleanup',
    () async {
      final pending = StreamController<NaiStreamProgress>();
      final repository = _PendingStreamRepository(pending.stream);
      final cleanup = Completer<void>();
      final cancelled = Completer<void>();
      pending.onCancel = () {
        cancelled.complete();
        return cleanup.future;
      };
      final vm = StudioViewModel(
        configService: _seedConfig(true),
        repository: repository,
        sessionLogBaseDir: temp.path,
      );
      addTearDown(() async {
        if (!cleanup.isCompleted) cleanup.complete();
        vm.dispose();
        await pending.close();
        repository.dispose();
      });
      await vm.init();
      vm.updateParams(vm.params.copyWith(prompt: 'landscape'));
      final frame = Completer<void>();
      vm.liveProgressController.addListener(() {
        if (vm.liveCurrentStep == 1 && !frame.isCompleted) frame.complete();
      });
      const limit = Duration(seconds: 3);
      final generation = vm.generateImage();
      pending.add(const NaiStreamProgress(currentStep: 1));
      await frame.future.timeout(limit);
      final abort = vm.abortGeneration();
      await cancelled.future.timeout(limit);
      final tool = vm.availableTools.whereType<NovelAiGenerateTool>().single;
      final next = tool.execute('after-abort', {});
      await Future<void>.delayed(Duration.zero);
      expect(repository.generationRequests, isEmpty);
      cleanup.complete();
      await Future.wait([generation, abort]).timeout(limit);
      expect((await next.timeout(limit)).isError, isFalse);
      expect(repository.generationRequests, hasLength(1));
      await vm.flushPendingSaves();
    },
  );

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
              contains('seed ${repository.generationRequests.last.seed}'),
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
          final saved = await config.loadStudioBootPrefs(const AppConfig());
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
        onConfirmPaidGeneration: ({
          required params,
          required estimatedCost,
        }) async => false,
      );
      expect((await tool.execute('cancel', {})).isError, isTrue);
      expect(beforeCalled, isFalse);
      expect(repository.generationRequests, isEmpty);
    },
  );
}

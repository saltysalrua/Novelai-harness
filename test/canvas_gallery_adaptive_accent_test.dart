import 'dart:async';
import 'dart:ui' show Color, Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/image_palette.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/palette_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_gallery_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/layout/layout_controller.dart';

import 'helpers/test_png_fixtures.dart';

NaiGeneratedImage _makeImage(String id) {
  return NaiGeneratedImage(
    id: id,
    bytes: kTestPngBytes,
    params: const NaiGenerationParams(
      prompt: 'adaptive accent test',
      width: 832,
      height: 1216,
    ),
    seed: 42,
    isOpusFree: true,
    createdAt: DateTime(2026, 12, 27),
  );
}

ImagePalette _makePalette(int argb) => ImagePalette(
  seed: argb,
  colors: [PaletteColor(argb: argb, share: 1.0)],
);

class _FakeCanvasGalleryHost implements CanvasGalleryHost {
  _FakeCanvasGalleryHost({AppConfig? config})
    : _config = config ?? const AppConfig(accentMode: AppAccentMode.adaptive);

  AppConfig _config;
  final AppLocalizations _l10n = lookupAppLocalizations(const Locale('en'));

  @override
  AppConfig get config => _config;

  @override
  AppLocalizations get l10n => _l10n;

  @override
  StudioSidebarTab get activeSidebarTab => StudioSidebarTab.values.first;

  @override
  NaiGeneratedImage? get pinnedInpaintSourceImage => null;

  @override
  void hydratePinnedInpaintSourceBytes(String imageId, Uint8List bytes) {}

  @override
  void pruneBoardHistoryNodes(
    Set<String> removedIds, {
    NaiGeneratedImage? mainReplacement,
  }) {}

  @override
  void exitInpaintModeQuietly() {}

  @override
  void replaceConfigInMemory(AppConfig next) {
    _config = next;
  }

  @override
  void debounceSaveConfig() {}

  @override
  Future<void> updateConfig(AppConfig nextConfig) async {
    _config = nextConfig;
  }

  @override
  void setStatusMessage(String? message) {}

  @override
  void recordImageGeneration(NaiGeneratedImage image, {String? source}) {}

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.generation,
    bool notify = true,
  }) {}
}

class _DelayedPaletteService implements PaletteService {
  final List<({String? cacheKey, Completer<ImagePalette?> completer})>
  requests = [];

  List<String?> get requestedKeys =>
      requests.map((r) => r.cacheKey).toList(growable: false);

  @override
  Future<ImagePalette?> extract(Uint8List bytes, {String? cacheKey}) {
    final completer = Completer<ImagePalette?>();
    requests.add((cacheKey: cacheKey, completer: completer));
    return completer.future;
  }
}

class _FakeAccentController implements AppAccentController {
  @override
  final ValueNotifier<AccentThemeState> state = ValueNotifier(
    const AccentThemeState(
      mode: AppAccentMode.adaptive,
      variant: AppAccentVariant.tonalSpot,
    ),
  );

  final List<Color> appliedSeeds = [];

  @override
  void applyAdaptiveSeed(Color seed) {
    appliedSeeds.add(seed);
    final current = state.value;
    if (!current.isAdaptive) return;
    state.value = AccentThemeState(
      mode: current.mode,
      variant: current.variant,
      seed: seed,
      backgroundMode: current.backgroundMode,
      customLightBackground: current.customLightBackground,
      customDarkBackground: current.customDarkBackground,
    );
  }

  @override
  Future<void> initializeSystemAccent() async {}

  @override
  Future<void> refreshSystemAccent() async {}

  @override
  void applySystemSeed(Color seed) {}

  @override
  void syncFromConfig(AppConfig config) {}

  @override
  void resetForTest() {
    appliedSeeds.clear();
  }
}

void main() {
  const colorA = 0xFFE53935;
  const colorB = 0xFF1E88E5;

  late _FakeCanvasGalleryHost host;
  late NovelAiRepository repository;
  late _DelayedPaletteService paletteService;
  late _FakeAccentController accentController;
  late CanvasGalleryController controller;
  late bool controllerDisposed;
  late NaiGeneratedImage imageA;
  late NaiGeneratedImage imageB;

  setUp(() {
    host = _FakeCanvasGalleryHost();
    repository = NovelAiRepository();
    paletteService = _DelayedPaletteService();
    accentController = _FakeAccentController();
    imageA = _makeImage('img-A');
    imageB = _makeImage('img-B');
    repository.addImageForTesting(imageA);
    repository.addImageForTesting(imageB);
    controller = CanvasGalleryController(
      host: host,
      repository: repository,
      initialWatermarkConfig: const WatermarkConfig(),
      paletteService: paletteService,
      accentController: accentController,
    );
    controllerDisposed = false;
  });

  tearDown(() {
    if (!controllerDisposed) {
      controller.dispose();
    }
    accentController.state.dispose();
  });

  testWidgets(
    'A -> B (before B debounce) -> A re-triggers extraction for A and applies A color',
    (tester) async {
      // 1. Select A and wait 350ms debounce so A's extraction is in-flight.
      controller.selectImage(imageA);
      await tester.pump(const Duration(milliseconds: 350));
      expect(paletteService.requestedKeys, ['img-A']);
      final requestA1 = paletteService.requests.first.completer;

      // 2. Select B while A is in-flight (invalidates A1 token, starts B debounce).
      controller.selectImage(imageB);
      await tester.pump(const Duration(milliseconds: 100));

      // 3. Switch back to A before B's debounce fires.
      controller.selectImage(imageA);

      // 4. Stale A1 completes -> must be ignored.
      requestA1.complete(_makePalette(colorA));
      await tester.pump();
      expect(accentController.appliedSeeds, isEmpty);

      // 5. Wait 350ms -> new extraction for A starts (B was cancelled before firing).
      await tester.pump(const Duration(milliseconds: 350));
      expect(paletteService.requestedKeys, ['img-A', 'img-A']);

      // 6. New extraction for A completes -> applies A's color.
      paletteService.requests.last.completer.complete(_makePalette(colorA));
      await tester.pump();
      expect(accentController.appliedSeeds, [const Color(colorA)]);
      expect(accentController.state.value.seed, const Color(colorA));
    },
  );

  testWidgets(
    'A -> B -> A with both in-flight applies A color and ignores late B response',
    (tester) async {
      // Start A1 in-flight.
      controller.selectImage(imageA);
      await tester.pump(const Duration(milliseconds: 350));
      final requestA1 = paletteService.requests[0].completer;

      // Switch to B and start B in-flight.
      controller.selectImage(imageB);
      await tester.pump(const Duration(milliseconds: 350));
      final requestB = paletteService.requests[1].completer;

      // Switch back to A and start A2 in-flight.
      controller.selectImage(imageA);
      await tester.pump(const Duration(milliseconds: 350));
      final requestA2 = paletteService.requests[2].completer;
      expect(paletteService.requestedKeys, ['img-A', 'img-B', 'img-A']);

      // Complete A2 -> applies A's color.
      requestA2.complete(_makePalette(colorA));
      await tester.pump();
      expect(accentController.state.value.seed, const Color(colorA));

      // Late B and stale A1 resolve -> neither overwrites A's color.
      requestB.complete(_makePalette(colorB));
      requestA1.complete(_makePalette(colorA));
      await tester.pump();
      expect(accentController.appliedSeeds, [const Color(colorA)]);
      expect(accentController.state.value.seed, const Color(colorA));
    },
  );

  testWidgets(
    'returning to already-applied A deduplicates extraction and invalidates in-flight B',
    (tester) async {
      // Apply A completely.
      controller.selectImage(imageA);
      await tester.pump(const Duration(milliseconds: 350));
      paletteService.requests[0].completer.complete(_makePalette(colorA));
      await tester.pump();
      expect(accentController.state.value.seed, const Color(colorA));

      // Select B and let B's extraction start in-flight.
      controller.selectImage(imageB);
      await tester.pump(const Duration(milliseconds: 350));
      final requestB = paletteService.requests[1].completer;

      // Return to A -> already applied, so no new extraction is scheduled.
      controller.selectImage(imageA);
      await tester.pump(const Duration(milliseconds: 350));
      expect(paletteService.requestedKeys, ['img-A', 'img-B']);

      // Late B resolves -> ignored; A's color remains active.
      requestB.complete(_makePalette(colorB));
      await tester.pump();
      expect(accentController.appliedSeeds, [const Color(colorA)]);
      expect(accentController.state.value.seed, const Color(colorA));
    },
  );

  testWidgets('allows retry after extraction throws or returns null', (
    tester,
  ) async {
    // First attempt throws.
    controller.selectImage(imageA);
    await tester.pump(const Duration(milliseconds: 350));
    paletteService.requests[0].completer.completeError(
      StateError('decode failed'),
    );
    await tester.pump();
    expect(accentController.appliedSeeds, isEmpty);

    // Second attempt returns null.
    controller.selectImage(imageA);
    await tester.pump(const Duration(milliseconds: 350));
    expect(paletteService.requestedKeys, ['img-A', 'img-A']);
    paletteService.requests[1].completer.complete(null);
    await tester.pump();
    expect(accentController.appliedSeeds, isEmpty);

    // Third attempt succeeds and applies A's color.
    controller.selectImage(imageA);
    await tester.pump(const Duration(milliseconds: 350));
    expect(paletteService.requestedKeys, ['img-A', 'img-A', 'img-A']);
    paletteService.requests[2].completer.complete(_makePalette(colorA));
    await tester.pump();
    expect(accentController.appliedSeeds, [const Color(colorA)]);
    expect(accentController.state.value.seed, const Color(colorA));
  });

  testWidgets('preserves 350ms debounce and dispose protection', (
    tester,
  ) async {
    // Debounce: switching within 350ms cancels A and only extracts B.
    controller.selectImage(imageA);
    await tester.pump(const Duration(milliseconds: 200));
    expect(paletteService.requests, isEmpty);

    controller.selectImage(imageB);
    await tester.pump(const Duration(milliseconds: 200));
    expect(paletteService.requests, isEmpty);

    await tester.pump(const Duration(milliseconds: 150));
    expect(paletteService.requestedKeys, ['img-B']);

    // Dispose while B is in-flight -> late completion must not apply seed.
    controller.dispose();
    controllerDisposed = true;
    paletteService.requests.single.completer.complete(_makePalette(colorB));
    await tester.pump();
    expect(accentController.appliedSeeds, isEmpty);
  });
}

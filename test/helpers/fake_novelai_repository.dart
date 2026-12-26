import 'dart:async';
import 'dart:typed_data';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';

/// Shared configurable [NovelAiRepository] fake for unit and widget tests.
class FakeNovelAiRepository extends NovelAiRepository {
  FakeNovelAiRepository({
    super.service,
    super.rtxUpscaleService,
    this.onFetchAccountInfo,
    this.onGenerate,
    this.onLoadHistoryImageBytes,
    this.stubGeneration = false,
  });

  final Future<NaiAccountInfo> Function(String apiKey)? onFetchAccountInfo;
  final NaiGeneratedImage Function(NaiGenerationParams params)? onGenerate;
  final Future<Uint8List?> Function(NaiGeneratedImage image)?
  onLoadHistoryImageBytes;
  final bool stubGeneration;

  final List<NaiGenerationParams> generationRequests = <NaiGenerationParams>[];
  bool failGeneration = false;
  int historyImageLoadCalls = 0;

  @override
  Future<NaiAccountInfo> fetchAccountInfo({required String apiKey}) async {
    if (onFetchAccountInfo != null) {
      return onFetchAccountInfo!(apiKey);
    }
    return super.fetchAccountInfo(apiKey: apiKey);
  }

  NaiGeneratedImage _defaultGenerate(NaiGenerationParams params) {
    generationRequests.add(params);
    if (failGeneration) {
      throw StateError('mock generation failure');
    }
    if (onGenerate != null) {
      return onGenerate!(params);
    }
    return NaiGeneratedImage(
      id: 'mock-${generationRequests.length}',
      bytes: Uint8List(0),
      params: params,
      createdAt: DateTime(2026),
      seed: params.seed,
      isOpusFree: true,
    );
  }

  @override
  Future<List<NaiGeneratedImage>> generate({
    required String apiKey,
    required NaiGenerationParams params,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    bool autoSave = true,
    String imageSaveTemplate = '',
  }) async {
    if (stubGeneration || onGenerate != null || failGeneration) {
      return [_defaultGenerate(params)];
    }
    return super.generate(
      apiKey: apiKey,
      params: params,
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
      autoSave: autoSave,
      imageSaveTemplate: imageSaveTemplate,
    );
  }

  @override
  Stream<NaiStreamProgress> generateStream({
    required String apiKey,
    required NaiGenerationParams params,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    bool autoSave = true,
    String imageSaveTemplate = '',
  }) async* {
    if (stubGeneration || onGenerate != null || failGeneration) {
      final image = _defaultGenerate(params);
      yield NaiStreamProgress.finalResult(
        finalImage: image.bytes,
        generatedImage: image,
        totalSteps: params.steps,
      );
      return;
    }
    yield* super.generateStream(
      apiKey: apiKey,
      params: params,
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
      autoSave: autoSave,
      imageSaveTemplate: imageSaveTemplate,
    );
  }

  @override
  Future<Uint8List?> loadHistoryImageBytes(NaiGeneratedImage image) {
    historyImageLoadCalls++;
    if (onLoadHistoryImageBytes != null) {
      return onLoadHistoryImageBytes!(image);
    }
    return super.loadHistoryImageBytes(image);
  }
}

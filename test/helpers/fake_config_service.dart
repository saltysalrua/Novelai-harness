import 'dart:async';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';

/// Shared configurable [ConfigService] fake for unit and widget tests.
class FakeConfigService extends ConfigService {
  FakeConfigService({
    AppConfig? initialConfig,
    this.transformLoadedConfig,
    this.onSaveConfig,
    this.persistSavedConfigToSuper = true,
    super.imageStorageDirectoryService,
  }) : _config = initialConfig,
       super.forTesting();

  AppConfig? _config;
  final AppConfig Function(AppConfig loaded)? transformLoadedConfig;
  final Future<void> Function(AppConfig config)? onSaveConfig;
  final bool persistSavedConfigToSuper;

  final List<NaiGenerationParams> savedStudioGenerations =
      <NaiGenerationParams>[];
  Completer<void>? saveStudioParametersBlocker;

  @override
  Future<AppConfig> loadConfig() async {
    final base = _config ?? await super.loadConfig();
    return transformLoadedConfig != null ? transformLoadedConfig!(base) : base;
  }

  @override
  Future<void> saveConfig(AppConfig config) async {
    if (onSaveConfig != null) {
      await onSaveConfig!(config);
      return;
    }
    if (_config != null) {
      _config = config;
    }
    if (persistSavedConfigToSuper) {
      await super.saveConfig(config);
    }
  }

  @override
  Future<void> saveStudioParameters(
    NaiGenerationParams generation,
    InpaintParams inpaint,
  ) async {
    savedStudioGenerations.add(generation);
    await saveStudioParametersBlocker?.future;
    await super.saveStudioParameters(generation, inpaint);
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/comfyui_service.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';

/// ComfyUI 模式领域控制器的宿主最小接口。
abstract interface class ComfyUiHost {
  AppConfig get config;
  NaiGenerationParams get params;
  AppLocalizations get l10n;
  bool get isViewingLatest;
  LiveProgressController get liveProgressController;

  void setGenerating(bool value);
  void setStatusMessage(String? message);
  void clearErrorMessage();
  void applySeedMutationBefore();
  void applySeedMutationAfter(int generatedSeed);
  void replaceParamsQuietly(NaiGenerationParams next);
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  });
  Future<void> updateConfig(AppConfig newConfig);
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.comfyUi,
    bool notify = true,
  });
}

/// ComfyUI 模式独立领域控制器：
/// 管理 Bridge 服务连接、节点注册快照、采样器/调度器实时清单与队列出图轮询。
class ComfyUiController extends ChangeNotifier with SafeChangeNotifierMixin {
  ComfyUiController({required this._host, required this._repository});

  static const Duration _pollInterval = Duration(seconds: 2);
  static const Duration _waitTimeout = Duration(minutes: 15);

  final ComfyUiHost _host;
  final NovelAiRepository _repository;
  final AsyncRequestGuard _statusGuard = AsyncRequestGuard();
  final AsyncRequestGuard _optionsGuard = AsyncRequestGuard();

  ComfyUiService? _service;
  ComfyUiBridgeState? _bridgeState;
  ComfyUiConnectionStatus _status = ComfyUiConnectionStatus.disconnected;
  String? _lastError;
  ComfyUiOptionCatalog? _options;
  bool _abortRequested = false;

  ComfyUiConnectionStatus get connectionStatus => _status;
  ComfyUiBridgeState? get bridgeState => _bridgeState;
  String? get lastError => _lastError;
  ComfyUiOptionCatalog? get optionCatalog => _options;
  String get sampler => _host.config.comfyUiSampler;
  String get scheduler => _host.config.comfyUiScheduler;

  Future<void> setSampler(String value) =>
      _host.updateConfig(_host.config.copyWith(comfyUiSampler: value));

  Future<void> setScheduler(String value) =>
      _host.updateConfig(_host.config.copyWith(comfyUiScheduler: value));

  /// 配置变化且关闭 ComfyUI 模式时重置连接快照。
  void resetDisconnectedState() {
    _statusGuard.invalidate();
    _optionsGuard.invalidate();
    _status = ComfyUiConnectionStatus.disconnected;
    _bridgeState = null;
    notifyListeners();
  }

  /// ComfyUI 相关配置字段（如采样器/调度器/地址）变更时通知局部面板刷新。
  void notifyConfigChanged() => notifyListeners();

  ({String promptNodeId, String? resolutionNodeId, String? paramsNodeId})
  _resolveNodeTargets(ComfyUiBridgeState state) {
    String? pick(String configured, List<String> registered) {
      final trimmed = configured.trim();
      if (trimmed.isNotEmpty) return trimmed;
      return registered.isEmpty ? null : registered.first;
    }

    final cfg = _host.config;
    final promptNodeId = pick(cfg.comfyUiPromptNodeId, state.promptNodeIds);
    return (
      promptNodeId: promptNodeId ?? '',
      resolutionNodeId: pick(
        cfg.comfyUiResolutionNodeId,
        state.resolutionNodeIds,
      ),
      paramsNodeId: pick(cfg.comfyUiParamsNodeId, state.paramsNodeIds),
    );
  }

  ComfyUiService _ensureService() {
    final url = _host.config.comfyUiBaseUrl.trim();
    final effective = url.isEmpty ? 'http://127.0.0.1:8188' : url;
    final existing = _service;
    if (existing != null && existing.baseUrl == effective) return existing;
    existing?.close();
    return _service = ComfyUiService(baseUrl: effective);
  }

  /// 刷新 ComfyUI Bridge 连接状态与节点注册快照
  Future<void> refreshStatus() async {
    if (!_host.config.comfyUiEnabled) {
      resetDisconnectedState();
      return;
    }
    final token = _statusGuard.next();
    _optionsGuard.invalidate();
    _status = ComfyUiConnectionStatus.connecting;
    notifyListeners();
    try {
      final fetchedState = await _ensureService().fetchBridgeState();
      if (!isAlive ||
          !_statusGuard.isCurrent(token) ||
          !_host.config.comfyUiEnabled) {
        return;
      }
      _bridgeState = fetchedState;
      _status = ComfyUiConnectionStatus.connected;
      _lastError = null;
      await refreshOptions();
      if (!isAlive || !_statusGuard.isCurrent(token)) return;
    } on ComfyUiBridgeException catch (e) {
      if (!isAlive || !_statusGuard.isCurrent(token)) return;
      _bridgeState = null;
      _status = ComfyUiConnectionStatus.disconnected;
      _lastError = e.message;
    } finally {
      if (_statusGuard.isCurrent(token)) {
        notifyListeners();
      }
    }
  }

  /// 重新拉取 ComfyUI 可用采样器/调度器清单 (失败静默保持旧值)
  Future<void> refreshOptions() async {
    if (!_host.config.comfyUiEnabled) {
      _optionsGuard.invalidate();
      return;
    }
    final token = _optionsGuard.next();
    try {
      final fetched = await _ensureService().fetchOptionCatalog();
      if (!isAlive ||
          !_optionsGuard.isCurrent(token) ||
          !_host.config.comfyUiEnabled) {
        return;
      }
      _options = fetched;
    } on ComfyUiBridgeException {
      // 旧版插件无 /object_info 或节点未注册时保持 null，不阻断主流程
    }
  }

  /// 测试钩子：直接注入模拟的采样器/调度器清单 (绕过网络)
  void setOptionCatalogForTesting(ComfyUiOptionCatalog? catalog) {
    _options = catalog;
    notifyListeners();
  }

  /// 切换 ComfyUI 模式开关 (经 updateConfig 统一持久化并触发状态探测)
  Future<void> setMode(bool enabled) async {
    if (_host.config.comfyUiEnabled == enabled) return;
    await _host.updateConfig(_host.config.copyWith(comfyUiEnabled: enabled));
  }

  /// 标记中止当前 ComfyUI 出图等待
  void requestAbort() {
    _abortRequested = true;
  }

  /// ComfyUI 模式生图主流程
  Future<void> generateImage() async {
    if (_host.params.prompt.trim().isEmpty) {
      _host.reportError(_host.l10n.vmGenEmptyPrompt);
      return;
    }

    final wasViewingLatest = _host.isViewingLatest;
    _abortRequested = false;
    _host.setGenerating(true);
    _host.clearErrorMessage();
    _host.setStatusMessage(_host.l10n.vmComfyPushing);
    notifyListeners();

    try {
      final service = _ensureService();

      final ComfyUiBridgeState state;
      try {
        state = await service.fetchBridgeState();
      } on ComfyUiBridgeException catch (e) {
        if (!isAlive) return;
        _host.reportError(
          _host.l10n.vmComfyBridgeUnreachable(e.message),
          notify: false,
        );
        return;
      }
      if (!isAlive) return;
      _bridgeState = state;
      _status = ComfyUiConnectionStatus.connected;
      _lastError = null;

      final targets = _resolveNodeTargets(state);
      if (targets.promptNodeId.isEmpty) {
        _status = ComfyUiConnectionStatus.connected;
        _host.reportError(_host.l10n.vmComfyNoPromptPanel, notify: false);
        return;
      }

      if (_host.params.seedTiming == NaiSeedTiming.before) {
        _host.applySeedMutationBefore();
      }
      var seed = _host.params.seed;
      if (seed < 0) {
        seed = generateRandomSeed();
        _host.replaceParamsQuietly(_host.params.copyWith(seed: seed));
      }

      final requestParams = _host.params;
      await service.setPrompt(targets.promptNodeId, requestParams.finalPrompt);
      if (!isAlive) return;
      final resolutionNodeId = targets.resolutionNodeId;
      if (resolutionNodeId != null) {
        await service.setResolution(
          resolutionNodeId,
          requestParams.width,
          requestParams.height,
        );
        if (!isAlive) return;
      }
      final paramsNodeId = targets.paramsNodeId;
      if (paramsNodeId != null) {
        final cfg = _host.config;
        final samplerName = cfg.comfyUiSampler.trim();
        final schedulerName = cfg.comfyUiScheduler.trim();
        await service.setParams(
          paramsNodeId,
          ComfyUiParamsPatch(
            negative: requestParams.negativePrompt.trim(),
            steps: requestParams.steps,
            cfg: requestParams.scale,
            seed: seed,
            samplerName: samplerName.isEmpty ? null : samplerName,
            scheduler: schedulerName.isEmpty ? null : schedulerName,
          ),
        );
        if (!isAlive) return;
      }

      final baseline = await service.latestImages(limit: 1);
      if (!isAlive) return;
      final baselineTime = baseline.isEmpty ? 0.0 : baseline.first.time;
      await service.queue();
      if (!isAlive) return;
      _host.setStatusMessage(_host.l10n.vmComfyQueued);
      notifyListeners();

      final deadline = DateTime.now().add(_waitTimeout);
      ComfyUiBridgeImage? fresh;
      while (DateTime.now().isBefore(deadline)) {
        if (!isAlive || _abortRequested) {
          _host.setStatusMessage(_host.l10n.vmGenAborted);
          return;
        }
        await Future<void>.delayed(_pollInterval);
        if (!isAlive || _abortRequested) {
          _host.setStatusMessage(_host.l10n.vmGenAborted);
          return;
        }
        final images = await service.latestImages(limit: 3);
        if (!isAlive) return;
        for (final image in images) {
          if (image.time > baselineTime) {
            fresh = image;
            break;
          }
        }
        if (fresh != null) break;
      }
      if (fresh == null) {
        _host.reportError(_host.l10n.vmComfyWaitTimeout, notify: false);
        return;
      }

      final bytes = await service.rawImageBytes();
      if (!isAlive) return;
      final cfg = _host.config;
      final image = await _repository.recordComfyUiImage(
        id: 'comfy_${DateTime.now().millisecondsSinceEpoch}',
        bytes: bytes,
        params: requestParams,
        seed: seed,
        saveDir: cfg.saveDirectory,
        imageSaveTemplate: cfg.imageSaveTemplate,
        autoSave: cfg.autoSaveImages,
        enablePersistence: cfg.enableImagePersistence,
        maxImages: cfg.maxPersistentImages,
        stripMetadata: cfg.stripMetadata,
        enableWatermark: cfg.enableWatermark,
        keepOriginalImage: cfg.keepOriginalImage,
        watermarkConfig: cfg.watermarkConfig,
        watermarkBytes: cfg.watermarkConfig.imageBytes,
      );
      if (!isAlive) return;
      _host.applyGeneratedImage(
        image,
        wasViewingLatest: wasViewingLatest || _host.isViewingLatest,
      );
      if (_host.params.seedTiming == NaiSeedTiming.after) {
        _host.applySeedMutationAfter(seed);
      }
    } on ComfyUiBridgeException catch (e) {
      if (isAlive) {
        _host.reportError(_host.l10n.vmComfyFailed(e.message), notify: false);
        _host.setStatusMessage(null);
      }
    } catch (e) {
      if (isAlive) {
        _host.reportError(_host.l10n.vmComfyFailed('$e'), notify: false);
        _host.setStatusMessage(null);
      }
    } finally {
      _abortRequested = false;
      _host.setGenerating(false);
      if (isAlive) {
        _host.liveProgressController.clear();
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    markDisposed();
    _statusGuard.invalidate();
    _optionsGuard.invalidate();
    _service?.close();
    _service = null;
    super.dispose();
  }
}

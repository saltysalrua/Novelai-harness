import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/img2img_image_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/prompt_token_counter_service.dart';
import 'package:novelai_harness/data/services/vibe_transfer_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/tag_search_controller.dart';
import 'package:path/path.dart' as p;

part 'workbench_controller_metadata.dart';
part 'workbench_controller_characters.dart';
part 'workbench_controller_references.dart';
part 'workbench_controller_img2img.dart';
part 'workbench_controller_resolutions.dart';

/// 工作台生图参数 / 多角色 / 参考引导控制器的宿主最小接口。
abstract interface class WorkbenchHost {
  AppConfig get config;
  InpaintParams get inpaintParams;
  AppLocalizations get l10n;
  Future<void> updateConfig(AppConfig newConfig);
  void updateConfigDebounced(AppConfig newConfig);

  Uint8List? getImageBytes(NaiGeneratedImage image);
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image);
  void switchToReferenceTab();
  Future<void> refreshAccountInfo({bool showError = false});
  void setStatusMessage(String? message);
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.generation,
    bool notify = true,
  });
  void requestGlobalNotify();
}

/// 工作台参数、多角色提示词与参考引导 (精准参考 / Vibe Transfer / 图生图)
/// 独立领域控制器。
///
/// 通知分级策略：
/// - 提示词输入、滑块参数、角色文本、参考强度/保真度等高频修改仅经 [notifyListeners]
///   通知参数/提示词/参考/生成坞面板，彻底避免把中间画布与右侧对话流全部唤醒重建；
/// - 仅在壳层可见属性（角色定位编辑态开关、画布目标宽高比、侧栏参考激活圆点）
///   发生变化时，经 [_broadcastShell] 同步触发宿主外壳刷新。
class WorkbenchController extends ChangeNotifier
    with
        SafeChangeNotifierMixin,
        _WorkbenchControllerCore,
        _WorkbenchMetadataMixin,
        _WorkbenchCharactersMixin,
        _WorkbenchReferencesMixin,
        _WorkbenchImg2ImgMixin,
        _WorkbenchResolutionsMixin {
  WorkbenchController({
    required WorkbenchHost host,
    required ConfigService configService,
    required NovelAiRepository repository,
    CanvasModeController? canvasMode,
    TagSearchController? tagSearchController,
    PromptTokenCounterService? promptTokenCounterService,
  }) {
    _host = host;
    _configService = configService;
    _repository = repository;
    _canvasMode = canvasMode ?? CanvasModeController();
    _ownsCanvasMode = canvasMode == null;
    _tagSearchController = tagSearchController ?? TagSearchController();
    _promptTokenCounterService =
        promptTokenCounterService ?? PromptTokenCounterService.instance;
    _wasEditingCharacters = _canvasMode.isEditingCharacters;
    _canvasMode.addListener(_onCanvasModeChanged);
  }

  @override
  void dispose() {
    markDisposed();
    _paramSaveDebounce.dispose();
    _canvasMode.removeListener(_onCanvasModeChanged);
    if (_ownsCanvasMode) {
      _canvasMode.dispose();
    }
    _promptTextNotifier.dispose();
    super.dispose();
  }
}

mixin _WorkbenchControllerCore on ChangeNotifier, SafeChangeNotifierMixin {
  late final WorkbenchHost _host;
  late final ConfigService _configService;
  late final NovelAiRepository _repository;
  late final CanvasModeController _canvasMode;
  late final bool _ownsCanvasMode;
  late final TagSearchController _tagSearchController;
  late final PromptTokenCounterService _promptTokenCounterService;

  NaiGenerationParams _params = const NaiGenerationParams(prompt: '');
  final ValueNotifier<int> _promptTextNotifier = ValueNotifier<int>(0);
  late final DebouncedAction _paramSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
    onFire: () => unawaited(_saveParameterSnapshot()),
  );
  Future<void> _lastParameterSave = Future<void>.value();
  bool _paramsDirty = false;

  // 多角色编辑态（互斥状态收敛于底层 CanvasModeController）
  bool _wasEditingCharacters = false;
  String? _selectedCharacterId;

  // 参考引导态
  final AsyncRequestGuard _preciseRefGuard = AsyncRequestGuard();
  final AsyncRequestGuard _vibeRefGuard = AsyncRequestGuard();
  int _referenceSubTab = 0;
  final Set<String> _encodingVibeIds = <String>{};

  NaiGenerationParams get params => _params;
  Listenable get promptTextNotifier => _promptTextNotifier;
  bool get isEditingCharacterPositions => _canvasMode.isEditingCharacters;
  String? get selectedCharacterId => _selectedCharacterId;
  int get referenceSubTab => _referenceSubTab;
  TagSearchController get tagSearch => _tagSearchController;

  ValueListenable<int> get promptTokenCounterReadyRevision =>
      _promptTokenCounterService.readyRevision;

  bool isPromptTokenCounterReady(NaiModel model) =>
      _promptTokenCounterService.isReady(model);

  PromptTokenUsage countPositivePromptTokens(NaiGenerationParams params) =>
      _promptTokenCounterService.countPositive(params);

  PromptTokenUsage countNegativePromptTokens(NaiGenerationParams params) =>
      _promptTokenCounterService.countNegative(params);

  Future<List<ParsedVibeData>> parseImportedVibeFile({
    required String fileName,
    required Uint8List bytes,
    required NaiModel activeModel,
  }) => VibeTransferService.parseImportedFile(
    fileName: fileName,
    bytes: bytes,
    activeModel: activeModel,
  );

  void _onCanvasModeChanged() {
    final nowEditing = _canvasMode.isEditingCharacters;
    final exitedExternally = _wasEditingCharacters && !nowEditing;
    _wasEditingCharacters = nowEditing;
    if (exitedExternally) {
      notifyListeners();
    }
  }

  void _broadcastShell() {
    if (!isAlive) return;
    notifyListeners();
    _host.requestGlobalNotify();
  }

  bool _hasActiveReferenceGuideOf(NaiGenerationParams p) =>
      p.effectivePreciseReferences().isNotEmpty ||
      p.effectiveVibeReferences().isNotEmpty ||
      p.hasEffectiveImg2Img;

  void _notifyPromptTextChanged() {
    if (!isAlive) return;
    _promptTextNotifier.value++;
  }

  void _notifyForParamTransition(
    NaiGenerationParams prev,
    NaiGenerationParams next, {
    required bool editingChanged,
  }) {
    final promptTextChanged =
        prev.prompt != next.prompt ||
        prev.negativePrompt != next.negativePrompt;
    final structuralChanged = editingChanged || prev.hasStructuralDiff(next);
    if (promptTextChanged) {
      _notifyPromptTextChanged();
      if (!structuralChanged) {
        return;
      }
    }
    final shellImpact =
        editingChanged ||
        isEditingCharacterPositions ||
        prev.width != next.width ||
        prev.height != next.height ||
        _hasActiveReferenceGuideOf(prev) != _hasActiveReferenceGuideOf(next);
    if (shellImpact) {
      _broadcastShell();
    } else {
      notifyListeners();
    }
  }

  /// 外部配置更新（如云同步拉取收藏/近期分辨率或 Opus 保护开关）后通知参数面板刷新。
  void notifyConfigChanged() {
    if (!isAlive) return;
    notifyListeners();
  }

  /// 启动恢复持久化工作台参数（不触发二次写盘）。
  void restoreParams(NaiGenerationParams restored) {
    _params = restored;
    _notifyPromptTextChanged();
    notifyListeners();
  }

  /// 内部静默替换参数（如种子落地且已由调用方统一调度保存与通知）。
  void replaceParamsQuietly(
    NaiGenerationParams next, {
    bool scheduleSave = true,
  }) {
    final prev = _params;
    _params = next;
    if (scheduleSave) {
      scheduleParameterSave();
    }
    _notifyForParamTransition(prev, next, editingChanged: false);
  }

  // ------------------------- 共享参数入口与持久化 -------------------------

  /// 更新侧边栏参数 (统一入口：UI 与 Agent 工具共用，含防抖持久化)
  void updateParams(NaiGenerationParams newParams) {
    final prev = _params;
    var editingChanged = false;
    if (newParams.characterAiPosition && isEditingCharacterPositions) {
      _wasEditingCharacters = false;
      _canvasMode.exit(CanvasInteractionMode.characterPosition);
      editingChanged = true;
    }
    _params = newParams;
    _notifyForParamTransition(prev, newParams, editingChanged: editingChanged);
    scheduleParameterSave();
  }

  /// UI、Agent、种子自动变更与修复偏好共用的防抖保存入口。
  void scheduleParameterSave() {
    if (!isAlive) return;
    _paramsDirty = true;
    _paramSaveDebounce.schedule();
  }

  Future<void> _saveParameterSnapshot() {
    _paramSaveDebounce.cancel();
    _paramsDirty = false;
    final generation = _params;
    final inpaint = _host.inpaintParams;
    final save = _lastParameterSave.then(
      (_) => _configService.saveStudioParameters(generation, inpaint),
    );
    _lastParameterSave = save.catchError((Object error, StackTrace stack) {
      _paramsDirty = true;
      DiagnosticLogger.logError(
        scope: 'WorkbenchController',
        operation: 'saveStudioParameters',
        error: error,
        stackTrace: stack,
      );
    });
    return save;
  }

  /// 取消防抖并等待前序写入完成，关闭窗口及测试重启前使用；无改动时零序列化、零写盘。
  Future<void> flushPendingParameterSave() {
    if (_paramsDirty || _paramSaveDebounce.isActive) {
      return _saveParameterSnapshot();
    }
    return _lastParameterSave;
  }

  void updatePrompt(String prompt) =>
      updateParams(_params.copyWith(prompt: prompt));

  void updateNegativePrompt(String negativePrompt) =>
      updateParams(_params.copyWith(negativePrompt: negativePrompt));

  // 参数面板按区域独立刷新，提交时只修改目标字段，避免旧表单覆盖最新分辨率或提示词。
  void setSteps(int steps) => updateParams(_params.copyWith(steps: steps));

  void setScale(double scale) => updateParams(_params.copyWith(scale: scale));

  void setCfgRescale(double value) =>
      updateParams(_params.copyWith(cfgRescale: value));

  void setNoiseSchedule(NoiseSchedule schedule) =>
      updateParams(_params.copyWith(noiseSchedule: schedule));

  void setSampler(NaiSampler sampler) =>
      updateParams(_params.copyWith(sampler: sampler));

  void setSeed(int seed) => updateParams(_params.copyWith(seed: seed));

  void setSeedMode(NaiSeedMode mode) =>
      updateParams(_params.copyWith(seedMode: mode));

  void setSeedTiming(NaiSeedTiming timing) =>
      updateParams(_params.copyWith(seedTiming: timing));

  void setEffort(NaiEffort effort) {
    if (!_params.supportsEffort || _params.effort == effort) return;
    updateParams(_params.copyWith(effort: effort));
  }

  /// 切换模型并跟随官方出厂默认值。
  void selectModel(NaiModel model) {
    final old = _params;
    final scaleUntouched = (old.scale - old.model.defaultScale).abs() < 0.001;
    final stepsUntouched =
        old.steps == old.model.defaultSteps || old.steps == 28;
    final nativeInvalid =
        model.isV4OrAbove && old.noiseSchedule == NoiseSchedule.native;

    updateParams(
      _params.copyWith(
        model: model,
        scale: scaleUntouched && model.defaultScale != old.model.defaultScale
            ? model.defaultScale
            : null,
        steps: stepsUntouched && model.defaultSteps != old.model.defaultSteps
            ? model.defaultSteps
            : null,
        noiseSchedule: nativeInvalid ? NoiseSchedule.karras : null,
        qualityPreset: _params.qualityPreset == 'Light' && !model.isV5
            ? 'Standard'
            : null,
      ),
    );
  }

  /// 预载当前 (或指定) 模型的提示词分词器；完成后通知提示词面板局部重建。
  Future<void> precachePromptTokenizers([NaiModel? model]) async {
    final target = model ?? _params.model;
    final service = _promptTokenCounterService;
    if (service.isReady(target) || service.isLoading(target)) return;
    try {
      await service.precache(target);
    } catch (_) {
      return;
    }
    if (isAlive && _params.model.tokenizerKind == target.tokenizerKind) {
      notifyListeners();
    }
  }
}

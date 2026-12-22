import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/img2img_image_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/prompt_token_counter_service.dart';
import 'package:novelai_harness/data/services/vibe_transfer_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/tag_search_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/safe_change_notifier_mixin.dart';

/// 工作台生图参数 / 多角色 / 参考引导控制器的宿主最小接口。
abstract interface class WorkbenchControllerHost {
  AppConfig get config;
  InpaintParams get inpaintParams;
  AppLocalizations get l10n;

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
class WorkbenchController extends ChangeNotifier with SafeChangeNotifierMixin {
  WorkbenchController({
    required this._host,
    required this._configService,
    required this._repository,
    CanvasModeController? canvasMode,
  }) : _canvasMode = canvasMode ?? CanvasModeController(),
       _ownsCanvasMode = canvasMode == null {
    _wasEditingCharacters = _canvasMode.isEditingCharacters;
    _canvasMode.addListener(_onCanvasModeChanged);
  }

  final WorkbenchControllerHost _host;
  final ConfigService _configService;
  final NovelAiRepository _repository;
  final CanvasModeController _canvasMode;
  final bool _ownsCanvasMode;

  NaiGenerationParams _params = const NaiGenerationParams(prompt: '');
  final ValueNotifier<int> _promptTextNotifier = ValueNotifier<int>(0);
  Timer? _paramSaveDebounceTimer;
  Future<void> _lastParameterSave = Future<void>.value();
  bool _paramsDirty = false;

  // 多角色编辑态（互斥状态收敛于底层 CanvasModeController）
  bool _wasEditingCharacters = false;
  String? _selectedCharacterId;

  // 参考引导态
  int _preciseRefSeq = 0;
  int _vibeRefSeq = 0;
  int _referenceSubTab = 0;
  final Set<String> _encodingVibeIds = <String>{};

  NaiGenerationParams get params => _params;
  Listenable get promptTextNotifier => _promptTextNotifier;
  bool get isEditingCharacterPositions => _canvasMode.isEditingCharacters;
  String? get selectedCharacterId => _selectedCharacterId;
  int get referenceSubTab => _referenceSubTab;
  TagSearchController get tagSearch => TagSearchController.shared;

  ValueListenable<int> get promptTokenCounterReadyRevision =>
      PromptTokenCounterService.instance.readyRevision;

  bool isPromptTokenCounterReady(NaiModel model) =>
      PromptTokenCounterService.instance.isReady(model);

  PromptTokenUsage countPositivePromptTokens(NaiGenerationParams params) =>
      PromptTokenCounterService.instance.countPositive(params);

  PromptTokenUsage countNegativePromptTokens(NaiGenerationParams params) =>
      PromptTokenCounterService.instance.countNegative(params);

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

  bool _hasStructuralParamDiff(
    NaiGenerationParams prev,
    NaiGenerationParams next,
  ) =>
      prev.model != next.model ||
      prev.effort != next.effort ||
      prev.width != next.width ||
      prev.height != next.height ||
      prev.steps != next.steps ||
      prev.scale != next.scale ||
      prev.cfgRescale != next.cfgRescale ||
      prev.sampler != next.sampler ||
      prev.noiseSchedule != next.noiseSchedule ||
      prev.seed != next.seed ||
      prev.seedMode != next.seedMode ||
      prev.seedTiming != next.seedTiming ||
      prev.nSamples != next.nSamples ||
      prev.qualityToggle != next.qualityToggle ||
      prev.qualityPreset != next.qualityPreset ||
      prev.ucPresetKey != next.ucPresetKey ||
      prev.transparentBg != next.transparentBg ||
      prev.prefixPrompt != next.prefixPrompt ||
      prev.suffixPrompt != next.suffixPrompt ||
      prev.applyFixedPrompts != next.applyFixedPrompts ||
      prev.stripBannedWords != next.stripBannedWords ||
      prev.bannedWords != next.bannedWords ||
      !identical(prev.characterPrompts, next.characterPrompts) ||
      prev.characterAiPosition != next.characterAiPosition ||
      !identical(prev.preciseReferences, next.preciseReferences) ||
      !identical(prev.vibeReferences, next.vibeReferences) ||
      prev.normalizeVibeStrength != next.normalizeVibeStrength ||
      !identical(prev.img2imgReference, next.img2imgReference);

  void _notifyForParamTransition(
    NaiGenerationParams prev,
    NaiGenerationParams next, {
    required bool editingChanged,
  }) {
    final promptTextChanged =
        prev.prompt != next.prompt ||
        prev.negativePrompt != next.negativePrompt;
    final structuralChanged =
        editingChanged || _hasStructuralParamDiff(prev, next);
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
    _paramSaveDebounceTimer?.cancel();
    _paramSaveDebounceTimer = Timer(
      const Duration(milliseconds: 300),
      _saveParameterSnapshot,
    );
  }

  Future<void> _saveParameterSnapshot() {
    _paramSaveDebounceTimer?.cancel();
    _paramSaveDebounceTimer = null;
    _paramsDirty = false;
    final generation = _params;
    final inpaint = _host.inpaintParams;
    final save = _lastParameterSave.then(
      (_) => _configService.saveStudioParameters(generation, inpaint),
    );
    _lastParameterSave = save.catchError((Object error, StackTrace stack) {
      _paramsDirty = true;
      debugPrint('工作台参数保存失败: $error');
    });
    return save;
  }

  /// 取消防抖并等待前序写入完成，关闭窗口及测试重启前使用；无改动时零序列化、零写盘。
  Future<void> flushPendingParameterSave() {
    if (_paramsDirty || (_paramSaveDebounceTimer?.isActive ?? false)) {
      return _saveParameterSnapshot();
    }
    return _lastParameterSave;
  }

  void updatePrompt(String prompt) =>
      updateParams(_params.copyWith(prompt: prompt));

  void updateNegativePrompt(String negativePrompt) =>
      updateParams(_params.copyWith(negativePrompt: negativePrompt));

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
    final service = PromptTokenCounterService.instance;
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

  /// 仅应用选中的有效元数据；省略选项时保持原有全部回填行为。
  void applyMetadataToWorkbench(
    ImageMetadataResult metadata, {
    Set<MetadataImportField>? fields,
  }) {
    final selected = metadata.importableFields;
    if (fields != null) selected.retainAll(fields);
    if (selected.isEmpty) return;
    bool includes(MetadataImportField field) => selected.contains(field);
    NaiModel? resolvedModel;
    if (metadata.model != null && metadata.model!.isNotEmpty) {
      try {
        resolvedModel = NaiModel.fromId(metadata.model!);
      } catch (_) {}
    }

    NaiSampler? resolvedSampler;
    if (metadata.sampler != null && metadata.sampler!.isNotEmpty) {
      try {
        resolvedSampler = NaiSampler.fromId(metadata.sampler!);
      } catch (_) {}
    }

    NoiseSchedule? resolvedSchedule;
    if (metadata.noiseSchedule != null && metadata.noiseSchedule!.isNotEmpty) {
      try {
        resolvedSchedule = NoiseSchedule.fromId(metadata.noiseSchedule!);
      } catch (_) {}
    }

    List<NaiCharacterPrompt>? charPrompts;
    if (metadata.characterPrompts.isNotEmpty) {
      charPrompts = [];
      for (var i = 0; i < metadata.characterPrompts.length; i++) {
        final pText = metadata.characterPrompts[i];
        final uc = (i < metadata.characterNegativePrompts.length)
            ? metadata.characterNegativePrompts[i]
            : '';
        charPrompts.add(
          NaiCharacterPrompt(
            id: 'char_${DateTime.now().millisecondsSinceEpoch}_$i',
            name: _host.l10n.vmCharacterDefaultName(i + 1),
            prompt: pText,
            negativePrompt: uc,
          ),
        );
      }
    }

    final newParams = _params.copyWith(
      prompt: includes(MetadataImportField.prompt) ? metadata.prompt : null,
      negativePrompt: includes(MetadataImportField.negativePrompt)
          ? metadata.negativePrompt
          : null,
      model: includes(MetadataImportField.model) ? resolvedModel : null,
      effort:
          includes(MetadataImportField.model) &&
              metadata.model != null &&
              metadata.model!.isNotEmpty
          ? NaiEffort.fromModelId(metadata.model!)
          : null,
      sampler: includes(MetadataImportField.sampler) ? resolvedSampler : null,
      noiseSchedule: includes(MetadataImportField.noiseSchedule)
          ? resolvedSchedule
          : null,
      width:
          includes(MetadataImportField.resolution) && (metadata.width ?? 0) > 0
          ? metadata.width
          : null,
      height:
          includes(MetadataImportField.resolution) && (metadata.height ?? 0) > 0
          ? metadata.height
          : null,
      steps: includes(MetadataImportField.steps) ? metadata.steps : null,
      scale: includes(MetadataImportField.scale) ? metadata.scale : null,
      cfgRescale: includes(MetadataImportField.cfgRescale)
          ? metadata.cfgRescale
          : null,
      seed: includes(MetadataImportField.seed) ? metadata.seed : null,
      qualityToggle: includes(MetadataImportField.quality)
          ? metadata.qualityToggle
          : null,
      qualityPreset: includes(MetadataImportField.quality)
          ? metadata.qualityPreset
          : null,
      ucPresetKey: includes(MetadataImportField.ucPreset)
          ? metadata.ucPreset
          : null,
      transparentBg: includes(MetadataImportField.transparentBackground)
          ? metadata.transparentBackground
          : null,
      characterPrompts: includes(MetadataImportField.characters)
          ? charPrompts
          : null,
      // 元数据导入角色不含手动坐标时，默认恢复 AI 自动布局，避免沿用旧的自定义定位状态
      characterAiPosition: includes(MetadataImportField.characters)
          ? true
          : null,
    );

    _host.setStatusMessage(_host.l10n.vmMetadataApplied);
    updateParams(newParams);
    _host.requestGlobalNotify();
  }

  // ------------------------- 多角色提示词 -------------------------

  void setCharacterPrompts(List<NaiCharacterPrompt> characters) {
    final resetToAiPosition =
        characters.isEmpty ||
        (_params.characterPrompts.isEmpty &&
            !characters.any((c) => c.useCustomPosition));
    updateParams(
      _params.copyWith(
        characterPrompts: characters,
        characterAiPosition: resetToAiPosition ? true : null,
      ),
    );
  }

  int get characterPromptLimit => _params.model.maxCharacterPrompts;

  bool get isCharacterPromptFull =>
      _params.model.maxCharacterPrompts == 0 ||
      _params.characterPrompts.length >= _params.model.maxCharacterPrompts;

  void setEditingCharacterPositions(bool editing) {
    if (!isAlive || isEditingCharacterPositions == editing) return;
    _wasEditingCharacters = editing;
    if (editing) {
      _canvasMode.enter(CanvasInteractionMode.characterPosition);
      if (_params.characterAiPosition) {
        _params = _params.copyWith(characterAiPosition: false);
        scheduleParameterSave();
      }
      if ((_selectedCharacterId == null ||
              !_params.characterPrompts.any(
                (c) => c.id == _selectedCharacterId,
              )) &&
          _params.characterPrompts.isNotEmpty) {
        _selectedCharacterId = _params.characterPrompts.first.id;
      }
    } else {
      _canvasMode.exit(CanvasInteractionMode.characterPosition);
    }
    _broadcastShell();
  }

  void selectCharacterId(String? id) {
    if (_selectedCharacterId == id) return;
    _selectedCharacterId = id;
    if (isEditingCharacterPositions) {
      _broadcastShell();
    } else {
      notifyListeners();
    }
  }

  void cycleSelectedCharacter(int delta) {
    final characters = _params.characterPrompts;
    if (characters.length <= 1) return;

    final currentIndex = characters.indexWhere(
      (c) => c.id == _selectedCharacterId,
    );
    final baseIndex = currentIndex >= 0 ? currentIndex : 0;
    final targetIndex = (baseIndex + delta) % characters.length;
    selectCharacterId(characters[targetIndex].id);
  }

  void updateCharacterCoordinates(String id, double x, double y) {
    final model = _params.model;
    final finalX = model.supportsFreeCharacterPositioning
        ? x.clamp(0.0, 1.0)
        : NaiCharacterPositionLayout.gridQuantize(x);
    final finalY = model.supportsFreeCharacterPositioning
        ? y.clamp(0.0, 1.0)
        : NaiCharacterPositionLayout.gridQuantize(y);

    final updated = [
      for (final c in _params.characterPrompts)
        if (c.id == id)
          c.copyWith(
            useCustomPosition: true,
            positionX: finalX,
            positionY: finalY,
          )
        else
          c,
    ];

    updateParams(
      _params.copyWith(characterPrompts: updated, characterAiPosition: false),
    );
  }

  void setCharacterAiPosition(bool aiPosition) {
    var editingChanged = false;
    if (aiPosition && isEditingCharacterPositions) {
      _wasEditingCharacters = false;
      _canvasMode.exit(CanvasInteractionMode.characterPosition);
      editingChanged = true;
    }
    final prev = _params;
    _params = _params.copyWith(characterAiPosition: aiPosition);
    _notifyForParamTransition(prev, _params, editingChanged: editingChanged);
    scheduleParameterSave();
  }

  void addCharacterPrompt({
    String? name,
    NaiCharacterGender? gender,
    String? prompt,
    String? negativePrompt,
  }) {
    if (isCharacterPromptFull) return;
    final initialPrompt =
        prompt ??
        (gender == null ? '' : _params.model.initialCharacterPrompt(gender));
    final initialNegative =
        negativePrompt ??
        (gender == null ? '' : NaiCharacterPrompt.presetNegativePrompt);
    final character = NaiCharacterPrompt.create(
      name:
          name ??
          _host.l10n.vmCharacterDefaultName(
            _params.characterPrompts.length + 1,
          ),
      prompt: initialPrompt,
      negativePrompt: initialNegative,
    );
    _selectedCharacterId = character.id;
    setCharacterPrompts([..._params.characterPrompts, character]);
  }

  void updateCharacterPrompt(NaiCharacterPrompt updated) {
    setCharacterPrompts([
      for (final c in _params.characterPrompts)
        if (c.id == updated.id) updated else c,
    ]);
  }

  void removeCharacterPrompt(String id) {
    final remaining = _params.characterPrompts
        .where((c) => c.id != id)
        .toList();
    if (_selectedCharacterId == id) {
      _selectedCharacterId = remaining.isNotEmpty ? remaining.first.id : null;
    }
    setCharacterPrompts(remaining);
  }

  // ------------------------- 参考引导 (Precise / Vibe / Img2Img) -------------------------

  void setReferenceSubTab(int index) {
    final normalized = index.clamp(0, 2);
    if (_referenceSubTab == normalized) return;
    _referenceSubTab = normalized;
    notifyListeners();
  }

  List<NaiPreciseReference> get preciseReferences => _params.preciseReferences;
  List<NaiPreciseReference> get effectivePreciseReferences =>
      _params.effectivePreciseReferences();
  int get effectivePreciseReferenceCount => effectivePreciseReferences.length;
  bool get isEffortForcedByPreciseReference =>
      _params.isEffortForcedByPreciseReference;

  void addPreciseReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (bytes.isEmpty) return;
    final prev = _params;
    final resolvedType = type ?? NaiPreciseRefType.characterAndStyle;
    final ref = NaiPreciseReference(
      id: 'pref_${DateTime.now().microsecondsSinceEpoch}_${++_preciseRefSeq}',
      imageBytes: bytes,
      fileName: fileName,
      type: resolvedType,
      preferSameOutfit:
          preferSameOutfit ??
          (resolvedType == NaiPreciseRefType.characterAndStyle),
      strength: strength ?? 1.0,
      fidelity: fidelity ?? 1.0,
      informationExtracted: 1.0,
      enabled: true,
    );
    _params = _params.copyWith(
      preciseReferences: replace ? [ref] : [..._params.preciseReferences, ref],
    );
    if (switchToTab) {
      _referenceSubTab = 0;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void mountPreciseReferences(
    List<NaiPreciseReference> refs, {
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (refs.isEmpty && !replace) return;
    final prev = _params;
    final stamped = refs
        .map(
          (r) => r.copyWith(
            id: 'pref_${DateTime.now().microsecondsSinceEpoch}_${++_preciseRefSeq}',
          ),
        )
        .toList();
    _params = _params.copyWith(
      preciseReferences: replace
          ? stamped
          : [..._params.preciseReferences, ...stamped],
    );
    if (switchToTab && stamped.isNotEmpty) {
      _referenceSubTab = 0;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  Future<bool> sendImageToPreciseReference(
    NaiGeneratedImage image, {
    NaiPreciseRefType? type,
  }) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!isAlive || bytes == null || bytes.isEmpty) return false;
    addPreciseReferenceFromBytes(
      bytes,
      fileName: image.localFilePath != null
          ? p.basename(image.localFilePath!)
          : '${image.id}.png',
      type: type,
      switchToTab: true,
    );
    return true;
  }

  void updatePreciseReference(
    String id, {
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  }) {
    final prev = _params;
    var changed = false;
    final updated = _params.preciseReferences.map((ref) {
      if (ref.id != id) return ref;
      changed = true;
      final nextPreferSameOutfit =
          preferSameOutfit ??
          (type != null && type != ref.type
              ? type == NaiPreciseRefType.characterAndStyle
              : ref.preferSameOutfit);
      return ref.copyWith(
        type: type ?? ref.type,
        preferSameOutfit: nextPreferSameOutfit,
        strength: strength ?? ref.strength,
        fidelity: fidelity ?? ref.fidelity,
        enabled: enabled ?? ref.enabled,
      );
    }).toList();

    if (!changed) return;
    _params = _params.copyWith(preciseReferences: updated);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void removePreciseReference(String id) {
    final prev = _params;
    final next = _params.preciseReferences.where((r) => r.id != id).toList();
    if (next.length == _params.preciseReferences.length) return;
    _params = _params.copyWith(preciseReferences: next);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearPreciseReferences() {
    if (_params.preciseReferences.isEmpty) return;
    final prev = _params;
    _params = _params.copyWith(preciseReferences: const []);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  List<NaiVibeReference> get vibeReferences => _params.vibeReferences;
  List<NaiVibeReference> get effectiveVibeReferences =>
      _params.effectiveVibeReferences();
  int get effectiveVibeReferenceCount => effectiveVibeReferences.length;

  bool get hasActiveReferenceGuide => _hasActiveReferenceGuideOf(_params);
  bool get normalizeVibeStrength => _params.normalizeVibeStrength;
  bool isEncodingVibe(String id) => _encodingVibeIds.contains(id);

  void setNormalizeVibeStrength(bool value) {
    if (_params.normalizeVibeStrength == value) return;
    _params = _params.copyWith(normalizeVibeStrength: value);
    notifyListeners();
    scheduleParameterSave();
  }

  Future<int> importVibeReferencesFromFile({
    required String fileName,
    required Uint8List bytes,
    double? strength,
    double? informationExtracted,
    bool replace = false,
    bool switchToTab = false,
  }) async {
    if (bytes.isEmpty) return 0;
    final parsed = await VibeTransferService.parseImportedFile(
      fileName: fileName,
      bytes: bytes,
      activeModel: _params.model,
    );
    if (!isAlive || parsed.isEmpty) return 0;

    final prev = _params;
    final created = parsed.map((item) {
      final base = item.toReference(
        'vibe_${DateTime.now().microsecondsSinceEpoch}_${++_vibeRefSeq}',
      );
      return base.copyWith(
        strength: strength ?? base.strength,
        informationExtracted: informationExtracted != null
            ? informationExtracted.clamp(0.01, 1.0).toDouble()
            : base.informationExtracted,
      );
    }).toList();

    if (replace) {
      _encodingVibeIds.clear();
    }
    _params = _params.copyWith(
      vibeReferences: replace
          ? created
          : [..._params.vibeReferences, ...created],
    );
    if (switchToTab) {
      _referenceSubTab = 1;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
    return created.length;
  }

  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (vibes.isEmpty && !replace) return;
    final prev = _params;
    if (replace) {
      _encodingVibeIds.clear();
    }
    final stamped = vibes
        .map(
          (v) => v.copyWith(
            id: 'vibe_${DateTime.now().microsecondsSinceEpoch}_${++_vibeRefSeq}',
          ),
        )
        .toList();
    _params = _params.copyWith(
      vibeReferences: replace
          ? stamped
          : [..._params.vibeReferences, ...stamped],
    );
    if (switchToTab && stamped.isNotEmpty) {
      _referenceSubTab = 1;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  Future<bool> sendImageToVibeTransfer(NaiGeneratedImage image) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!isAlive || bytes == null || bytes.isEmpty) return false;
    final fileName = image.localFilePath != null
        ? p.basename(image.localFilePath!)
        : '${image.id}.png';
    final count = await importVibeReferencesFromFile(
      fileName: fileName,
      bytes: bytes,
      switchToTab: true,
    );
    return count > 0;
  }

  void updateVibeReference(
    String id, {
    double? strength,
    double? informationExtracted,
    bool? enabled,
  }) {
    final prev = _params;
    var changed = false;
    final updated = _params.vibeReferences.map((vibe) {
      if (vibe.id != id) return vibe;
      changed = true;
      return vibe.copyWith(
        strength: strength ?? vibe.strength,
        informationExtracted: informationExtracted != null
            ? informationExtracted.clamp(0.01, 1.0).toDouble()
            : vibe.informationExtracted,
        enabled: enabled ?? vibe.enabled,
      );
    }).toList();

    if (!changed) return;
    _params = _params.copyWith(vibeReferences: updated);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void cacheVibeEncoding({
    required String vibeId,
    required NaiModel model,
    required String encoding,
    required double informationExtracted,
  }) {
    if (encoding.isEmpty) return;
    var changed = false;
    final updated = _params.vibeReferences.map((vibe) {
      if (vibe.id != vibeId) return vibe;
      changed = true;
      return vibe.withEncodingForModel(
        model: model,
        encoding: encoding,
        informationExtracted: informationExtracted,
      );
    }).toList();
    if (!changed) return;
    _params = _params.copyWith(vibeReferences: updated);
    notifyListeners();
  }

  Future<bool> encodeVibeReference(String id) async {
    if (_encodingVibeIds.contains(id)) return false;
    final model = _params.model;
    if (!model.usesEncodedVibeTransfer) return false;
    final apiKey = _host.config.novelAiKey.trim();
    if (apiKey.isEmpty) {
      _host.reportError(_host.l10n.vmGenNoApiKey);
      return false;
    }

    NaiVibeReference? target;
    for (final v in _params.vibeReferences) {
      if (v.id == id) {
        target = v;
        break;
      }
    }
    if (target == null || !target.hasRawImage) return false;

    _encodingVibeIds.add(id);
    notifyListeners();
    try {
      final info = target.informationExtracted;
      final encoding = await _repository.encodeVibe(
        apiKey: apiKey,
        imageBytes: target.rawImageBytes!,
        model: model,
        informationExtracted: info,
      );
      if (!isAlive) return false;
      cacheVibeEncoding(
        vibeId: id,
        model: model,
        encoding: encoding,
        informationExtracted: info,
      );
      unawaited(_host.refreshAccountInfo());
      return true;
    } catch (e) {
      if (isAlive) {
        _host.reportError('$e');
      }
      return false;
    } finally {
      _encodingVibeIds.remove(id);
      notifyListeners();
    }
  }

  Future<bool> ensurePendingVibesEncoded() async {
    final model = _params.model;
    if (!model.usesEncodedVibeTransfer) return true;
    final pendingIds = _params
        .effectiveVibeReferences()
        .where((v) => v.needsServerEncodingFor(model))
        .map((v) => v.id)
        .toList();
    for (final id in pendingIds) {
      final ok = await encodeVibeReference(id);
      if (!ok) return false;
    }
    return true;
  }

  void removeVibeReference(String id) {
    final prev = _params;
    final next = _params.vibeReferences.where((v) => v.id != id).toList();
    if (next.length == _params.vibeReferences.length) return;
    _encodingVibeIds.remove(id);
    _params = _params.copyWith(vibeReferences: next);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearVibeReferences() {
    if (_params.vibeReferences.isEmpty) return;
    final prev = _params;
    _encodingVibeIds.clear();
    _params = _params.copyWith(vibeReferences: const []);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  // ==================== 图生图 (Image-to-Image) ====================

  NaiImg2ImgReference? get img2imgReference => _params.img2imgReference;
  bool get hasEffectiveImg2Img => _params.hasEffectiveImg2Img;

  ({int width, int height})? get img2imgTargetResolution {
    final ref = _params.img2imgReference;
    if (ref == null || !ref.hasDimensions) return null;
    return Img2ImgImageService.resolveTargetResolution(ref.width!, ref.height!);
  }

  Future<bool> setImg2ImgReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    double? strength,
    double? noise,
    bool switchToTab = false,
  }) async {
    if (bytes.isEmpty) return false;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (!isAlive) return false;
    final prev = _params;
    final prevRef = _params.img2imgReference;
    final next = NaiImg2ImgReference(
      imageBytes: bytes,
      fileName: fileName,
      width: dims?.width,
      height: dims?.height,
      strength:
          (strength ?? prevRef?.strength ?? NaiImg2ImgReference.defaultStrength)
              .clamp(
                NaiImg2ImgReference.minStrength,
                NaiImg2ImgReference.maxStrength,
              )
              .toDouble(),
      noise: (noise ?? prevRef?.noise ?? NaiImg2ImgReference.defaultNoise)
          .clamp(NaiImg2ImgReference.minNoise, NaiImg2ImgReference.maxNoise)
          .toDouble(),
      enabled: true,
    );
    _params = _params.copyWith(img2imgReference: next);
    if (switchToTab) {
      _referenceSubTab = 2;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
    return true;
  }

  Future<bool> sendImageToImg2Img(NaiGeneratedImage image) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!isAlive || bytes == null || bytes.isEmpty) return false;
    final fileName = image.localFilePath != null
        ? p.basename(image.localFilePath!)
        : '${image.id}.png';
    return setImg2ImgReferenceFromBytes(
      bytes,
      fileName: fileName,
      switchToTab: true,
    );
  }

  void updateImg2ImgReference({
    double? strength,
    double? noise,
    bool? enabled,
  }) {
    final current = _params.img2imgReference;
    if (current == null) return;
    final nextStrength = strength != null
        ? strength
              .clamp(
                NaiImg2ImgReference.minStrength,
                NaiImg2ImgReference.maxStrength,
              )
              .toDouble()
        : current.strength;
    final nextNoise = noise != null
        ? noise
              .clamp(NaiImg2ImgReference.minNoise, NaiImg2ImgReference.maxNoise)
              .toDouble()
        : current.noise;
    final nextEnabled = enabled ?? current.enabled;
    if (nextStrength == current.strength &&
        nextNoise == current.noise &&
        nextEnabled == current.enabled) {
      return;
    }
    final prev = _params;
    _params = _params.copyWith(
      img2imgReference: current.copyWith(
        strength: nextStrength,
        noise: nextNoise,
        enabled: nextEnabled,
      ),
    );
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearImg2ImgReference() {
    if (_params.img2imgReference == null) return;
    final prev = _params;
    _params = _params.copyWith(clearImg2ImgReference: true);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void applyImg2ImgTargetResolution() {
    final target = img2imgTargetResolution;
    if (target == null) return;
    if (_params.width == target.width && _params.height == target.height) {
      return;
    }
    updateParams(_params.copyWith(width: target.width, height: target.height));
  }

  @override
  void dispose() {
    markDisposed();
    _paramSaveDebounceTimer?.cancel();
    _paramSaveDebounceTimer = null;
    _canvasMode.removeListener(_onCanvasModeChanged);
    if (_ownsCanvasMode) {
      _canvasMode.dispose();
    }
    _promptTextNotifier.dispose();
    super.dispose();
  }
}

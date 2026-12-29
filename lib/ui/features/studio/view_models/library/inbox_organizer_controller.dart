import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider_factory.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/skia_image_codec.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/data/tools/prompt_library_tools.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/inbox_organizer_models.dart';
import 'package:novelai_harness/ui/features/studio/view_models/library/prompt_library_controller.dart';

/// 待整理区后台整理 Agent 控制器的宿主最小接口。
abstract interface class InboxOrganizerHost {
  AppConfig get config;
  NaiGenerationParams get params;
  NaiAccountInfo? get accountInfo;
  AppLocalizations get l10n;

  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image);
  Future<void> updateConfig(AppConfig newConfig);
  void recordUsage({
    required String key,
    required String provider,
    required String model,
    required TokenUsage usage,
  });
  void recordImageGeneration({
    required String key,
    required String source,
    required String model,
    required bool opusFree,
  });
}

/// 词库待整理区后台整理 Agent 独立领域控制器：
/// 持有独立后台 [AgentHarness]、流订阅、60ms 节流日志缓冲与隔离预览图重跑管线，
/// 仅触发整理日志面板局部刷新，彻底剥离出 StudioViewModel 主体。
class InboxOrganizerController extends ChangeNotifier
    with SafeChangeNotifierMixin {
  InboxOrganizerController({
    required this._host,
    required this._library,
    required this._repository,
    required this._llmHttpClient,
  });

  final InboxOrganizerHost _host;
  final PromptLibraryController _library;
  final NovelAiRepository _repository;
  final http.Client _llmHttpClient;

  bool _isOrganizing = false;
  String? _status;
  String? _modelLabel;
  final List<InboxOrganizerLogEntry> _logs = [];
  List<InboxOrganizerLogEntry>? _cachedLogsView;
  final StringBuffer _liveThoughts = StringBuffer();
  String? _cachedLiveThoughts;
  final StringBuffer _liveContent = StringBuffer();
  String? _cachedLiveContent;
  final ValueNotifier<int> _statusVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> _logsVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> _liveStreamVersion = ValueNotifier<int>(0);
  bool _lastStatusIsOrganizing = false;
  bool _lastStatusHasLogs = false;
  String? _lastStatusText;
  String? _lastStatusModelLabel;
  AgentHarness? _harness;
  StreamSubscription<HarnessEvent>? _sub;
  late final DebouncedAction _logFlushDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 60),
    isAlive: () => isAlive,
  );
  bool _aborted = false;

  /// 粗粒度状态通知器（仅在运行态、状态文案、模型名、有无日志或设置变化时通知）
  Listenable get statusListenable => _statusVersion;

  /// 已提交日志列表通知器（仅在 _logs 增删清空时通知）
  Listenable get logsListenable => _logsVersion;

  /// 实时流式增量通知器（60ms 节流，仅驱动实时思考/正文尾段刷新）
  Listenable get liveStreamListenable => _liveStreamVersion;

  bool get isOrganizing => _isOrganizing;
  String? get status => _status;
  String? get modelLabel => _modelLabel;
  List<InboxOrganizerLogEntry> get logs =>
      _cachedLogsView ??= List<InboxOrganizerLogEntry>.unmodifiable(_logs);
  String get liveThoughts => _cachedLiveThoughts ??= _liveThoughts.toString();
  String get liveContent => _cachedLiveContent ??= _liveContent.toString();
  bool get hasLogs =>
      _logs.isNotEmpty || _liveThoughts.isNotEmpty || _liveContent.isNotEmpty;

  String get providerId => _host.config.inboxOrganizerProviderId;
  String get modelId => _host.config.inboxOrganizerModelId;
  String get thinkingEffort => _host.config.inboxOrganizerThinkingEffort;
  bool get autoRerunPreview => _host.config.inboxAutoRerunPreview;
  List<String> get excludedCategories =>
      _host.config.inboxOrganizerExcludedCategories;
  String get presetId => _host.config.inboxOrganizerPresetId;
  String get customInstructions =>
      _host.config.inboxOrganizerCustomInstructions;

  /// 解析当前后台整理模型的实际生效思考强度
  ThinkingEffort? resolveThinkingEffort(LlmModelConfig modelCfg) {
    if (!modelCfg.supportsThinking) return null;
    final raw = _host.config.inboxOrganizerThinkingEffort.trim();
    if (raw.isEmpty) return modelCfg.defaultThinkingEffort;
    return modelCfg.normalizeThinkingEffort(ThinkingEffort.fromId(raw));
  }

  /// 解析当前用于待整理区后台整理的供应商与模型（未指定或失效时跟随主模型）
  ({LlmProviderConfig provider, LlmModelConfig model, bool isFollowingMain})
  resolveModel() {
    final cfg = _host.config;
    final pId = cfg.inboxOrganizerProviderId.trim();
    final mId = cfg.inboxOrganizerModelId.trim();
    if (pId.isNotEmpty && mId.isNotEmpty) {
      final matchedProvider = cfg.llmProviders
          .where((p) => p.id == pId)
          .firstOrNull;
      final matchedModel = matchedProvider?.models
          .where((m) => m.id == mId)
          .firstOrNull;
      if (matchedProvider != null && matchedModel != null) {
        return (
          provider: matchedProvider,
          model: matchedModel,
          isFollowingMain: false,
        );
      }
    }
    final activeProvider = cfg.activeLlmProvider;
    return (
      provider: activeProvider,
      model: activeProvider.activeModel,
      isFollowingMain: true,
    );
  }

  /// 更新待整理区后台整理设置
  Future<void> updateSettings({
    String? providerId,
    String? modelId,
    String? thinkingEffort,
    bool? autoRerunPreview,
    List<String>? excludedCategories,
    String? presetId,
    String? customInstructions,
  }) async {
    await _host.updateConfig(
      _host.config.copyWith(
        inboxOrganizerProviderId: providerId,
        inboxOrganizerModelId: modelId,
        inboxOrganizerThinkingEffort: thinkingEffort,
        inboxAutoRerunPreview: autoRerunPreview,
        inboxOrganizerExcludedCategories: excludedCategories,
        inboxOrganizerPresetId: presetId,
        inboxOrganizerCustomInstructions: customInstructions,
      ),
    );
    if (!isAlive) return;
    _library.notifyExternalChange();
    _notifyState(forceStatus: true);
  }

  bool _syncStatusNotifier({bool force = false}) {
    final currentHasLogs = hasLogs;
    final changed =
        force ||
        _lastStatusIsOrganizing != _isOrganizing ||
        _lastStatusHasLogs != currentHasLogs ||
        _lastStatusText != _status ||
        _lastStatusModelLabel != _modelLabel;
    if (!changed) return false;
    _lastStatusIsOrganizing = _isOrganizing;
    _lastStatusHasLogs = currentHasLogs;
    _lastStatusText = _status;
    _lastStatusModelLabel = _modelLabel;
    _statusVersion.value++;
    return true;
  }

  void _notifyLiveStreamThrottled() {
    if (!isAlive) return;
    if (!_lastStatusHasLogs && hasLogs) {
      _syncStatusNotifier();
    }
    _logFlushDebounce.coalesce(() {
      _liveStreamVersion.value++;
      if (hasListeners) {
        notifyListeners();
      }
    });
  }

  void _notifyState({
    bool logsChanged = false,
    bool liveChanged = false,
    bool forceStatus = false,
  }) {
    if (!isAlive) return;
    if (liveChanged) {
      _logFlushDebounce.cancel();
    }
    final statusChanged = _syncStatusNotifier(force: forceStatus);
    if (logsChanged) {
      _logsVersion.value++;
    }
    if (liveChanged) {
      _liveStreamVersion.value++;
    }
    if ((statusChanged || logsChanged || liveChanged) && hasListeners) {
      notifyListeners();
    }
  }

  void _appendLog(InboxOrganizerLogEntry entry, {bool liveChanged = false}) {
    _logs.add(entry);
    if (_logs.length > 200) {
      _logs.removeRange(0, _logs.length - 200);
    }
    _cachedLogsView = null;
    _notifyState(logsChanged: true, liveChanged: liveChanged);
  }

  bool _flushLiveBuffers() {
    var flushed = false;
    final thoughts = liveThoughts.trim();
    if (thoughts.isNotEmpty) {
      _logs.add(
        InboxOrganizerLogEntry(
          timestamp: DateTime.now(),
          kind: InboxOrganizerLogKind.thought,
          text: thoughts,
        ),
      );
      _liveThoughts.clear();
      _cachedLiveThoughts = null;
      flushed = true;
    }
    final content = liveContent.trim();
    if (content.isNotEmpty) {
      _logs.add(
        InboxOrganizerLogEntry(
          timestamp: DateTime.now(),
          kind: InboxOrganizerLogKind.content,
          text: content,
        ),
      );
      _liveContent.clear();
      _cachedLiveContent = null;
      flushed = true;
    }
    if (flushed) {
      if (_logs.length > 200) {
        _logs.removeRange(0, _logs.length - 200);
      }
      _cachedLogsView = null;
    }
    return flushed;
  }

  /// 清空后台整理日志（运行中不清空）
  void clearLogs() {
    if (_isOrganizing) return;
    final hadLogs = _logs.isNotEmpty;
    final hadLive = _liveThoughts.isNotEmpty || _liveContent.isNotEmpty;
    _logs.clear();
    _cachedLogsView = null;
    _liveThoughts.clear();
    _cachedLiveThoughts = null;
    _liveContent.clear();
    _cachedLiveContent = null;
    _status = null;
    _notifyState(logsChanged: hadLogs, liveChanged: hadLive);
  }

  /// 中止正在进行的后台待整理区整理任务
  Future<void> abort() async {
    if (!_isOrganizing) return;
    _aborted = true;
    _harness?.abort();
    _status = _host.l10n.organizerStatusStopRequested;
    _notifyState();
  }

  /// 为单个词库条目后台生成专属预览图（严格经由底层 AsyncLock 串行、受 Opus 免费保护、不修改工作台也不写入画板历史）
  Future<({bool ok, String message})> _generateIsolatedLibraryPreview({
    required PromptComboEntry entry,
    required String prompt,
    String negativePrompt = '',
    List<PromptInboxCharacter> characterPrompts = const [],
    int width = 832,
    int height = 1216,
  }) async {
    final cfg = _host.config;
    final l10n = _host.l10n;
    final apiKey = cfg.novelAiKey.trim();
    if (apiKey.isEmpty) {
      return (ok: false, message: l10n.organizerPreviewNoApiKey);
    }

    final params = _host.params;
    final charList = <NaiCharacterPrompt>[
      for (var i = 0; i < characterPrompts.length; i++)
        NaiCharacterPrompt(
          id: 'preview_char_$i',
          name: characterPrompts[i].name.isNotEmpty
              ? characterPrompts[i].name
              : 'Character ${i + 1}',
          prompt: characterPrompts[i].prompt,
          negativePrompt: characterPrompts[i].negativePrompt,
          enabled: true,
        ),
    ];

    final genParams = NaiGenerationParams(
      prompt: prompt,
      negativePrompt: negativePrompt.isNotEmpty
          ? negativePrompt
          : params.negativePrompt,
      model: params.model,
      effort: params.effort,
      width: width,
      height: height,
      steps: params.steps.clamp(1, 28),
      scale: params.scale,
      cfgRescale: params.cfgRescale,
      sampler: params.sampler,
      noiseSchedule: params.noiseSchedule,
      seed: -1,
      nSamples: 1,
      qualityToggle: params.qualityToggle,
      qualityPreset: params.qualityPreset,
      ucPresetKey: params.ucPresetKey,
      prefixPrompt: params.prefixPrompt,
      suffixPrompt: params.suffixPrompt,
      applyFixedPrompts: params.applyFixedPrompts,
      characterPrompts: charList,
      characterAiPosition: true,
    );

    final accountInfo = _host.accountInfo;
    final estimatedCost = AnlasCalculator.estimateGenerationCost(
      params: genParams,
      isOpus: accountInfo?.isOpus ?? false,
      opusQuotaExhausted: accountInfo?.v5QuotaExhausted ?? false,
    );
    if (estimatedCost != 0 && cfg.opusFreeMode) {
      return (
        ok: false,
        message: l10n.organizerPreviewOpusProtected(estimatedCost),
      );
    }

    try {
      final rawBytes = await _repository.generatePreviewImageBytes(
        apiKey: apiKey,
        params: genParams,
      );
      if (!isAlive) {
        return (ok: false, message: l10n.organizerPreviewWorkbenchClosed);
      }
      if (rawBytes == null || rawBytes.isEmpty) {
        return (ok: false, message: l10n.organizerPreviewEmptyBytes);
      }
      _host.recordImageGeneration(
        key: 'preview_${entry.id}_${DateTime.now().millisecondsSinceEpoch}',
        source: ImageGenSource.preview,
        model: genParams.model.label,
        opusFree: estimatedCost == 0,
      );
      final scaled = await downscalePreviewBytes(rawBytes);
      if (!isAlive) {
        return (ok: false, message: l10n.organizerPreviewWorkbenchClosed);
      }
      final savedPath = await _library.savePreviewFromBytes(
        scaled,
        prefix: 'preview',
      );
      if (!isAlive) {
        return (ok: false, message: l10n.organizerPreviewWorkbenchClosed);
      }
      if (savedPath == null || savedPath.isEmpty) {
        return (ok: false, message: l10n.organizerPreviewSaveFailed);
      }
      final latestEntry = _library.entries
          .where((e) => e.id == entry.id)
          .firstOrNull;
      if (latestEntry == null) {
        return (
          ok: false,
          message: l10n.organizerPreviewEntryNotFound(entry.title),
        );
      }
      await _library.updateEntry(
        latestEntry.copyWith(
          previewImagePath: savedPath,
          updatedAt: DateTime.now(),
        ),
      );
      return (
        ok: true,
        message: l10n.organizerPreviewRegenerated(
          latestEntry.title,
          latestEntry.id,
          width,
          height,
        ),
      );
    } catch (e) {
      return (ok: false, message: l10n.organizerPreviewFailed('$e'));
    }
  }

  /// 在独立后台对话中运行词库待整理区整理 Agent（不干扰主聊天会话，实时输出日志）
  Future<void> start({
    String? inboxItemId,
    LlmProvider? overrideProviderForTest,
    bool? overrideMultimodalForTest,
  }) async {
    if (!isAlive || _isOrganizing) return;
    if (_library.inboxItems.isEmpty) return;

    final resolved = resolveModel();
    final providerCfg = resolved.provider;
    final modelCfg = resolved.model;
    final canRun =
        overrideProviderForTest != null ||
        providerCfg.apiKey.trim().isNotEmpty ||
        OpenAiCompatibleProvider.acceptsEmptyApiKey(
          providerCfg.fullEndpointUrl,
        );

    final hadLogsBeforeClear = _logs.isNotEmpty;
    final hadLiveBeforeClear =
        _liveThoughts.isNotEmpty || _liveContent.isNotEmpty;
    _logs.clear();
    _cachedLogsView = null;
    _liveThoughts.clear();
    _cachedLiveThoughts = null;
    _liveContent.clear();
    _cachedLiveContent = null;
    _aborted = false;

    final providerDisplayName = providerCfg.name.isNotEmpty
        ? providerCfg.name
        : providerCfg.id;
    _modelLabel = '$providerDisplayName / ${modelCfg.name}';

    final l10n = _host.l10n;
    if (!canRun) {
      _status = l10n.organizerStatusMissingApiKey;
      _appendLog(
        InboxOrganizerLogEntry(
          timestamp: DateTime.now(),
          kind: InboxOrganizerLogKind.error,
          title: l10n.organizerLogTitleMissingConfig,
          text: l10n.organizerLogMissingApiKeyDetail(_modelLabel!),
          isError: true,
        ),
        liveChanged: hadLiveBeforeClear,
      );
      return;
    }

    _isOrganizing = true;
    _library.beginAutoSyncSuppression();
    _status = inboxItemId != null
        ? l10n.organizerStatusOrganizingOne(inboxItemId)
        : l10n.organizerStatusOrganizingAll(_library.inboxItems.length);
    _library.notifyExternalChange();
    _notifyState(
      logsChanged: hadLogsBeforeClear,
      liveChanged: hadLiveBeforeClear,
    );

    final cfg = _host.config;
    final autoRerun = cfg.inboxAutoRerunPreview;
    final multimodal = overrideMultimodalForTest ?? modelCfg.isMultimodal;
    final excludedSet = cfg.inboxOrganizerExcludedCategories
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toSet();
    final allowedCategories = PromptComboCategories.defaults
        .where((c) => !excludedSet.contains(c))
        .toList(growable: false);
    final selectedPresetId = cfg.inboxOrganizerPresetId.trim();
    final selectedPreset = selectedPresetId.isEmpty
        ? null
        : cfg.presets.where((p) => p.id == selectedPresetId).firstOrNull;
    final customInstructions = cfg.inboxOrganizerCustomInstructions.trim();
    final resolvedThinkingEffort = resolveThinkingEffort(modelCfg);

    final startSegments = <String>[
      l10n.organizerLogModelSegment(
        _modelLabel!,
        resolved.isFollowingMain ? l10n.organizerLogFollowingMainSuffix : '',
      ),
      if (resolvedThinkingEffort != null)
        l10n.organizerLogThinkingSegment(resolvedThinkingEffort.id),
      l10n.organizerLogVisionSegment(
        multimodal
            ? l10n.organizerLogVisionSupported
            : l10n.organizerLogVisionTextOnly,
      ),
      l10n.organizerLogAutoRerunSegment(
        autoRerun ? l10n.organizerLogEnabled : l10n.commonOff,
      ),
      if (selectedPreset != null)
        l10n.organizerLogPresetSegment(selectedPreset.name)
      else
        l10n.organizerLogRulesBuiltInOnly,
      if (customInstructions.isNotEmpty)
        l10n.organizerLogCustomInstructionsAttached,
      if (excludedSet.isNotEmpty)
        l10n.organizerLogAllowedCategoriesSegment(allowedCategories.join('/')),
    ];

    _appendLog(
      InboxOrganizerLogEntry(
        timestamp: DateTime.now(),
        kind: InboxOrganizerLogKind.system,
        title: l10n.organizerLogTitleStarted,
        text: startSegments.join(' · '),
      ),
    );

    final organizerTools = ToolRegistry();
    organizerTools.register(
      PromptLibraryTool(
        getEntries: () => _library.entries,
        addEntry: _library.addEntry,
        addEntries: _library.addEntries,
        updateEntry: _library.updateEntry,
        updateEntries: _library.updateEntries,
        deleteEntry: _library.deleteEntry,
        deleteEntries: _library.deleteEntries,
        getInboxItems: () => _library.inboxItems,
        deleteInboxItems: _library.deleteInboxItems,
        isModelMultimodal: () => multimodal,
        excludedCategories: excludedSet.isEmpty ? null : excludedSet,
        getHistory: () => _repository.history,
        loadImageBytes: _host.ensureImageLoaded,
        savePreviewBytes: _library.savePreviewFromBytes,
        downscalePreview: downscalePreviewBytes,
        copyPreviewFromPath: _library.savePreviewFromPath,
        getAllowedImageDirs: () => [_host.config.saveDirectory],
        snapshotWorkspacePrecise: _library.snapshotWorkspacePreciseReferences,
        snapshotWorkspaceVibe: _library.snapshotWorkspaceVibeReferences,
        applyEntry: _library.applyComboSelective,
      ),
    );
    if (autoRerun) {
      organizerTools.register(
        GenerateLibraryPreviewTool(
          getEntries: () => _library.entries,
          generatePreview: _generateIsolatedLibraryPreview,
        ),
      );
    }

    final enabledTools = <String>[
      PresetToolKeys.promptLibrary,
      if (autoRerun) 'generate_library_preview',
    ];

    final systemPrompt = buildSystemPrompt(
      excludedSet: excludedSet,
      allowedCategories: allowedCategories,
      autoRerun: autoRerun,
      selectedPreset: selectedPreset,
      customInstructions: customInstructions,
    );

    final organizerPreset = AgentPreset(
      id: '_inbox_organizer_bg',
      name: '后台词库整理助手',
      description: '独立后台整理词库待整理区',
      systemPrompt: systemPrompt,
      enabledToolNames: enabledTools,
      allowMcpTools: false,
    );

    final createdProvider = overrideProviderForTest == null
        ? LlmProviderFactory.create(
            baseUrl: providerCfg.fullEndpointUrl,
            apiKey: providerCfg.apiKey,
            model: modelCfg.id,
            reasoning:
                resolvedThinkingEffort != null &&
                resolvedThinkingEffort != ThinkingEffort.none,
            thinkingEffort: resolvedThinkingEffort?.id,
            thinkingParamFormat: providerCfg.thinkingParamFormat.id,
            cacheConfig: modelCfg.cacheConfig,
            promptToolUse: providerCfg.promptToolUse,
            streaming: providerCfg.streaming,
            client: _llmHttpClient,
          )
        : null;

    final harness = AgentHarness(
      tools: organizerTools,
      provider: overrideProviderForTest ?? createdProvider,
      providerLabel: providerDisplayName,
      initialPreset: organizerPreset,
      maxTurns: cfg.agentMaxTurns.clamp(12, 60),
    );
    harness.contextWindowTokens = modelCfg.contextWindow;
    harness.compactionEnabled = false;
    // 后台批量整理逐条读取图片，仅保留最近 2 张工具图原样发送，防止长队列滚雪球触发网关 524
    harness.maxActiveToolImagesPerSend = 2;
    _harness = harness;

    final taskPrompt = inboxItemId != null
        ? '请整理词库待整理区中 ID 为 "$inboxItemId" 的条目：调用 read_inbox 读取完整内容与图片，先盘点现有词库严格查重去重，仅将真正值得复用的新元素拆解归档（非必要不建系列、不强行关联，已有同类优先复用/更新而非重复新建），${autoRerun ? '为新拆分出的条目调用 generate_library_preview 重跑各自专属预览图，' : ''}最后删除该待整理项并汇报结果。'
        : '请整理词库待整理区中的全部条目：先调用 list_inbox 获取清单，逐条 read_inbox 查看提示词与图片，先盘点现有词库严格查重去重，仅将真正值得复用的新元素拆解归档（非必要不建系列、不强行关联，已有同类优先复用/更新而非重复新建），${autoRerun ? '为新拆分出的条目调用 generate_library_preview 重跑各自专属预览图，' : ''}最后删除已整理的待整理项并汇总汇报。';

    final completer = Completer<void>();
    var hadError = false;

    try {
      final stream = harness.send(taskPrompt, temperature: cfg.llmTemperature);
      _sub = stream.listen(
        (event) {
          if (!isAlive) return;
          switch (event) {
            case ThoughtDeltaEvent(:final delta):
              _liveThoughts.write(delta);
              _cachedLiveThoughts = null;
              _notifyLiveStreamThrottled();
            case ContentDeltaEvent(:final delta):
              _liveContent.write(delta);
              _cachedLiveContent = null;
              _notifyLiveStreamThrottled();
            case TurnStartEvent():
              final flushed = _flushLiveBuffers();
              if (flushed) {
                _notifyState(logsChanged: true, liveChanged: true);
              }
            case ToolCallEvent(:final toolCall):
              final flushed = _flushLiveBuffers();
              var argsPreview = '';
              try {
                argsPreview = jsonEncode(toolCall.arguments);
              } catch (_) {
                argsPreview = toolCall.arguments.toString();
              }
              if (argsPreview.length > 360) {
                argsPreview = '${argsPreview.substring(0, 360)}…';
              }
              _status = _host.l10n.organizerStatusCallingTool(toolCall.name);
              _appendLog(
                InboxOrganizerLogEntry(
                  timestamp: DateTime.now(),
                  kind: InboxOrganizerLogKind.toolCall,
                  title: toolCall.name,
                  text: argsPreview,
                ),
                liveChanged: flushed,
              );
            case ToolResultEvent(:final result):
              var text = result.content.trim();
              if (text.length > 600) {
                text = '${text.substring(0, 600)}…';
              }
              if (result.imageBase64 != null &&
                  result.imageBase64!.isNotEmpty) {
                text = '$text\n${_host.l10n.organizerLogVisualImageAttached}';
              }
              _appendLog(
                InboxOrganizerLogEntry(
                  timestamp: DateTime.now(),
                  kind: InboxOrganizerLogKind.toolResult,
                  title: result.isError
                      ? _host.l10n.organizerLogToolResultError
                      : _host.l10n.organizerLogToolResultDone,
                  text: text,
                  isError: result.isError,
                ),
              );
            case UsageEvent(:final usage):
              _host.recordUsage(
                key: 'inbox_org_${DateTime.now().microsecondsSinceEpoch}',
                provider: providerDisplayName,
                model: modelCfg.id,
                usage: usage,
              );
            case RetryEvent(:final attempt, :final maxAttempts, :final reason):
              _appendLog(
                InboxOrganizerLogEntry(
                  timestamp: DateTime.now(),
                  kind: InboxOrganizerLogKind.system,
                  title: _host.l10n.organizerLogRetryTitle(
                    attempt,
                    maxAttempts,
                  ),
                  text: reason,
                ),
              );
            case ErrorEvent(:final error):
              hadError = true;
              final flushed = _flushLiveBuffers();
              _appendLog(
                InboxOrganizerLogEntry(
                  timestamp: DateTime.now(),
                  kind: InboxOrganizerLogKind.error,
                  title: _host.l10n.organizerLogFallbackError,
                  text: error,
                  isError: true,
                ),
                liveChanged: flushed,
              );
            case TurnEndEvent():
            case ThoughtSignatureEvent():
            case ReasoningSnapshotEvent():
            case ResponseTruncatedEvent():
            case CompactionEvent():
              break;
          }
        },
        onError: (Object e) {
          hadError = true;
          final flushed = _flushLiveBuffers();
          _appendLog(
            InboxOrganizerLogEntry(
              timestamp: DateTime.now(),
              kind: InboxOrganizerLogKind.error,
              title: _host.l10n.organizerLogRuntimeErrorTitle,
              text: '$e',
              isError: true,
            ),
            liveChanged: flushed,
          );
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
    } catch (e) {
      hadError = true;
      final flushed = _flushLiveBuffers();
      _appendLog(
        InboxOrganizerLogEntry(
          timestamp: DateTime.now(),
          kind: InboxOrganizerLogKind.error,
          title: _host.l10n.organizerLogStartFailedTitle,
          text: '$e',
          isError: true,
        ),
        liveChanged: flushed,
      );
    } finally {
      final flushed = _flushLiveBuffers();
      await _sub?.cancel();
      _sub = null;
      harness.dispose();
      createdProvider?.close();
      if (identical(_harness, harness)) {
        _harness = null;
      }
      _isOrganizing = false;
      final endL10n = _host.l10n;
      _status = _aborted
          ? endL10n.organizerStatusStopped
          : (hadError
                ? endL10n.organizerStatusEndedWithError
                : endL10n.organizerStatusCompleted);
      _appendLog(
        InboxOrganizerLogEntry(
          timestamp: DateTime.now(),
          kind: InboxOrganizerLogKind.system,
          title: _status,
          text: endL10n.organizerLogFinishSummary(
            _library.inboxItems.length,
            _library.entries.length,
          ),
        ),
        liveChanged: flushed,
      );
      if (isAlive) {
        _library.notifyExternalChange();
      }
      // 后台整理期间暂缓的自动云同步：无论是否已销毁都配对释放抑制计数，存活时合并上传一次
      _library.endAutoSyncSuppression();
    }
  }

  /// 拼装后台整理系统提示词：
  /// 1. 附加系统预设（可选，置顶作为前置身份/内容处理立场/风格框架）；
  /// 2. 内置词库整理规则（始终生效，并显式隔离预设中无关的画板生图/聊天流程）；
  /// 3. 用户自定义整理指令（可选，末尾补充或微调拆解偏好）。
  @visibleForTesting
  static String buildSystemPrompt({
    required Set<String> excludedSet,
    required List<String> allowedCategories,
    required bool autoRerun,
    required AgentPreset? selectedPreset,
    required String customInstructions,
  }) {
    final presetPrompt = selectedPreset?.systemPrompt.trim() ?? '';
    final hasPreset = selectedPreset != null && presetPrompt.isNotEmpty;
    final trimmedCustom = customInstructions.trim();
    final systemPrompt = StringBuffer();

    if (hasPreset) {
      systemPrompt
        ..writeln('【前置系统预设：${selectedPreset.name}】')
        ..writeln(presetPrompt)
        ..writeln()
        ..writeln('---')
        ..writeln();
    }

    systemPrompt
      ..writeln(hasPreset ? '【内置词库整理规则（始终生效）】' : '【内置词库整理规则】')
      ..writeln(
        hasPreset
            ? '你当前正在执行 NovelAI Harness 的独立后台词库整理任务。上方前置系统预设仅用于设定基础身份、内容处理立场与标签风格；请自动忽略其中与画板生图、主对话回复或未开放工具相关的通用流程，并始终严格执行以下内置整理规则（当前仅开放词库整理工具）。'
            : '你是 NovelAI Harness 的后台词库整理助手，运行在独立后台任务中。',
      )
      ..writeln('你的职责是将「词库待整理区」中用户收集的图片和提示词（含主提示词与多角色提示词）拆解、提炼、去重后归档到正式词库。')
      ..writeln('工作流程与核心规范（始终严格遵守，除非下方「用户自定义整理指令」对某项拆解偏好作了明确微调）：')
      ..writeln(
        '1. 调用 prompt_library(action: "list_inbox") 查看待整理清单，再用 read_inbox 逐条读取完整主提示词、角色提示词和图片（若某条目无需看图即可依据提示词准确拆解，也可传 include_image: false 仅读取文本）。',
      )
      ..writeln(
        '2. 【严格查重与宁缺毋滥协议】拆解归档前，先不带 query 按分类盘点正式词库目录（例如 prompt_library(action: "search", category: "角色", limit: 50, include_prompt_preview: true)），一并看清已有条目与现有系列名，再按需用核心特征词检索核对。严禁只凭猜测的单一英文 tag（如 fox girl）搜一次未命中就断定词库里没有——已有角色可能用 fox ears / kitsune 或中文名记录。',
      )
      ..writeln(
        '   - 严禁凑数拆条与重复建条：泛泛的常见基础词（如普通蓝天/室内/站姿/微笑/日常纯色上衣）缺乏复用价值，不要单独建条；如果待整理项中的角色、服装、画风或构图在词库中已有同类条目（即使姿势、表情、光影或措辞略有差异），应直接复用或仅用 update 增量补充标签与细节，绝不重复新建。',
      )
      ..writeln(
        '   - 严禁滥用 allow_duplicate：若 add 触发疑似重复拦截，必须先 get/search(id) 核对原条目，默认选择复用或 update；严禁为了强行入库而套新标题/新系列名并传 allow_duplicate: true。只有确认是同一角色截然不同的独立形态（如完全不同的发型、服饰设定或年龄阶段，且词库中尚无该形态）时，才允许传 allow_duplicate: true。',
      )
      ..writeln(
        excludedSet.isEmpty
            ? '3. 仅将真正有独立复用价值且词库中尚无重复的元素拆分为条目（分类：角色 / 风格 / 服装 / 构图 / 环境 / 特效 / 其他），去掉杂乱质量词、无意义临时词，保留精炼有效的 Danbooru 标签；必要时可在同一条目保留主提示词 + character_prompts。新增或更新条目时，务必在 tags 中补充中英文双语检索词与常见同义别名（例如狐娘角色补充 ["狐娘", "fox girl", "fox ears", "白发"] 等），提升后续检索命中率。若整张待整理图拆不出任何新的高价值条目，可直接说明已与现有词库重复并清理待整理项，无需硬建新条。'
            : '3. 【严格分类限制】用户仅允许拆分以下分类：${allowedCategories.join(' / ')}；严禁为【${excludedSet.join(' / ')}】创建词条，忽略这些维度的标签不要拆出单独条目！仅对允许分类中真正有独立复用价值且无重复的元素去杂提炼，并在 tags 中补充中英文双语检索词与常见同义别名；若拆不出新的高价值条目可直接跳过新建。',
      )
      ..writeln('4. 【克制使用系列（series）与关联（linked_entry），默认留空】：')
      ..writeln(
        '   - 系列（series）默认留空：严禁把同一张原图拆出的「角色 + 服装 + 构图 + 环境」硬打包成系列，也严禁给孤立的单条词条随手发明系列名！仅当满足以下条件之一时才填写 series：① 正式词库中已存在该系列且新条目明确属于它；② 同一角色确有 2 个及以上显著不同的独立形态/设定（如常服形态、礼服形态、不同发型形态）需要归组。',
      )
      ..writeln(
        '   - 关联（linked_entry_ids / linked_entry_titles）默认留空：严禁仅因为来自同一张图就把通用服装（如普通卫衣、水手服、连衣裙）、通用构图、通用环境或通用画风强行关联到角色！仅当某套服装/配饰/专属构图与特定角色存在明确专属绑定时，才保持单向引用，从该服装/构图条目指向对应角色（绝不在角色条目上反向堆叠链接）。',
      )
      ..writeln('5. 新增条目时可传 preview_inbox_id 复用原待整理图作初始预览图。')
      ..writeln(
        autoRerun
            ? '6. 【已开启分离后自动重跑预览图】当同一张原图被拆分成多个不同维度的条目（如角色、服装、构图、环境）时，请为拆出的独立条目依次调用 generate_library_preview 生成各自专属的清晰预览图（服装预览可结合其关联角色穿该服装，构图/环境预览用简洁主体或纯景展示），避免所有条目共用同一张杂乱原图。'
            : '6. 当前未开启自动重跑预览图，直接用 preview_inbox_id 复用原图作为预览图即可。',
      )
      ..writeln(
        '7. 【提示词隔离与简洁汇报】所有拆解后的标签与具体描述仅写入工具参数，回复正文保持简明中性（只汇报新增/更新/跳过了哪些条目、为何跳重、是否重跑了预览图），不复述提示词原文细节；确认处理完毕后，调用 prompt_library(action: "delete_inbox") 清理已整理完毕的待整理项。',
      );

    if (trimmedCustom.isNotEmpty) {
      systemPrompt
        ..writeln()
        ..writeln('【用户自定义整理指令（补充与微调）】')
        ..writeln('以下指令仅用于补充或微调整理偏好；未明确覆盖的内置查重、分类限制、工具流程与清理规则仍继续生效：')
        ..writeln(trimmedCustom);
    }
    return systemPrompt.toString();
  }

  @override
  void dispose() {
    markDisposed();
    _harness?.abort();
    _harness?.dispose();
    _harness = null;
    unawaited(_sub?.cancel());
    _sub = null;
    _logFlushDebounce.dispose();
    _statusVersion.dispose();
    _logsVersion.dispose();
    _liveStreamVersion.dispose();
    super.dispose();
  }
}

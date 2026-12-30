import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:novelai_harness/core/harness/context_memory.dart';
import 'package:novelai_harness/core/harness/harness_input_queue.dart';
import 'package:novelai_harness/core/harness/harness_mid_conversation_anchor.dart';
import 'package:novelai_harness/core/harness/harness_prompt_builder.dart';
import 'package:novelai_harness/core/harness/harness_tool_executor.dart';
import 'package:novelai_harness/core/harness/harness_turn_streamer.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

export 'package:novelai_harness/core/harness/harness_input_queue.dart'
    show QueuedAgentInput;

part 'agent_context.dart';
part 'agent_compaction.dart';
part 'agent_harness_context_helpers.dart';

/// 上下文自动压缩 (参考 pi 的 compaction 设计)：
/// - 触发：估算 Token 超过 (模型上下文窗口 - 预留) 时自动触发，逐轮检测；
/// - 切点：从最新消息向前回溯累计估算 Token，保留近期窗口 (keepRecent)，
///   更早的消息交给当前 LLM 生成结构化摘要后从请求上下文移出；
/// - 原始消息仍完整保留在 UI 消息流与会话落盘中 (仅 LLM 请求不再携带)。
class AgentHarness {
  final ToolRegistry tools;
  final SkillRegistry? skillRegistry;
  LlmProvider? provider;
  AgentPreset? _currentPreset;

  /// 单次对话 (send 调用) 内允许的最大工具链式调用轮数。
  int maxTurns;

  /// 单轮流式请求的总尝试上限 (含首次，瞬态错误指数退避重试 + 空响应保护共用此预算)
  int maxRetryAttempts;

  /// 瞬态重试的基础退避时长，按 2^n 指数增长 (1s / 2s / 4s...)，测试可注入 Duration.zero
  Duration retryBaseDelay;

  /// 服务端 `retry-after` 与指数退避的最大等待上限
  Duration maxRetryDelay;

  /// 「持续重试」模式下的指数退避最大等待上限（低上限避免越等越慢；为空时采用默认 10s，并兼容热重载存量实例）
  Duration? unlimitedMaxRetryDelay;
  final math.Random _retryRandom;

  // ---------------- 上下文压缩配置 ----------------
  bool compactionEnabled = true;
  bool backgroundCompactionEnabled = true;
  bool persistentImages = false;
  int retainedHistoryImages = 0;
  int? maxActiveToolImagesPerSend = 4;
  LlmProvider? compactionProvider;
  int compactionModelWindowTokens = 128000;
  Duration compactionTimeout = const Duration(minutes: 2);
  final ContextMemory memory = ContextMemory();
  void Function()? onContextChanged;
  void Function()? onMessagesUpdated;
  void Function()? onRunStarted;
  void Function()? onRunEnded;
  void Function(TokenUsage usage, String model)? onCompactionUsage;
  Future<CompactionEvent?>? _pendingCompaction;
  bool _pendingCompactionForced = false;
  _HarnessRun? _compactionRun;
  int _contextRevision = 0;
  int _replySequence = 0;
  int _usageFloor = 0;
  String? _compactionError;
  int _lastBackgroundSize = -1;
  _ContextUsageCache? _cachedContextUsage;

  int contextWindowTokens = 128000;
  int compactionReserveTokens = 16384;
  int compactionKeepRecentTokens = 20000;

  AgentPreset get currentPreset => _currentPreset ?? BuiltinPresets.v5Architect;
  set currentPreset(AgentPreset preset) => _currentPreset = preset;

  /// 供应商标识 (如 'deepseek')，仅用于会话记录元数据
  String? providerLabel;

  /// 会话记录器 (按 Pi 会话格式落盘，可为空)
  final SessionRecorder? recorder;

  final List<AgentMessage> _messages = [];
  late final List<AgentMessage> _messagesView = UnmodifiableListView(_messages);
  int _sendEpoch = 0;
  int _messageListEpoch = 0;
  _HarnessRun? _activeRun;

  /// 中断等待中的模型流、退避和工具结果；已发出的外部副作用不能撤回。
  void abort() => _activeRun?.cancel();

  final HarnessInputQueue _inputQueue = HarnessInputQueue();

  bool get isRunning => _activeRun != null;
  int get steeringQueueLength => _inputQueue.steeringLength;
  int get followUpQueueLength => _inputQueue.followUpLength;
  List<QueuedAgentInput> get queuedSteeringInputs => _inputQueue.steeringItems;
  List<QueuedAgentInput> get queuedFollowUpInputs => _inputQueue.followUpItems;

  void enqueueSteering(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
  }) {
    if (_inputQueue.enqueueSteering(
      text,
      images: images,
      files: files,
      llmContext: llmContext,
    )) {
      onContextChanged?.call();
    }
  }

  void enqueueFollowUp(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
  }) {
    if (_inputQueue.enqueueFollowUp(
      text,
      images: images,
      files: files,
      llmContext: llmContext,
    )) {
      onContextChanged?.call();
    }
  }

  bool promoteFollowUpToSteering(String id) {
    final promoted = _inputQueue.promoteFollowUpToSteering(id);
    if (promoted) onContextChanged?.call();
    return promoted;
  }

  bool removeQueuedInput(String id) {
    final removed = _inputQueue.remove(id);
    if (removed) onContextChanged?.call();
    return removed;
  }

  String? _compactionSummary;
  String? _compactedMemorySnapshot;
  final Set<String> _collapsedImageMessageIds = {};
  int _contextStartIndex = 0;

  // ---------------- Interactions API 中段 system_input 缓存锚点 ----------------
  final HarnessMidConversationAnchor _anchor = HarnessMidConversationAnchor();

  AgentHarness({
    required this.tools,
    this.skillRegistry,
    this.provider,
    this.providerLabel,
    this.recorder,
    AgentPreset? initialPreset,
    this.maxTurns = 30,
    this.maxRetryAttempts = 3,
    this.retryBaseDelay = const Duration(seconds: 1),
    this.maxRetryDelay = const Duration(seconds: 60),
    this.unlimitedMaxRetryDelay =
        HarnessRetryConfig.defaultUnlimitedMaxRetryDelay,
    math.Random? retryRandom,
  }) : _currentPreset = initialPreset ?? BuiltinPresets.v5Architect,
       _retryRandom = retryRandom ?? math.Random();

  List<AgentMessage> get messages => _messagesView;
  bool get isCompacted => _compactionSummary != null;
  String? get compactionSummary => _compactionSummary;

  static String stripReplyMarkers(String text) => ReplyMarker.strip(text);

  static const String _kCollapsedImagePlaceholder =
      '[图片附件已折叠: 图片数据已在当时的轮次展示过，此处不再重复发送。'
      '如需再次查看画板图片，请调用 view_canvas_image 工具]';

  bool compactToolSurface = false;

  static const Set<String> defaultPrimaryToolNames =
      HarnessPromptBuilder.defaultPrimaryToolNames;

  Set<String>? _activeAllowedToolNames;

  bool isToolExecutionAllowed(String toolName) {
    if (!currentPreset.isToolEnabled(toolName)) return false;
    final active = _activeAllowedToolNames;
    if (active != null && !active.contains(toolName)) return false;
    return true;
  }

  bool get isRunCancelled => _activeRun?.isCancelled ?? false;

  void setPreset(AgentPreset preset) {
    currentPreset = preset;
    memoryChanged();
  }

  List<AgentTool> _enabledToolsForPreset(AgentPreset preset) =>
      tools.getAll().where((tool) => preset.isToolEnabled(tool.name)).toList();

  bool _shouldUseCompactToolSurface(List<AgentTool> enabledTools) =>
      HarnessPromptBuilder.shouldUseCompactToolSurface(
        compactToolSurface: compactToolSurface,
        enabledTools: enabledTools,
        primaryToolNames: defaultPrimaryToolNames,
      );

  bool get supportsMidConversationSystemInput => switch (provider) {
    LlmMidConversationCapable(:final supportsMidConversationSystemInput) =>
      supportsMidConversationSystemInput,
    _ => false,
  };

  Set<String> get mountedSecondaryToolNames =>
      Set.unmodifiable(_anchor.mountedSecondaryToolNames);

  List<String> mountSecondaryTools(Iterable<String> toolNames) {
    if (!supportsMidConversationSystemInput || !compactToolSurface) {
      return const [];
    }
    return _anchor.mountSecondaryTools(
      toolNames,
      isKnownTool: (name) {
        if (defaultPrimaryToolNames.contains(name)) return false;
        if (!isToolExecutionAllowed(name)) return false;
        final tool = tools.get(name);
        return tool != null && tool.usesCompactSurface;
      },
    );
  }

  String? get _currentProviderAnchorKey {
    final p = provider;
    if (p == null) return null;
    return '${p.runtimeType}:${p.modelId.trim().toLowerCase()}';
  }

  List<AgentTool> _resolveProviderTools(List<AgentTool> enabledTools) =>
      HarnessPromptBuilder.resolveProviderTools(
        useCompactToolSurface: _shouldUseCompactToolSurface(enabledTools),
        enabledTools: enabledTools,
        primaryToolNames: defaultPrimaryToolNames,
        mountedSecondaryToolNames: _anchor.mountedSecondaryToolNames,
      );

  String buildSystemPrompt(AgentPreset preset) {
    final enabledTools = _enabledToolsForPreset(preset);
    return HarnessPromptBuilder.buildSystemPrompt(
      preset: preset,
      skillRegistry: skillRegistry,
      enabledTools: enabledTools,
      useCompactToolSurface: _shouldUseCompactToolSurface(enabledTools),
      primaryToolNames: defaultPrimaryToolNames,
    );
  }

  /// 发送用户消息并启动 Agent 循环流
  Stream<HarnessEvent> send(
    String userText, {
    double temperature = 0.7,
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
    bool retryUntilSuccess = false,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    final hasFiles = files != null && files.isNotEmpty;
    if (userText.trim().isEmpty && !hasImages && !hasFiles) {
      return const Stream.empty();
    }
    if (_activeRun != null) throw StateError('Agent 已在运行');
    final run = _HarnessRun();
    _activeRun = run;
    onRunStarted?.call();
    return _send(
      userText,
      temperature: temperature,
      images: images,
      files: files,
      llmContext: llmContext,
      retryUntilSuccess: retryUntilSuccess,
      run: run,
    );
  }

  /// 基于当前末尾已存在的对话上下文直接重试模型请求（不重复追加用户消息）。
  /// 适用于本轮请求或工具调用后的模型回复失败时快速重试，或以 [retryUntilSuccess] 持续重试直到成功/取消。
  Stream<HarnessEvent> retryLastTurn({
    double temperature = 0.7,
    bool retryUntilSuccess = false,
  }) {
    if (_messages.isEmpty) return const Stream.empty();
    if (_activeRun != null) throw StateError('Agent 已在运行');
    final run = _HarnessRun();
    _activeRun = run;
    onRunStarted?.call();
    return _retryLastTurn(
      temperature: temperature,
      retryUntilSuccess: retryUntilSuccess,
      run: run,
    );
  }

  /// 跳过当前重试退避等待，立即发起下一次请求尝试
  void skipRetryDelay() {
    _activeRun?.skipRetryDelay();
  }

  void _recordMessage(AgentMessage msg, {String? provider, String? model}) {
    final rec = recorder;
    if (rec == null) return;
    final hasInlineImages =
        ((msg.role == AgentRole.user || msg.role == AgentRole.tool) &&
            msg.images.any((i) => i.hasInlineBase64)) ||
        (msg.role == AgentRole.tool && msg.hasInlineImageBase64);
    if (!hasInlineImages) {
      rec.recordMessage(msg, provider: provider, model: model);
      return;
    }
    final epoch = _messageListEpoch;
    rec.recordMessage(
      msg,
      provider: provider,
      model: model,
      onAttachmentsExternalized: (externalized) {
        _applyExternalizedAttachments(
          expectedEpoch: epoch,
          messageId: msg.id,
          externalized: externalized,
        );
      },
    );
  }

  void _applyExternalizedAttachments({
    required int expectedEpoch,
    required String messageId,
    required ExternalizedMessageAttachments externalized,
  }) {
    if (expectedEpoch != _messageListEpoch || externalized.isEmpty) return;
    var idx = -1;
    for (var i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].id == messageId) {
        idx = i;
        break;
      }
    }
    if (idx < 0) return;

    final existing = _messages[idx];
    var replaced = false;

    if (existing.role == AgentRole.user &&
        externalized.userImagePaths.isNotEmpty &&
        existing.images.isNotEmpty) {
      final updatedImages = List<AgentMessageImage>.of(existing.images);
      for (final entry in externalized.userImagePaths.entries) {
        final imgIdx = entry.key;
        final path = entry.value;
        if (imgIdx < 0 || imgIdx >= updatedImages.length || path.isEmpty) {
          continue;
        }
        final current = updatedImages[imgIdx];
        if (!current.hasInlineBase64 && current.filePath == path) continue;
        current.evictCachedBytes();
        updatedImages[imgIdx] = AgentMessageImage(
          base64: '',
          mimeType: current.mimeType,
          filePath: path,
          fileName: current.fileName,
          caption: current.caption,
          mediaKind: current.mediaKind,
          displayInChat: current.displayInChat,
          sendImageToLlm: current.sendImageToLlm,
        );
        replaced = true;
      }
      if (replaced) {
        _messages[idx] = existing.copyWith(images: updatedImages);
      }
    } else if (existing.role == AgentRole.tool) {
      var updated = existing;
      final toolPath = externalized.toolImagePath;
      if (toolPath != null &&
          toolPath.isNotEmpty &&
          (updated.hasInlineImageBase64 || updated.imageFilePath != toolPath)) {
        updated.evictCachedImageBytes();
        updated = updated.copyWith(
          clearImageBase64: true,
          imageFilePath: toolPath,
        );
        replaced = true;
      }
      if (externalized.userImagePaths.isNotEmpty && updated.images.isNotEmpty) {
        final updatedImages = List<AgentMessageImage>.of(updated.images);
        var imagesChanged = false;
        for (final entry in externalized.userImagePaths.entries) {
          final imgIdx = entry.key;
          final path = entry.value;
          if (imgIdx < 0 || imgIdx >= updatedImages.length || path.isEmpty) {
            continue;
          }
          final current = updatedImages[imgIdx];
          if (!current.hasInlineBase64 && current.filePath == path) continue;
          current.evictCachedBytes();
          updatedImages[imgIdx] = AgentMessageImage(
            base64: '',
            mimeType: current.mimeType,
            filePath: path,
            fileName: current.fileName,
            caption: current.caption,
            mediaKind: current.mediaKind,
            displayInChat: current.displayInChat,
            sendImageToLlm: current.sendImageToLlm,
          );
          imagesChanged = true;
        }
        if (imagesChanged) {
          updated = updated.copyWith(images: updatedImages);
          replaced = true;
        }
      }
      if (replaced) {
        _messages[idx] = updated;
      }
    }

    if (replaced) {
      onMessagesUpdated?.call();
    }
  }

  String _appendUserMessage(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
  }) {
    _sendEpoch++;
    final msgId = 'user_${DateTime.now().microsecondsSinceEpoch}_$_sendEpoch';
    final trimmedCtx = llmContext?.trim();
    final msg = AgentMessage(
      id: msgId,
      role: AgentRole.user,
      content: text.trim(),
      images: images ?? const [],
      files: files ?? const [],
      llmContext: trimmedCtx != null && trimmedCtx.isNotEmpty
          ? trimmedCtx
          : null,
      imageEpoch: _sendEpoch,
    );
    _messages.add(msg);
    _recordMessage(msg);
    return msgId;
  }

  String? _drainSteeringQueue() {
    String? lastMsgId;
    for (final input in _inputQueue.drainSteering()) {
      lastMsgId = _appendUserMessage(
        input.text,
        images: input.images,
        files: input.files,
        llmContext: input.llmContext,
      );
    }
    return lastMsgId;
  }

  Stream<HarnessEvent> _send(
    String userText, {
    required double temperature,
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
    required bool retryUntilSuccess,
    required _HarnessRun run,
  }) async* {
    final userMsgId = _appendUserMessage(
      userText,
      images: images,
      files: files,
      llmContext: llmContext,
    );
    yield* _runAssistantLoop(
      anchorUserMsgId: userMsgId,
      temperature: temperature,
      retryUntilSuccess: retryUntilSuccess,
      run: run,
    );
  }

  Stream<HarnessEvent> _retryLastTurn({
    required double temperature,
    required bool retryUntilSuccess,
    required _HarnessRun run,
  }) async* {
    String? anchorUserMsgId;
    for (var i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].role == AgentRole.user) {
        anchorUserMsgId = _messages[i].id;
        break;
      }
    }
    yield* _runAssistantLoop(
      anchorUserMsgId: anchorUserMsgId ?? _messages.last.id,
      temperature: temperature,
      retryUntilSuccess: retryUntilSuccess,
      run: run,
    );
  }

  Stream<HarnessEvent> _runAssistantLoop({
    required String anchorUserMsgId,
    required double temperature,
    required bool retryUntilSuccess,
    required _HarnessRun run,
  }) async* {
    try {
      if (provider == null) {
        yield const ErrorEvent(
          '未配置 LLM 提供商，请在设置中配置 API Key。',
          code: HarnessErrorCode.providerNotConfigured,
        );
        return;
      }

      final liveSystemPrompt = buildSystemPrompt(currentPreset);
      final enabledTools = _enabledToolsForPreset(currentPreset);
      final liveActiveTools = _resolveProviderTools(enabledTools);
      final useMidConv = supportsMidConversationSystemInput;
      final anchor = _anchor.resolveTurnAnchor(
        userMsgId: anchorUserMsgId,
        liveSystemPrompt: liveSystemPrompt,
        liveActiveTools: liveActiveTools,
        useMidConv: useMidConv,
        providerAnchorKey: _currentProviderAnchorKey,
      );
      var systemPrompt = anchor.systemPrompt;
      var activeTools = anchor.activeTools;
      final allowedToolNames = enabledTools.map((tool) => tool.name).toSet();
      _activeAllowedToolNames = allowedToolNames;

      void reanchorForUserBoundary(String userMsgId) {
        final refreshed = _anchor.resolveTurnAnchor(
          userMsgId: userMsgId,
          liveSystemPrompt: buildSystemPrompt(currentPreset),
          liveActiveTools: _resolveProviderTools(enabledTools),
          useMidConv: useMidConv,
          providerAnchorKey: _currentProviderAnchorKey,
        );
        systemPrompt = refreshed.systemPrompt;
        activeTools = refreshed.activeTools;
      }

      var overflowRecoveryAttempted = false;
      var completedToolTurns = 0;
      var wrapUpMode = false;

      while (!run.isCancelled) {
        while (!run.isCancelled) {
          // 提前后台压缩；临近硬阈值才等待，避免超窗盲发。
          final compactionCheck = await _prepareTurnCompaction(
            systemPrompt,
            run,
          );
          if (compactionCheck.event != null) yield compactionCheck.event!;
          if (compactionCheck.abort || run.isCancelled) return;
          onContextChanged?.call();

          final toolsForTurn = wrapUpMode ? const <AgentTool>[] : activeTools;
          final outcome = HarnessTurnAttemptOutcome(
            overflowRecoveryAttempted: overflowRecoveryAttempted,
          );
          yield* HarnessTurnStreamer.runTurnWithRetry(
            request: HarnessTurnRequest(
              provider: provider!,
              buildRequestMessages: () => _buildRequestMessages(
                systemPrompt,
                includeTurnDeltas: useMidConv,
              ),
              activeTools: activeTools,
              toolsForTurn: toolsForTurn,
              wrapUpMode: wrapUpMode,
              useMidConv: useMidConv,
              temperature: temperature,
              promptCacheKey: recorder?.sessionId,
              providerLabel: providerLabel,
              sendEpoch: _sendEpoch,
              nextReplySequence: () => ++_replySequence,
            ),
            retryConfig: HarnessRetryConfig(
              maxRetryAttempts: maxRetryAttempts,
              retryBaseDelay: retryBaseDelay,
              maxRetryDelay: maxRetryDelay,
              unlimitedMaxRetryDelay:
                  unlimitedMaxRetryDelay ??
                  HarnessRetryConfig.defaultUnlimitedMaxRetryDelay,
              random: _retryRandom,
              compactionEnabled: compactionEnabled,
              contextWindowTokens: contextWindowTokens,
              retryUntilSuccess: retryUntilSuccess,
            ),
            isCancelled: () => run.isCancelled,
            wrapCancellable: run.events,
            waitCancellable: run.wait,
            waitRetryDelay: run.waitRetryDelay,
            forceCompact: () => compactContext(force: true),
            onCancelledPartial: (partial) {
              _messages.add(partial);
              recorder?.recordMessage(partial);
            },
            outcome: outcome,
          );
          overflowRecoveryAttempted = outcome.overflowRecoveryAttempted;
          if (run.isCancelled) return;

          final assistantMsg = outcome.assistantMessage;
          final truncatedReason = outcome.truncatedReason;
          if (assistantMsg == null) return;

          _messages.add(assistantMsg);
          recorder?.recordMessage(
            assistantMsg,
            provider: providerLabel,
            model: provider?.modelId,
          );
          onContextChanged?.call();

          final toolCalls = assistantMsg.toolCalls ?? const <ToolCall>[];
          if (toolCalls.isEmpty || wrapUpMode) {
            yield TurnEndEvent(assistantMsg);
            if (_inputQueue.hasSteering) {
              final drainedUserId = _drainSteeringQueue();
              if (drainedUserId != null) {
                reanchorForUserBoundary(drainedUserId);
              }
              onContextChanged?.call();
              continue;
            }
            break;
          }

          final mountedCountBefore = _anchor.mountedSecondaryToolNames.length;
          yield* HarnessToolExecutor.executeBatch(
            toolCalls: toolCalls,
            truncatedReason: truncatedReason,
            tools: tools,
            allowedToolNames: allowedToolNames,
            getCurrentPreset: () => currentPreset,
            sendEpoch: _sendEpoch,
            isCancelled: () => run.isCancelled,
            waitCancellable: run.wait,
            onToolMessage: (toolMsg) {
              _messages.add(toolMsg);
              _recordMessage(toolMsg);
            },
          );
          if (run.isCancelled) return;

          completedToolTurns++;
          if (_inputQueue.hasSteering) {
            final drainedUserId = _drainSteeringQueue();
            if (drainedUserId != null) {
              reanchorForUserBoundary(drainedUserId);
            }
            onContextChanged?.call();
          } else if (_anchor.mountedSecondaryToolNames.length !=
              mountedCountBefore) {
            activeTools = _anchor.promoteMidLoopTools(
              _resolveProviderTools(enabledTools),
              useMidConv: useMidConv,
            );
          }

          if (completedToolTurns >= maxTurns) {
            final nudgeMsg = AgentMessage(
              id: 'limit_${DateTime.now().millisecondsSinceEpoch}',
              role: AgentRole.user,
              content:
                  '已达到本轮对话的最大工具调用轮数上限 ($maxTurns 轮)。'
                  '请立即基于已获得的信息给出最终回答，不要再调用任何工具。',
              imageEpoch: _sendEpoch,
            );
            _messages.add(nudgeMsg);
            recorder?.recordMessage(nudgeMsg);
            wrapUpMode = true;
          }
        }

        if (run.isCancelled) return;
        final nextFollowUp = _inputQueue.takeNextFollowUp();
        if (nextFollowUp != null) {
          final followUpMsgId = _appendUserMessage(
            nextFollowUp.text,
            images: nextFollowUp.images,
            files: nextFollowUp.files,
            llmContext: nextFollowUp.llmContext,
          );
          reanchorForUserBoundary(followUpMsgId);
          completedToolTurns = 0;
          wrapUpMode = false;
          onContextChanged?.call();
          continue;
        }
        break;
      }
    } finally {
      _inputQueue.clear();
      _activeAllowedToolNames = null;
      run.cancel();
      if (identical(_activeRun, run)) {
        _activeRun = null;
        onRunEnded?.call();
      }
      onContextChanged?.call();
    }
  }

  static int _estimateTextTokens(String text) =>
      HarnessPromptBuilder.estimateTextTokens(text);

  AgentMessage addSystemInstruction(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('系统指令不能为空');
    }
    final msg = AgentMessage(
      id: 'sys_user_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentRole.system,
      content: trimmed,
      imageEpoch: _sendEpoch,
    );
    _messages.add(msg);
    recorder?.recordMessage(msg);
    _invalidateCompaction();
    onContextChanged?.call();
    return msg;
  }

  List<AgentMessage> get activeUserSystemInstructions => _messages
      .skip(_contextStartIndex)
      .where((m) => m.isUserSystemInstruction)
      .toList(growable: false);

  void addInfoMessage(String text) {
    final msg = AgentMessage(
      id: 'info_${DateTime.now().microsecondsSinceEpoch}',
      replyNumber: ++_replySequence,
      role: AgentRole.assistant,
      content: text,
      imageEpoch: _sendEpoch,
    );
    _messages.add(msg);
    recorder?.recordMessage(msg, provider: 'harness');
  }

  void restoreMessages(List<AgentMessage> messages) {
    _messageListEpoch++;
    _messages.addAll(messages);
    _resetCompaction();
    _restoreReplyNumbers();
  }

  void _evictMessageImageCaches(
    Iterable<AgentMessage> removed, {
    Iterable<AgentMessage> retained = const [],
  }) {
    final retainedMessages = Set<AgentMessage>.identity()..addAll(retained);
    final retainedImages = Set<AgentMessageImage>.identity();
    final retainedFilePaths = <String>{};
    for (final msg in retained) {
      final toolPath = msg.imageFilePath;
      if (toolPath != null && toolPath.isNotEmpty) {
        retainedFilePaths.add(toolPath);
      }
      for (final img in msg.images) {
        retainedImages.add(img);
        final path = img.filePath;
        if (path != null && path.isNotEmpty) {
          retainedFilePaths.add(path);
        }
      }
    }
    for (final msg in removed) {
      if (!retainedMessages.contains(msg)) {
        final toolPath = msg.imageFilePath;
        if (toolPath == null || !retainedFilePaths.contains(toolPath)) {
          msg.evictCachedImageBytes();
        }
      }
      for (final img in msg.images) {
        if (retainedImages.contains(img)) continue;
        final path = img.filePath;
        if (path != null && retainedFilePaths.contains(path)) continue;
        img.evictCachedBytes();
      }
    }
  }

  void setMessages(List<AgentMessage> messages) {
    _messageListEpoch++;
    _evictMessageImageCaches(_messages, retained: messages);
    _messages.clear();
    _messages.addAll(messages);
    _resetCompaction();
    _restoreReplyNumbers();
  }

  bool rewindToMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return false;
    _truncateKeeping(idx + 1);
    return true;
  }

  AgentMessage? rewindBeforeMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return null;
    final target = _messages[idx];
    _truncateKeeping(idx);
    return target;
  }

  void _truncateKeeping(int keepCount) {
    _messageListEpoch++;
    _invalidateCompaction();
    final sequence = _replySequence;
    if (keepCount < _messages.length) {
      final removed = _messages.sublist(keepCount);
      _messages.removeRange(keepCount, _messages.length);
      _evictMessageImageCaches(removed, retained: _messages);
    }
    recorder?.rewindToMessageCount(keepCount);
    final keptIds = {for (final m in _messages) m.id};
    _collapsedImageMessageIds.retainAll(keptIds);
    // 在 onContextChanged 重新保存之前恢复共同前缀，避免把旧分支的笔记带入新版本。
    if (recorder case final SessionCheckpointReader reader) {
      final checkpoint = reader.loadContextState();
      _resetCompaction();
      restoreContextState(checkpoint);
    } else if (keepCount <= _contextStartIndex) {
      _resetCompaction();
    } else {
      _anchor.resetIfAnyDeltaDropped(keptIds);
    }
    _replySequence = sequence;
    _usageFloor = _messages.length;
    onContextChanged?.call();
  }

  void clearMessages() {
    _messageListEpoch++;
    _evictMessageImageCaches(_messages);
    _messages.clear();
    _resetCompaction();
    recorder?.startNewSession();
  }

  void _resetCompaction() {
    _invalidateCompaction();
    _anchor.reset(clearMountedTools: true);
    memory.clear();
    _collapsedImageMessageIds.clear();
    _inputQueue.clear();
    _replySequence = 0;
    _usageFloor = _messages.length;
    _compactionError = null;
    _compactionSummary = null;
    _compactedMemorySnapshot = null;
    _contextStartIndex = 0;
  }
}

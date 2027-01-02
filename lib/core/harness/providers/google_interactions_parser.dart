part of 'google_interactions_provider.dart';

extension _GoogleInteractionsParserExt on GoogleInteractionsProvider {
  Stream<HarnessEvent> _parseStreamOrJsonResponse(
    http.StreamedResponse response, {
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> tools,
    required Completer<void> abortTrigger,
  }) async* {
    final ctx = _InteractionsParseContext(
      promptParser: promptToolUse ? PromptToolStreamParser(tools) : null,
    );

    try {
      await for (final frame in ProviderHttpTransport.readSseOrPreludeFrames(
        response,
        streamIdleTimeout: streamIdleTimeout,
        resetEventAfterData: false,
        stopOnDone: false,
        treatEventLineAsSse: false,
      )) {
        switch (frame) {
          case final SseJsonFrame sseFrame:
            final json = sseFrame.json;
            final eventType =
                (json['event_type'] as String?) ??
                (json['event'] as String?) ??
                (json['type'] as String?) ??
                sseFrame.eventType ??
                '';

            yield* _dispatchSseEvent(eventType, json, ctx);
            if (ctx.aborted) {
              if (ctx.emitUsageOnAbort && ctx.latestUsage != null) {
                yield UsageEvent(ctx.latestUsage!);
              }
              return;
            }
          case SseDoneFrame():
            continue;
          case final NonSsePreludeFrame prelude:
            yield* _handleNonSseJsonFallback(prelude.rawText, ctx);
            if (ctx.aborted) {
              if (ctx.emitUsageOnAbort && ctx.latestUsage != null) {
                yield UsageEvent(ctx.latestUsage!);
              }
              return;
            }
        }
      }

      yield* _finalizeParsedStream(
        ctx,
        normalizedMessages: normalizedMessages,
        tools: tools,
      );
    } on FormatException catch (e) {
      yield ErrorEvent('工具调用格式错误: ${e.message}');
    } catch (e) {
      if (e is TimeoutException && !abortTrigger.isCompleted) {
        abortTrigger.complete();
      }
      yield ErrorEvent('解析流式数据异常: $e', transient: true);
    }

    if (ctx.latestUsage != null) {
      yield UsageEvent(ctx.latestUsage!);
    }
  }

  Stream<HarnessEvent> _dispatchSseEvent(
    String eventType,
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) async* {
    if (eventType == 'error' ||
        eventType == 'interaction.failed' ||
        json['error'] is Map) {
      yield _buildSseErrorEvent(json);
      ctx.aborted = true;
      return;
    }

    _extractUsageIfPresent(json, ctx);

    if (eventType == 'step.start' || eventType == 'content.start') {
      yield* _handleStepStart(json, ctx);
      return;
    }
    if (eventType == 'step.delta' || eventType == 'content.delta') {
      yield* _handleStepDelta(json, ctx);
      return;
    }
    if (eventType == 'step.stop' || eventType == 'content.stop') {
      _handleStepStop(json, ctx);
      return;
    }
    if (eventType == 'interaction.completed' ||
        eventType == 'interaction.complete' ||
        json['interaction'] is Map) {
      yield* _handleInteractionCompleted(json, ctx);
    }
  }

  ErrorEvent _buildSseErrorEvent(Map<String, dynamic> json) {
    final interactionMap = GoogleInteractionsProvider._asMap(
      json['interaction'],
    );
    final errObj = json['error'] ?? interactionMap?['error'];
    final msg =
        GoogleInteractionsProvider._formatErrorObject(errObj) ??
        'Interactions API 流式请求失败';
    final codeStr = errObj is Map ? '${errObj['code'] ?? ''}' : '';
    final transient =
        codeStr == '429' ||
        codeStr == '500' ||
        codeStr == '503' ||
        msg.toLowerCase().contains('overloaded') ||
        msg.toLowerCase().contains('rate limit');
    return ErrorEvent(msg, transient: transient);
  }

  void _extractUsageIfPresent(
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) {
    final usageMap =
        GoogleInteractionsProvider._asMap(json['usage']) ??
        GoogleInteractionsProvider._asMap(
          GoogleInteractionsProvider._asMap(json['interaction'])?['usage'],
        ) ??
        GoogleInteractionsProvider._asMap(
          GoogleInteractionsProvider._asMap(json['metadata'])?['total_usage'],
        );
    if (usageMap != null) {
      ctx.latestUsage = parseInteractionsUsage(usageMap);
    }
  }

  Stream<HarnessEvent> _handleStepStart(
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) async* {
    final index = ctx.resolveStepIndex(json, allocate: true);
    ctx.lastActiveStepIndex = index;
    final stepMap =
        GoogleInteractionsProvider._asMap(json['step']) ??
        GoogleInteractionsProvider._asMap(json['content']);
    final stepType = stepMap?['type'] as String? ?? '';
    final state = ctx.stepStates.putIfAbsent(
      index,
      () => _InteractionStepState(index: index, type: stepType),
    );
    if (stepType.isNotEmpty) state.type = stepType;
    if (stepMap == null) return;

    final sig = stepMap['signature'] as String?;
    if (sig != null && sig.isNotEmpty) {
      state.signature = sig;
      ctx.latestThoughtSignature = sig;
      yield ThoughtSignatureEvent(sig);
    }

    if (state.type == 'thought') {
      final summaryText =
          GoogleInteractionsProvider._extractBlocksText(stepMap['summary']) ??
          GoogleInteractionsProvider._extractBlocksText(stepMap['content']) ??
          (stepMap['text'] as String? ?? '');
      if (summaryText.isNotEmpty) {
        ctx.emittedThoughts = true;
        yield ThoughtDeltaEvent(summaryText);
      }
    } else if (state.type == 'model_output' || state.type == 'text') {
      final text =
          GoogleInteractionsProvider._extractBlocksText(stepMap['content']) ??
          (stepMap['text'] as String? ?? '');
      for (final evt in ctx.emitContentText(text)) {
        yield evt;
      }
    } else if (state.type == 'function_call') {
      state.absorbFunctionCallMap(stepMap);
    }
  }

  Stream<HarnessEvent> _handleStepDelta(
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) async* {
    final delta = GoogleInteractionsProvider._asMap(json['delta']);
    if (delta == null) return;
    final deltaType = delta['type'] as String? ?? '';
    final isFunctionDelta =
        deltaType == 'function_call' ||
        deltaType == 'arguments_delta' ||
        deltaType == 'arguments' ||
        delta.containsKey('name') ||
        delta.containsKey('arguments') ||
        delta.containsKey('arguments_delta') ||
        delta.containsKey('partial_arguments');
    final index = ctx.resolveStepIndex(
      json,
      isFunctionDelta: isFunctionDelta,
      delta: delta,
    );
    ctx.lastActiveStepIndex = index;
    final state = ctx.stepStates.putIfAbsent(
      index,
      () => _InteractionStepState(index: index, type: deltaType),
    );

    switch (deltaType) {
      case 'thought_signature':
        final sig = delta['signature'] as String?;
        if (sig != null && sig.isNotEmpty) {
          state.signature = sig;
          ctx.latestThoughtSignature = sig;
          yield ThoughtSignatureEvent(sig);
        }

      case 'thought_summary' || 'thought':
        final sig = delta['signature'] as String?;
        if (sig != null && sig.isNotEmpty) {
          state.signature = sig;
          ctx.latestThoughtSignature = sig;
          yield ThoughtSignatureEvent(sig);
        }
        final thoughtText =
            GoogleInteractionsProvider._extractThoughtDeltaText(delta) ??
            (delta['text'] as String? ?? '');
        if (thoughtText.isNotEmpty) {
          ctx.emittedThoughts = true;
          yield ThoughtDeltaEvent(thoughtText);
        }

      case 'text':
        final text =
            (delta['text'] as String?) ??
            GoogleInteractionsProvider._extractBlocksText(delta['content']) ??
            '';
        if (state.type == 'thought') {
          if (text.isNotEmpty) {
            ctx.emittedThoughts = true;
            yield ThoughtDeltaEvent(text);
          }
        } else {
          for (final evt in ctx.emitContentText(text)) {
            yield evt;
          }
        }

      case 'function_call' || 'arguments_delta' || 'arguments':
        state.type = 'function_call';
        state.absorbFunctionCallDelta(delta);

      default:
        final sig = delta['signature'] as String?;
        if (sig != null && sig.isNotEmpty) {
          state.signature = sig;
          ctx.latestThoughtSignature = sig;
          yield ThoughtSignatureEvent(sig);
        }
        if (delta.containsKey('name') ||
            delta.containsKey('arguments') ||
            delta.containsKey('arguments_delta') ||
            delta.containsKey('partial_arguments') ||
            state.type == 'function_call') {
          state.type = 'function_call';
          state.absorbFunctionCallDelta(delta);
        } else if (state.type == 'thought') {
          final thoughtText =
              GoogleInteractionsProvider._extractThoughtDeltaText(delta);
          if (thoughtText != null && thoughtText.isNotEmpty) {
            ctx.emittedThoughts = true;
            yield ThoughtDeltaEvent(thoughtText);
          }
        } else {
          final text =
              (delta['text'] as String?) ??
              GoogleInteractionsProvider._extractBlocksText(delta['content']);
          if (text != null && text.isNotEmpty) {
            for (final evt in ctx.emitContentText(text)) {
              yield evt;
            }
          }
        }
    }
  }

  void _handleStepStop(
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) {
    final index = ctx.resolveStepIndex(json);
    final state = ctx.stepStates[index];
    if (state != null &&
        state.type == 'function_call' &&
        !state.emittedToolCall &&
        state.name.isNotEmpty) {
      state.emittedToolCall = true;
      if (!promptToolUse) {
        final call = state.toToolCall(
          thoughtSignature: ctx.latestThoughtSignature,
        );
        ctx.emittedToolCallIds.add(call.id);
        ctx.rawToolCalls.add(call);
      }
    }
  }

  Stream<HarnessEvent> _handleInteractionCompleted(
    Map<String, dynamic> json,
    _InteractionsParseContext ctx,
  ) async* {
    final interactionMap =
        GoogleInteractionsProvider._asMap(json['interaction']) ?? json;
    final uMap = GoogleInteractionsProvider._asMap(interactionMap['usage']);
    if (uMap != null) {
      ctx.latestUsage = parseInteractionsUsage(uMap);
    }
    final status = interactionMap['status']?.toString();
    final failed =
        status == 'failed' ||
        status == 'cancelled' ||
        interactionMap['error'] is Map;
    final incomplete = status == 'incomplete';
    if (failed || incomplete) {
      final reason =
          interactionMap['incomplete_reason'] ??
          interactionMap['status_reason'] ??
          GoogleInteractionsProvider._formatErrorObject(
            interactionMap['error'],
          );
      final reasonText = '${reason ?? status}';
      final lowerReason = reasonText.toLowerCase();
      final transient =
          lowerReason.contains('rate') ||
          lowerReason.contains('overload') ||
          lowerReason.contains('timeout') ||
          lowerReason.contains('503') ||
          lowerReason.contains('429');
      yield ErrorEvent(
        incomplete
            ? 'Interactions API 响应被截断或未完成: $reasonText'
            : (GoogleInteractionsProvider._formatErrorObject(
                    interactionMap['error'],
                  ) ??
                  'Interactions API 请求失败: $reasonText'),
        transient: transient,
      );
      ctx.aborted = true;
      ctx.emitUsageOnAbort = true;
      return;
    }
    ctx.streamCompleted = true;
    _flushBufferedFunctionCalls(ctx);
    yield* _emitRemainingFromInteractionMap(
      interactionMap,
      stepStates: ctx.stepStates,
      emittedToolCallIds: ctx.emittedToolCallIds,
      emittedContent: () => ctx.emittedContent,
      emittedThoughts: () => ctx.emittedThoughts,
      rawToolCalls: ctx.rawToolCalls,
      latestThoughtSignature: ctx.latestThoughtSignature,
      onSignature: (sig) => ctx.latestThoughtSignature = sig,
      emitContentText: ctx.emitContentText,
    );
  }

  Stream<HarnessEvent> _handleNonSseJsonFallback(
    String rawBody,
    _InteractionsParseContext ctx,
  ) async* {
    final fullBody = rawBody.trim();
    if (!fullBody.startsWith('{')) {
      DiagnosticLogger.logError(
        scope: 'GoogleInteractionsParser',
        operation: 'handleNonSseJsonFallback',
        error: 'Non-SSE fallback body is not a JSON object',
      );
      yield const ErrorEvent('Interactions API 返回了非预期的响应格式', transient: true);
      ctx.aborted = true;
      return;
    }
    try {
      final decoded = jsonDecode(fullBody);
      if (decoded is! Map<String, dynamic>) {
        DiagnosticLogger.logError(
          scope: 'GoogleInteractionsParser',
          operation: 'handleNonSseJsonFallback',
          error: 'Decoded non-SSE fallback body is not a JSON object',
        );
        yield const ErrorEvent(
          'Interactions API 返回了无效的 JSON 响应',
          transient: true,
        );
        ctx.aborted = true;
        return;
      }
      if (decoded['error'] is Map) {
        yield ErrorEvent(
          GoogleInteractionsProvider._formatErrorObject(decoded['error']) ??
              'Interactions API 请求失败',
        );
        ctx.aborted = true;
        return;
      }
      final interactionMap =
          GoogleInteractionsProvider._asMap(decoded['interaction']) ?? decoded;
      final uMap = GoogleInteractionsProvider._asMap(interactionMap['usage']);
      if (uMap != null) {
        ctx.latestUsage = parseInteractionsUsage(uMap);
      }
      final status = interactionMap['status']?.toString();
      final failed =
          status == 'failed' ||
          status == 'cancelled' ||
          interactionMap['error'] is Map;
      final incomplete = status == 'incomplete';
      if (failed || incomplete) {
        final reason =
            interactionMap['incomplete_reason'] ??
            interactionMap['status_reason'] ??
            GoogleInteractionsProvider._formatErrorObject(
              interactionMap['error'],
            );
        yield ErrorEvent(
          incomplete
              ? 'Interactions API 响应不完整: ${reason ?? status}'
              : (GoogleInteractionsProvider._formatErrorObject(
                      interactionMap['error'],
                    ) ??
                    'Interactions API 请求失败: ${reason ?? status}'),
        );
        ctx.aborted = true;
        ctx.emitUsageOnAbort = true;
        return;
      }
      ctx.streamCompleted = true;
      yield* _emitRemainingFromInteractionMap(
        interactionMap,
        stepStates: ctx.stepStates,
        emittedToolCallIds: ctx.emittedToolCallIds,
        emittedContent: () => ctx.emittedContent,
        emittedThoughts: () => ctx.emittedThoughts,
        rawToolCalls: ctx.rawToolCalls,
        latestThoughtSignature: ctx.latestThoughtSignature,
        onSignature: (sig) => ctx.latestThoughtSignature = sig,
        emitContentText: ctx.emitContentText,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'GoogleInteractionsParser',
        operation: 'parseSseEvent',
        error: error,
        stackTrace: stackTrace,
      );
      yield ErrorEvent('Interactions API 响应解析失败: $error', transient: true);
      ctx.aborted = true;
    }
  }

  void _flushBufferedFunctionCalls(_InteractionsParseContext ctx) {
    if (promptToolUse) return;
    final sortedIndices = ctx.stepStates.keys.toList()..sort();
    for (final idx in sortedIndices) {
      final state = ctx.stepStates[idx]!;
      if (state.type == 'function_call' &&
          !state.emittedToolCall &&
          state.name.isNotEmpty) {
        state.emittedToolCall = true;
        final call = state.toToolCall(
          thoughtSignature: ctx.latestThoughtSignature,
        );
        if (ctx.emittedToolCallIds.add(call.id)) {
          ctx.rawToolCalls.add(call);
        }
      }
    }
  }

  Stream<HarnessEvent> _finalizeParsedStream(
    _InteractionsParseContext ctx, {
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> tools,
  }) async* {
    if (!ctx.streamCompleted) {
      yield const ErrorEvent(
        'Interactions API 流式响应意外中断（未收到完成信号）',
        transient: true,
      );
      return;
    }

    // 冲刷未收到 step.stop 但已缓冲完成的 function_call 步骤
    _flushBufferedFunctionCalls(ctx);

    final promptParser = ctx.promptParser;
    if (promptParser != null) {
      if (ctx.promptParseError != null) throw ctx.promptParseError!;
      for (final evt in promptParser.finish()) {
        yield evt;
      }
    }

    final toolSchemas = GoogleInteractionsSchemaAdapter.collectToolSchemas(
      tools: tools,
      messages: normalizedMessages,
    );
    final decodedNativeCalls = <ToolCall>[
      for (final call in ctx.rawToolCalls)
        ToolCall(
          id: call.id,
          name: call.name,
          arguments: GoogleInteractionsSchemaAdapter.decodeArguments(
            call.arguments,
            toolSchemas[call.name],
          ),
          thoughtSignature: call.thoughtSignature,
        ),
    ];

    final completedCalls = <ToolCall>[
      ...?promptParser?.calls,
      ...decodedNativeCalls,
    ];
    if (completedCalls.isNotEmpty) {
      final normalized = ProviderHttpTransport.normalizePendingToolCalls(
        normalizedMessages,
        completedCalls,
      );
      for (final call in normalized) {
        yield ToolCallEvent(call);
      }
    }
  }

  Stream<HarnessEvent> _emitRemainingFromInteractionMap(
    Map<String, dynamic> interactionMap, {
    required Map<int, _InteractionStepState> stepStates,
    required Set<String> emittedToolCallIds,
    required bool Function() emittedContent,
    required bool Function() emittedThoughts,
    required List<ToolCall> rawToolCalls,
    required String? latestThoughtSignature,
    required void Function(String) onSignature,
    required Iterable<ContentDeltaEvent> Function(String) emitContentText,
  }) async* {
    final outputs =
        interactionMap['steps'] ??
        interactionMap['output'] ??
        interactionMap['outputs'];
    if (outputs is! List) return;

    final allowThoughtEmit = !emittedThoughts();
    final allowContentEmit = !emittedContent();
    var currentSignature = latestThoughtSignature;

    for (var i = 0; i < outputs.length; i++) {
      final item = GoogleInteractionsProvider._asMap(outputs[i]);
      if (item == null) continue;
      final type = item['type'] as String? ?? '';
      switch (type) {
        case 'thought':
          final sig = item['signature'] as String?;
          if (sig != null && sig.isNotEmpty && sig != currentSignature) {
            currentSignature = sig;
            onSignature(sig);
            yield ThoughtSignatureEvent(sig);
          }
          if (allowThoughtEmit) {
            final text =
                GoogleInteractionsProvider._extractBlocksText(
                  item['summary'],
                ) ??
                GoogleInteractionsProvider._extractBlocksText(
                  item['content'],
                ) ??
                (item['text'] as String? ?? '');
            if (text.isNotEmpty) {
              yield ThoughtDeltaEvent(text);
            }
          }

        case 'model_output' || 'text':
          if (allowContentEmit) {
            final text =
                GoogleInteractionsProvider._extractBlocksText(
                  item['content'],
                ) ??
                (item['text'] as String? ?? '');
            if (text.isNotEmpty) {
              for (final evt in emitContentText(text)) {
                yield evt;
              }
            }
          }

        case 'function_call':
          if (promptToolUse) break;
          final rawId =
              (item['id'] as String?) ?? (item['call_id'] as String?) ?? '';
          final existing = stepStates[i];
          final alreadyBufferedWithSameId =
              rawId.isNotEmpty &&
              stepStates.values.any(
                (s) => s.type == 'function_call' && s.id == rawId,
              );
          final alreadyEmittedById =
              rawId.isNotEmpty && emittedToolCallIds.contains(rawId);
          final alreadyEmittedAtSlot =
              existing != null &&
              existing.type == 'function_call' &&
              (existing.emittedToolCall || existing.name.isNotEmpty) &&
              (rawId.isEmpty || existing.id == rawId);
          if (!alreadyEmittedById &&
              !alreadyBufferedWithSameId &&
              !alreadyEmittedAtSlot) {
            final slot = stepStates.containsKey(i) ? stepStates.length : i;
            final state =
                _InteractionStepState(index: slot, type: 'function_call')
                  ..absorbFunctionCallMap(item)
                  ..emittedToolCall = true;
            stepStates[slot] = state;
            if (state.name.isNotEmpty) {
              final call = state.toToolCall(thoughtSignature: currentSignature);
              if (emittedToolCallIds.add(call.id)) {
                rawToolCalls.add(call);
              }
            }
          }
      }
    }
  }

  /// 解析 Google Interactions API 的 `Usage` 对象并对齐本应用互斥 `TokenUsage` 口径
  static TokenUsage parseInteractionsUsage(Map<String, dynamic> usage) {
    final rawCached = usage['total_cached_tokens'] ?? usage['cached_tokens'];
    final cacheRead = TokenUsage.parseCount(rawCached);
    final totalInput = TokenUsage.parseCount(
      usage['total_input_tokens'] ??
          usage['input_tokens'] ??
          usage['prompt_tokens'],
    );
    final toolUseInput = TokenUsage.parseCount(usage['total_tool_use_tokens']);
    final outputTokens = TokenUsage.parseCount(
      usage['total_output_tokens'] ??
          usage['output_tokens'] ??
          usage['completion_tokens'],
    );
    final thoughtTokens = TokenUsage.parseCount(
      usage['total_thought_tokens'] ?? usage['thought_tokens'],
    );

    final uncachedInput = math.max(0, totalInput + toolUseInput - cacheRead);
    return TokenUsage(
      input: uncachedInput,
      output: outputTokens + thoughtTokens,
      cacheRead: cacheRead,
      cacheReadReported: TokenUsage.isCacheReadReported(rawCached),
    );
  }
}

class _InteractionsParseContext {
  final PromptToolStreamParser? promptParser;
  final Map<int, _InteractionStepState> stepStates = {};
  final Map<String, int> stepIndexById = {};
  final Set<String> emittedToolCallIds = {};
  final List<ToolCall> rawToolCalls = [];
  int? lastActiveStepIndex;
  String? latestThoughtSignature;
  TokenUsage? latestUsage;
  bool emittedContent = false;
  bool emittedThoughts = false;
  FormatException? promptParseError;
  bool aborted = false;
  bool emitUsageOnAbort = false;
  bool streamCompleted = false;

  _InteractionsParseContext({required this.promptParser});

  int _allocateNextIndex() {
    var next = stepStates.length;
    while (stepStates.containsKey(next)) {
      next++;
    }
    return next;
  }

  int resolveStepIndex(
    Map<String, dynamic> json, {
    bool allocate = false,
    bool isFunctionDelta = false,
    Map<String, dynamic>? delta,
  }) {
    final explicitIndex = (json['index'] as num?)?.toInt();
    final stepMap = GoogleInteractionsProvider._asMap(json['step']);
    final contentMap = GoogleInteractionsProvider._asMap(json['content']);
    final stepId =
        (json['step_id'] as String?) ??
        (stepMap?['id'] as String?) ??
        (stepMap?['call_id'] as String?) ??
        (contentMap?['id'] as String?) ??
        (contentMap?['call_id'] as String?) ??
        (delta?['id'] as String?) ??
        (delta?['call_id'] as String?);
    if (explicitIndex != null) {
      if (stepId != null && stepId.isNotEmpty) {
        stepIndexById[stepId] = explicitIndex;
      }
      return explicitIndex;
    }
    if (stepId != null && stepId.isNotEmpty) {
      return stepIndexById.putIfAbsent(stepId, _allocateNextIndex);
    }
    if (allocate) {
      return _allocateNextIndex();
    }
    final activeIndex = lastActiveStepIndex;
    if (activeIndex != null) {
      final active = stepStates[activeIndex];
      if (isFunctionDelta && active != null) {
        final deltaName = delta?['name'] as String? ?? '';
        final startsNewCall =
            active.emittedToolCall ||
            (active.type != 'function_call' &&
                deltaName.isNotEmpty &&
                active.type.isNotEmpty) ||
            (active.type == 'function_call' &&
                deltaName.isNotEmpty &&
                active.name.isNotEmpty &&
                active.name != deltaName);
        if (startsNewCall) {
          return _allocateNextIndex();
        }
      }
      return activeIndex;
    }
    return 0;
  }

  Iterable<ContentDeltaEvent> emitContentText(String text) {
    if (text.isEmpty || promptParseError != null) return const [];
    emittedContent = true;
    final parser = promptParser;
    if (parser != null) {
      try {
        return parser.add(text);
      } on FormatException catch (e) {
        promptParseError = e;
        return const [];
      }
    }
    return [ContentDeltaEvent(text)];
  }
}

class _InteractionStepState {
  final int index;
  String type;
  String? signature;
  String? callThoughtSignature;
  String id = '';
  String name = '';
  Map<String, dynamic>? parsedArguments;
  final StringBuffer argumentsBuffer = StringBuffer();
  bool emittedToolCall = false;

  _InteractionStepState({required this.index, required this.type});

  void absorbFunctionCallMap(Map<String, dynamic> map) {
    final rawId = (map['id'] as String?) ?? (map['call_id'] as String?);
    if (rawId != null && rawId.isNotEmpty) id = rawId;
    final rawName = map['name'] as String?;
    if (rawName != null && rawName.isNotEmpty) name = rawName;
    final rawSig = map['thought_signature'] ?? map['thoughtSignature'];
    if (rawSig is String && rawSig.isNotEmpty) {
      callThoughtSignature = rawSig;
    }
    final args = map['arguments'];
    if (args is Map<String, dynamic>) {
      if (args.isNotEmpty || parsedArguments == null) {
        parsedArguments = Map<String, dynamic>.from(args);
      }
    } else if (args is String && args.isNotEmpty) {
      argumentsBuffer.write(args);
    }
  }

  void absorbFunctionCallDelta(Map<String, dynamic> delta) {
    absorbFunctionCallMap(delta);
    final argsDelta =
        (delta['arguments_delta'] as String?) ??
        (delta['partial_arguments'] as String?);
    if (argsDelta != null && argsDelta.isNotEmpty) {
      argumentsBuffer.write(argsDelta);
    }
  }

  ToolCall toToolCall({String? thoughtSignature}) {
    Map<String, dynamic> args = parsedArguments ?? <String, dynamic>{};
    if (args.isEmpty && argumentsBuffer.isNotEmpty) {
      final decoded = decodeToolCallArguments(argumentsBuffer.toString());
      if (decoded.status == ToolCallArgumentsStatus.invalidJson) {
        if (decoded.error is FormatException) {
          throw decoded.error! as FormatException;
        }
        throw FormatException('工具 "$name" 参数不是 JSON 对象');
      }
      if (decoded.status == ToolCallArgumentsStatus.notJsonObject) {
        throw FormatException('工具 "$name" 参数不是 JSON 对象');
      }
      args = decoded.arguments;
    }
    final effectiveId = id.isNotEmpty ? id : 'call_${index + 1}';
    return ToolCall(
      id: effectiveId,
      name: name,
      arguments: args,
      thoughtSignature: callThoughtSignature ?? signature ?? thoughtSignature,
    );
  }
}

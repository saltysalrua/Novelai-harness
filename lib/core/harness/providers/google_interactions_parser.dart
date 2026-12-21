part of 'google_interactions_provider.dart';

extension _GoogleInteractionsParserExt on GoogleInteractionsProvider {
  Stream<HarnessEvent> _parseStreamOrJsonResponse(
    http.StreamedResponse response, {
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> tools,
    required Completer<void> abortTrigger,
  }) async* {
    final stepStates = <int, _InteractionStepState>{};
    final stepIndexById = <String, int>{};
    String? latestThoughtSignature;
    TokenUsage? latestUsage;
    final rawLines = <String>[];
    var sawSseData = false;
    var emittedContent = false;
    var emittedThoughts = false;
    final rawToolCalls = <ToolCall>[];
    FormatException? promptParseError;

    int resolveStepIndex(Map<String, dynamic> json, {bool allocate = false}) {
      final explicitIndex = (json['index'] as num?)?.toInt();
      final stepId =
          (json['step_id'] as String?) ??
          (GoogleInteractionsProvider._asMap(json['step'])?['id'] as String?);
      if (explicitIndex != null) {
        if (stepId != null && stepId.isNotEmpty) {
          stepIndexById[stepId] = explicitIndex;
        }
        return explicitIndex;
      }
      if (stepId != null && stepId.isNotEmpty) {
        return stepIndexById.putIfAbsent(stepId, () => stepStates.length);
      }
      return allocate ? stepStates.length : 0;
    }

    final promptParser = promptToolUse ? PromptToolStreamParser(tools) : null;

    Iterable<ContentDeltaEvent> emitContentText(String text) {
      if (text.isEmpty || promptParseError != null) return const [];
      emittedContent = true;
      if (promptParser != null) {
        try {
          return promptParser.add(text);
        } on FormatException catch (e) {
          promptParseError = e;
          return const [];
        }
      }
      return [ContentDeltaEvent(text)];
    }

    String? currentEventType;

    try {
      final lines = response.stream
          .timeout(streamIdleTimeout)
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!sawSseData) {
          rawLines.add(line);
        }
        final trimmed = line.trim();
        if (trimmed.isEmpty) {
          currentEventType = null;
          continue;
        }
        if (trimmed.startsWith('event:')) {
          currentEventType = trimmed.substring(6).trim();
          continue;
        }
        if (!trimmed.startsWith('data:')) continue;

        if (!sawSseData) {
          sawSseData = true;
          rawLines.clear();
        }
        final dataStr = trimmed.substring(5).trim();
        if (dataStr.isEmpty || dataStr == '[DONE]') continue;

        Map<String, dynamic> json;
        try {
          final decoded = jsonDecode(dataStr);
          if (decoded is! Map<String, dynamic>) continue;
          json = decoded;
        } catch (_) {
          continue;
        }

        final eventType =
            (json['event_type'] as String?) ??
            (json['event'] as String?) ??
            (json['type'] as String?) ??
            currentEventType ??
            '';

        // 1. 错误事件
        if (eventType == 'error' ||
            eventType == 'interaction.failed' ||
            json['error'] is Map) {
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
          yield ErrorEvent(msg, transient: transient);
          return;
        }

        // 2. 用量统计提取
        final usageMap =
            GoogleInteractionsProvider._asMap(json['usage']) ??
            GoogleInteractionsProvider._asMap(
              GoogleInteractionsProvider._asMap(json['interaction'])?['usage'],
            ) ??
            GoogleInteractionsProvider._asMap(
              GoogleInteractionsProvider._asMap(
                json['metadata'],
              )?['total_usage'],
            );
        if (usageMap != null) {
          latestUsage = parseInteractionsUsage(usageMap);
        }

        // 3. step.start (Google 会在 step.start 的 step 中直接携带首段 summary / content / function_call)
        if (eventType == 'step.start' || eventType == 'content.start') {
          final index = resolveStepIndex(json, allocate: true);
          final stepMap =
              GoogleInteractionsProvider._asMap(json['step']) ??
              GoogleInteractionsProvider._asMap(json['content']);
          final stepType = stepMap?['type'] as String? ?? '';
          final state = stepStates.putIfAbsent(
            index,
            () => _InteractionStepState(index: index, type: stepType),
          );
          if (stepType.isNotEmpty) state.type = stepType;

          if (stepMap != null) {
            final sig = stepMap['signature'] as String?;
            if (sig != null && sig.isNotEmpty) {
              state.signature = sig;
              latestThoughtSignature = sig;
              yield ThoughtSignatureEvent(sig);
            }

            if (state.type == 'thought') {
              final summaryText =
                  GoogleInteractionsProvider._extractBlocksText(
                    stepMap['summary'],
                  ) ??
                  GoogleInteractionsProvider._extractBlocksText(
                    stepMap['content'],
                  ) ??
                  (stepMap['text'] as String? ?? '');
              if (summaryText.isNotEmpty) {
                emittedThoughts = true;
                yield ThoughtDeltaEvent(summaryText);
              }
            } else if (state.type == 'model_output' || state.type == 'text') {
              final text =
                  GoogleInteractionsProvider._extractBlocksText(
                    stepMap['content'],
                  ) ??
                  (stepMap['text'] as String? ?? '');
              for (final evt in emitContentText(text)) {
                yield evt;
              }
            } else if (state.type == 'function_call') {
              state.absorbFunctionCallMap(stepMap);
            }
          }
          continue;
        }

        // 4. step.delta / content.delta
        if (eventType == 'step.delta' || eventType == 'content.delta') {
          final index = resolveStepIndex(json);
          final delta = GoogleInteractionsProvider._asMap(json['delta']);
          if (delta == null) continue;
          final deltaType = delta['type'] as String? ?? '';
          final state = stepStates.putIfAbsent(
            index,
            () => _InteractionStepState(index: index, type: deltaType),
          );

          switch (deltaType) {
            case 'thought_signature':
              final sig = delta['signature'] as String?;
              if (sig != null && sig.isNotEmpty) {
                state.signature = sig;
                latestThoughtSignature = sig;
                yield ThoughtSignatureEvent(sig);
              }

            case 'thought_summary' || 'thought':
              final sig = delta['signature'] as String?;
              if (sig != null && sig.isNotEmpty) {
                state.signature = sig;
                latestThoughtSignature = sig;
                yield ThoughtSignatureEvent(sig);
              }
              final thoughtText =
                  GoogleInteractionsProvider._extractThoughtDeltaText(delta) ??
                  (delta['text'] as String? ?? '');
              if (thoughtText.isNotEmpty) {
                emittedThoughts = true;
                yield ThoughtDeltaEvent(thoughtText);
              }

            case 'text':
              final text =
                  (delta['text'] as String?) ??
                  GoogleInteractionsProvider._extractBlocksText(
                    delta['content'],
                  ) ??
                  '';
              if (state.type == 'thought') {
                if (text.isNotEmpty) {
                  emittedThoughts = true;
                  yield ThoughtDeltaEvent(text);
                }
              } else {
                for (final evt in emitContentText(text)) {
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
                latestThoughtSignature = sig;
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
                  emittedThoughts = true;
                  yield ThoughtDeltaEvent(thoughtText);
                }
              } else {
                final text =
                    (delta['text'] as String?) ??
                    GoogleInteractionsProvider._extractBlocksText(
                      delta['content'],
                    );
                if (text != null && text.isNotEmpty) {
                  for (final evt in emitContentText(text)) {
                    yield evt;
                  }
                }
              }
          }
          continue;
        }

        // 5. step.stop / content.stop
        if (eventType == 'step.stop' || eventType == 'content.stop') {
          final index = resolveStepIndex(json);
          final state = stepStates[index];
          if (state != null &&
              state.type == 'function_call' &&
              !state.emittedToolCall &&
              state.name.isNotEmpty) {
            state.emittedToolCall = true;
            if (!promptToolUse) {
              rawToolCalls.add(
                state.toToolCall(thoughtSignature: latestThoughtSignature),
              );
            }
          }
          continue;
        }

        // 6. interaction.completed / interaction.complete
        if (eventType == 'interaction.completed' ||
            eventType == 'interaction.complete' ||
            json['interaction'] is Map) {
          final interactionMap =
              GoogleInteractionsProvider._asMap(json['interaction']) ?? json;
          final uMap = GoogleInteractionsProvider._asMap(
            interactionMap['usage'],
          );
          if (uMap != null) {
            latestUsage = parseInteractionsUsage(uMap);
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
            if (latestUsage != null) {
              yield UsageEvent(latestUsage);
            }
            return;
          }
          yield* _emitRemainingFromInteractionMap(
            interactionMap,
            stepStates: stepStates,
            emittedContent: () => emittedContent,
            emittedThoughts: () => emittedThoughts,
            rawToolCalls: rawToolCalls,
            latestThoughtSignature: latestThoughtSignature,
            onSignature: (sig) => latestThoughtSignature = sig,
            emitContentText: emitContentText,
          );
        }
      }

      // 非流式 JSON 响应兜底
      if (!sawSseData && rawLines.isNotEmpty) {
        final fullBody = rawLines.join('\n').trim();
        if (fullBody.startsWith('{')) {
          try {
            final decoded = jsonDecode(fullBody);
            if (decoded is Map<String, dynamic>) {
              if (decoded['error'] is Map) {
                yield ErrorEvent(
                  GoogleInteractionsProvider._formatErrorObject(
                        decoded['error'],
                      ) ??
                      'Interactions API 请求失败',
                );
              } else {
                final interactionMap =
                    GoogleInteractionsProvider._asMap(decoded['interaction']) ??
                    decoded;
                final uMap = GoogleInteractionsProvider._asMap(
                  interactionMap['usage'],
                );
                if (uMap != null) {
                  latestUsage = parseInteractionsUsage(uMap);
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
                } else {
                  yield* _emitRemainingFromInteractionMap(
                    interactionMap,
                    stepStates: stepStates,
                    emittedContent: () => emittedContent,
                    emittedThoughts: () => emittedThoughts,
                    rawToolCalls: rawToolCalls,
                    latestThoughtSignature: latestThoughtSignature,
                    onSignature: (sig) => latestThoughtSignature = sig,
                    emitContentText: emitContentText,
                  );
                }
              }
            }
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'GoogleInteractionsParser',
              operation: 'parseSseEvent',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      }

      // 冲刷未收到 step.stop 但已缓冲完成的 function_call 步骤
      if (!promptToolUse) {
        final sortedIndices = stepStates.keys.toList()..sort();
        for (final idx in sortedIndices) {
          final state = stepStates[idx]!;
          if (state.type == 'function_call' &&
              !state.emittedToolCall &&
              state.name.isNotEmpty) {
            state.emittedToolCall = true;
            rawToolCalls.add(
              state.toToolCall(thoughtSignature: latestThoughtSignature),
            );
          }
        }
      }

      if (promptParser != null) {
        if (promptParseError != null) throw promptParseError!;
        for (final evt in promptParser.finish()) {
          yield evt;
        }
      }

      final completedCalls = <ToolCall>[
        ...?promptParser?.calls,
        ...rawToolCalls,
      ];
      if (completedCalls.isNotEmpty) {
        final normalized = normalizeToolCallIds([
          ...normalizedMessages,
          AgentMessage(
            id: 'pending_tool_calls',
            role: AgentRole.assistant,
            toolCalls: completedCalls,
          ),
        ]).last.toolCalls!;
        for (final call in normalized) {
          yield ToolCallEvent(call);
        }
      }
    } on FormatException catch (e) {
      yield ErrorEvent('工具调用格式错误: ${e.message}');
    } catch (e) {
      if (e is TimeoutException && !abortTrigger.isCompleted) {
        abortTrigger.complete();
      }
      yield ErrorEvent('解析流式数据异常: $e', transient: true);
    }

    if (latestUsage != null) {
      yield UsageEvent(latestUsage);
    }
  }

  Stream<HarnessEvent> _emitRemainingFromInteractionMap(
    Map<String, dynamic> interactionMap, {
    required Map<int, _InteractionStepState> stepStates,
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
    final allowToolEmit = rawToolCalls.isEmpty;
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
          final existing = stepStates[i];
          if ((existing == null || !existing.emittedToolCall) &&
              allowToolEmit &&
              !promptToolUse) {
            final state = _InteractionStepState(index: i, type: 'function_call')
              ..absorbFunctionCallMap(item)
              ..emittedToolCall = true;
            stepStates[i] = state;
            if (state.name.isNotEmpty) {
              rawToolCalls.add(
                state.toToolCall(thoughtSignature: currentSignature),
              );
            }
          }
      }
    }
  }

  /// 解析 Google Interactions API 的 `Usage` 对象并对齐本应用互斥 `TokenUsage` 口径
  static TokenUsage parseInteractionsUsage(Map<String, dynamic> usage) {
    int count(Object? v) => v is num && v.isFinite && v > 0 ? v.toInt() : 0;

    final rawCached = usage['total_cached_tokens'] ?? usage['cached_tokens'];
    final cacheRead = count(rawCached);
    final totalInput = count(
      usage['total_input_tokens'] ??
          usage['input_tokens'] ??
          usage['prompt_tokens'],
    );
    final toolUseInput = count(usage['total_tool_use_tokens']);
    final outputTokens = count(
      usage['total_output_tokens'] ??
          usage['output_tokens'] ??
          usage['completion_tokens'],
    );
    final thoughtTokens = count(
      usage['total_thought_tokens'] ?? usage['thought_tokens'],
    );

    final uncachedInput = math.max(0, totalInput + toolUseInput - cacheRead);
    return TokenUsage(
      input: uncachedInput,
      output: outputTokens + thoughtTokens,
      cacheRead: cacheRead,
      cacheReadReported:
          rawCached is num && rawCached.isFinite && rawCached >= 0,
    );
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
      parsedArguments = Map<String, dynamic>.from(args);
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
      final raw = argumentsBuffer.toString().trim();
      if (raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          throw FormatException('工具 "$name" 参数不是 JSON 对象');
        }
        args = decoded;
      }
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

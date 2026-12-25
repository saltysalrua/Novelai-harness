import 'dart:async';

import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

class MockLlmProvider extends LlmProvider {
  final List<HarnessEvent> Function(
    List<AgentMessage> messages,
    List<AgentTool> tools,
  )
  onStream;

  /// 最近一次 streamChat 收到的缓存路由键 (透传验证用)
  String? lastPromptCacheKey;

  /// 最近一次 streamChat 收到的消息列表
  List<AgentMessage>? lastMessages;

  /// streamChat 总调用次数 (重试验证用)
  int callCount = 0;

  /// 每次 streamChat 收到的工具列表快照 (收尾轮无工具验证用)
  final List<List<AgentTool>> receivedToolSets = [];

  MockLlmProvider(this.onStream);

  @override
  String get modelId => 'mock-model';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) async* {
    lastPromptCacheKey = promptCacheKey;
    lastMessages = messages;
    callCount++;
    receivedToolSets.add(tools);
    final events = onStream(messages, tools);
    for (final event in events) {
      yield event;
    }
  }
}

class MockSessionRecorder implements SessionRecorder {
  final String? fixedSessionId;
  final List<AgentMessage> recorded = [];

  MockSessionRecorder([this.fixedSessionId]);

  @override
  String? get sessionId => fixedSessionId;

  @override
  void recordMessage(
    AgentMessage message, {
    String? provider,
    String? model,
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  }) {
    recorded.add(message);
  }

  @override
  void recordModelChange(String provider, String modelId) {}

  @override
  void recordThinkingLevelChange(String level) {}

  @override
  void startNewSession() {}

  @override
  void rewindToMessageCount(int keepCount) {}
}

class TestEchoTool extends AgentTool {
  int executionCount = 0;
  final String Function(Map<String, dynamic> args)? responseBuilder;

  TestEchoTool({
    super.name = 'echo_test',
    super.label = 'Echo Test',
    super.description = 'Echoes back the input',
    bool requireText = true,
    this.responseBuilder,
  }) : super(
         parameters: requireText
             ? const {
                 'type': 'object',
                 'properties': {
                   'text': {'type': 'string'},
                 },
                 'required': ['text'],
               }
             : const {
                 'type': 'object',
                 'properties': {
                   'text': {'type': 'string'},
                 },
               },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    executionCount++;
    final content = responseBuilder != null
        ? responseBuilder!(args)
        : 'Echo: ${args['text']}';
    return ToolResult(toolCallId: toolCallId, content: content);
  }
}

/// 返回附带图片的测试工具 (验证工具结果图片的折叠行为)
class TestImageEchoTool extends AgentTool {
  TestImageEchoTool()
    : super(
        name: 'echo_test',
        label: 'Echo Image Test',
        description: 'Echoes back the input with an image',
        parameters: {
          'type': 'object',
          'properties': {
            'text': {'type': 'string'},
          },
          'required': ['text'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    return ToolResult(
      toolCallId: toolCallId,
      content: 'Echo: ${args['text']}',
      imageBase64: 'dG9vbF9pbWFnZQ==',
    );
  }
}

/// 通用查询测试工具，供多协议请求体与流式切换测试复用。
class LookupTestTool extends AgentTool {
  final String? fixedContent;

  const LookupTestTool({bool requireQuery = true, this.fixedContent})
    : super(
        name: 'lookup',
        label: 'Lookup',
        description: 'Look up a value.',
        parameters: requireQuery
            ? const {
                'type': 'object',
                'properties': {
                  'q': {'type': 'string'},
                },
                'required': ['q'],
              }
            : const {
                'type': 'object',
                'properties': {
                  'q': {'type': 'string'},
                },
              },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(
    toolCallId: toolCallId,
    content: fixedContent ?? '${args['q']}',
  );
}

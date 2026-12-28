import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:path/path.dart' as p;

class _ToolTriggerProvider extends LlmProvider {
  bool _calledTool = false;
  final bool triggerTool;

  _ToolTriggerProvider({this.triggerTool = false});

  @override
  String get modelId => 'mock-vision-model';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) async* {
    if (triggerTool && !_calledTool) {
      _calledTool = true;
      yield ToolCallEvent(
        const ToolCall(
          id: 'tc_img_1',
          name: 'mcp_mock_img_tool',
          arguments: {},
        ),
      );
      return;
    }
    yield ContentDeltaEvent('done');
  }
}

class _ImageReturningTool extends AgentTool {
  final String base64Payload;

  _ImageReturningTool({required this.base64Payload})
    : super(
        name: 'mcp_mock_img_tool',
        label: 'Mock Image Tool',
        description: 'Returns a large image for testing.',
        parameters: const {'type': 'object', 'properties': <String, dynamic>{}},
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(
    toolCallId: toolCallId,
    content: 'captured image',
    imageBase64: base64Payload,
    imageMimeType: 'image/png',
  );
}

class _DeferredExternalizationRecorder implements SessionRecorder {
  final List<void Function(ExternalizedMessageAttachments)> pendingCallbacks =
      [];

  @override
  String? get sessionId => 'deferred-session';

  @override
  void recordMessage(
    AgentMessage message, {
    String? provider,
    String? model,
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  }) {
    if (onAttachmentsExternalized != null) {
      pendingCallbacks.add(onAttachmentsExternalized);
    }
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

void main() {
  late Directory tempDir;
  late SessionLogService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('nai_session_test');
    service = SessionLogService();
    await service.init(baseDir: tempDir.path);
  });

  tearDown(() async {
    await service.flush();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  AgentMessage userMsg(String text) =>
      AgentMessage(id: 'u1', role: AgentRole.user, content: text);

  AgentMessage assistantMsg({
    String content = '好的，这就来。',
    String thoughts = '',
    List<ToolCall>? toolCalls,
    TokenUsage? usage,
  }) => AgentMessage(
    id: 'a1',
    role: AgentRole.assistant,
    content: content,
    thoughts: thoughts,
    toolCalls: toolCalls,
    usage: usage,
  );

  AgentMessage toolMsg({
    String toolCallId = 'call_1',
    String toolName = 'generate_image',
    String content = '生成完成',
    bool isError = false,
  }) => AgentMessage(
    id: 't1',
    role: AgentRole.tool,
    content: content,
    toolCallId: toolCallId,
    toolName: toolName,
    isError: isError,
  );

  for (final api in ['openai-chat', 'openai-completions']) {
    test('legacy usage accounting is scoped to app API marker: $api', () async {
      service.recordMessage(
        assistantMsg(
          usage: const TokenUsage(input: 1000, output: 50, cacheRead: 600),
        ),
        provider: 'test',
        model: 'm',
      );
      await service.flush();
      final file = service.currentSessionFile!;
      final entries = file
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .toList();
      for (final entry in entries) {
        final message = entry['message'];
        if (message is Map<String, dynamic> && message['role'] == 'assistant') {
          message['api'] = api;
          (message['usage'] as Map<String, dynamic>).remove('inputAccounting');
        }
      }
      file.writeAsStringSync('${entries.map(jsonEncode).join('\n')}\n');
      final before = file.readAsStringSync();
      final restored = service.loadLatestSession();
      final usage = restored!.messages.single.usage!;
      expect(usage.input, api == 'openai-chat' ? 400 : 1000);
      expect(file.readAsStringSync(), before);
    });
  }

  test('异步恢复保留消息及父链，旧恢复结果不覆盖新会话', () async {
    final original = await service.createSession(title: '原会话');
    service.recordMessage(userMsg('保留原文'));
    await service.flush();
    final before = service.currentSessionFile!.readAsStringSync();
    final snapshot = (await service.loadSessionAsync(original.id))!;
    expect(snapshot.messages.single.content, '保留原文');
    expect(service.currentSessionFile!.readAsStringSync(), before);
    await service.renameSession(original.id, '新标题');
    await service.loadSessionAsync(original.id);
    service.recordMessage(assistantMsg());
    await service.flush();
    final messages = service.currentSessionFile!
        .readAsLinesSync()
        .map((line) => jsonDecode(line) as Map<String, dynamic>)
        .where((entry) => entry['type'] == 'message')
        .toList();
    expect(messages.last['parentId'], messages.first['id']);
    final stale = service.loadSessionAsync(original.id);
    final current = await service.createSession(title: '当前会话');
    expect(await stale, isNull);
    expect(service.currentSessionId, current.id);
  });

  test('writes Pi session format header and entries', () async {
    service.recordModelChange('deepseek', 'deepseek-chat');
    service.recordThinkingLevelChange('high');
    service.recordMessage(userMsg('画一张猫娘'));
    service.recordMessage(
      assistantMsg(
        thoughts: '思考中...',
        toolCalls: [
          const ToolCall(
            id: 'call_1',
            name: 'generate_image',
            arguments: {'prompt': 'catgirl'},
          ),
        ],
        content: '',
      ),
      provider: 'deepseek',
      model: 'deepseek-chat',
    );
    service.recordMessage(toolMsg());
    await service.flush();

    final files = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList();
    expect(files.length, equals(1));

    final lines = files.first
        .readAsLinesSync()
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    expect(lines.length, equals(6));

    // 1. 头部
    final header = lines[0];
    expect(header['type'], equals('session'));
    expect(header['version'], equals(3));
    expect(header['cwd'], isA<String>());

    // 2. model_change / thinking_level_change
    expect(lines[1]['type'], equals('model_change'));
    expect(lines[1]['provider'], equals('deepseek'));
    expect(lines[1]['modelId'], equals('deepseek-chat'));
    expect(lines[2]['type'], equals('thinking_level_change'));
    expect(lines[2]['thinkingLevel'], equals('high'));

    // 3. id/parentId 树链
    expect(lines[1]['parentId'], isNull);
    for (var i = 2; i < lines.length; i++) {
      expect(lines[i]['parentId'], equals(lines[i - 1]['id']));
      expect(lines[i]['id'], isA<String>());
    }

    // 4. 用户消息
    final userEntry = lines[3];
    expect(userEntry['type'], equals('message'));
    final userMsgJson = userEntry['message'] as Map<String, dynamic>;
    expect(userMsgJson['role'], equals('user'));
    expect((userMsgJson['content'] as List).first['text'], equals('画一张猫娘'));

    // 5. 助手消息: thinking + toolCall 内容块与元数据
    final asstEntry = lines[4];
    final asstMsgJson = asstEntry['message'] as Map<String, dynamic>;
    expect(asstMsgJson['role'], equals('assistant'));
    expect(asstMsgJson['provider'], equals('deepseek'));
    expect(asstMsgJson['model'], equals('deepseek-chat'));
    expect(asstMsgJson['stopReason'], equals('toolUse'));
    final parts = asstMsgJson['content'] as List;
    expect(parts[0]['type'], equals('thinking'));
    expect(parts[0]['thinking'], equals('思考中...'));
    expect(parts[1]['type'], equals('toolCall'));
    expect(parts[1]['name'], equals('generate_image'));
    expect(parts[1]['arguments'], equals({'prompt': 'catgirl'}));
  });

  test('tool result message maps to role=toolResult with metadata', () async {
    service.recordMessage(userMsg('生成'));
    service.recordMessage(
      toolMsg(content: '失败: 401', isError: true, toolName: 'upscale'),
    );
    await service.flush();

    final file = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .first;
    final lines = file
        .readAsLinesSync()
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final toolEntry = lines.last;
    final msg = toolEntry['message'] as Map<String, dynamic>;
    expect(msg['role'], equals('toolResult'));
    expect(msg['toolCallId'], equals('call_1'));
    expect(msg['toolName'], equals('upscale'));
    expect(msg['isError'], isTrue);
    expect((msg['content'] as List).first['text'], equals('失败: 401'));
  });

  test('system messages are not persisted', () async {
    service.recordMessage(
      AgentMessage(id: 's1', role: AgentRole.system, content: 'system prompt'),
    );
    await service.flush();

    final file = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .first;
    // 只剩 session 头
    expect(file.readAsLinesSync().length, equals(1));
  });

  test('loadLatestSession roundtrips messages', () async {
    service.recordMessage(userMsg('画一张猫娘'));
    service.recordMessage(
      assistantMsg(
        thoughts: ' 先想提示词\n\t保留尾随空白  ',
        toolCalls: [
          const ToolCall(
            id: 'call_9',
            name: 'generate_image',
            arguments: {'prompt': 'catgirl', 'width': 832},
          ),
        ],
      ),
      provider: 'deepseek',
      model: 'deepseek-chat',
    );
    service.recordMessage(
      toolMsg(toolCallId: 'call_9', content: 'line1\nline2'),
    );
    service.recordMessage(assistantMsg(content: '完成啦'));
    await service.flush();

    final snapshot = service.loadLatestSession();
    expect(snapshot, isNotNull);
    expect(snapshot!.messages.length, equals(4));
    expect(snapshot.provider, isNull); // 未记录 model_change
    expect(snapshot.modelId, isNull);

    final restoredUser = snapshot.messages[0];
    expect(restoredUser.role, equals(AgentRole.user));
    expect(restoredUser.content, equals('画一张猫娘'));

    final restoredAsst = snapshot.messages[1];
    expect(restoredAsst.role, equals(AgentRole.assistant));
    expect(restoredAsst.thoughts, equals(' 先想提示词\n\t保留尾随空白  '));
    expect(restoredAsst.toolCalls!.length, equals(1));
    expect(restoredAsst.toolCalls!.first.name, equals('generate_image'));
    expect(restoredAsst.toolCalls!.first.arguments['width'], equals(832));

    final restoredTool = snapshot.messages[2];
    expect(restoredTool.role, equals(AgentRole.tool));
    expect(restoredTool.toolCallId, equals('call_9'));
    expect(restoredTool.toolName, equals('generate_image'));
    expect(restoredTool.content, equals('line1\nline2'));

    expect(snapshot.messages[3].content, equals('完成啦'));
  });

  test(
    'startNewSession creates fresh file and clear is not resurrected',
    () async {
      service.recordMessage(userMsg('旧会话'));
      await service.flush();

      service.startNewSession();
      await service.flush();

      // 新会话文件只有头部，loadLatestSession 找到的是最新文件 -> 无消息
      final files = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.jsonl'))
          .toList();
      expect(files.length, equals(2));
      expect(service.loadLatestSession(), isNull);

      // 新消息写入新会话文件
      service.recordMessage(userMsg('新会话'));
      await service.flush();
      final snapshot = service.loadLatestSession();
      expect(snapshot!.messages.length, equals(1));
      expect(snapshot.messages.first.content, equals('新会话'));
    },
  );

  test('loadLatestSession captures model and thinking level', () async {
    service.recordModelChange('kimi', 'kimi-k3');
    service.recordThinkingLevelChange('low');
    service.recordMessage(userMsg('hi'));
    await service.flush();

    final snapshot = service.loadLatestSession();
    expect(snapshot!.provider, equals('kimi'));
    expect(snapshot.modelId, equals('kimi-k3'));
    expect(snapshot.thinkingLevel, equals('low'));
  });

  test('assistant usage roundtrips into sessionUsage aggregation', () async {
    service.recordModelChange('deepseek', 'deepseek-chat');
    service.recordMessage(userMsg('画猫娘'));
    service.recordMessage(
      AgentMessage(
        id: 'a_usage',
        role: AgentRole.assistant,
        content: '好的',
        usage: const TokenUsage(input: 1000, output: 500, cacheRead: 200),
      ),
      provider: 'deepseek',
      model: 'deepseek-chat',
    );
    // 另一个模型的用量
    service.recordModelChange('kimi', 'kimi-k3');
    service.recordMessage(
      AgentMessage(
        id: 'a_usage_2',
        role: AgentRole.assistant,
        content: '完成',
        usage: const TokenUsage(input: 300, output: 100),
      ),
      provider: 'kimi',
      model: 'kimi-k3',
    );
    // 零用量的消息不应计入聚合
    service.recordMessage(
      AgentMessage(id: 'a_usage_0', role: AgentRole.assistant, content: '无计量'),
      provider: 'kimi',
      model: 'kimi-k3',
    );
    await service.flush();

    final snapshot = service.loadLatestSession();
    expect(snapshot!.sessionUsage.length, equals(2));
    final deepseek = snapshot.sessionUsage['deepseek/deepseek-chat']!;
    expect(deepseek.input, equals(1000));
    expect(deepseek.output, equals(500));
    expect(deepseek.cacheRead, equals(200));
    expect(deepseek.total, equals(1700));
    final kimi = snapshot.sessionUsage['kimi/kimi-k3']!;
    expect(kimi.total, equals(400));

    // 消息本体也携带 usage 与 provider/model 元数据
    final usageMsg = snapshot.messages.firstWhere((m) => m.content == '好的');
    expect(usageMsg.usage!.input, equals(1000));
    expect(usageMsg.provider, equals('deepseek'));
    expect(usageMsg.model, equals('deepseek-chat'));
  });

  test('uninitialized service is a no-op', () {
    final idle = SessionLogService();
    idle.recordMessage(userMsg('hi'));
    idle.recordModelChange('p', 'm');
    idle.recordThinkingLevelChange('high');
    idle.startNewSession();
    expect(idle.loadLatestSession(), isNull);
  });

  test(
    'listSessions accurately parses and returns sessions metadata',
    () async {
      // 1. 第一个会话
      service.recordMessage(userMsg('画一张银发红瞳少女'));
      service.recordMessage(
        assistantMsg(
          content: '好的，正在构思提示词。',
          usage: const TokenUsage(input: 100, output: 50),
        ),
        provider: 'deepseek',
        model: 'deepseek-chat',
      );
      await service.flush();

      // 2. 第二个会话
      final session2 = await service.createSession(title: '自定义会话二');
      service.recordMessage(userMsg('帮我优化负向提示词'));
      await service.flush();

      final sessions = await service.listSessions();
      expect(sessions.length, equals(2));

      // 最新修改的会话排在第一位
      expect(sessions.first.id, equals(session2.id));
      expect(sessions.first.title, equals('自定义会话二'));
      expect(sessions.first.messageCount, equals(1));
      expect(sessions.first.isActive, isTrue);

      // 第一个会话
      final firstSession = sessions.firstWhere((s) => s.id != session2.id);
      expect(firstSession.title, contains('银发红瞳少女'));
      expect(firstSession.messageCount, equals(2));
      expect(firstSession.totalTokens, equals(150));
      expect(firstSession.isActive, isFalse);
    },
  );

  test('列表缓存随追加、外部修改、回溯、切换和删除更新', () async {
    service.recordMessage(userMsg('会话一'));
    service.recordMessage(assistantMsg(content: '回答一'));
    final first = (await service.listSessions()).single;
    expect(first.messageCount, 2);

    final second = await service.createSession(title: '会话二');
    var sessions = await service.listSessions();
    expect(sessions.firstWhere((s) => s.id == first.id).isActive, isFalse);
    expect(sessions.firstWhere((s) => s.id == second.id).isActive, isTrue);

    service.loadSession(first.id);
    service.recordMessage(assistantMsg(content: '追加的回答'));
    sessions = await service.listSessions();
    var updated = sessions.firstWhere((s) => s.id == first.id);
    expect(updated.isActive, isTrue);
    expect(updated.messageCount, 3);
    expect(updated.preview, '追加的回答');

    // 非服务写入的变化也通过文件指纹失效，不会永久返回旧缓存。
    await File(first.filePath).writeAsString(
      '${jsonEncode({'type': 'session_info', 'title': '外部改名'})}\n',
      mode: FileMode.append,
    );
    expect(
      (await service.listSessions()).firstWhere((s) => s.id == first.id).title,
      '外部改名',
    );
    service.rewindToMessageCount(1);
    updated = (await service.listSessions()).firstWhere(
      (s) => s.id == first.id,
    );
    // 非破坏性回溯：旧条目仍保留在文件中，列表统计的是文件内全部消息
    expect(updated.messageCount, 3);
    await service.renameSession(first.id, '缓存后的改名');
    expect(
      (await service.listSessions()).firstWhere((s) => s.id == first.id).title,
      '缓存后的改名',
    );
    await service.deleteSession(second.id);
    expect((await service.listSessions()).single.id, first.id);
  });

  test('createSession, loadSession and deleteSession lifecycle', () async {
    service.recordMessage(userMsg('会话一消息'));
    await service.flush();
    final firstId = service.currentSessionId!;

    // 创建新会话
    final newSession = await service.createSession(title: '新建测试会话');
    expect(service.currentSessionId, equals(newSession.id));
    service.recordMessage(userMsg('会话二消息'));
    await service.flush();

    // 切换回会话一
    final snap1 = service.loadSession(firstId);
    expect(snap1, isNotNull);
    expect(snap1!.messages.length, equals(1));
    expect(snap1.messages.first.content, equals('会话一消息'));
    expect(service.currentSessionId, equals(firstId));

    // 删除会话二
    final deleted = await service.deleteSession(newSession.id);
    expect(deleted, isTrue);
    final remaining = await service.listSessions();
    expect(remaining.length, equals(1));
    expect(remaining.first.id, equals(firstId));
  });

  test(
    'renameSession updates session title and writes session_info entry',
    () async {
      service.recordMessage(userMsg('原始提示词'));
      await service.flush();
      final sid = service.currentSessionId!;

      await service.renameSession(sid, '重命名后的会话标题');
      await service.flush();

      final sessions = await service.listSessions();
      expect(sessions.first.title, equals('重命名后的会话标题'));

      final snap = service.loadSession(sid);
      expect(snap!.sessionTitle, equals('重命名后的会话标题'));
    },
  );

  test(
    'rewindToMessageCount keeps old entries and appends new ones as sibling branches',
    () async {
      service.recordMessage(userMsg('第一轮提问'));
      service.recordMessage(assistantMsg(content: '第一轮回答'));
      service.recordMessage(userMsg('第二轮提问'));
      service.recordMessage(assistantMsg(content: '第二轮回答'));
      await service.flush();

      expect(service.loadLatestSession()!.messages.length, equals(4));
      final secondQuestionEntry = service.entryIdForMessage(2)!;

      // 回溯至保留前 2 条消息：文件不截断，只是叶子移到「第一轮回答」
      service.rewindToMessageCount(2);
      await service.flush();

      final lines = service.currentSessionFile!.readAsLinesSync();
      expect(lines.length, equals(5));
      final snapshot = service.loadLatestSession();
      expect(snapshot, isNotNull);
      expect(snapshot!.messages.length, equals(2));
      expect(snapshot.messages[0].content, equals('第一轮提问'));
      expect(snapshot.messages[1].content, equals('第一轮回答'));

      // 在回溯后的位置写入新消息：它与旧「第二轮提问」同父，互为版本分支
      service.recordMessage(userMsg('新的第二轮提问'));
      service.recordMessage(assistantMsg(content: '新的第二轮回答'));
      await service.flush();
      expect(service.currentSessionFile!.readAsLinesSync().length, equals(7));

      final updatedSnapshot = service.loadLatestSession();
      expect(updatedSnapshot!.messages.length, equals(4));
      expect(updatedSnapshot.messages[2].content, equals('新的第二轮提问'));
      expect(updatedSnapshot.messages[3].content, equals('新的第二轮回答'));

      final branch = service.branchInfoForMessage(2)!;
      expect(branch.hasSiblings, isTrue);
      expect(branch.count, equals(2));
      expect(branch.index, equals(1));
      expect(branch.siblingPreviews[0], equals('第二轮提问'));
      expect(branch.siblingEntryIds[0], equals(secondQuestionEntry));
      // 助手回复跟随所属的用户消息，其兄弟由各自的父节点决定
      expect(service.branchInfoForMessage(0)!.hasSiblings, isFalse);

      // 切回旧分支：叶子落到该子树最近一条路径的末端，后续对话一并恢复
      expect(service.switchLeafToEntry(secondQuestionEntry), isNotNull);
      await service.flush();
      final switched = service.loadLatestSession()!;
      expect(switched.messages.map((m) => m.content).toList(), [
        '第一轮提问',
        '第一轮回答',
        '第二轮提问',
        '第二轮回答',
      ]);

      // 重启后叶子指针随 .context.json 恢复，仍停留在切换后的分支
      service.saveContextState({'marker': 'x'});
      await service.flush();
      final restarted = SessionLogService();
      final restored = await restarted.initAndLoadLatest(baseDir: tempDir.path);
      expect(restored.contextState, equals({'marker': 'x'}));
      expect(restored.snapshot!.messages.length, equals(4));
      expect(restored.snapshot!.messages[2].content, equals('第二轮提问'));

      // 编辑首条消息（保留 0 条）后重启：叶子停留在根之前，不得回退到文件末尾；
      // 随后发送的新消息成为新的根
      service.rewindToMessageCount(0);
      await service.flush();
      final restartedAgain = SessionLogService();
      final empty = await restartedAgain.initAndLoadLatest(
        baseDir: tempDir.path,
      );
      expect(empty.snapshot, isNull);
      expect(restartedAgain.activePathEntries, isEmpty);
      restartedAgain.recordMessage(userMsg('重新开头'));
      await restartedAgain.flush();
      expect(
        restartedAgain.loadLatestSession()!.messages.single.content,
        equals('重新开头'),
      );
      await restartedAgain.flush();
    },
  );

  test('模型和思考强度条目不隔断首条及中途编辑的消息版本', () async {
    service.recordModelChange('local', 'first');
    service.recordThinkingLevelChange('high');
    service.recordMessage(userMsg('旧开头'));
    final original = service.entryIdForMessage(0)!;
    service.rewindToMessageCount(0);
    service.recordMessage(userMsg('新开头'));
    expect(service.branchInfoForMessage(0)!.siblingPreviews, ['旧开头', '新开头']);
    service.recordModelChange('local', 'other');
    service.recordMessage(userMsg('旧问题'));
    service.rewindToMessageCount(1);
    service.recordThinkingLevelChange('low');
    service.recordMessage(userMsg('新问题'));
    await service.flush();
    final resumed = SessionLogService();
    await resumed.init(baseDir: tempDir.path);
    expect(resumed.branchInfoForMessage(1)!.siblingPreviews, ['旧问题', '新问题']);
    resumed.switchLeafToEntry(original);
    final old = await resumed.loadLatestSessionAsync();
    expect(old!.messages.single.content, '旧开头');
    expect(old.thinkingLevel, 'high');
  });

  test('continuationBranches 与 branchOverview 暴露回溯后保留分支及精确叶子恢复', () async {
    service.recordMessage(userMsg('第一轮提问'));
    service.recordMessage(assistantMsg(content: '第一轮回答'));
    service.recordModelChange('local', 'v2');
    service.recordMessage(userMsg('分支A第二轮'));
    service.recordMessage(assistantMsg(content: '分支A回答'));
    final branchALeaf = service.currentLeafEntryId!;
    await service.flush();

    // 回溯到前 2 条消息（第一轮回答后），未发新消息前仍能看到下游保留分支
    service.rewindToMessageCount(2);
    final afterFirstRewind = service.branchOverview();
    expect(afterFirstRewind.totalBranches, equals(1));
    expect(afterFirstRewind.activeBranchIndex, equals(-1));
    expect(afterFirstRewind.continuationBranches.length, equals(1));
    expect(afterFirstRewind.continuationBranches.single.preview, '分支A第二轮');
    expect(afterFirstRewind.continuationBranches.single.turnCount, equals(1));
    expect(
      afterFirstRewind.continuationBranches.single.messageCount,
      equals(2),
    );
    expect(
      afterFirstRewind.continuationBranches.single.leafEntryId,
      equals(branchALeaf),
    );

    // 写入第二条兄弟分支后再回溯到同一位置，两条后续分支应同时可见
    service.recordMessage(userMsg('分支B第二轮'));
    service.recordMessage(assistantMsg(content: '分支B回答'));
    service.recordMessage(userMsg('分支B第三轮'));
    final branchBLeaf = service.currentLeafEntryId!;
    await service.flush();

    final atBranchB = service.branchOverview();
    expect(atBranchB.totalBranches, equals(2));
    expect(atBranchB.activeBranchIndex, equals(1));
    expect(atBranchB.branches[0].isActive, isFalse);
    expect(atBranchB.branches[0].preview, equals('分支A第二轮'));
    expect(atBranchB.branches[0].turnCount, equals(2));
    expect(atBranchB.branches[1].isActive, isTrue);
    expect(atBranchB.branches[1].preview, equals('分支B第二轮'));
    expect(atBranchB.branches[1].turnCount, equals(3));
    expect(atBranchB.continuationBranches, isEmpty);

    // 回溯到第一轮末尾，再精确恢复到分叉前的中间节点（不自动滑到分支末尾）
    service.rewindToMessageCount(2);
    final midLeaf = service.currentLeafEntryId!;
    final twoContinuations = service.continuationBranches();
    expect(twoContinuations.map((b) => b.preview).toList(), [
      '分支A第二轮',
      '分支B第二轮',
    ]);
    expect(twoContinuations.map((b) => b.turnCount).toList(), [1, 2]);

    // 再回溯到首条消息之前（空路径），根级保留分支依然可见
    service.rewindToMessageCount(0);
    expect(service.continuationBranches().length, equals(1));
    expect(service.continuationBranches().single.preview, equals('第一轮提问'));

    // loadExactLeafAsync 精确停在 midLeaf，不会自动滑向 branchBLeaf
    final restoredMid = await service.loadExactLeafAsync(midLeaf);
    expect(restoredMid, isNotNull);
    expect(restoredMid!.messages.length, equals(2));
    expect(service.currentLeafEntryId, equals(midLeaf));

    // loadExactLeafAsync 也可直接恢复到完整分支叶子
    final restoredB = await service.loadExactLeafAsync(branchBLeaf);
    expect(restoredB, isNotNull);
    expect(restoredB!.messages.length, equals(5));
  });

  test('切换分支可恢复各自的笔记，分叉仅继承共同前缀的检查点', () async {
    final harness = AgentHarness(tools: ToolRegistry(), recorder: service);
    addTearDown(harness.dispose);
    harness.onContextChanged = () =>
        service.saveContextState(harness.exportContextState());
    harness.addSystemInstruction('共同历史');
    harness.memory.addNote('共同笔记');
    harness.memoryChanged();
    final first = harness.addSystemInstruction('分支 A');
    final oldId = service.entryIdForMessage(1)!;
    harness.memory.addNote('仅 A 可见');
    harness.memoryChanged();
    harness.rewindBeforeMessage(first.id);
    harness.addSystemInstruction('分支 B');
    harness.memory.addNote('仅 B 可见');
    harness.memoryChanged();
    final newId = service.entryIdForMessage(1)!;
    await service.flush();
    final resumed = SessionLogService();
    await resumed.initAndLoadLatest(baseDir: tempDir.path);
    Future<void> restore(String id) async {
      final snapshot = await resumed.loadBranchAsync(id);
      harness.setMessages(snapshot!.messages);
      harness.restoreContextState(resumed.loadContextState());
    }

    await restore(oldId);
    expect(harness.memory.notes.values, ['共同笔记', '仅 A 可见']);
    await restore(newId);
    expect(harness.memory.notes.values, ['共同笔记', '仅 B 可见']);
    await resumed.flush();
    final restarted = SessionLogService();
    final active = await restarted.initAndLoadLatest(baseDir: tempDir.path);
    expect(active.snapshot!.messages.last.content, '分支 B');
    harness.setMessages(active.snapshot!.messages);
    harness.restoreContextState(active.contextState);
    expect(harness.memory.notes.values, ['共同笔记', '仅 B 可见']);
    final fork = await resumed.forkSessionFromMessage(0);
    final snapshot = await resumed.loadSessionAsync(fork!);
    harness.setMessages(snapshot!.messages);
    harness.restoreContextState(resumed.loadContextState());
    expect(harness.memory.notes.values, ['共同笔记']);
  });

  test('迟到的分叉不得覆盖之后的新会话', () async {
    service.recordMessage(userMsg('来源'));
    await service.flush();
    final pending = service.forkSessionFromMessage(0);
    service.startNewSession();
    final current = service.currentSessionId;
    await pending;
    expect(service.currentSessionId, current);
  });

  test('同步读取只使用目标会话的叶子，显式空分支不会回到文件尾', () async {
    service.recordMessage(userMsg('开头'));
    service.recordMessage(assistantMsg(content: '回答'));
    final source = service.currentSessionId!;
    await service.forkSessionFromMessage(0);
    await service.flush();
    expect(service.loadSession(source)!.messages.length, 2);
    service.rewindToMessageCount(0);
    await service.flush();
    expect(service.loadSession(source), isNull);
    expect(service.activePathEntries, isEmpty);
    expect(await service.loadSessionAsync(source), isNull);
    expect(service.loadSession(source), isNull);
  });

  for (final hasId in [true, false]) {
    test('无 parentId 的旧日志按文件顺序续写和分叉 (hasId=$hasId)', () async {
      final source = await service.createSession();
      final file = service.currentSessionFile!;
      for (final text in ['一', '二', '三']) {
        final row = jsonEncode({
          'type': 'message',
          if (hasId) 'id': 'id_$text',
          'message': {'role': 'user', 'content': text},
        });
        file.writeAsStringSync('$row\n', mode: FileMode.append);
      }
      final before = file.readAsStringSync();
      final loaded = await service.loadSessionAsync(source.id);
      expect(loaded?.messages.map((m) => m.content), ['一', '二', '三']);
      expect(file.readAsStringSync(), before);
      service.rewindToMessageCount(1);
      service.recordMessage(userMsg('新二'));
      final updated = await service.loadSessionAsync(source.id);
      expect(updated!.messages.map((m) => m.content), ['一', '新二']);
      expect(service.branchInfoForMessage(1)!.siblingPreviews, ['二', '新二']);
      final fork = await service.forkSessionFromMessage(1);
      final copy = await service.loadSessionAsync(fork!);
      expect(copy!.messages.map((m) => m.content), ['一', '新二']);
    });
  }

  test('重启接管空会话后，首条目不得挂在 session 头 id 下，分支路径仍按叶子解析', () async {
    // 空会话 (只有文件头) -> 模拟重启接管 -> 再写入
    await service.createSession();
    final restarted = SessionLogService();
    await restarted.initAndLoadLatest(baseDir: tempDir.path);
    restarted.recordMessage(userMsg('甲'));
    restarted.recordMessage(assistantMsg(content: '回甲'));
    restarted.recordMessage(userMsg('乙'));
    restarted.recordMessage(assistantMsg(content: '回乙'));
    await restarted.flush();
    restarted.rewindToMessageCount(2);
    restarted.recordMessage(userMsg('丙'));
    await restarted.flush();

    final lines = restarted.currentSessionFile!.readAsLinesSync();
    final first = jsonDecode(lines[1]) as Map<String, dynamic>;
    expect(first['parentId'], isNull);

    // 重新加载：叶子在「丙」而非文件末尾的兄弟「乙 / 回乙」
    final reloaded = SessionLogService();
    final snapshot = await reloaded.initAndLoadLatest(baseDir: tempDir.path);
    expect(snapshot.snapshot!.messages.map((m) => m.content).toList(), [
      '甲',
      '回甲',
      '丙',
    ]);
    expect(reloaded.branchInfoForMessage(2)!.count, equals(2));
  });

  test(
    'forkSessionFromMessage copies the active path into a new session',
    () async {
      service.recordMessage(userMsg('第一轮提问'));
      service.recordMessage(assistantMsg(content: '第一轮回答'));
      service.recordMessage(userMsg('第二轮提问'));
      service.recordMessage(assistantMsg(content: '第二轮回答'));
      await service.flush();
      final sourceId = service.currentSessionId!;

      final forkedId = await service.forkSessionFromMessage(2);
      expect(forkedId, isNotNull);
      expect(forkedId, isNot(equals(sourceId)));
      expect(service.currentSessionId, equals(forkedId));

      final forked = service.loadLatestSession()!;
      expect(forked.messages.map((m) => m.content).toList(), [
        '第一轮提问',
        '第一轮回答',
        '第二轮提问',
      ]);
      final header =
          jsonDecode(service.currentSessionFile!.readAsLinesSync().first)
              as Map<String, dynamic>;
      expect(header['parentSession'], isNotNull);
      expect((await service.listSessions()).length, equals(2));

      // 分叉会话内继续对话不会影响来源会话
      service.recordMessage(userMsg('分叉后的新消息'));
      await service.flush();
      expect(service.loadLatestSession()!.messages.length, equals(4));
      service.loadSession(sourceId);
      expect(service.loadLatestSession()!.messages.length, equals(4));
      expect(service.loadLatestSession()!.messages[2].content, equals('第二轮提问'));

      // 不存在的下标不产生新文件
      expect(await service.forkSessionFromMessage(99), isNull);
      expect((await service.listSessions()).length, equals(2));
    },
  );

  test(
    'deduplicates consecutive identical model_change and thinking_level_change across restarts',
    () async {
      service.recordModelChange('yuukarin', 'google/gemini-4-carbon');
      service.recordModelChange('yuukarin', 'google/gemini-4-carbon');
      service.recordThinkingLevelChange('medium');
      service.recordThinkingLevelChange('medium');
      service.recordMessage(userMsg('测试去重'));
      await service.flush();

      // 模拟应用重启后接管同一会话，再次上报相同模型与思考强度不应追加重复条目
      final restarted = SessionLogService();
      await restarted.init(baseDir: tempDir.path);
      restarted.recordModelChange('yuukarin', 'google/gemini-4-carbon');
      restarted.recordThinkingLevelChange('medium');
      // 真正变化时必须正常落盘
      restarted.recordModelChange('yuukarin', 'gemini-4-hydrogen');
      restarted.recordThinkingLevelChange('high');
      await restarted.flush();

      final lines = restarted.currentSessionFile!.readAsLinesSync();
      final entries = lines
          .skip(1)
          .map((l) => jsonDecode(l) as Map<String, dynamic>)
          .toList();
      final modelChanges = entries
          .where((e) => e['type'] == 'model_change')
          .toList();
      final thinkingChanges = entries
          .where((e) => e['type'] == 'thinking_level_change')
          .toList();
      expect(modelChanges.length, equals(2));
      expect(modelChanges[0]['modelId'], equals('google/gemini-4-carbon'));
      expect(modelChanges[1]['modelId'], equals('gemini-4-hydrogen'));
      expect(thinkingChanges.length, equals(2));
      expect(thinkingChanges[0]['thinkingLevel'], equals('medium'));
      expect(thinkingChanges[1]['thinkingLevel'], equals('high'));
    },
  );

  test(
    'persists and restores user /sys mid-conversation instructions while skipping internal system prompts',
    () async {
      service.recordMessage(
        AgentMessage(
          id: 'system_prompt',
          role: AgentRole.system,
          content: 'Internal base prompt',
        ),
      );
      service.recordMessage(userMsg('第一问'));
      service.recordMessage(
        AgentMessage(
          id: 'sys_user_12345',
          role: AgentRole.system,
          content: '后续全部用简洁中文回复',
        ),
      );
      service.recordMessage(userMsg('第二问'));
      await service.flush();

      final snap = service.loadLatestSession();
      expect(snap, isNotNull);
      expect(snap!.messages.length, equals(3));
      expect(snap.messages[0].role, equals(AgentRole.user));
      expect(snap.messages[1].id, equals('sys_user_12345'));
      expect(snap.messages[1].role, equals(AgentRole.system));
      expect(snap.messages[1].isUserSystemInstruction, isTrue);
      expect(snap.messages[1].content, equals('后续全部用简洁中文回复'));
      expect(snap.messages[2].content, equals('第二问'));

      // 回溯到前 1 条消息应同步截断 /sys 与第二问
      service.rewindToMessageCount(1);
      await service.flush();
      final rewound = service.loadLatestSession();
      expect(rewound!.messages.length, equals(1));
      expect(rewound.messages.first.content, equals('第一问'));
    },
  );

  test(
    'deleteSession prunes orphaned external attachments while preserving shared ones, and cleanupStaleTempFiles sweeps .tmp',
    () async {
      final largeImgA = base64Encode(List<int>.filled(10 * 1024, 65));
      final largeImgB = base64Encode(List<int>.filled(10 * 1024, 66));

      final s1 = await service.createSession(title: 's1');
      service.recordMessage(
        AgentMessage(
          id: 'u1',
          role: AgentRole.user,
          content: 'with two images',
          images: [
            AgentMessageImage(base64: largeImgA, mimeType: 'image/png'),
            AgentMessageImage(base64: largeImgB, mimeType: 'image/png'),
          ],
        ),
      );
      await service.flush();

      await service.createSession(title: 's2');
      service.recordMessage(
        AgentMessage(
          id: 'u2',
          role: AgentRole.user,
          content: 'shares img B',
          images: [AgentMessageImage(base64: largeImgB, mimeType: 'image/png')],
        ),
      );
      await service.flush();

      final attDir = Directory(
        '${tempDir.path}/${SessionLogService.kAttachmentsDirName}',
      );
      expect(attDir.existsSync(), isTrue);
      expect(attDir.listSync().whereType<File>().length, equals(2));

      // 删除 s1：仅属于 s1 的 imgA 应被回收，仍被 s2 引用的 imgB 必须保留
      expect(await service.deleteSession(s1.id), isTrue);
      await service.flush();
      final remaining = attDir.listSync().whereType<File>().toList();
      expect(remaining.length, equals(1));

      // 残留临时文件清理
      final staleCtxTmp = File('${tempDir.path}/foo.jsonl.context.json.tmp')
        ..writeAsStringSync('stale');
      final staleSyncTmp = File('${tempDir.path}/foo.jsonl.sync.tmp')
        ..writeAsStringSync('stale');
      final removedTmp = await service.cleanupStaleTempFiles(
        minAge: Duration.zero,
      );
      expect(removedTmp, equals(2));
      expect(staleCtxTmp.existsSync(), isFalse);
      expect(staleSyncTmp.existsSync(), isFalse);
    },
  );

  test(
    'switching to an empty session updates currentSessionId and does not append into previous session',
    () async {
      final sessionA = await service.createSession();
      service.recordMessage(userMsg('同样的开场白'));
      service.recordMessage(assistantMsg(content: 'A 的回复'));
      await service.flush();

      final sessionB = await service.createSession();
      expect(service.currentSessionId, equals(sessionB.id));

      // 先切回 A，再切回空会话 B（模拟点击历史中的空会话）
      await service.loadSessionAsync(sessionA.id);
      expect(service.currentSessionId, equals(sessionA.id));

      final emptySnap = await service.loadSessionAsync(sessionB.id);
      expect(emptySnap, isNull);
      expect(service.currentSessionId, equals(sessionB.id));

      // 在 B 中发送同样开场白，绝不能串写拼接到 A 里
      service.recordMessage(userMsg('同样的开场白'));
      service.recordMessage(assistantMsg(content: 'B 的回复'));
      await service.flush();

      final snapA = await service.loadSessionAsync(sessionA.id);
      final snapB = await service.loadSessionAsync(sessionB.id);
      expect(snapA!.messages.map((m) => m.content).toList(), [
        '同样的开场白',
        'A 的回复',
      ]);
      expect(snapB!.messages.map((m) => m.content).toList(), [
        '同样的开场白',
        'B 的回复',
      ]);
    },
  );

  test(
    'initAndLoadLatest restores preferredSessionId instead of newest file, falling back if missing',
    () async {
      final older = await service.createSession(title: '较早会话');
      service.recordMessage(userMsg('旧会话内容'));
      await service.flush();

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final newer = await service.createSession(title: '最新会话');
      service.recordMessage(userMsg('新会话内容'));
      await service.flush();

      final restarted = SessionLogService();
      final restored = await restarted.initAndLoadLatest(
        baseDir: tempDir.path,
        preferredSessionId: older.id,
      );
      expect(restarted.currentSessionId, equals(older.id));
      expect(restored.snapshot!.messages.single.content, equals('旧会话内容'));

      // 首选会话已被删除时回退到最新会话
      final fallbackSvc = SessionLogService();
      final fallback = await fallbackSvc.initAndLoadLatest(
        baseDir: tempDir.path,
        preferredSessionId: 'deleted-session-id',
      );
      expect(fallbackSvc.currentSessionId, equals(newer.id));
      expect(fallback.snapshot!.messages.single.content, equals('新会话内容'));
    },
  );

  test(
    'deleteSessions removes multiple sessions in one batch and prunes orphaned attachments on flush',
    () async {
      final img1 = base64Encode(List<int>.filled(10 * 1024, 71));
      final imgKeep = base64Encode(List<int>.filled(10 * 1024, 72));

      final toDelete = <String>[];
      for (var i = 0; i < 6; i++) {
        final s = await service.createSession(title: 'batch_$i');
        if (i == 0) {
          service.recordMessage(
            AgentMessage(
              id: 'u_batch_$i',
              role: AgentRole.user,
              content: 'img',
              images: [AgentMessageImage(base64: img1, mimeType: 'image/png')],
            ),
          );
        }
        toDelete.add(s.id);
      }
      final keep = await service.createSession(title: 'keep_session');
      service.recordMessage(
        AgentMessage(
          id: 'u_keep',
          role: AgentRole.user,
          content: 'keep',
          images: [AgentMessageImage(base64: imgKeep, mimeType: 'image/png')],
        ),
      );
      await service.flush();

      final removedCount = await service.deleteSessions(toDelete);
      expect(removedCount, equals(toDelete.length));
      final remaining = await service.listSessions();
      expect(remaining.map((s) => s.id).toList(), equals([keep.id]));

      await service.flush();
      final attDir = Directory(
        '${tempDir.path}/${SessionLogService.kAttachmentsDirName}',
      );
      expect(attDir.listSync().whereType<File>().length, equals(1));
    },
  );

  test(
    'recordMessage defers attachment disk writes to async queue, preserves FIFO order, and completes on flushWrites',
    () async {
      final largeBytes = List<int>.generate(256 * 1024, (i) => (i * 31) & 0xFF);
      final largeB64 = base64Encode(largeBytes);
      final attDir = Directory(
        '${tempDir.path}/${SessionLogService.kAttachmentsDirName}',
      );

      final sw = Stopwatch()..start();
      service.recordMessage(
        AgentMessage(
          id: 'u_async_1',
          role: AgentRole.user,
          content: 'first with image',
          images: [AgentMessageImage(base64: largeB64, mimeType: 'image/png')],
        ),
      );
      service.recordMessage(assistantMsg(content: 'second text reply'));
      service.recordMessage(
        AgentMessage(
          id: 't_async_3',
          role: AgentRole.tool,
          toolCallId: 'tc_1',
          toolName: 'view_canvas_image',
          content: 'third tool image',
          imageBase64: largeB64,
          imageMimeType: 'image/png',
        ),
      );
      sw.stop();

      // 主线程 recordMessage 不再同步解码/哈希/fsync，应瞬时返回且尚未在同步调用栈上落盘
      expect(sw.elapsedMilliseconds, lessThan(50));
      expect(attDir.existsSync(), isFalse);

      // flushWrites 等待附件落盘与 JSONL 写入全部完成
      await service.flushWrites();
      expect(attDir.existsSync(), isTrue);
      expect(attDir.listSync().whereType<File>().length, equals(1));

      final snap = service.loadLatestSession();
      expect(snap, isNotNull);
      expect(snap!.messages.length, equals(3));
      expect(snap.messages[0].content, equals('first with image'));
      expect(snap.messages[0].images.single.filePath, isNotNull);
      expect(snap.messages[1].content, equals('second text reply'));
      expect(snap.messages[2].content, equals('third tool image'));
      expect(snap.messages[2].imageFilePath, isNotNull);
    },
  );

  test(
    'importSessionFiles rejects path traversal sessionIds and writes nothing outside baseDir',
    () async {
      final sandboxDir = await Directory.systemTemp.createTemp(
        'nai_session_traversal_',
      );
      final sessionsDir = Directory(p.join(sandboxDir.path, 'sessions'))
        ..createSync(recursive: true);
      final isolatedService = SessionLogService();
      await isolatedService.init(baseDir: sessionsDir.path);
      addTearDown(() async {
        await isolatedService.flush();
        if (sandboxDir.existsSync()) {
          sandboxDir.deleteSync(recursive: true);
        }
      });

      final maliciousIds = [
        'a/../../canary_session',
        '../escape',
        r'..\win_escape',
        '..',
        '.',
        'nested/sub_id',
      ];
      for (final badId in maliciousIds) {
        await expectLater(
          isolatedService.importSessionFiles(
            sessionId: badId,
            fileName: '$badId.jsonl',
            jsonlContent: '{"type":"session","id":"canary"}\n',
            contextJsonContent: '{"canary":true}',
          ),
          throwsArgumentError,
        );
      }
      await isolatedService.flush();

      expect(
        File(p.join(sandboxDir.path, 'canary_session.jsonl')).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(sandboxDir.path, 'canary_session.jsonl.context.json'),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(p.join(sandboxDir.path, 'escape.jsonl')).existsSync(),
        isFalse,
      );
      expect(sessionsDir.listSync(), isEmpty);

      // Valid UUID session ID still imports normally inside sessionsDir.
      const validId = '550e8400-e29b-41d4-a716-446655440000';
      await isolatedService.importSessionFiles(
        sessionId: validId,
        fileName: '2026-12-20_$validId.jsonl',
        jsonlContent:
            '{"type":"session","id":"$validId","timestamp":"2026-12-20T00:00:00Z"}\n',
        contextJsonContent: '{"ok":true}',
      );
      await isolatedService.flush();

      expect(
        File(
          p.join(sessionsDir.path, '2026-12-20_$validId.jsonl'),
        ).existsSync(),
        isTrue,
      );
      expect(
        File(
          p.join(sessionsDir.path, '2026-12-20_$validId.jsonl.context.json'),
        ).existsSync(),
        isTrue,
      );
    },
  );

  group('Live chat image externalization & bounded decoded byte LRU cache', () {
    setUp(resetDecodedImageByteCacheForTesting);
    tearDown(resetDecodedImageByteCacheForTesting);

    test(
      '40 user JPEGs and 10 tool PNGs release inline base64 after flush and keep decoded byte cache bounded',
      () async {
        // Configure a tight 256 KB byte cap to verify LRU eviction deterministically.
        setDecodedImageByteCacheMaxBytesForTesting(256 * 1024);
        var contextChanges = 0;
        var messageUpdates = 0;

        final toolPngBytes = Uint8List.fromList(
          List<int>.generate(16 * 1024, (i) => (i * 17 + 3) & 0xFF),
        );
        final toolRegistry = ToolRegistry()
          ..register(
            _ImageReturningTool(base64Payload: base64Encode(toolPngBytes)),
          );

        final harness = AgentHarness(tools: toolRegistry, recorder: service)
          ..onContextChanged = () {
            contextChanges++;
          }
          ..onMessagesUpdated = () {
            messageUpdates++;
          };

        // 40 user messages with >8 KB JPEGs
        for (var i = 0; i < 40; i++) {
          harness.provider = _ToolTriggerProvider(triggerTool: false);
          final jpegBytes = Uint8List.fromList(
            List<int>.generate(12 * 1024, (j) => ((j + i * 13) * 7) & 0xFF),
          );
          final img = AgentMessageImage.fromBytes(
            bytes: jpegBytes,
            mimeType: 'image/jpeg',
          );
          await harness.send('user img $i', images: [img]).drain<void>();
        }

        // 10 tool turns returning >8 KB PNGs
        for (var i = 0; i < 10; i++) {
          harness.provider = _ToolTriggerProvider(triggerTool: true);
          await harness.send('inspect canvas $i').drain<void>();
        }

        final contextChangesBeforeFlush = contextChanges;
        await service.flushWrites();
        // Attachment externalization notifies UI via onMessagesUpdated without
        // firing onContextChanged (avoiding redundant saveContextState writes).
        expect(contextChanges, equals(contextChangesBeforeFlush));
        expect(messageUpdates, equals(50));

        final userImageMessages = harness.messages
            .where((m) => m.role == AgentRole.user && m.images.isNotEmpty)
            .toList();
        final toolImageMessages = harness.messages
            .where((m) => m.role == AgentRole.tool && m.hasToolImage)
            .toList();

        expect(userImageMessages, hasLength(40));
        expect(toolImageMessages, hasLength(10));

        for (final msg in userImageMessages) {
          expect(msg.images.single.hasInlineBase64, isFalse);
          expect(msg.images.single.filePath, isNotNull);
          expect(File(msg.images.single.filePath!).existsSync(), isTrue);
        }
        for (final msg in toolImageMessages) {
          expect(msg.hasInlineImageBase64, isFalse);
          expect(msg.imageFilePath, isNotNull);
          expect(File(msg.imageFilePath!).existsSync(), isTrue);
        }

        expect(contextChanges, greaterThan(0));
        expect(
          debugDecodedImageByteCacheTotalBytes,
          lessThanOrEqualTo(debugDecodedImageByteCacheMaxBytes),
        );
      },
    );

    test(
      'reading 50 disk-backed images through loadBytes/bytes/loadImageBytes/imageBytes evicts old entries and reloads cleanly',
      () async {
        const capBytes = 64 * 1024;
        setDecodedImageByteCacheMaxBytesForTesting(capBytes);

        final userImages = <AgentMessageImage>[];
        final toolMessages = <AgentMessage>[];
        final expectedPayloads = <Uint8List>[];

        for (var i = 0; i < 50; i++) {
          final raw = Uint8List.fromList(
            List<int>.generate(10 * 1024, (j) => (i + j) & 0xFF),
          );
          expectedPayloads.add(raw);
          final file = File(p.join(tempDir.path, 'disk_img_$i.png'));
          await file.writeAsBytes(raw);
          if (i < 25) {
            userImages.add(AgentMessageImage(base64: '', filePath: file.path));
          } else {
            toolMessages.add(
              AgentMessage(
                id: 'tool_disk_$i',
                role: AgentRole.tool,
                imageFilePath: file.path,
              ),
            );
          }
        }

        // Read all 50 images via sync & async accessors
        for (var i = 0; i < 25; i++) {
          final loaded = i.isEven
              ? await userImages[i].loadBytes()
              : userImages[i].bytes;
          expect(loaded, equals(expectedPayloads[i]));
          expect(
            debugDecodedImageByteCacheTotalBytes,
            lessThanOrEqualTo(capBytes),
          );
        }
        for (var i = 0; i < 25; i++) {
          final loaded = i.isEven
              ? await toolMessages[i].loadImageBytes()
              : toolMessages[i].imageBytes;
          expect(loaded, equals(expectedPayloads[25 + i]));
          expect(
            debugDecodedImageByteCacheTotalBytes,
            lessThanOrEqualTo(capBytes),
          );
        }

        // Oldest entries must have been evicted, and re-reading reloads cleanly from disk.
        expect(userImages.first.cachedBytes, isNull);
        final reloadedUser = await userImages.first.loadBytes();
        expect(reloadedUser, equals(expectedPayloads.first));
        expect(
          debugDecodedImageByteCacheTotalBytes,
          lessThanOrEqualTo(capBytes),
        );

        expect(toolMessages.first.cachedImageBytes, isNull);
        final reloadedTool = await toolMessages.first.loadImageBytes();
        expect(reloadedTool, equals(expectedPayloads[25]));
        expect(
          debugDecodedImageByteCacheTotalBytes,
          lessThanOrEqualTo(capBytes),
        );
      },
    );

    test(
      'stale externalization callbacks after /clear or rewind do not mutate _messages',
      () async {
        final deferredRecorder = _DeferredExternalizationRecorder();
        final harness = AgentHarness(
          tools: ToolRegistry(),
          provider: _ToolTriggerProvider(triggerTool: false),
          recorder: deferredRecorder,
        );

        final largeImg = AgentMessageImage.fromBytes(
          bytes: Uint8List.fromList(List<int>.filled(12 * 1024, 42)),
          mimeType: 'image/png',
        );

        await harness.send('first', images: [largeImg]).drain<void>();
        expect(deferredRecorder.pendingCallbacks, hasLength(1));
        final firstCallback = deferredRecorder.pendingCallbacks.removeAt(0);

        // /clear before callback fires
        harness.clearMessages();
        firstCallback(
          const ExternalizedMessageAttachments(
            userImagePaths: {0: '/tmp/stale_after_clear.png'},
          ),
        );
        expect(harness.messages, isEmpty);

        // Send two turns, then rewind before the second turn's callback fires
        await harness.send('turn 1', images: [largeImg]).drain<void>();
        final turn1Id = harness.messages.first.id;
        await harness.send('turn 2', images: [largeImg]).drain<void>();
        expect(deferredRecorder.pendingCallbacks, hasLength(2));
        final turn2Callback = deferredRecorder.pendingCallbacks.last;

        expect(harness.rewindToMessage(turn1Id), isTrue);
        expect(harness.messages, hasLength(1));

        // Firing stale callback after rewind must not throw or mutate _messages
        turn2Callback(
          const ExternalizedMessageAttachments(
            userImagePaths: {0: '/tmp/stale_after_rewind.png'},
          ),
        );
        expect(harness.messages, hasLength(1));
        expect(harness.messages.single.id, equals(turn1Id));
        expect(harness.messages.single.images.single.filePath, isNull);
      },
    );

    test(
      'inline AgentMessageImage uses lightweight cache token (not this) and AgentHarness evicts caches on clear/set/rewind',
      () {
        final imgA = AgentMessageImage.fromBytes(
          bytes: Uint8List.fromList(List<int>.filled(4 * 1024, 1)),
          mimeType: 'image/png',
        );
        final imgB = AgentMessageImage.fromBytes(
          bytes: Uint8List.fromList(List<int>.filled(4 * 1024, 2)),
          mimeType: 'image/png',
        );
        expect(imgA.cachedBytes, isNotNull);
        expect(debugDecodedImageByteCacheContainsKey(imgA), isFalse);

        final toolMsg = AgentMessage(
          id: 'tool_inline',
          role: AgentRole.tool,
          imageBase64: base64Encode(List<int>.filled(4 * 1024, 3)),
        );
        expect(toolMsg.imageBytes, isNotNull);
        expect(toolMsg.cachedImageBytes, isNotNull);

        final msg1 = AgentMessage(
          id: 'u1',
          role: AgentRole.user,
          content: 'first',
          images: [imgA],
        );
        final msg2 = AgentMessage(
          id: 'u2',
          role: AgentRole.user,
          content: 'second',
          images: [imgB],
        );

        final harness = AgentHarness(tools: ToolRegistry());
        harness.setMessages([msg1, msg2, toolMsg]);
        expect(imgA.cachedBytes, isNotNull);
        expect(imgB.cachedBytes, isNotNull);
        expect(toolMsg.cachedImageBytes, isNotNull);

        // Rewind keeping only msg1 evicts msg2 and toolMsg but preserves msg1
        expect(harness.rewindToMessage('u1'), isTrue);
        expect(imgA.cachedBytes, isNotNull);
        expect(imgB.cachedBytes, isNull);
        expect(toolMsg.cachedImageBytes, isNull);

        // setMessages replacing msg1 with a new message evicts msg1
        final imgC = AgentMessageImage.fromBytes(
          bytes: Uint8List.fromList(List<int>.filled(4 * 1024, 4)),
          mimeType: 'image/png',
        );
        final msg3 = AgentMessage(
          id: 'u3',
          role: AgentRole.user,
          content: 'third',
          images: [imgC],
        );
        harness.setMessages([msg3]);
        expect(imgA.cachedBytes, isNull);
        expect(imgC.cachedBytes, isNotNull);

        // clearMessages evicts remaining cached entries
        harness.clearMessages();
        expect(imgC.cachedBytes, isNull);
        expect(debugDecodedImageByteCacheLength, 0);
      },
    );

    test(
      'coalesces rapid messages and context saves into a single .context.json write on flush',
      () async {
        final dir = await Directory.systemTemp.createTemp('session_coalesce_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final log = SessionLogService();
        await log.init(baseDir: dir.path);
        final beforeWrites = SessionLogService.debugContextWriteCount;

        for (var i = 0; i < 10; i++) {
          log.recordMessage(
            AgentMessage(
              id: 'm_$i',
              role: i.isEven ? AgentRole.user : AgentRole.assistant,
              content: 'turn $i',
            ),
          );
        }
        log.saveContextState({'prompt': 'v1'});
        log.saveContextState({'prompt': 'v2'});
        log.saveContextState({'prompt': 'v3'});

        await log.flush();
        expect(
          SessionLogService.debugContextWriteCount - beforeWrites,
          equals(1),
        );

        final restored = SessionLogService();
        await restored.init(baseDir: dir.path);
        final snapshot = await restored.loadSessionAsync(log.currentSessionId!);
        final contextState = restored.loadContextState();
        expect(snapshot?.messages, hasLength(10));
        expect(contextState['prompt'], equals('v3'));
      },
    );

    test(
      'prunes superseded context checkpoints to maxSavedCheckpoints while keeping active branch tips',
      () async {
        final dir = await Directory.systemTemp.createTemp('session_prune_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final log = SessionLogService();
        await log.init(baseDir: dir.path);

        // Create a branch early so we have a protected branch tip.
        log.recordMessage(
          AgentMessage(id: 'root_u', role: AgentRole.user, content: 'root'),
        );
        log.saveContextState({'branch': 'base'});
        log.recordMessage(
          AgentMessage(
            id: 'side_a',
            role: AgentRole.assistant,
            content: 'side branch tip',
          ),
        );
        log.saveContextState({'branch': 'side'});
        await log.flush();
        final sideLeafId = log.currentLeafEntryId!;

        // Rewind to root and push 40 linear checkpoints (> 32 limit).
        log.rewindToMessageCount(1);
        for (var i = 0; i < 40; i++) {
          log.recordMessage(
            AgentMessage(
              id: 'main_$i',
              role: i.isEven ? AgentRole.assistant : AgentRole.user,
              content: 'step $i',
            ),
          );
          log.saveContextState({'step': i});
        }
        await log.flush();

        final ctxFile = dir
            .listSync(recursive: true)
            .whereType<File>()
            .firstWhere((f) => f.path.endsWith('.context.json'));
        final decoded =
            jsonDecode(await ctxFile.readAsString()) as Map<String, dynamic>;
        final checkpoints =
            decoded[r'harness$branchCheckpoints'] as Map<String, dynamic>;
        expect(checkpoints.length, lessThanOrEqualTo(32));
        expect(checkpoints.containsKey(sideLeafId), isTrue);
        expect(checkpoints.containsKey(log.currentLeafEntryId), isTrue);
      },
    );

    test(
      'turnGraph builds multi-lane Git Graph with active spine on lane 0 and dashed continuation below HEAD',
      () async {
        final dir = await Directory.systemTemp.createTemp('session_graph_');
        final log = SessionLogService();
        addTearDown(() async {
          await log.flush();
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        await log.init(baseDir: dir.path);

        log.recordMessage(userMsg('根提问'));
        log.recordMessage(assistantMsg(content: '根回答'));
        log.recordMessage(userMsg('支线一提问'));
        log.recordMessage(assistantMsg(content: '支线一回答'));
        await log.flush();

        // 回退到根回答后开启主线二
        log.rewindToMessageCount(2);
        log.recordMessage(userMsg('主线二提问'));
        log.recordMessage(assistantMsg(content: '主线二回答'));
        log.recordMessage(userMsg('主线三提问'));
        log.recordMessage(assistantMsg(content: '主线三回答'));
        await log.flush();

        // 再回退到主线二回答后，使主线三成为 HEAD 下方的虚线延续
        log.rewindToMessageCount(4);
        final graph = log.turnGraph();

        expect(graph.laneCount, 2);
        expect(graph.branchCount, 2);
        expect(graph.rows.map((r) => r.node.userPreview).toList(), [
          '根提问',
          '支线一提问',
          '主线二提问',
          '主线三提问',
        ]);
        // 根提问 -> Lane 0 活跃
        expect(graph.rows[0].lane, 0);
        expect(graph.rows[0].node.isOnActivePath, isTrue);
        expect(graph.rows[0].hasBottomEdge, isTrue);
        expect(graph.rows[0].bottomEdgeActive, isTrue);

        // 支线一提问 -> Lane 1 从 Lane 0 拐出，同时 Lane 0 实线贯穿
        expect(graph.rows[1].lane, 1);
        expect(graph.rows[1].parentLane, 0);
        expect(graph.rows[1].node.isOnActivePath, isFalse);
        expect(graph.rows[1].passThroughLanes.length, 1);
        expect(graph.rows[1].passThroughLanes.first.lane, 0);
        expect(graph.rows[1].passThroughLanes.first.isActive, isTrue);

        // 主线二提问 -> Lane 0 HEAD，底部向主线三延伸虚线
        expect(graph.headRowIndex, 2);
        expect(graph.rows[2].lane, 0);
        expect(graph.rows[2].node.isHead, isTrue);
        expect(graph.rows[2].hasBottomEdge, isTrue);
        expect(graph.rows[2].bottomEdgeDashed, isTrue);

        // 主线三提问 -> Lane 0 HEAD 下方虚线延续
        expect(graph.rows[3].lane, 0);
        expect(graph.rows[3].parentEdgeDashed, isTrue);
        expect(graph.rows[3].node.isHeadContinuation, isTrue);
      },
    );
  });
}

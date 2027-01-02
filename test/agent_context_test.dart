import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/context_export_formatter.dart';
import 'package:novelai_harness/core/harness/context_memory.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/anthropic_messages.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/providers/message_transformer.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/context_memory_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/session_export_service.dart';

import 'helpers/fake_agent_harness.dart' show MockLlmProvider, TestEchoTool;

class _SummaryProvider extends LlmProvider {
  final started = Completer<void>();
  final release = Completer<void>();
  int calls = 0;
  @override
  String get modelId => 'summary-model';
  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) async* {
    calls++;
    expect(tools, isEmpty);
    if (!started.isCompleted) started.complete();
    await release.future;
    yield ContentDeltaEvent('旧任务摘要');
    yield UsageEvent(const TokenUsage(input: 100, output: 10));
  }
}

AgentHarness _harness({LlmProvider? provider}) => AgentHarness(
  tools: ToolRegistry(),
  provider: provider ?? MockLlmProvider((_, _) => [ContentDeltaEvent('答复')]),
  initialPreset: const AgentPreset(
    id: 'test',
    name: 'test',
    description: '',
    systemPrompt: 'system',
    enabledSkillIds: [],
    enabledToolNames: ['context_memory'],
  ),
);

List<AgentMessage> _history({int length = 4000}) => [
  AgentMessage(id: 'u1', role: AgentRole.user, content: 'a' * length),
  AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'b' * length),
  AgentMessage(id: 'u2', role: AgentRole.user, content: 'recent user'),
  AgentMessage(id: 'a2', role: AgentRole.assistant, content: 'recent answer'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('后台请求超时保留上下文且关闭进行中标识', () async {
    final summary = _SummaryProvider();
    final h = _harness()
      ..compactionProvider = summary
      ..compactionTimeout = const Duration(milliseconds: 20);
    h.restoreMessages(_history());
    expect(await h.compactContext(force: true), isNull);
    expect(h.contextUsage.compacting, isFalse);
    expect(h.contextUsage.error, contains('压缩失败'));
    expect(h.compactionSummary, isNull);
    summary.release.complete();
    h.dispose();
  });

  test('压缩用量独立回调，未开启记忆工具不可越权写入', () async {
    final h = _harness();
    h.restoreMessages(_history());
    String? billedModel;
    h.compactionProvider = MockLlmProvider(
      (_, _) => [
        ContentDeltaEvent('摘要'),
        UsageEvent(const TokenUsage(input: 100, output: 10)),
      ],
    );
    h.onCompactionUsage = (usage, model) {
      billedModel = model;
      expect(usage.total, 110);
    };
    expect(await h.compactContext(force: true), isNotNull);
    expect(billedModel, 'mock-model');
    h.setPreset(
      const AgentPreset(
        id: 'restricted',
        name: 'restricted',
        description: '',
        systemPrompt: '',
        enabledToolNames: [],
      ),
    );
    final result = await ContextMemoryTool(
      h,
    ).execute('x', {'action': 'add_note', 'text': '越权'});
    expect(result.isError, isTrue);
    expect(h.memory.notes, isEmpty);
    h.dispose();
  });

  test('实际用量不重复累计系统开销，中文估算不是 chars/4', () async {
    final h = _harness(
      provider: MockLlmProvider(
        (_, _) => [
          ContentDeltaEvent('答复'),
          UsageEvent(const TokenUsage(input: 700, cacheRead: 200, output: 100)),
        ],
      ),
    );
    await h.send('问').toList();
    expect(h.contextUsage.tokens, 1000);
    h.addInfoMessage('中文' * 100);
    h.memoryChanged();
    final tokensAfterInfo = h.contextUsage.tokens;
    expect(tokensAfterInfo, lessThan(200));
    h.addSystemInstruction('中文' * 100);
    h.memoryChanged();
    expect(h.contextUsage.tokens, greaterThan(200));
    expect(h.contextUsage.tokens, lessThan(1000));
    h.dispose();
  });

  test('自动后台压缩不阻塞主回复，压缩模型独立且单飞', () async {
    final summary = _SummaryProvider();
    final h = _harness()
      ..contextWindowTokens = 2900
      ..compactionReserveTokens = 300
      ..compactionKeepRecentTokens = 100
      ..compactionProvider = summary;
    h.restoreMessages(_history());
    final events = await h.send('新任务').toList();
    expect(events.whereType<TurnEndEvent>(), hasLength(1));
    await summary.started.future;
    expect(h.contextUsage.compacting, isTrue);
    final pending = h.compactContext(force: true);
    expect(summary.calls, 1);
    summary.release.complete();
    expect(await pending, isNotNull);
    await Future<void>.delayed(Duration.zero);
    expect(h.contextUsage.compacting, isFalse);
    expect(h.compactionSummary, '旧任务摘要');
    expect(h.messages.last.content, '答复');
    h.dispose();
  });

  test('切换会话或回溯会取消旧后台任务，晚到结果不得提交', () async {
    for (final rewind in [false, true]) {
      final summary = _SummaryProvider();
      final h = _harness()..compactionProvider = summary;
      h.restoreMessages(_history());
      final pending = h.compactContext(force: true);
      await summary.started.future;
      if (rewind) {
        h.rewindToMessage('a1');
      } else {
        h.setMessages([]);
      }
      summary.release.complete();
      expect(await pending, isNull);
      expect(h.compactionSummary, isNull);
      expect(h.contextUsage.compacting, isFalse);
      h.dispose();
    }
  });

  test('压缩错误保留原文；到达硬阈值不发送超窗主请求', () async {
    var mainCalls = 0;
    final h =
        _harness(
            provider: MockLlmProvider((_, _) {
              mainCalls++;
              return [ContentDeltaEvent('答复')];
            }),
          )
          ..contextWindowTokens = 1000
          ..compactionKeepRecentTokens = 100
          ..compactionProvider = MockLlmProvider(
            (_, _) => [const ErrorEvent('失败')],
          );
    h.restoreMessages(_history());
    final events = await h.send('新任务').toList();
    expect(mainCalls, 0);
    final error = events.whereType<ErrorEvent>().single;
    expect(error.code, HarnessErrorCode.contextWindowInsufficient);
    expect(h.compactionSummary, isNull);
    expect(h.contextUsage.error, contains('压缩失败'));
    expect(h.messages, hasLength(5));
    h.dispose();
  });

  test('笔记增删、编号释放与原文读取保持工具调用完整', () async {
    List<AgentMessage> request = [];
    var step = 0;
    late final AgentHarness h;
    h = _harness(
      provider: MockLlmProvider((messages, _) {
        step++;
        request = messages;
        if (step == 1) {
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'note_1',
                name: 'context_memory',
                arguments: {'action': 'add_note', 'text': '重要结论'},
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('新答复')];
      }),
    );
    final tool = ContextMemoryTool(h);
    h.tools.register(tool);
    h.restoreMessages([
      AgentMessage(id: 'u1', role: AgentRole.user, content: '不可删除的用户约束'),
      AgentMessage(
        id: 'a1',
        role: AgentRole.assistant,
        content: '旧回复',
        toolCalls: [const ToolCall(id: 'call', name: 'test', arguments: {})],
      ),
      AgentMessage(
        id: 't1',
        role: AgentRole.tool,
        toolCallId: 'call',
        content: '旧工具结果',
      ),
      AgentMessage(id: 'u2', role: AgentRole.user, content: '新任务'),
    ]);
    await h.send('记下结论').toList();
    expect(
      (await tool.execute('x', {'action': 'forget_reply', 'id': 1})).isError,
      isFalse,
    );
    await h.send('继续').toList();
    expect(request.any((m) => m.id == 't1'), isFalse);
    expect(request.firstWhere((m) => m.id == 'a1').toolCalls, isNull);
    expect(request.any((m) => m.content.contains('重要结论')), isTrue);
    expect(request.any((m) => m.content == '不可删除的用户约束'), isTrue);
    expect(h.messages.any((m) => m.content == '旧工具结果'), isTrue);
    final read = await tool.execute('x', {'action': 'read_reply', 'id': 1});
    expect(read.content, contains('旧工具结果'));
    // 工具结果不得带 [回复 #N] 标记形态，避免它在对话气泡里以标记样式露面
    expect(read.content.contains('[回复 #'), isFalse);
    expect(h.messages.last.replyNumber, 4);
    expect(
      (await tool.execute('x', {'action': 'delete_note', 'id': 1})).isError,
      isFalse,
    );
    expect(h.memory.notes, isEmpty);
    expect(
      (await tool.execute('x', {'action': 'forget_reply', 'id': 4})).isError,
      isTrue,
    );
    expect(
      (await tool.execute('x', {'action': 'delete_note', 'id': 99})).isError,
      isTrue,
    );
    h.dispose();
  });

  test('context_memory 拒绝错误的删除参数，保留整批笔记', () async {
    final h = _harness();
    addTearDown(h.dispose);
    final tool = ContextMemoryTool(h);
    h.memory.addNote('甲');
    h.memory.addNote('乙');
    for (final args in [
      {'action': 'delete_note', 'id': '1.5'},
      {
        'action': 'delete_note',
        'ids': [1, 2.5],
      },
      {
        'action': ['delete_note'],
        'id': 1,
      },
      {'action': 'delete_note', 'id': 1, 'offset': -0.5},
    ]) {
      final result = await tool.execute('delete', args);
      expect(h.memory.notes, {1: '甲', 2: '乙'}, reason: '$args');
      expect(result.isError, isTrue, reason: '$args');
    }
    final valid = await tool.execute('delete', {
      'action': 'delete_note',
      'ids': ['1', 2],
    });
    expect(valid.isError, isFalse);
    expect(h.memory.notes, isEmpty);
  });

  test('批量清理：ids 一次释放复数回复、复数笔记与复数读取', () async {
    final h = _harness();
    h.restoreMessages([
      AgentMessage(id: 'u1', role: AgentRole.user, content: '第一轮要求'),
      AgentMessage(id: 'a1', role: AgentRole.assistant, content: '旧回复一'),
      AgentMessage(id: 'u2', role: AgentRole.user, content: '第二轮要求'),
      AgentMessage(id: 'a2', role: AgentRole.assistant, content: '旧回复二'),
      AgentMessage(id: 'u3', role: AgentRole.user, content: '当前轮要求'),
    ]);
    final tool = ContextMemoryTool(h);

    // 复数笔记一次保存
    final added = await tool.execute('x', {
      'action': 'add_note',
      'texts': ['结论甲', '结论乙'],
    });
    expect(added.isError, isFalse);
    expect(h.memory.notes.length, 2);
    expect(added.content, contains('#1'));
    expect(added.content, contains('#2'));

    // 复数读取：一次拿到两条回复的原文
    final read = await tool.execute('x', {
      'action': 'read_reply',
      'ids': [1, 2],
    });
    expect(read.isError, isFalse);
    expect(read.content, contains('旧回复一'));
    expect(read.content, contains('旧回复二'));

    // 复数释放：不存在的编号只作为部分失败提示，不阻断本次调用
    final forgotten = await tool.execute('x', {
      'action': 'forget_reply',
      'ids': [1, 2, 99],
    });
    expect(forgotten.isError, isFalse);
    expect(h.memory.forgottenReplies, containsAll(<int>[1, 2]));
    expect(forgotten.content, contains('#99'));

    // 复数删除：仍保留编号与不存在的部分提示
    final removed = await tool.execute('x', {
      'action': 'delete_note',
      'ids': [1, 2],
    });
    expect(removed.isError, isFalse);
    expect(h.memory.notes, isEmpty);

    // 全部失败（不存在或已进入摘要）的批量释放仍按错误返回
    final allBlocked = await tool.execute('x', {
      'action': 'forget_reply',
      'ids': [98, 99],
    });
    expect(allBlocked.isError, isTrue);
    expect(allBlocked.content, contains('没有可释放的回复'));

    // 全部不存在的批量删除同样报错
    final missing = await tool.execute('x', {
      'action': 'delete_note',
      'ids': [42, 43],
    });
    expect(missing.isError, isTrue);
    h.dispose();
  });

  test('请求侧不再向普通回复注入回复标记前缀，入库仍剥离模型回显', () async {
    List<AgentMessage> request = [];
    final h = _harness(
      provider: MockLlmProvider((messages, _) {
        request = messages;
        return [ContentDeltaEvent('[回复 #9]\n[回复 #9]\n正文')];
      }),
    );
    h.restoreMessages([
      AgentMessage(id: 'u1', role: AgentRole.user, content: '问'),
      AgentMessage(
        id: 'a1',
        role: AgentRole.assistant,
        content: '[回复 #1]\n[回复 #1]\n旧正文',
      ),
    ]);
    expect(h.messages.firstWhere((m) => m.id == 'a1').content, '旧正文');
    await h.send('继续').toList();
    final old = request.firstWhere((m) => m.id == 'a1');
    expect(old.content, '旧正文');
    expect(h.messages.last.content, '正文');
    expect(h.messages.last.replyNumber, 2);
    h.dispose();
  });

  test('正文任意位置的回复标记都被全量剥离 (变体/加粗/缺括号)', () {
    expect(ReplyMarker.strip('[回复 #1]\n正文'), '正文');
    expect(ReplyMarker.strip('[回复 #1]\n\n[回复 #1]\n正文'), '正文');
    expect(ReplyMarker.strip('正文\n[回复 #2]\n更多'), '正文\n\n更多');
    expect(ReplyMarker.strip('**[回复 #3]** 正文'), '正文');
    expect(ReplyMarker.strip('[回复#4]正文'), '正文');
    expect(ReplyMarker.strip('[回复 #5'), '');
    expect(ReplyMarker.strip('先看[回复 #9]再回答'), '先看再回答');
    expect(ReplyMarker.strip('没有标记的正文 #5'), '没有标记的正文 #5');
    // AgentHarness 上的同名静态方法保持向后兼容
    expect(AgentHarness.stripReplyMarkers('[回复 #1]\n正文'), '正文');
  });

  test('标记被切碎后剩下的孤立右括号也一并清掉 (仅括号数失衡时)', () {
    expect(ReplyMarker.strip(']\n正文'), '正文');
    expect(ReplyMarker.strip('正文]'), '正文');
    expect(ReplyMarker.strip(']** 正文'), '正文');
    expect(ReplyMarker.strip('**[回复 #7]** 好的]'), '好的');
    // 成对括号的正常正文不能被动，包括 Markdown 链接与引用
    expect(ReplyMarker.strip('参考 [3]'), '参考 [3]');
    expect(ReplyMarker.strip('见 [文档](https://x.y)'), '见 [文档](https://x.y)');
    expect(ReplyMarker.strip('正文**'), '正文**');
    expect(ReplyMarker.strip('- [x] 已完成\n- [ ] 未完成'), '- [x] 已完成\n- [ ] 未完成');
  });

  test('恢复旧会话时清洗正文里任意位置的回复标记', () {
    final h = _harness();
    h.restoreMessages([
      AgentMessage(id: 'u1', role: AgentRole.user, content: '问'),
      AgentMessage(
        id: 'a1',
        role: AgentRole.assistant,
        content: '[回复 #1]正文\n[回复 #1]\n[回复 #1]更多',
      ),
    ]);
    expect(h.messages[1].content, '正文\n\n更多');
    h.dispose();
  });

  test('流式增量与落库正文都不留回复标记残渣 (任意分块方式)', () async {
    // 流式与整段剥离的分工：
    // - 带右括号的完整标记：任何时候都可即时剥；
    // - 「[回复 #7」这类缺括号形态：只有确定后面不会再补上括号时才能剥，
    //   否则晚到的「]」会变成孤立残渣（旧版就是在这里漏出「]」的）。
    Future<(String, String)> run(List<String> chunks) async {
      final h = _harness(
        provider: MockLlmProvider(
          (_, _) => [for (final c in chunks) ContentDeltaEvent(c)],
        ),
      );
      final events = await h.send('hi').toList();
      final streamed = events
          .whereType<ContentDeltaEvent>()
          .map((e) => e.delta)
          .join();
      final stored = h.messages.last.content;
      h.dispose();
      return (streamed, stored);
    }

    const cases = <List<String>, String>{
      ['[回复 #7]\n好的']: '好的',
      ['[回复 #7', ']', '\n好的']: '好的',
      ['[回', '复 #7]', '\n好的']: '好的',
      ['[回复 #7 ', '好的']: '好的',
      ['好的[回复 #7]']: '好的',
      ['好的', '[回复 #7', ']']: '好的',
      ['**[回复 #7', ']**', ' 好的']: '好的',
      ['[回复 #3]', '\n一\n', '[回复 #4', ']', '\n二']: '一\n\n二',
      ['[回复　＃１２]\n好的']: '好的',
      ['[回', '复 #7]\n好的，继续', '[回复 #8]', '完成']: '好的，继续完成',
      // 被流截断的半个标记：整段丢弃
      ['说明', '[回复 #12']: '说明',
      // 尾部的 `**` 是正常 Markdown，不能被当成残标吃掉
      ['正文**']: '正文**',
      // 切碎后只剩孤立右括号的残渣也不能漏
      ['好的[回复 #7', ']']: '好的',
      ['[回复 #8', ']', '\n结尾]']: '结尾',
    };

    for (final entry in cases.entries) {
      final (streamed, stored) = await run(entry.key);
      expect(streamed, entry.value, reason: '流式: ${entry.key}');
      expect(stored, entry.value, reason: '落库: ${entry.key}');
    }
  });

  test('多轮工具调用下标记不增殖：模型回显被剥离且请求侧不再注入标记前缀', () async {
    final tools = ToolRegistry()..register(TestEchoTool());
    final snapshots = <List<AgentMessage>>[];
    final provider = MockLlmProvider((messages, _) {
      snapshots.add(messages);
      if (snapshots.length <= 3) {
        return [
          ContentDeltaEvent('[回复 #99]\n干活[回复 #99]\n'),
          ToolCallEvent(
            ToolCall(
              id: 'call_${snapshots.length}',
              name: 'echo_test',
              arguments: {'text': 'x'},
            ),
          ),
        ];
      }
      return [ContentDeltaEvent('[回复 #99]\n[回复 #99]\n最终答复')];
    });
    final h = AgentHarness(
      tools: tools,
      provider: provider,
      initialPreset: const AgentPreset(
        id: 'test',
        name: 'test',
        description: '',
        systemPrompt: 'system',
        enabledSkillIds: [],
        enabledToolNames: ['echo_test'],
      ),
    );
    final events = await h.send('开始').toList();

    // UI 侧：流式增量与落库正文都不含标记
    final streamed = events
        .whereType<ContentDeltaEvent>()
        .map((e) => e.delta)
        .join();
    expect(streamed.contains('回复 #'), isFalse);
    for (final m in h.messages) {
      expect(m.content.contains('回复 #'), isFalse, reason: m.id);
    }

    // 请求侧：不再主动注入回复标记前缀，确保模型回显也不会在多轮中增殖
    final marker = RegExp(r'\[回复 #\d+\]');
    for (final request in snapshots) {
      final assistants = request
          .where((m) => m.role == AgentRole.assistant)
          .toList();
      for (final m in assistants) {
        expect(
          marker.allMatches(m.content).length,
          0,
          reason: '回复 #${m.replyNumber}: ${m.content}',
        );
      }
    }
    h.dispose();
  });

  test('compressVisionImage 将高分辨率 PNG 缩放至上限内并重编码为紧凑 JPEG', () async {
    final source = img.Image(width: 1600, height: 1200, numChannels: 4);
    for (var y = 0; y < source.height; y += 4) {
      for (var x = 0; x < source.width; x += 4) {
        final r = x * 255 ~/ source.width;
        final g = y * 255 ~/ source.height;
        final b = (x + y) * 127 ~/ (source.width + source.height);
        source.setPixelRgba(x, y, r, g, b, 255);
      }
    }
    final pngBytes = Uint8List.fromList(img.encodePng(source));

    final payload = await compressVisionImage(pngBytes);
    expect(payload.mimeType, 'image/jpeg');
    expect(payload.bytes.length, lessThan(pngBytes.length));

    final decoded = img.decodeImage(payload.bytes);
    expect(decoded, isNotNull);
    expect(decoded!.width, 1024);
    expect(decoded.height, 768);
  });

  test(
    '单次 send 内工具图超过 maxActiveToolImagesPerSend 时仅保留最近 N 张并保留用户附件图',
    () async {
      final tools = ToolRegistry()..register(_VisionImageTool());
      final snapshots = <List<AgentMessage>>[];
      var turn = 0;
      final provider = MockLlmProvider((messages, _) {
        snapshots.add(List.of(messages));
        turn++;
        if (turn <= 4) {
          return [
            ToolCallEvent(
              ToolCall(
                id: 'img_call_$turn',
                name: 'vision_tool',
                arguments: {'index': turn},
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('全部处理完成')];
      });

      final h = AgentHarness(
        tools: tools,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'test',
          name: 'test',
          description: '',
          systemPrompt: 'system',
          enabledSkillIds: [],
          enabledToolNames: ['vision_tool'],
        ),
      )..maxActiveToolImagesPerSend = 2;
      addTearDown(h.dispose);

      await h
          .send(
            '看这些图',
            images: const [
              AgentMessageImage(
                base64: 'VVNFUl9JTUdfMQ==',
                mimeType: 'image/jpeg',
              ),
            ],
          )
          .toList();

      final finalRequest = snapshots.last;
      final userMsg = finalRequest.firstWhere((m) => m.role == AgentRole.user);
      expect(userMsg.images.single.base64, 'VVNFUl9JTUdfMQ==');

      final toolMsgs = finalRequest
          .where((m) => m.role == AgentRole.tool)
          .toList();
      expect(toolMsgs, hasLength(4));
      expect(toolMsgs[0].hasVisionImages, isFalse);
      expect(toolMsgs[1].hasVisionImages, isFalse);
      expect(toolMsgs[2].hasVisionImages, isTrue);
      expect(toolMsgs[3].hasVisionImages, isTrue);
    },
  );

  test(
    'AgentHarness.send 经 run_pipeline 失败后，Anthropic 最终请求仅编码可发给模型的视觉图并保留聊天原图',
    () async {
      final tools = ToolRegistry()..register(const _RoutedStepTool());
      tools.register(RunPipelineTool(registry: tools));

      final snapshots = <List<AgentMessage>>[];
      var round = 0;
      final provider = MockLlmProvider((messages, _) {
        snapshots.add(List.of(messages));
        round++;
        if (round == 1) {
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'pipe_err_1',
                name: 'run_pipeline',
                arguments: {
                  'steps': [
                    {
                      'id': 's1',
                      'tool': 'routed_step_tool',
                      'args': {
                        'tag': 'VISION_STEP_1',
                        'displayInChat': false,
                        'sendImageToLlm': true,
                      },
                    },
                    {
                      'id': 's2',
                      'tool': 'routed_step_tool',
                      'args': {
                        'tag': 'CHAT_ONLY_STEP_2',
                        'displayInChat': true,
                        'sendImageToLlm': false,
                      },
                    },
                    {
                      'id': 's3',
                      'tool': 'routed_step_tool',
                      'args': {'fail': true},
                    },
                  ],
                },
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('已处理失败流水线')];
      });

      final h = AgentHarness(
        tools: tools,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'test',
          name: 'test',
          description: '',
          systemPrompt: 'system',
          enabledSkillIds: [],
          enabledToolNames: ['run_pipeline', 'routed_step_tool'],
        ),
      );
      addTearDown(h.dispose);

      await h.send('执行混合路由流水线').toList();

      final transformed = transformMessagesForTarget(
        snapshots.last,
        targetProvider: 'anthropic',
        targetModel: 'claude-sonnet-4-5',
        supportsVision: true,
        allowImagesInErrorToolResult: false,
      );
      final preloaded = await preloadMessageImagesBase64(transformed);
      final encoded = AnthropicMessages.encodeMessages(
        transformed,
        preloadedBase64: preloaded,
      );

      final imagePayloads = _collectAnthropicImageData(encoded.messages);
      expect(imagePayloads, ['VISION_STEP_1']);

      final storedToolMsg = h.messages.firstWhere(
        (m) => m.role == AgentRole.tool && m.toolCallId == 'pipe_err_1',
      );
      expect(storedToolMsg.isError, isTrue);
      expect(storedToolMsg.visionToolImages, hasLength(1));
      expect(storedToolMsg.chatDisplayImages, hasLength(1));
      expect(storedToolMsg.chatDisplayImages.single.base64, 'CHAT_ONLY_STEP_2');
      expect(storedToolMsg.resolvedToolImages, hasLength(2));
    },
  );

  test(
    '单条 run_pipeline 多图与混合路由在开关 retainedHistoryImages 时均严格受 maxActiveToolImagesPerSend 约束',
    () async {
      for (final retained in [0, 3]) {
        // 场景 A：单条 run_pipeline 连续 5 步各返回 1 张视觉图
        {
          final tools = ToolRegistry()..register(const _RoutedStepTool());
          tools.register(RunPipelineTool(registry: tools));
          final snapshots = <List<AgentMessage>>[];
          var round = 0;
          final provider = MockLlmProvider((messages, _) {
            snapshots.add(List.of(messages));
            round++;
            if (round == 1) {
              return [
                ToolCallEvent(
                  ToolCall(
                    id: 'pipe_5_imgs',
                    name: 'run_pipeline',
                    arguments: {
                      'steps': [
                        for (var k = 1; k <= 5; k++)
                          {
                            'id': 's$k',
                            'tool': 'routed_step_tool',
                            'args': {
                              'tag': 'PIPE_V$k',
                              'displayInChat': false,
                              'sendImageToLlm': true,
                            },
                          },
                      ],
                    },
                  ),
                ),
              ];
            }
            return [ContentDeltaEvent('完成')];
          });

          final h =
              AgentHarness(
                  tools: tools,
                  provider: provider,
                  initialPreset: const AgentPreset(
                    id: 'test',
                    name: 'test',
                    description: '',
                    systemPrompt: 'system',
                    enabledSkillIds: [],
                    enabledToolNames: ['run_pipeline', 'routed_step_tool'],
                  ),
                )
                ..maxActiveToolImagesPerSend = 2
                ..retainedHistoryImages = retained;
          addTearDown(h.dispose);

          await h
              .send(
                '跑 5 步看图',
                images: const [
                  AgentMessageImage(
                    base64: 'USER_ATTACH_1',
                    mimeType: 'image/jpeg',
                  ),
                ],
              )
              .toList();

          final transformed = transformMessagesForTarget(
            snapshots.last,
            targetProvider: 'anthropic',
            targetModel: 'claude-sonnet-4-5',
            supportsVision: true,
            allowImagesInErrorToolResult: false,
          );
          final encoded = AnthropicMessages.encodeMessages(transformed);
          final allImages = _collectAnthropicImageData(encoded.messages);
          expect(allImages, [
            'USER_ATTACH_1',
            'PIPE_V4',
            'PIPE_V5',
          ], reason: 'retainedHistoryImages=$retained');

          final storedToolMsg = h.messages.firstWhere(
            (m) => m.role == AgentRole.tool && m.toolCallId == 'pipe_5_imgs',
          );
          expect(storedToolMsg.resolvedToolImages, hasLength(5));
          expect(storedToolMsg.visionToolImages, hasLength(5));
        }

        // 场景 B：单条 run_pipeline 混合路由（视觉图与仅聊天图交错）
        {
          final tools = ToolRegistry()..register(const _RoutedStepTool());
          tools.register(RunPipelineTool(registry: tools));
          final snapshots = <List<AgentMessage>>[];
          var round = 0;
          final provider = MockLlmProvider((messages, _) {
            snapshots.add(List.of(messages));
            round++;
            if (round == 1) {
              return [
                ToolCallEvent(
                  const ToolCall(
                    id: 'pipe_mixed_5',
                    name: 'run_pipeline',
                    arguments: {
                      'steps': [
                        {
                          'id': 's1',
                          'tool': 'routed_step_tool',
                          'args': {
                            'tag': 'MIX_V1',
                            'displayInChat': false,
                            'sendImageToLlm': true,
                          },
                        },
                        {
                          'id': 's2',
                          'tool': 'routed_step_tool',
                          'args': {
                            'tag': 'MIX_CHAT_1',
                            'displayInChat': true,
                            'sendImageToLlm': false,
                          },
                        },
                        {
                          'id': 's3',
                          'tool': 'routed_step_tool',
                          'args': {
                            'tag': 'MIX_V2',
                            'displayInChat': false,
                            'sendImageToLlm': true,
                          },
                        },
                        {
                          'id': 's4',
                          'tool': 'routed_step_tool',
                          'args': {
                            'tag': 'MIX_CHAT_2',
                            'displayInChat': true,
                            'sendImageToLlm': false,
                          },
                        },
                        {
                          'id': 's5',
                          'tool': 'routed_step_tool',
                          'args': {
                            'tag': 'MIX_V3',
                            'displayInChat': false,
                            'sendImageToLlm': true,
                          },
                        },
                      ],
                    },
                  ),
                ),
              ];
            }
            return [ContentDeltaEvent('完成')];
          });

          final h =
              AgentHarness(
                  tools: tools,
                  provider: provider,
                  initialPreset: const AgentPreset(
                    id: 'test',
                    name: 'test',
                    description: '',
                    systemPrompt: 'system',
                    enabledSkillIds: [],
                    enabledToolNames: ['run_pipeline', 'routed_step_tool'],
                  ),
                )
                ..maxActiveToolImagesPerSend = 2
                ..retainedHistoryImages = retained;
          addTearDown(h.dispose);

          await h.send('跑混合路由').toList();

          final transformed = transformMessagesForTarget(
            snapshots.last,
            targetProvider: 'anthropic',
            targetModel: 'claude-sonnet-4-5',
            supportsVision: true,
            allowImagesInErrorToolResult: false,
          );
          final encoded = AnthropicMessages.encodeMessages(transformed);
          final allImages = _collectAnthropicImageData(encoded.messages);
          expect(allImages, [
            'MIX_V2',
            'MIX_V3',
          ], reason: 'retainedHistoryImages=$retained');

          final storedToolMsg = h.messages.firstWhere(
            (m) => m.role == AgentRole.tool && m.toolCallId == 'pipe_mixed_5',
          );
          expect(storedToolMsg.resolvedToolImages, hasLength(5));
          expect(
            storedToolMsg.chatDisplayImages.map((img) => img.base64).toList(),
            ['MIX_CHAT_1', 'MIX_CHAT_2'],
          );
          expect(storedToolMsg.visionToolImages, hasLength(3));
        }
      }
    },
  );

  test(
    '多条工具结果共享 maxActiveToolImagesPerSend 预算并支持部分保留（开关 retainedHistoryImages）',
    () async {
      for (final retained in [0, 3]) {
        final tools = ToolRegistry()..register(const _RoutedStepTool());
        tools.register(RunPipelineTool(registry: tools));
        final snapshots = <List<AgentMessage>>[];
        var round = 0;
        final provider = MockLlmProvider((messages, _) {
          snapshots.add(List.of(messages));
          round++;
          if (round == 1) {
            return [
              ToolCallEvent(
                const ToolCall(
                  id: 'pipe_a',
                  name: 'run_pipeline',
                  arguments: {
                    'steps': [
                      {
                        'id': 'a1',
                        'tool': 'routed_step_tool',
                        'args': {
                          'tag': 'IMG_A1',
                          'displayInChat': false,
                          'sendImageToLlm': true,
                        },
                      },
                      {
                        'id': 'a2',
                        'tool': 'routed_step_tool',
                        'args': {
                          'tag': 'IMG_A2',
                          'displayInChat': false,
                          'sendImageToLlm': true,
                        },
                      },
                    ],
                  },
                ),
              ),
            ];
          }
          if (round == 2) {
            return [
              ToolCallEvent(
                const ToolCall(
                  id: 'pipe_b',
                  name: 'run_pipeline',
                  arguments: {
                    'steps': [
                      {
                        'id': 'b1',
                        'tool': 'routed_step_tool',
                        'args': {
                          'tag': 'IMG_B1',
                          'displayInChat': false,
                          'sendImageToLlm': true,
                        },
                      },
                      {
                        'id': 'b2',
                        'tool': 'routed_step_tool',
                        'args': {
                          'tag': 'IMG_B2',
                          'displayInChat': false,
                          'sendImageToLlm': true,
                        },
                      },
                    ],
                  },
                ),
              ),
            ];
          }
          return [ContentDeltaEvent('完成')];
        });

        final h =
            AgentHarness(
                tools: tools,
                provider: provider,
                initialPreset: const AgentPreset(
                  id: 'test',
                  name: 'test',
                  description: '',
                  systemPrompt: 'system',
                  enabledSkillIds: [],
                  enabledToolNames: ['run_pipeline', 'routed_step_tool'],
                ),
              )
              ..maxActiveToolImagesPerSend = 3
              ..retainedHistoryImages = retained;
        addTearDown(h.dispose);

        await h.send('两次流水线').toList();

        final transformed = transformMessagesForTarget(
          snapshots.last,
          targetProvider: 'anthropic',
          targetModel: 'claude-sonnet-4-5',
          supportsVision: true,
          allowImagesInErrorToolResult: false,
        );
        final encoded = AnthropicMessages.encodeMessages(transformed);
        final allImages = _collectAnthropicImageData(encoded.messages);
        expect(allImages, [
          'IMG_A2',
          'IMG_B1',
          'IMG_B2',
        ], reason: 'retainedHistoryImages=$retained');

        final storedToolMsgs = h.messages
            .where((m) => m.role == AgentRole.tool)
            .toList();
        expect(storedToolMsgs, hasLength(2));
        expect(storedToolMsgs[0].resolvedToolImages, hasLength(2));
        expect(storedToolMsgs[1].resolvedToolImages, hasLength(2));
      }
    },
  );
  group('上下文片段导出与图文资产打包', () {
    Uint8List makeTinyPng() {
      final canvas = img.Image(width: 2, height: 2);
      return Uint8List.fromList(img.encodePng(canvas));
    }

    List<AgentMessage> buildSampleConversation(Uint8List pngBytes) {
      final b64 = base64Encode(pngBytes);
      return [
        AgentMessage(
          id: 'u1',
          role: AgentRole.user,
          content: '第一轮问题',
          images: [
            AgentMessageImage(
              base64: b64,
              mimeType: 'image/png',
              fileName: 'ref.png',
            ),
          ],
        ),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          replyNumber: 1,
          thoughts: '内部思考1',
          content: '[回复 #1]\n第一轮回答',
          toolCalls: const [
            ToolCall(
              id: 'tc1',
              name: 'send_chat_image',
              arguments: {'caption': '预览图'},
            ),
          ],
        ),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'tc1',
          toolName: 'send_chat_image',
          content: '已发送预览图',
          imageBase64: b64,
          imageMimeType: 'image/png',
          displayInChat: true,
        ),
        AgentMessage(
          id: 't1_hidden',
          role: AgentRole.tool,
          toolCallId: 'tc1',
          toolName: 'inspect_canvas',
          content: '内部截图不进聊天区',
          imageBase64: b64,
          imageMimeType: 'image/png',
          displayInChat: false,
        ),
        AgentMessage(id: 'u2', role: AgentRole.user, content: '第二轮问题'),
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          replyNumber: 2,
          content: '第二轮回答',
        ),
      ];
    }

    test('ContextExportFormatter 轮次切分、切片筛选与 Markdown/JSON 格式化', () {
      final png = makeTinyPng();
      final messages = buildSampleConversation(png);

      final turns = ContextExportFormatter.groupTurns(messages);
      expect(turns, hasLength(2));
      expect(turns[0].turnIndex, 1);
      expect(turns[0].replyNumbers, [1]);
      // 用户附件 1 张 + displayInChat 工具图 1 张（不含 displayInChat=false 的隐藏图）
      expect(turns[0].chatImageCount, 2);
      expect(turns[1].turnIndex, 2);
      expect(turns[1].replyNumbers, [2]);
      expect(turns[1].chatImageCount, 0);

      final lastOne = ContextExportFormatter.selectMessages(
        messages,
        lastTurns: 1,
      );
      expect(lastOne.map((m) => m.id), ['u2', 'a2']);

      final byReply = ContextExportFormatter.selectMessages(
        messages,
        replyIds: const [1],
      );
      expect(byReply.map((m) => m.id), ['u1', 'a1', 't1', 't1_hidden']);

      final md = ContextExportFormatter.formatMarkdown(
        byReply,
        includeThoughts: true,
        includeToolCalls: true,
        messageImagePaths: {
          'u1': {0: 'images/chat_01_ref.png'},
          't1': {0: 'images/chat_02_chat.png'},
        },
        title: '测试上下文',
      );
      expect(md, contains('# 测试上下文'));
      expect(md, contains('- Messages: `4`'));
      expect(md, contains('内部思考1'));
      expect(md, contains('![ref.png](images/chat_01_ref.png)'));
      expect(md, contains('![chat_image_1](images/chat_02_chat.png)'));
      expect(md, isNot(contains('[回复 #1]')));

      // includeToolCalls=false 时 Markdown 头部计数与 JSON messageCount 严格一致，且不泄露工具正文
      final mdNoTools = ContextExportFormatter.formatMarkdown(
        byReply,
        includeThoughts: false,
        includeToolCalls: false,
      );
      expect(mdNoTools, contains('- Messages: `3`'));
      expect(mdNoTools, isNot(contains('已发送预览图')));

      final jsonDoc =
          jsonDecode(
                ContextExportFormatter.formatJson(
                  byReply,
                  includeThoughts: false,
                  includeToolCalls: false,
                ),
              )
              as Map<String, dynamic>;
      expect(jsonDoc['version'], 1);
      expect(jsonDoc['messageCount'], 3);
      final serialized = jsonDoc['messages'] as List<dynamic>;
      // t1 有 chatDisplayImages 即使 includeToolCalls=false 仍保留，t1_hidden 过滤掉
      expect(serialized.map((e) => (e as Map<String, dynamic>)['id']), [
        'u1',
        'a1',
        't1',
      ]);
      final t1Json = serialized[2] as Map<String, dynamic>;
      expect(t1Json['content'], isEmpty);
      expect(t1Json.containsKey('toolName'), isFalse);

      // 工具输出含三反引号时应动态升级围栏长度，避免击穿 Markdown 代码块
      final mdWithFence = ContextExportFormatter.formatMarkdown([
        AgentMessage(
          id: 't_fence',
          role: AgentRole.tool,
          toolName: 'workspace_files',
          content: '```dart\nprint(1);\n```',
        ),
      ]);
      expect(mdWithFence, contains('````text\n```dart\nprint(1);\n```\n````'));
    });

    test('ContextMemoryTool export_file 与 pack_assets 参数校验与回调分发', () async {
      final png = makeTinyPng();
      final h = _harness();
      h.restoreMessages(buildSampleConversation(png));

      ContextExportRequest? capturedExport;
      AssetBundleRequest? capturedBundle;
      final tool = ContextMemoryTool(
        h,
        onExportContext: (req) async {
          capturedExport = req;
          return ContextExportResult(
            relativePath: req.relativePath ?? 'context_exports/test.md',
            messageCount: req.messages.length,
            byteLength: 128,
          );
        },
        onPackAssets: (req) async {
          capturedBundle = req;
          return AssetBundleResult(
            relativePath: req.relativePath ?? 'exports/test.zip',
            messageCount: req.messages.length,
            chatImageCount: 2,
            canvasImageCount: 1,
            byteLength: 512,
            entryPaths: const ['conversation.md', 'manifest.json'],
          );
        },
      );

      final invalidRange = await tool.execute('e1', {
        'action': 'export_file',
        'from_turn': 3,
        'to_turn': 1,
      });
      expect(invalidRange.isError, isTrue);

      final exported = await tool.execute('e2', {
        'action': 'export_file',
        'last_turns': 1,
        'format': 'json',
        'path': 'notes/turn2.json',
      });
      expect(exported.isError, isFalse);
      expect(capturedExport?.format, ContextExportFormat.json);
      expect(capturedExport?.messages.map((m) => m.id), ['u2', 'a2']);

      final emptyBundle = await tool.execute('b1', {
        'action': 'pack_assets',
        'include_context': false,
        'include_chat_images': false,
        'include_canvas_images': false,
      });
      expect(emptyBundle.isError, isTrue);

      final packed = await tool.execute('b2', {
        'action': 'pack_assets',
        'from_turn': 1,
        'to_turn': 1,
        'canvas_limit': 5,
      });
      expect(packed.isError, isFalse);
      expect(capturedBundle?.canvasLimit, 5);
      expect(capturedBundle?.messages.map((m) => m.id), [
        'u1',
        'a1',
        't1',
        't1_hidden',
      ]);
      h.dispose();
    });

    test('SessionExportService 落盘防穿越校验与 ZIP 图文资产包内容验证', () async {
      final png = makeTinyPng();
      final messages = buildSampleConversation(png);
      final tempDir = await Directory.systemTemp.createTemp(
        'session_export_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      // 越界路径、裸 `..` 与目录尾斜杠必须全部被拒绝
      for (final badPath in const ['../escape.md', '..', 'exports/sub/']) {
        await expectLater(
          () => SessionExportService.saveContextToWorkspace(
            workspaceRoot: tempDir.path,
            request: ContextExportRequest(
              messages: messages,
              relativePath: badPath,
            ),
          ),
          throwsFormatException,
          reason: 'badPath=$badPath',
        );
      }

      final mdResult = await SessionExportService.saveContextToWorkspace(
        workspaceRoot: tempDir.path,
        request: ContextExportRequest(
          messages: messages,
          format: ContextExportFormat.markdown,
          relativePath: 'saved/demo',
        ),
      );
      expect(mdResult.relativePath, 'saved/demo.md');
      final savedMdFile = File('${tempDir.path}/saved/demo.md');
      expect(await savedMdFile.exists(), isTrue);
      expect(await savedMdFile.readAsString(), contains('第一轮回答'));

      // 同名二次写入不得静默覆盖，自动递增序号
      final mdResult2 = await SessionExportService.saveContextToWorkspace(
        workspaceRoot: tempDir.path,
        request: ContextExportRequest(
          messages: messages,
          format: ContextExportFormat.markdown,
          relativePath: 'saved/demo',
        ),
      );
      expect(mdResult2.relativePath, 'saved/demo_2.md');
      expect(await File('${tempDir.path}/saved/demo_2.md').exists(), isTrue);

      // 空内容打包必须拒绝，不得写出只含空 manifest 的空 ZIP
      await expectLater(
        () => SessionExportService.buildAssetBundleZip(
          messages: const [],
          includeContext: false,
          includeChatImages: false,
          canvasImages: const [],
          config: const AppConfig(),
          loadCanvasBytes: (_) async => null,
        ),
        throwsStateError,
      );

      // 同条消息第 0 张图读取失败时，第 1 张图的 ZIP 路径必须仍精准绑定到第 1 张图
      final partialImagesMsg = AgentMessage(
        id: 'u_partial',
        role: AgentRole.user,
        content: '包含损坏图与正常图',
        images: [
          const AgentMessageImage(
            base64: '',
            filePath: '/nonexistent/missing_0.png',
            mimeType: 'image/png',
            fileName: 'missing_first.png',
          ),
          AgentMessageImage(
            base64: base64Encode(png),
            mimeType: 'image/png',
            fileName: 'valid_second.png',
          ),
        ],
      );
      final partialZip = await SessionExportService.buildAssetBundleZip(
        messages: [partialImagesMsg],
        includeContext: true,
        includeChatImages: true,
        canvasImages: const [],
        config: const AppConfig(),
        loadCanvasBytes: (_) async => null,
      );
      final partialArchive = ZipDecoder().decodeBytes(partialZip.zipBytes);
      final partialMd = utf8.decode(
        partialArchive.findFile('conversation.md')!.content as List<int>,
      );
      expect(partialMd, contains('- [Image] missing_first.png (`image/png`)'));
      expect(
        partialMd,
        contains('![valid_second.png](images/chat_01_valid_second.png)'),
      );
      expect(partialMd, isNot(contains('![missing_first.png]')));

      final canvasImg = NaiGeneratedImage(
        id: 'canvas-img-001',
        bytes: png,
        params: const NaiGenerationParams(
          prompt: 'secret prompt tags',
          negativePrompt: 'lowres',
          width: 832,
          height: 1216,
        ),
        createdAt: DateTime.utc(2027, 1, 2, 12, 0),
        seed: 42,
        isOpusFree: true,
      );

      final bundleResult =
          await SessionExportService.saveAssetBundleToWorkspace(
            workspaceRoot: tempDir.path,
            request: AssetBundleRequest(
              messages: messages,
              relativePath: 'exports/my_pack',
            ),
            canvasImages: [canvasImg],
            config: const AppConfig(
              stripMetadata: true,
              enableWatermark: false,
            ),
            loadCanvasBytes: (image) async => image.bytes,
          );
      expect(bundleResult.relativePath, 'exports/my_pack.zip');
      expect(bundleResult.chatImageCount, 2);
      expect(bundleResult.canvasImageCount, 1);

      final zipBytes = await File(
        '${tempDir.path}/exports/my_pack.zip',
      ).readAsBytes();
      final decoded = ZipDecoder().decodeBytes(zipBytes);
      final fileNames = decoded.files.map((f) => f.name).toList();
      expect(fileNames, contains('conversation.md'));
      expect(fileNames, contains('manifest.json'));
      expect(fileNames.where((n) => n.startsWith('images/chat_')).length, 2);
      expect(fileNames.where((n) => n.startsWith('images/canvas_')).length, 1);

      final mdEntry = decoded.findFile('conversation.md')!;
      final mdContent = utf8.decode(mdEntry.content as List<int>);
      expect(mdContent, contains('images/chat_01_'));
      expect(mdContent, contains('images/chat_02_'));

      final manifestEntry = decoded.findFile('manifest.json')!;
      final manifestJson =
          jsonDecode(utf8.decode(manifestEntry.content as List<int>))
              as Map<String, dynamic>;
      final canvasEntries = manifestJson['canvasImages'] as List<dynamic>;
      expect(canvasEntries, hasLength(1));
      final firstCanvas = canvasEntries.first as Map<String, dynamic>;
      // stripMetadata=true 时，manifest.json 也同步脱敏不写入提示词
      expect(firstCanvas.containsKey('prompt'), isFalse);
      expect(firstCanvas['seed'], 42);
    });
  });

  group('ContextMemoryTool read_session 历史会话授权只读访问', () {
    test('未授权会话拒绝读取；授权后支持默认选择、分页、倒序与关键词过滤', () async {
      final harness = AgentHarness(
        tools: ToolRegistry(),
        initialPreset: const AgentPreset(
          id: 'p1',
          name: 'p1',
          description: '',
          systemPrompt: 'sys',
          enabledSkillIds: [],
          enabledToolNames: [PresetToolKeys.contextMemory],
        ),
      );
      addTearDown(harness.dispose);

      final fakeHistory = ReferencedSessionRecord(
        sessionId: 'sess_old_1',
        title: '夜景猫娘设定',
        notes: const {1: '金瞳白丝过膝袜'},
        messages: [
          AgentMessage(id: 'm1', role: AgentRole.user, content: '帮我设计一个夜景猫娘角色'),
          AgentMessage(
            id: 'm2',
            role: AgentRole.assistant,
            content: '好的，我先把参数调成竖图并写入基础提示词。',
            toolCalls: const [
              ToolCall(
                id: 'tc1',
                name: 'update_studio_parameters',
                arguments: {'prompt': '1girl, cat ears, night rooftop'},
              ),
            ],
          ),
          AgentMessage(
            id: 'm3',
            role: AgentRole.tool,
            toolCallId: 'tc1',
            toolName: 'update_studio_parameters',
            content: '{"ok":true}',
          ),
          AgentMessage(id: 'm4', role: AgentRole.user, content: '再加一点霓虹反光效果'),
          AgentMessage(
            id: 'm5',
            role: AgentRole.assistant,
            content: '已补充 neon rim lighting 并在屋顶背景加入雨夜光晕。',
          ),
        ],
      );

      final tool = ContextMemoryTool(
        harness,
        onReadSession: (id) async =>
            id == fakeHistory.sessionId ? fakeHistory : null,
      );

      // 1. 未授权前一律拒绝读取
      final denied = await tool.execute('c0', {
        'action': 'read_session',
        'session_id': 'sess_old_1',
      });
      expect(denied.isError, isTrue);
      expect(denied.content, contains('未授权'));

      // 2. 授权并校验持久化与 clearNotes 不误删授权
      harness.memory.addNote('当前笔记');
      harness.memory.grantSessionAccess('sess_old_1', '夜景猫娘设定');
      final savedJson = harness.memory.toJson();
      harness.memory.clearNotes();
      expect(harness.memory.notes, isEmpty);
      expect(harness.memory.referencedSessions['sess_old_1'], '夜景猫娘设定');

      final restored = ContextMemory()..restore(savedJson);
      expect(restored.referencedSessions['sess_old_1'], '夜景猫娘设定');
      expect(restored.prompt, contains('sess_old_1'));

      // 3. 单一授权会话可省略 session_id；默认不含 tool 消息但带 notes
      final page1 = await tool.execute('c1', {
        'action': 'read_session',
        'limit': 2,
      });
      expect(page1.isError, isFalse);
      final data1 = jsonDecode(page1.content) as Map<String, dynamic>;
      expect(data1['sessionId'], 'sess_old_1');
      expect(data1['matchedMessages'], 4);
      expect(data1['returned'], 2);
      expect(data1['hasMore'], isTrue);
      expect(data1['nextOffset'], 2);
      expect((data1['notes'] as Map)['1'], '金瞳白丝过膝袜');

      // 4. from_end 读取最新消息
      final tail = await tool.execute('c2', {
        'action': 'read_session',
        'from_end': true,
        'limit': 1,
      });
      expect(tail.isError, isFalse);
      final tailData = jsonDecode(tail.content) as Map<String, dynamic>;
      final tailMsgs = tailData['messages'] as List<dynamic>;
      expect(tailMsgs, hasLength(1));
      expect((tailMsgs.first as Map)['content'], contains('neon rim lighting'));

      // 5. include_tool_calls + query 精准检索历史工具参数
      final searched = await tool.execute('c3', {
        'action': 'read_session',
        'include_tool_calls': true,
        'query': 'cat ears',
      });
      expect(searched.isError, isFalse);
      final searchData = jsonDecode(searched.content) as Map<String, dynamic>;
      expect(searchData['matchedMessages'], 1);
      final hitMsg = (searchData['messages'] as List<dynamic>).first as Map;
      expect(hitMsg['toolCalls'], isNotNull);

      // 6. 撤销授权后再次拒绝
      harness.memory.revokeSessionAccess('sess_old_1');
      final revoked = await tool.execute('c4', {
        'action': 'read_session',
        'session_id': 'sess_old_1',
      });
      expect(revoked.isError, isTrue);
    });
  });
}

List<String> _collectAnthropicImageData(List<Map<String, dynamic>> messages) {
  final payloads = <String>[];
  void visit(Object? content) {
    if (content is! List) return;
    for (final block in content) {
      if (block is! Map) continue;
      if (block['type'] == 'image') {
        final source = block['source'] as Map<Object?, Object?>?;
        final data = source?['data'];
        if (data is String) payloads.add(data);
      } else if (block['type'] == 'tool_result') {
        visit(block['content']);
      }
    }
  }

  for (final msg in messages) {
    visit(msg['content']);
  }
  return payloads;
}

class _RoutedStepTool extends AgentTool {
  const _RoutedStepTool()
    : super(
        name: 'routed_step_tool',
        label: 'routed_step_tool',
        description: 'Return an image with configurable routing or error',
        parameters: const {'type': 'object', 'properties': <String, dynamic>{}},
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    if (args['fail'] == true) {
      return ToolResult.error(toolCallId: toolCallId, content: 'step failed');
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: 'ok ${args['tag']}',
      imageBase64: args['tag'] as String? ?? 'IMG',
      imageMimeType: 'image/png',
      displayInChat: args['displayInChat'] as bool? ?? false,
      sendImageToLlm: args['sendImageToLlm'] as bool? ?? true,
    );
  }
}

class _VisionImageTool extends AgentTool {
  const _VisionImageTool()
    : super(
        name: 'vision_tool',
        label: 'vision_tool',
        description: 'Return a fake tool image',
        parameters: const {'type': 'object', 'properties': <String, dynamic>{}},
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(
    toolCallId: toolCallId,
    content: 'image #${args['index']}',
    imageBase64: 'VE9PTF9JTUc=',
    imageMimeType: 'image/jpeg',
  );
}

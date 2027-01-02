import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/slash_suggestion_panel.dart';

Skill _skill(String id, String name) => Skill(
  id: id,
  name: name,
  description: '技能 $name 说明',
  systemPrompt: 'prompt for $id',
);

AgentPreset _preset(String id, String name) => AgentPreset(
  id: id,
  name: name,
  description: '预设 $name 说明',
  systemPrompt: 'prompt',
);

const _testProviders = [
  LlmProviderConfig(
    id: 'anthropic',
    name: 'Anthropic',
    apiKey: 'k',
    baseUrl: 'https://api.anthropic.com',
    protocol: LlmProtocol.anthropicMessages,
    activeModelId: 'claude-sonnet-4',
    models: [
      LlmModelConfig(
        id: 'claude-sonnet-4',
        name: 'Claude Sonnet 4',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
      ),
      LlmModelConfig(id: 'claude-haiku', name: 'Claude Haiku'),
    ],
  ),
];

void main() {
  final skills = [
    _skill('v5-architect', 'V5 架构师'),
    _skill('danbooru-tags', 'Danbooru 标签'),
  ];
  final presets = [_preset('v5', 'V5 画师'), _preset('default', '默认助手')];

  group('parseSlashCommandInput 严格解析与非指令放行', () {
    test('未注册斜杠路径或普通斜杠文本返回 null，绝不误判为失效指令', () {
      expect(parseSlashCommandInput('/tmp/image.png 帮我看看'), isNull);
      expect(parseSlashCommandInput('/笑死'), isNull);
      expect(parseSlashCommandInput('/1/2'), isNull);
      expect(parseSlashCommandInput('/unknowncmd hello'), isNull);
      expect(findSlashCommandPrefixEnd('/tmp/image.png'), 0);
    });

    test('支持空格、换行与全角空格分隔，以及别名归一', () {
      final multiline = parseSlashCommandInput('/help\n帮我画张图');
      expect(multiline, isNotNull);
      expect(multiline!.command.name, '/help');
      expect(multiline.rawArgs, '帮我画张图');
      expect(multiline.commandEndOffset, 5);

      final fullWidth = parseSlashCommandInput('/sys　保持冷色调');
      expect(fullWidth, isNotNull);
      expect(fullWidth!.command.name, '/sys');
      expect(fullWidth.rawArgs, '保持冷色调');

      final alias = parseSlashCommandInput('/clear 新企划');
      expect(alias, isNotNull);
      expect(alias!.command.name, '/new');
      expect(alias.rawArgs, '新企划');

      final ratioAlias = parseSlashCommandInput('/ratio landscape');
      expect(ratioAlias, isNotNull);
      expect(ratioAlias!.command.name, '/size');
      expect(ratioAlias.rawArgs, 'landscape');

      final sessionAlias = parseSlashCommandInput('/ref 夜景企划 总结一下设定');
      expect(sessionAlias, isNotNull);
      expect(sessionAlias!.command.name, '/session');
      expect(sessionAlias.rawArgs, '夜景企划 总结一下设定');
    });

    test('matchSlashTargetWithTrailingPrompt 准确分离目标与后续对话正文', () {
      final byId = matchSlashTargetWithTrailingPrompt<Skill>(
        rawArgs: 'v5-architect 帮我设计四格漫画分镜',
        items: skills,
        keysOf: (s) => [s.id, s.name],
      );
      expect(byId.match?.id, 'v5-architect');
      expect(byId.trailingPrompt, '帮我设计四格漫画分镜');

      // 含空格的预设名称也能精确切分，不会把后续消息拼进查询词导致失效
      final bySpacedName = matchSlashTargetWithTrailingPrompt<AgentPreset>(
        rawArgs: 'V5 画师 帮我画个少女',
        items: presets,
        keysOf: (p) => [p.id, p.name],
      );
      expect(bySpacedName.match?.id, 'v5');
      expect(bySpacedName.trailingPrompt, '帮我画个少女');

      // 引号显式边界
      final quoted = matchSlashTargetWithTrailingPrompt<Skill>(
        rawArgs: '"Danbooru 标签" 找一下夜景相关词条',
        items: skills,
        keysOf: (s) => [s.id, s.name],
      );
      expect(quoted.match?.id, 'danbooru-tags');
      expect(quoted.trailingPrompt, '找一下夜景相关词条');
    });

    test('parseSlashSizeSpec 解析预设名、别名与自定义 WxH 并对齐 64px', () {
      expect(parseSlashSizeSpec('portrait'), (width: 832, height: 1216));
      expect(parseSlashSizeSpec('--landscape'), (width: 1216, height: 832));
      expect(parseSlashSizeSpec('方图'), (width: 1024, height: 1024));
      expect(parseSlashSizeSpec('1000x1500'), (width: 1024, height: 1472));
      expect(parseSlashSizeSpec('invalid'), isNull);
    });
  });

  group('buildSlashSuggestions 指令名与中文模糊补全', () {
    test('单独斜杠列出全部指令并支持按分类过滤', () {
      final all = buildSlashSuggestions(
        text: '/',
        skills: skills,
        presets: presets,
      );
      expect(all.length, kSlashCommands.length);
      expect(
        all.map((s) => s.completion),
        containsAll(['/skill', '/model', '/think', '/note', '/size']),
      );

      final agentOnly = buildSlashSuggestions(
        text: '/',
        skills: skills,
        presets: presets,
        categoryFilter: SlashCommandCategory.agent,
      );
      expect(
        agentOnly.every(
          (s) =>
              findSlashCommand(s.completion)?.category ==
              SlashCommandCategory.agent,
        ),
        isTrue,
      );
    });

    test('支持前缀、别名与中文关键词检索', () {
      final prefix = buildSlashSuggestions(
        text: '/u',
        skills: skills,
        presets: presets,
      );
      expect(
        prefix.map((s) => s.completion),
        containsAll(['/upscale', '/undo']),
      );

      final chinese = buildSlashSuggestions(
        text: '/思考',
        skills: skills,
        presets: presets,
      );
      expect(chinese.first.completion, '/think');

      final aliasSearch = buildSlashSuggestions(
        text: '/ratio',
        skills: skills,
        presets: presets,
      );
      expect(aliasSearch.first.completion, '/size');
    });

    test('无匹配或非斜杠开头返回空列表', () {
      expect(
        buildSlashSuggestions(text: '/zzz', skills: skills, presets: presets),
        isEmpty,
      );
      expect(
        buildSlashSuggestions(text: '画一张图', skills: skills, presets: presets),
        isEmpty,
      );
    });
  });

  group('buildSlashSuggestions 二级参数补全', () {
    test('/skill、/preset、/model、/think、/size 支持二级候选与当前激活态', () {
      final skillHit = buildSlashSuggestions(
        text: '/skill dan',
        skills: skills,
        presets: presets,
        stagedSkillIds: {'danbooru-tags'},
      );
      expect(skillHit.length, 1);
      expect(skillHit.first.completion, 'danbooru-tags');
      expect(skillHit.first.isActive, isTrue);

      final presetHit = buildSlashSuggestions(
        text: '/preset v',
        skills: skills,
        presets: presets,
        activePresetId: 'v5',
      );
      expect(presetHit.length, 1);
      expect(presetHit.first.completion, 'v5');
      expect(presetHit.first.isActive, isTrue);

      final modelHit = buildSlashSuggestions(
        text: '/model sonnet',
        skills: skills,
        presets: presets,
        llmProviders: _testProviders,
        activeProviderId: 'anthropic',
        activeModelId: 'claude-sonnet-4',
      );
      expect(modelHit.length, 1);
      expect(modelHit.first.completion, 'anthropic/claude-sonnet-4');
      expect(modelHit.first.isActive, isTrue);

      final thinkHit = buildSlashSuggestions(
        text: '/think h',
        skills: skills,
        presets: presets,
        llmProviders: _testProviders,
        activeProviderId: 'anthropic',
        activeModelId: 'claude-sonnet-4',
        currentThinkingEffort: ThinkingEffort.high,
      );
      expect(thinkHit.length, 1);
      expect(thinkHit.first.completion, 'high');
      expect(thinkHit.first.isActive, isTrue);

      final sizeHit = buildSlashSuggestions(
        text: '/size land',
        skills: skills,
        presets: presets,
        currentWidth: 1216,
        currentHeight: 832,
      );
      expect(
        sizeHit.map((s) => s.completion),
        containsAll(['landscape', 'large-landscape']),
      );
      expect(sizeHit.first.completion, 'landscape');
      expect(sizeHit.first.isActive, isTrue);

      final now = DateTime(2027, 1, 2);
      final fakeSessions = [
        SessionInfo(
          id: 'cur_session',
          filePath: '/cur.jsonl',
          title: '当前会话',
          createdAt: now,
          lastModified: now,
          messageCount: 2,
          preview: '当前对话',
          isActive: true,
        ),
        SessionInfo(
          id: 'hist_session',
          filePath: '/hist.jsonl',
          title: '夜景猫娘设定',
          createdAt: now,
          lastModified: now,
          messageCount: 12,
          preview: '金瞳白丝',
        ),
      ];
      final sessionHit = buildSlashSuggestions(
        text: '/session 猫娘',
        skills: skills,
        presets: presets,
        sessions: fakeSessions,
        currentSessionId: 'cur_session',
        referencedSessionIds: {'hist_session'},
      );
      expect(sessionHit.length, 1);
      expect(sessionHit.first.completion, 'hist_session');
      expect(sessionHit.first.isActive, isTrue);
    });

    test('进入第二个词后退让补全，/nai 支持 -- 标志提示', () {
      expect(
        buildSlashSuggestions(
          text: '/skill danbooru-tags 帮我画图',
          skills: skills,
          presets: presets,
        ),
        isEmpty,
      );

      final naiFlags = buildSlashSuggestions(
        text: '/nai 1girl --l',
        skills: skills,
        presets: presets,
      );
      expect(
        naiFlags.map((s) => s.completion),
        containsAll(['--landscape', '--large-portrait', '--large-landscape']),
      );
    });
  });

  testWidgets('SlashSuggestionPanel size inside OverlayPortal', (tester) async {
    final suggestions = buildSlashSuggestions(
      text: '/',
      skills: const [],
      presets: const [],
    );

    final controller = OverlayPortalController();
    final link = LayerLink();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                bottom: 20,
                left: 100,
                child: CompositedTransformTarget(
                  link: link,
                  child: Container(width: 300, height: 40, color: Colors.blue),
                ),
              ),
              OverlayPortal(
                controller: controller,
                overlayChildBuilder: (context) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: CompositedTransformFollower(
                      link: link,
                      targetAnchor: Alignment.topLeft,
                      followerAnchor: Alignment.bottomLeft,
                      offset: const Offset(0, -6),
                      showWhenUnlinked: false,
                      child: SizedBox(
                        width: 300,
                        child: SlashSuggestionPanel(
                          suggestions: suggestions,
                          selectedIndex: 0,
                          onSelected: (_) {},
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );

    controller.show();
    await tester.pump();

    final panelFinder = find.byType(SlashSuggestionPanel);
    expect(panelFinder, findsOneWidget);
    final size = tester.getSize(panelFinder);
    expect(size.width, 300.0);
    expect(size.height, greaterThan(200.0));
  });

  test('slash command catalog is well-formed and renders grouped help', () {
    final names = kSlashCommands.map((c) => c.name).toList();
    expect(names.toSet().length, names.length);
    for (final name in names) {
      expect(name.startsWith('/'), isTrue);
    }
    final help = buildSlashHelpText();
    for (final cmd in kSlashCommands) {
      expect(help.contains(cmd.name), isTrue);
      expect(help.contains(cmd.description), isTrue);
    }
  });
}

import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';

/// 斜杠指令分组
enum SlashCommandCategory { agent, session, studio }

/// 斜杠指令在补全面板被选中时的默认交互行为
enum SlashCommandBehavior {
  /// 无必填参数的即时动作（在面板回车/点击直接执行并清空输入）
  instant,

  /// 存在结构化候选列表，在面板回车/点击直接钻入二级选项
  picker,

  /// 需要自由文本参数，在面板回车/点击回填 `/cmd ` 等待继续输入
  textArg,
}

/// 一条内置斜杠指令的定义
class SlashCommandDef {
  final String name;
  final List<String> aliases;
  final SlashCommandCategory category;
  final SlashCommandBehavior behavior;
  final String argsHint;
  final String description;
  final List<String> keywords;

  /// 是否支持 `/cmd <目标> <消息>` 形式：执行切换/挂载后将后续消息（含附件）直接发给 Agent
  final bool supportsTrailingPrompt;

  /// 对话流输出期间是否仍允许立即执行（不干扰流式上下文）
  final bool allowedWhileStreaming;

  const SlashCommandDef({
    required this.name,
    this.aliases = const [],
    required this.category,
    required this.behavior,
    this.argsHint = '',
    required this.description,
    this.keywords = const [],
    this.supportsTrailingPrompt = false,
    this.allowedWhileStreaming = false,
  });

  /// 补全列表主标题 (带参数提示，中文兜底)
  String get displayTitle => argsHint.isEmpty ? name : '$name $argsHint';

  /// /help 帮助列表的单行文案 (中文兜底)
  String get helpLine => argsHint.isEmpty
      ? '$name : $description'
      : '$name $argsHint : $description';

  /// 本地化后的补全主标题 (带参数提示)
  String localizedDisplayTitle(AppLocalizations l10n) {
    final hint = slashArgsHintOf(l10n, this);
    return hint.isEmpty ? name : '$name $hint';
  }

  /// 本地化后的 /help 单行文案
  String localizedHelpLine(AppLocalizations l10n) {
    final hint = slashArgsHintOf(l10n, this);
    final desc = slashCommandDescriptionOf(l10n, this);
    return hint.isEmpty ? '$name : $desc' : '$name $hint : $desc';
  }

  /// 检查 [token] (小写含 `/`) 是否精确命中指令名或任一别名
  bool matchesToken(String token) {
    if (name == token) return true;
    for (final alias in aliases) {
      if (alias == token) return true;
    }
    return false;
  }
}

/// 画布尺寸快捷预设（供 `/size` 二级面板与 `/nai` 标志共用）
class SlashSizePreset {
  final String id;
  final String flag;
  final String label;
  final int width;
  final int height;
  final bool opusFree;
  final List<String> aliases;

  const SlashSizePreset({
    required this.id,
    required this.flag,
    required this.label,
    required this.width,
    required this.height,
    required this.opusFree,
    this.aliases = const [],
  });

  String get dimensionLabel => '$width×$height';
}

const List<SlashSizePreset> kSlashSizePresets = [
  SlashSizePreset(
    id: 'portrait',
    flag: '--portrait',
    label: '竖图',
    width: 832,
    height: 1216,
    opusFree: true,
    aliases: ['p', 'vertical', '竖图', '立绘'],
  ),
  SlashSizePreset(
    id: 'landscape',
    flag: '--landscape',
    label: '横图',
    width: 1216,
    height: 832,
    opusFree: true,
    aliases: ['l', 'horizontal', '横图', '风景'],
  ),
  SlashSizePreset(
    id: 'square',
    flag: '--square',
    label: '方图',
    width: 1024,
    height: 1024,
    opusFree: true,
    aliases: ['s', 'sq', '1:1', '方图', '正方形'],
  ),
  SlashSizePreset(
    id: 'large-portrait',
    flag: '--large-portrait',
    label: '大竖图',
    width: 1024,
    height: 1536,
    opusFree: false,
    aliases: ['lp', '大竖图'],
  ),
  SlashSizePreset(
    id: 'large-landscape',
    flag: '--large-landscape',
    label: '大横图',
    width: 1536,
    height: 1024,
    opusFree: false,
    aliases: ['ll', '大横图'],
  ),
  SlashSizePreset(
    id: 'wallpaper',
    flag: '--wallpaper',
    label: '壁纸',
    width: 1920,
    height: 1088,
    opusFree: false,
    aliases: ['w', '16:9', '壁纸'],
  ),
];

/// 内置斜杠指令目录 (单一数据源)
///
/// 分为 智能体 / 对话 / 绘图 三大类：
/// - 未注册的 `/xxx` 文本绝不劫持发送，避免路径或普通斜杠文本误报失效；
/// - 支持 `supportsTrailingPrompt` 的指令自动剥离首个目标并放行后续正文与附件。
const List<SlashCommandDef> kSlashCommands = [
  // -------------------- 智能体与上下文 --------------------
  SlashCommandDef(
    name: '/skill',
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<技能>',
    description: '加载技能',
    keywords: ['技能', '专业', 'skill', 'mount'],
    supportsTrailingPrompt: true,
  ),
  SlashCommandDef(
    name: '/model',
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<模型>',
    description: '切换模型',
    keywords: ['模型', '切换', 'llm', 'provider', 'model'],
    supportsTrailingPrompt: true,
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/think',
    aliases: ['/effort'],
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<档位>',
    description: '思考强度',
    keywords: ['思考', '推理', '深度', 'reasoning', 'effort', 'think'],
    supportsTrailingPrompt: true,
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/preset',
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<预设>',
    description: '切换预设',
    keywords: ['预设', '角色', '人设', 'preset'],
    supportsTrailingPrompt: true,
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/sys',
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.textArg,
    argsHint: '<指令>',
    description: '系统指令',
    keywords: ['系统', '提示词', '规则', 'system', 'sys'],
  ),
  SlashCommandDef(
    name: '/note',
    aliases: ['/memory'],
    category: SlashCommandCategory.agent,
    behavior: SlashCommandBehavior.textArg,
    argsHint: '[内容]',
    description: '会话笔记',
    keywords: ['笔记', '记忆', '备忘', 'memo', 'memory', 'note'],
    allowedWhileStreaming: true,
  ),

  // -------------------- 对话与会话 --------------------
  SlashCommandDef(
    name: '/new',
    aliases: ['/clear'],
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    argsHint: '[标题]',
    description: '新建会话',
    keywords: ['新建', '清空', '空白', '重置', 'new', 'clear', 'reset'],
  ),
  SlashCommandDef(
    name: '/undo',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '撤回上一条',
    keywords: ['撤回', '撤销', '回退', 'undo'],
  ),
  SlashCommandDef(
    name: '/retry',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '重试上一轮',
    keywords: ['重试', '重发', 'retry', 'regenerate'],
  ),
  SlashCommandDef(
    name: '/compact',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '压缩上下文',
    keywords: ['压缩', '摘要', '上下文', 'compact', 'summarize'],
  ),
  SlashCommandDef(
    name: '/rewind',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '历史回溯',
    keywords: ['回溯', '分支', '历史', '时间轴', 'rewind', 'branch'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/session',
    aliases: ['/ref'],
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<会话>',
    description: '引用会话',
    keywords: ['引用', '历史', '记录', '会话', 'session', 'ref', 'history'],
    supportsTrailingPrompt: true,
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/sessions',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '会话列表',
    keywords: ['会话', '列表', '切换', 'sessions', 'history'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/rename',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.textArg,
    argsHint: '<标题>',
    description: '重命名',
    keywords: ['重命名', '标题', '改名', 'rename', 'title'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/export',
    category: SlashCommandCategory.session,
    behavior: SlashCommandBehavior.instant,
    description: '导出记录',
    keywords: ['导出', '打包', '备份', 'export', 'bundle'],
    allowedWhileStreaming: true,
  ),

  // -------------------- 绘图与工作台 --------------------
  SlashCommandDef(
    name: '/nai',
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.textArg,
    argsHint: '[提示词]',
    description: '快速生图',
    keywords: ['生图', '画图', '出图', '生成', 'generate', 'draw', 'nai'],
  ),
  SlashCommandDef(
    name: '/size',
    aliases: ['/ratio'],
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.picker,
    argsHint: '<尺寸>',
    description: '画布尺寸',
    keywords: ['尺寸', '比例', '分辨率', '画幅', 'size', 'ratio', 'resolution'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/upscale',
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.instant,
    argsHint: '[nai|rtx]',
    description: '超分放大',
    keywords: ['超分', '放大', '高清', 'rtx', 'upscale'],
  ),
  SlashCommandDef(
    name: '/params',
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.instant,
    description: '当前参数',
    keywords: ['参数', '配置', '提示词', 'params', 'settings'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/account',
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.instant,
    description: '账号额度',
    keywords: ['账号', '体力', '点数', 'anlas', 'opus', 'account'],
    allowedWhileStreaming: true,
  ),
  SlashCommandDef(
    name: '/help',
    category: SlashCommandCategory.studio,
    behavior: SlashCommandBehavior.instant,
    description: '指令帮助',
    keywords: ['帮助', '说明', '指令', 'help'],
    allowedWhileStreaming: true,
  ),
];

/// 按指令名或别名查找已注册的斜杠指令（大小写不敏感）。
SlashCommandDef? findSlashCommand(String rawToken) {
  final normalized = rawToken.trim().toLowerCase();
  if (!normalized.startsWith('/')) return null;
  for (final cmd in kSlashCommands) {
    if (cmd.matchesToken(normalized)) return cmd;
  }
  return null;
}

/// 已解析的一条合法斜杠指令输入
class ParsedSlashCommand {
  final SlashCommandDef command;
  final String rawCommandToken;

  /// 指令令牌在原字符串中的结束偏移量（用于输入框语法高亮）
  final int commandEndOffset;

  /// 指令之后去掉前导空白的参数正文（可跨多行）
  final String rawArgs;

  const ParsedSlashCommand({
    required this.command,
    required this.rawCommandToken,
    required this.commandEndOffset,
    required this.rawArgs,
  });
}

final RegExp _kLeadingSlashTokenRegex = RegExp(
  r'^(/[a-zA-Z][a-zA-Z0-9_-]*)(?:([\s\u3000]+)([\s\S]*))?$',
);

/// 严格解析以 `/` 开头的斜杠指令：
/// - 仅当首个令牌命中 [kSlashCommands]（或其别名）且后接空白/换行/结尾时返回 [ParsedSlashCommand]；
/// - 其余情况（如 `/tmp/foo.png`、`/笑死`、`/1/2`、未注册 `/foo`）返回 `null`，
///   确保普通对话文本绝不会被误判为失效指令。
ParsedSlashCommand? parseSlashCommandInput(String input) {
  if (!input.startsWith('/')) return null;
  final match = _kLeadingSlashTokenRegex.firstMatch(input);
  if (match == null) return null;
  final token = match.group(1);
  if (token == null) return null;
  final def = findSlashCommand(token);
  if (def == null) return null;
  final rawArgs = (match.group(3) ?? '').trim();
  return ParsedSlashCommand(
    command: def,
    rawCommandToken: token,
    commandEndOffset: token.length,
    rawArgs: rawArgs,
  );
}

/// 返回输入框起始位置合法斜杠指令令牌的结束偏移量（非合法指令返回 0）。
///
/// 专供输入框实时语法高亮使用，避免未注册的 `/路径` 被误标为指令。
int findSlashCommandPrefixEnd(String input) {
  final parsed = parseSlashCommandInput(input);
  return parsed?.commandEndOffset ?? 0;
}

/// 将参数文本拆分为首个目标令牌与剩余正文（支持双引号/单引号包裹含空格的目标）。
({String target, String rest}) splitFirstSlashArg(String rawArgs) {
  final trimmed = rawArgs.trim();
  if (trimmed.isEmpty) return (target: '', rest: '');

  final first = trimmed[0];
  if (first == '"' || first == "'") {
    final closeIdx = trimmed.indexOf(first, 1);
    if (closeIdx > 1) {
      return (
        target: trimmed.substring(1, closeIdx).trim(),
        rest: trimmed.substring(closeIdx + 1).trim(),
      );
    }
  }

  final wsMatch = RegExp(r'[\s\u3000]+').firstMatch(trimmed);
  if (wsMatch == null) return (target: trimmed, rest: '');
  return (
    target: trimmed.substring(0, wsMatch.start).trim(),
    rest: trimmed.substring(wsMatch.end).trim(),
  );
}

/// 在候选项集合中智能拆分「目标项 + 后续对话正文」：
/// 1. 优先处理引号包裹的目标（如 `"V5 画师" 帮我画图`）；
/// 2. 次优按候选键长度降序匹配起始完整词（支持含空格的名称，如 `Claude Sonnet 4 帮我润色`）；
/// 3. 回退到首个空白令牌做模糊/前缀匹配，避免把后续正文拼进查询词导致查找失败。
({T? match, String query, String trailingPrompt})
matchSlashTargetWithTrailingPrompt<T>({
  required String rawArgs,
  required List<T> items,
  required List<String> Function(T item) keysOf,
}) {
  final trimmed = rawArgs.trim();
  if (trimmed.isEmpty) {
    return (match: null, query: '', trailingPrompt: '');
  }

  T? findExact(String q) {
    final lower = q.toLowerCase();
    for (final item in items) {
      for (final key in keysOf(item)) {
        if (key.trim().toLowerCase() == lower) return item;
      }
    }
    return null;
  }

  T? findPrefixOrContains(String q) {
    final lower = q.toLowerCase();
    if (lower.isEmpty) return null;
    for (final item in items) {
      for (final key in keysOf(item)) {
        if (key.trim().toLowerCase().startsWith(lower)) return item;
      }
    }
    for (final item in items) {
      for (final key in keysOf(item)) {
        if (key.trim().toLowerCase().contains(lower)) return item;
      }
    }
    return null;
  }

  // 1. 引号显式边界
  if (trimmed.startsWith('"') || trimmed.startsWith("'")) {
    final split = splitFirstSlashArg(trimmed);
    final exact = findExact(split.target);
    return (
      match: exact ?? findPrefixOrContains(split.target),
      query: split.target,
      trailingPrompt: split.rest,
    );
  }

  // 2. 全串精确命中（例如名称本身含空格且后面没有正文）
  final wholeExact = findExact(trimmed);
  if (wholeExact != null) {
    return (match: wholeExact, query: trimmed, trailingPrompt: '');
  }

  // 3. 候选键最长前缀边界匹配（支持 `V5 画师 帮我画张图` / `Claude Sonnet 4 润色`）
  final lowerInput = trimmed.toLowerCase();
  T? bestItem;
  var bestLen = -1;
  for (final item in items) {
    for (final rawKey in keysOf(item)) {
      final key = rawKey.trim();
      if (key.isEmpty) continue;
      final lowerKey = key.toLowerCase();
      if (lowerKey.length <= bestLen) continue;
      if (!lowerInput.startsWith(lowerKey)) continue;
      if (lowerInput.length == lowerKey.length) {
        bestItem = item;
        bestLen = lowerKey.length;
      } else {
        final nextChar = trimmed[lowerKey.length];
        if (RegExp(r'[\s\u3000]').hasMatch(nextChar)) {
          bestItem = item;
          bestLen = lowerKey.length;
        }
      }
    }
  }
  if (bestItem != null && bestLen > 0) {
    return (
      match: bestItem,
      query: trimmed.substring(0, bestLen).trim(),
      trailingPrompt: trimmed.substring(bestLen).trim(),
    );
  }

  // 4. 首个空白令牌匹配（支持 `/skill v5-arch 帮我画图`、`/model sonnet 你好`）
  final split = splitFirstSlashArg(trimmed);
  final tokenMatch =
      findExact(split.target) ?? findPrefixOrContains(split.target);
  if (tokenMatch != null) {
    return (match: tokenMatch, query: split.target, trailingPrompt: split.rest);
  }

  // 5. 全串模糊回退（仅当无后续正文时）
  if (split.rest.isEmpty) {
    return (
      match: findPrefixOrContains(trimmed),
      query: trimmed,
      trailingPrompt: '',
    );
  }

  return (match: null, query: split.target, trailingPrompt: split.rest);
}

/// 供输入栏技能胶囊展示的轻量技能摘要（隔离 Widget 对 `core/harness/skills` 的直接依赖）
class SlashSkillChipInfo {
  final String id;
  final String name;
  final String description;

  const SlashSkillChipInfo({
    required this.id,
    required this.name,
    required this.description,
  });
}

/// 供输入栏历史会话引用胶囊展示的轻量摘要
class SlashSessionChipInfo {
  final String id;
  final String title;
  final int messageCount;

  const SlashSessionChipInfo({
    required this.id,
    required this.title,
    this.messageCount = 0,
  });
}

/// 构造已授权访问历史会话的隐式 LLM 上下文块（供会话胶囊与 `/session <会话> <消息>` 共用）。
String formatSessionReferenceContextBlock(
  Iterable<SlashSessionChipInfo> sessions,
) {
  final list = sessions.toList(growable: false);
  if (list.isEmpty) return '';
  final lines = [
    for (final s in list)
      '- session_id: ${s.id} | 标题: ${s.title}'
          '${s.messageCount > 0 ? ' (约 ${s.messageCount} 条消息)' : ''}',
  ].join('\n');
  return '[用户指定并授权只读访问以下历史会话]\n'
      '$lines\n'
      '请按需调用 context_memory 工具（action="read_session"，传对应 session_id；'
      '支持 offset/limit 分页、from_end=true 从最新消息读取、query 关键词检索、'
      'include_tool_calls=true 查看当时修改的参数与工具记录）查阅历史记录后再作答。';
}

/// 构造挂载技能的隐式 LLM 上下文块（供输入框技能胶囊与 `/skill <id> <消息>` 共用）。
String formatSkillContextBlock(Iterable<Skill> skills) {
  final list = skills.toList(growable: false);
  if (list.isEmpty) return '';
  final buffer = StringBuffer();
  for (var i = 0; i < list.length; i++) {
    final skill = list[i];
    if (i > 0) buffer.writeln('\n---');
    buffer.writeln('[用户主动挂载技能: ${skill.name} (${skill.id})]');
    if (skill.description.trim().isNotEmpty) {
      buffer.writeln('简介: ${skill.description.trim()}');
    }
    buffer.writeln('请严格遵循以下技能规范完成本轮请求：');
    buffer.write(skill.systemPrompt.trim());
  }
  return buffer.toString();
}

/// 根据已挂载的技能 ID 列表从当前可用技能集合构造 LLM 上下文块。
String? formatSkillContextBlockByIds(
  Iterable<String> skillIds,
  Iterable<Skill> availableSkills,
) {
  final byId = <String, Skill>{for (final s in availableSkills) s.id: s};
  final resolved = <Skill>[for (final id in skillIds) ?byId[id]];
  if (resolved.isEmpty) return null;
  return formatSkillContextBlock(resolved);
}

/// 生成按分组排版的 /help 帮助文本
String buildSlashHelpText([AppLocalizations? l10n]) {
  final header = l10n?.slashHelpHeader ?? '快捷指令参考：';
  final sections = <String>[];
  for (final category in SlashCommandCategory.values) {
    final items = kSlashCommands.where((c) => c.category == category);
    if (items.isEmpty) continue;
    final catTitle = l10n != null
        ? slashCommandCategoryLabelOf(l10n, category)
        : switch (category) {
            SlashCommandCategory.agent => '智能体',
            SlashCommandCategory.session => '对话',
            SlashCommandCategory.studio => '绘图',
          };
    final lines = items
        .map(
          (c) => '• ${l10n != null ? c.localizedHelpLine(l10n) : c.helpLine}',
        )
        .join('\n');
    sections.add('【$catTitle】\n$lines');
  }
  return '$header\n\n${sections.join('\n\n')}';
}

/// 指令分组名称本地化
String slashCommandCategoryLabelOf(
  AppLocalizations l10n,
  SlashCommandCategory category,
) => switch (category) {
  SlashCommandCategory.agent => l10n.slashCatAgent,
  SlashCommandCategory.session => l10n.slashCatSession,
  SlashCommandCategory.studio => l10n.slashCatStudio,
};

/// 指令说明的本地化解析 (UI 扩展层，未匹配时回退中文数据域文案)
String slashCommandDescriptionOf(AppLocalizations l10n, SlashCommandDef c) =>
    switch (c.name) {
      '/help' => l10n.slashDescHelp,
      '/params' => l10n.slashDescParams,
      '/preset' => l10n.slashDescPreset,
      '/skill' => l10n.slashDescSkill,
      '/model' => l10n.slashDescModel,
      '/think' => l10n.slashDescThink,
      '/sys' => l10n.slashDescSys,
      '/note' => l10n.slashDescNote,
      '/nai' => l10n.slashDescNai,
      '/size' => l10n.slashDescSize,
      '/upscale' => l10n.slashDescUpscale,
      '/account' => l10n.slashDescAccount,
      '/compact' => l10n.slashDescCompact,
      '/new' => l10n.slashDescNew,
      '/undo' => l10n.slashDescUndo,
      '/retry' => l10n.slashDescRetry,
      '/rewind' => l10n.slashDescRewind,
      '/rename' => l10n.slashDescRename,
      '/session' => l10n.slashDescSession,
      '/sessions' => l10n.slashDescSessions,
      '/export' => l10n.slashDescExport,
      _ => c.description,
    };

/// 指令参数提示的本地化解析 (未匹配时回退中文数据域提示)
String slashArgsHintOf(AppLocalizations l10n, SlashCommandDef c) =>
    switch (c.argsHint) {
      '<技能>' => l10n.slashArgsSkill,
      '<模型>' => l10n.slashArgsModel,
      '<档位>' => l10n.slashArgsThink,
      '<预设>' => l10n.slashArgsPreset,
      '<会话>' => l10n.slashArgsSession,
      '[提示词]' => l10n.slashArgsPrompt,
      '[标题]' => l10n.slashArgsTitle,
      '<标题>' => l10n.slashArgsNewTitle,
      '<指令>' => l10n.slashArgsInstruction,
      '[内容]' => l10n.slashArgsNote,
      '<尺寸>' => l10n.slashArgsSize,
      '[nai|rtx]' => l10n.slashArgsUpscale,
      _ => c.argsHint,
    };

/// 尺寸预设标签本地化
String slashSizePresetLabelOf(AppLocalizations l10n, SlashSizePreset preset) =>
    switch (preset.id) {
      'portrait' => l10n.slashSizePortrait,
      'landscape' => l10n.slashSizeLandscape,
      'square' => l10n.slashSizeSquare,
      'large-portrait' => l10n.slashSizeLargePortrait,
      'large-landscape' => l10n.slashSizeLargeLandscape,
      'wallpaper' => l10n.slashSizeWallpaper,
      _ => preset.label,
    };

final RegExp _kCustomSizeRegex = RegExp(r'^(\d{2,4})\s*[xX×*]\s*(\d{2,4})$');

/// 解析 `/size` 参数：支持预设 ID/别名/中文名，也支持自定义 `宽x高`（自动对齐 64px 网格）
({int width, int height})? parseSlashSizeSpec(String input) {
  final cleaned = input.trim().toLowerCase().replaceFirst(RegExp(r'^--'), '');
  if (cleaned.isEmpty) return null;

  for (final preset in kSlashSizePresets) {
    if (preset.id == cleaned ||
        preset.label.toLowerCase() == cleaned ||
        preset.aliases.any((a) => a.toLowerCase() == cleaned)) {
      return (width: preset.width, height: preset.height);
    }
  }

  final match = _kCustomSizeRegex.firstMatch(cleaned);
  if (match == null) return null;
  final rawW = int.tryParse(match.group(1)!);
  final rawH = int.tryParse(match.group(2)!);
  if (rawW == null || rawH == null) return null;
  int snap64(int v) => ((v / 64).round() * 64).clamp(64, 4096);
  return (width: snap64(rawW), height: snap64(rawH));
}

/// 解析 /nai 提示词中的方向标志，返回剥离标志后的提示词与目标尺寸
/// (无标志时沿用当前工作台尺寸)
({String prompt, int width, int height}) parseSlashResolutionFlags(
  String args, {
  required int fallbackWidth,
  required int fallbackHeight,
}) {
  var prompt = args;
  var width = fallbackWidth;
  var height = fallbackHeight;
  for (final preset in kSlashSizePresets) {
    final flagPattern = RegExp(
      '(?:^|\\s)${RegExp.escape(preset.flag)}(?=\\s|\$)',
      caseSensitive: false,
    );
    if (flagPattern.hasMatch(prompt)) {
      prompt = prompt.replaceAll(flagPattern, ' ').trim();
      width = preset.width;
      height = preset.height;
      break;
    }
  }
  return (prompt: prompt, width: width, height: height);
}

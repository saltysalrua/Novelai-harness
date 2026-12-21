import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/context_overflow.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/danbooru_search_tools.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/harness/context_memory.dart';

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
  /// 达到上限后注入收尾提示并追加一轮无工具的强制总结。
  int maxTurns;

  /// 单轮流式请求的总尝试上限 (含首次，瞬态错误指数退避重试 + 空响应保护共用此预算)
  int maxRetryAttempts;

  /// 瞬态重试的基础退避时长，按 2^n 指数增长 (1s / 2s / 4s...)，测试可注入 Duration.zero
  Duration retryBaseDelay;

  /// 服务端 `retry-after` 与指数退避的最大等待上限
  Duration maxRetryDelay;
  final math.Random _retryRandom;

  // ---------------- 上下文压缩配置 ----------------

  /// 是否启用上下文自动压缩 (按估算 Token 自适应触发)
  bool compactionEnabled = true;
  bool backgroundCompactionEnabled = true;

  /// 图片持久发送：关闭时按 [retainedHistoryImages] 决定历史轮次图片的折叠策略；
  /// 开启后历史图片每轮原样重发，模型可直接回看。
  bool persistentImages = false;

  /// 缓存优先的近期历史图片保留上限（仅在 [persistentImages] 为 false 时生效）：
  /// - 0：仅当前发送轮次 (`imageEpoch == _sendEpoch`) 原图可见，更早轮次立即折叠；
  /// - > 0：活跃会话内保留最近 N 张历史图片原样发送，避免每轮发新消息立即改写前缀
  ///   击穿整段 KV Cache；超出上限的最旧图片以及重启后恢复的旧图 (`imageEpoch == 0`)
  ///   仍折叠为固定占位符。
  int retainedHistoryImages = 0;

  /// 单次 send() 的多轮工具循环内，最多同时原样保留最近多少条工具消息的图片附件
  /// （仅在 [persistentImages] 为 false 时生效；null 表示不限制）。
  /// 超过上限的更早工具图自动折叠为占位文本，防止连续 read_inbox / view_canvas_image
  /// 将几十张图叠加进同一次请求体导致中转网关 524 超时；用户当前轮附件不受此限制。
  int? maxActiveToolImagesPerSend = 4;
  LlmProvider? compactionProvider;
  int compactionModelWindowTokens = 128000;
  Duration compactionTimeout = const Duration(minutes: 2);
  final ContextMemory memory = ContextMemory();
  void Function()? onContextChanged;
  void Function(TokenUsage usage, String model)? onCompactionUsage;
  Future<CompactionEvent?>? _pendingCompaction;
  _HarnessRun? _compactionRun;
  int _contextRevision = 0;
  int _replySequence = 0;
  int _usageFloor = 0;
  String? _compactionError;
  int _lastBackgroundSize = -1;
  _ContextUsageCache? _cachedContextUsage;

  /// 当前模型的上下文窗口大小 (Token)，由 ViewModel 装配时按模型卡片写入
  int contextWindowTokens = 128000;

  /// 触发压缩的预留空间：估算 Token 超过 (窗口 - 预留) 时触发
  int compactionReserveTokens = 16384;

  /// 压缩时保留的近期消息 Token 预算 (从新到旧回溯)
  int compactionKeepRecentTokens = 20000;

  AgentPreset get currentPreset => _currentPreset ?? BuiltinPresets.v5Architect;
  set currentPreset(AgentPreset preset) => _currentPreset = preset;

  /// 供应商标识 (如 'deepseek')，仅用于会话记录元数据
  String? providerLabel;

  /// 会话记录器 (按 Pi 会话格式落盘，可为空)
  final SessionRecorder? recorder;

  final List<AgentMessage> _messages = [];
  late final List<AgentMessage> _messagesView = UnmodifiableListView(_messages);

  /// 当前发送轮次计数：每调用一次 send 自增。
  /// 只有本轮新产生的图片会真正发给模型 (一次性展示)，
  /// 更早轮次的图片在构建请求时折叠为固定占位文本。
  int _sendEpoch = 0;
  _HarnessRun? _activeRun;

  /// 中断等待中的模型流、退避和工具结果；已发出的外部副作用不能撤回。
  void abort() => _activeRun?.cancel();

  /// 运行中的中途纠偏队列（下轮工具执行后立刻插队注入）与顺延追问队列（本轮结束后自动续接）
  final Queue<QueuedAgentInput> _steeringQueue = Queue();
  final Queue<QueuedAgentInput> _followUpQueue = Queue();
  int _queuedInputSeq = 0;

  bool get isRunning => _activeRun != null;
  int get steeringQueueLength => _steeringQueue.length;
  int get followUpQueueLength => _followUpQueue.length;
  List<QueuedAgentInput> get queuedSteeringInputs =>
      List.unmodifiable(_steeringQueue);
  List<QueuedAgentInput> get queuedFollowUpInputs =>
      List.unmodifiable(_followUpQueue);

  /// 在 Agent 运行中排入一条中途纠偏消息（下一轮工具执行完立即注入）。
  void enqueueSteering(
    String text, {
    List<AgentMessageImage>? images,
    String? llmContext,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    if (text.trim().isEmpty && !hasImages) return;
    _steeringQueue.add(
      QueuedAgentInput(
        id: 'q_${++_queuedInputSeq}',
        text: text,
        images: images,
        llmContext: llmContext,
      ),
    );
    onContextChanged?.call();
  }

  /// 在 Agent 运行中排入一条顺延消息（当前任务自然结束后再启动下一轮）。
  void enqueueFollowUp(
    String text, {
    List<AgentMessageImage>? images,
    String? llmContext,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    if (text.trim().isEmpty && !hasImages) return;
    _followUpQueue.add(
      QueuedAgentInput(
        id: 'q_${++_queuedInputSeq}',
        text: text,
        images: images,
        llmContext: llmContext,
      ),
    );
    onContextChanged?.call();
  }

  /// 将顺延队列中的指定消息提升至中途纠偏队列（在下一次工具执行结束后立即注入）。
  bool promoteFollowUpToSteering(String id) {
    QueuedAgentInput? matched;
    for (final item in _followUpQueue) {
      if (item.id == id) {
        matched = item;
        break;
      }
    }
    if (matched == null) return false;
    _followUpQueue.remove(matched);
    _steeringQueue.add(matched);
    onContextChanged?.call();
    return true;
  }

  /// 从运行中队列移除指定消息（支持顺延队列与中途纠偏队列）。
  bool removeQueuedInput(String id) {
    var removed = false;
    _followUpQueue.removeWhere((item) {
      if (item.id == id) {
        removed = true;
        return true;
      }
      return false;
    });
    if (!removed) {
      _steeringQueue.removeWhere((item) {
        if (item.id == id) {
          removed = true;
          return true;
        }
        return false;
      });
    }
    if (removed) {
      onContextChanged?.call();
    }
    return removed;
  }

  /// 清空尚未消费的运行中队列。
  void clearQueuedInputs() {
    if (_steeringQueue.isEmpty && _followUpQueue.isEmpty) return;
    _steeringQueue.clear();
    _followUpQueue.clear();
    onContextChanged?.call();
  }

  /// 压缩摘要 (压缩后更早消息的替身，仅存在于 LLM 请求上下文中)
  String? _compactionSummary;

  /// 压缩提交时固化的活跃会话笔记快照，防止与上下文窗口头部错位或随增删抖动
  String? _compactedMemorySnapshot;

  /// 滞后批次折叠后已确认折叠的含图消息 ID 集合
  final Set<String> _collapsedImageMessageIds = {};

  /// 请求上下文的窗口起点：[_messages] 中该索引之前的消息不再发给 LLM
  int _contextStartIndex = 0;

  // ---------------- Interactions API 中段 system_input 缓存锚点 ----------------
  String? _anchoredProviderModelKey;
  String? _anchoredSystemPrompt;
  List<AgentTool>? _anchoredBaseTools;
  String? _lastEffectiveSystemPrompt;
  Map<String, _ToolSignatureSnapshot>? _lastEffectiveTools;
  final Map<String, _MidConversationDelta> _turnDeltas = {};
  final Set<String> _mountedSecondaryToolNames = {};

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
    math.Random? retryRandom,
  }) : _currentPreset = initialPreset ?? BuiltinPresets.v5Architect,
       _retryRandom = retryRandom ?? math.Random();

  List<AgentMessage> get messages => _messagesView;

  /// 是否已处于压缩状态 (上下文中存在摘要替身)
  bool get isCompacted => _compactionSummary != null;

  /// 当前压缩摘要文本 (未压缩时为 null)
  String? get compactionSummary => _compactionSummary;

  /// 去掉正文中任意位置被模型回显的 [回复 #N] 标记与残渣
  /// (协议实现见 [ReplyMarker] 单一事实源)
  static String stripReplyMarkers(String text) => ReplyMarker.strip(text);

  /// 图片折叠占位符 (固定文本，保证提示缓存前缀不被击穿)
  static const String _kCollapsedImagePlaceholder =
      '[图片附件已折叠: 图片数据已在当时的轮次展示过，此处不再重复发送。'
      '如需再次查看画板图片，请调用 view_canvas_image 工具]';

  /// 是否启用精简工具表面（CodeMode 双轨模式）：
  /// 开启后仅向模型发送高频核心工具的完整 JSON Schema，其余预设已启用的
  /// 二级工具以单行索引附于系统提示词，由 `run_pipeline` 批量编排或
  /// `describe_tools` 按需展开，显著降低每轮 Schema Token 开销并稳定前缀缓存。
  bool compactToolSurface = false;

  static const Set<String> defaultPrimaryToolNames = {
    'update_studio_parameters',
    'character_prompts',
    'novelai_generate',
    'novelai_inpaint',
    'view_canvas_image',
    'ask_user',
    'load_skill',
    'run_pipeline',
    'describe_tools',
  };

  Set<String>? _activeAllowedToolNames;

  /// 当前运行周期内的工具执行许可检查（兼顾轮次起始权限冻结与当前预设白名单）
  bool isToolExecutionAllowed(String toolName) {
    if (!currentPreset.isToolEnabled(toolName)) return false;
    final active = _activeAllowedToolNames;
    if (active != null && !active.contains(toolName)) return false;
    return true;
  }

  /// 当前调度循环是否已被中断
  bool get isRunCancelled => _activeRun?.isCancelled ?? false;

  /// 切换当前激活的预设
  void setPreset(AgentPreset preset) {
    currentPreset = preset;
    memoryChanged();
  }

  List<AgentTool> _enabledToolsForPreset(AgentPreset preset) =>
      tools.getAll().where((tool) => preset.isToolEnabled(tool.name)).toList();

  bool _shouldUseCompactToolSurface(List<AgentTool> enabledTools) {
    if (!compactToolSurface) return false;
    final hasBridge = enabledTools.any(
      (t) => t.name == 'run_pipeline' || t.name == 'describe_tools',
    );
    if (!hasBridge) return false;
    return enabledTools.any(
      (t) => t.usesCompactSurface && !defaultPrimaryToolNames.contains(t.name),
    );
  }

  /// 当前 Provider 与模型是否原生支持中段 `system_input` 与动态工具差量
  bool get supportsMidConversationSystemInput => switch (provider) {
    LlmMidConversationCapable(:final supportsMidConversationSystemInput) =>
      supportsMidConversationSystemInput,
    _ => false,
  };

  /// 已通过 `describe_tools` 动态挂载的二级工具名称只读集合
  Set<String> get mountedSecondaryToolNames =>
      Set.unmodifiable(_mountedSecondaryToolNames);

  /// 供 `describe_tools` 回调：在支持中段 `system_input` 的协议下记录已查阅的二级工具，
  /// 下个用户轮次通过 `added_tools` 无损动态挂载，保持顶层 `tools` 缓存稳定。
  List<String> mountSecondaryTools(Iterable<String> toolNames) {
    if (!supportsMidConversationSystemInput || !compactToolSurface) {
      return const [];
    }
    final mounted = <String>[];
    for (final rawName in toolNames) {
      final name = rawName.trim();
      if (name.isEmpty || defaultPrimaryToolNames.contains(name)) continue;
      if (!isToolExecutionAllowed(name)) continue;
      final tool = tools.get(name);
      if (tool == null || !tool.usesCompactSurface) continue;
      if (_mountedSecondaryToolNames.add(name)) {
        mounted.add(name);
      }
    }
    return mounted;
  }

  void _resetMidConversationAnchor({bool clearMountedTools = true}) {
    _anchoredProviderModelKey = null;
    _anchoredSystemPrompt = null;
    _anchoredBaseTools = null;
    _lastEffectiveSystemPrompt = null;
    _lastEffectiveTools = null;
    _turnDeltas.clear();
    if (clearMountedTools) {
      _mountedSecondaryToolNames.clear();
    }
  }

  String? get _currentProviderAnchorKey {
    final p = provider;
    if (p == null) return null;
    return '${p.runtimeType}:${p.modelId.trim().toLowerCase()}';
  }

  List<AgentTool> _resolveProviderTools(List<AgentTool> enabledTools) {
    if (!_shouldUseCompactToolSurface(enabledTools)) return enabledTools;
    return enabledTools
        .where(
          (t) =>
              !t.usesCompactSurface ||
              defaultPrimaryToolNames.contains(t.name) ||
              _mountedSecondaryToolNames.contains(t.name),
        )
        .toList();
  }

  static String _formatCompactToolSignature(AgentTool tool) {
    final props = tool.parameters['properties'];
    final requiredList = tool.parameters['required'];
    final requiredSet = requiredList is List
        ? requiredList.map((e) => e.toString()).toSet()
        : const <String>{};
    if (props is! Map || props.isEmpty) {
      return '${tool.name}(): ${tool.label}';
    }
    final args = props.keys
        .map((k) {
          final name = k.toString();
          final suffix = requiredSet.contains(name) ? '' : '?';
          final spec = props[k];
          if (name == 'action' && spec is Map) {
            final rawEnum = spec['enum'];
            if (rawEnum is List && rawEnum.isNotEmpty && rawEnum.length <= 12) {
              final values = rawEnum.map((e) => e.toString()).join('|');
              return '$name$suffix=$values';
            }
          }
          return '$name$suffix';
        })
        .join(', ');
    return '${tool.name}($args): ${tool.label}';
  }

  /// 构建本轮对话的完整系统提示词
  /// (预设人设/工作流 + Pi 标准 available_skills 按需加载声明 + 精简二级工具索引)
  String buildSystemPrompt(AgentPreset preset) {
    final buffer = StringBuffer(preset.systemPrompt.trim());
    final enabledSkills = preset.enabledSkillIds
        .map(
          (id) => skillRegistry != null
              ? skillRegistry!.get(id)
              : BuiltinSkills.findById(id),
        )
        .whereType<Skill>()
        .toList();
    final pinnedSet = preset.pinnedSkillIds.toSet();
    final pinnedSkills = enabledSkills
        .where((s) => pinnedSet.contains(s.id) && !s.disableModelInvocation)
        .toList();
    final onDemandSkills = enabledSkills
        .where((s) => !pinnedSet.contains(s.id))
        .toList();
    if (pinnedSkills.isNotEmpty) {
      buffer.writeln('\n\n<pinned_skills>');
      buffer.writeln(
        '以下核心技能已常驻预加载至系统前缀，请直接遵循其中规范，无需重复调用 `load_skill` 读取其正文（若需读取其配套参考资源文件，可直接传 `skill_name` + `path`/`paths`）。',
      );
      for (final skill in pinnedSkills) {
        buffer.writeln('<skill name="${skill.id}">');
        buffer.writeln('### 【${skill.name}】专业指令与工作流');
        buffer.writeln(skill.systemPrompt.trim());
        if (skill.resourcePaths.isNotEmpty) {
          buffer.writeln(
            '配套资源（${skill.resourcePaths.length} 个）：${skill.resourcePaths.join(', ')}',
          );
        }
        buffer.writeln('</skill>');
      }
      buffer.write('</pinned_skills>');
    }
    if (onDemandSkills.isNotEmpty) {
      final skillsXml = Skill.formatSkillsForSystemPrompt(onDemandSkills);
      if (skillsXml.isNotEmpty) {
        buffer.writeln('\n\n$skillsXml');
        buffer.writeln(
          '如需加载多个技能/参考文档或同时读取工作台参数，请在首轮并行批量调用（`load_skill` 支持 `skill_names` / `paths`），避免串行多轮爬坡。',
        );
      }
    }
    final enabledTools = _enabledToolsForPreset(preset);
    if (_shouldUseCompactToolSurface(enabledTools)) {
      final secondary = enabledTools
          .where(
            (t) =>
                t.usesCompactSurface &&
                !defaultPrimaryToolNames.contains(t.name),
          )
          .toList();
      if (secondary.isNotEmpty) {
        buffer.writeln('\n<secondary_tools>');
        buffer.writeln(
          '以下二级工具（含已接入的 MCP 外部工具）已启用但未展开完整 Schema。请优先用 `run_pipeline` 直接编排执行（支持 @step.tags、vars.join 拼装与 filter 过滤），或先调用 `describe_tools` 查看精确参数：',
        );
        for (final tool in secondary) {
          buffer.writeln('- ${_formatCompactToolSignature(tool)}');
        }
        buffer.write('</secondary_tools>');
      }
    }
    buffer.writeln(
      '\n每条助手回复由系统注入稳定的 [回复 #编号] 引用标记，正文中禁止输出、'
      '回显或以任何形式重复该标记。'
      '可用 context_memory 保存关键事实为会话笔记、删除过期笔记、'
      '按编号读取或释放旧回复；清理请用 ids 数组一次批量处理，不要逐条多次调用。'
      '释放不删除用户原文；请先记录必要结论。',
    );
    if (enabledTools.any((t) => t.name == 'prompt_library')) {
      buffer.writeln(
        '若用户消息末尾附带 <library_characters>，表示系统已自动关联本地词库角色，'
        '请直接采用其提示词设定，无需让用户提醒去查词库；若提及未自动关联的角色或整理归档词库，'
        '可调用 prompt_library(action: "search", category: "角色", include_prompt_preview: true) '
        '盘点现有条目或用核心特征词检索，不要因单一猜测词未命中就重复新建，新增条目时建议补充中英文检索 tags。',
      );
    }
    if (enabledTools.any((t) => t.name == 'danbooru_tags')) {
      buffer.writeln(
        '查询常规 Danbooru / NovelAI 标签时，优先使用 danbooru_tags(action: "local", query: "...") 离线秒查（支持逗号分隔多词或 queries 数组）；'
        '复杂自然语言描述用 action: "search"，共现关联/画师推荐用 action: "related" / "artists" 并传 tags（未展开顶层 Schema 时经由 run_pipeline 调用）。',
      );
    }
    return buffer.toString();
  }

  /// 发送用户消息并启动 Agent 循环流
  /// [images] 为可选的用户图片附件 (粘贴/上传，随消息发送给视觉模型)
  /// [llmContext] 为仅发送给 LLM 的附加上下文（如自动关联的词库角色设定）
  Stream<HarnessEvent> send(
    String userText, {
    double temperature = 0.7,
    List<AgentMessageImage>? images,
    String? llmContext,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    if (userText.trim().isEmpty && !hasImages) return const Stream.empty();
    if (_activeRun != null) throw StateError('Agent 已在运行');
    final run = _HarnessRun();
    _activeRun = run;
    return _send(
      userText,
      temperature: temperature,
      images: images,
      llmContext: llmContext,
      run: run,
    );
  }

  Stream<HarnessEvent> _send(
    String userText, {
    required double temperature,
    List<AgentMessageImage>? images,
    String? llmContext,
    required _HarnessRun run,
  }) async* {
    try {
      // 新一轮发送：本轮新增的图片对模型可见，更早轮次的图片折叠为占位符
      _sendEpoch++;

      // 1. 记录用户消息
      final userMsgId =
          'user_${DateTime.now().microsecondsSinceEpoch}_$_sendEpoch';
      final trimmedContext = llmContext?.trim();
      final userMsg = AgentMessage(
        id: userMsgId,
        role: AgentRole.user,
        content: userText.trim(),
        images: images ?? const [],
        llmContext: trimmedContext != null && trimmedContext.isNotEmpty
            ? trimmedContext
            : null,
        imageEpoch: _sendEpoch,
      );
      _messages.add(userMsg);
      recorder?.recordMessage(userMsg);

      if (provider == null) {
        yield const ErrorEvent(
          '未配置 LLM 提供商，请在设置中配置 API Key。',
          code: HarnessErrorCode.providerNotConfigured,
        );
        return;
      }

      // 2. 一次性构建本轮上下文：系统提示词与工具白名单在循环内保持不变。
      // 支持中段 system_input（Gemini 4 Interactions API）时锁死会话首轮顶层前缀，
      // 后续切预设 / 改技能 / 增删工具 / describe_tools 挂载均以本轮前的 system_input 差量注入，
      // 避免击穿前序多轮的 KV Cache。
      final liveSystemPrompt = buildSystemPrompt(currentPreset);
      final enabledTools = _enabledToolsForPreset(currentPreset);
      final liveActiveTools = _resolveProviderTools(enabledTools);
      final useMidConv = supportsMidConversationSystemInput;
      final providerAnchorKey = _currentProviderAnchorKey;

      late final String systemPrompt;
      late final List<AgentTool> activeTools;
      if (useMidConv) {
        if (_anchoredSystemPrompt == null ||
            _anchoredProviderModelKey != providerAnchorKey) {
          _resetMidConversationAnchor(clearMountedTools: false);
          _anchoredProviderModelKey = providerAnchorKey;
          _anchoredSystemPrompt = liveSystemPrompt;
          _anchoredBaseTools = List<AgentTool>.unmodifiable(liveActiveTools);
          _lastEffectiveSystemPrompt = liveSystemPrompt;
          _lastEffectiveTools = {
            for (final tool in liveActiveTools)
              tool.name: _ToolSignatureSnapshot(tool),
          };
        } else {
          final promptChanged = liveSystemPrompt != _lastEffectiveSystemPrompt;
          final prevTools =
              _lastEffectiveTools ?? const <String, _ToolSignatureSnapshot>{};
          final nextTools = {
            for (final tool in liveActiveTools)
              tool.name: _ToolSignatureSnapshot(tool),
          };
          final removedNames = <String>[];
          final addedSpecs = <MidConversationToolSpec>[];
          for (final entry in prevTools.entries) {
            final next = nextTools[entry.key];
            if (next == null || next.fingerprint != entry.value.fingerprint) {
              removedNames.add(entry.key);
            }
          }
          for (final entry in nextTools.entries) {
            final prev = prevTools[entry.key];
            if (prev == null || prev.fingerprint != entry.value.fingerprint) {
              addedSpecs.add(
                MidConversationToolSpec(
                  name: entry.value.tool.name,
                  description: entry.value.tool.description,
                  parameters: entry.value.tool.parameters,
                ),
              );
            }
          }
          if (promptChanged ||
              removedNames.isNotEmpty ||
              addedSpecs.isNotEmpty) {
            _turnDeltas[userMsgId] = _MidConversationDelta(
              instructionText: promptChanged
                  ? '系统指令与工作台配置已更新。以下最新系统指令即时生效，若与先前指令冲突请以本次为准：\n\n$liveSystemPrompt'
                  : '',
              addedTools: addedSpecs,
              removedToolNames: removedNames,
            );
            _lastEffectiveSystemPrompt = liveSystemPrompt;
            _lastEffectiveTools = nextTools;
          }
        }
        systemPrompt = _anchoredSystemPrompt!;
        activeTools = _anchoredBaseTools!;
      } else {
        systemPrompt = liveSystemPrompt;
        activeTools = liveActiveTools;
      }

      final allowedToolNames = enabledTools.map((tool) => tool.name).toSet();
      _activeAllowedToolNames = allowedToolNames;

      // 长程执行外层循环（followUp）+ 内层循环（工具循环 + steering 纠偏）：
      // - 单次 send() 内允许至多一次上下文溢出强制压缩并重试；
      // - 收到 ResponseTruncatedEvent 时熔断本轮全部工具调用并写入错误回执让模型自愈；
      // - 并行安全工具用 Future.wait 并发执行并按原始顺序写回上下文；
      // - 内层每轮工具后检查 steering 队列，自然结束时检查 followUp 队列。
      bool overflowRecoveryAttempted = false;
      int completedToolTurns = 0;
      bool wrapUpMode = false;

      void appendQueuedInput(QueuedAgentInput input) {
        _sendEpoch++;
        final msgId =
            'user_${DateTime.now().microsecondsSinceEpoch}_$_sendEpoch';
        final trimmedCtx = input.llmContext?.trim();
        final msg = AgentMessage(
          id: msgId,
          role: AgentRole.user,
          content: input.text.trim(),
          images: input.images ?? const [],
          llmContext: trimmedCtx != null && trimmedCtx.isNotEmpty
              ? trimmedCtx
              : null,
          imageEpoch: _sendEpoch,
        );
        _messages.add(msg);
        recorder?.recordMessage(msg);
      }

      void drainSteeringQueue() {
        while (_steeringQueue.isNotEmpty) {
          appendQueuedInput(_steeringQueue.removeFirst());
        }
      }

      while (!run.isCancelled) {
        while (!run.isCancelled) {
          // 提前后台压缩；临近硬阈值才等待，避免超窗盲发。
          if (compactionEnabled && contextWindowTokens > 0) {
            final used = _estimateContextTokens(systemPrompt);
            if (used > _hardContextLimit) {
              final evt = await run.wait(compactContext());
              if (run.isCancelled) return;
              if (evt != null) yield evt;
              if (_estimateContextTokens(systemPrompt) > _hardContextLimit) {
                yield const ErrorEvent(
                  '上下文超过安全窗口，压缩未能释放足够空间。请释放旧回复、手动压缩或切换更大窗口模型。',
                  code: HarnessErrorCode.contextWindowInsufficient,
                );
                return;
              }
            } else if (backgroundCompactionEnabled &&
                used > _hardContextLimit * 0.7 &&
                _lastBackgroundSize != _messages.length) {
              _lastBackgroundSize = _messages.length;
              unawaited(compactContext());
            }
          }
          onContextChanged?.call();

          final toolsForTurn = wrapUpMode ? const <AgentTool>[] : activeTools;

          // ---- 单轮流式请求 + 溢出压缩重试 + 智能退避重试 ----
          AgentMessage? assistantMsg;
          String? giveUpReason;
          HarnessErrorCode? giveUpCode;
          String? truncatedReason;
          int attempt = 0;

          while (assistantMsg == null && giveUpReason == null) {
            attempt++;
            final assistantMsgId =
                'asst_${DateTime.now().microsecondsSinceEpoch}_$attempt';
            yield TurnStartEvent(assistantMsgId);
            if (run.isCancelled) return;

            final contentBuffer = StringBuffer();
            final thoughtsBuffer = StringBuffer();
            String? thoughtSignature;
            List<ReasoningRecord> reasoningRecords = const [];
            // 流式增量里的回复标记过滤：UI 与入库正文都不会看到回显的标记
            final contentFilter = ReplyMarkerStreamFilter();
            final thoughtFilter = ReplyMarkerStreamFilter();
            TokenUsage? usage;
            String? errorMessage;
            bool errorTransient = false;
            HarnessErrorCode? errorCode;
            Duration? errorRetryAfter;
            bool? errorServerShouldRetry;
            truncatedReason = null;
            final List<ToolCall> toolCalls = [];

            final requestMessages = _buildRequestMessages(
              systemPrompt,
              includeTurnDeltas: useMidConv,
            );
            final stream = switch (provider!) {
              final LlmMidConversationCapable capable
                  when wrapUpMode && useMidConv =>
                capable.streamChatWithOptions(
                  messages: requestMessages,
                  tools: activeTools,
                  temperature: temperature,
                  promptCacheKey: recorder?.sessionId,
                  disableToolCalling: true,
                ),
              final p => p.streamChat(
                messages: requestMessages,
                tools: toolsForTurn,
                temperature: temperature,
                promptCacheKey: recorder?.sessionId,
              ),
            };

            await for (final event in run.events(stream)) {
              if (event is ThoughtDeltaEvent) {
                final chunk = thoughtFilter.add(event.delta);
                if (chunk.isNotEmpty) {
                  thoughtsBuffer.write(chunk);
                  yield ThoughtDeltaEvent(chunk);
                }
              } else if (event is ThoughtSignatureEvent) {
                if (event.signature.isNotEmpty) {
                  thoughtSignature = event.signature;
                }
              } else if (event is ReasoningSnapshotEvent) {
                if (event.records.isNotEmpty) {
                  reasoningRecords = event.records;
                }
              } else if (event is ContentDeltaEvent) {
                final chunk = contentFilter.add(event.delta);
                if (chunk.isNotEmpty) {
                  contentBuffer.write(chunk);
                  yield ContentDeltaEvent(chunk);
                }
              } else if (event is ToolCallEvent) {
                toolCalls.add(event.toolCall);
                if (thoughtSignature == null &&
                    event.toolCall.thoughtSignature != null &&
                    event.toolCall.thoughtSignature!.isNotEmpty) {
                  thoughtSignature = event.toolCall.thoughtSignature;
                }
                yield event;
              } else if (event is ResponseTruncatedEvent) {
                truncatedReason = event.reason;
                yield event;
              } else if (event is UsageEvent) {
                usage = event.usage;
                yield event;
              } else if (event is ErrorEvent) {
                // 错误不直接透传：可重试时用 RetryEvent 呈现，彻底失败才统一报错
                errorMessage = event.error;
                errorTransient = event.transient;
                errorCode = event.code;
                errorRetryAfter = event.retryAfter;
                errorServerShouldRetry = event.serverShouldRetry;
              }
            }

            // 流结束：冲刷被扣在过滤缓冲里的尾巴 (残缺标记直接丢弃)
            final contentTail = contentFilter.flush();
            if (contentTail.isNotEmpty) {
              contentBuffer.write(contentTail);
              yield ContentDeltaEvent(contentTail);
            }
            final thoughtTail = thoughtFilter.flush();
            if (thoughtTail.isNotEmpty) {
              thoughtsBuffer.write(thoughtTail);
              yield ThoughtDeltaEvent(thoughtTail);
            }

            final content = contentBuffer.toString();
            final thoughts = thoughtsBuffer.toString();

            if (run.isCancelled) {
              // 保存已显示的半截正文/思考，不把尚未执行的工具调用写入协议历史。
              if (content.isNotEmpty ||
                  thoughts.isNotEmpty ||
                  reasoningRecords.isNotEmpty) {
                final partial = AgentMessage(
                  id: assistantMsgId,
                  replyNumber: ++_replySequence,
                  role: AgentRole.assistant,
                  content: stripReplyMarkers(content),
                  thoughts: thoughts,
                  thoughtSignature: thoughtSignature,
                  reasoningRecords: reasoningRecords,
                  usage: usage,
                  provider: providerLabel,
                  model: provider?.modelId,
                  imageEpoch: _sendEpoch,
                );
                _messages.add(partial);
                recorder?.recordMessage(partial);
              }
              return;
            }

            // 上下文溢出检测 + 单次「强制压缩并重试」兜底
            if (errorMessage != null &&
                isExplicitContextOverflow(errorMessage)) {
              if (compactionEnabled && !overflowRecoveryAttempted) {
                overflowRecoveryAttempted = true;
                final evt = await run.wait(compactContext(force: true));
                if (run.isCancelled) return;
                if (evt != null) {
                  yield evt;
                  attempt--;
                  continue;
                }
                giveUpReason = '上下文溢出且自动压缩未能释放足够空间: $errorMessage';
                giveUpCode = HarnessErrorCode.contextWindowInsufficient;
                break;
              }
              giveUpReason = '上下文溢出: $errorMessage';
              giveUpCode = HarnessErrorCode.contextWindowInsufficient;
              break;
            }

            // 瞬态错误: 尊重服务端退避信号，否则本地指数退避 + 0–25% jitter 后重试
            if (errorMessage != null) {
              if (errorServerShouldRetry == false) {
                giveUpReason = errorMessage;
                giveUpCode = errorCode;
                break;
              }
              final canRetry =
                  (errorTransient || errorServerShouldRetry == true) &&
                  attempt < maxRetryAttempts;
              if (canRetry) {
                final serverDelay = errorRetryAfter;
                if (serverDelay != null && serverDelay > maxRetryDelay) {
                  giveUpReason =
                      '服务端要求等待 ${serverDelay.inSeconds} 秒（超过上限 ${maxRetryDelay.inSeconds} 秒），已终止重试: $errorMessage';
                  giveUpCode = errorCode;
                  break;
                }
                final delay = serverDelay ?? _computeBackoffDelay(attempt);
                yield RetryEvent(
                  attempt: attempt + 1,
                  maxAttempts: maxRetryAttempts,
                  reason: errorMessage,
                  delay: delay,
                );
                await run.wait(Future<void>.delayed(delay));
                if (run.isCancelled) return;
                continue;
              }
              giveUpReason = errorTransient
                  ? '连续 $maxRetryAttempts 次请求失败: $errorMessage'
                  : errorMessage;
              giveUpCode = errorCode;
              break;
            }

            // 静默上下文溢出（例如输出 0 token 且输入接近/超过窗口上限）
            if (content.isEmpty &&
                thoughts.isEmpty &&
                toolCalls.isEmpty &&
                reasoningRecords.isEmpty &&
                isSilentContextOverflow(
                  usage,
                  contextWindowTokens,
                  truncatedByLength: truncatedReason != null,
                )) {
              if (compactionEnabled && !overflowRecoveryAttempted) {
                overflowRecoveryAttempted = true;
                final evt = await run.wait(compactContext(force: true));
                if (run.isCancelled) return;
                if (evt != null) {
                  yield evt;
                  attempt--;
                  continue;
                }
              }
              giveUpReason = '上下文可能已静默溢出模型窗口上限，请释放旧回复或手动压缩后重试。';
              giveUpCode = HarnessErrorCode.contextWindowInsufficient;
              break;
            }

            // 空响应保护: 无正文无思考无工具调用视为异常响应，占用同一重试预算
            if (content.isEmpty &&
                thoughts.isEmpty &&
                toolCalls.isEmpty &&
                reasoningRecords.isEmpty) {
              if (attempt < maxRetryAttempts) {
                const reason = '模型返回空响应';
                final delay = _computeBackoffDelay(attempt);
                yield RetryEvent(
                  attempt: attempt + 1,
                  maxAttempts: maxRetryAttempts,
                  reason: reason,
                  delay: delay,
                );
                await run.wait(Future<void>.delayed(delay));
                if (run.isCancelled) return;
                continue;
              }
              giveUpReason = '模型连续 $maxRetryAttempts 次返回空响应，请检查模型配置或稍后重试。';
              giveUpCode = HarnessErrorCode.modelRequestFailed;
              break;
            }

            assistantMsg = AgentMessage(
              id: assistantMsgId,
              replyNumber: ++_replySequence,
              role: AgentRole.assistant,
              content: stripReplyMarkers(content),
              thoughts: thoughts,
              thoughtSignature: thoughtSignature,
              reasoningRecords: reasoningRecords,
              toolCalls: toolCalls.isNotEmpty ? toolCalls : null,
              usage: usage,
              provider: providerLabel,
              model: provider?.modelId,
              imageEpoch: _sendEpoch,
            );
          }

          // 重试预算耗尽: 报错终止本次对话 (半截内容不落盘)
          if (assistantMsg == null) {
            yield ErrorEvent(
              giveUpReason ?? '模型请求失败',
              code:
                  giveUpCode ??
                  (giveUpReason == null
                      ? HarnessErrorCode.modelRequestFailed
                      : null),
            );
            return;
          }

          _messages.add(assistantMsg);
          recorder?.recordMessage(
            assistantMsg,
            provider: providerLabel,
            model: provider?.modelId,
          );

          onContextChanged?.call();

          // 没有工具调用或已处收尾轮：若无 steering 纠偏则结束内层循环
          final toolCalls = assistantMsg.toolCalls ?? const <ToolCall>[];
          if (toolCalls.isEmpty || wrapUpMode) {
            yield TurnEndEvent(assistantMsg);
            if (_steeringQueue.isNotEmpty) {
              drainSteeringQueue();
              onContextChanged?.call();
              continue;
            }
            break;
          }

          // 3. 执行工具调用（含 length 截断熔断 + 并行/串行调度）并按原始顺序写回上下文
          if (truncatedReason != null) {
            for (var i = 0; i < toolCalls.length; i++) {
              final call = toolCalls[i];
              final result = ToolResult(
                toolCallId: call.id,
                toolName: call.name,
                isError: true,
                content:
                    '工具 "${call.name}" 未执行：模型输出触及最大 Token 上限，参数可能被截断。请重新发起完整调用。',
              );
              final toolMsg = AgentMessage(
                id: 'tool_${DateTime.now().microsecondsSinceEpoch}_${i}_${call.id}',
                role: AgentRole.tool,
                content: result.content,
                toolCallId: call.id,
                toolName: call.name,
                isError: result.isError,
                imageEpoch: _sendEpoch,
              );
              _messages.add(toolMsg);
              recorder?.recordMessage(toolMsg);
              if (!run.isCancelled) yield ToolResultEvent(result);
            }
          } else {
            final shouldRunSequential =
                toolCalls.length <= 1 ||
                toolCalls.any(
                  (c) =>
                      (tools.get(c.name)?.executionMode ??
                          ToolExecutionMode.sequential) ==
                      ToolExecutionMode.sequential,
                );

            if (shouldRunSequential) {
              for (var i = 0; i < toolCalls.length; i++) {
                final call = toolCalls[i];
                final result = await _executeSingleToolCall(
                  call,
                  allowedToolNames: allowedToolNames,
                  run: run,
                );
                final toolMsg = AgentMessage(
                  id: 'tool_${DateTime.now().microsecondsSinceEpoch}_${i}_${call.id}',
                  role: AgentRole.tool,
                  content: result.content,
                  toolCallId: call.id,
                  toolName: call.name,
                  isError: result.isError,
                  imageBase64: result.imageBase64,
                  imageMimeType: result.imageMimeType,
                  imageEpoch: _sendEpoch,
                );
                _messages.add(toolMsg);
                recorder?.recordMessage(toolMsg);
                if (!run.isCancelled) yield ToolResultEvent(result);
              }
            } else {
              final results = await Future.wait([
                for (final call in toolCalls)
                  _executeSingleToolCall(
                    call,
                    allowedToolNames: allowedToolNames,
                    run: run,
                  ),
              ]);
              for (var i = 0; i < toolCalls.length; i++) {
                final call = toolCalls[i];
                final result = results[i];
                final toolMsg = AgentMessage(
                  id: 'tool_${DateTime.now().microsecondsSinceEpoch}_${i}_${call.id}',
                  role: AgentRole.tool,
                  content: result.content,
                  toolCallId: call.id,
                  toolName: call.name,
                  isError: result.isError,
                  imageBase64: result.imageBase64,
                  imageMimeType: result.imageMimeType,
                  imageEpoch: _sendEpoch,
                );
                _messages.add(toolMsg);
                recorder?.recordMessage(toolMsg);
                if (!run.isCancelled) yield ToolResultEvent(result);
              }
            }
          }
          if (run.isCancelled) return;

          completedToolTurns++;

          if (_steeringQueue.isNotEmpty) {
            drainSteeringQueue();
            onContextChanged?.call();
          }

          // 工具轮数达到上限: 注入收尾提示，下一轮进入无工具强制总结模式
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
        if (_followUpQueue.isNotEmpty) {
          appendQueuedInput(_followUpQueue.removeFirst());
          completedToolTurns = 0;
          wrapUpMode = false;
          onContextChanged?.call();
          continue;
        }
        break;
      }
    } finally {
      _steeringQueue.clear();
      _followUpQueue.clear();
      _activeAllowedToolNames = null;
      run.cancel();
      if (identical(_activeRun, run)) _activeRun = null;
      onContextChanged?.call();
    }
  }

  Future<ToolResult> _executeSingleToolCall(
    ToolCall call, {
    required Set<String> allowedToolNames,
    required _HarnessRun run,
  }) async {
    var targetName = call.name;
    var effectiveArgs = call.arguments;
    var tool = tools.get(targetName);
    if (tool == null) {
      final legacyAction = DanbooruTagsTool.legacyActionForToolName(targetName);
      if (legacyAction != null && tools.get('danbooru_tags') != null) {
        targetName = 'danbooru_tags';
        tool = tools.get(targetName);
        effectiveArgs = {...call.arguments, 'action': legacyAction};
      }
    }
    if (run.isCancelled) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '用户已中断，工具调用未完成。',
        isError: true,
      );
    }
    if (tool == null) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '错误：未知工具 "${call.name}"',
        isError: true,
      );
    }
    if (!allowedToolNames.contains(targetName) ||
        !currentPreset.isToolEnabled(targetName)) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '错误：当前预设未启用工具 "${call.name}"，未执行。',
        isError: true,
      );
    }
    Future<ToolResult> executeSafely() async {
      try {
        return await tool!.execute(call.id, effectiveArgs);
      } catch (e) {
        return ToolResult(
          toolCallId: call.id,
          toolName: call.name,
          content: '工具 "${call.name}" 执行异常: $e',
          isError: true,
        );
      }
    }

    return await run.wait(executeSafely()) ??
        ToolResult(
          toolCallId: call.id,
          toolName: call.name,
          content: '用户已中断；已启动的外部操作可能仍在执行。',
          isError: true,
        );
  }

  // ---------------------------------------------------------------------------
  // 请求上下文构建 (图片一次性展示 + 压缩窗口)
  // ---------------------------------------------------------------------------

  // 非 ASCII 保守按一字符一 token 估计，避免中文 chars/4 严重低估。
  static int _estimateTextTokens(String text) {
    var ascii = 0;
    var other = 0;
    for (final code in text.runes) {
      if (code < 128) {
        ascii++;
      } else {
        other++;
      }
    }
    return (ascii / 4).ceil() + other;
  }

  /// 注入一条中段系统指令 (`/sys` 入口)：落盘并保留在消息流中，
  /// 在下一轮请求中直接生效，Gemini 4 Interactions 端点不击穿前序缓存。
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

  /// 当前请求上下文窗口内生效的用户中段系统指令列表
  List<AgentMessage> get activeUserSystemInstructions => _messages
      .skip(_contextStartIndex)
      .where((m) => m.isUserSystemInstruction)
      .toList(growable: false);

  /// 直接插入一条系统/通知消息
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

  /// 从会话快照恢复历史消息 (启动时续接上次会话)。
  /// 恢复的消息图片轮次为 0，不会重新发给模型 (避免重启后旧图灌满上下文)。
  void restoreMessages(List<AgentMessage> messages) {
    _messages.addAll(messages);
    _resetCompaction();
    _restoreReplyNumbers();
  }

  /// 替换当前消息列表 (切换会话时调用)
  void setMessages(List<AgentMessage> messages) {
    _messages.clear();
    _messages.addAll(messages);
    _resetCompaction();
    _restoreReplyNumbers();
  }

  /// 回退/撤销到指定 messageId (保留该消息及之前的内容，丢弃之后的所有消息)
  bool rewindToMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return false;
    _truncateKeeping(idx + 1);
    return true;
  }

  /// 回退到指定消息之前：丢弃该消息及其后的全部内容。
  /// 成功时返回被丢弃的目标消息，供调用方放回输入框；找不到时返回 null。
  AgentMessage? rewindBeforeMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return null;
    final target = _messages[idx];
    _truncateKeeping(idx);
    return target;
  }

  void _truncateKeeping(int keepCount) {
    _invalidateCompaction();
    final sequence = _replySequence;
    if (keepCount < _messages.length) {
      _messages.removeRange(keepCount, _messages.length);
    }
    recorder?.rewindToMessageCount(keepCount);
    final keptIds = {for (final m in _messages) m.id};
    _collapsedImageMessageIds.retainAll(keptIds);
    // 回溯点落在压缩窗口之外时，压缩状态已无意义，重置为完整上下文
    if (keepCount <= _contextStartIndex) {
      _resetCompaction();
    } else {
      final droppedDelta = _turnDeltas.keys.any((id) => !keptIds.contains(id));
      if (droppedDelta) {
        _resetMidConversationAnchor(clearMountedTools: true);
      }
    }
    _replySequence = sequence;
    _usageFloor = _messages.length;
    onContextChanged?.call();
  }

  /// 清空对话记录
  void clearMessages() {
    _messages.clear();
    _resetCompaction();
    recorder?.startNewSession();
  }

  void _restoreReplyNumbers() {
    _replySequence = 0;
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      if (m.role != AgentRole.assistant) continue;
      final n = m.replyNumber ?? _replySequence + 1;
      if (n > _replySequence) _replySequence = n;
      _messages[i] = m.copyWith(
        replyNumber: n,
        content: stripReplyMarkers(m.content),
      );
    }
  }

  Duration _computeBackoffDelay(int attempt) {
    if (retryBaseDelay == Duration.zero) return Duration.zero;
    final rawUs = retryBaseDelay.inMicroseconds * (1 << (attempt - 1));
    final jitterFactor = 0.75 + _retryRandom.nextDouble() * 0.25;
    final jittered = Duration(microseconds: (rawUs * jitterFactor).round());
    return jittered > maxRetryDelay ? maxRetryDelay : jittered;
  }

  void _resetCompaction() {
    _invalidateCompaction();
    _resetMidConversationAnchor(clearMountedTools: true);
    memory.clear();
    _collapsedImageMessageIds.clear();
    _steeringQueue.clear();
    _followUpQueue.clear();
    _replySequence = 0;
    _usageFloor = _messages.length;
    _compactionError = null;
    _compactionSummary = null;
    _compactedMemorySnapshot = null;
    _contextStartIndex = 0;
  }
}

/// 运行中排队等待发送的用户消息条目（供 UI 展示、提前插队或移除）
class QueuedAgentInput {
  final String id;
  final String text;
  final List<AgentMessageImage>? images;
  final String? llmContext;

  const QueuedAgentInput({
    required this.id,
    required this.text,
    this.images,
    this.llmContext,
  });
}

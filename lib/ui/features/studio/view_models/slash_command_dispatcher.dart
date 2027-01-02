import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/tools/studio_params_tool.dart'
    show buildStudioParamsReport, resolveStudioEffectivePrompts;
import 'package:novelai_harness/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';

/// 需要由对话卡片壳层触发的界面导航动作（不往聊天流写入冗余气泡）
enum SlashUiAction { openRewind, openSessions, openExport }

/// 斜杠指令执行结果
class SlashDispatchResult {
  /// 是否作为合法斜杠指令消费了本次输入；false 表示应放行按普通聊天消息发送
  final bool handled;

  /// 可选界面导航动作（如打开回溯视图、会话列表或导出弹窗）
  final SlashUiAction? uiAction;

  /// 可选轻提示文案（不污染对话流与 Prompt Cache）
  final String? toastMessage;

  /// 轻提示是否为警告/错误语气
  final bool isWarningToast;

  /// 若指令后附带了后续对话正文（如 `/skill id 帮我画图`、`/model sonnet 润色`），
  /// 调用方应立即以该正文（连同原始附件）发起正常 Agent 对话
  final String? forwardPrompt;

  /// 随 [forwardPrompt] 一并注入的隐式 LLM 上下文（如技能指令）
  final String? forwardLlmContext;

  /// 若执行了无后续正文的 `/skill <id>`，返回目标技能摘要供输入栏挂载为技能胶囊
  final SlashSkillChipInfo? mountedSkill;

  /// 若执行了无后续正文的 `/session <会话>`，返回目标会话摘要供输入栏挂载为引用胶囊
  final SlashSessionChipInfo? mountedSession;

  const SlashDispatchResult({
    this.handled = true,
    this.uiAction,
    this.toastMessage,
    this.isWarningToast = false,
    this.forwardPrompt,
    this.forwardLlmContext,
    this.mountedSkill,
    this.mountedSession,
  });

  const SlashDispatchResult.notHandled() : this(handled: false);

  const SlashDispatchResult.uiAction(SlashUiAction action)
    : this(handled: true, uiAction: action);

  const SlashDispatchResult.toast(String message, {bool warning = false})
    : this(handled: true, toastMessage: message, isWarningToast: warning);
}

/// 斜杠指令分发器宿主契约，解耦指令解析执行与 StudioViewModel 全貌。
abstract interface class SlashCommandHost {
  AppLocalizations get l10n;
  NaiGenerationParams get params;
  bool get isComfyUiMode;
  List<AgentPreset> get presets;
  List<Skill> get availableSkills;
  Skill? findSkill(String id);
  List<LlmProviderConfig> get llmProviders;
  LlmProviderConfig get activeLlmProvider;
  ThinkingEffort get currentThinkingEffort;
  bool get hasProvider;
  bool get hasMessages;
  bool get canRetryLastTurn;
  List<AgentMessage> get messages;
  List<AgentMessage> get activeUserSystemInstructions;
  Map<int, String> get contextNotes;
  String? get currentSessionId;
  List<SessionInfo> get sessions;
  NaiAccountInfo? get accountInfo;
  String? get errorMessage;
  NaiGeneratedImage? get selectedImage;
  bool get supportsRtxUpscale;

  void addInfoMessage(String text);
  void addSystemInstruction(String text);
  int addContextNote(String text);
  bool deleteContextNote(int id);
  void clearContextNotes();
  void grantSessionReference(String sessionId, String title);
  Future<void> refreshSessions();
  void setStatusMessage(String? message);
  void notifyView();
  void selectPreset(AgentPreset preset);
  void switchActiveProviderAndModel(String providerId, String modelId);
  void setThinkingEffort(ThinkingEffort effort);
  Future<CompactionEvent?> compactContext({bool force = false});
  Future<void> createNewSession({String? title});
  Future<void> rewindToMessage(String messageId);
  Future<void> retryLastTurn();
  Future<void> renameSession(String sessionId, String newTitle);
  Future<void> refreshAccountInfo();
  Future<void> upscaleSelected();
  Future<void> upscaleSelectedRtx();
  void updateParams(NaiGenerationParams newParams);
  Future<void> generateImage();
}

/// Studio 斜杠指令无状态分发器：仅处理已注册的内置命令与别名。
final class SlashCommandDispatcher {
  SlashCommandDispatcher._();

  /// 解析并执行一条以 `/` 开头的指令；非已注册命令返回 [SlashDispatchResult.notHandled]。
  static Future<SlashDispatchResult> dispatch(
    String input,
    SlashCommandHost host,
  ) async {
    final parsed = parseSlashCommandInput(input);
    if (parsed == null) return const SlashDispatchResult.notHandled();

    final cmd = parsed.command.name;
    final args = parsed.rawArgs;
    final l10n = host.l10n;

    switch (cmd) {
      case '/help':
        host.addInfoMessage(buildSlashHelpText(l10n));
        host.notifyView();
        return const SlashDispatchResult();

      case '/params':
        host.addInfoMessage(
          buildStudioParamsReport(
            host.params,
            title: l10n.vmSlashParamsTitle,
            effectivePrompts: resolveStudioEffectivePrompts(
              host.params,
              isComfyUi: host.isComfyUiMode,
            ),
          ),
        );
        host.notifyView();
        return const SlashDispatchResult();

      case '/preset':
        return _handlePreset(args, host, l10n);

      case '/skill':
        return _handleSkill(args, host, l10n);

      case '/model':
        return _handleModel(args, host, l10n);

      case '/think':
        return _handleThink(args, host, l10n);

      case '/sys':
        _handleSys(args, host, l10n);
        host.notifyView();
        return const SlashDispatchResult();

      case '/note':
        return _handleNote(args, host, l10n);

      case '/compact':
        await _handleCompact(host, l10n);
        return const SlashDispatchResult();

      case '/new':
        await host.createNewSession(title: args.isEmpty ? null : args);
        host.notifyView();
        return SlashDispatchResult.toast(
          args.isEmpty ? l10n.slashNewNoTitle : l10n.slashNewWithTitle(args),
        );

      case '/undo':
        return _handleUndo(host, l10n);

      case '/retry':
        return _handleRetry(host, l10n);

      case '/rewind':
        return const SlashDispatchResult.uiAction(SlashUiAction.openRewind);

      case '/session':
        return _handleSessionReference(args, host, l10n);

      case '/sessions':
        return const SlashDispatchResult.uiAction(SlashUiAction.openSessions);

      case '/export':
        return const SlashDispatchResult.uiAction(SlashUiAction.openExport);

      case '/rename':
        return _handleRename(args, host, l10n);

      case '/account':
        await _handleAccount(host, l10n);
        return const SlashDispatchResult();

      case '/size':
        return _handleSize(args, host, l10n);

      case '/upscale':
        return _handleUpscale(args, host, l10n);

      case '/nai':
        return _handleNai(args, host, l10n);

      default:
        return const SlashDispatchResult.notHandled();
    }
  }

  static SlashDispatchResult _handlePreset(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    if (args.isEmpty) {
      final listStr = host.presets
          .map((p) => '• ${p.name} (${p.id})')
          .join('\n');
      host.addInfoMessage(
        '${l10n.slashPresetListIntro}\n$listStr\n${l10n.slashPresetUsage}',
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final resolved = matchSlashTargetWithTrailingPrompt<AgentPreset>(
      rawArgs: args,
      items: host.presets,
      keysOf: (p) => [p.id, p.name],
    );
    final preset = resolved.match;
    if (preset == null) {
      return SlashDispatchResult.toast(
        l10n.slashPresetNotFound(resolved.query),
        warning: true,
      );
    }

    host.selectPreset(preset);
    host.notifyView();
    return SlashDispatchResult(
      toastMessage: l10n.slashPresetSwitched(preset.name),
      forwardPrompt: resolved.trailingPrompt.isEmpty
          ? null
          : resolved.trailingPrompt,
    );
  }

  static SlashDispatchResult _handleSkill(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    if (args.isEmpty) {
      final listStr = host.availableSkills
          .map((s) => '• ${s.id}: ${s.name}')
          .join('\n');
      host.addInfoMessage(
        '${l10n.slashSkillListIntro}\n$listStr\n${l10n.slashSkillUsage}',
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final resolved = matchSlashTargetWithTrailingPrompt<Skill>(
      rawArgs: args,
      items: host.availableSkills,
      keysOf: (s) => [s.id, s.name],
    );
    final skill = resolved.match ?? host.findSkill(resolved.query);
    if (skill == null) {
      return SlashDispatchResult.toast(
        l10n.slashSkillNotFound(resolved.query),
        warning: true,
      );
    }

    if (resolved.trailingPrompt.isNotEmpty) {
      return SlashDispatchResult(
        toastMessage: l10n.slashSkillApplied(skill.name),
        forwardPrompt: resolved.trailingPrompt,
        forwardLlmContext: formatSkillContextBlock([skill]),
      );
    }

    // 无后续正文时返回 mountedSkill，由输入栏挂载为可移除技能胶囊，不向聊天流刷入长系统提示词
    return SlashDispatchResult(
      toastMessage: l10n.slashSkillApplied(skill.name),
      mountedSkill: SlashSkillChipInfo(
        id: skill.id,
        name: skill.name,
        description: skill.description,
      ),
    );
  }

  static SlashDispatchResult _handleModel(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    final candidates = <({LlmProviderConfig provider, LlmModelConfig model})>[
      for (final provider in host.llmProviders)
        for (final model in provider.models) (provider: provider, model: model),
    ];

    if (args.isEmpty) {
      final activeProvider = host.activeLlmProvider;
      final activeModelId = activeProvider.activeModelId;
      final lines = candidates
          .map((c) {
            final isCurrent =
                c.provider.id == activeProvider.id &&
                c.model.id == activeModelId;
            final mark = isCurrent ? ' ✓' : '';
            return '• ${c.model.name} (${c.provider.name} / ${c.model.id})$mark';
          })
          .join('\n');
      host.addInfoMessage(
        '${l10n.slashModelListIntro}\n$lines\n${l10n.slashModelUsage}',
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final resolved =
        matchSlashTargetWithTrailingPrompt<
          ({LlmProviderConfig provider, LlmModelConfig model})
        >(
          rawArgs: args,
          items: candidates,
          keysOf: (c) => [
            '${c.provider.id}/${c.model.id}',
            '${c.provider.name}/${c.model.name}',
            c.model.id,
            c.model.name,
          ],
        );

    final picked = resolved.match;
    if (picked == null) {
      return SlashDispatchResult.toast(
        l10n.slashModelNotFound(resolved.query),
        warning: true,
      );
    }

    host.switchActiveProviderAndModel(picked.provider.id, picked.model.id);
    host.notifyView();
    return SlashDispatchResult(
      toastMessage: l10n.slashModelSwitched(
        '${picked.provider.name} · ${picked.model.name}',
      ),
      forwardPrompt: resolved.trailingPrompt.isEmpty
          ? null
          : resolved.trailingPrompt,
    );
  }

  static SlashDispatchResult _handleThink(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    final activeModel = host.activeLlmProvider.activeModel;
    final levels = activeModel.availableThinkingLevels;
    if (!activeModel.supportsThinking || levels.isEmpty) {
      return SlashDispatchResult.toast(
        l10n.slashThinkUnsupported,
        warning: true,
      );
    }

    final levelListText = levels
        .map((e) => '${e.id}(${thinkingEffortLabelOf(l10n, e)})')
        .join(' / ');

    if (args.isEmpty) {
      host.addInfoMessage(
        l10n.slashThinkListIntro(
          levelListText,
          thinkingEffortLabelOf(l10n, host.currentThinkingEffort),
        ),
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final resolved = matchSlashTargetWithTrailingPrompt<ThinkingEffort>(
      rawArgs: args,
      items: levels,
      keysOf: (e) => [
        e.id,
        thinkingEffortLabelOf(l10n, e),
        if (e == ThinkingEffort.none) 'off',
      ],
    );
    final effort = resolved.match;
    if (effort == null) {
      return SlashDispatchResult.toast(
        l10n.slashThinkInvalid(resolved.query, levelListText),
        warning: true,
      );
    }

    host.setThinkingEffort(effort);
    host.notifyView();
    return SlashDispatchResult(
      toastMessage: l10n.slashThinkSwitched(
        thinkingEffortLabelOf(l10n, effort),
      ),
      forwardPrompt: resolved.trailingPrompt.isEmpty
          ? null
          : resolved.trailingPrompt,
    );
  }

  static void _handleSys(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    if (args.isEmpty) {
      final active = host.activeUserSystemInstructions;
      if (active.isEmpty) {
        host.addInfoMessage(l10n.slashSysUsage);
      } else {
        final lines = [
          for (var i = 0; i < active.length; i++)
            '${i + 1}. ${active[i].content}',
        ].join('\n');
        host.addInfoMessage(
          '${l10n.slashSysActiveIntro}\n$lines\n\n${l10n.slashSysUsage}',
        );
      }
      return;
    }
    host.addSystemInstruction(args);
  }

  static SlashDispatchResult _handleNote(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    if (args.isEmpty) {
      final notes = host.contextNotes;
      if (notes.isEmpty) {
        return SlashDispatchResult.toast(l10n.slashNoteEmpty);
      }
      final lines = notes.entries
          .map((e) => '#${e.key}  ${e.value}')
          .join('\n');
      host.addInfoMessage(
        '${l10n.slashNoteListIntro(notes.length)}\n$lines\n\n${l10n.slashNoteUsage}',
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final split = splitFirstSlashArg(args);
    final verb = split.target.toLowerCase();
    if (verb == 'clear' && split.rest.isEmpty) {
      host.clearContextNotes();
      host.notifyView();
      return SlashDispatchResult.toast(l10n.slashNoteCleared);
    }

    if ((verb == 'del' ||
            verb == 'rm' ||
            verb == 'delete' ||
            verb == 'remove') &&
        split.rest.isNotEmpty) {
      final idText = split.rest.trim().replaceFirst(RegExp(r'^#'), '');
      final id = int.tryParse(idText);
      if (id == null || id <= 0) {
        return SlashDispatchResult.toast(l10n.slashNoteUsage, warning: true);
      }
      final removed = host.deleteContextNote(id);
      host.notifyView();
      return removed
          ? SlashDispatchResult.toast(l10n.slashNoteDeleted(id))
          : SlashDispatchResult.toast(
              l10n.slashNoteNotFound(id),
              warning: true,
            );
    }

    final id = host.addContextNote(args);
    host.notifyView();
    return SlashDispatchResult.toast(l10n.slashNoteAdded(id));
  }

  static Future<void> _handleCompact(
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    if (!host.hasProvider) {
      host.addInfoMessage(l10n.slashCompactNoProvider);
      host.notifyView();
      return;
    }
    if (!host.hasMessages) {
      host.addInfoMessage(l10n.slashCompactEmpty);
      host.notifyView();
      return;
    }
    host.setStatusMessage(l10n.slashCompactRunning);
    host.notifyView();
    final evt = await host.compactContext(force: true);
    host.setStatusMessage(null);
    if (evt == null) {
      host.addInfoMessage(l10n.slashCompactNothing);
    } else {
      host.addInfoMessage(
        l10n.slashCompactDone(evt.tokensBefore, evt.tokensAfter, evt.summary),
      );
    }
    host.notifyView();
  }

  static Future<SlashDispatchResult> _handleUndo(
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    final msgs = host.messages;
    var lastUserIdx = -1;
    for (var i = msgs.length - 1; i >= 0; i--) {
      final m = msgs[i];
      if (m.role == AgentRole.user && !m.id.startsWith('limit_')) {
        lastUserIdx = i;
        break;
      }
    }
    if (lastUserIdx < 0) {
      return SlashDispatchResult.toast(l10n.slashUndoNothing, warning: true);
    }
    await host.rewindToMessage(msgs[lastUserIdx].id);
    return const SlashDispatchResult();
  }

  static Future<SlashDispatchResult> _handleRetry(
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    if (!host.canRetryLastTurn) {
      return SlashDispatchResult.toast(l10n.slashRetryNothing, warning: true);
    }
    await host.retryLastTurn();
    return const SlashDispatchResult();
  }

  static Future<SlashDispatchResult> _handleSessionReference(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    await host.refreshSessions();
    final currentId = host.currentSessionId;
    final candidates = host.sessions
        .where((s) => s.id != currentId)
        .toList(growable: false);

    if (candidates.isEmpty) {
      return SlashDispatchResult.toast(l10n.slashSessionEmpty, warning: true);
    }

    if (args.isEmpty) {
      final listStr = candidates
          .take(12)
          .map(
            (s) =>
                '• ${s.title} (${s.id}, ${l10n.slashSessionMsgCount(s.messageCount)})',
          )
          .join('\n');
      host.addInfoMessage(
        '${l10n.slashSessionListIntro}\n$listStr\n${l10n.slashSessionUsage}',
      );
      host.notifyView();
      return const SlashDispatchResult();
    }

    final resolved = matchSlashTargetWithTrailingPrompt<SessionInfo>(
      rawArgs: args,
      items: candidates,
      keysOf: (s) => [s.id, s.title],
    );
    final session = resolved.match;
    if (session == null) {
      return SlashDispatchResult.toast(
        l10n.slashSessionNotFound(resolved.query),
        warning: true,
      );
    }

    host.grantSessionReference(session.id, session.title);
    host.notifyView();
    final info = SlashSessionChipInfo(
      id: session.id,
      title: session.title,
      messageCount: session.messageCount,
    );

    if (resolved.trailingPrompt.isNotEmpty) {
      return SlashDispatchResult(
        toastMessage: l10n.slashSessionAttached(session.title),
        forwardPrompt: resolved.trailingPrompt,
        forwardLlmContext: formatSessionReferenceContextBlock([info]),
      );
    }

    return SlashDispatchResult(
      toastMessage: l10n.slashSessionAttached(session.title),
      mountedSession: info,
    );
  }

  static Future<SlashDispatchResult> _handleRename(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    if (args.isEmpty) {
      return SlashDispatchResult.toast(l10n.slashRenameUsage, warning: true);
    }
    final sid = host.currentSessionId;
    if (sid == null) {
      return SlashDispatchResult.toast(
        l10n.slashRenameNoSession,
        warning: true,
      );
    }
    await host.renameSession(sid, args);
    host.notifyView();
    return SlashDispatchResult.toast(l10n.slashRenamed(args));
  }

  static Future<void> _handleAccount(
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    await host.refreshAccountInfo();
    final info = host.accountInfo;
    if (info != null) {
      final quotaLine = info.v5QuotaExhausted
          ? '\n${l10n.slashAccountQuotaExhausted}'
          : '';
      host.addInfoMessage(
        '${l10n.slashAccountTitle}\n'
        '${l10n.slashAccountTier(info.tierName)}\n'
        '${l10n.slashAccountStamina(info.staminaPercent.toStringAsFixed(1))}\n'
        '${l10n.slashAccountAnlas(info.totalAnlas, info.fixedAnlas, info.purchasedAnlas)}'
        '$quotaLine',
      );
    } else {
      host.addInfoMessage(l10n.slashAccountFailed);
    }
    host.notifyView();
  }

  static SlashDispatchResult _handleSize(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) {
    if (args.isEmpty) {
      final list = kSlashSizePresets
          .map(
            (p) =>
                '• ${p.id} (${slashSizePresetLabelOf(l10n, p)} ${p.dimensionLabel})',
          )
          .join('\n');
      host.addInfoMessage(list);
      host.notifyView();
      return const SlashDispatchResult();
    }

    final parsed = parseSlashSizeSpec(args);
    if (parsed == null) {
      return SlashDispatchResult.toast(
        l10n.slashSizeInvalid(args),
        warning: true,
      );
    }
    host.updateParams(
      host.params.copyWith(width: parsed.width, height: parsed.height),
    );
    host.notifyView();
    return SlashDispatchResult.toast(
      l10n.slashSizeSwitched(parsed.width, parsed.height),
    );
  }

  static Future<SlashDispatchResult> _handleUpscale(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    if (host.selectedImage == null) {
      return SlashDispatchResult.toast(l10n.slashUpscaleNoImage, warning: true);
    }

    final mode = splitFirstSlashArg(args).target.toLowerCase();
    if (mode == 'rtx') {
      if (!host.supportsRtxUpscale) {
        return SlashDispatchResult.toast(
          l10n.slashUpscaleRtxUnavailable,
          warning: true,
        );
      }
      await host.upscaleSelectedRtx();
    } else {
      await host.upscaleSelected();
    }

    host.notifyView();
    if (host.errorMessage != null) {
      return const SlashDispatchResult();
    }
    return SlashDispatchResult.toast(l10n.slashUpscaleDone);
  }

  static Future<SlashDispatchResult> _handleNai(
    String args,
    SlashCommandHost host,
    AppLocalizations l10n,
  ) async {
    final parsed = parseSlashResolutionFlags(
      args,
      fallbackWidth: host.params.width,
      fallbackHeight: host.params.height,
    );
    final effectivePrompt = parsed.prompt.isNotEmpty
        ? parsed.prompt
        : host.params.prompt.trim();
    if (effectivePrompt.isEmpty) {
      return SlashDispatchResult.toast(l10n.slashNaiUsage, warning: true);
    }

    host.updateParams(
      host.params.copyWith(
        prompt: effectivePrompt,
        width: parsed.width,
        height: parsed.height,
      ),
    );
    await host.generateImage();
    final selected = host.selectedImage;
    if (host.errorMessage == null && selected != null) {
      host.addInfoMessage(
        l10n.slashNaiDone(
          selected.localFilePath ?? l10n.slashNaiDoneFallback,
          parsed.width,
          parsed.height,
          selected.seed,
        ),
      );
    }
    host.notifyView();
    return const SlashDispatchResult();
  }
}

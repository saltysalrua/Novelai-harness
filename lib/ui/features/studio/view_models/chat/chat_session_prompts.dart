part of 'chat_session_controller.dart';

class _QueuedQuestionPrompt {
  _QueuedQuestionPrompt({
    required this.prompt,
    required this.view,
    required this.cancelOnChatAbort,
  });

  final AgentQuestionPrompt prompt;
  final ActiveQuestionView view;
  final bool cancelOnChatAbort;
  Timer? timeoutTimer;
}

mixin _ChatSessionPromptsMixin on _ChatSessionCore {
  void _cancelQuestionEntry(_QueuedQuestionPrompt entry) {
    entry.timeoutTimer?.cancel();
    entry.timeoutTimer = null;
    final removed = _questionQueue.remove(entry);
    if (!entry.prompt.completer.isCompleted) {
      entry.prompt.completer.complete(null);
    }
    if (removed) {
      _syncActiveQuestionFromQueue();
      if (isAlive) _broadcastLocal();
    }
  }

  /// 呈现 AI 提问卡片 (内嵌于 AgentCard 对话流中)，支持并发 FIFO 排队、超时与外部取消。
  Future<List<String>?> presentQuestionsToUser(
    List<AgentQuestion> questions, {
    bool isPayment = false,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) async {
    if (!isAlive) return null;
    final completer = Completer<List<String>?>();
    final prompt = AgentQuestionPrompt(
      questions: questions,
      completer: completer,
      isPayment: isPayment,
    );
    final view = ActiveQuestionView(
      isPayment: isPayment,
      questions: [
        for (final q in questions)
          ActiveQuestionItemView(
            question: q.question,
            header: q.header,
            multiSelect: q.multiSelect,
            allowCustomInput: q.allowCustomInput,
            options: [
              for (final opt in q.options)
                ActiveQuestionOptionView(
                  label: opt.label,
                  description: opt.description,
                ),
            ],
          ),
      ],
    );
    final entry = _QueuedQuestionPrompt(
      prompt: prompt,
      view: view,
      cancelOnChatAbort: cancelOnChatAbort,
    );
    _questionQueue.addLast(entry);
    if (_questionQueue.length == 1) {
      _syncActiveQuestionFromQueue();
      _broadcastLocal();
    }

    if (timeout != null) {
      entry.timeoutTimer = Timer(timeout, () => _cancelQuestionEntry(entry));
    }
    if (cancelSignal != null) {
      unawaited(
        cancelSignal.then(
          (_) => _cancelQuestionEntry(entry),
          onError: (Object _, StackTrace _) => _cancelQuestionEntry(entry),
        ),
      );
    }

    try {
      final answers = await completer.future;
      return answers;
    } finally {
      entry.timeoutTimer?.cancel();
      entry.timeoutTimer = null;
      _questionQueue.remove(entry);
      _syncActiveQuestionFromQueue();
      if (isAlive) _broadcastLocal();
    }
  }

  /// 付费生图申请确认 (内嵌于对话流，纯选择按钮，禁止自定义文本框)
  Future<bool> confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) async {
    final reasons = buildPaidGenerationReasons(params);
    final reasonText = reasons.isEmpty
        ? _host.l10n.vmCostNoOpusQuota
        : reasons.join('、');
    final costText = estimatedCost > 0
        ? _host.l10n.vmCostEstimate(estimatedCost)
        : _host.l10n.vmCostWillCost;
    final answer = await presentQuestionsToUser(
      [
        AgentQuestion(
          header: _host.l10n.vmCostTitle,
          question: _host.l10n.vmCostGenQuestion(reasonText, costText),
          allowCustomInput: false,
          options: [
            AgentQuestionOption(
              label: _host.l10n.vmCostGenConfirm,
              description: _host.l10n.vmCostGenConfirmDesc,
            ),
            AgentQuestionOption(
              label: _host.l10n.vmCostGenCancel,
              description: _host.l10n.vmCostGenCancelDesc,
            ),
          ],
        ),
      ],
      isPayment: true,
      timeout: timeout,
      cancelSignal: cancelSignal,
      cancelOnChatAbort: cancelOnChatAbort,
    );

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(_host.l10n.vmCostGenConfirm);
  }

  /// 付费超分确认 (内嵌于对话流，纯选择按钮)
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) async {
    final answer = await presentQuestionsToUser(
      [
        AgentQuestion(
          header: _host.l10n.vmCostTitle,
          question: _host.l10n.vmCostUpscaleQuestion(
            inputWidth,
            inputHeight,
            estimatedCost,
          ),
          allowCustomInput: false,
          options: [
            AgentQuestionOption(
              label: _host.l10n.vmCostUpscaleConfirm,
              description: _host.l10n.vmCostUpscaleConfirmDesc,
            ),
            AgentQuestionOption(
              label: _host.l10n.vmCostUpscaleCancel,
              description: _host.l10n.vmCostUpscaleCancelDesc,
            ),
          ],
        ),
      ],
      isPayment: true,
      timeout: timeout,
      cancelSignal: cancelSignal,
      cancelOnChatAbort: cancelOnChatAbort,
    );

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(_host.l10n.vmCostUpscaleConfirm);
  }

  /// 外部计费 AI 整图编辑确认 (供本机 MCP ask 策略使用)
  Future<bool> confirmPaidAiEdit({
    required String providerName,
    required String modelId,
    required AiImageEditTask task,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) async {
    final confirmLabel = _host.l10n.vmCostGenConfirm;
    final cancelLabel = _host.l10n.vmCostGenCancel;
    final answer = await presentQuestionsToUser(
      [
        AgentQuestion(
          header: _host.l10n.vmCostTitle,
          question:
              '即将调用外部计费绘图模型「$providerName / $modelId」执行 AI 整图编辑（${task.id}），是否允许本次调用？',
          allowCustomInput: false,
          options: [
            AgentQuestionOption(
              label: confirmLabel,
              description: _host.l10n.vmCostGenConfirmDesc,
            ),
            AgentQuestionOption(
              label: cancelLabel,
              description: _host.l10n.vmCostGenCancelDesc,
            ),
          ],
        ),
      ],
      isPayment: true,
      timeout: timeout,
      cancelSignal: cancelSignal,
      cancelOnChatAbort: cancelOnChatAbort,
    );

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(confirmLabel);
  }

  /// 工作区终端命令执行审批（内嵌于对话流，支持允许本次 / 允许并记住 / 拒绝）
  Future<WorkspaceApprovalDecision> confirmWorkspaceCommand({
    required String command,
    required String workingDir,
    required WorkspaceCommandAnalysis analysis,
    required bool canRemember,
  }) async {
    final l10n = _host.l10n;
    final clippedCommand = command.length > 420
        ? '${command.substring(0, 420)}...'
        : command;
    final baseQuestion = l10n.vmWorkspaceExecQuestion(
      workingDir.trim().isEmpty ? '.' : workingDir.trim(),
      clippedCommand,
    );
    final question = (analysis.isHighRisk && analysis.highRiskReason != null)
        ? '$baseQuestion${l10n.vmWorkspaceExecHighRiskHint(analysis.highRiskReason!)}'
        : baseQuestion;
    final allowOnceLabel = l10n.vmWorkspaceExecAllowOnce;
    final allowRememberLabel = canRemember
        ? l10n.vmWorkspaceExecAllowRemember(analysis.signature)
        : null;
    final denyLabel = l10n.vmWorkspaceExecDeny;

    final answer = await presentQuestionsToUser([
      AgentQuestion(
        header: l10n.vmWorkspaceExecTitle,
        question: question,
        allowCustomInput: false,
        options: [
          AgentQuestionOption(label: allowOnceLabel),
          if (allowRememberLabel != null)
            AgentQuestionOption(label: allowRememberLabel),
          AgentQuestionOption(label: denyLabel),
        ],
      ),
    ], isPayment: true);

    if (answer == null || answer.isEmpty) {
      return WorkspaceApprovalDecision.deny;
    }
    final selected = answer.first;
    if (allowRememberLabel != null && selected.contains(allowRememberLabel)) {
      return WorkspaceApprovalDecision.allowAndRemember;
    }
    if (selected.contains(allowOnceLabel)) {
      return WorkspaceApprovalDecision.allowOnce;
    }
    return WorkspaceApprovalDecision.deny;
  }
}

part of 'agent_harness.dart';

/// 单飞后台压缩：快照计算，版本校验后原子提交。
extension AgentCompaction on AgentHarness {
  Future<CompactionEvent?> compactContext({bool force = false}) {
    final pending = _pendingCompaction;
    if (pending != null) {
      if (!force || _pendingCompactionForced) return pending;
      final revision = _contextRevision;
      return pending.then((softEvent) {
        if (revision != _contextRevision) return softEvent;
        if (softEvent == null || _estimateContextTokens() > _hardContextLimit) {
          return compactContext(force: true);
        }
        return softEvent;
      });
    }
    final run = _HarnessRun();
    _compactionRun = run;
    final revision = _contextRevision;
    _pendingCompactionForced = force;
    late final Future<CompactionEvent?> tracked;
    tracked = _compactSnapshot(force: force, run: run).whenComplete(() {
      if (revision == _contextRevision &&
          identical(_pendingCompaction, tracked)) {
        _pendingCompaction = null;
        _pendingCompactionForced = false;
        _compactionRun = null;
        onContextChanged?.call();
      }
    });
    _pendingCompaction = tracked;
    onContextChanged?.call();
    return tracked;
  }

  Future<CompactionEvent?> _compactSnapshot({
    required bool force,
    required _HarnessRun run,
  }) async {
    if ((!force && !compactionEnabled) || provider == null) return null;
    final cut = _findCutIndex(force: force);
    if (cut <= _contextStartIndex) return null;
    final revision = _contextRevision;
    final tokensBefore = _estimateContextTokens();
    // 使用请求替身，避免已释放回复在摘要中复活。
    final ids = _messages
        .sublist(_contextStartIndex, cut)
        .map((m) => m.id)
        .toSet();
    final snapshot = _buildRequestMessages('')
        .where((m) => ids.contains(m.id))
        .toList();
    _compactionError = null;
    try {
      // 小窗口压缩模型分批迭代；保守字符预算确保中文也不会超窗。
      final budget = (compactionModelWindowTokens * 0.45).floor() - 2048;
      if (budget < 256) throw StateError('压缩模型上下文窗口过小');
      final batches = <StringBuffer>[];
      var batch = StringBuffer();
      var used = 0;
      for (final m in snapshot) {
        final text = _serializeForSummary([m]);
        final chunkSize = budget.clamp(256, 50000);
        for (var start = 0; start < text.length;) {
          var end = (start + chunkSize).clamp(0, text.length);
          if (end > start && end < text.length) {
            final lastUnit = text.codeUnitAt(end - 1);
            // 避免把 UTF-16 代理对从中间劈开导致孤立代理码元
            if (lastUnit >= 0xD800 && lastUnit <= 0xDBFF) {
              end--;
            }
          }
          final chunkText = text.substring(start, end);
          final cost = AgentHarness._estimateTextTokens(chunkText) + 16;
          if (used + cost > budget && batch.isNotEmpty) {
            batches.add(batch);
            batch = StringBuffer();
            used = 0;
          }
          batch.write(chunkText);
          used += cost;
          start = end;
        }
      }
      if (batch.isNotEmpty) batches.add(batch);
      String? summary = _compactionSummary;
      for (final part in batches) {
        summary = await _generateSummary(
          const [],
          preSerializedConversation: part.toString(),
          previousSummary: summary,
          run: run,
        );
        if (run.isCancelled || revision != _contextRevision) return null;
        if (summary == null) throw StateError('压缩模型未返回摘要');
        if (AgentHarness._estimateTextTokens(summary) >
            compactionModelWindowTokens ~/ 4) {
          throw StateError('压缩摘要过长，已保留原始上下文');
        }
      }
      if (summary == null || run.isCancelled || revision != _contextRevision) {
        return null;
      }
      final originalTokens =
          snapshot.fold<int>(0, (n, m) => n + _estimateMessageTokens(m)) +
          AgentHarness._estimateTextTokens(_compactionSummary ?? '');
      if (AgentHarness._estimateTextTokens(summary) >= originalTokens) {
        throw StateError('摘要未缩短上下文');
      }
      _compactionSummary = summary;
      _compactedMemorySnapshot = memory.prompt;
      _contextStartIndex = cut;
      // 压缩重排了上下文起点，重置前缀缓存锚点，下一轮以最新系统提示词和已挂载工具重新锚定。
      _anchor.reset(clearMountedTools: false);
      // 当前主请求可能仍使用旧快照，连同其下一条响应用量一起失效。
      _usageFloor = _messages.length + (_activeRun != null ? 1 : 0);
      return CompactionEvent(
        summary: summary,
        tokensBefore: tokensBefore,
        tokensAfter: _estimateContextTokens(),
      );
    } catch (error) {
      if (!run.isCancelled && revision == _contextRevision) {
        _compactionError = '压缩失败：$error';
      }
      return null;
    }
  }

  /// 轮次发送前检测上下文窗口：临近硬阈值时同步等待压缩，否则按需触发后台压缩。
  /// 若已取消或压缩后仍超窗，返回 `abort: true`（并按需附带错误事件）。
  Future<({HarnessEvent? event, bool abort})> _prepareTurnCompaction(
    String systemPrompt,
    _HarnessRun run,
  ) async {
    if (!compactionEnabled || contextWindowTokens <= 0) {
      return (event: null, abort: false);
    }
    final used = _estimateContextTokens(systemPrompt);
    if (used > _hardContextLimit) {
      var evt = await run.wait(compactContext());
      if (run.isCancelled) return (event: null, abort: true);
      if (_estimateContextTokens(systemPrompt) > _hardContextLimit) {
        final forcedEvt = await run.wait(compactContext(force: true));
        if (run.isCancelled) return (event: null, abort: true);
        evt = forcedEvt ?? evt;
      }
      if (_estimateContextTokens(systemPrompt) > _hardContextLimit) {
        return (
          event: const ErrorEvent(
            '上下文超过安全窗口，压缩未能释放足够空间。请释放旧回复、手动压缩或切换更大窗口模型。',
            code: HarnessErrorCode.contextWindowInsufficient,
          ),
          abort: true,
        );
      }
      return (event: evt, abort: false);
    }
    if (backgroundCompactionEnabled &&
        used > _hardContextLimit * 0.7 &&
        _lastBackgroundSize != _messages.length) {
      _lastBackgroundSize = _messages.length;
      unawaited(compactContext());
    }
    return (event: null, abort: false);
  }
}

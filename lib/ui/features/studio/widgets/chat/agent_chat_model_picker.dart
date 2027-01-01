part of '../agent_chat_input_bar.dart';

const TextStyle _kThinkingEffortItemMeasureStyle = TextStyle(
  fontSize: 11.5,
  fontWeight: FontWeight.w600,
  height: 1.2,
);

/// 实测思考等级分段条在等宽满铺模式下的最小轨道宽度。
double _measureThinkingBarEqualWidth(
  BuildContext context,
  List<ThinkingEffort> levels, {
  required double itemHorizontalPadding,
}) {
  if (levels.isEmpty) return 0.0;
  final l10n = context.l10n;
  var maxLabelWidth = 0.0;
  for (final effort in levels) {
    final w = measureSingleLinePopoverTextWidth(
      context,
      thinkingEffortLabelOf(l10n, effort),
      _kThinkingEffortItemMeasureStyle,
    );
    if (w > maxLabelWidth) maxLabelWidth = w;
  }
  // 轨道左右 padding(6) + 轨道左右边框(2) + 项间距(3 * (n - 1)) + 每项左右内边距与取整余量(2)
  final spacingTotal = levels.length > 1 ? (levels.length - 1) * 3.0 : 0.0;
  return 8.0 +
      spacingTotal +
      levels.length * (maxLabelWidth + itemHorizontalPadding * 2 + 2.0);
}

/// 根据实际供应商、模型、预设长度测算对话栏模型与思考浮层的贴合宽度。
double _measureChatModelPickerWidth(
  BuildContext context,
  StudioViewModel viewModel, {
  required bool showPresets,
}) {
  final providers = viewModel.config.llmProviders;
  const headerStyle = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600);
  const rowStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  final countStyle = AppTheme.monoStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  // 外层左右 padding(24) + 行内左右 padding(24) + 安全缓冲(8)
  const baseChrome = 56.0;
  var widest = 0.0;
  var anySupportsThinking = false;

  for (final provider in providers) {
    final headerW =
        measureSingleLinePopoverTextWidth(context, provider.name, headerStyle) +
        measureSingleLinePopoverTextWidth(
          context,
          '${provider.models.length}',
          countStyle,
        ) +
        baseChrome +
        AppSpacing.md +
        11.0; // active dot + gap
    if (headerW > widest) widest = headerW;

    for (final model in provider.models) {
      var rowW =
          measureSingleLinePopoverTextWidth(context, model.name, rowStyle) +
          baseChrome +
          26.0; // gap + check
      if (model.isMultimodal) rowW += 21.0;
      if (model.supportsThinking) rowW += 21.0;
      if (rowW > widest) widest = rowW;

      final levels = model.availableThinkingLevels;
      if (model.supportsThinking && levels.isNotEmpty) {
        anySupportsThinking = true;
        final thinkingW =
            _measureThinkingBarEqualWidth(
              context,
              levels,
              itemHorizontalPadding: AppSpacing.xs,
            ) +
            AppSpacing.md * 2;
        if (thinkingW > widest) widest = thinkingW;
      }
    }
  }

  if (showPresets) {
    for (final preset in viewModel.presets) {
      final presetW =
          measureSingleLinePopoverTextWidth(context, preset.name, rowStyle) +
          baseChrome +
          23.0 + // leading icon + gap
          26.0; // trailing check + gap
      if (presetW > widest) widest = presetW;
    }
  }

  final needsWideToolbar = providers.length > 1 || anySupportsThinking;
  final minBound = needsWideToolbar ? 308.0 : 268.0;
  return widest.clamp(minBound, 380.0).toDouble();
}

/// 公开：弹出合并的模型与思考档位选择浮层 (供桌面端底栏与移动端 Stage B 顶栏共用)
Future<void> showChatModelThinkingPicker(
  BuildContext anchorContext,
  StudioViewModel viewModel, {
  bool preferAbove = true,
  bool showPresets = false,
}) {
  final targetWidth = _measureChatModelPickerWidth(
    anchorContext,
    viewModel,
    showPresets: showPresets,
  );
  return showAnchoredPopover<void>(
    context: anchorContext,
    preferAbove: preferAbove,
    minWidth: targetWidth,
    maxWidth: targetWidth,
    maxHeight: showPresets ? 520 : 460,
    builder: (_) => _ModelThinkingPickerSheet(
      viewModel: viewModel,
      showPresets: showPresets,
    ),
  );
}

/// 公开：当前会话用量摘要文案 (供桌面端底栏与移动端顶栏上下文详情共用)
String buildChatSessionUsageTooltip(
  StudioViewModel viewModel,
  AppLocalizations l10n,
) {
  final usage = viewModel.chat.sessionModelUsage;
  if (usage.isEmpty) return l10n.chatSessionUsageEmpty;

  final entries = usage.entries.toList()
    ..sort((a, b) => b.value.total.compareTo(a.value.total));
  final buffer = StringBuffer(l10n.chatSessionUsageTitle);
  for (final entry in entries) {
    final u = entry.value;
    final detail = StringBuffer(
      l10n.chatSessionUsageDetail(
        formatTokenCount(u.totalInput),
        formatTokenCount(u.output),
        formatTokenCount(u.total),
      ),
    );
    if (u.cacheRead > 0 || u.cacheReadReported) {
      final rate = u.cacheHitRate;
      if (rate != null) {
        detail.write(
          l10n.chatSessionUsageCacheReadWithRate(
            formatTokenCount(u.cacheRead),
            (rate * 100).toStringAsFixed(1),
          ),
        );
      } else {
        detail.write(
          l10n.chatSessionUsageCacheRead(formatTokenCount(u.cacheRead)),
        );
      }
    }
    if (!u.cacheReadReported) {
      detail.write(
        ' · ${u.cacheRead > 0 ? l10n.cacheUsagePartial : l10n.cacheUsageUnreported}',
      );
    }
    buffer.write('\n${entry.key}\n${detail.toString()}');
  }

  final health = viewModel.chat.analyzeSessionCacheHealth();
  final activeHitRate = health.activeHitRate;
  if (health.activeTurns > 0 && activeHitRate != null) {
    final diag = StringBuffer(
      l10n.chatSessionCacheActiveHitRate(
        (activeHitRate * 100).toStringAsFixed(1),
      ),
    );
    if (health.midSessionResets > 0) {
      diag.write(
        ' · ${l10n.chatSessionCacheDriftCount(health.midSessionResets)}',
      );
    }
    if (health.missCount > 0 && health.lastMissReason != null) {
      diag.write(
        ' · ${l10n.chatUsageCacheMissedTokens(formatTokenCount(health.missedTokens))} (${health.lastMissReason})',
      );
    }
    buffer.write('\n${diag.toString()}');

    final activeProvider = viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final host = Uri.tryParse(
      activeProvider.baseUrl.trim(),
    )?.host.toLowerCase();
    const officialHosts = {
      'api.openai.com',
      'api.anthropic.com',
      'generativelanguage.googleapis.com',
      'api.deepseek.com',
    };
    if (health.midSessionResets > 0 &&
        activeModel.cacheConfig.affinity == LlmCacheAffinity.off &&
        (host == null || !officialHosts.contains(host))) {
      buffer.write('\n${l10n.chatSessionCacheAffinityHint}');
    }
  }
  return buffer.toString();
}

/// 模型选择器单行标签实测宽度缓存（避免重复 LayoutBuilder 分配 TextPainter）
class _ModelTriggerWidthCache {
  final String presetName;
  final String modelName;
  final String effortLabel;
  final bool showThinking;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final TextStyle effectivePresetStyle;
  final TextStyle effectiveModelStyle;
  final TextStyle effectiveSepStyle;
  final TextStyle effectiveEffortStyle;
  final double presetW;
  final double modelW;
  final double sepW;
  final double effortW;

  const _ModelTriggerWidthCache({
    required this.presetName,
    required this.modelName,
    required this.effortLabel,
    required this.showThinking,
    required this.textDirection,
    required this.textScaler,
    required this.effectivePresetStyle,
    required this.effectiveModelStyle,
    required this.effectiveSepStyle,
    required this.effectiveEffortStyle,
    required this.presetW,
    required this.modelW,
    required this.sepW,
    required this.effortW,
  });

  bool matches({
    required String presetName,
    required String modelName,
    required String effortLabel,
    required bool showThinking,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required TextStyle effectivePresetStyle,
    required TextStyle effectiveModelStyle,
    required TextStyle effectiveSepStyle,
    required TextStyle effectiveEffortStyle,
  }) =>
      this.presetName == presetName &&
      this.modelName == modelName &&
      this.effortLabel == effortLabel &&
      this.showThinking == showThinking &&
      this.textDirection == textDirection &&
      this.textScaler == textScaler &&
      this.effectivePresetStyle == effectivePresetStyle &&
      this.effectiveModelStyle == effectiveModelStyle &&
      this.effectiveSepStyle == effectiveSepStyle &&
      this.effectiveEffortStyle == effectiveEffortStyle;
}

/// 会话用量 Tooltip 轻量缓存：仅当会话、消息边界、累计用量、缓存亲和度或语言变更时重算，
/// 既避免输入栏高频重建重复扫描全量消息列表，又保证首次悬停、触屏长按与无障碍屏幕阅读器立即可见。
class _SessionUsageTooltipCache {
  final String? sessionId;
  final int messageCount;
  final String? lastMessageId;
  final int usageEntryCount;
  final int usageSignature;
  final String providerName;
  final String modelName;
  final String providerBaseUrl;
  final LlmCacheAffinity cacheAffinity;
  final String localeName;
  final String message;

  const _SessionUsageTooltipCache({
    required this.sessionId,
    required this.messageCount,
    required this.lastMessageId,
    required this.usageEntryCount,
    required this.usageSignature,
    required this.providerName,
    required this.modelName,
    required this.providerBaseUrl,
    required this.cacheAffinity,
    required this.localeName,
    required this.message,
  });

  static int computeUsageSignature(Map<String, TokenUsage> usage) {
    if (usage.isEmpty) return 0;
    var hash = usage.length;
    for (final entry in usage.entries) {
      final u = entry.value;
      hash = Object.hash(
        hash,
        entry.key,
        u.input,
        u.output,
        u.cacheRead,
        u.cacheWrite,
        u.cacheReadReported,
      );
    }
    return hash;
  }

  bool matches({
    required String? sessionId,
    required int messageCount,
    required String? lastMessageId,
    required int usageEntryCount,
    required int usageSignature,
    required String providerName,
    required String modelName,
    required String providerBaseUrl,
    required LlmCacheAffinity cacheAffinity,
    required String localeName,
  }) =>
      this.sessionId == sessionId &&
      this.messageCount == messageCount &&
      this.lastMessageId == lastMessageId &&
      this.usageEntryCount == usageEntryCount &&
      this.usageSignature == usageSignature &&
      this.providerName == providerName &&
      this.modelName == modelName &&
      this.providerBaseUrl == providerBaseUrl &&
      this.cacheAffinity == cacheAffinity &&
      this.localeName == localeName;
}

extension _AgentChatModelPickerExt on _AgentChatInputBarState {
  double _measureSingleLineTextWidth(
    String text,
    TextStyle effectiveStyle,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: effectiveStyle),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  _ModelTriggerWidthCache _resolveModelTriggerWidths(
    BuildContext context, {
    required String presetName,
    required String modelName,
    required String effortLabel,
    required bool showThinking,
    required TextStyle presetStyle,
    required TextStyle modelStyle,
    required TextStyle sepStyle,
    required TextStyle effortStyle,
  }) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    final effectivePresetStyle = defaultStyle.merge(presetStyle);
    final effectiveModelStyle = defaultStyle.merge(modelStyle);
    final effectiveSepStyle = defaultStyle.merge(sepStyle);
    final effectiveEffortStyle = defaultStyle.merge(effortStyle);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    final cached = _modelTriggerWidthCache;
    if (cached != null &&
        cached.matches(
          presetName: presetName,
          modelName: modelName,
          effortLabel: effortLabel,
          showThinking: showThinking,
          textDirection: textDirection,
          textScaler: textScaler,
          effectivePresetStyle: effectivePresetStyle,
          effectiveModelStyle: effectiveModelStyle,
          effectiveSepStyle: effectiveSepStyle,
          effectiveEffortStyle: effectiveEffortStyle,
        )) {
      return cached;
    }

    final presetW = _measureSingleLineTextWidth(
      presetName,
      effectivePresetStyle,
      textDirection,
      textScaler,
    );
    final modelW = _measureSingleLineTextWidth(
      modelName,
      effectiveModelStyle,
      textDirection,
      textScaler,
    );
    final sepW = _measureSingleLineTextWidth(
      ' · ',
      effectiveSepStyle,
      textDirection,
      textScaler,
    );
    final effortW = showThinking
        ? _measureSingleLineTextWidth(
            effortLabel,
            effectiveEffortStyle,
            textDirection,
            textScaler,
          )
        : 0.0;

    final next = _ModelTriggerWidthCache(
      presetName: presetName,
      modelName: modelName,
      effortLabel: effortLabel,
      showThinking: showThinking,
      textDirection: textDirection,
      textScaler: textScaler,
      effectivePresetStyle: effectivePresetStyle,
      effectiveModelStyle: effectiveModelStyle,
      effectiveSepStyle: effectiveSepStyle,
      effectiveEffortStyle: effectiveEffortStyle,
      presetW: presetW,
      modelW: modelW,
      sepW: sepW,
      effortW: effortW,
    );
    _modelTriggerWidthCache = next;
    return next;
  }

  /// 桌面端底栏一体化单行触发器：预设 · 模型 · 思考档位，点击一站式切换
  Widget _buildModelThinkingTrigger(
    LlmModelConfig activeModel,
    ThinkingEffort currentEffort,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final currentPreset = widget.viewModel.chat.currentPreset;
    final showThinking =
        activeModel.supportsThinking && currentEffort != ThinkingEffort.none;
    final effortLabel = showThinking
        ? thinkingEffortLabelOf(l10n, currentEffort)
        : '';

    final presetStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: colors.textPrimary,
    );
    final sepStyle = TextStyle(fontSize: 12, color: colors.textMuted);
    final modelStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
    );
    final effortStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: colors.primary,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        double? presetMaxWidth;
        if (constraints.hasBoundedWidth) {
          final widths = _resolveModelTriggerWidths(
            context,
            presetName: currentPreset.name,
            modelName: activeModel.name,
            effortLabel: effortLabel,
            showThinking: showThinking,
            presetStyle: presetStyle,
            modelStyle: modelStyle,
            sepStyle: sepStyle,
            effortStyle: effortStyle,
          );
          final presetW = widths.presetW;
          final modelW = widths.modelW;
          final sepW = widths.sepW;
          final effortW = widths.effortW;
          // 扣除左右内边距(16) + 分隔符 + 思考标签 + 间距(2) + 下拉箭头(15) + 浮点舍入余量(2)
          final fixedW =
              16.0 + sepW + (showThinking ? sepW + effortW : 0.0) + 19.0;
          final available = (constraints.maxWidth - fixedW).clamp(
            0.0,
            constraints.maxWidth,
          );

          // 水填法动态分配宽度：优先让短文本完整展示，把剩余空间全部分给长文本，
          // 避免双 Flexible 按固定 flex 切分导致明明右侧有空余却提前省略。
          if (presetW + modelW <= available) {
            presetMaxWidth = (presetW + 1.0).clamp(0.0, available);
          } else {
            final sharePreset = available * 0.42;
            final shareModel = available - sharePreset;
            if (presetW <= sharePreset) {
              presetMaxWidth = (presetW + 1.0).clamp(0.0, available);
            } else if (modelW <= shareModel) {
              presetMaxWidth = (available - modelW).clamp(0.0, available);
            } else {
              presetMaxWidth = sharePreset;
            }
          }
        }

        final Widget presetWidget = AppTextSwap(
          text: currentPreset.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          enableBlur: false,
          duration: AppMotionDurations.quick,
          style: presetStyle,
        );

        return AppTooltip(
          message: _buildSessionUsageTooltip(context.l10n),
          child: Builder(
            builder: (triggerContext) => AppTactileSurface(
              key: const ValueKey('chat_model_selector'),
              tier: AppTactileTier.button,
              onTap: () => _openModelThinkingPicker(triggerContext),
              borderRadius: BorderRadius.circular(AppRadius.md),
              focusBorderRadius: BorderRadius.circular(AppRadius.md),
              constraints: const BoxConstraints(minHeight: 28),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              semanticButton: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (presetMaxWidth != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: presetMaxWidth),
                      child: presetWidget,
                    )
                  else
                    presetWidget,
                  Text(' · ', style: sepStyle),
                  Flexible(
                    child: AppTextSwap(
                      text: activeModel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      enableBlur: false,
                      duration: AppMotionDurations.quick,
                      style: modelStyle,
                    ),
                  ),
                  if (showThinking) ...[
                    Text(' · ', style: sepStyle),
                    Flexible(
                      flex: 0,
                      child: AppTextSwap(
                        text: effortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        enableBlur: false,
                        duration: AppMotionDurations.quick,
                        style: effortStyle,
                      ),
                    ),
                  ],
                  const SizedBox(width: AppSpacing.xxs),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _pickerOpen ? math.pi : 0.0),
                    duration: AppMotion.resolveDuration(
                      context,
                      AppMotionDurations.dropdownOpen,
                    ),
                    curve: AppMotionCurves.segmentSnap,
                    builder: (context, angle, child) =>
                        Transform.rotate(angle: angle, child: child),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: _pickerOpen ? colors.primary : colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openModelThinkingPicker(BuildContext anchorContext) async {
    if (!mounted) return;
    _mutateState(() => _pickerOpen = true);
    try {
      await showChatModelThinkingPicker(
        anchorContext,
        widget.viewModel,
        preferAbove: true,
        showPresets: true,
      );
    } finally {
      if (mounted) {
        _mutateState(() => _pickerOpen = false);
      }
    }
  }

  /// 悬停模型选择器时展示的当前会话用量摘要（带轻量键缓存）
  String _buildSessionUsageTooltip(AppLocalizations l10n) {
    final chat = widget.viewModel.chat;
    final usage = chat.sessionModelUsage;
    final messages = chat.messages;
    final activeProvider = widget.viewModel.config.activeLlmProvider;
    final sessionId = chat.currentSessionId;
    final messageCount = messages.length;
    final lastMessageId = messages.isEmpty ? null : messages.last.id;
    final usageEntryCount = usage.length;
    final usageSignature = _SessionUsageTooltipCache.computeUsageSignature(
      usage,
    );
    final providerName = activeProvider.name;
    final modelName = activeProvider.activeModel.name;
    final providerBaseUrl = activeProvider.baseUrl;
    final cacheAffinity = activeProvider.activeModel.cacheConfig.affinity;
    final localeName = l10n.localeName;

    final cached = _sessionUsageTooltipCache;
    if (cached != null &&
        cached.matches(
          sessionId: sessionId,
          messageCount: messageCount,
          lastMessageId: lastMessageId,
          usageEntryCount: usageEntryCount,
          usageSignature: usageSignature,
          providerName: providerName,
          modelName: modelName,
          providerBaseUrl: providerBaseUrl,
          cacheAffinity: cacheAffinity,
          localeName: localeName,
        )) {
      return cached.message;
    }

    final header = '$providerName · $modelName';
    final usageSummary = buildChatSessionUsageTooltip(widget.viewModel, l10n);
    final message = '$header\n$usageSummary';
    _sessionUsageTooltipCache = _SessionUsageTooltipCache(
      sessionId: sessionId,
      messageCount: messageCount,
      lastMessageId: lastMessageId,
      usageEntryCount: usageEntryCount,
      usageSignature: usageSignature,
      providerName: providerName,
      modelName: modelName,
      providerBaseUrl: providerBaseUrl,
      cacheAffinity: cacheAffinity,
      localeName: localeName,
      message: message,
    );
    return message;
  }
}

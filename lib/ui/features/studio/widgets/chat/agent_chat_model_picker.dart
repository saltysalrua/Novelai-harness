part of '../agent_chat_input_bar.dart';

/// 公开：弹出合并的模型与思考档位选择浮层 (供桌面端底栏与移动端 Stage B 顶栏共用)
Future<void> showChatModelThinkingPicker(
  BuildContext anchorContext,
  StudioViewModel viewModel, {
  bool preferAbove = true,
  bool showPresets = false,
}) {
  return showAnchoredPopover<void>(
    context: anchorContext,
    preferAbove: preferAbove,
    maxWidth: 340,
    maxHeight: showPresets ? 480 : 420,
    builder: (_) => _ModelThinkingPickerSheet(
      viewModel: viewModel,
      showPresets: showPresets,
    ),
  );
}

/// 公开：思考等级档位本地化展示名
String localizedThinkingEffortLabel(
  AppLocalizations l10n,
  ThinkingEffort effort,
) => _localizedEffortLabel(l10n, effort);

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

  final health = SessionCacheHealth.analyze(viewModel.chat.messages);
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
        ' · 未命中 ${formatTokenCount(health.missedTokens)}（${health.lastMissReason}）',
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
    required String providerBaseUrl,
    required LlmCacheAffinity cacheAffinity,
    required String localeName,
  }) =>
      this.sessionId == sessionId &&
      this.messageCount == messageCount &&
      this.lastMessageId == lastMessageId &&
      this.usageEntryCount == usageEntryCount &&
      this.usageSignature == usageSignature &&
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
        ? _localizedEffortLabel(l10n, currentEffort)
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

        return Tooltip(
          message: _buildSessionUsageTooltip(context.l10n),
          child: Builder(
            builder: (triggerContext) => AppTactileSurface(
              key: const ValueKey('chat_model_selector'),
              tier: AppTactileTier.button,
              onTap: () => _openModelThinkingPicker(triggerContext),
              borderRadius: BorderRadius.circular(AppRadius.md),
              focusBorderRadius: BorderRadius.circular(AppRadius.md),
              constraints: const BoxConstraints(minHeight: 28),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    AppTextSwap(
                      text: effortLabel,
                      maxLines: 1,
                      enableBlur: false,
                      duration: AppMotionDurations.quick,
                      style: effortStyle,
                    ),
                  ],
                  const SizedBox(width: 2),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _pickerOpen ? -1.0 : 1.0),
                    duration: AppMotion.resolveDuration(
                      context,
                      AppMotionDurations.fast,
                    ),
                    curve: AppMotionCurves.smoothOut,
                    builder: (context, scaleY, child) => Transform.scale(
                      scaleX: 1.0,
                      scaleY: scaleY,
                      child: child,
                    ),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: colors.textMuted,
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
          providerBaseUrl: providerBaseUrl,
          cacheAffinity: cacheAffinity,
          localeName: localeName,
        )) {
      return cached.message;
    }

    final message = buildChatSessionUsageTooltip(widget.viewModel, l10n);
    _sessionUsageTooltipCache = _SessionUsageTooltipCache(
      sessionId: sessionId,
      messageCount: messageCount,
      lastMessageId: lastMessageId,
      usageEntryCount: usageEntryCount,
      usageSignature: usageSignature,
      providerBaseUrl: providerBaseUrl,
      cacheAffinity: cacheAffinity,
      localeName: localeName,
      message: message,
    );
    return message;
  }
}

/// 合并的预设、模型与思考档位选择弹窗：含实时搜索框、可选预设条、思考强度分段控制与模型列表
class _ModelThinkingPickerSheet extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool showPresets;

  const _ModelThinkingPickerSheet({
    required this.viewModel,
    this.showPresets = false,
  });

  @override
  State<_ModelThinkingPickerSheet> createState() =>
      _ModelThinkingPickerSheetState();
}

enum _ChatPickerSection { models, presets }

class _ModelThinkingPickerSheetState extends State<_ModelThinkingPickerSheet> {
  String _query = '';
  _ChatPickerSection _section = _ChatPickerSection.models;
  late Listenable _pickerListenable;

  Listenable _buildPickerListenable() =>
      Listenable.merge([widget.viewModel, widget.viewModel.chat]);

  @override
  void initState() {
    super.initState();
    _pickerListenable = _buildPickerListenable();
  }

  @override
  void didUpdateWidget(covariant _ModelThinkingPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _pickerListenable = _buildPickerListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: _pickerListenable,
      builder: (context, _) {
        final activeProvider = widget.viewModel.config.activeLlmProvider;
        final activeModel = activeProvider.activeModel;
        final currentEffort = widget.viewModel.currentThinkingEffort;
        final availableLevels = activeModel.availableThinkingLevels;
        final presets = widget.viewModel.presets;
        final currentPreset = widget.viewModel.chat.currentPreset;
        final showSectionTabs = widget.showPresets && presets.isNotEmpty;
        final isPresetsSection =
            showSectionTabs && _section == _ChatPickerSection.presets;

        final filteredModels = _query.isEmpty
            ? activeProvider.models
            : activeProvider.models
                  .where(
                    (m) =>
                        m.name.toLowerCase().contains(_query) ||
                        m.id.toLowerCase().contains(_query),
                  )
                  .toList();
        final filteredPresets = _query.isEmpty
            ? presets
            : presets
                  .where(
                    (p) =>
                        p.name.toLowerCase().contains(_query) ||
                        p.description.toLowerCase().contains(_query),
                  )
                  .toList();

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showSectionTabs) ...[
                Row(
                  children: [
                    Expanded(
                      child: AppSegmentedCardBar<_ChatPickerSection>(
                        key: const ValueKey('chat_preset_selector'),
                        items: [
                          AppSegmentedItem<_ChatPickerSection>(
                            key: const ValueKey('chat_picker_tab_models'),
                            value: _ChatPickerSection.models,
                            label: l10n.settingsTabModels,
                          ),
                          AppSegmentedItem<_ChatPickerSection>(
                            key: const ValueKey('chat_picker_tab_presets'),
                            value: _ChatPickerSection.presets,
                            label: l10n.settingsTabPresets,
                          ),
                        ],
                        selectedValue: _section,
                        expand: true,
                        radius: AppRadius.pill,
                        itemPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        fontSize: 12.5,
                        onValueChanged: (next) =>
                            setState(() => _section = next),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      size: 32,
                      iconSize: 16,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.ghost,
                      tooltip: l10n.close,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],

              Row(
                children: [
                  Expanded(
                    child: AppSearchField(
                      key: const ValueKey('chat_model_search_field'),
                      hintText: isPresetsSection
                          ? l10n.settingsTabPresets
                          : l10n.settingsSearchModelHint,
                      debounceDuration: const Duration(milliseconds: 150),
                      onChanged: (q) =>
                          setState(() => _query = q.trim().toLowerCase()),
                    ),
                  ),
                  if (!showSectionTabs) ...[
                    const SizedBox(width: 6),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      size: 32,
                      iconSize: 16,
                      variant: AppIconButtonVariant.ghost,
                      tooltip: l10n.close,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),

              if (!isPresetsSection &&
                  activeModel.supportsThinking &&
                  availableLevels.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('chat_thinking_selector'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.psychology_outlined,
                        size: 15,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppSegmentedCardBar<ThinkingEffort>(
                          items: [
                            for (final effort in availableLevels)
                              AppSegmentedItem<ThinkingEffort>(
                                value: effort,
                                label: _localizedEffortLabel(l10n, effort),
                              ),
                          ],
                          selectedValue: currentEffort,
                          expand: true,
                          itemPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          onValueChanged: widget.viewModel.setThinkingEffort,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Flexible(
                child: isPresetsSection
                    ? (filteredPresets.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Icon(
                                  Icons.search_off_rounded,
                                  size: 22,
                                  color: colors.textMuted,
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              itemCount: filteredPresets.length,
                              itemBuilder: (context, index) {
                                final preset = filteredPresets[index];
                                final isSelected =
                                    preset.id == currentPreset.id;
                                final desc = preset.description.trim();
                                return AppTactileSurface(
                                  key: ValueKey(
                                    'chat_preset_option_${preset.id}',
                                  ),
                                  tier: AppTactileTier.row,
                                  onTap: () =>
                                      widget.viewModel.selectPreset(preset),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  focusBorderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  backgroundColor: isSelected
                                      ? colors.primaryTint
                                      : null,
                                  hoverColor: isSelected
                                      ? colors.primaryTint
                                      : colors.mutedBackground.withValues(
                                          alpha: 0.6,
                                        ),
                                  semanticButton: true,
                                  semanticSelected: isSelected,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 15,
                                        color: isSelected
                                            ? colors.primary
                                            : colors.textMuted,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              preset.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: isSelected
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: isSelected
                                                    ? colors.primary
                                                    : colors.textPrimary,
                                              ),
                                            ),
                                            if (desc.isNotEmpty) ...[
                                              const SizedBox(height: 1.5),
                                              Text(
                                                desc,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: colors.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      AppIconSwap(
                                        swapKey: isSelected,
                                        enableBlur: false,
                                        duration: AppMotionDurations.quick,
                                        child: isSelected
                                            ? Icon(
                                                Icons.check_rounded,
                                                key: const ValueKey(true),
                                                size: 16,
                                                color: colors.primary,
                                              )
                                            : const SizedBox(
                                                key: ValueKey(false),
                                                width: 16,
                                                height: 16,
                                              ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ))
                    : (filteredModels.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Icon(
                                  Icons.search_off_rounded,
                                  size: 22,
                                  color: colors.textMuted,
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              itemCount: filteredModels.length,
                              itemBuilder: (context, index) {
                                final model = filteredModels[index];
                                final isSelected = model.id == activeModel.id;
                                return AppTactileSurface(
                                  key: ValueKey(
                                    'chat_model_option_${model.id}',
                                  ),
                                  tier: AppTactileTier.row,
                                  // 选定模型后不立即关闭浮层，便于连续调整思考强度
                                  onTap: () => widget.viewModel
                                      .switchActiveModel(model.id),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  focusBorderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  backgroundColor: isSelected
                                      ? colors.primaryTint
                                      : null,
                                  hoverColor: isSelected
                                      ? colors.primaryTint
                                      : colors.mutedBackground.withValues(
                                          alpha: 0.6,
                                        ),
                                  semanticButton: true,
                                  semanticSelected: isSelected,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          model.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isSelected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: isSelected
                                                ? colors.primary
                                                : colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (model.isMultimodal) ...[
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.visibility_outlined,
                                          size: 13,
                                          color: colors.success,
                                        ),
                                      ],
                                      if (model.supportsThinking) ...[
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.psychology_outlined,
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                      ],
                                      const SizedBox(width: 8),
                                      AppIconSwap(
                                        swapKey: isSelected,
                                        enableBlur: false,
                                        duration: AppMotionDurations.quick,
                                        child: isSelected
                                            ? Icon(
                                                Icons.check_rounded,
                                                key: const ValueKey(true),
                                                size: 16,
                                                color: colors.primary,
                                              )
                                            : const SizedBox(
                                                key: ValueKey(false),
                                                width: 16,
                                                height: 16,
                                              ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            )),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 发送/停止主按钮单实例形变容器：状态切换时触发微缩放弹入，
/// 全程不共存两个按钮 Key，保证测试与辅助功能语义即时一致。
class _ComposerActionMorph extends StatefulWidget {
  final bool isStreaming;
  final Widget child;

  const _ComposerActionMorph({required this.isStreaming, required this.child});

  @override
  State<_ComposerActionMorph> createState() => _ComposerActionMorphState();
}

class _ComposerActionMorphState extends State<_ComposerActionMorph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _scaleCurve;
  late final CurvedAnimation _turnsCurve;
  late final Animation<double> _scale;
  late final Animation<double> _turns;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
      value: 1.0,
    );
    _scaleCurve = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.bounce,
    );
    _turnsCurve = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
    );
    _scale = Tween<double>(begin: 0.78, end: 1.0).animate(_scaleCurve);
    _turns = Tween<double>(begin: -0.05, end: 0.0).animate(_turnsCurve);
  }

  @override
  void didUpdateWidget(_ComposerActionMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isStreaming != widget.isStreaming) {
      if (AppMotion.shouldReduceMotion(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _scaleCurve.dispose();
    _turnsCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.isCompleted) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.rotate(
        angle: _turns.value * 6.283185307179586,
        child: Transform.scale(scale: _scale.value, child: child),
      ),
    );
  }
}

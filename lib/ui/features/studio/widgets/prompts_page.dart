import 'dart:async' show Timer, unawaited;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_token_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/fixed_affixes_panel.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_editor_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_extension_deck.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_panel_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 侧边栏页面二：提示词管理
/// 支持官方双模式：垂直堆叠模式与标签页切换模式，共用同一套编辑卡。
class PromptsPage extends StatefulWidget {
  final StudioViewModel viewModel;

  const PromptsPage({super.key, required this.viewModel});

  @override
  State<PromptsPage> createState() => _PromptsPageState();
}

class _PromptsPageState extends State<PromptsPage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);
  static const int _debounceLengthThreshold = 160;
  static const Duration _tokenDebounceDelay = Duration(milliseconds: 150);

  late final RichPromptTextController _promptController;
  late final RichPromptTextController _negativeController;
  late final RichPromptTextController _prefixController;
  late final RichPromptTextController _suffixController;
  final ValueNotifier<int> _tokenDebounceTick = ValueNotifier<int>(0);
  late Listenable _pageListenable;
  late Listenable _promptTokenListenable;

  bool _isTabbedMode = false;
  int _activeTab = 0; // 0: Prompt, 1: Undesired Content

  // 长提示词连续快速打字时对分词计数做轻量防抖，避免每次按键都在 UI 线程跑全量 BPE/SentencePiece
  Timer? _positiveTokenDebounceTimer;
  Timer? _negativeTokenDebounceTimer;
  PromptTokenUsage? _cachedPositiveUsage;
  PromptTokenUsage? _cachedNegativeUsage;
  Object? _cachedPositiveConfigKey;
  Object? _cachedNegativeConfigKey;
  String? _cachedPositiveTextKey;
  String? _cachedNegativeTextKey;
  DateTime? _lastPositiveCountAt;
  DateTime? _lastNegativeCountAt;

  Listenable _buildPageListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.layout,
    widget.viewModel.workbench.promptTokenCounterReadyRevision,
  ]);

  Listenable _buildPromptTokenListenable() => Listenable.merge([
    widget.viewModel.workbench.promptTextNotifier,
    _tokenDebounceTick,
  ]);

  @override
  void initState() {
    super.initState();
    _pageListenable = _buildPageListenable();
    _promptTokenListenable = _buildPromptTokenListenable();
    widget.viewModel.workbench.promptTextNotifier.addListener(
      _syncPromptTextFromViewModel,
    );
    final params = widget.viewModel.params;
    _isTabbedMode = widget.viewModel.layout.promptTabbedMode;
    _activeTab = widget.viewModel.layout.promptActiveTab;
    _promptController = RichPromptTextController(text: params.prompt);
    _prefixController = RichPromptTextController(
      text: params.prefixPrompt ?? '',
    );
    _suffixController = RichPromptTextController(
      text: params.suffixPrompt ?? '',
    );
    _negativeController = RichPromptTextController(text: params.negativePrompt);
  }

  @override
  void didUpdateWidget(covariant PromptsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.workbench.promptTextNotifier.removeListener(
        _syncPromptTextFromViewModel,
      );
      _pageListenable = _buildPageListenable();
      _promptTokenListenable = _buildPromptTokenListenable();
      widget.viewModel.workbench.promptTextNotifier.addListener(
        _syncPromptTextFromViewModel,
      );
    }
    _syncFromViewModel();
  }

  void _syncPromptTextFromViewModel() {
    final params = widget.viewModel.params;
    if (_promptController.text != params.prompt) {
      _promptController.text = params.prompt;
    }
    if (_negativeController.text != params.negativePrompt) {
      _negativeController.text = params.negativePrompt;
    }
  }

  void _syncFromViewModel() {
    final params = widget.viewModel.params;
    if (_isTabbedMode != widget.viewModel.layout.promptTabbedMode) {
      _isTabbedMode = widget.viewModel.layout.promptTabbedMode;
    }
    if (_activeTab != widget.viewModel.layout.promptActiveTab) {
      _activeTab = widget.viewModel.layout.promptActiveTab;
    }
    if (_promptController.text != params.prompt) {
      _promptController.text = params.prompt;
    }
    if (_prefixController.text != (params.prefixPrompt ?? '')) {
      _prefixController.text = params.prefixPrompt ?? '';
    }
    if (_suffixController.text != (params.suffixPrompt ?? '')) {
      _suffixController.text = params.suffixPrompt ?? '';
    }
    if (_negativeController.text != params.negativePrompt) {
      _negativeController.text = params.negativePrompt;
    }
  }

  @override
  void dispose() {
    widget.viewModel.workbench.promptTextNotifier.removeListener(
      _syncPromptTextFromViewModel,
    );
    _positiveTokenDebounceTimer?.cancel();
    _negativeTokenDebounceTimer?.cancel();
    _tokenDebounceTick.dispose();
    _promptController.dispose();
    _negativeController.dispose();
    _prefixController.dispose();
    _suffixController.dispose();
    super.dispose();
  }

  PromptTokenUsage? _resolvePositiveTokenUsage(NaiGenerationParams params) {
    if (viewModelIsComfyUi) return null;
    final readyRev =
        widget.viewModel.workbench.promptTokenCounterReadyRevision.value;
    final enabledChars = params.enabledCharacterPrompts;
    final configKey = (
      params.model,
      readyRev,
      params.applyFixedPrompts,
      params.qualityToggle,
      params.qualityPreset,
      params.transparentBg,
      enabledChars.length,
    );
    final textKey =
        '${params.prompt}\x00${params.prefixPrompt ?? ''}\x00${params.suffixPrompt ?? ''}\x00'
        '${enabledChars.map((c) => c.prompt).join('\x01')}';

    if (_cachedPositiveUsage != null &&
        _cachedPositiveConfigKey == configKey &&
        _cachedPositiveTextKey == textKey) {
      return _cachedPositiveUsage;
    }

    final now = DateTime.now();
    final shouldDebounce =
        _cachedPositiveUsage != null &&
        _cachedPositiveConfigKey == configKey &&
        textKey.length > _debounceLengthThreshold &&
        _lastPositiveCountAt != null &&
        now.difference(_lastPositiveCountAt!) < _tokenDebounceDelay;

    if (shouldDebounce) {
      _positiveTokenDebounceTimer?.cancel();
      _positiveTokenDebounceTimer = Timer(_tokenDebounceDelay, () {
        if (!mounted) return;
        _lastPositiveCountAt = null;
        _tokenDebounceTick.value++;
      });
      return _cachedPositiveUsage;
    }

    _positiveTokenDebounceTimer?.cancel();
    final usage = widget.viewModel.workbench.countPositivePromptTokens(params);
    _cachedPositiveUsage = usage;
    _cachedPositiveConfigKey = configKey;
    _cachedPositiveTextKey = textKey;
    _lastPositiveCountAt = now;
    return usage;
  }

  PromptTokenUsage? _resolveNegativeTokenUsage(NaiGenerationParams params) {
    if (viewModelIsComfyUi) return null;
    final readyRev =
        widget.viewModel.workbench.promptTokenCounterReadyRevision.value;
    final enabledChars = params.enabledCharacterPrompts;
    final hasNsfw = NovelAiPromptText.containsNsfwTag(params.prompt);
    final configKey = (
      params.model,
      readyRev,
      params.ucPresetKey,
      params.isMediumEffort,
      hasNsfw,
      enabledChars.length,
    );
    final textKey =
        '${params.negativePrompt}\x00'
        '${enabledChars.map((c) => c.negativePrompt).join('\x01')}';

    if (_cachedNegativeUsage != null &&
        _cachedNegativeConfigKey == configKey &&
        _cachedNegativeTextKey == textKey) {
      return _cachedNegativeUsage;
    }

    final now = DateTime.now();
    final shouldDebounce =
        _cachedNegativeUsage != null &&
        _cachedNegativeConfigKey == configKey &&
        textKey.length > _debounceLengthThreshold &&
        _lastNegativeCountAt != null &&
        now.difference(_lastNegativeCountAt!) < _tokenDebounceDelay;

    if (shouldDebounce) {
      _negativeTokenDebounceTimer?.cancel();
      _negativeTokenDebounceTimer = Timer(_tokenDebounceDelay, () {
        if (!mounted) return;
        _lastNegativeCountAt = null;
        _tokenDebounceTick.value++;
      });
      return _cachedNegativeUsage;
    }

    _negativeTokenDebounceTimer?.cancel();
    final usage = widget.viewModel.workbench.countNegativePromptTokens(params);
    _cachedNegativeUsage = usage;
    _cachedNegativeConfigKey = configKey;
    _cachedNegativeTextKey = textKey;
    _lastNegativeCountAt = now;
    return usage;
  }

  void _updatePrompt(String value) {
    widget.viewModel.updateParams(
      widget.viewModel.params.copyWith(prompt: value),
    );
  }

  void _updateNegative(String value) {
    widget.viewModel.updateParams(
      widget.viewModel.params.copyWith(negativePrompt: value),
    );
  }

  // --- 只读灰色标签与工具条组装 (堆叠 / 标签页两种模式共用) ---

  /// 当前是否处于 ComfyUI 模式 (质量词/UC 预设与 Token 上限不生效)
  bool get viewModelIsComfyUi => widget.viewModel.isComfyUiMode;

  List<GrayTag> _promptHeaderTags(NaiGenerationParams params) {
    final hasPrefix =
        params.applyFixedPrompts &&
        (params.prefixPrompt?.trim().isNotEmpty ?? false);
    return [
      if (hasPrefix)
        GrayTag(context.l10n.promptsPrefixBadge, params.prefixPrompt!.trim()),
    ];
  }

  List<GrayTag> _promptFooterTags(NaiGenerationParams params) {
    final hasSuffix =
        params.applyFixedPrompts &&
        (params.suffixPrompt?.trim().isNotEmpty ?? false);
    final qualityTags = viewModelIsComfyUi
        ? ''
        : NovelAiQualityTagsHelper.getQualityTags(
            params.model,
            resolveQualityPreset(params),
          );
    return [
      if (hasSuffix)
        GrayTag(context.l10n.promptsSuffixBadge, params.suffixPrompt!.trim()),
      if (qualityTags.isNotEmpty)
        GrayTag(context.l10n.promptsQualityTags, qualityTags),
      // 透明背景为 NovelAI 专属标签，ComfyUI 模式不拼接也不展示
      if (params.transparentBg && !viewModelIsComfyUi)
        GrayTag(
          context.l10n.promptsTransparentBackground,
          'transparent background',
        ),
    ];
  }

  List<GrayTag> _negativeFooterTags(NaiGenerationParams params) {
    if (viewModelIsComfyUi || params.isMediumEffort) return const [];
    final ucPresetStr = NovelAiUndesiredContentHelper.getUndesiredContent(
      params.model,
      params.ucPresetKey,
    );
    return [
      if (ucPresetStr.isNotEmpty)
        GrayTag(
          '${context.l10n.promptsUcPreset}: ${promptPresetLabel(context, params.ucPresetKey)}',
          ucPresetStr,
        ),
    ];
  }

  Widget? _promptToolbar() =>
      buildPositivePromptToolbar(context, widget.viewModel, _promptController);

  Widget? _negativeToolbar() =>
      buildNegativePromptToolbar(context, widget.viewModel);

  // --- 布局 ---

  @override
  Widget build(BuildContext context) {
    final isVisible = TickerMode.valuesOf(context).enabled;
    return ListenableBuilder(
      // 保活隐藏页暂停订阅；切回提示词页时自动读取最新参数。
      listenable: isVisible ? _pageListenable : _emptyListenable,
      builder: (context, _) {
        final l10n = context.l10n;
        final viewModel = widget.viewModel;
        _syncFromViewModel();

        // 仅当提示词页实际可见且处于 NovelAI 模式时，按需懒加载当前模型分词器
        if (isVisible && !viewModelIsComfyUi) {
          final model = viewModel.params.model;
          if (!viewModel.workbench.isPromptTokenCounterReady(model)) {
            unawaited(viewModel.workbench.precachePromptTokenizers(model));
          }
        }

        // 同步设置项：标签分类着色开关 (设置弹窗保存后 viewModel 通知重建)
        final showCategoryColors = viewModel.config.showTagCategoryColors;
        for (final c in [
          _promptController,
          _negativeController,
          _prefixController,
          _suffixController,
        ]) {
          c.setHighlightOptions(categoryColors: showCategoryColors);
        }

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PageHeader(title: l10n.promptsPageTitle),
            const SizedBox(height: 16),
            if (_isTabbedMode)
              _buildTabbedSection(l10n, isVisible: isVisible)
            else
              _buildStackedSection(l10n, isVisible: isVisible),

            // 提示词扩展甲板：多角色提示词 ↔ 固定词缀左右滑动切换
            const SizedBox(height: 18),
            PromptExtensionDeck(
              viewModel: viewModel,
              prefixController: _prefixController,
              suffixController: _suffixController,
            ),

            // 排除违禁词：作用于全部提示词的助手读取脱敏，独立置于页尾
            const SizedBox(height: 14),
            BannedWordsCard(viewModel: viewModel),
          ],
        );
      },
    );
  }

  /// 垂直堆叠模式：Prompt 卡与 Undesired Content 卡上下排列
  Widget _buildStackedSection(
    AppLocalizations l10n, {
    required bool isVisible,
  }) {
    final viewModel = widget.viewModel;
    final params = viewModel.params;
    final promptTextListenable = isVisible
        ? viewModel.workbench.promptTextNotifier
        : _emptyListenable;
    final tokenListenable = isVisible
        ? _promptTokenListenable
        : _emptyListenable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: SectionHeader(l10n.promptsPositiveTitle)),
            ListenableBuilder(
              listenable: promptTextListenable,
              builder: (context, _) {
                if (viewModel.params.prompt.trim().isEmpty) {
                  return const SizedBox.shrink();
                }
                return ClearTextLink(
                  onTap: () {
                    _promptController.clear();
                    _updatePrompt('');
                  },
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        PromptEditorCard(
          controller: _promptController,
          onChanged: _updatePrompt,
          hintText: l10n.promptsCorePromptHint,
          minLines: 4,
          maxLines: 10,
          initialHeight: viewModel.layout.promptHeightStacked,
          onHeightChanged: viewModel.layout.updatePromptHeightStacked,
          headerTags: _promptHeaderTags(params),
          footerTags: _promptFooterTags(params),
          toolbar: _promptToolbar(),
          enableAutocomplete: viewModel.config.enableTagAutocomplete,
          showTranslation: viewModel.config.showTagTranslations,
          tokenUsageListenable: tokenListenable,
          tokenUsageBuilder: () => _resolvePositiveTokenUsage(viewModel.params),
        ),

        const SizedBox(height: 16),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: SectionHeader(l10n.promptsNegativeTitle)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListenableBuilder(
                  listenable: promptTextListenable,
                  builder: (context, _) {
                    final current = viewModel.params;
                    if (current.isMediumEffort ||
                        current.negativePrompt.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return ClearTextLink(
                      onTap: () {
                        _negativeController.clear();
                        _updateNegative('');
                      },
                    );
                  },
                ),
                const SizedBox(width: 6),
                AppIconButton(
                  icon: Icons.splitscreen_rounded,
                  tooltip: l10n.promptsSwitchToTabbedMode,
                  size: 26,
                  iconSize: 15,
                  radius: 6,
                  onPressed: () {
                    setState(() {
                      _isTabbedMode = true;
                      _activeTab = 1;
                    });
                    viewModel.layout.setPromptTabState(
                      isTabbed: true,
                      activeTab: 1,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        PromptEditorCard(
          controller: _negativeController,
          onChanged: _updateNegative,
          readOnly: params.isMediumEffort,
          hintText: params.isMediumEffort
              ? l10n.promptsMediumUcLocked
              : l10n.promptsCustomUndesiredHint,
          minLines: 3,
          maxLines: 8,
          initialHeight: viewModel.layout.negativePromptHeightStacked,
          onHeightChanged: viewModel.layout.updateNegativePromptHeightStacked,
          footerTags: _negativeFooterTags(params),
          toolbar: _negativeToolbar(),
          enableAutocomplete: viewModel.config.enableTagAutocomplete,
          showTranslation: viewModel.config.showTagTranslations,
          tokenUsageListenable: tokenListenable,
          tokenUsageBuilder: () => _resolveNegativeTokenUsage(viewModel.params),
        ),
      ],
    );
  }

  /// 标签页模式：Prompt 与 Undesired Content 胶囊切换，单卡高空间输入
  Widget _buildTabbedSection(AppLocalizations l10n, {required bool isVisible}) {
    final viewModel = widget.viewModel;
    final params = viewModel.params;
    final activeTab = _activeTab == 1 ? 1 : 0;
    final isPromptTab = activeTab == 0;
    final promptTextListenable = isVisible
        ? viewModel.workbench.promptTextNotifier
        : _emptyListenable;
    final tokenListenable = isVisible
        ? _promptTokenListenable
        : _emptyListenable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: AppSegmentedCardBar<String>(
                scrollable: true,
                items: [
                  AppSegmentedItem(
                    value: 'prompt',
                    label: l10n.promptsPositiveTitle,
                  ),
                  AppSegmentedItem(
                    value: 'undesired',
                    label: l10n.promptsNegativeTitle,
                  ),
                ],
                selectedValue: isPromptTab ? 'prompt' : 'undesired',
                onValueChanged: (v) {
                  final tab = v == 'prompt' ? 0 : 1;
                  setState(() => _activeTab = tab);
                  viewModel.layout.setPromptActiveTab(tab);
                },
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListenableBuilder(
                  listenable: promptTextListenable,
                  builder: (context, _) {
                    final current = viewModel.params;
                    final showClear =
                        (isPromptTab && current.prompt.trim().isNotEmpty) ||
                        (!isPromptTab &&
                            !current.isMediumEffort &&
                            current.negativePrompt.trim().isNotEmpty);
                    if (!showClear) return const SizedBox.shrink();
                    return ClearTextLink(
                      onTap: () {
                        if (isPromptTab) {
                          _promptController.clear();
                          _updatePrompt('');
                        } else {
                          _negativeController.clear();
                          _updateNegative('');
                        }
                      },
                    );
                  },
                ),
                const SizedBox(width: 4),
                AppIconButton(
                  icon: Icons.view_agenda_outlined,
                  tooltip: l10n.promptsSwitchToStackedMode,
                  size: 26,
                  iconSize: 15,
                  radius: 6,
                  onPressed: () {
                    setState(() => _isTabbedMode = false);
                    viewModel.layout.setPromptTabbedMode(false);
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),

        AppPageSideBySide(
          index: activeTab,
          enableBlur: false,
          child: isPromptTab
              ? PromptEditorCard(
                  controller: _promptController,
                  onChanged: _updatePrompt,
                  hintText: l10n.promptsTabbedPromptHint,
                  minLines: 8,
                  maxLines: 16,
                  initialHeight: viewModel.layout.promptHeightTabbed,
                  onHeightChanged: viewModel.layout.updatePromptHeightTabbed,
                  headerTags: _promptHeaderTags(params),
                  footerTags: _promptFooterTags(params),
                  toolbar: _promptToolbar(),
                  enableAutocomplete: viewModel.config.enableTagAutocomplete,
                  showTranslation: viewModel.config.showTagTranslations,
                  tokenUsageListenable: tokenListenable,
                  tokenUsageBuilder: () =>
                      _resolvePositiveTokenUsage(viewModel.params),
                )
              : PromptEditorCard(
                  controller: _negativeController,
                  onChanged: _updateNegative,
                  readOnly: params.isMediumEffort,
                  hintText: params.isMediumEffort
                      ? l10n.promptsMediumUcLocked
                      : l10n.promptsTabbedUndesiredHint,
                  minLines: 8,
                  maxLines: 16,
                  initialHeight: viewModel.layout.negativePromptHeightTabbed,
                  onHeightChanged:
                      viewModel.layout.updateNegativePromptHeightTabbed,
                  footerTags: _negativeFooterTags(params),
                  toolbar: _negativeToolbar(),
                  enableAutocomplete: viewModel.config.enableTagAutocomplete,
                  showTranslation: viewModel.config.showTagTranslations,
                  tokenUsageListenable: tokenListenable,
                  tokenUsageBuilder: () =>
                      _resolveNegativeTokenUsage(viewModel.params),
                ),
        ),
      ],
    );
  }
}

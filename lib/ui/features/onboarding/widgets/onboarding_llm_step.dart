import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

/// 首次使用流程中的快捷 LLM 供应商模板。
class OnboardingLlmPreset {
  final String id;
  final String displayName;
  final LlmProtocol protocol;
  final String baseUrl;
  final String defaultModelId;
  final String defaultModelName;

  const OnboardingLlmPreset({
    required this.id,
    required this.displayName,
    required this.protocol,
    required this.baseUrl,
    required this.defaultModelId,
    required this.defaultModelName,
  });

  static const List<OnboardingLlmPreset> all = <OnboardingLlmPreset>[
    OnboardingLlmPreset(
      id: 'deepseek',
      displayName: 'DeepSeek',
      protocol: LlmProtocol.openAiChat,
      baseUrl: 'https://api.deepseek.com',
      defaultModelId: 'deepseek-chat',
      defaultModelName: 'DeepSeek Chat',
    ),
    OnboardingLlmPreset(
      id: 'openai',
      displayName: 'OpenAI',
      protocol: LlmProtocol.openAiResponses,
      baseUrl: 'https://api.openai.com/v1',
      defaultModelId: 'gpt-4o',
      defaultModelName: 'GPT-4o',
    ),
    OnboardingLlmPreset(
      id: 'anthropic',
      displayName: 'Anthropic',
      protocol: LlmProtocol.anthropicMessages,
      baseUrl: 'https://api.anthropic.com/v1',
      defaultModelId: 'claude-sonnet-4-20250514',
      defaultModelName: 'Claude Sonnet 4',
    ),
    OnboardingLlmPreset(
      id: 'gemini',
      displayName: 'Gemini',
      protocol: LlmProtocol.googleInteractions,
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      defaultModelId: 'gemini-2.5-pro',
      defaultModelName: 'Gemini 2.5 Pro',
    ),
    OnboardingLlmPreset(
      id: 'openrouter',
      displayName: 'OpenRouter',
      protocol: LlmProtocol.openAiChat,
      baseUrl: 'https://openrouter.ai/api/v1',
      defaultModelId: 'anthropic/claude-sonnet-4',
      defaultModelName: 'Claude Sonnet 4',
    ),
  ];
}

/// 第 4 步：AI 助手模型配置（支持常用预设 / 新增自定义供应商、在线拉取模型与手动新增模型）。
class OnboardingLlmStep extends StatefulWidget {
  final bool hasExistingConfig;
  final bool isCustomProvider;
  final String? selectedPresetId;
  final TextEditingController nameController;
  final LlmProtocol protocol;
  final TextEditingController baseUrlController;
  final TextEditingController apiKeyController;
  final List<LlmModelConfig> availableModels;
  final TextEditingController modelIdController;
  final bool isFetchingModels;
  final String? statusMessage;
  final OnboardingNoticeTone statusTone;
  final ValueChanged<OnboardingLlmPreset> onPresetSelected;
  final VoidCallback onAddCustomProvider;
  final ValueChanged<LlmProtocol> onProtocolChanged;
  final ValueChanged<String> onModelSelected;
  final ValueChanged<LlmModelConfig> onAddCustomModel;
  final VoidCallback onFetchModels;

  const OnboardingLlmStep({
    super.key,
    required this.hasExistingConfig,
    required this.isCustomProvider,
    required this.selectedPresetId,
    required this.nameController,
    required this.protocol,
    required this.baseUrlController,
    required this.apiKeyController,
    required this.availableModels,
    required this.modelIdController,
    required this.isFetchingModels,
    required this.statusMessage,
    required this.statusTone,
    required this.onPresetSelected,
    required this.onAddCustomProvider,
    required this.onProtocolChanged,
    required this.onModelSelected,
    required this.onAddCustomModel,
    required this.onFetchModels,
  });

  @override
  State<OnboardingLlmStep> createState() => _OnboardingLlmStepState();
}

class _OnboardingLlmStepState extends State<OnboardingLlmStep> {
  static const List<LlmProtocol> _chatProtocols = <LlmProtocol>[
    LlmProtocol.openAiChat,
    LlmProtocol.openAiResponses,
    LlmProtocol.anthropicMessages,
    LlmProtocol.googleInteractions,
  ];

  final TextEditingController _newModelIdController = TextEditingController();
  bool _showAddModelComposer = false;
  bool _newModelReasoning = false;
  bool _newModelMultimodal = true;

  @override
  void initState() {
    super.initState();
    _newModelIdController.addListener(_onNewModelIdChanged);
  }

  @override
  void didUpdateWidget(covariant OnboardingLlmStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFetchingModels &&
        !widget.isFetchingModels &&
        widget.availableModels.isNotEmpty) {
      _showAddModelComposer = false;
    }
  }

  @override
  void dispose() {
    _newModelIdController.removeListener(_onNewModelIdChanged);
    _newModelIdController.dispose();
    super.dispose();
  }

  void _onNewModelIdChanged() {
    if (mounted) setState(() {});
  }

  LlmModelConfig? _findSelectedModel(String id) {
    for (final m in widget.availableModels) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _submitNewModel() {
    final id = _newModelIdController.text.trim();
    if (id.isEmpty) return;
    widget.onAddCustomModel(
      LlmModelConfig(
        id: id,
        name: id,
        reasoning: _newModelReasoning,
        input: _newModelMultimodal
            ? const <String>['text', 'image']
            : const <String>['text'],
      ),
    );
    _newModelIdController.clear();
    setState(() {
      _showAddModelComposer = false;
      _newModelReasoning = false;
      _newModelMultimodal = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final currentModelId = widget.modelIdController.text.trim();
    final hasModels = widget.availableModels.isNotEmpty;
    final selectedModel = _findSelectedModel(currentModelId);
    final dropdownValue = selectedModel != null
        ? selectedModel.id
        : (hasModels ? widget.availableModels.first.id : '');
    final showComposer = _showAddModelComposer || !hasModels;
    final canAddModel =
        !widget.isFetchingModels &&
        _newModelIdController.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OnboardingStepHeader(
          title: l10n.onboardingLlmTitle,
          subtitle: l10n.onboardingLlmSubtitle,
          trailing: widget.hasExistingConfig
              ? AppBadge.pill(
                  label: l10n.onboardingDrawingConfiguredBadge,
                  icon: Icons.check_circle_outline_rounded,
                  variant: AppBadgeVariant.success,
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.lg),

        AppFieldLabel(label: l10n.onboardingLlmQuickPresets),
        const SizedBox(height: AppSpacing.xsSm),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          children: [
            for (final preset in OnboardingLlmPreset.all)
              AppToolChip(
                key: ValueKey('onboarding_llm_preset_${preset.id}'),
                label: preset.displayName,
                isSelected:
                    !widget.isCustomProvider &&
                    widget.selectedPresetId == preset.id,
                variant: AppToolChipVariant.tinted,
                unselectedBackgroundColor: colors.elevatedBackground,
                onTap: widget.isFetchingModels
                    ? null
                    : () => widget.onPresetSelected(preset),
              ),
            AppToolChip(
              key: const ValueKey('onboarding_llm_add_custom_provider'),
              icon: Icons.add_rounded,
              label: l10n.onboardingLlmAddCustomProvider,
              isSelected: widget.isCustomProvider,
              variant: AppToolChipVariant.tinted,
              unselectedBackgroundColor: colors.elevatedBackground,
              onTap: widget.isFetchingModels
                  ? null
                  : widget.onAddCustomProvider,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),

        // 区块 1：供应商连接信息（两栏网格，满宽对齐、零截断）
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.lg),
          elevation: AppSurfaceElevation.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final twoCol = constraints.maxWidth >= 480;
                  final nameField = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppFieldLabel(label: l10n.settingsProviderName),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppTextField(
                        controller: widget.nameController,
                        hintText: l10n.settingsProviderNameHint,
                        enabled: !widget.isFetchingModels,
                        fillColor: colors.cardBackground,
                      ),
                    ],
                  );
                  final protocolField = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppFieldLabel(label: l10n.settingsApiEndpointAndProtocol),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppDropdown<LlmProtocol>(
                        value: _chatProtocols.contains(widget.protocol)
                            ? widget.protocol
                            : LlmProtocol.openAiChat,
                        enabled: !widget.isFetchingModels,
                        variant: AppDropdownVariant.tonal,
                        height: AppFormMetrics.controlHeight,
                        isExpanded: true,
                        items: [
                          for (final p in _chatProtocols)
                            AppDropdownItem(
                              value: p,
                              label: llmProtocolLabelOf(l10n, p),
                            ),
                        ],
                        onChanged: widget.onProtocolChanged,
                      ),
                    ],
                  );
                  if (twoCol) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 4, child: nameField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(flex: 6, child: protocolField),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      nameField,
                      const SizedBox(height: AppSpacing.md),
                      protocolField,
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              AppFieldLabel(label: l10n.onboardingLlmBaseUrlLabel),
              const SizedBox(height: AppSpacing.xsSm),
              AppTextField(
                controller: widget.baseUrlController,
                hintText: l10n.onboardingLlmBaseUrlHint,
                enabled: !widget.isFetchingModels,
                monospace: true,
                fillColor: colors.cardBackground,
              ),
              const SizedBox(height: AppSpacing.md),
              AppFieldLabel(label: l10n.settingsLlmApiKeyTitle),
              const SizedBox(height: AppSpacing.xsSm),
              AppKeyField(
                controller: widget.apiKeyController,
                hintText: l10n.onboardingLlmApiKeyHint,
                enabled: !widget.isFetchingModels,
                width: null,
                fillColor: colors.cardBackground,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // 区块 2：默认对话模型（就地「新增模型」与「拉取模型」）
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.lg),
          elevation: AppSurfaceElevation.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xsSm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.onboardingLlmDefaultModel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Wrap(
                    spacing: AppSpacing.xsSm,
                    runSpacing: AppSpacing.xsSm,
                    children: [
                      if (hasModels)
                        AppActionButton(
                          key: const ValueKey(
                            'onboarding_llm_add_model_toggle',
                          ),
                          label: l10n.onboardingLlmAddModel,
                          icon: _showAddModelComposer
                              ? Icons.close_rounded
                              : Icons.add_rounded,
                          variant: AppActionButtonVariant.outlined,
                          height: AppFormMetrics.toolbarHeight,
                          onPressed: widget.isFetchingModels
                              ? null
                              : () => setState(
                                  () => _showAddModelComposer =
                                      !_showAddModelComposer,
                                ),
                        ),
                      AppActionButton(
                        key: const ValueKey('onboarding_llm_fetch_button'),
                        label: widget.isFetchingModels
                            ? l10n.settingsFetchingModels
                            : l10n.onboardingLlmFetchModels,
                        icon: Icons.cloud_download_outlined,
                        variant: AppActionButtonVariant.tonal,
                        height: AppFormMetrics.toolbarHeight,
                        isLoading: widget.isFetchingModels,
                        stableLabels: [
                          l10n.onboardingLlmFetchModels,
                          l10n.settingsFetchingModels,
                        ],
                        onPressed: widget.isFetchingModels
                            ? null
                            : widget.onFetchModels,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (hasModels) ...[
                AppDropdown<String>(
                  value: dropdownValue,
                  enabled: !widget.isFetchingModels,
                  variant: AppDropdownVariant.standard,
                  height: AppFormMetrics.controlHeight,
                  isExpanded: true,
                  items: [
                    for (final m in widget.availableModels)
                      AppDropdownItem(
                        value: m.id,
                        label: m.name.trim().isNotEmpty ? m.name : m.id,
                      ),
                  ],
                  onChanged: widget.onModelSelected,
                ),
                if (currentModelId.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xsSm),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          currentModelId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.monoStyle(
                            fontSize: 11.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                      if (selectedModel?.reasoning ?? false) ...[
                        const SizedBox(width: AppSpacing.xs),
                        AppBadge(
                          label: l10n.settingsModelBadgeThinking,
                          variant: AppBadgeVariant.primary,
                          animate: false,
                        ),
                      ],
                      if (selectedModel?.isMultimodal ?? false) ...[
                        const SizedBox(width: AppSpacing.xs),
                        AppBadge(
                          label: l10n.settingsModelBadgeMultimodal,
                          variant: AppBadgeVariant.neutral,
                          animate: false,
                        ),
                      ],
                    ],
                  ),
                ],
              ] else ...[
                Text(
                  l10n.onboardingLlmEmptyModelsHint,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: colors.textSecondary,
                  ),
                ),
              ],
              AppPanelReveal(
                visible: showComposer,
                enableBlur: false,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: hasModels ? AppSpacing.md : AppSpacing.smMd,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: colors.borderSubtle, width: 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AppTextField(
                                controller: _newModelIdController,
                                hintText: l10n.onboardingLlmModelIdHint,
                                enabled: !widget.isFetchingModels,
                                monospace: true,
                                onSubmitted: (_) => _submitNewModel(),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            AppActionButton(
                              key: const ValueKey(
                                'onboarding_llm_add_model_confirm',
                              ),
                              label: l10n.onboardingLlmAddModelConfirm,
                              icon: Icons.add_rounded,
                              variant: AppActionButtonVariant.primary,
                              height: AppFormMetrics.controlHeight,
                              onPressed: canAddModel ? _submitNewModel : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xsSm,
                          runSpacing: AppSpacing.xsSm,
                          children: [
                            AppToolChip(
                              label: l10n.settingsModelBadgeThinking,
                              icon: Icons.psychology_outlined,
                              isSelected: _newModelReasoning,
                              variant: AppToolChipVariant.tinted,
                              unselectedBackgroundColor:
                                  colors.elevatedBackground,
                              onTap: () => setState(
                                () => _newModelReasoning = !_newModelReasoning,
                              ),
                            ),
                            AppToolChip(
                              label: l10n.settingsModelBadgeMultimodal,
                              icon: Icons.image_outlined,
                              isSelected: _newModelMultimodal,
                              variant: AppToolChipVariant.tinted,
                              unselectedBackgroundColor:
                                  colors.elevatedBackground,
                              onTap: () => setState(
                                () =>
                                    _newModelMultimodal = !_newModelMultimodal,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.statusMessage != null &&
                  widget.statusMessage!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                OnboardingStatusNotice(
                  message: widget.statusMessage!,
                  tone: widget.statusTone,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_llm_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

@DevStory(
  id: 'shared.onboarding_llm',
  category: DevStoryCategory.shared,
  title: 'Onboarding · LLM Provider Step',
  subtitle: 'onboarding/widgets/onboarding_llm_step.dart',
  icon: Icons.psychology_outlined,
  width: 580,
  estimatedHeight: 680,
  order: 32,
)
Widget buildOnboardingLlmStepStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _OnboardingLlmStepStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _OnboardingLlmStepStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _OnboardingLlmStepStory({required this.triggerAllEpoch});

  @override
  State<_OnboardingLlmStepStory> createState() =>
      _OnboardingLlmStepStoryState();
}

class _OnboardingLlmStepStoryState extends State<_OnboardingLlmStepStory> {
  final TextEditingController _nameController = TextEditingController(
    text: 'DeepSeek',
  );
  final TextEditingController _baseUrlController = TextEditingController(
    text: 'https://api.deepseek.com',
  );
  final TextEditingController _apiKeyController = TextEditingController(
    text: 'sk-demo-preview-key',
  );
  final TextEditingController _modelIdController = TextEditingController(
    text: 'deepseek-chat',
  );

  bool _isCustomProvider = false;
  String? _selectedPresetId = OnboardingLlmPreset.all.first.id;
  LlmProtocol _protocol = LlmProtocol.openAiChat;
  List<LlmModelConfig> _availableModels = <LlmModelConfig>[
    const LlmModelConfig(id: 'deepseek-chat', name: 'DeepSeek Chat'),
    const LlmModelConfig(id: 'deepseek-reasoner', name: 'DeepSeek Reasoner'),
  ];
  String? _statusMessage;
  OnboardingNoticeTone _statusTone = OnboardingNoticeTone.info;

  @override
  void didUpdateWidget(covariant _OnboardingLlmStepStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      const presets = OnboardingLlmPreset.all;
      final currentIndex = presets.indexWhere((p) => p.id == _selectedPresetId);
      final nextPreset = presets[(currentIndex + 1) % presets.length];
      _applyPreset(nextPreset);
    }
  }

  void _applyPreset(OnboardingLlmPreset preset) {
    setState(() {
      _isCustomProvider = false;
      _selectedPresetId = preset.id;
      _nameController.text = preset.displayName;
      _protocol = preset.protocol;
      _baseUrlController.text = preset.baseUrl;
      _modelIdController.text = preset.defaultModelId;
      _availableModels = <LlmModelConfig>[
        LlmModelConfig(
          id: preset.defaultModelId,
          name: preset.defaultModelName,
        ),
      ];
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelIdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingLlmStep(
      hasExistingConfig: true,
      isCustomProvider: _isCustomProvider,
      selectedPresetId: _selectedPresetId,
      nameController: _nameController,
      protocol: _protocol,
      baseUrlController: _baseUrlController,
      apiKeyController: _apiKeyController,
      availableModels: _availableModels,
      modelIdController: _modelIdController,
      isFetchingModels: false,
      statusMessage: _statusMessage,
      statusTone: _statusTone,
      onPresetSelected: _applyPreset,
      onAddCustomProvider: () => setState(() {
        _isCustomProvider = true;
        _selectedPresetId = null;
        _nameController.text = 'Custom Gateway';
      }),
      onProtocolChanged: (value) => setState(() => _protocol = value),
      onModelSelected: (modelId) => setState(() {
        _modelIdController.text = modelId;
      }),
      onAddCustomModel: (model) => setState(() {
        _availableModels = <LlmModelConfig>[..._availableModels, model];
        _modelIdController.text = model.id;
      }),
      onFetchModels: () => setState(() {
        _statusTone = OnboardingNoticeTone.success;
        _statusMessage = 'Fetched ${_availableModels.length} models (demo)';
      }),
    );
  }
}

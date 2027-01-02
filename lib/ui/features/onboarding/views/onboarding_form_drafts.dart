part of 'onboarding_view.dart';

/// Groups all onboarding step text controllers and their dirty-listener
/// lifecycle so [_OnboardingViewState] stays focused on step orchestration.
final class _OnboardingFormDrafts {
  final TextEditingController syncEndpoint = TextEditingController();
  final TextEditingController syncToken = TextEditingController();
  final TextEditingController syncNamespace = TextEditingController();
  final TextEditingController syncE2eePassphrase = TextEditingController();

  final TextEditingController novelAiKey = TextEditingController();
  final TextEditingController comfyUiBaseUrl = TextEditingController();

  final TextEditingController llmName = TextEditingController();
  final TextEditingController llmBaseUrl = TextEditingController();
  final TextEditingController llmApiKey = TextEditingController();
  final TextEditingController llmModelId = TextEditingController();

  VoidCallback? _onDrawingChanged;
  VoidCallback? _onLlmChanged;

  void attachListeners({
    required VoidCallback onDrawingChanged,
    required VoidCallback onLlmChanged,
  }) {
    _detachListeners();
    _onDrawingChanged = onDrawingChanged;
    _onLlmChanged = onLlmChanged;
    novelAiKey.addListener(onDrawingChanged);
    comfyUiBaseUrl.addListener(onDrawingChanged);
    llmName.addListener(onLlmChanged);
    llmBaseUrl.addListener(onLlmChanged);
    llmApiKey.addListener(onLlmChanged);
    llmModelId.addListener(onLlmChanged);
  }

  void hydrateFromConfig(AppConfig cfg, LlmProviderConfig activeProvider) {
    syncEndpoint.text = cfg.promptSyncEndpoint;
    syncToken.text = cfg.promptSyncToken;
    syncNamespace.text = cfg.promptSyncNamespace.trim().isEmpty
        ? 'default'
        : cfg.promptSyncNamespace;
    syncE2eePassphrase.text = cfg.cloudSyncE2eePassphrase;

    novelAiKey.text = cfg.novelAiKey;
    comfyUiBaseUrl.text = cfg.comfyUiBaseUrl;

    llmName.text = activeProvider.name;
    llmBaseUrl.text = activeProvider.baseUrl;
    llmApiKey.text = activeProvider.apiKey;
    llmModelId.text = activeProvider.activeModelId.isNotEmpty
        ? activeProvider.activeModelId
        : (activeProvider.models.isNotEmpty
              ? activeProvider.models.first.id
              : '');
  }

  void clearLlmDraft() {
    llmName.text = '';
    llmBaseUrl.text = '';
    llmApiKey.text = '';
    llmModelId.text = '';
  }

  void applyLlmPreset(
    OnboardingLlmPreset preset, {
    LlmProviderConfig? existing,
  }) {
    if (existing != null) {
      llmName.text = existing.name;
      llmBaseUrl.text = existing.baseUrl;
      llmApiKey.text = existing.apiKey;
      llmModelId.text = existing.activeModelId.isNotEmpty
          ? existing.activeModelId
          : preset.defaultModelId;
      return;
    }
    llmName.text = preset.displayName;
    llmBaseUrl.text = preset.baseUrl;
    llmApiKey.text = '';
    llmModelId.text = preset.defaultModelId;
  }

  void _detachListeners() {
    final drawingListener = _onDrawingChanged;
    if (drawingListener != null) {
      novelAiKey.removeListener(drawingListener);
      comfyUiBaseUrl.removeListener(drawingListener);
      _onDrawingChanged = null;
    }
    final llmListener = _onLlmChanged;
    if (llmListener != null) {
      llmName.removeListener(llmListener);
      llmBaseUrl.removeListener(llmListener);
      llmApiKey.removeListener(llmListener);
      llmModelId.removeListener(llmListener);
      _onLlmChanged = null;
    }
  }

  void dispose() {
    _detachListeners();
    syncEndpoint.dispose();
    syncToken.dispose();
    syncNamespace.dispose();
    syncE2eePassphrase.dispose();
    novelAiKey.dispose();
    comfyUiBaseUrl.dispose();
    llmName.dispose();
    llmBaseUrl.dispose();
    llmApiKey.dispose();
    llmModelId.dispose();
  }
}

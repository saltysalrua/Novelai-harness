import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/onboarding/view_models/onboarding_controller.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_cloud_sync_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_drawing_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_llm_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_welcome_step.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloudflare_worker_manager_dialog.dart';

/// 全屏独立首次使用分步引导页。
///
/// 覆盖四个核心步骤：
/// 1. 欢迎与外观/语言实时预览
/// 2. Cloudflare 云同步一键恢复分流
/// 3. 绘图引擎配置（NovelAI API / ComfyUI Bridge）
/// 4. AI 助手供应商与默认模型配置
///
/// 全程零阻断可跳过，已填写并确认的配置项实时落盘，老用户升级后自动回显既有配置且不覆盖未改动项。
class OnboardingView extends StatefulWidget {
  final AppConfig initialConfig;
  final ValueChanged<AppConfig> onCompleted;
  final Future<void> Function()? onCloseWindow;
  final OnboardingController? controller;

  /// 宽屏整页侧栏与窄屏顶部进度条的切换断点。
  static const double wideLayoutMinWidth = 860;

  /// 右侧整页内容区的舒适表单最大宽度（对齐设置页紧凑表单宽）。
  static const double contentMaxWidth = 720;

  const OnboardingView({
    super.key,
    required this.initialConfig,
    required this.onCompleted,
    this.onCloseWindow,
    this.controller,
  });

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<OnboardingView> {
  late final OnboardingController _controller;
  late final bool _ownsController;
  late final List<SmoothWheelScrollController> _stepScrollControllers;

  OnboardingStep _currentStep = OnboardingStep.welcome;
  final Set<OnboardingStep> _completedSteps = <OnboardingStep>{};
  bool _isFinishing = false;

  // Step 1: 外观与语言
  late AppLocalePreference _localePreference;
  late AppThemeModePreference _themeMode;
  late AppAccentMode _accentMode;
  String? _accentSeedColor;

  // Step 2: 云同步
  OnboardingCloudSyncIntent? _cloudSyncIntent;
  late final TextEditingController _syncEndpointController;
  late final TextEditingController _syncTokenController;
  late final TextEditingController _syncNamespaceController;
  late final TextEditingController _syncE2eePassphraseController;
  late bool _syncSecretsE2ee;
  bool _isTestingCloudSync = false;
  bool _isRestoringCloudSync = false;
  bool _cloudRestoredSuccessfully = false;
  bool _cloudDeployedSuccessfully = false;
  String? _cloudSyncStatusMessage;
  OnboardingNoticeTone _cloudSyncStatusTone = OnboardingNoticeTone.info;

  // Step 3: 绘图引擎
  late bool _comfyUiEnabled;
  late final TextEditingController _novelAiKeyController;
  late bool _opusFreeMode;
  late final TextEditingController _comfyUiBaseUrlController;
  bool _drawingDirty = false;
  bool _isVerifyingDrawing = false;
  String? _drawingStatusMessage;
  OnboardingNoticeTone _drawingStatusTone = OnboardingNoticeTone.info;

  // Step 4: AI 助手模型
  String? _editingLlmProviderId;
  String? _selectedLlmPresetId;
  bool _isCustomLlmProvider = false;
  late final TextEditingController _llmNameController;
  late LlmProtocol _llmProtocol;
  late final TextEditingController _llmBaseUrlController;
  late final TextEditingController _llmApiKeyController;
  late final TextEditingController _llmModelIdController;
  late List<LlmModelConfig> _llmAvailableModels;
  bool _llmDirty = false;
  bool _isFetchingLlmModels = false;
  String? _llmStatusMessage;
  OnboardingNoticeTone _llmStatusTone = OnboardingNoticeTone.info;

  bool get _needsInlineWindowTitleBar =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  bool get _isBusy =>
      _isFinishing ||
      _isTestingCloudSync ||
      _isRestoringCloudSync ||
      _isVerifyingDrawing ||
      _isFetchingLlmModels;

  bool get _hasExistingDrawingConfig =>
      _controller.config.novelAiKey.trim().isNotEmpty ||
      _controller.config.comfyUiEnabled;

  bool get _hasExistingLlmConfig =>
      _controller.config.llmProviders.any((p) => p.apiKey.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ??
        OnboardingController(initialConfig: widget.initialConfig);
    _stepScrollControllers = List<SmoothWheelScrollController>.generate(
      OnboardingStep.values.length,
      (_) => SmoothWheelScrollController(),
    );

    _syncEndpointController = TextEditingController();
    _syncTokenController = TextEditingController();
    _syncNamespaceController = TextEditingController();
    _syncE2eePassphraseController = TextEditingController();
    _novelAiKeyController = TextEditingController();
    _comfyUiBaseUrlController = TextEditingController();
    _llmNameController = TextEditingController();
    _llmBaseUrlController = TextEditingController();
    _llmApiKeyController = TextEditingController();
    _llmModelIdController = TextEditingController();

    _hydrateFormFromConfig(_controller.config);

    _novelAiKeyController.addListener(_markDrawingDirty);
    _comfyUiBaseUrlController.addListener(_markDrawingDirty);
    _llmNameController.addListener(_markLlmDirty);
    _llmBaseUrlController.addListener(_markLlmDirty);
    _llmApiKeyController.addListener(_markLlmDirty);
    _llmModelIdController.addListener(_markLlmDirty);
  }

  void _hydrateFormFromConfig(AppConfig cfg) {
    _localePreference = cfg.localePreference;
    _themeMode = cfg.themeMode;
    _accentMode = cfg.accentMode;
    _accentSeedColor = cfg.accentSeedColor;

    _syncEndpointController.text = cfg.promptSyncEndpoint;
    _syncTokenController.text = cfg.promptSyncToken;
    _syncNamespaceController.text = cfg.promptSyncNamespace.trim().isEmpty
        ? 'default'
        : cfg.promptSyncNamespace;
    _syncSecretsE2ee = cfg.cloudSyncSecretsE2ee;
    _syncE2eePassphraseController.text = cfg.cloudSyncE2eePassphrase;
    if (cfg.promptSyncEndpoint.trim().isNotEmpty ||
        cfg.promptSyncToken.trim().isNotEmpty) {
      _cloudSyncIntent ??= OnboardingCloudSyncIntent.existing;
    }

    _comfyUiEnabled = cfg.comfyUiEnabled;
    _novelAiKeyController.text = cfg.novelAiKey;
    _opusFreeMode = cfg.opusFreeMode;
    _comfyUiBaseUrlController.text = cfg.comfyUiBaseUrl;
    _drawingDirty = false;

    final providers = cfg.llmProviders.isNotEmpty
        ? cfg.llmProviders
        : LlmProviderConfig.defaultProviders;
    final activeProvider = providers.firstWhere(
      (p) => p.id == cfg.activeLlmProviderId,
      orElse: () => providers.first,
    );
    _editingLlmProviderId = activeProvider.id;
    _llmNameController.text = activeProvider.name;
    _llmProtocol = activeProvider.protocol;
    _llmBaseUrlController.text = activeProvider.baseUrl;
    _llmApiKeyController.text = activeProvider.apiKey;
    _llmAvailableModels = List<LlmModelConfig>.of(activeProvider.models);
    _llmModelIdController.text = activeProvider.activeModelId.isNotEmpty
        ? activeProvider.activeModelId
        : (activeProvider.models.isNotEmpty
              ? activeProvider.models.first.id
              : '');
    _selectedLlmPresetId = _matchPresetId(activeProvider);
    _isCustomLlmProvider = _selectedLlmPresetId == null;
    _llmDirty = false;

    if (cfg.novelAiKey.trim().isNotEmpty || cfg.comfyUiEnabled) {
      _completedSteps.add(OnboardingStep.drawing);
    }
    if (providers.any((p) => p.apiKey.trim().isNotEmpty)) {
      _completedSteps.add(OnboardingStep.llm);
    }
  }

  String? _matchPresetId(LlmProviderConfig provider) {
    final normalizedUrl = provider.baseUrl.trim().toLowerCase();
    for (final preset in OnboardingLlmPreset.all) {
      if (provider.id == preset.id ||
          normalizedUrl == preset.baseUrl.toLowerCase()) {
        return preset.id;
      }
    }
    return null;
  }

  void _markDrawingDirty() {
    _drawingDirty = true;
  }

  void _markLlmDirty() {
    _llmDirty = true;
  }

  @override
  void dispose() {
    _novelAiKeyController.removeListener(_markDrawingDirty);
    _comfyUiBaseUrlController.removeListener(_markDrawingDirty);
    _llmNameController.removeListener(_markLlmDirty);
    _llmBaseUrlController.removeListener(_markLlmDirty);
    _llmApiKeyController.removeListener(_markLlmDirty);
    _llmModelIdController.removeListener(_markLlmDirty);

    _syncEndpointController.dispose();
    _syncTokenController.dispose();
    _syncNamespaceController.dispose();
    _syncE2eePassphraseController.dispose();
    _novelAiKeyController.dispose();
    _comfyUiBaseUrlController.dispose();
    _llmNameController.dispose();
    _llmBaseUrlController.dispose();
    _llmApiKeyController.dispose();
    _llmModelIdController.dispose();

    for (final scrollController in _stepScrollControllers) {
      scrollController.dispose();
    }
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Step 1: 外观与语言
  // ---------------------------------------------------------------------------

  Future<void> _updateAppearance({
    AppLocalePreference? localePreference,
    AppThemeModePreference? themeMode,
    AppAccentMode? accentMode,
    String? accentSeedColor,
  }) async {
    setState(() {
      if (localePreference != null) _localePreference = localePreference;
      if (themeMode != null) _themeMode = themeMode;
      if (accentMode != null) _accentMode = accentMode;
      if (accentSeedColor != null) _accentSeedColor = accentSeedColor;
      _completedSteps.add(OnboardingStep.welcome);
    });
    try {
      await _controller.updateAppearance(
        localePreference: localePreference,
        themeMode: themeMode,
        accentMode: accentMode,
        accentSeedColor: accentSeedColor,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'updateAppearance',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Step 2: 云同步测试与一键恢复
  // ---------------------------------------------------------------------------

  Future<void> _handleTestCloudSync() async {
    final l10n = context.l10n;
    final endpoint = _syncEndpointController.text.trim();
    final token = _syncTokenController.text.trim();
    if (endpoint.isEmpty || token.isEmpty) {
      setState(() {
        _cloudSyncStatusTone = OnboardingNoticeTone.error;
        _cloudSyncStatusMessage = l10n.onboardingCloudSyncMissingFields;
      });
      return;
    }

    setState(() {
      _isTestingCloudSync = true;
      _cloudSyncStatusMessage = null;
    });
    try {
      final health = await _controller.testCloudSyncConnection(
        endpoint: endpoint,
        token: token,
        namespace: _syncNamespaceController.text,
        secretsE2ee: _syncSecretsE2ee,
        e2eePassphrase: _syncE2eePassphraseController.text,
      );
      if (!mounted) return;
      setState(() {
        _cloudSyncStatusTone = OnboardingNoticeTone.success;
        _cloudSyncStatusMessage = l10n.onboardingCloudSyncConnected(
          health.protocolVersion,
          health.activeEntries,
        );
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'testCloudSync',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _cloudSyncStatusTone = OnboardingNoticeTone.error;
        _cloudSyncStatusMessage = DiagnosticLogger.sanitizeError(error);
      });
    } finally {
      if (mounted) {
        setState(() => _isTestingCloudSync = false);
      }
    }
  }

  Future<void> _handleRestoreFromCloud() async {
    final l10n = context.l10n;
    final endpoint = _syncEndpointController.text.trim();
    final token = _syncTokenController.text.trim();
    if (endpoint.isEmpty || token.isEmpty) {
      setState(() {
        _cloudSyncStatusTone = OnboardingNoticeTone.error;
        _cloudSyncStatusMessage = l10n.onboardingCloudSyncMissingFields;
      });
      return;
    }

    setState(() {
      _isRestoringCloudSync = true;
      _cloudRestoredSuccessfully = false;
      _cloudSyncStatusTone = OnboardingNoticeTone.info;
      _cloudSyncStatusMessage = l10n.onboardingCloudSyncRestoring;
    });

    try {
      final result = await _controller.restoreFromCloud(
        endpoint: endpoint,
        token: token,
        namespace: _syncNamespaceController.text,
        secretsE2ee: _syncSecretsE2ee,
        e2eePassphrase: _syncE2eePassphraseController.text,
        onStatus: (stage) {
          if (!mounted) return;
          setState(() {
            _cloudSyncStatusTone = OnboardingNoticeTone.info;
            _cloudSyncStatusMessage = stage;
          });
        },
      );
      if (!mounted) return;

      var restoredCount = 0;
      for (final summary in result.scopes.values) {
        restoredCount += summary.pulled;
      }
      if (restoredCount == 0) {
        restoredCount = result.items.length;
      }

      setState(() {
        _hydrateFormFromConfig(_controller.config);
        _cloudRestoredSuccessfully = true;
        _completedSteps.add(OnboardingStep.cloudSync);
        _cloudSyncStatusTone = OnboardingNoticeTone.success;
        _cloudSyncStatusMessage = l10n.onboardingCloudSyncRestored(
          restoredCount,
        );
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'restoreFromCloud',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _cloudSyncStatusTone = OnboardingNoticeTone.error;
        _cloudSyncStatusMessage = DiagnosticLogger.sanitizeError(error);
      });
    } finally {
      if (mounted) {
        setState(() => _isRestoringCloudSync = false);
      }
    }
  }

  Future<void> _handleOpenAutoDeploy() async {
    final l10n = context.l10n;
    final endpoint = _syncEndpointController.text.trim();
    final namespace = _syncNamespaceController.text.trim().isEmpty
        ? 'default'
        : _syncNamespaceController.text.trim();
    final inferredScriptName = _controller.inferWorkerScriptName(endpoint);
    final canCheckRemote =
        endpoint.isNotEmpty && _syncTokenController.text.trim().isNotEmpty;

    await CloudflareWorkerManagerDialog.show(
      context,
      initialVersionCheck: const CloudSyncWorkerVersionCheck(
        status: CloudSyncWorkerVersionStatus.unknown,
        remoteProtocolVersion: 0,
        remoteVersion: '',
        remoteBuildHash: '',
      ),
      initialMode: CloudflareWorkerManagerMode.bootstrap,
      canCheckRemoteVersion: canCheckRemote,
      initialEndpoint: endpoint,
      initialNamespace: namespace,
      inferredScriptName: inferredScriptName,
      onLoadProfile: _controller.loadDeployProfile,
      onSaveProfile: _controller.saveDeployProfile,
      onClearSavedToken: _controller.clearSavedDeployToken,
      onCheckVersion: canCheckRemote
          ? () => _controller.testCloudSyncConnection(
              endpoint: _syncEndpointController.text,
              token: _syncTokenController.text,
              namespace: _syncNamespaceController.text,
              secretsE2ee: _syncSecretsE2ee,
              e2eePassphrase: _syncE2eePassphraseController.text,
            )
          : null,
      onLoadAccounts: _controller.fetchCloudflareAccounts,
      onInspectAccount: _controller.inspectCloudflareAccount,
      onUpgradeWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            onStage,
          }) => _controller.upgradeCloudflareWorker(
            apiToken: apiToken,
            accountId: accountId,
            scriptName: scriptName,
            endpoint: _syncEndpointController.text,
            token: _syncTokenController.text,
            namespace: _syncNamespaceController.text,
            onStage: onStage,
          ),
      onBootstrapWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            required syncToken,
            required databaseName,
            existingDatabaseId,
            registerSubdomain,
            onStage,
          }) => _controller.bootstrapCloudflareWorker(
            apiToken: apiToken,
            accountId: accountId,
            scriptName: scriptName,
            syncToken: syncToken,
            databaseName: databaseName,
            existingDatabaseId: existingDatabaseId,
            registerSubdomain: registerSubdomain,
            namespace: _syncNamespaceController.text,
            onStage: onStage,
          ),
      onGenerateSyncToken: _controller.generateSyncToken,
      onDeploySucceeded: (result) async {
        final deployedEndpoint = result.endpoint?.trim() ?? '';
        final deployedToken = result.syncToken?.trim() ?? '';
        if (deployedEndpoint.isNotEmpty) {
          _syncEndpointController.text = deployedEndpoint;
        }
        if (deployedToken.isNotEmpty) {
          _syncTokenController.text = deployedToken;
        }
        await _controller.saveCloudSyncCredentials(
          endpoint: _syncEndpointController.text,
          token: _syncTokenController.text,
          namespace: _syncNamespaceController.text,
          secretsE2ee: _syncSecretsE2ee,
          e2eePassphrase: _syncE2eePassphraseController.text,
        );
        if (!mounted) return;
        setState(() {
          _cloudDeployedSuccessfully = true;
          _completedSteps.add(OnboardingStep.cloudSync);
          _cloudSyncStatusTone = OnboardingNoticeTone.success;
          _cloudSyncStatusMessage = l10n.onboardingCloudSyncDeployedReady(
            deployedEndpoint.isNotEmpty
                ? deployedEndpoint
                : _syncEndpointController.text.trim(),
          );
        });
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Step 3: 绘图引擎验证与保存
  // ---------------------------------------------------------------------------

  Future<void> _handleVerifyDrawing() async {
    final l10n = context.l10n;
    if (!_comfyUiEnabled) {
      final key = _novelAiKeyController.text.trim();
      if (key.isEmpty) {
        setState(() {
          _drawingStatusTone = OnboardingNoticeTone.error;
          _drawingStatusMessage = l10n.onboardingDrawingKeyEmpty;
        });
        return;
      }
    }

    setState(() {
      _isVerifyingDrawing = true;
      _drawingStatusMessage = null;
    });

    try {
      if (_comfyUiEnabled) {
        final state = await _controller.verifyComfyUiBridge(
          _comfyUiBaseUrlController.text,
        );
        if (!mounted) return;
        await _persistDrawingStep();
        if (!mounted) return;
        setState(() {
          _completedSteps.add(OnboardingStep.drawing);
          _drawingStatusTone = OnboardingNoticeTone.success;
          _drawingStatusMessage = l10n.onboardingDrawingComfyVerified(
            state.promptNodeIds.length,
            state.resolutionNodeIds.length,
            state.paramsNodeIds.length,
          );
        });
      } else {
        final info = await _controller.verifyNovelAiKey(
          _novelAiKeyController.text,
        );
        if (!mounted) return;
        await _persistDrawingStep();
        if (!mounted) return;
        setState(() {
          _completedSteps.add(OnboardingStep.drawing);
          _drawingStatusTone = OnboardingNoticeTone.success;
          _drawingStatusMessage = l10n.onboardingDrawingNaiVerified(
            info.tierName,
            info.totalAnlas,
          );
        });
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'verifyDrawingEngine',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _drawingStatusTone = OnboardingNoticeTone.error;
        _drawingStatusMessage = DiagnosticLogger.sanitizeError(error);
      });
    } finally {
      if (mounted) {
        setState(() => _isVerifyingDrawing = false);
      }
    }
  }

  Future<void> _persistDrawingStep() async {
    if (!_drawingDirty) return;
    try {
      await _controller.saveDrawingConfig(
        comfyUiEnabled: _comfyUiEnabled,
        novelAiKey: _novelAiKeyController.text,
        opusFreeMode: _opusFreeMode,
        comfyUiBaseUrl: _comfyUiBaseUrlController.text,
      );
      _drawingDirty = false;
      if (_novelAiKeyController.text.trim().isNotEmpty || _comfyUiEnabled) {
        _completedSteps.add(OnboardingStep.drawing);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'persistDrawingStep',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Step 4: AI 助手模型预设、新增自定义供应商、拉取与新增模型
  // ---------------------------------------------------------------------------

  void _handleAddCustomLlmProvider() {
    setState(() {
      _editingLlmProviderId = null;
      _selectedLlmPresetId = null;
      _isCustomLlmProvider = true;
      _llmStatusMessage = null;
      _llmNameController.text = '';
      _llmProtocol = LlmProtocol.openAiChat;
      _llmBaseUrlController.text = '';
      _llmApiKeyController.text = '';
      _llmAvailableModels = <LlmModelConfig>[];
      _llmModelIdController.text = '';
      _llmDirty = true;
    });
  }

  void _handleAddCustomLlmModel(LlmModelConfig model) {
    setState(() {
      final existsIdx = _llmAvailableModels.indexWhere((m) => m.id == model.id);
      if (existsIdx >= 0) {
        _llmAvailableModels[existsIdx] = model;
      } else {
        _llmAvailableModels = <LlmModelConfig>[model, ..._llmAvailableModels];
      }
      _llmModelIdController.text = model.id;
      _llmDirty = true;
    });
  }

  void _handleSelectLlmPreset(OnboardingLlmPreset preset) {
    final existing = _controller.config.llmProviders
        .where((p) => p.id == preset.id)
        .firstOrNull;
    setState(() {
      _selectedLlmPresetId = preset.id;
      _isCustomLlmProvider = false;
      _llmStatusMessage = null;
      if (existing != null) {
        _editingLlmProviderId = existing.id;
        _llmNameController.text = existing.name;
        _llmProtocol = existing.protocol;
        _llmBaseUrlController.text = existing.baseUrl;
        _llmApiKeyController.text = existing.apiKey;
        _llmAvailableModels = List<LlmModelConfig>.of(existing.models);
        _llmModelIdController.text = existing.activeModelId.isNotEmpty
            ? existing.activeModelId
            : preset.defaultModelId;
      } else {
        _editingLlmProviderId = preset.id;
        _llmNameController.text = preset.displayName;
        _llmProtocol = preset.protocol;
        _llmBaseUrlController.text = preset.baseUrl;
        _llmApiKeyController.text = '';
        _llmAvailableModels = <LlmModelConfig>[
          LlmModelConfig(
            id: preset.defaultModelId,
            name: preset.defaultModelName,
          ),
        ];
        _llmModelIdController.text = preset.defaultModelId;
      }
      _llmDirty = true;
    });
  }

  Future<void> _handleFetchLlmModels() async {
    final l10n = context.l10n;
    final baseUrl = _llmBaseUrlController.text.trim();
    final apiKey = _llmApiKeyController.text.trim();
    if (baseUrl.isEmpty || apiKey.isEmpty) {
      setState(() {
        _llmStatusTone = OnboardingNoticeTone.error;
        _llmStatusMessage = l10n.onboardingLlmMissingFields;
      });
      return;
    }

    setState(() {
      _isFetchingLlmModels = true;
      _llmStatusMessage = null;
    });

    try {
      final result = await _controller.fetchLlmModels(
        baseUrl: baseUrl,
        protocol: _llmProtocol,
        apiKey: apiKey,
        existingModels: _llmAvailableModels,
      );
      if (!mounted) return;
      final fetched = result.models;
      setState(() {
        _llmAvailableModels = List<LlmModelConfig>.of(fetched);
        final currentId = _llmModelIdController.text.trim();
        if (fetched.isNotEmpty && !fetched.any((m) => m.id == currentId)) {
          _llmModelIdController.text = fetched.first.id;
        }
        _llmDirty = true;
        _completedSteps.add(OnboardingStep.llm);
        _llmStatusTone = OnboardingNoticeTone.success;
        _llmStatusMessage = l10n.onboardingLlmFetchedCount(fetched.length);
      });
      await _persistLlmStep();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'fetchLlmModels',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _llmStatusTone = OnboardingNoticeTone.error;
        _llmStatusMessage = DiagnosticLogger.sanitizeError(error);
      });
    } finally {
      if (mounted) {
        setState(() => _isFetchingLlmModels = false);
      }
    }
  }

  Future<void> _persistLlmStep() async {
    if (!_llmDirty) return;
    final hasInput =
        _llmApiKeyController.text.trim().isNotEmpty ||
        _llmModelIdController.text.trim().isNotEmpty;
    if (!hasInput) return;
    try {
      await _controller.saveLlmConfig(
        editingProviderId: _editingLlmProviderId,
        name: _llmNameController.text,
        protocol: _llmProtocol,
        baseUrl: _llmBaseUrlController.text,
        apiKey: _llmApiKeyController.text,
        models: _llmAvailableModels,
        activeModelId: _llmModelIdController.text,
      );
      _llmDirty = false;
      if (_llmApiKeyController.text.trim().isNotEmpty) {
        _completedSteps.add(OnboardingStep.llm);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'persistLlmStep',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 步骤流转与完成
  // ---------------------------------------------------------------------------

  Future<void> _persistCurrentStepIfNeeded() async {
    switch (_currentStep) {
      case OnboardingStep.welcome:
        _completedSteps.add(OnboardingStep.welcome);
      case OnboardingStep.cloudSync:
        break;
      case OnboardingStep.drawing:
        await _persistDrawingStep();
      case OnboardingStep.llm:
        await _persistLlmStep();
    }
  }

  Future<void> _goToStep(
    OnboardingStep target, {
    bool saveCurrent = true,
  }) async {
    if (_isBusy || target == _currentStep) return;
    if (saveCurrent) {
      await _persistCurrentStepIfNeeded();
    }
    if (!mounted) return;
    setState(() => _currentStep = target);
  }

  Future<void> _handlePrevious() async {
    final prevIdx = _currentStep.index - 1;
    if (prevIdx < 0) return;
    await _goToStep(OnboardingStep.values[prevIdx], saveCurrent: false);
  }

  Future<void> _handleSkipStep() async {
    final nextIdx = _currentStep.index + 1;
    if (nextIdx >= OnboardingStep.values.length) {
      await _finishOnboarding(saveCurrent: false);
      return;
    }
    await _goToStep(OnboardingStep.values[nextIdx], saveCurrent: false);
  }

  Future<void> _handleNextOrFinish() async {
    final nextIdx = _currentStep.index + 1;
    if (nextIdx >= OnboardingStep.values.length) {
      await _finishOnboarding(saveCurrent: true);
      return;
    }
    await _goToStep(OnboardingStep.values[nextIdx], saveCurrent: true);
  }

  Future<void> _finishOnboarding({required bool saveCurrent}) async {
    if (_isBusy) return;
    setState(() => _isFinishing = true);
    try {
      if (saveCurrent) {
        await _persistCurrentStepIfNeeded();
      }
      final finalConfig = await _controller.completeOnboarding();
      if (!mounted) return;
      widget.onCompleted(finalConfig);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingView',
        operation: 'finishOnboarding',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(() => _isFinishing = false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 页面构建
  // ---------------------------------------------------------------------------

  Widget _buildStepContent(
    BuildContext context,
    int index, {
    required bool isNarrow,
  }) {
    final step = OnboardingStep.values[index];
    final body = switch (step) {
      OnboardingStep.welcome => OnboardingWelcomeStep(
        localePreference: _localePreference,
        themeMode: _themeMode,
        accentMode: _accentMode,
        accentSeedColor: _accentSeedColor,
        onLocaleChanged: (v) =>
            unawaited(_updateAppearance(localePreference: v)),
        onThemeModeChanged: (v) => unawaited(_updateAppearance(themeMode: v)),
        onAccentModeChanged: (v) => unawaited(_updateAppearance(accentMode: v)),
        onAccentSeedColorChanged: (hex) =>
            unawaited(_updateAppearance(accentSeedColor: hex)),
      ),
      OnboardingStep.cloudSync => OnboardingCloudSyncStep(
        intent: _cloudSyncIntent,
        endpointController: _syncEndpointController,
        tokenController: _syncTokenController,
        namespaceController: _syncNamespaceController,
        e2eePassphraseController: _syncE2eePassphraseController,
        secretsE2ee: _syncSecretsE2ee,
        isTesting: _isTestingCloudSync,
        isRestoring: _isRestoringCloudSync,
        restoredSuccessfully: _cloudRestoredSuccessfully,
        deployedSuccessfully: _cloudDeployedSuccessfully,
        statusMessage: _cloudSyncStatusMessage,
        statusTone: _cloudSyncStatusTone,
        onIntentChanged: (next) => setState(() {
          _cloudSyncIntent = next;
          _cloudSyncStatusMessage = null;
        }),
        onSecretsE2eeChanged: (v) => setState(() => _syncSecretsE2ee = v),
        onTestConnection: () => unawaited(_handleTestCloudSync()),
        onRestoreFromCloud: () => unawaited(_handleRestoreFromCloud()),
        onOpenAutoDeploy: () => unawaited(_handleOpenAutoDeploy()),
        onEnterStudioNow: () =>
            unawaited(_finishOnboarding(saveCurrent: false)),
      ),
      OnboardingStep.drawing => OnboardingDrawingStep(
        comfyUiEnabled: _comfyUiEnabled,
        hasExistingConfig: _hasExistingDrawingConfig,
        novelAiKeyController: _novelAiKeyController,
        opusFreeMode: _opusFreeMode,
        comfyUiBaseUrlController: _comfyUiBaseUrlController,
        isVerifying: _isVerifyingDrawing,
        statusMessage: _drawingStatusMessage,
        statusTone: _drawingStatusTone,
        onEngineChanged: (comfy) => setState(() {
          _comfyUiEnabled = comfy;
          _drawingDirty = true;
          _drawingStatusMessage = null;
        }),
        onOpusFreeModeChanged: (val) => setState(() {
          _opusFreeMode = val;
          _drawingDirty = true;
        }),
        onVerify: () => unawaited(_handleVerifyDrawing()),
      ),
      OnboardingStep.llm => OnboardingLlmStep(
        hasExistingConfig: _hasExistingLlmConfig,
        isCustomProvider: _isCustomLlmProvider,
        selectedPresetId: _selectedLlmPresetId,
        nameController: _llmNameController,
        protocol: _llmProtocol,
        baseUrlController: _llmBaseUrlController,
        apiKeyController: _llmApiKeyController,
        availableModels: _llmAvailableModels,
        modelIdController: _llmModelIdController,
        isFetchingModels: _isFetchingLlmModels,
        statusMessage: _llmStatusMessage,
        statusTone: _llmStatusTone,
        onPresetSelected: _handleSelectLlmPreset,
        onAddCustomProvider: _handleAddCustomLlmProvider,
        onProtocolChanged: (p) => setState(() {
          _llmProtocol = p;
          _llmDirty = true;
        }),
        onModelSelected: (id) => setState(() {
          _llmModelIdController.text = id;
          _llmDirty = true;
        }),
        onAddCustomModel: _handleAddCustomLlmModel,
        onFetchModels: () => unawaited(_handleFetchLlmModels()),
      ),
    };

    return SingleChildScrollView(
      controller: _stepScrollControllers[index],
      padding: EdgeInsets.symmetric(
        horizontal: isNarrow ? AppSpacing.lg : AppSpacing.xxl,
        vertical: isNarrow ? AppSpacing.lg : AppSpacing.xxl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: OnboardingView.contentMaxWidth,
          ),
          child: body,
        ),
      ),
    );
  }

  Widget _buildFooterBar(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isFirst = _currentStep.index == 0;
    final isLast = _currentStep.index == OnboardingStep.values.length - 1;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isNarrow ? AppSpacing.lg : AppSpacing.xxl,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        border: Border(top: BorderSide(color: colors.borderSubtle, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: OnboardingView.contentMaxWidth,
            ),
            child: Row(
              children: [
                if (!isFirst)
                  AppActionButton(
                    key: const ValueKey('onboarding_back_button'),
                    label: l10n.onboardingBack,
                    icon: Icons.arrow_back_rounded,
                    variant: AppActionButtonVariant.ghost,
                    onPressed: _isBusy
                        ? null
                        : () => unawaited(_handlePrevious()),
                  )
                else
                  const SizedBox.shrink(),
                const Spacer(),
                AppActionButton(
                  key: const ValueKey('onboarding_skip_step_button'),
                  label: l10n.onboardingSkipStep,
                  variant: AppActionButtonVariant.ghost,
                  onPressed: _isBusy
                      ? null
                      : () => unawaited(_handleSkipStep()),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppActionButton(
                  key: const ValueKey('onboarding_primary_button'),
                  label: isLast ? l10n.onboardingFinish : l10n.onboardingNext,
                  icon: isLast
                      ? Icons.check_rounded
                      : Icons.arrow_forward_rounded,
                  variant: AppActionButtonVariant.primary,
                  isLoading: _isFinishing,
                  stableLabels: [l10n.onboardingNext, l10n.onboardingFinish],
                  onPressed: _isBusy
                      ? null
                      : () => unawaited(_handleNextOrFinish()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        children: [
          if (_needsInlineWindowTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow =
                    constraints.maxWidth < OnboardingView.wideLayoutMinWidth;

                final pageStack = AppPageStack(
                  index: _currentStep.index,
                  itemCount: OnboardingStep.values.length,
                  itemBuilder: (ctx, idx) =>
                      _buildStepContent(ctx, idx, isNarrow: isNarrow),
                );

                if (isNarrow) {
                  return SafeArea(
                    top: !_needsInlineWindowTitleBar,
                    bottom: false,
                    child: AppSoftContainer(
                      margin: const EdgeInsets.all(AppSpacing.sm),
                      padding: EdgeInsets.zero,
                      radius: AppRadius.xl,
                      backgroundColor: colors.cardBackground,
                      elevation: AppSurfaceElevation.panel,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OnboardingTopProgressBar(
                            currentStep: _currentStep,
                            completedSteps: _completedSteps,
                            busy: _isBusy,
                            onStepSelected: (step) =>
                                unawaited(_goToStep(step, saveCurrent: true)),
                            onSkipAll: () => unawaited(
                              _finishOnboarding(saveCurrent: false),
                            ),
                          ),
                          Expanded(child: pageStack),
                          _buildFooterBar(context, isNarrow: true),
                        ],
                      ),
                    ),
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OnboardingStepRail(
                      currentStep: _currentStep,
                      completedSteps: _completedSteps,
                      busy: _isBusy,
                      onStepSelected: (step) =>
                          unawaited(_goToStep(step, saveCurrent: true)),
                      onSkipAll: () =>
                          unawaited(_finishOnboarding(saveCurrent: false)),
                    ),
                    Expanded(
                      child: AppSoftContainer(
                        margin: const EdgeInsets.fromLTRB(
                          0,
                          AppSpacing.sm,
                          AppSpacing.sm,
                          AppSpacing.sm,
                        ),
                        padding: EdgeInsets.zero,
                        radius: AppRadius.xl,
                        backgroundColor: colors.cardBackground,
                        elevation: AppSurfaceElevation.panel,
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: pageStack),
                            _buildFooterBar(context, isNarrow: false),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

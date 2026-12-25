import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/llm_model_fetch_result.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/controllers/settings_host.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_cache_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_profile_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

part 'models/models_header_sections.dart';
part 'models/models_settings_draft.dart';
part 'models/models_settings_sections.dart';

/// Models 页：多供应商管理、端点配置与模型卡片网格
class ModelsSettingsTab extends StatefulWidget {
  final SettingsHost viewModel;
  final ModelsSettingsDraft draft;
  final SettingsController? controller;

  const ModelsSettingsTab({
    super.key,
    required this.viewModel,
    required this.draft,
    this.controller,
  });

  @override
  State<ModelsSettingsTab> createState() => _ModelsSettingsTabState();
}

class _ModelsSettingsTabState extends State<ModelsSettingsTab> {
  ModelsSettingsDraft get _draft => widget.draft;
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _scrollController;
  int _fetchErrorShakeTrigger = 0;
  String _cachedFetchStatus = '';
  bool _cachedFetchSuccess = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    _scrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  /// 编辑单个模型档案
  Future<void> _editModel(LlmModelConfig model) async {
    final provider = _draft.currentProvider;
    final result = await ModelProfileDialog.show(
      context,
      model: model,
      canDelete: provider.models.length > 1,
    );
    if (!mounted || result == null) return;

    setState(() {
      if (result.delete) {
        _draft.removeModel(model.id);
      } else {
        _draft.replaceModel(model, result.model!);
      }
    });
  }

  /// 添加新模型
  Future<void> _addModel() async {
    final l10n = context.l10n;
    _draft.syncFromForm(l10n.settingsCustomProviderDefaultName);
    final isImagesProtocol = _draft.protocol == LlmProtocol.openAiImages;
    final result = await ModelProfileDialog.show(
      context,
      model: LlmModelConfig(
        id: '',
        name: '',
        input: isImagesProtocol ? const ['text', 'image'] : const ['text'],
        imageOutput: isImagesProtocol,
        cacheConfig: _draft.defaultCacheConfig,
      ),
      isNew: true,
      canDelete: false,
    );
    if (!mounted || result == null || result.delete || result.model == null) {
      return;
    }

    setState(() => _draft.upsertModel(result.model!));
  }

  /// 删除指定模型 (至少保留一个)
  void _deleteModel(String modelId) {
    setState(() => _draft.removeModel(modelId));
  }

  /// 删除当前供应商前二次确认，防止误触丢失全部模型与密钥
  Future<void> _confirmDeleteProvider() async {
    if (_draft.providers.length <= 1) return;
    final l10n = context.l10n;
    final current = _draft.currentProvider;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.settingsConfirmDeleteProviderTitle,
      message: l10n.settingsConfirmDeleteProviderMessage(current.name),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (confirmed == true && mounted) {
      setState(() => _draft.deleteCurrentProvider());
    }
  }

  /// 在线拉取远程供应商模型列表
  Future<void> _fetchRemoteModelsOnline() async {
    final l10n = context.l10n;
    final baseUrl = _draft.baseUrlController.text.trim();
    final apiKey = _draft.apiKeyController.text.trim();

    if (baseUrl.isEmpty) {
      setState(() {
        _draft.isFetchSuccess = false;
        _draft.fetchStatusMessage = l10n.settingsFetchModelsEnterBaseUrl;
        _cachedFetchSuccess = false;
        _cachedFetchStatus = _draft.fetchStatusMessage!;
        _fetchErrorShakeTrigger++;
      });
      return;
    }

    setState(() {
      _draft.isFetchingModels = true;
      _draft.fetchStatusMessage = null;
    });

    try {
      _draft.syncFromForm(l10n.settingsCustomProviderDefaultName);
      final existingModels = _draft.currentProvider.models;

      final result = await _controller.fetchRemoteModels(
        baseUrl: baseUrl,
        protocol: _draft.protocol,
        apiKey: apiKey,
        existingModels: existingModels,
        defaultCacheConfig: _draft.defaultCacheConfig,
      );

      _draft.applyFetchResult(result);

      // 拉取结果立即写盘持久化，避免忘记点保存导致模型列表丢失
      await widget.viewModel.persistLlmProviders(
        _draft.providers,
        _draft.selectedProviderId,
      );

      if (!mounted) return;
      final statusMsg = result.enrichedCount > 0
          ? l10n.settingsFetchModelsSuccessWithEnriched(
              result.models.length,
              result.enrichedCount,
            )
          : l10n.settingsFetchModelsSuccess(result.models.length);
      setState(() {
        _draft.isFetchingModels = false;
        _draft.isFetchSuccess = true;
        _draft.fetchStatusMessage = statusMsg;
        _cachedFetchSuccess = true;
        _cachedFetchStatus = statusMsg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _draft.isFetchingModels = false;
        _draft.isFetchSuccess = false;
        _draft.fetchStatusMessage = '$e';
        _cachedFetchSuccess = false;
        _cachedFetchStatus = _draft.fetchStatusMessage!;
        _fetchErrorShakeTrigger++;
      });
    }
  }

  /// 头部：供应商快捷切换条 / 统一配置卡片 / 整图编辑 / 模型列表工具栏
  Widget _buildHeaderSections(AppLocalizations l10n) {
    if (_draft.fetchStatusMessage != null) {
      _cachedFetchStatus = _draft.fetchStatusMessage!;
      _cachedFetchSuccess = _draft.isFetchSuccess;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ProviderSelectionSection(
          draft: _draft,
          onAddProvider: () => setState(
            () => _draft.addNewProvider(
              defaultName: l10n.settingsNewProviderDefaultName(
                _draft.providers.length + 1,
              ),
              fallbackName: l10n.settingsCustomProviderDefaultName,
            ),
          ),
          onSwitchProvider: (id) => setState(
            () => _draft.switchProvider(
              id,
              l10n.settingsCustomProviderDefaultName,
            ),
          ),
        ),
        const SizedBox(height: 18),
        _ProviderProfileSection(
          draft: _draft,
          onDeleteProvider: _confirmDeleteProvider,
          onProtocolChanged: (val) => setState(() {
            _draft.protocol = val;
            _draft.notifyChanged();
          }),
          onThinkingFormatChanged: (val) => setState(() {
            _draft.thinkingParamFormat = val;
            _draft.notifyChanged();
          }),
          onStreamingChanged: (value) => setState(() {
            _draft.streaming = value;
            _draft.notifyChanged();
          }),
          onPromptToolUseChanged: (value) => setState(() {
            _draft.promptToolUse = value;
            _draft.notifyChanged();
          }),
          onDefaultCacheChanged: (value) => setState(() {
            _draft.updateDefaultCacheConfig(
              value,
              l10n.settingsCustomProviderDefaultName,
            );
          }),
          onSyncAllCache: () {
            final count = _draft.applyDefaultCacheToAllModels(
              l10n.settingsCustomProviderDefaultName,
            );
            setState(() {});
            if (count > 0) {
              showAppToast(
                context,
                message: l10n.settingsProviderApplyCacheDone(count),
                tone: AppToastTone.success,
              );
            }
          },
        ),
        const SizedBox(height: 18),
        _ModelsListHeaderSection(
          isFetchingModels: _draft.isFetchingModels,
          showStatusBanner:
              _draft.isFetchingModels || _draft.fetchStatusMessage != null,
          cachedFetchSuccess: _cachedFetchSuccess,
          cachedFetchStatus: _cachedFetchStatus,
          fetchErrorShakeTrigger: _fetchErrorShakeTrigger,
          onFetchOnline: _fetchRemoteModelsOnline,
          onAddModel: _addModel,
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) => _buildModelsTab(context);
}

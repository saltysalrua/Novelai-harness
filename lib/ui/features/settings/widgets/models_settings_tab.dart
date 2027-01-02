import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/llm_model_fetch_result.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_copy_feedback_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_cache_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_profile_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/shared/settings_master_rail.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';

part 'models/models_grid_section.dart';
part 'models/models_overview_section.dart';
part 'models/models_role_model_picker.dart';
part 'models/models_settings_draft.dart';
part 'models/models_settings_sections.dart';

/// 模型总览中用于绑定单个业务角色默认模型（如上下文压缩、词库整理）的解耦描述。
class ModelRoleBinding {
  final String Function(AppLocalizations l10n) labelOf;
  final String Function() getProviderId;
  final String Function() getModelId;
  final String Function(AppLocalizations l10n) emptyLabelOf;
  final bool imageModelsOnly;
  final void Function(String providerId, String modelId) onChanged;

  const ModelRoleBinding({
    required this.labelOf,
    required this.getProviderId,
    required this.getModelId,
    required this.emptyLabelOf,
    this.imageModelsOnly = false,
    required this.onChanged,
  });
}

/// Models 页：支持「模型总览（供应商入口 + 默认模型）→ 供应商设置（宽窄双端主从分栏）」两级结构
class ModelsSettingsTab extends StatefulWidget {
  final SettingsStudioHost viewModel;
  final ModelsSettingsDraft draft;
  final SettingsController? controller;

  /// 是否首屏先展示「模型总览」一级页，点击「供应商设置」下钻至供应商配置页。
  final bool showOverviewFirst;

  /// 外部托管「模型总览 / 供应商设置」子页状态；为空时由组件内部自维护。
  final ValueNotifier<bool>? showingProvidersNotifier;

  /// 开启 [showOverviewFirst] 时，是否在供应商设置子页顶部渲染内嵌返回标头。
  /// 当外层设置壳统一接管顶部标题与返回按钮时传入 false，避免出现双返回头。
  final bool showProvidersHeader;

  /// 附加到「默认模型」分组的跨模块模型角色绑定（上下文压缩、词库后台整理等）。
  final List<ModelRoleBinding> extraRoleBindings;

  const ModelsSettingsTab({
    super.key,
    required this.viewModel,
    required this.draft,
    this.controller,
    this.showOverviewFirst = false,
    this.showingProvidersNotifier,
    this.showProvidersHeader = true,
    this.extraRoleBindings = const [],
  });

  @override
  State<ModelsSettingsTab> createState() => _ModelsSettingsTabState();
}

class _ModelsSettingsTabState extends State<ModelsSettingsTab> {
  ModelsSettingsDraft get _draft => widget.draft;
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _scrollController;
  late final SmoothWheelScrollController _overviewScrollController;
  ValueNotifier<bool>? _attachedShowingProvidersNotifier;
  late bool _showingProviders;
  bool _advancedOptionsExpanded = false;
  int _fetchErrorShakeTrigger = 0;
  String _cachedFetchStatus = '';
  bool _cachedFetchSuccess = false;

  void _attachShowingProvidersNotifier() {
    final notifier = widget.showingProvidersNotifier;
    if (identical(_attachedShowingProvidersNotifier, notifier)) return;
    _attachedShowingProvidersNotifier?.removeListener(
      _onExternalShowingProvidersChanged,
    );
    _attachedShowingProvidersNotifier = notifier;
    if (notifier != null) {
      _showingProviders = notifier.value;
      notifier.addListener(_onExternalShowingProvidersChanged);
    }
  }

  void _onExternalShowingProvidersChanged() {
    final notifier = _attachedShowingProvidersNotifier;
    if (!mounted || notifier == null) return;
    if (_showingProviders != notifier.value) {
      setState(() => _showingProviders = notifier.value);
    }
  }

  void _setShowingProviders(bool value) {
    final notifier = _attachedShowingProvidersNotifier;
    if (notifier != null && notifier.value != value) {
      notifier.value = value;
    }
    if (_showingProviders != value) {
      setState(() => _showingProviders = value);
    }
  }

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    _scrollController = SmoothWheelScrollController();
    _overviewScrollController = SmoothWheelScrollController();
    _showingProviders =
        widget.showingProvidersNotifier?.value ?? !widget.showOverviewFirst;
    _attachShowingProvidersNotifier();
  }

  @override
  void didUpdateWidget(covariant ModelsSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showingProvidersNotifier != widget.showingProvidersNotifier) {
      _attachShowingProvidersNotifier();
    }
  }

  @override
  void dispose() {
    _attachedShowingProvidersNotifier?.removeListener(
      _onExternalShowingProvidersChanged,
    );
    _scrollController.dispose();
    _overviewScrollController.dispose();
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
      _draft.notifyChanged();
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

  /// 计算完整接口地址预览
  String _calculateFullEndpoint(
    String baseUrl,
    LlmProtocol protocol,
    String emptyLabel,
  ) {
    var base = baseUrl.trim();
    if (base.isEmpty) return emptyLabel;
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final path = protocol.defaultPath;
    if (base.endsWith(path)) return base;
    return '$base$path';
  }

  /// 拼装「高级选项」收起态单行摘要（如 `自动 · 流式 · 标准缓存`）
  String _buildAdvancedSummary(AppLocalizations l10n) {
    final thinkingLabel = thinkingParamFormatLabelOf(
      l10n,
      _draft.thinkingParamFormat,
    );
    final cacheLabel = switch (_draft.defaultCacheConfig.mode) {
      LlmCacheMode.off => l10n.commonOff,
      _ =>
        _draft.defaultCacheConfig.retention == LlmCacheRetention.long
            ? l10n.settingsCacheTierLong
            : l10n.settingsCacheTierStandard,
    };
    final parts = <String>[
      thinkingLabel,
      if (_draft.streaming) l10n.settingsStreaming,
      if (_draft.promptToolUse) l10n.settingsPromptToolUse,
      cacheLabel,
    ];
    return parts.join(' · ');
  }

  /// 详情区头部：供应商信息与接口（含可折叠同色系高级选项）+ 模型列表工具栏
  Widget _buildHeaderSections(AppLocalizations l10n) {
    final colors = context.colors;
    if (_draft.fetchStatusMessage != null) {
      _cachedFetchStatus = _draft.fetchStatusMessage!;
      _cachedFetchSuccess = _draft.isFetchSuccess;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1A. 基本信息与认证（独立小分组）
        AppSettingGroup(
          title: l10n.settingsSectionProviderBasic,
          trailing: _draft.providers.length > 1
              ? AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  iconSize: 17,
                  size: AppFormMetrics.toolbarHeight,
                  variant: AppIconButtonVariant.ghost,
                  iconColor: colors.error,
                  tooltip: l10n.settingsDeleteCurrentProviderTooltip,
                  onPressed: _confirmDeleteProvider,
                )
              : null,
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final twoCol = constraints.maxWidth >= 500;
                final nameField = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFieldLabel(label: l10n.settingsProviderName),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppTextField(
                      controller: _draft.nameController,
                      hintText: l10n.settingsProviderNameHint,
                      outlined: false,
                      fillColor: colors.cardBackground,
                    ),
                  ],
                );
                final keyField = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFieldLabel(label: l10n.settingsLlmApiKeyTitle),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppKeyField(
                      controller: _draft.apiKeyController,
                      hintText: 'sk-...',
                      width: null,
                      outlined: false,
                      fillColor: colors.cardBackground,
                    ),
                  ],
                );
                if (twoCol) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: nameField),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: keyField),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    nameField,
                    const SizedBox(height: AppSpacing.smMd),
                    keyField,
                  ],
                );
              },
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.lg),

        // 1B. 接口与协议（独立小分组）
        AppSettingGroup(
          title: l10n.settingsSectionProviderEndpoint,
          padding: const EdgeInsets.all(AppSpacing.md),
          spacing: AppSpacing.sm,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final twoCol = constraints.maxWidth >= 500;
                final urlField = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFieldLabel(label: l10n.settingsApiEndpointAndProtocol),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppTextField(
                      controller: _draft.baseUrlController,
                      hintText: 'https://api.deepseek.com/v1',
                      monospace: true,
                      outlined: false,
                      fillColor: colors.cardBackground,
                    ),
                  ],
                );
                final protocolSelect = AppDropdown<LlmProtocol>(
                  value: _draft.protocol,
                  variant: AppDropdownVariant.tonal,
                  height: AppFormMetrics.controlHeight,
                  isExpanded: true,
                  items: LlmProtocol.values
                      .map(
                        (protocol) => AppDropdownItem(
                          value: protocol,
                          label: llmProtocolLabelOf(l10n, protocol),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setState(() {
                    _draft.protocol = val;
                    _draft.notifyChanged();
                  }),
                );
                if (twoCol) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(flex: 6, child: urlField),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(flex: 4, child: protocolSelect),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    urlField,
                    const SizedBox(height: AppSpacing.sm),
                    protocolSelect,
                  ],
                );
              },
            ),
            ListenableBuilder(
              listenable: _draft.baseUrlController,
              builder: (context, _) {
                final hasUrl = _draft.baseUrlController.text.trim().isNotEmpty;
                final fullEndpoint = _calculateFullEndpoint(
                  _draft.baseUrlController.text,
                  _draft.protocol,
                  l10n.settingsEndpointUrlNotConfigured,
                );
                final endpointText = Text(
                  fullEndpoint,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    color: colors.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.xxs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: hasUrl
                            ? AppTooltip(
                                message: fullEndpoint,
                                child: endpointText,
                              )
                            : endpointText,
                      ),
                      if (hasUrl) ...[
                        const SizedBox(width: AppSpacing.sm),
                        _EndpointCopyButton(
                          endpoint: fullEndpoint,
                          tooltip: l10n.copy,
                          copiedToast: l10n.settingsEndpointCopied,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.lg),

        // 1C. 高级选项（独立折叠分组卡，消灭卡套卡三层嵌套）
        AppCollapsibleSection(
          isCard: true,
          outlined: false,
          backgroundColor: colors.elevatedBackground,
          radius: AppRadius.lg,
          isExpanded: _advancedOptionsExpanded,
          onExpansionChanged: (next) =>
              setState(() => _advancedOptionsExpanded = next),
          headerPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.smMd,
          ),
          contentPadding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          headerWidget: Row(
            children: [
              Icon(Icons.tune_rounded, size: 15, color: colors.primary),
              const SizedBox(width: AppSpacing.sm),
              Text(
                l10n.settingsProviderAdvancedOptions,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _buildAdvancedSummary(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 500;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSoftContainer(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    radius: AppRadius.md,
                    backgroundColor: colors.cardBackground,
                    elevation: AppSurfaceElevation.control,
                    child: AppDropdownRowTile<ThinkingParamFormat>.simple(
                      title: l10n.settingsThinkingParamFormat,
                      value: _draft.thinkingParamFormat,
                      valueMonospace: false,
                      items: ThinkingParamFormat.values,
                      labelOf: (f) => thinkingParamFormatLabelOf(l10n, f),
                      onChanged: (val) => setState(() {
                        _draft.thinkingParamFormat = val;
                        _draft.notifyChanged();
                      }),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppFieldLabel(label: l10n.settingsSectionProviderBehavior),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppSoftContainer(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    radius: AppRadius.md,
                    backgroundColor: colors.cardBackground,
                    elevation: AppSurfaceElevation.control,
                    child: twoCol
                        ? Row(
                            children: [
                              Expanded(
                                child: _InlineSwitchItem(
                                  key: const ValueKey('streaming_toggle'),
                                  label: l10n.settingsStreaming,
                                  value: _draft.streaming,
                                  onChanged: (value) => setState(() {
                                    _draft.streaming = value;
                                    _draft.notifyChanged();
                                  }),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.lg),
                              Expanded(
                                child: _InlineSwitchItem(
                                  key: const ValueKey('prompt_tool_use_toggle'),
                                  label: l10n.settingsPromptToolUse,
                                  value: _draft.promptToolUse,
                                  onChanged: (value) => setState(() {
                                    _draft.promptToolUse = value;
                                    _draft.notifyChanged();
                                  }),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _InlineSwitchItem(
                                key: const ValueKey('streaming_toggle'),
                                label: l10n.settingsStreaming,
                                value: _draft.streaming,
                                onChanged: (value) => setState(() {
                                  _draft.streaming = value;
                                  _draft.notifyChanged();
                                }),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              _InlineSwitchItem(
                                key: const ValueKey('prompt_tool_use_toggle'),
                                label: l10n.settingsPromptToolUse,
                                value: _draft.promptToolUse,
                                onChanged: (value) => setState(() {
                                  _draft.promptToolUse = value;
                                  _draft.notifyChanged();
                                }),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Builder(
                    builder: (context) {
                      final totalModels = _draft.currentProvider.models.length;
                      final divergentCount = _draft.divergentCacheModelCount;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppFieldLabel(
                            label: l10n.settingsProviderDefaultCache,
                            trailing: totalModels > 0 && divergentCount == 0
                                ? Text(
                                    l10n.settingsProviderCacheAllSynced(
                                      totalModels,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.success,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.xsSm),
                          ModelCacheSettings(
                            value: _draft.defaultCacheConfig,
                            embedded: true,
                            onChanged: (value) {
                              setState(() {
                                _draft.updateDefaultCacheConfig(
                                  value,
                                  l10n.settingsCustomProviderDefaultName,
                                );
                              });
                            },
                          ),
                          AppPanelReveal(
                            visible: divergentCount > 0,
                            enableBlur: false,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.sm,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primaryTint.withValues(
                                    alpha: AppOpacity.mutedFill,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.lg,
                                  ),
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final isNarrow = constraints.maxWidth < 420;
                                    final hintRow = Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.sync_problem_rounded,
                                          size: 15,
                                          color: colors.primary,
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            l10n.settingsProviderCacheDivergedHint(
                                              divergentCount,
                                            ),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                    final syncButton = AppActionButton(
                                      label: l10n.settingsProviderCacheSyncAll,
                                      icon: Icons.done_all_rounded,
                                      iconSize: 14,
                                      height: AppFormMetrics.toolbarHeight,
                                      variant: AppActionButtonVariant.primary,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.md,
                                      ),
                                      onPressed: () {
                                        final count = _draft
                                            .applyDefaultCacheToAllModels(
                                              l10n.settingsCustomProviderDefaultName,
                                            );
                                        setState(() {});
                                        if (count > 0) {
                                          showAppToast(
                                            context,
                                            message: l10n
                                                .settingsProviderApplyCacheDone(
                                                  count,
                                                ),
                                            tone: AppToastTone.success,
                                          );
                                        }
                                      },
                                    );
                                    if (isNarrow) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          hintRow,
                                          const SizedBox(height: AppSpacing.sm),
                                          Align(
                                            alignment: Alignment.centerRight,
                                            child: syncButton,
                                          ),
                                        ],
                                      );
                                    }
                                    return Row(
                                      children: [
                                        Expanded(child: hintRow),
                                        const SizedBox(width: AppSpacing.smMd),
                                        syncButton,
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: AppSpacing.lg),

        // 2. 当前供应商模型列表与在线拉取（与 AppSettingGroup 同款轻量小节标题）
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            0,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  l10n.settingsSectionModels,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppControlFlow(
                children: [
                  AppActionButton(
                    icon: Icons.cloud_download_outlined,
                    label: _draft.isFetchingModels
                        ? l10n.settingsFetchingModels
                        : l10n.settingsFetchModelsOnline,
                    stableLabels: <String>[
                      l10n.settingsFetchModelsOnline,
                      l10n.settingsFetchingModels,
                    ],
                    iconSize: 14,
                    height: AppFormMetrics.toolbarHeight,
                    isLoading: _draft.isFetchingModels,
                    onPressed: _draft.isFetchingModels
                        ? null
                        : _fetchRemoteModelsOnline,
                  ),
                  AppActionButton(
                    icon: Icons.add_rounded,
                    label: l10n.settingsAddModel,
                    iconSize: 14,
                    height: AppFormMetrics.toolbarHeight,
                    variant: AppActionButtonVariant.tonal,
                    onPressed: _addModel,
                  ),
                ],
              ),
            ],
          ),
        ),
        AppPanelReveal(
          visible: _draft.isFetchingModels || _draft.fetchStatusMessage != null,
          enableBlur: false,
          child: AppErrorShake(
            trigger: _fetchErrorShakeTrigger,
            child: Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.smMd),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: _draft.isFetchingModels
                    ? colors.primaryTint
                    : (_cachedFetchSuccess
                          ? context.tintSurface(
                              colors.success,
                              alpha: AppOpacity.tintSubtle,
                            )
                          : colors.errorSurface),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  if (_draft.isFetchingModels) ...[
                    const AppMatrixDotLoader(
                      dotSize: 2.0,
                      gap: 1.5,
                      variant: AppMatrixDotVariant.scan,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppShimmerText(
                        text: l10n.settingsFetchingModels,
                        style: TextStyle(fontSize: 12, color: colors.primary),
                      ),
                    ),
                  ] else ...[
                    if (_cachedFetchSuccess)
                      AppSuccessCheck(
                        key: ValueKey<String>('ok_$_cachedFetchStatus'),
                        size: 14,
                        color: colors.success,
                      )
                    else
                      Icon(
                        Icons.error_outline_rounded,
                        size: 14,
                        color: colors.error,
                      ),
                    const SizedBox(width: AppSpacing.xsSm),
                    Expanded(
                      child: AppTooltip(
                        message: _cachedFetchStatus,
                        child: Text(
                          _cachedFetchStatus,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: _cachedFetchSuccess
                                ? colors.success
                                : colors.error,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
      ],
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) => _buildModelsTab(context);
}

class _EndpointCopyButton extends StatefulWidget {
  final String endpoint;
  final String tooltip;
  final String copiedToast;

  const _EndpointCopyButton({
    required this.endpoint,
    required this.tooltip,
    required this.copiedToast,
  });

  @override
  State<_EndpointCopyButton> createState() => _EndpointCopyButtonState();
}

class _EndpointCopyButtonState extends State<_EndpointCopyButton>
    with AppCopyFeedbackMixin {
  void _handleCopy() {
    AppHaptics.selection();
    unawaited(Clipboard.setData(ClipboardData(text: widget.endpoint)));
    triggerCopyFeedback();
    showAppToast(
      context,
      message: widget.copiedToast,
      tone: AppToastTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppIconButton(
      icon: isCopied ? Icons.check_rounded : Icons.copy_rounded,
      iconColor: isCopied ? colors.success : null,
      size: 24,
      iconSize: 13,
      radius: AppRadius.sm,
      tooltip: widget.tooltip,
      variant: AppIconButtonVariant.ghost,
      onPressed: _handleCopy,
    );
  }
}

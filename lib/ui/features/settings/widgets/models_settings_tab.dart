import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/llm_model_fetch_result.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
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
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'models/models_settings_draft.dart';
part 'models/models_settings_sections.dart';

/// Models 页：多供应商管理、端点配置与模型卡片网格
class ModelsSettingsTab extends StatefulWidget {
  final StudioViewModel viewModel;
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

  /// 头部：供应商快捷切换条 / 统一配置卡片 / 整图编辑 / 模型列表工具栏
  Widget _buildHeaderSections(AppLocalizations l10n) {
    final colors = context.colors;
    if (_draft.fetchStatusMessage != null) {
      _cachedFetchStatus = _draft.fetchStatusMessage!;
      _cachedFetchSuccess = _draft.isFetchSuccess;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. 供应商快捷选择条 (一键切换 + 新建)
        AppSectionHeader(
          title: l10n.settingsSectionProviderSelection,
          trailing: AppActionButton(
            icon: Icons.add_rounded,
            label: l10n.settingsNewProviderButton,
            height: SettingsMetrics.toolbarHeight,
            onPressed: () => setState(
              () => _draft.addNewProvider(
                defaultName: l10n.settingsNewProviderDefaultName(
                  _draft.providers.length + 1,
                ),
                fallbackName: l10n.settingsCustomProviderDefaultName,
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _draft.providers.map((p) {
            final isSelected = p.id == _draft.selectedProviderId;
            if (!isSelected) {
              return _ProviderPill(
                name: p.name,
                modelCount: p.models.length,
                isSelected: false,
                onTap: () => setState(
                  () => _draft.switchProvider(
                    p.id,
                    l10n.settingsCustomProviderDefaultName,
                  ),
                ),
              );
            }
            return ValueListenableBuilder<TextEditingValue>(
              valueListenable: _draft.nameController,
              builder: (context, value, _) {
                final liveName = value.text.trim().isEmpty
                    ? l10n.settingsCustomProviderDefaultName
                    : value.text.trim();
                return _ProviderPill(
                  name: liveName,
                  modelCount: p.models.length,
                  isSelected: true,
                  onTap: () {},
                );
              },
            );
          }).toList(),
        ),

        const SizedBox(height: 18),

        // 2. 当前供应商信息与连接配置 (收拢进单一 Notion 轻噪卡片)
        AppSectionHeader(
          title: l10n.settingsSectionProviderProfile,
          trailing: _draft.providers.length > 1
              ? AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  iconSize: 17,
                  size: SettingsMetrics.toolbarHeight,
                  variant: AppIconButtonVariant.ghost,
                  iconColor: colors.error,
                  tooltip: l10n.settingsDeleteCurrentProviderTooltip,
                  onPressed: _confirmDeleteProvider,
                )
              : null,
        ),
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          radius: AppRadius.lg,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 480;

              final nameField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsFieldLabel(label: l10n.settingsProviderName),
                  const SizedBox(height: 6),
                  SettingsTextField(
                    controller: _draft.nameController,
                    hintText: l10n.settingsProviderNameHint,
                  ),
                ],
              );

              final keyField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsFieldLabel(label: l10n.settingsLlmApiKeyTitle),
                  const SizedBox(height: 6),
                  SettingsKeyField(
                    controller: _draft.apiKeyController,
                    hintText: 'sk-...',
                    width: null,
                  ),
                ],
              );

              final urlField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsFieldLabel(
                    label: l10n.settingsApiEndpointAndProtocol,
                  ),
                  const SizedBox(height: 6),
                  SettingsTextField(
                    controller: _draft.baseUrlController,
                    hintText: 'https://api.deepseek.com/v1',
                    monospace: true,
                  ),
                ],
              );

              final protocolField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsFieldLabel(label: l10n.settingsThinkingParamFormat),
                  const SizedBox(height: 6),
                  AppDropdown<ThinkingParamFormat>(
                    value: _draft.thinkingParamFormat,
                    height: SettingsMetrics.controlHeight,
                    isExpanded: true,
                    items: ThinkingParamFormat.values
                        .map(
                          (f) => AppDropdownItem(
                            value: f,
                            label: thinkingParamFormatLabelOf(l10n, f),
                          ),
                        )
                        .toList(),
                    onChanged: (val) => setState(() {
                      _draft.thinkingParamFormat = val;
                      _draft.notifyChanged();
                    }),
                  ),
                ],
              );

              final protocolSelect = AppDropdown<LlmProtocol>(
                value: _draft.protocol,
                height: SettingsMetrics.controlHeight,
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

              final behaviorToggles = SettingsSoftContainer(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 7,
                ),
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
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (twoCol) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: nameField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: keyField),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(flex: 6, child: urlField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(flex: 4, child: protocolSelect),
                      ],
                    ),
                  ] else ...[
                    nameField,
                    const SizedBox(height: 10),
                    keyField,
                    const SizedBox(height: 10),
                    urlField,
                    const SizedBox(height: AppSpacing.sm),
                    protocolSelect,
                  ],
                  const SizedBox(height: AppSpacing.sm),

                  // 完整接口地址实时预览条 (局部监听，零表单重建)
                  ListenableBuilder(
                    listenable: _draft.baseUrlController,
                    builder: (context, _) {
                      final hasUrl = _draft.baseUrlController.text
                          .trim()
                          .isNotEmpty;
                      final fullEndpoint = _calculateFullEndpoint(
                        _draft.baseUrlController.text,
                        _draft.protocol,
                        l10n.settingsEndpointUrlNotConfigured,
                      );
                      return SettingsSoftContainer(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.link_rounded,
                              size: 14,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l10n.settingsFullEndpoint(fullEndpoint),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: AppTheme.monoFontFamily,
                                  fontFamilyFallback:
                                      AppTheme.monoFontFamilyFallback,
                                  color: colors.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (hasUrl)
                              AppTactileSurface(
                                tier: AppTactileTier.micro,
                                onTap: () {
                                  unawaited(
                                    Clipboard.setData(
                                      ClipboardData(text: fullEndpoint),
                                    ),
                                  );
                                  showAppToast(
                                    context,
                                    message: l10n.settingsEndpointCopied,
                                    tone: AppToastTone.success,
                                    duration: const Duration(
                                      milliseconds: 1400,
                                    ),
                                  );
                                },
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                                padding: const EdgeInsets.all(AppSpacing.xs),
                                semanticButton: true,
                                child: Icon(
                                  Icons.copy_rounded,
                                  size: 13,
                                  color: colors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),

                  if (twoCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(flex: 4, child: protocolField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SettingsFieldLabel(
                                label: l10n.settingsSectionProviderBehavior,
                              ),
                              const SizedBox(height: 6),
                              behaviorToggles,
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    protocolField,
                    const SizedBox(height: 10),
                    SettingsFieldLabel(
                      label: l10n.settingsSectionProviderBehavior,
                    ),
                    const SizedBox(height: 6),
                    behaviorToggles,
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Builder(
                    builder: (context) {
                      final totalModels = _draft.currentProvider.models.length;
                      final divergentCount = _draft.divergentCacheModelCount;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SettingsFieldLabel(
                            label: l10n.settingsProviderDefaultCache,
                            trailing: totalModels > 0 && divergentCount == 0
                                ? Text(
                                    l10n.settingsProviderCacheAllSynced(
                                      totalModels,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.textMuted,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 6),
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
                                    alpha: 0.65,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.lg,
                                  ),
                                ),
                                child: Row(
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
                                    const SizedBox(width: 10),
                                    AppActionButton(
                                      label: l10n.settingsProviderCacheSyncAll,
                                      icon: Icons.done_all_rounded,
                                      iconSize: 14,
                                      height: SettingsMetrics.toolbarHeight,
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
                                    ),
                                  ],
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

        const SizedBox(height: 18),

        // 3. 当前供应商模型列表与在线拉取 (与上方当前供应商配置保持连续)
        AppSectionHeader(
          title: l10n.settingsSectionModels,
          trailing: AppControlFlow(
            children: [
              AppActionButton(
                icon: Icons.cloud_download_outlined,
                label: _draft.isFetchingModels
                    ? l10n.settingsFetchingModels
                    : l10n.settingsFetchModelsOnline,
                iconSize: 14,
                height: SettingsMetrics.toolbarHeight,
                isLoading: _draft.isFetchingModels,
                onPressed: _draft.isFetchingModels
                    ? null
                    : _fetchRemoteModelsOnline,
              ),
              AppActionButton(
                icon: Icons.add_rounded,
                label: l10n.settingsAddModel,
                iconSize: 14,
                height: SettingsMetrics.toolbarHeight,
                onPressed: _addModel,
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
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: _draft.isFetchingModels
                    ? colors.primaryTint
                    : (_cachedFetchSuccess
                          ? colors.success.withValues(alpha: 0.1)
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
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _cachedFetchStatus,
                        style: TextStyle(
                          fontSize: 12,
                          color: _cachedFetchSuccess
                              ? colors.success
                              : colors.error,
                        ),
                        overflow: TextOverflow.ellipsis,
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

import 'dart:async' show Timer;

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_token_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 共享的提示词 Token 计数解析器：
/// 为 PromptsPage、InpaintPage 与 CompactPromptPopover 提供统一的
/// 配置+文本记忆化缓存，以及长提示词 (>160 字符) 150ms 防抖计算。
class PromptTokenUsageResolver {
  static const int debounceLengthThreshold = 160;
  static const Duration debounceDelay = AppMotionDurations.searchDebounce;

  final ValueNotifier<int> tick = ValueNotifier<int>(0);

  Timer? _positiveDebounceTimer;
  Timer? _negativeDebounceTimer;
  PromptTokenUsage? _cachedPositiveUsage;
  PromptTokenUsage? _cachedNegativeUsage;
  Object? _cachedPositiveConfigKey;
  Object? _cachedNegativeConfigKey;
  String? _cachedPositiveTextKey;
  String? _cachedNegativeTextKey;
  DateTime? _lastPositiveCountAt;
  DateTime? _lastNegativeCountAt;
  bool _disposed = false;

  PromptTokenUsage? resolvePositive(
    StudioViewModel viewModel,
    NaiGenerationParams params, {
    bool disabled = false,
  }) {
    if (disabled || viewModel.isComfyUiMode) {
      _positiveDebounceTimer?.cancel();
      _positiveDebounceTimer = null;
      return null;
    }
    final readyRev = viewModel.workbench.promptTokenCounterReadyRevision.value;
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
        textKey.length > debounceLengthThreshold &&
        _lastPositiveCountAt != null &&
        now.difference(_lastPositiveCountAt!) < debounceDelay;

    if (shouldDebounce) {
      _positiveDebounceTimer?.cancel();
      _positiveDebounceTimer = Timer(debounceDelay, () {
        _positiveDebounceTimer = null;
        if (_disposed) return;
        _lastPositiveCountAt = null;
        tick.value++;
      });
      return _cachedPositiveUsage;
    }

    _positiveDebounceTimer?.cancel();
    _positiveDebounceTimer = null;
    final usage = viewModel.workbench.countPositivePromptTokens(params);
    _cachedPositiveUsage = usage;
    _cachedPositiveConfigKey = configKey;
    _cachedPositiveTextKey = textKey;
    _lastPositiveCountAt = now;
    return usage;
  }

  PromptTokenUsage? resolveNegative(
    StudioViewModel viewModel,
    NaiGenerationParams params, {
    bool disabled = false,
  }) {
    if (disabled || viewModel.isComfyUiMode) {
      _negativeDebounceTimer?.cancel();
      _negativeDebounceTimer = null;
      return null;
    }
    final readyRev = viewModel.workbench.promptTokenCounterReadyRevision.value;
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
        textKey.length > debounceLengthThreshold &&
        _lastNegativeCountAt != null &&
        now.difference(_lastNegativeCountAt!) < debounceDelay;

    if (shouldDebounce) {
      _negativeDebounceTimer?.cancel();
      _negativeDebounceTimer = Timer(debounceDelay, () {
        _negativeDebounceTimer = null;
        if (_disposed) return;
        _lastNegativeCountAt = null;
        tick.value++;
      });
      return _cachedNegativeUsage;
    }

    _negativeDebounceTimer?.cancel();
    _negativeDebounceTimer = null;
    final usage = viewModel.workbench.countNegativePromptTokens(params);
    _cachedNegativeUsage = usage;
    _cachedNegativeConfigKey = configKey;
    _cachedNegativeTextKey = textKey;
    _lastNegativeCountAt = now;
    return usage;
  }

  void dispose() {
    _disposed = true;
    _positiveDebounceTimer?.cancel();
    _negativeDebounceTimer?.cancel();
    _positiveDebounceTimer = null;
    _negativeDebounceTimer = null;
    tick.dispose();
  }
}

/// 将内部质量词 / UC 预设键映射为本地化展示名称。
String promptPresetLabel(BuildContext context, String preset) =>
    switch (preset.toLowerCase()) {
      'standard' => context.l10n.presetLevelStandard,
      'light' => context.l10n.presetLevelLight,
      'heavy' => context.l10n.presetLevelHeavy,
      'human' || 'human focus' => context.l10n.presetLevelHuman,
      'none' || 'off' => context.l10n.presetLevelNone,
      _ => preset,
    };

/// 返回当前模型下有效的质量词预设键，不存在时回退为 `Standard`。
String resolveQualityPreset(NaiGenerationParams params) {
  final presets = NovelAiQualityTagsHelper.getAvailablePresets(params.model);
  return presets.contains(params.qualityPreset)
      ? params.qualityPreset
      : 'Standard';
}

/// 应用质量词预设并同步 qualityToggle 开关状态。
void applyPromptQualityPreset(StudioViewModel viewModel, String presetKey) {
  viewModel.updateParams(
    viewModel.params.copyWith(
      qualityPreset: presetKey,
      qualityToggle: presetKey != 'None',
    ),
  );
}

/// 应用官方 UC 排除词预设。
void applyPromptUcPreset(StudioViewModel viewModel, String presetKey) {
  viewModel.updateParams(viewModel.params.copyWith(ucPresetKey: presetKey));
}

/// 切换透明背景开关，并清理输入框中残留的 transparent / simple background 字样。
void togglePromptTransparentBg(
  StudioViewModel viewModel,
  TextEditingController promptController,
) {
  final params = viewModel.params;
  var p = promptController.text;
  if (p.contains('transparent background') || p.contains('simple background')) {
    p = p.replaceAll(
      RegExp(r',?\s*transparent background', caseSensitive: false),
      '',
    );
    p = p.replaceAll(
      RegExp(r',?\s*simple background', caseSensitive: false),
      '',
    );
    p = p.replaceAll(RegExp(r',\s*,\s*'), ', ');
    p = p.replaceAll(RegExp(r',\s*$'), '').trim();
    promptController.text = p;
  }
  viewModel.updateParams(
    params.copyWith(prompt: p, transparentBg: !params.transparentBg),
  );
}

/// 正向提示词底部工具条：Transparent BG (仅 V5 模型) + Quality Tags 预设芯片。
/// ComfyUI 模式下质量预设与透明背景均不生效，返回 null。
Widget? buildPositivePromptToolbar(
  BuildContext context,
  StudioViewModel viewModel,
  TextEditingController promptController,
) {
  if (viewModel.isComfyUiMode) return null;
  final params = viewModel.params;
  final l10n = context.l10n;

  return Builder(
    builder: (toolbarContext) {
      final colors = toolbarContext.colors;
      final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(
        toolbarContext,
      );
      final quality = AppDropdown<String>.simple(
        value: resolveQualityPreset(params),
        items: NovelAiQualityTagsHelper.getAvailablePresets(params.model),
        labelOf: (p) =>
            '${l10n.promptsQualityTags}: ${promptPresetLabel(toolbarContext, p)}',
        variant: AppDropdownVariant.chip,
        isExpanded: false,
        onChanged: (preset) => applyPromptQualityPreset(viewModel, preset),
      );
      final transparent = AppToolChip(
        isSelected: params.transparentBg,
        icon: params.transparentBg ? Icons.check_rounded : Icons.close_rounded,
        label: l10n.promptsTransparentBackground,
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        unselectedBackgroundColor: isOnElevated
            ? colors.cardBackground
            : colors.elevatedBackground,
        borderColor: toolbarContext.surfaceBorderColor,
        onTap: () => togglePromptTransparentBg(viewModel, promptController),
      );
      return Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [if (params.model.isV5) transparent, quality],
      );
    },
  );
}

/// 负面提示词底部工具条：UC Preset 预设芯片。
/// ComfyUI 模式与节约档模式下不生效，返回 null。
Widget? buildNegativePromptToolbar(
  BuildContext context,
  StudioViewModel viewModel,
) {
  final params = viewModel.params;
  if (viewModel.isComfyUiMode || params.isMediumEffort) return null;
  const presets = NovelAiUndesiredContentHelper.availablePresets;
  return Align(
    alignment: Alignment.centerRight,
    child: AppDropdown<String>.simple(
      value: presets.contains(params.ucPresetKey)
          ? params.ucPresetKey
          : presets.first,
      items: presets,
      labelOf: (p) =>
          '${context.l10n.promptsUcPreset}: ${promptPresetLabel(context, p)}',
      variant: AppDropdownVariant.chip,
      isExpanded: false,
      onChanged: (preset) => applyPromptUcPreset(viewModel, preset),
    ),
  );
}

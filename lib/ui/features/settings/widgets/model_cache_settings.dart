import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

enum _CacheTier { off, standard, long }

/// 模型缓存表单；无业务状态，复用统一设置卡片与下拉组件。
///
/// 主界面仅暴露高辨识度三档策略：关闭 / 标准缓存（默认）/ 长保留（1h / 24h）；
/// 格式覆写与会话亲和请求头折叠在「高级缓存兼容」展开区内，避免常规用户误配。
class ModelCacheSettings extends StatelessWidget {
  final LlmCacheConfig value;
  final ValueChanged<LlmCacheConfig> onChanged;
  final bool embedded;

  const ModelCacheSettings({
    super.key,
    required this.value,
    required this.onChanged,
    this.embedded = false,
  });

  _CacheTier get _currentTier {
    if (value.mode == LlmCacheMode.off) return _CacheTier.off;
    return value.retention == LlmCacheRetention.long
        ? _CacheTier.long
        : _CacheTier.standard;
  }

  void _selectTier(_CacheTier tier) {
    switch (tier) {
      case _CacheTier.off:
        onChanged(value.copyWith(mode: LlmCacheMode.off));
      case _CacheTier.standard:
        onChanged(
          value.copyWith(
            mode: value.mode == LlmCacheMode.off
                ? LlmCacheMode.auto
                : value.mode,
            retention: LlmCacheRetention.short,
          ),
        );
      case _CacheTier.long:
        onChanged(
          value.copyWith(
            mode: value.mode == LlmCacheMode.off
                ? LlmCacheMode.auto
                : value.mode,
            retention: LlmCacheRetention.long,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tier = _currentTier;
    final hasCustomAdvanced =
        (value.mode != LlmCacheMode.auto && value.mode != LlmCacheMode.off) ||
        value.affinity != LlmCacheAffinity.off;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 400;

        final tierPicker = AppSegmentedCardBar<_CacheTier>(
          selectedValue: tier,
          expand: embedded,
          scrollable: !embedded,
          fontSize: 12,
          itemPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xsSm,
          ),
          onValueChanged: _selectTier,
          items: [
            AppSegmentedItem(value: _CacheTier.off, label: l10n.commonOff),
            AppSegmentedItem(
              value: _CacheTier.standard,
              label: l10n.settingsCacheTierStandard,
            ),
            AppSegmentedItem(
              value: _CacheTier.long,
              label: l10n.settingsCacheTierLong,
            ),
          ],
        );

        final formatMode = value.mode == LlmCacheMode.off
            ? LlmCacheMode.auto
            : value.mode;
        final formatDropdown = AppDropdown<LlmCacheMode>.simple(
          value: formatMode,
          variant: embedded
              ? AppDropdownVariant.tonal
              : AppDropdownVariant.standard,
          items: const [
            LlmCacheMode.auto,
            LlmCacheMode.openai,
            LlmCacheMode.anthropic,
          ],
          width: isNarrow ? null : AppFormMetrics.dropdownWidth,
          height: AppFormMetrics.controlHeight,
          isExpanded: true,
          labelOf: (mode) => switch (mode) {
            LlmCacheMode.auto => l10n.settingsCacheModeAuto,
            LlmCacheMode.off => l10n.settingsCacheModeOff,
            LlmCacheMode.openai => 'OpenAI',
            LlmCacheMode.anthropic => 'Anthropic',
          },
          onChanged: (mode) => onChanged(value.copyWith(mode: mode)),
        );

        final affinityDropdown = AppDropdown<LlmCacheAffinity>.simple(
          value: value.affinity,
          variant: embedded
              ? AppDropdownVariant.tonal
              : AppDropdownVariant.standard,
          items: const [
            LlmCacheAffinity.off,
            LlmCacheAffinity.disabled,
            LlmCacheAffinity.openai,
            LlmCacheAffinity.openrouter,
          ],
          width: isNarrow ? null : AppFormMetrics.dropdownWidth,
          height: AppFormMetrics.controlHeight,
          isExpanded: true,
          labelOf: (affinity) => switch (affinity) {
            LlmCacheAffinity.off => l10n.commonAuto,
            LlmCacheAffinity.disabled => l10n.commonOff,
            LlmCacheAffinity.openai => 'OpenAI',
            LlmCacheAffinity.openrouter => 'OpenRouter',
          },
          onChanged: (affinity) =>
              onChanged(value.copyWith(affinity: affinity)),
        );

        final advancedSection = AppPanelReveal(
          visible: tier != _CacheTier.off,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: AppCollapsibleSection(
              title: l10n.settingsCacheAdvanced,
              isCard: !embedded,
              outlined: false,
              backgroundColor: context.colors.elevatedBackground,
              initiallyExpanded: hasCustomAdvanced,
              headerPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xsSm,
              ),
              contentPadding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _EmbeddedRow(
                    label: l10n.settingsCacheFormatOverride,
                    control: formatDropdown,
                    stacked: isNarrow,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _EmbeddedRow(
                    label: l10n.settingsCacheAffinity,
                    control: affinityDropdown,
                    stacked: isNarrow,
                  ),
                ],
              ),
            ),
          ),
        );

        if (!embedded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSettingTile(
                title: l10n.settingsCachePolicy,
                control: tierPicker,
              ),
              advancedSection,
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [tierPicker, advancedSection],
        );
      },
    );
  }
}

class _EmbeddedRow extends StatelessWidget {
  final String label;
  final Widget control;
  final bool stacked;

  const _EmbeddedRow({
    required this.label,
    required this.control,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelWidget = Text(
      label,
      style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          labelWidget,
          const SizedBox(height: AppSpacing.xsSm),
          control,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: labelWidget),
        const SizedBox(width: AppSpacing.md),
        control,
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_token_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_edit_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_resize_handle.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_browser_dialog.dart';

/// 只读灰色标签数据 (PREFIX / SUFFIX / QUALITY / BG / UC 预设词展示)
class GrayTag {
  final String label;
  final String text;

  const GrayTag(this.label, this.text);
}

/// 提示词编辑卡：只读标签头 + 主输入框 (支持上下拖拽调节高度) + 调节手柄 + 只读标签脚 + 工具条 + 快捷标签操作 + Token 用量显示。
/// 正向提示词与负面排除词、垂直堆叠与标签页两种布局共用同一张卡。
class PromptEditorCard extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;

  /// 输入框行数参考 (用于推导初始默认高度)
  final int minLines;
  final int maxLines;

  /// 最小高度与最大高度限制
  final double minHeight;
  final double maxHeight;

  /// 初始高度 (持久化加载的高度)
  final double? initialHeight;

  /// 高度变更回调 (用于持久化)
  final ValueChanged<double>? onHeightChanged;

  /// 输入框上方只读标签 (如 PREFIX 前置词)
  final List<GrayTag> headerTags;

  /// 输入框下方只读标签 (如 SUFFIX / QUALITY / BG 或官方 UC 预设词)
  final List<GrayTag> footerTags;

  /// 底部工具条 (胶囊开关与预设下拉等)
  final Widget? toolbar;

  /// 是否显示快捷标签工具条 (加权/降权/禁用/格式化/标签库)
  final bool showQuickActions;

  /// Token 用量 (null 时隐藏 Token 显示；正负分开计数，由调用方传入)
  final PromptTokenUsage? tokenUsage;

  /// 可选的局部 Token 用量监听源与构建回调 (用于高频打字时仅局部刷新底部 Token 条)
  final Listenable? tokenUsageListenable;
  final PromptTokenUsage? Function()? tokenUsageBuilder;

  /// 是否启用 Danbooru 自动补全 (设置项控制)
  final bool enableAutocomplete;

  /// 标签库与补全建议中是否显示中文释义 (设置项控制)
  final bool showTranslation;

  /// 锁定输入。已有文本保留，不提供会改写文本的快捷操作。
  final bool readOnly;

  /// 是否以内嵌模式渲染 (不包裹外层 AppCard 边框，供浮窗等自带外框的容器复用，避免窗中窗)
  final bool embedded;

  const PromptEditorCard({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.hintText,
    this.minLines = 4,
    this.maxLines = 10,
    this.minHeight = 70.0,
    this.maxHeight = 600.0,
    this.initialHeight,
    this.onHeightChanged,
    this.headerTags = const [],
    this.footerTags = const [],
    this.toolbar,
    this.showQuickActions = true,
    this.tokenUsage,
    this.tokenUsageListenable,
    this.tokenUsageBuilder,
    this.enableAutocomplete = true,
    this.showTranslation = true,
    this.readOnly = false,
    this.embedded = false,
  });

  /// 按行数参考推导的默认输入区高度 (布局模式切换时变化)
  double get _defaultInputHeight =>
      (minLines * 24.0 + 20.0).clamp(minHeight, maxHeight);

  void _openTagBrowser(BuildContext context) {
    unawaited(
      TagBrowserDialog.show(
        context,
        showTranslation: showTranslation,
        onTagSelected: (tag) {
          final newText = appendTagToPromptText(controller.text, tag);
          controller.value = TextEditingValue(
            text: newText,
            selection: TextSelection.collapsed(offset: newText.length),
          );
          onChanged(newText);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final actions = showQuickActions && !readOnly;
    final Widget editorField = ResizableTextField(
      controller: controller,
      onChanged: onChanged,
      hintText: hintText,
      defaultHeight: _defaultInputHeight,
      initialHeight: initialHeight,
      onHeightChanged: onHeightChanged,
      minHeight: minHeight,
      maxHeight: maxHeight,
      resizeTooltip: l10n.promptsResizePromptTooltip,
      enableAutocomplete: enableAutocomplete && !readOnly,
      showTranslation: showTranslation,
      readOnly: readOnly,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.mdLg,
        vertical: AppSpacing.smMd,
      ),
      style: TextStyle(fontSize: 14, height: 1.48, color: colors.textPrimary),
      hintStyle: TextStyle(fontSize: 13, height: 1.48, color: colors.textMuted),
    );
    final Widget framedEditorField = embedded
        ? editorField
        : Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.sm,
              headerTags.isNotEmpty ? AppSpacing.xs : AppSpacing.sm,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
            child: AppSoftContainer(
              padding: EdgeInsets.zero,
              radius: AppRadius.md,
              backgroundColor: colors.cardBackground,
              elevation: AppSurfaceElevation.control,
              clipBehavior: Clip.antiAlias,
              child: editorField,
            ),
          );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (headerTags.isNotEmpty) _TagPanel(tags: headerTags, atTop: true),
        framedEditorField,
        if (footerTags.isNotEmpty) _TagPanel(tags: footerTags, atTop: false),
        if (toolbar != null || actions)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.smMd,
              AppSpacing.xs,
              AppSpacing.smMd,
              AppSpacing.xsSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (toolbar != null) ...[
                  toolbar!,
                  if (actions) const SizedBox(height: AppSpacing.xs),
                ],
                if (actions)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _QuickActionButton(
                        tooltip: l10n.promptsIncreaseWeightTooltip,
                        label: '+0.1',
                        onTap: () => PromptEditActions.adjustWeight(
                          controller,
                          onChanged,
                          up: true,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _QuickActionButton(
                        tooltip: l10n.promptsDecreaseWeightTooltip,
                        label: '-0.1',
                        onTap: () => PromptEditActions.adjustWeight(
                          controller,
                          onChanged,
                          up: false,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _QuickActionButton(
                        tooltip: l10n.promptsToggleDisabledTooltip,
                        label: '~',
                        onTap: () => PromptEditActions.toggleDisabled(
                          controller,
                          onChanged,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _QuickActionButton(
                        tooltip: l10n.promptsFormatTooltip,
                        icon: Icons.format_align_left_rounded,
                        onTap: () => PromptEditActions.formatPrompt(
                          controller,
                          onChanged,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _QuickActionButton(
                        tooltip: l10n.promptsTagBrowserTooltip,
                        icon: Icons.style_outlined,
                        onTap: () => _openTagBrowser(context),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (tokenUsageBuilder != null && tokenUsageListenable != null)
          ListenableBuilder(
            listenable: tokenUsageListenable!,
            builder: (context, _) {
              final usage = tokenUsageBuilder!();
              if (usage == null) return const SizedBox.shrink();
              return _TokenFooter(usage: usage);
            },
          )
        else if (tokenUsage != null)
          _TokenFooter(usage: tokenUsage!),
      ],
    );
    if (embedded) return content;
    return AppCard(
      padding: EdgeInsets.zero,
      backgroundColor: colors.elevatedBackground,
      borderWidth: 0,
      child: content,
    );
  }
}

/// 底部 Token 用量显示：右对齐数值 + 3px 进度条。
/// 黄色 = 超过文字渲染支持上限 (V5)，红色 = 超过模型 token 上限；
/// 悬停展示分项明细与阈值提示。
class _TokenFooter extends StatelessWidget {
  final PromptTokenUsage usage;

  const _TokenFooter({required this.usage});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final level = usage.level;
    final color = switch (level) {
      PromptTokenBudgetLevel.overLimit => colors.error,
      PromptTokenBudgetLevel.featureLimited => colors.warning,
      PromptTokenBudgetLevel.normal => colors.textSecondary,
    };

    final prefix = usage.estimated ? l10n.promptTokenEstimated : '';
    final labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: level == PromptTokenBudgetLevel.normal
          ? FontWeight.w500
          : FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );
    final label = Text(
      '$prefix${usage.used} / ${usage.hardLimit}',
      style: labelStyle,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.mdLg,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.xs,
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: AppTooltip(message: _tooltipMessage(l10n), child: label),
          ),
        ),
        AppProgressBar(
          value: (usage.used / usage.hardLimit).clamp(0.0, 1.0),
          height: 3,
          color: color,
        ),
      ],
    );
  }

  String _tooltipMessage(AppLocalizations l10n) {
    final lines = <String>[
      if (usage.estimated) l10n.promptTokenEstimatedTooltip,
      if (usage.level == PromptTokenBudgetLevel.featureLimited)
        l10n.promptTokenFeatureLimited
      else if (usage.level == PromptTokenBudgetLevel.overLimit)
        l10n.promptTokenOverLimit,
      for (final entry in usage.breakdown)
        '${_breakdownLabel(l10n, entry.kind)}  ${entry.tokens}',
    ];
    return lines.join('\n');
  }

  String _breakdownLabel(AppLocalizations l10n, PromptTokenBreakdownKind kind) {
    return switch (kind) {
      PromptTokenBreakdownKind.prompt => l10n.promptTokenBreakdownPrompt,
      PromptTokenBreakdownKind.fixedAffixes =>
        l10n.promptTokenBreakdownFixedAffixes,
      PromptTokenBreakdownKind.qualityTags => l10n.promptsQualityTags,
      PromptTokenBreakdownKind.characters =>
        l10n.promptTokenBreakdownCharacters,
      PromptTokenBreakdownKind.negativePrompt =>
        l10n.promptTokenBreakdownNegativePrompt,
      PromptTokenBreakdownKind.ucPreset => l10n.promptsUcPreset,
      PromptTokenBreakdownKind.characterNegatives =>
        l10n.promptTokenBreakdownCharacterNegatives,
    };
  }
}

/// 快捷小按钮
class _QuickActionButton extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final String tooltip;
  final VoidCallback onTap;

  const _QuickActionButton({
    this.label,
    this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isOnElevated = AppSurfaceToneScope.isOnElevatedSurface(context);
    return AppTooltip(
      message: tooltip,
      child: AppTactileSurface(
        tier: AppTactileTier.micro,
        onTap: onTap,
        height: 28,
        constraints: const BoxConstraints(minWidth: 28),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        backgroundColor: isOnElevated
            ? colors.cardBackground
            : colors.elevatedBackground,
        hoverColor: context.isDarkMode
            ? colors.mutedBackground
            : colors.primaryTint,
        borderColor: context.surfaceBorderColor,
        hoverBorderColor: context.showSurfaceBorders
            ? colors.borderHover
            : null,
        boxShadow: context.shadowControl,
        borderRadius: BorderRadius.circular(AppRadius.smMd),
        semanticLabel: tooltip,
        semanticButton: true,
        builder: (context, isHovered) {
          final foreground = isHovered ? colors.primary : colors.textPrimary;
          return Center(
            widthFactor: 1.0,
            child: icon != null
                ? Icon(icon, size: 14, color: foreground)
                : Text(
                    label ?? '',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// 只读标签面板 (圆角内嵌柔底，与 tonal 卡片层次保持一致)
class _TagPanel extends StatelessWidget {
  final List<GrayTag> tags;
  final bool atTop;

  const _TagPanel({required this.tags, required this.atTop});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: atTop
          ? const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.sm,
              AppSpacing.sm,
              0,
            )
          : const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.mutedBackground.withValues(alpha: atTop ? 0.55 : 0.4),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < tags.length; i++) ...[
                if (i > 0) const SizedBox(height: AppSpacing.xs),
                _TagRow(tag: tags[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 单行只读标签：胶囊徽标 + 灰色文本
class _TagRow extends StatelessWidget {
  final GrayTag tag;

  const _TagRow({required this.tag});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.xxs,
            right: AppSpacing.xsSm,
          ),
          child: AppBadge(
            label: tag.label,
            variant: AppBadgeVariant.neutral,
            shape: AppBadgeShape.rounded,
            fontSize: 10,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xsSm,
              vertical: AppSpacing.xxs,
            ),
          ),
        ),
        Expanded(
          child: Text(
            tag.text,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

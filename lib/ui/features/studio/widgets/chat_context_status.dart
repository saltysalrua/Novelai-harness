import 'dart:async';

import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 请求上下文与会话用量环形胶囊；悬停查看精简摘要，点按弹出清晰分区的结构化仪表板浮层。
/// 仅接收只读展示快照，不持有 ViewModel 或操作会话记忆。
class ChatContextStatus extends StatelessWidget {
  final ChatContextUsageSnapshot usage;
  final String modelName;
  final Map<String, TokenUsage> sessionModelUsage;
  final SessionCacheHealthSnapshot? Function()? cacheHealthBuilder;
  final bool showCacheAffinityHint;
  final String? sessionUsage;
  final String Function(AppLocalizations l10n)? sessionUsageBuilder;
  final bool compact;
  final bool preferAbove;

  const ChatContextStatus({
    super.key,
    required this.usage,
    required this.modelName,
    this.sessionModelUsage = const {},
    this.cacheHealthBuilder,
    this.showCacheAffinityHint = false,
    this.sessionUsage,
    this.sessionUsageBuilder,
    this.compact = false,
    this.preferAbove = false,
  });

  Color _progressColor(BuildContext context) {
    final colors = context.colors;
    if (usage.error != null || usage.fraction >= 0.85) return colors.error;
    if (usage.fraction >= 0.7) return colors.warning;
    return colors.primary;
  }

  String _tooltipSummary(AppLocalizations l10n) {
    final percent = '${(usage.fraction * 100).round()}%';
    final firstLine =
        '${l10n.chatContextEstimate(usage.tokens, usage.window)} · $percent';
    if (usage.error != null) {
      return '$firstLine\n${usage.error}';
    }
    if (sessionModelUsage.isEmpty) return firstLine;
    var totalInput = 0;
    var totalOutput = 0;
    var grandTotal = 0;
    for (final u in sessionModelUsage.values) {
      totalInput += u.totalInput;
      totalOutput += u.output;
      grandTotal += u.total;
    }
    if (grandTotal <= 0) return firstLine;
    return '$firstLine\n${l10n.chatUsageTotalLabel} ${formatTokenCount(grandTotal)} · '
        '${l10n.chatUsageInputLabel} ${formatTokenCount(totalInput)} / '
        '${l10n.chatUsageOutputLabel} ${formatTokenCount(totalOutput)}';
  }

  void _showDetails(BuildContext context) {
    final cacheHealth = cacheHealthBuilder?.call();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final desiredMinWidth = compact
        ? (screenWidth - AppSpacing.xxl).clamp(260.0, 360.0).toDouble()
        : 320.0;

    unawaited(
      showAnchoredPopover<void>(
        context: context,
        preferAbove: preferAbove,
        minWidth: desiredMinWidth,
        maxWidth: 368,
        maxHeight: 460,
        builder: (popoverContext) => _ContextUsagePopoverBody(
          usage: usage,
          modelName: modelName,
          sessionModelUsage: sessionModelUsage,
          cacheHealth: cacheHealth,
          showCacheAffinityHint: showCacheAffinityHint,
          fallbackSessionUsage:
              sessionUsageBuilder?.call(popoverContext.l10n) ?? sessionUsage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final progressColor = _progressColor(context);
    final percentText = '${(usage.fraction * 100).round()}%';

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: _tooltipSummary(l10n),
      child: AppTactileSurface(
        key: const ValueKey('chat_context_details'),
        tier: AppTactileTier.micro,
        onTap: () => _showDetails(context),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        hoverColor: colors.mutedBackground.withValues(
          alpha: AppOpacity.mutedHover,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs,
        ),
        semanticLabel: l10n.chatContextTitle,
        semanticButton: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 20),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: AppIconSwap(
                  swapKey: usage.compacting,
                  enableBlur: false,
                  duration: AppMotionDurations.quick,
                  child: usage.compacting
                      ? Center(
                          key: const ValueKey(true),
                          child: AppMatrixDotLoader(
                            variant: AppMatrixDotVariant.orbit,
                            rounded: true,
                            dotSize: 1.8,
                            gap: 1.2,
                            baseColor: progressColor.withValues(
                              alpha: AppOpacity.borderSubtle,
                            ),
                            activeColor: progressColor,
                          ),
                        )
                      : TweenAnimationBuilder<double>(
                          key: const ValueKey(false),
                          tween: Tween<double>(
                            end: usage.fraction.clamp(0.0, 1.0),
                          ),
                          duration: AppMotion.resolveDuration(
                            context,
                            AppMotionDurations.fast,
                          ),
                          curve: AppMotionCurves.smoothOut,
                          builder: (context, animatedValue, _) =>
                              CircularProgressIndicator(
                                value: animatedValue.clamp(0.0, 1.0),
                                strokeWidth: 2.0,
                                strokeCap: StrokeCap.round,
                                backgroundColor: colors.borderDefault,
                                color: progressColor,
                              ),
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppNumberPopIn(
                value: percentText,
                enableBlur: false,
                distance: AppMotionDistances.micro,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: usage.error != null ? colors.error : colors.textMuted,
                ),
              ),
              if (usage.error != null) ...[
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.error_outline_rounded,
                  size: 12,
                  color: colors.error,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ContextUsagePopoverBody extends StatelessWidget {
  final ChatContextUsageSnapshot usage;
  final String modelName;
  final Map<String, TokenUsage> sessionModelUsage;
  final SessionCacheHealthSnapshot? cacheHealth;
  final bool showCacheAffinityHint;
  final String? fallbackSessionUsage;

  const _ContextUsagePopoverBody({
    required this.usage,
    required this.modelName,
    required this.sessionModelUsage,
    required this.cacheHealth,
    required this.showCacheAffinityHint,
    required this.fallbackSessionUsage,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final health = cacheHealth;
    final showCacheCard =
        health != null &&
        health.activeTurns > 0 &&
        health.activeHitRate != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.chatContextTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      modelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _ContextWindowCard(usage: usage),
          const SizedBox(height: AppSpacing.sm),
          _SessionUsageCard(
            sessionModelUsage: sessionModelUsage,
            fallbackText: fallbackSessionUsage,
          ),
          if (showCacheCard) ...[
            const SizedBox(height: AppSpacing.sm),
            _CacheHealthCard(
              health: health,
              showAffinityHint: showCacheAffinityHint,
            ),
          ],
        ],
      ),
    );
  }
}

class _ContextWindowCard extends StatelessWidget {
  final ChatContextUsageSnapshot usage;

  const _ContextWindowCard({required this.usage});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final fraction = usage.fraction.clamp(0.0, 1.0);
    final percent = (fraction * 100).round();
    final isDanger = usage.error != null || fraction >= 0.85;
    final isWarning = !isDanger && fraction >= 0.7;
    final barColor = isDanger
        ? colors.error
        : (isWarning ? colors.warning : colors.primary);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: AppIconLabel(
                  leading: Icon(
                    Icons.donut_large_rounded,
                    size: 13.5,
                    color: barColor,
                  ),
                  label: l10n.chatContextWindowSection,
                  gap: AppSpacing.xs,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: barColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatTokenCount(usage.tokens),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '/ ${formatTokenCount(usage.window)}',
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppProgressBar(
            value: fraction,
            height: 6,
            radius: AppRadius.pill,
            color: barColor,
            backgroundColor: colors.borderSubtle,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.smMd,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppIconLabel(
                leading: Icon(
                  Icons.sticky_note_2_outlined,
                  size: 12,
                  color: colors.textMuted,
                ),
                label: l10n.chatContextNotes(usage.noteCount),
                gap: AppSpacing.xs,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                ),
              ),
              if (usage.compacting)
                AppBadge.pill(
                  label: l10n.chatContextCompacting,
                  icon: Icons.compress_rounded,
                  variant: AppBadgeVariant.primary,
                  fontSize: 10.5,
                ),
              if (usage.error != null)
                AppBadge.pill(
                  label: l10n.chatContextFailed,
                  icon: Icons.error_outline_rounded,
                  variant: AppBadgeVariant.error,
                  fontSize: 10.5,
                ),
            ],
          ),
          if (usage.error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: AppOpacity.tintSubtle),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(
                  color: colors.error.withValues(
                    alpha: AppOpacity.borderSubtle,
                  ),
                ),
              ),
              child: SelectableText(
                usage.error!,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: colors.error,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SessionUsageCard extends StatelessWidget {
  final Map<String, TokenUsage> sessionModelUsage;
  final String? fallbackText;

  const _SessionUsageCard({
    required this.sessionModelUsage,
    required this.fallbackText,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final entries = sessionModelUsage.entries.toList()
      ..sort((a, b) => b.value.total.compareTo(a.value.total));
    final grandTotal = entries.fold<int>(0, (sum, e) => sum + e.value.total);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: AppIconLabel(
                  leading: Icon(
                    Icons.bar_chart_rounded,
                    size: 14,
                    color: colors.primary,
                  ),
                  label: l10n.chatSessionUsageTitle,
                  gap: AppSpacing.xs,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (grandTotal > 0)
                Text(
                  '${l10n.chatUsageTotalLabel} ${formatTokenCount(grandTotal)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (entries.isEmpty)
            Text(
              (fallbackText != null && fallbackText!.trim().isNotEmpty)
                  ? fallbackText!
                  : l10n.chatSessionUsageEmpty,
              style: TextStyle(
                fontSize: 12,
                color: colors.textMuted,
                height: 1.45,
              ),
            )
          else
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              _ModelUsageRow(modelKey: entries[i].key, usage: entries[i].value),
            ],
        ],
      ),
    );
  }
}

class _ModelUsageRow extends StatelessWidget {
  final String modelKey;
  final TokenUsage usage;

  const _ModelUsageRow({required this.modelKey, required this.usage});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final rate = usage.cacheHitRate;
    final hasCacheData = usage.cacheRead > 0 || usage.cacheReadReported;
    final cacheValue = hasCacheData
        ? (rate != null
              ? '${formatTokenCount(usage.cacheRead)} (${(rate * 100).toStringAsFixed(0)}%)'
              : formatTokenCount(usage.cacheRead))
        : '—';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  modelKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                formatTokenCount(usage.total),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _UsageMetricCell(
                  label: l10n.chatUsageInputLabel,
                  value: formatTokenCount(usage.totalInput),
                ),
              ),
              Expanded(
                child: _UsageMetricCell(
                  label: l10n.chatUsageOutputLabel,
                  value: formatTokenCount(usage.output),
                ),
              ),
              Expanded(
                child: _UsageMetricCell(
                  label: l10n.chatUsageCacheLabel,
                  value: cacheValue,
                  emphasize: usage.cacheRead > 0,
                ),
              ),
            ],
          ),
          if (!usage.cacheReadReported) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              usage.cacheRead > 0
                  ? l10n.cacheUsagePartial
                  : l10n.cacheUsageUnreported,
              style: TextStyle(fontSize: 10.5, color: colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _UsageMetricCell extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;

  const _UsageMetricCell({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10.5, color: colors.textMuted),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFamily: AppTheme.monoFontFamily,
            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: emphasize ? colors.success : colors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _CacheHealthCard extends StatelessWidget {
  final SessionCacheHealthSnapshot health;
  final bool showAffinityHint;

  const _CacheHealthCard({
    required this.health,
    required this.showAffinityHint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hitRate = health.activeHitRate!;
    final hitPct = (hitRate * 100).toStringAsFixed(1);
    final hitColor = hitRate >= 0.6
        ? colors.success
        : (hitRate >= 0.25 ? colors.primary : colors.warning);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: AppIconLabel(
                  leading: Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: colors.success,
                  ),
                  label: l10n.chatUsageCacheSection,
                  gap: AppSpacing.xs,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                '$hitPct%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: hitColor,
                ),
              ),
            ],
          ),
          if (health.midSessionResets > 0 ||
              (health.missCount > 0 && health.lastMissReason != null)) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Wrap(
              spacing: AppSpacing.smMd,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (health.midSessionResets > 0)
                  Text(
                    l10n.chatSessionCacheDriftCount(health.midSessionResets),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.warning,
                    ),
                  ),
                if (health.missCount > 0 && health.lastMissReason != null)
                  Text(
                    '${formatTokenCount(health.missedTokens)} · ${health.lastMissReason}',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: colors.textMuted,
                    ),
                  ),
              ],
            ),
          ],
          if (showAffinityHint && health.midSessionResets > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.chatSessionCacheAffinityHint,
              style: TextStyle(
                fontSize: 11.5,
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

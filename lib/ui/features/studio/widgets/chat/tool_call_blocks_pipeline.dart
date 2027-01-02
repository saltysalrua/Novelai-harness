part of 'tool_call_blocks.dart';

/// `run_pipeline` 专属批处理结构化视图：按步骤顺序呈现子工具名、人类可读参数、状态与分段结果
class _PipelineBatchBody extends StatelessWidget {
  final List<PipelineStepSpec> steps;
  final Map<String, dynamic> vars;
  final String? resultContent;
  final bool isError;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final Widget trailingToggle;

  const _PipelineBatchBody({
    required this.steps,
    required this.vars,
    required this.resultContent,
    required this.isError,
    required this.expandedKeys,
    required this.onToggleKey,
    required this.trailingToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final outcomes = parsePipelineReport(resultContent);
    final hasRawResult =
        resultContent != null && resultContent!.trim().isNotEmpty;
    final hasUnmatchedResult = hasRawResult && outcomes.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (vars.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _AlignedActionContent(
                      child: Text(
                        l10n.chatToolBatchVarsLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                          height: 1.4,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _ToolCompactKeyValueList(
                      toolName: 'run_pipeline',
                      arguments: vars,
                      expandedKeys: expandedKeys,
                      onToggleKey: onToggleKey,
                      keyPrefix: 'vars:',
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              trailingToggle,
            ],
          ),
          Divider(height: AppSpacing.mdLg, color: colors.borderSubtle),
        ],
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) Divider(height: AppSpacing.md, color: colors.borderSubtle),
          _PipelineStepCard(
            step: steps[i],
            outcome: outcomes[steps[i].id],
            expandedKeys: expandedKeys,
            onToggleKey: onToggleKey,
            trailingAction: vars.isEmpty && i == 0 ? trailingToggle : null,
          ),
        ],
        if (hasUnmatchedResult) ...[
          Divider(height: AppSpacing.mdLg, color: colors.borderSubtle),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _AlignedActionContent(
                  child: BoundedSelectableText(
                    text: resultContent!,
                    maxHeight: 220,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: isError ? colors.error : colors.textSecondary,
                      height: 1.45,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              SelectionContainer.disabled(
                child: MessageCopyButton(
                  text: resultContent!,
                  size: 22,
                  iconColor: colors.textMuted,
                  copyTooltip: l10n.chatCopyMessageTooltip,
                  copiedTooltip: l10n.commonCopied,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PipelineStepCard extends StatelessWidget {
  final PipelineStepSpec step;
  final PipelineStepOutcome? outcome;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final Widget? trailingAction;

  const _PipelineStepCard({
    required this.step,
    required this.outcome,
    required this.expandedKeys,
    required this.onToggleKey,
    this.trailingAction,
  });

  static const int _resultTruncateLimit = 180;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = humanizeToolName(step.toolName, l10n);
    final subtitle = extractToolStepSubtitle(step.toolName, step.args, l10n);
    final status = outcome?.status ?? PipelineStepStatus.pending;
    final outputText = outcome?.content ?? '';
    final showOutput = outputText.isNotEmpty && !outputText.startsWith('完成 (');
    final resultToggleKey = 'pipeline_out:${step.index}:${step.id}';
    final isResultExpanded = expandedKeys.contains(resultToggleKey);
    final resultLineCount = '\n'.allMatches(outputText).length + 1;
    final canTruncateResult =
        outputText.length > _resultTruncateLimit || resultLineCount > 3;
    final displayOutput = canTruncateResult && !isResultExpanded
        ? (outputText.length > _resultTruncateLimit
              ? '${outputText.substring(0, _resultTruncateLimit)}…'
              : '${outputText.split('\n').take(3).join('\n')}…')
        : outputText;

    final statusColor = switch (status) {
      PipelineStepStatus.failed => colors.error,
      PipelineStepStatus.skipped => colors.textMuted,
      PipelineStepStatus.done => colors.textMuted,
      PipelineStepStatus.pending => colors.primary,
    };

    final statusLabel = switch (status) {
      PipelineStepStatus.failed => l10n.chatToolBatchStepFailed,
      PipelineStepStatus.skipped => l10n.chatToolBatchStepSkipped,
      PipelineStepStatus.done => l10n.chatToolBatchStepDone,
      PipelineStepStatus.pending => '',
    };

    final stepTitleStyle = TextStyle(
      fontSize: 12.0,
      fontWeight: FontWeight.w500,
      color: status == PipelineStepStatus.failed
          ? colors.error
          : colors.textPrimary,
      height: 1.4,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final headerRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: status == PipelineStepStatus.failed
                ? colors.error.withValues(alpha: AppOpacity.tintMedium)
                : colors.mutedBackground,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Text(
            '${step.index + 1}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: status == PipelineStepStatus.failed
                  ? colors.error
                  : colors.textSecondary,
              height: 1.0,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xsSm),
        Expanded(
          child: AppIconLabel(
            leading: Icon(
              status == PipelineStepStatus.failed
                  ? Icons.error_outline_rounded
                  : toolSemanticIcon(step.toolName),
              size: 13.5,
              color: status == PipelineStepStatus.failed
                  ? colors.error
                  : colors.textSecondary,
            ),
            gap: AppSpacing.xs,
            label: title,
            style: stepTitleStyle,
            mainAxisSize: MainAxisSize.max,
            labelWidget: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title, style: stepTitleStyle),
                  if (subtitle.isNotEmpty) ...[
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: SizedBox(width: AppSpacing.xsSm),
                    ),
                    TextSpan(
                      text: subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        height: 1.4,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ],
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (statusLabel.isNotEmpty) ...[
          const SizedBox(width: AppSpacing.xsSm),
          Text(
            statusLabel,
            style: TextStyle(
              fontSize: 11.0,
              fontWeight: status == PipelineStepStatus.failed
                  ? FontWeight.w600
                  : FontWeight.w400,
              color: statusColor,
              height: 1.4,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trailingAction != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _AlignedActionContent(child: headerRow)),
              const SizedBox(width: AppSpacing.xs),
              trailingAction!,
            ],
          )
        else
          _AlignedActionContent(child: headerRow),
        if (step.args.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xxl,
              top: AppSpacing.xs,
            ),
            child: _ToolCompactKeyValueList(
              toolName: step.toolName,
              arguments: step.args,
              expandedKeys: expandedKeys,
              onToggleKey: onToggleKey,
              keyPrefix: 'step_${step.index}:',
            ),
          ),
        if (showOutput)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xxl,
              top: AppSpacing.xsSm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _AlignedActionContent(
                    child: SelectableText(
                      displayOutput,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        color: status == PipelineStepStatus.failed
                            ? colors.error
                            : colors.textSecondary,
                        height: 1.45,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                ),
                if (canTruncateResult) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _ToolExpandToggleButton(
                    isExpanded: isResultExpanded,
                    onPressed: () => onToggleKey(resultToggleKey),
                  ),
                ],
                const SizedBox(width: AppSpacing.xs),
                SelectionContainer.disabled(
                  child: MessageCopyButton(
                    text: outputText,
                    size: 22,
                    iconColor: colors.textMuted,
                    copyTooltip: l10n.chatCopyMessageTooltip,
                    copiedTooltip: l10n.commonCopied,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

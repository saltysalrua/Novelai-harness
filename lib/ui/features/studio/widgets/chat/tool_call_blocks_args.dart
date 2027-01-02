part of 'tool_call_blocks.dart';

/// 人类可读紧凑键值列表：自动汉化/柔化参数名、友好渲染布尔/枚举/数组与批量对象项
class _ToolCompactKeyValueList extends StatelessWidget {
  final String toolName;
  final Map<String, dynamic> arguments;
  final Set<String> expandedKeys;
  final ValueChanged<String> onToggleKey;
  final String keyPrefix;
  final bool alignFirstRowWithActionButton;
  final int depth;

  const _ToolCompactKeyValueList({
    required this.toolName,
    required this.arguments,
    required this.expandedKeys,
    required this.onToggleKey,
    this.keyPrefix = '',
    this.alignFirstRowWithActionButton = false,
    this.depth = 0,
  });

  static const int _truncateCharLimit = 160;
  static const int _maxInlineBatchObjects = 8;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isZh = l10n.localeName.startsWith('zh');
    final entries = arguments.entries.toList();

    final keyStyle = TextStyle(
      fontSize: 12.0,
      fontWeight: FontWeight.w500,
      color: colors.textMuted,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final valueStyle = TextStyle(
      fontSize: 12.0,
      color: colors.textPrimary,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.xsSm),
          _buildEntryRow(
            context,
            entry: entries[i],
            isFirstRow: i == 0,
            isZh: isZh,
            keyStyle: keyStyle,
            valueStyle: valueStyle,
          ),
        ],
      ],
    );
  }

  Widget _buildEntryRow(
    BuildContext context, {
    required MapEntry<String, dynamic> entry,
    required bool isFirstRow,
    required bool isZh,
    required TextStyle keyStyle,
    required TextStyle valueStyle,
  }) {
    final displayKey = humanizeToolArgKey(
      entry.key,
      isZh: isZh,
      toolName: toolName,
    );
    final value = entry.value;
    final toggleKey = '$keyPrefix${entry.key}';

    final isScalar =
        value == null || value is String || value is num || value is bool;

    final Widget row;
    if (isScalar) {
      final formatted = humanizeToolScalarValue(entry.key, value, isZh: isZh);
      final lineCount = '\n'.allMatches(formatted).length + 1;
      final canTruncate =
          formatted.length > _truncateCharLimit || lineCount > 3;
      final isExpanded = expandedKeys.contains(toggleKey);
      final displayValue = canTruncate && !isExpanded
          ? (formatted.length > _truncateCharLimit
                ? '${formatted.substring(0, _truncateCharLimit)}…'
                : '${formatted.split('\n').take(3).join('\n')}…')
          : formatted;

      row = Row(
        crossAxisAlignment: canTruncate
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.baseline,
        textBaseline: canTruncate ? null : TextBaseline.alphabetic,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, maxWidth: 108),
            child: Text(
              displayKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: keyStyle,
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Expanded(child: SelectableText(displayValue, style: valueStyle)),
          if (canTruncate) ...[
            const SizedBox(width: AppSpacing.xs),
            _ToolExpandToggleButton(
              isExpanded: isExpanded,
              onPressed: () => onToggleKey(toggleKey),
            ),
          ],
        ],
      );
    } else {
      row = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, maxWidth: 108),
            child: Text(
              displayKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: keyStyle,
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Expanded(
            child: _buildStructuredValue(
              context,
              entryKey: entry.key,
              toggleKey: toggleKey,
              value: value,
              isZh: isZh,
              valueStyle: valueStyle,
            ),
          ),
        ],
      );
    }

    if (isFirstRow && alignFirstRowWithActionButton) {
      return _AlignedActionContent(child: row);
    }
    return row;
  }

  Widget _buildStructuredValue(
    BuildContext context, {
    required String entryKey,
    required String toggleKey,
    required Object? value,
    required bool isZh,
    required TextStyle valueStyle,
  }) {
    final colors = context.colors;

    // 1. 标量列表（如 skill_names / queries / tags / urls / ids）-> 紧凑轻胶囊
    if (value is List<Object?> && isScalarList(value)) {
      if (value.isEmpty) {
        return Text(
          isZh ? '无' : 'None',
          style: valueStyle.copyWith(color: colors.textMuted),
        );
      }
      return Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final item in value)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xsSm,
                vertical: AppSpacing.xxs,
              ),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: SelectableText(
                humanizeToolScalarValue(entryKey, item, isZh: isZh),
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.textPrimary,
                  height: 1.35,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
        ],
      );
    }

    // 2. 对象列表（如 characters / annotations / updates / entries / questions）-> 紧凑编号子项
    if (value is List<Object?> && isObjectList(value) && depth < 2) {
      final isExpanded = expandedKeys.contains(toggleKey);
      final visibleCount = !isExpanded && value.length > _maxInlineBatchObjects
          ? _maxInlineBatchObjects
          : value.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < visibleCount; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xsSm,
              ),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(
                  alpha: AppOpacity.disabled,
                ),
                borderRadius: BorderRadius.circular(AppRadius.smMd),
                border: Border.all(
                  color: colors.borderSubtle.withValues(
                    alpha: AppOpacity.mutedHoverStrong,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${i + 1}',
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w600,
                      color: colors.textMuted,
                      height: 1.45,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _ToolCompactKeyValueList(
                      toolName: toolName,
                      arguments: toSafeStringMap(value[i]),
                      expandedKeys: expandedKeys,
                      onToggleKey: onToggleKey,
                      keyPrefix: '$toggleKey[$i]:',
                      depth: depth + 1,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (value.length > _maxInlineBatchObjects)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                children: [
                  if (!isExpanded)
                    Text(
                      '+${value.length - _maxInlineBatchObjects} …',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  if (!isExpanded) const SizedBox(width: AppSpacing.xs),
                  _ToolExpandToggleButton(
                    isExpanded: isExpanded,
                    onPressed: () => onToggleKey(toggleKey),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    // 3. 嵌套普通对象（如 favorite_resolution / params / filter）-> 递归人类可读键值
    if (value is Map<Object?, Object?> && depth < 2) {
      final safeMap = toSafeStringMap(value);
      if (safeMap.isEmpty) {
        return Text(
          isZh ? '无' : 'None',
          style: valueStyle.copyWith(color: colors.textMuted),
        );
      }
      return _ToolCompactKeyValueList(
        toolName: toolName,
        arguments: safeMap,
        expandedKeys: expandedKeys,
        onToggleKey: onToggleKey,
        keyPrefix: '$toggleKey.',
        depth: depth + 1,
      );
    }

    // 4. 兜底格式化
    String formatted;
    try {
      formatted = const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      formatted = value.toString();
    }
    final isExpanded = expandedKeys.contains(toggleKey);
    final canTruncate = formatted.length > _truncateCharLimit;
    final display = canTruncate && !isExpanded
        ? '${formatted.substring(0, _truncateCharLimit)}…'
        : formatted;
    final selectable = SelectableText(
      display,
      style: TextStyle(
        fontSize: 11.5,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
        color: colors.textPrimary,
        height: 1.45,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
    if (!canTruncate) return selectable;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: selectable),
        const SizedBox(width: AppSpacing.xs),
        _ToolExpandToggleButton(
          isExpanded: isExpanded,
          onPressed: () => onToggleKey(toggleKey),
        ),
      ],
    );
  }
}

class _ToolExpandToggleButton extends StatelessWidget {
  final bool isExpanded;
  final VoidCallback onPressed;

  const _ToolExpandToggleButton({
    required this.isExpanded,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final tooltip = isExpanded
        ? (l10n?.chatToolCollapseValue ?? 'Collapse')
        : (l10n?.chatToolExpandValue ?? 'Expand');
    return SelectionContainer.disabled(
      child: AppIconButton(
        icon: isExpanded
            ? Icons.expand_less_rounded
            : Icons.expand_more_rounded,
        tooltip: tooltip,
        size: 22,
        iconSize: 13.5,
        radius: AppRadius.sm,
        variant: AppIconButtonVariant.ghost,
        iconColor: colors.textMuted,
        onPressed: onPressed,
      ),
    );
  }
}

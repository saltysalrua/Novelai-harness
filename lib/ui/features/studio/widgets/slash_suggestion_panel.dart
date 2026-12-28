import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_panel.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';

/// 一条斜杠指令补全建议
class SlashSuggestion {
  /// 选中后写入输入框的补全文本 (如 "/nai" 或技能 ID)
  final String completion;

  /// 列表中展示的主标题
  final String title;

  /// 列表中展示的说明文字
  final String description;

  const SlashSuggestion({
    required this.completion,
    required this.title,
    required this.description,
  });
}

/// 根据输入框文本计算补全建议 (纯函数，便于单元测试):
/// - 文本以 "/" 开头且尚无空格: 按前缀匹配指令名
/// - "/skill" 或 "/preset" 后的第一个参数: 按前缀匹配技能 ID/名称或预设
/// - 其余情况返回空列表
///
/// 传 [l10n] 时指令名补全的标题/说明本地化；技能与预设的说明属
/// 数据域文本原样透传。缺省 l10n 回退中文数据域文案。
List<SlashSuggestion> buildSlashSuggestions({
  required String text,
  required List<Skill> skills,
  required List<AgentPreset> presets,
  AppLocalizations? l10n,
}) {
  if (!text.startsWith('/')) return const [];

  final spaceIdx = text.indexOf(' ');
  if (spaceIdx == -1) {
    // 指令名补全
    final query = text.substring(1).toLowerCase();
    return kSlashCommands
        .where((c) => c.name.substring(1).startsWith(query))
        .map(
          (c) => SlashSuggestion(
            completion: c.name,
            title: l10n != null
                ? c.localizedDisplayTitle(l10n)
                : c.displayTitle,
            description: l10n != null
                ? slashCommandDescriptionOf(l10n, c)
                : c.description,
          ),
        )
        .toList();
  }

  // 参数补全: 仅支持 /skill 与 /preset 的第一个参数
  final cmd = text.substring(0, spaceIdx).toLowerCase();
  final args = text.substring(spaceIdx + 1);
  if (args.contains(' ')) return const [];
  final query = args.toLowerCase();

  switch (cmd) {
    case '/skill':
      return skills
          .where(
            (s) =>
                s.id.toLowerCase().startsWith(query) ||
                s.name.toLowerCase().startsWith(query),
          )
          .map(
            (s) => SlashSuggestion(
              completion: s.id,
              title: s.name == s.id ? s.id : '${s.name} (${s.id})',
              description: s.description,
            ),
          )
          .toList();
    case '/preset':
      return presets
          .where(
            (p) =>
                p.id.toLowerCase().startsWith(query) ||
                p.name.toLowerCase().startsWith(query),
          )
          .map(
            (p) => SlashSuggestion(
              completion: p.id,
              title: p.name,
              description: p.description,
            ),
          )
          .toList();
  }
  return const [];
}

/// 悬浮在输入框上方的补全列表面板
class SlashSuggestionPanel extends StatelessWidget {
  final List<SlashSuggestion> suggestions;
  final int selectedIndex;

  /// 点击某条建议
  final ValueChanged<int> onSelected;

  /// 鼠标悬停某条建议 (用于同步高亮，不抢键盘焦点)
  final ValueChanged<int>? onHovered;

  const SlashSuggestionPanel({
    super.key,
    required this.suggestions,
    required this.selectedIndex,
    required this.onSelected,
    this.onHovered,
  });

  static const double rowHeight = 34.0;
  static const int maxVisibleRows = 6;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppAutocompletePanel<SlashSuggestion>(
      items: suggestions,
      selectedIndex: selectedIndex,
      maxHeight: rowHeight * maxVisibleRows,
      padding: const EdgeInsets.all(AppSpacing.xs),
      onSelect: (item) => onSelected(suggestions.indexOf(item)),
      onHover: onHovered,
      itemBuilder: (context, suggestion, index, isSelected) {
        return Container(
          height: rowHeight,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
          decoration: BoxDecoration(
            color: isSelected ? colors.primaryTint : null,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  suggestion.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    color: isSelected ? colors.primary : colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 4,
                child: Text(
                  suggestion.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

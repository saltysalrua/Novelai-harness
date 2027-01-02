import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';

const String _kAllSlashCategorySentinel = '__all__';

/// 斜杠补全建议的条目类型
enum SlashSuggestionKind {
  command,
  skill,
  model,
  thinking,
  preset,
  session,
  size,
  upscaleMode,
  naiFlag,
}

/// 一条斜杠指令或二级参数的补全建议
class SlashSuggestion {
  /// 选中后用于补全或执行的规范值（如 `/model`、技能 ID、`providerId/modelId`、`portrait`）
  final String completion;

  /// 列表中展示的主标题（如 `/skill` 或模型名称）
  final String title;

  /// 列表中右侧弱化展示的简短标签（如 `加载技能`、`832×1216`、供应商名）
  final String description;

  /// 可选长说明（仅作数据透传，如技能芯片悬浮提示）
  final String? detail;

  /// 语义图标
  final IconData icon;

  /// 条目类型
  final SlashSuggestionKind kind;

  /// 点击或回车时是否进入二级选择列表（右侧展示 `›`）
  final bool isDrillDown;

  /// 是否为当前生效项或已挂载技能（右侧展示 `✓`）
  final bool isActive;

  /// 点击或回车时是否直接触发执行（而非仅回填文本）
  final bool executesImmediately;

  /// 关联的父指令名（二级项用，如 `/skill`、`/model`）
  final String? commandName;

  /// 可选结构化载荷 ID（如技能 ID、预设 ID、`providerId`）
  final String? payloadId;

  /// 可选附加模型 ID（`/model` 二级项用）
  final String? secondaryPayloadId;

  const SlashSuggestion({
    required this.completion,
    required this.title,
    this.description = '',
    this.detail,
    required this.icon,
    this.kind = SlashSuggestionKind.command,
    this.isDrillDown = false,
    this.isActive = false,
    this.executesImmediately = false,
    this.commandName,
    this.payloadId,
    this.secondaryPayloadId,
  });
}

/// 为每条内置斜杠指令返回克制统一的轮廓图标
IconData slashCommandIconOf(String commandName) => switch (commandName) {
  '/skill' => Icons.extension_outlined,
  '/model' => Icons.layers_outlined,
  '/think' => Icons.bolt_rounded,
  '/preset' => Icons.tune_rounded,
  '/sys' => Icons.terminal_rounded,
  '/note' => Icons.sticky_note_2_outlined,
  '/new' => Icons.maps_ugc_rounded,
  '/undo' => Icons.undo_rounded,
  '/retry' => Icons.refresh_rounded,
  '/compact' => Icons.compress_rounded,
  '/rewind' => Icons.history_rounded,
  '/session' => Icons.chat_bubble_outline_rounded,
  '/sessions' => Icons.forum_outlined,
  '/rename' => Icons.edit_outlined,
  '/export' => Icons.archive_outlined,
  '/nai' => Icons.brush_outlined,
  '/size' => Icons.aspect_ratio_rounded,
  '/upscale' => Icons.hd_outlined,
  '/params' => Icons.display_settings_rounded,
  '/account' => Icons.account_balance_wallet_outlined,
  '/help' => Icons.help_outline_rounded,
  _ => Icons.terminal_rounded,
};

/// 根据指令名、别名、中英文关键词与说明计算匹配分（-1 表示不命中，分值越小越靠前）
int _scoreCommandMatch(
  SlashCommandDef cmd,
  String query,
  AppLocalizations? l10n,
) {
  if (query.isEmpty) return 0;
  final nameBody = cmd.name.substring(1).toLowerCase();
  if (nameBody == query) return 0;
  if (nameBody.startsWith(query)) return 1;
  for (final alias in cmd.aliases) {
    final aliasBody = alias.substring(1).toLowerCase();
    if (aliasBody == query) return 2;
    if (aliasBody.startsWith(query)) return 3;
  }
  if (nameBody.contains(query)) return 4;
  for (final kw in cmd.keywords) {
    final lower = kw.toLowerCase();
    if (lower == query) return 5;
    if (lower.startsWith(query)) return 6;
    if (lower.contains(query)) return 7;
  }
  final desc =
      (l10n != null ? slashCommandDescriptionOf(l10n, cmd) : cmd.description)
          .toLowerCase();
  if (desc.contains(query)) return 8;
  return -1;
}

/// 根据输入框文本或当前钻入的父指令计算补全建议（纯函数，便于单元测试）。
List<SlashSuggestion> buildSlashSuggestions({
  required String text,
  required List<Skill> skills,
  required List<AgentPreset> presets,
  List<SessionInfo> sessions = const [],
  String? currentSessionId,
  Set<String> referencedSessionIds = const {},
  List<LlmProviderConfig> llmProviders = const [],
  String? activeProviderId,
  String? activeModelId,
  ThinkingEffort? currentThinkingEffort,
  String? activePresetId,
  int? currentWidth,
  int? currentHeight,
  bool supportsRtxUpscale = false,
  Set<String> stagedSkillIds = const {},
  SlashCommandCategory? categoryFilter,
  String? expandedCommand,
  bool forceShowAllCommands = false,
  AppLocalizations? l10n,
}) {
  if (expandedCommand != null) {
    final normalizedParent = expandedCommand.toLowerCase();
    var argQuery = '';
    if (text.startsWith('/')) {
      final parsed = parseSlashCommandInput(text);
      if (parsed != null && parsed.command.name == normalizedParent) {
        if (parsed.rawArgs.contains(RegExp(r'[\s\u3000]'))) return const [];
        argQuery = parsed.rawArgs.toLowerCase();
      }
    }
    return _buildSubcommandSuggestions(
      cmd: normalizedParent,
      query: argQuery,
      skills: skills,
      presets: presets,
      sessions: sessions,
      currentSessionId: currentSessionId,
      referencedSessionIds: referencedSessionIds,
      llmProviders: llmProviders,
      activeProviderId: activeProviderId,
      activeModelId: activeModelId,
      currentThinkingEffort: currentThinkingEffort,
      activePresetId: activePresetId,
      currentWidth: currentWidth,
      currentHeight: currentHeight,
      supportsRtxUpscale: supportsRtxUpscale,
      stagedSkillIds: stagedSkillIds,
      l10n: l10n,
    );
  }

  if (!text.startsWith('/')) {
    if (!forceShowAllCommands) return const [];
    return _buildTopLevelCommands(
      query: '',
      categoryFilter: categoryFilter,
      supportsRtxUpscale: supportsRtxUpscale,
      l10n: l10n,
    );
  }

  final wsMatch = RegExp(r'[\s\u3000]').firstMatch(text);
  if (wsMatch == null) {
    final query = text.substring(1).toLowerCase();
    return _buildTopLevelCommands(
      query: query,
      categoryFilter: query.isEmpty ? categoryFilter : null,
      supportsRtxUpscale: supportsRtxUpscale,
      l10n: l10n,
    );
  }

  final rawCmd = text.substring(0, wsMatch.start);
  final def = findSlashCommand(rawCmd);
  if (def == null) return const [];

  final afterCmd = text.substring(wsMatch.end);
  if (afterCmd.contains('\n')) return const [];

  if (def.name == '/nai') {
    final trimmedLeft = afterCmd.trimLeft();
    final lastTokenMatch = RegExp(
      r'(?:^|\s)(--[a-zA-Z-]*)$',
    ).firstMatch(trimmedLeft);
    if (lastTokenMatch == null) return const [];
    final flagQuery = lastTokenMatch.group(1)!.toLowerCase();
    return _buildNaiFlagSuggestions(flagQuery, l10n: l10n);
  }

  if (afterCmd.contains(RegExp(r'[\s\u3000]'))) return const [];
  final argQuery = afterCmd.toLowerCase();

  return _buildSubcommandSuggestions(
    cmd: def.name,
    query: argQuery,
    skills: skills,
    presets: presets,
    sessions: sessions,
    currentSessionId: currentSessionId,
    referencedSessionIds: referencedSessionIds,
    llmProviders: llmProviders,
    activeProviderId: activeProviderId,
    activeModelId: activeModelId,
    currentThinkingEffort: currentThinkingEffort,
    activePresetId: activePresetId,
    currentWidth: currentWidth,
    currentHeight: currentHeight,
    supportsRtxUpscale: supportsRtxUpscale,
    stagedSkillIds: stagedSkillIds,
    l10n: l10n,
  );
}

List<SlashSuggestion> _buildTopLevelCommands({
  required String query,
  required SlashCommandCategory? categoryFilter,
  required bool supportsRtxUpscale,
  AppLocalizations? l10n,
}) {
  final scored = <({SlashCommandDef cmd, int score})>[];
  for (final cmd in kSlashCommands) {
    if (categoryFilter != null && cmd.category != categoryFilter) continue;
    final score = _scoreCommandMatch(cmd, query, l10n);
    if (score >= 0) {
      scored.add((cmd: cmd, score: score));
    }
  }
  if (query.isNotEmpty) {
    scored.sort((a, b) => a.score.compareTo(b.score));
  }

  return [
    for (final entry in scored)
      _toCommandSuggestion(
        entry.cmd,
        supportsRtxUpscale: supportsRtxUpscale,
        l10n: l10n,
      ),
  ];
}

SlashSuggestion _toCommandSuggestion(
  SlashCommandDef c, {
  required bool supportsRtxUpscale,
  AppLocalizations? l10n,
}) {
  final effectiveDrillDown =
      c.behavior == SlashCommandBehavior.picker ||
      (c.name == '/upscale' && supportsRtxUpscale);
  final effectiveInstant =
      c.behavior == SlashCommandBehavior.instant && !effectiveDrillDown;
  final desc = l10n != null
      ? slashCommandDescriptionOf(l10n, c)
      : c.description;

  return SlashSuggestion(
    completion: c.name,
    title: c.name,
    description: desc,
    icon: slashCommandIconOf(c.name),
    kind: SlashSuggestionKind.command,
    isDrillDown: effectiveDrillDown,
    executesImmediately: effectiveInstant,
    commandName: c.name,
  );
}

List<SlashSuggestion> _buildSubcommandSuggestions({
  required String cmd,
  required String query,
  required List<Skill> skills,
  required List<AgentPreset> presets,
  required List<SessionInfo> sessions,
  String? currentSessionId,
  required Set<String> referencedSessionIds,
  required List<LlmProviderConfig> llmProviders,
  String? activeProviderId,
  String? activeModelId,
  ThinkingEffort? currentThinkingEffort,
  String? activePresetId,
  int? currentWidth,
  int? currentHeight,
  required bool supportsRtxUpscale,
  required Set<String> stagedSkillIds,
  AppLocalizations? l10n,
}) {
  switch (cmd) {
    case '/skill':
      return skills
          .where(
            (s) =>
                query.isEmpty ||
                s.id.toLowerCase().contains(query) ||
                s.name.toLowerCase().contains(query) ||
                s.description.toLowerCase().contains(query),
          )
          .map(
            (s) => SlashSuggestion(
              completion: s.id,
              title: s.name,
              description: s.category.trim(),
              detail: s.description,
              icon: Icons.extension_outlined,
              kind: SlashSuggestionKind.skill,
              isActive: stagedSkillIds.contains(s.id),
              executesImmediately: true,
              commandName: '/skill',
              payloadId: s.id,
            ),
          )
          .toList();

    case '/preset':
      return presets
          .where(
            (p) =>
                query.isEmpty ||
                p.id.toLowerCase().contains(query) ||
                p.name.toLowerCase().contains(query) ||
                p.description.toLowerCase().contains(query),
          )
          .map(
            (p) => SlashSuggestion(
              completion: p.id,
              title: p.name,
              icon: Icons.tune_rounded,
              kind: SlashSuggestionKind.preset,
              isActive: activePresetId != null && p.id == activePresetId,
              executesImmediately: true,
              commandName: '/preset',
              payloadId: p.id,
            ),
          )
          .toList();

    case '/model':
      final out = <SlashSuggestion>[];
      for (final provider in llmProviders) {
        for (final model in provider.models) {
          final matchHit =
              query.isEmpty ||
              model.id.toLowerCase().contains(query) ||
              model.name.toLowerCase().contains(query) ||
              provider.name.toLowerCase().contains(query) ||
              provider.id.toLowerCase().contains(query);
          if (!matchHit) continue;
          final isCurrent =
              provider.id == activeProviderId && model.id == activeModelId;
          out.add(
            SlashSuggestion(
              completion: '${provider.id}/${model.id}',
              title: model.name,
              description: provider.name,
              icon: Icons.layers_outlined,
              kind: SlashSuggestionKind.model,
              isActive: isCurrent,
              executesImmediately: true,
              commandName: '/model',
              payloadId: provider.id,
              secondaryPayloadId: model.id,
            ),
          );
        }
      }
      return out;

    case '/think':
      LlmModelConfig? activeModel;
      for (final provider in llmProviders) {
        if (provider.id == activeProviderId) {
          for (final model in provider.models) {
            if (model.id == activeModelId) {
              activeModel = model;
              break;
            }
          }
        }
      }
      final levels =
          activeModel?.availableThinkingLevels ?? const <ThinkingEffort>[];
      return levels
          .where((effort) {
            if (query.isEmpty) return true;
            final label = l10n != null
                ? thinkingEffortLabelOf(l10n, effort).toLowerCase()
                : effort.id;
            return effort.id.contains(query) ||
                label.contains(query) ||
                (effort == ThinkingEffort.none && 'off'.startsWith(query));
          })
          .map((effort) {
            final label = l10n != null
                ? thinkingEffortLabelOf(l10n, effort)
                : effort.id;
            return SlashSuggestion(
              completion: effort.id,
              title: label,
              description: effort.id,
              icon: Icons.bolt_rounded,
              kind: SlashSuggestionKind.thinking,
              isActive: currentThinkingEffort == effort,
              executesImmediately: true,
              commandName: '/think',
              payloadId: effort.id,
            );
          })
          .toList();

    case '/session':
      return sessions
          .where((s) {
            if (currentSessionId != null && s.id == currentSessionId) {
              return false;
            }
            if (query.isEmpty) return true;
            return s.title.toLowerCase().contains(query) ||
                s.id.toLowerCase().contains(query) ||
                s.preview.toLowerCase().contains(query);
          })
          .take(24)
          .map(
            (s) => SlashSuggestion(
              completion: s.id,
              title: s.title,
              description: l10n != null
                  ? l10n.slashSessionMsgCount(s.messageCount)
                  : '${s.messageCount} 条',
              detail: '${s.messageCount}',
              icon: Icons.chat_bubble_outline_rounded,
              kind: SlashSuggestionKind.session,
              isActive: referencedSessionIds.contains(s.id),
              executesImmediately: true,
              commandName: '/session',
              payloadId: s.id,
            ),
          )
          .toList();

    case '/size':
      return kSlashSizePresets
          .where((preset) {
            if (query.isEmpty) return true;
            final label = l10n != null
                ? slashSizePresetLabelOf(l10n, preset).toLowerCase()
                : preset.label.toLowerCase();
            return preset.id.contains(query) ||
                label.contains(query) ||
                preset.dimensionLabel.contains(query) ||
                preset.aliases.any((a) => a.toLowerCase().contains(query));
          })
          .map((preset) {
            final label = l10n != null
                ? slashSizePresetLabelOf(l10n, preset)
                : preset.label;
            final isCurrent =
                currentWidth == preset.width && currentHeight == preset.height;
            final freeTag = preset.opusFree
                ? ' · ${l10n?.slashSizeFreeBadge ?? 'Opus 免费'}'
                : '';
            return SlashSuggestion(
              completion: preset.id,
              title: label,
              description: '${preset.dimensionLabel}$freeTag',
              icon: Icons.aspect_ratio_rounded,
              kind: SlashSuggestionKind.size,
              isActive: isCurrent,
              executesImmediately: true,
              commandName: '/size',
              payloadId: preset.id,
            );
          })
          .toList();

    case '/upscale':
      final items = <SlashSuggestion>[
        SlashSuggestion(
          completion: 'nai',
          title: l10n?.slashUpscaleNaiLabel ?? '官方超分',
          description: 'NovelAI',
          icon: Icons.hd_outlined,
          kind: SlashSuggestionKind.upscaleMode,
          executesImmediately: true,
          commandName: '/upscale',
          payloadId: 'nai',
        ),
        if (supportsRtxUpscale)
          SlashSuggestion(
            completion: 'rtx',
            title: l10n?.slashUpscaleRtxLabel ?? 'RTX 本地放大',
            description: '0 Anlas',
            icon: Icons.memory_rounded,
            kind: SlashSuggestionKind.upscaleMode,
            executesImmediately: true,
            commandName: '/upscale',
            payloadId: 'rtx',
          ),
      ];
      return items
          .where(
            (item) =>
                query.isEmpty ||
                item.completion.contains(query) ||
                item.title.toLowerCase().contains(query),
          )
          .toList();

    default:
      return const [];
  }
}

List<SlashSuggestion> _buildNaiFlagSuggestions(
  String flagQuery, {
  AppLocalizations? l10n,
}) {
  return kSlashSizePresets.where((p) => p.flag.startsWith(flagQuery)).map((p) {
    final label = l10n != null ? slashSizePresetLabelOf(l10n, p) : p.label;
    return SlashSuggestion(
      completion: p.flag,
      title: p.flag,
      description: '$label · ${p.dimensionLabel}',
      icon: Icons.aspect_ratio_rounded,
      kind: SlashSuggestionKind.naiFlag,
      commandName: '/nai',
      payloadId: p.flag,
    );
  }).toList();
}

/// 悬浮在 Agent 输入框上方的斜杠指令面板：
/// 与 `CharacterMentionPanel` 及 `_ModelThinkingPickerSheet` 保持统一极简单行语言
/// （36px 单行、裸图标无方块底、无冗余括号说明、键盘自动滚入视野）。
class SlashSuggestionPanel extends StatefulWidget {
  final List<SlashSuggestion> suggestions;
  final int selectedIndex;
  final SlashCommandCategory? activeCategory;
  final bool showCategoryBar;
  final String? expandedCommand;
  final ValueChanged<SlashCommandCategory?>? onCategoryChanged;
  final VoidCallback? onBack;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onHovered;

  const SlashSuggestionPanel({
    super.key,
    required this.suggestions,
    required this.selectedIndex,
    required this.onSelected,
    this.onHovered,
    this.activeCategory,
    this.showCategoryBar = false,
    this.expandedCommand,
    this.onCategoryChanged,
    this.onBack,
  });

  static const double rowHeight = 36.0;
  static const int maxVisibleRows = 7;

  @override
  State<SlashSuggestionPanel> createState() => _SlashSuggestionPanelState();
}

class _SlashSuggestionPanelState extends State<SlashSuggestionPanel> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant SlashSuggestionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandedCommand != widget.expandedCommand &&
        _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    } else if (oldWidget.selectedIndex != widget.selectedIndex &&
        widget.selectedIndex >= 0 &&
        _scrollController.hasClients) {
      final targetY = widget.selectedIndex * SlashSuggestionPanel.rowHeight;
      final viewport = _scrollController.position.viewportDimension;
      final offset = _scrollController.offset;
      if (targetY < offset) {
        _scrollController.jumpTo(targetY);
      } else if (targetY + SlashSuggestionPanel.rowHeight > offset + viewport) {
        _scrollController.jumpTo(
          (targetY + SlashSuggestionPanel.rowHeight - viewport).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final hasHeader =
        widget.expandedCommand != null ||
        (widget.showCategoryBar && widget.onCategoryChanged != null);

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderDefault),
          boxShadow: context.shadowElevated,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.smMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasHeader) ...[
                if (widget.expandedCommand != null)
                  _buildDrillDownHeader(context, widget.expandedCommand!)
                else
                  _buildCategoryBar(context),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (widget.suggestions.isEmpty)
                AppEmptyState(
                  isCompact: true,
                  icon: Icons.terminal_rounded,
                  title: l10n?.slashPanelEmpty ?? '无匹配指令',
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight:
                        SlashSuggestionPanel.rowHeight *
                        SlashSuggestionPanel.maxVisibleRows,
                  ),
                  child: AppScrollFadeEdge(
                    scrimColor: colors.cardBackground,
                    child: AppPopoverListView(
                      controller: _scrollController,
                      padding: EdgeInsets.zero,
                      itemExtent: SlashSuggestionPanel.rowHeight,
                      itemCount: widget.suggestions.length,
                      itemBuilder: (context, index) {
                        final suggestion = widget.suggestions[index];
                        return _SlashSuggestionRow(
                          suggestion: suggestion,
                          isSelected: index == widget.selectedIndex,
                          onHover: () => widget.onHovered?.call(index),
                          onTap: () => widget.onSelected(index),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDrillDownHeader(BuildContext context, String commandName) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    return Row(
      children: [
        if (widget.onBack != null) ...[
          AppTactileSurface(
            tier: AppTactileTier.micro,
            onTap: widget.onBack,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            hoverColor: colors.mutedBackground.withValues(
              alpha: AppOpacity.mutedHover,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            semanticLabel: l10n?.commonBack ?? '返回',
            semanticButton: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.arrow_back_rounded,
                  size: 14,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  l10n?.commonBack ?? '返回',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: Text(
            commandName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              color: colors.textPrimary,
            ),
          ),
        ),
        Text(
          '${widget.suggestions.length}',
          style: TextStyle(fontSize: 11.5, color: colors.textMuted),
        ),
      ],
    );
  }

  Widget _buildCategoryBar(BuildContext context) {
    final l10n = context.maybeL10n;
    final selected = widget.activeCategory?.name ?? _kAllSlashCategorySentinel;

    return AppSegmentedPillBar<String>(
      scrollable: true,
      variant: AppPillVariant.soft,
      spacing: AppSpacing.xs,
      itemPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xs,
      ),
      selectedValue: selected,
      onValueChanged: (val) {
        if (val == _kAllSlashCategorySentinel) {
          widget.onCategoryChanged?.call(null);
        } else {
          final matched = SlashCommandCategory.values.firstWhere(
            (c) => c.name == val,
          );
          widget.onCategoryChanged?.call(matched);
        }
      },
      items: [
        AppSegmentedItem<String>(
          value: _kAllSlashCategorySentinel,
          label: l10n?.commonAll ?? '全部',
        ),
        for (final cat in SlashCommandCategory.values)
          AppSegmentedItem<String>(
            value: cat.name,
            label: l10n != null
                ? slashCommandCategoryLabelOf(l10n, cat)
                : switch (cat) {
                    SlashCommandCategory.agent => '智能体',
                    SlashCommandCategory.session => '对话',
                    SlashCommandCategory.studio => '绘图',
                  },
          ),
      ],
    );
  }
}

class _SlashSuggestionRow extends StatelessWidget {
  final SlashSuggestion suggestion;
  final bool isSelected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  const _SlashSuggestionRow({
    required this.suggestion,
    required this.isSelected,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = isSelected || suggestion.isActive;
    final isMonospaceTitle =
        suggestion.kind == SlashSuggestionKind.command ||
        suggestion.kind == SlashSuggestionKind.naiFlag;

    return MouseRegion(
      onEnter: (_) => onHover(),
      child: AppTactileSurface(
        tier: AppTactileTier.row,
        onTap: onTap,
        height: SlashSuggestionPanel.rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
        borderRadius: BorderRadius.circular(AppRadius.md),
        backgroundColor: isSelected
            ? colors.primaryTint
            : (suggestion.isActive
                  ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
                  : null),
        hoverColor: isSelected
            ? colors.primaryTint
            : colors.mutedBackground.withValues(alpha: AppOpacity.mutedHover),
        semanticLabel: suggestion.title,
        semanticSelected: suggestion.isActive,
        child: Row(
          children: [
            Icon(
              suggestion.icon,
              size: 15,
              color: active ? colors.primary : colors.textMuted,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                suggestion.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  fontFamily: isMonospaceTitle ? AppTheme.monoFontFamily : null,
                  fontFamilyFallback: isMonospaceTitle
                      ? AppTheme.monoFontFamilyFallback
                      : null,
                  color: active ? colors.primary : colors.textPrimary,
                ),
              ),
            ),
            if (suggestion.description.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                flex: 0,
                child: Text(
                  suggestion.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
              ),
            ],
            if (suggestion.isActive) ...[
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.check_rounded, size: 15, color: colors.primary),
            ] else if (suggestion.isDrillDown) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: active ? colors.primary : colors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

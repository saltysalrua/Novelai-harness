import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';

/// 待整理区后台整理实时日志面板（监听独立 inboxOrganizerNotifier，不引发全局重建）
///
/// 视觉语言与 Agent 对话卡片保持一致：
/// 顶部矩阵点动效 + 呼吸扫光状态栏；正文按时间线轨道呈现系统节点、可折叠思考/工具详情与柔和错误卡片。
class PromptInboxOrganizerLogPanel extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback onClose;

  const PromptInboxOrganizerLogPanel({
    super.key,
    required this.viewModel,
    required this.onClose,
  });

  @override
  State<PromptInboxOrganizerLogPanel> createState() =>
      _PromptInboxOrganizerLogPanelState();
}

class _PromptInboxOrganizerLogPanelState
    extends State<PromptInboxOrganizerLogPanel> {
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  bool _followBottom = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    if (pos.extentAfter > 36) {
      _followBottom = false;
    } else if (pos.extentAfter <= 12) {
      _followBottom = true;
    }
  }

  void _scrollToBottomIfNeeded() {
    if (!_followBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_followBottom || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.inboxOrganizer.isOrganizing;
        final logs = vm.inboxOrganizer.logs;
        final liveThoughts = vm.inboxOrganizer.liveThoughts;
        final liveContent = vm.inboxOrganizer.liveContent;
        final status = vm.inboxOrganizer.status ?? l10n.libraryInboxLogsTitle;
        final modelLabel = vm.inboxOrganizer.modelLabel;

        if (running) {
          _scrollToBottomIfNeeded();
        }

        final panelRadius = BorderRadius.circular(AppRadius.lg);
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: panelRadius,
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: panelRadius,
            border: Border.all(
              color: running
                  ? colors.primary.withValues(alpha: 0.35)
                  : colors.borderSubtle,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部状态栏（统一 Agent 卡片矩阵点动效 + 轻盈幽灵图标操作）
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  border: Border(
                    bottom: BorderSide(color: colors.borderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: Center(
                        child: running
                            ? AppMatrixDotLoader(
                                variant: AppMatrixDotVariant.orbit,
                                rounded: true,
                                dotSize: 1.9,
                                gap: 1.4,
                                baseColor: colors.primary.withValues(
                                  alpha: 0.25,
                                ),
                                activeColor: colors.primary,
                              )
                            : Icon(
                                Icons.notes_rounded,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final statusWidget = running
                              ? AppShimmerText(
                                  text: status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  baseColor: colors.textSecondary,
                                  highlightColor: colors.textPrimary,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textPrimary,
                                  ),
                                )
                              : Text(
                                  status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                );
                          final hasModel =
                              modelLabel != null && modelLabel.isNotEmpty;
                          if (!hasModel) {
                            return statusWidget;
                          }
                          if (constraints.maxWidth < 280) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                statusWidget,
                                const SizedBox(height: 1),
                                Text(
                                  modelLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.2,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Flexible(child: statusWidget),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.mutedBackground,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    modelLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (running) ...[
                      const SizedBox(width: 8),
                      AppActionButton(
                        icon: Icons.stop_rounded,
                        label: l10n.libraryInboxStopOrganizing,
                        variant: AppActionButtonVariant.danger,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        onPressed: () => vm.inboxOrganizer.abort(),
                      ),
                    ] else if (logs.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      AppIconButton(
                        icon: Icons.delete_sweep_outlined,
                        size: 28,
                        iconSize: 16,
                        radius: AppRadius.pill,
                        variant: AppIconButtonVariant.ghost,
                        tooltip: l10n.libraryInboxClearLogs,
                        onPressed: vm.inboxOrganizer.clearLogs,
                      ),
                    ],
                    const SizedBox(width: 2),
                    AppIconButton(
                      key: const Key('inbox_organizer_panel_collapse_button'),
                      icon: Icons.keyboard_arrow_up_rounded,
                      size: 28,
                      iconSize: 18,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.ghost,
                      tooltip: l10n.libraryInboxHideLogs,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),

              // 日志正文区（统一 Agent 时间线风格）
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 92,
                  maxHeight: 260,
                ),
                child:
                    logs.isEmpty && liveThoughts.isEmpty && liveContent.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            l10n.libraryInboxLogsEmpty,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: SelectionArea(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final entry in logs)
                                _OrganizerLogItem(entry: entry),
                              if (liveThoughts.isNotEmpty)
                                _OrganizerLogItem(
                                  entry: InboxOrganizerLogEntry(
                                    timestamp: DateTime.now(),
                                    kind: InboxOrganizerLogKind.thought,
                                    text: liveThoughts,
                                  ),
                                  isLive: true,
                                ),
                              if (liveContent.isNotEmpty)
                                _OrganizerLogItem(
                                  entry: InboxOrganizerLogEntry(
                                    timestamp: DateTime.now(),
                                    kind: InboxOrganizerLogKind.content,
                                    text: liveContent,
                                  ),
                                  isLive: true,
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OrganizerLogItem extends StatelessWidget {
  final InboxOrganizerLogEntry entry;
  final bool isLive;

  const _OrganizerLogItem({required this.entry, this.isLive = false});

  static const double _trackWidth = 18.0;
  static const double _trackGap = 8.0;
  static const double _contentIndent = _trackWidth + _trackGap;

  static String _singleLinePreview(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned;
  }

  static String _prettyBodyText(String raw) {
    final trimmed = raw.trim();
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        final decoded = jsonDecode(trimmed);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {}
    }
    return trimmed;
  }

  static IconData _toolIcon(String? title) {
    final name = title?.trim() ?? '';
    return switch (name) {
      'prompt_library' => Icons.auto_stories_outlined,
      'generate_library_preview' => Icons.auto_awesome_outlined,
      _ => Icons.build_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final timeStr = DateFormat('HH:mm:ss').format(entry.timestamp.toLocal());

    return switch (entry.kind) {
      InboxOrganizerLogKind.error => _buildErrorCard(context, timeStr),
      InboxOrganizerLogKind.thought => _buildThoughtRow(context, timeStr),
      InboxOrganizerLogKind.toolCall => _buildCollapsibleStep(
        context,
        icon: _toolIcon(entry.title),
        iconColor: colors.textSecondary,
        title: entry.title?.isNotEmpty == true ? entry.title! : '调用工具',
        titleColor: colors.textPrimary.withValues(alpha: 0.88),
        summary: _singleLinePreview(entry.text),
        summaryColor: colors.textMuted,
        bodyText: _prettyBodyText(entry.text),
        bodyColor: colors.textSecondary,
        monoBody: true,
        timeStr: timeStr,
      ),
      InboxOrganizerLogKind.toolResult => _buildCollapsibleStep(
        context,
        icon: entry.isError
            ? Icons.error_outline_rounded
            : Icons.check_circle_outline_rounded,
        iconColor: entry.isError ? colors.error : colors.success,
        title: entry.title?.isNotEmpty == true ? entry.title! : '工具结果',
        titleColor: entry.isError
            ? colors.error
            : colors.textPrimary.withValues(alpha: 0.85),
        summary: _singleLinePreview(entry.text),
        summaryColor: entry.isError
            ? colors.error.withValues(alpha: 0.85)
            : colors.textMuted,
        bodyText: entry.text.trim(),
        bodyColor: entry.isError ? colors.error : colors.textSecondary,
        monoBody: false,
        timeStr: timeStr,
      ),
      InboxOrganizerLogKind.content => _buildContentBlock(context, timeStr),
      InboxOrganizerLogKind.system => _buildSystemRow(context, timeStr),
    };
  }

  Widget _buildErrorCard(BuildContext context, String timeStr) {
    final colors = context.colors;
    final title = entry.title?.isNotEmpty == true ? entry.title! : '整理出错';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.error.withValues(alpha: 0.28)),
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
                      Icons.error_outline_rounded,
                      size: 14,
                      color: colors.error,
                    ),
                    label: title,
                    gap: 5,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.error,
                    ),
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            BoundedSelectableText(
              text: entry.text,
              maxHeight: 160,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThoughtRow(BuildContext context, String timeStr) {
    final colors = context.colors;
    final preview = _singleLinePreview(entry.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: CollapsibleTile(
        margin: EdgeInsets.zero,
        borderRadius: AppRadius.sm,
        inlineChevron: true,
        rotateChevronRightToDown: true,
        isExpanded: isLive ? true : null,
        headerPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 3),
        bodyPadding: const EdgeInsets.fromLTRB(_contentIndent, 4, 4, 2),
        header: Row(
          children: [
            SizedBox(
              width: _trackWidth,
              height: 18,
              child: Center(
                child: Icon(
                  Icons.psychology_alt_outlined,
                  size: 14,
                  color: colors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: _trackGap),
            Text(
              isLive ? '正在思考' : '思考过程',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.textSecondary,
              ),
            ),
            if (!isLive && preview.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ),
            ] else
              const Spacer(),
            const SizedBox(width: 8),
            Text(
              timeStr,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: colors.textMuted.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
        bodyBuilder: (context) => Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: colors.borderDefault, width: 2),
            ),
          ),
          child: BoundedSelectableText(
            text: entry.text.trim(),
            maxHeight: 160,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: colors.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsibleStep(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required Color titleColor,
    required String summary,
    required Color summaryColor,
    required String bodyText,
    required Color bodyColor,
    required bool monoBody,
    required String timeStr,
  }) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: CollapsibleTile(
        margin: EdgeInsets.zero,
        borderRadius: AppRadius.sm,
        inlineChevron: true,
        rotateChevronRightToDown: true,
        headerPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 3),
        bodyPadding: const EdgeInsets.fromLTRB(_contentIndent, 4, 4, 4),
        header: Row(
          children: [
            SizedBox(
              width: _trackWidth,
              height: 18,
              child: Center(child: Icon(icon, size: 14, color: iconColor)),
            ),
            const SizedBox(width: _trackGap),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: titleColor,
                ),
              ),
            ),
            if (summary.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: summaryColor),
                ),
              ),
            ] else
              const Spacer(),
            const SizedBox(width: 8),
            Text(
              timeStr,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: colors.textMuted.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
        bodyBuilder: (context) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.elevatedBackground.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: BoundedSelectableText(
            text: bodyText,
            maxHeight: 180,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: monoBody ? 'monospace' : null,
              fontFamilyFallback: const [AppTheme.fontFamily],
              color: bodyColor,
              height: 1.45,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContentBlock(BuildContext context, String timeStr) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: colors.elevatedBackground.withValues(alpha: 0.65),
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
                      Icons.auto_awesome_outlined,
                      size: 13.5,
                      color: colors.primary,
                    ),
                    label: isLive ? '正在汇总' : '整理汇报',
                    gap: 5,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    color: colors.textMuted.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              entry.text.trim(),
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSystemRow(BuildContext context, String timeStr) {
    final colors = context.colors;
    final hasTitle = entry.title != null && entry.title!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _trackWidth,
            height: 18,
            child: Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.textMuted.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: _trackGap),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (hasTitle)
                    TextSpan(
                      text: '${entry.title!} · ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  TextSpan(
                    text: entry.text,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            timeStr,
            style: TextStyle(
              fontSize: 10.5,
              fontFamily: 'monospace',
              color: colors.textMuted.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }
}

/// 待整理区后台整理配置弹窗（模型选择 + 分离后自动重跑预览图开关）
class PromptInboxOrganizerSettingsDialog extends StatefulWidget {
  final StudioViewModel viewModel;

  const PromptInboxOrganizerSettingsDialog({
    super.key,
    required this.viewModel,
  });

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      builder: (ctx) =>
          PromptInboxOrganizerSettingsDialog(viewModel: viewModel),
    );
  }

  @override
  State<PromptInboxOrganizerSettingsDialog> createState() =>
      _PromptInboxOrganizerSettingsDialogState();
}

class _PromptInboxOrganizerSettingsDialogState
    extends State<PromptInboxOrganizerSettingsDialog> {
  late String _providerId;
  late String _modelId;
  late String _thinkingEffort;
  late bool _autoRerunPreview;
  late Set<String> _excludedCategories;
  late String _presetId;
  late final TextEditingController _customInstructionsController;
  Timer? _instructionsSaveTimer;

  @override
  void initState() {
    super.initState();
    _providerId = widget.viewModel.inboxOrganizer.providerId;
    _modelId = widget.viewModel.inboxOrganizer.modelId;
    _thinkingEffort = widget.viewModel.inboxOrganizer.thinkingEffort;
    _autoRerunPreview = widget.viewModel.inboxOrganizer.autoRerunPreview;
    _excludedCategories = widget.viewModel.inboxOrganizer.excludedCategories
        .toSet();
    _presetId = widget.viewModel.inboxOrganizer.presetId;
    _customInstructionsController = TextEditingController(
      text: widget.viewModel.inboxOrganizer.customInstructions,
    );
  }

  @override
  void dispose() {
    if (_instructionsSaveTimer != null) {
      _instructionsSaveTimer!.cancel();
      _instructionsSaveTimer = null;
      unawaited(_persist());
    }
    _customInstructionsController.dispose();
    super.dispose();
  }

  LlmModelConfig? _resolveEffectiveModel(List<LlmProviderConfig> providers) {
    if (_providerId.isNotEmpty && _modelId.isNotEmpty) {
      final matchedProvider = providers
          .where((p) => p.id == _providerId)
          .firstOrNull;
      final matchedModel = matchedProvider?.models
          .where((m) => m.id == _modelId)
          .firstOrNull;
      if (matchedModel != null) return matchedModel;
    }
    return widget.viewModel.config.activeLlmProvider.activeModel;
  }

  Future<void> _persist() async {
    await widget.viewModel.inboxOrganizer.updateSettings(
      providerId: _providerId,
      modelId: _modelId,
      thinkingEffort: _thinkingEffort,
      autoRerunPreview: _autoRerunPreview,
      excludedCategories: _excludedCategories.toList(growable: false),
      presetId: _presetId,
      customInstructions: _customInstructionsController.text.trim(),
    );
  }

  void _scheduleInstructionsPersist() {
    _instructionsSaveTimer?.cancel();
    _instructionsSaveTimer = Timer(const Duration(milliseconds: 300), () {
      _instructionsSaveTimer = null;
      if (mounted) unawaited(_persist());
    });
  }

  void _toggleCategory(String category) {
    final next = Set<String>.from(_excludedCategories);
    if (next.contains(category)) {
      next.remove(category);
    } else {
      final remaining = PromptComboCategories.defaults
          .where((c) => !next.contains(c) && c != category)
          .length;
      if (remaining == 0) {
        showAppToast(
          context,
          message: context.l10n.libraryInboxOrganizerAtLeastOneCategory,
          tone: AppToastTone.warning,
        );
        return;
      }
      next.add(category);
    }
    setState(() => _excludedCategories = next);
    _persist();
  }

  Widget _buildResponsiveDropdownRow({
    required String label,
    required TextStyle labelStyle,
    required Widget Function(bool isNarrow) dropdownBuilder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 340;
        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: labelStyle),
              const SizedBox(height: 6),
              dropdownBuilder(true),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: Text(label, style: labelStyle)),
            const SizedBox(width: 10),
            dropdownBuilder(false),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final providers = widget.viewModel.config.llmProviders;
    final presets = widget.viewModel.config.presets;
    final selectedProvider = providers
        .where((p) => p.id == _providerId)
        .firstOrNull;
    final models = selectedProvider?.models ?? const <LlmModelConfig>[];
    final effectiveModel = _resolveEffectiveModel(providers);
    final thinkingLevels =
        effectiveModel?.availableThinkingLevels ?? const <ThinkingEffort>[];
    final validThinkingEffortId =
        thinkingLevels.any((level) => level.id == _thinkingEffort)
        ? _thinkingEffort
        : '';
    final defaultEffortLabel =
        effectiveModel != null && effectiveModel.supportsThinking
        ? '${l10n.libraryInboxOrganizerThinkingEffortDefault} (${thinkingEffortLabelOf(l10n, effectiveModel.defaultThinkingEffort)})'
        : l10n.libraryInboxOrganizerThinkingEffortDefault;
    final validPresetId = presets.any((p) => p.id == _presetId)
        ? _presetId
        : '';

    return AppDialogScaffold(
      title: l10n.libraryInboxOrganizerSettings,
      width: 480,
      minimalChrome: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSoftContainer(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildResponsiveDropdownRow(
                    label: l10n.libraryInboxOrganizerProviderTitle,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                      value: selectedProvider?.id ?? '',
                      items: ['', ...providers.map((p) => p.id)],
                      labelOf: (id) => id.isEmpty
                          ? l10n.settingsFollowMainModel
                          : providers.firstWhere((p) => p.id == id).name,
                      variant: AppDropdownVariant.compact,
                      width: isNarrow ? null : 190,
                      isExpanded: isNarrow,
                      onChanged: (id) {
                        setState(() {
                          _providerId = id;
                          _modelId = '';
                          _thinkingEffort = '';
                        });
                        _persist();
                      },
                    ),
                  ),
                  if (selectedProvider != null) ...[
                    const SizedBox(height: 10),
                    _buildResponsiveDropdownRow(
                      label: l10n.libraryInboxOrganizerModelTitle,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                      dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                        value: models.any((m) => m.id == _modelId)
                            ? _modelId
                            : '',
                        items: ['', ...models.map((m) => m.id)],
                        labelOf: (id) => id.isEmpty
                            ? l10n.settingsFollowMainModel
                            : models.firstWhere((m) => m.id == id).name,
                        variant: AppDropdownVariant.compact,
                        width: isNarrow ? null : 190,
                        isExpanded: isNarrow,
                        onChanged: (id) {
                          setState(() {
                            _modelId = id;
                            final nextModel = _resolveEffectiveModel(providers);
                            if (nextModel == null ||
                                !nextModel.availableThinkingLevels.any(
                                  (e) => e.id == _thinkingEffort,
                                )) {
                              _thinkingEffort = '';
                            }
                          });
                          _persist();
                        },
                      ),
                    ),
                  ],
                  if (thinkingLevels.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildResponsiveDropdownRow(
                      label: l10n.libraryInboxOrganizerThinkingEffortTitle,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                      dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                        key: const Key(
                          'inbox_organizer_thinking_effort_dropdown',
                        ),
                        value: validThinkingEffortId,
                        items: ['', ...thinkingLevels.map((e) => e.id)],
                        labelOf: (id) => id.isEmpty
                            ? defaultEffortLabel
                            : thinkingEffortLabelOf(
                                l10n,
                                ThinkingEffort.fromId(id),
                              ),
                        variant: AppDropdownVariant.compact,
                        width: isNarrow ? null : 190,
                        isExpanded: isNarrow,
                        onChanged: (id) {
                          setState(() => _thinkingEffort = id);
                          _persist();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SettingsSoftContainer(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.libraryInboxOrganizerAutoRerunTitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          l10n.libraryInboxOrganizerAutoRerunSubtitle,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppSwitch(
                    key: const Key('inbox_auto_rerun_preview_switch'),
                    value: _autoRerunPreview,
                    onChanged: (v) {
                      setState(() => _autoRerunPreview = v);
                      _persist();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SettingsSoftContainer(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.libraryInboxOrganizerCategoriesTitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    l10n.libraryInboxOrganizerCategoriesHint,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  PromptOrganizerCategorySelector(
                    excludedCategories: _excludedCategories,
                    onToggleCategory: _toggleCategory,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SettingsSoftContainer(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildResponsiveDropdownRow(
                    label: l10n.libraryInboxOrganizerPresetTitle,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                      value: validPresetId,
                      items: ['', ...presets.map((p) => p.id)],
                      labelOf: (id) => id.isEmpty
                          ? l10n.libraryInboxOrganizerPresetDefault
                          : presets
                                .firstWhere(
                                  (p) => p.id == id,
                                  orElse: () => AgentPreset(
                                    id: id,
                                    name: id,
                                    description: '',
                                    systemPrompt: '',
                                  ),
                                )
                                .name,
                      variant: AppDropdownVariant.compact,
                      width: isNarrow ? null : 190,
                      isExpanded: isNarrow,
                      onChanged: (id) {
                        setState(() => _presetId = id);
                        _persist();
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.libraryInboxOrganizerCustomInstructionsTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('inbox_organizer_custom_instructions_field'),
                    controller: _customInstructionsController,
                    minLines: 2,
                    maxLines: 5,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.textPrimary,
                    ),
                    decoration: settingsSoftInputDecoration(
                      context,
                      hintText:
                          l10n.libraryInboxOrganizerCustomInstructionsHint,
                      contentPadding: const EdgeInsets.all(10),
                    ),
                    onChanged: (_) => _scheduleInstructionsPersist(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.close,
          variant: AppActionButtonVariant.outlined,
          onPressed: () {
            _instructionsSaveTimer?.cancel();
            _instructionsSaveTimer = null;
            unawaited(_persist());
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}

/// 允许后台整理助手拆分的分类多选胶囊（纯参数驱动，供词库弹窗与默认设置页共用）
class PromptOrganizerCategorySelector extends StatelessWidget {
  final Set<String> excludedCategories;
  final ValueChanged<String> onToggleCategory;

  const PromptOrganizerCategorySelector({
    super.key,
    required this.excludedCategories,
    required this.onToggleCategory,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final category in PromptComboCategories.defaults)
          Builder(
            builder: (context) {
              final allowed = !excludedCategories.contains(category);
              final label = comboCategoryLabelOf(l10n, category);
              return InkWell(
                key: Key('inbox_organizer_cat_$category'),
                onTap: () => onToggleCategory(category),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: allowed
                        ? colors.primaryTint.withValues(alpha: 0.7)
                        : colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: allowed
                          ? colors.primary.withValues(alpha: 0.55)
                          : colors.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        allowed ? Icons.check_rounded : Icons.block_rounded,
                        size: 13,
                        color: allowed ? colors.primary : colors.textMuted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: allowed
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: allowed ? colors.primary : colors.textMuted,
                          decoration: allowed
                              ? null
                              : TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

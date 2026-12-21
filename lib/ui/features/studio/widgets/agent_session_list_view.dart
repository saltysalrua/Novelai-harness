import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/context_menu.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 会话列表扁平化渲染条目：时间分组标题 / 会话项
sealed class _SessionListEntry {
  const _SessionListEntry();
}

final class _SessionGroupHeader extends _SessionListEntry {
  final String label;
  final bool isFirst;

  const _SessionGroupHeader({required this.label, required this.isFirst});
}

final class _SessionItemEntry extends _SessionListEntry {
  final SessionInfo session;

  const _SessionItemEntry(this.session);
}

enum _SessionTimeBucket { today, yesterday, last7Days, earlier }

enum _SessionFilterKind { all, empty, today, last7Days, earlier, model }

@immutable
class _SessionFilter {
  final _SessionFilterKind kind;
  final String? modelId;

  const _SessionFilter.all() : kind = _SessionFilterKind.all, modelId = null;
  const _SessionFilter.empty()
    : kind = _SessionFilterKind.empty,
      modelId = null;
  const _SessionFilter.today()
    : kind = _SessionFilterKind.today,
      modelId = null;
  const _SessionFilter.last7Days()
    : kind = _SessionFilterKind.last7Days,
      modelId = null;
  const _SessionFilter.earlier()
    : kind = _SessionFilterKind.earlier,
      modelId = null;
  const _SessionFilter.model(this.modelId) : kind = _SessionFilterKind.model;

  @override
  bool operator ==(Object other) =>
      other is _SessionFilter && other.kind == kind && other.modelId == modelId;

  @override
  int get hashCode => Object.hash(kind, modelId);
}

class _SessionFilterOption {
  final _SessionFilter filter;
  final String label;
  final int count;

  const _SessionFilterOption({
    required this.filter,
    required this.label,
    required this.count,
  });
}

/// Agent 会话管理视图 (桌面端无缝面板 + 移动端 3-Shape 毛玻璃全出血布局)
///
/// 特性：
/// - 实时订阅 `viewModel.chat`，独立挂载亦保持列表与当前会话同步
/// - 按时间自然分组 (今天 / 昨天 / 近 7 天 / 更早) 与智能摘要去重
/// - 支持按空会话、时间范围与模型快速筛选，并与批量全选/反选联动（支持跨筛选累积选择）
/// - 移动端全出血表面 + 顶部渐变遮罩 + 毛玻璃悬浮胶囊控件 + 底部 SafeArea 避让
class AgentSessionListView extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback onBack;

  /// 移动端/窄屏全出血毛玻璃形态
  final bool compact;

  const AgentSessionListView({
    super.key,
    required this.viewModel,
    required this.onBack,
    this.compact = false,
  });

  @override
  State<AgentSessionListView> createState() => _AgentSessionListViewState();
}

class _AgentSessionListViewState extends State<AgentSessionListView> {
  final TextEditingController _searchController = TextEditingController();
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  String _searchQuery = '';
  _SessionFilter _activeFilter = const _SessionFilter.all();
  bool _selecting = false;
  bool _busy = false;
  bool _showBusyVisual = false;
  Timer? _busyVisualTimer;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    widget.viewModel.chat.refreshSessions();
  }

  @override
  void dispose() {
    _busyVisualTimer?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final next = _searchController.text.trim().toLowerCase();
    if (next == _searchQuery) return;
    setState(() => _searchQuery = next);
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  void _invertFilteredSelection(List<SessionInfo> filtered) {
    if (_busy || filtered.isEmpty) return;
    setState(() {
      for (final s in filtered) {
        if (!_selectedIds.add(s.id)) {
          _selectedIds.remove(s.id);
        }
      }
    });
  }

  void _enterBatchWith(String id) {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      _selectedIds
        ..clear()
        ..add(id);
    });
  }

  void _toggleSelecting() {
    if (_busy) return;
    setState(() {
      _selecting = !_selecting;
      _selectedIds.clear();
    });
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _busyVisualTimer?.cancel();
    // 延迟展示加载条与禁用灰态：本地快速切换会话 (<160ms) 零灰闪、零布局跳动
    _busyVisualTimer = Timer(const Duration(milliseconds: 160), () {
      if (mounted && _busy && !_showBusyVisual) {
        setState(() => _showBusyVisual = true);
      }
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          message: '$error',
          tone: AppToastTone.error,
          enableBlur: false,
        );
      }
    } finally {
      _busyVisualTimer?.cancel();
      _busyVisualTimer = null;
      _busy = false;
      if (mounted && _showBusyVisual) {
        setState(() => _showBusyVisual = false);
      }
    }
  }

  Future<void> _createNewSession() => _runAction(() async {
    await widget.viewModel.chat.createNewSession();
    if (mounted) widget.onBack();
  });

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.sessionDeleteTitle,
      message: l10n.sessionDeleteBatchConfirm(ids.length),
      confirmLabel: l10n.sessionDeleteConfirmButton,
      cancelLabel: l10n.sessionCancel,
      isDestructive: true,
    );
    if (!mounted || confirmed != true) return;
    await _runAction(() async {
      await widget.viewModel.chat.deleteSessions(ids);
      if (mounted) {
        setState(() {
          _selectedIds.removeAll(ids);
          if (_selectedIds.isEmpty) _selecting = false;
        });
      }
    });
  }

  Future<void> _showRenameDialog(SessionInfo session) async {
    final l10n = context.l10n;
    final newName = await showAppPromptDialog(
      context,
      title: l10n.sessionRenameTitle,
      initialValue: session.title,
      hintText: l10n.sessionRenameHint,
      icon: Icons.edit_outlined,
      confirmLabel: l10n.sessionSave,
      cancelLabel: l10n.sessionCancel,
    );
    if (mounted && newName != null && newName.trim().isNotEmpty) {
      await _runAction(
        () => widget.viewModel.chat.renameSession(session.id, newName.trim()),
      );
    }
  }

  Future<void> _showDeleteConfirmDialog(SessionInfo session) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.sessionDeleteTitle,
      message: l10n.sessionDeleteConfirm(session.title),
      confirmLabel: l10n.sessionDeleteConfirmButton,
      cancelLabel: l10n.sessionCancel,
      isDestructive: true,
    );
    if (mounted && confirmed == true) {
      await _runAction(() => widget.viewModel.chat.deleteSession(session.id));
    }
  }

  void _showSessionContextMenu(
    BuildContext anchorContext,
    SessionInfo session,
    Offset position,
  ) {
    final l10n = context.l10n;
    showStudioContextMenu(
      anchorContext,
      position: position,
      actions: [
        ContextMenuItem(
          icon: Icons.edit_outlined,
          label: l10n.sessionRenameAction,
          onTap: _busy ? null : () => _showRenameDialog(session),
        ),
        ContextMenuItem(
          icon: Icons.delete_outline_rounded,
          label: l10n.sessionDeleteAction,
          isDestructive: true,
          onTap: _busy ? null : () => _showDeleteConfirmDialog(session),
        ),
      ],
    );
  }

  static _SessionTimeBucket _bucketFor(DateTime dt, DateTime todayStart) {
    final local = dt.toLocal();
    if (!local.isBefore(todayStart)) return _SessionTimeBucket.today;
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    if (!local.isBefore(yesterdayStart)) return _SessionTimeBucket.yesterday;
    final weekStart = todayStart.subtract(const Duration(days: 6));
    if (!local.isBefore(weekStart)) return _SessionTimeBucket.last7Days;
    return _SessionTimeBucket.earlier;
  }

  static bool _matchesFilter(
    SessionInfo session,
    _SessionFilter filter,
    DateTime todayStart,
  ) {
    return switch (filter.kind) {
      _SessionFilterKind.all => true,
      _SessionFilterKind.empty => session.messageCount == 0,
      _SessionFilterKind.today =>
        _bucketFor(session.lastModified, todayStart) ==
            _SessionTimeBucket.today,
      _SessionFilterKind.last7Days => switch (_bucketFor(
        session.lastModified,
        todayStart,
      )) {
        _SessionTimeBucket.today ||
        _SessionTimeBucket.yesterday ||
        _SessionTimeBucket.last7Days => true,
        _SessionTimeBucket.earlier => false,
      },
      _SessionFilterKind.earlier =>
        _bucketFor(session.lastModified, todayStart) ==
            _SessionTimeBucket.earlier,
      _SessionFilterKind.model =>
        (session.modelId?.trim() ?? '') == (filter.modelId ?? ''),
    };
  }

  List<_SessionFilterOption> _buildFilterOptions(
    List<SessionInfo> allSessions,
    AppLocalizations l10n,
    DateTime todayStart,
  ) {
    if (allSessions.isEmpty) return const [];

    var emptyCount = 0;
    var todayCount = 0;
    var last7Count = 0;
    var earlierCount = 0;
    final modelCounts = <String, int>{};

    for (final s in allSessions) {
      if (s.messageCount == 0) emptyCount++;
      switch (_bucketFor(s.lastModified, todayStart)) {
        case _SessionTimeBucket.today:
          todayCount++;
          last7Count++;
        case _SessionTimeBucket.yesterday:
        case _SessionTimeBucket.last7Days:
          last7Count++;
        case _SessionTimeBucket.earlier:
          earlierCount++;
      }
      final m = s.modelId?.trim() ?? '';
      if (m.isNotEmpty) {
        modelCounts[m] = (modelCounts[m] ?? 0) + 1;
      }
    }

    final options = <_SessionFilterOption>[
      _SessionFilterOption(
        filter: const _SessionFilter.all(),
        label: l10n.sessionFilterAll,
        count: allSessions.length,
      ),
    ];

    void addIfUseful(_SessionFilter filter, String label, int count) {
      if ((count > 0 && count < allSessions.length) ||
          _activeFilter == filter) {
        options.add(
          _SessionFilterOption(filter: filter, label: label, count: count),
        );
      }
    }

    addIfUseful(
      const _SessionFilter.empty(),
      l10n.sessionFilterEmpty,
      emptyCount,
    );
    addIfUseful(
      const _SessionFilter.today(),
      l10n.sessionGroupToday,
      todayCount,
    );
    if (last7Count > todayCount) {
      addIfUseful(
        const _SessionFilter.last7Days(),
        l10n.sessionGroupLast7Days,
        last7Count,
      );
    }
    addIfUseful(
      const _SessionFilter.earlier(),
      l10n.sessionGroupEarlier,
      earlierCount,
    );

    if (modelCounts.length >= 2) {
      final sortedModels = modelCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final entry in sortedModels.take(6)) {
        final filter = _SessionFilter.model(entry.key);
        options.add(
          _SessionFilterOption(
            filter: filter,
            label: entry.key,
            count: entry.value,
          ),
        );
      }
    } else if (_activeFilter.kind == _SessionFilterKind.model &&
        _activeFilter.modelId != null) {
      options.add(
        _SessionFilterOption(
          filter: _activeFilter,
          label: _activeFilter.modelId!,
          count: modelCounts[_activeFilter.modelId!] ?? 0,
        ),
      );
    }

    // 只有「全部」且无任何可用细分条件时隐藏筛选条，避免无效占位
    if (options.length <= 1) return const [];
    return options;
  }

  List<SessionInfo> _filterSessions(
    List<SessionInfo> allSessions,
    DateTime todayStart,
  ) {
    final hasFilter = _activeFilter.kind != _SessionFilterKind.all;
    final hasQuery = _searchQuery.isNotEmpty;
    if (!hasFilter && !hasQuery) return allSessions;

    return allSessions
        .where((s) {
          if (hasFilter && !_matchesFilter(s, _activeFilter, todayStart)) {
            return false;
          }
          if (!hasQuery) return true;
          return s.title.toLowerCase().contains(_searchQuery) ||
              s.preview.toLowerCase().contains(_searchQuery) ||
              (s.modelId?.toLowerCase().contains(_searchQuery) ?? false);
        })
        .toList(growable: false);
  }

  static String _bucketLabel(
    AppLocalizations l10n,
    _SessionTimeBucket bucket,
  ) => switch (bucket) {
    _SessionTimeBucket.today => l10n.sessionGroupToday,
    _SessionTimeBucket.yesterday => l10n.sessionGroupYesterday,
    _SessionTimeBucket.last7Days => l10n.sessionGroupLast7Days,
    _SessionTimeBucket.earlier => l10n.sessionGroupEarlier,
  };

  List<_SessionListEntry> _buildGroupedEntries(
    List<SessionInfo> sessions,
    AppLocalizations l10n,
    DateTime todayStart,
  ) {
    if (sessions.isEmpty) return const [];
    final entries = <_SessionListEntry>[];
    _SessionTimeBucket? lastBucket;

    for (final session in sessions) {
      final bucket = _bucketFor(session.lastModified, todayStart);
      if (bucket != lastBucket) {
        entries.add(
          _SessionGroupHeader(
            label: _bucketLabel(l10n, bucket),
            isFirst: lastBucket == null,
          ),
        );
        lastBucket = bucket;
      }
      entries.add(_SessionItemEntry(session));
    }
    return entries;
  }

  String _formatDateTime(DateTime dt, AppLocalizations l10n) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final isToday =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    final hhmm = '${two(local.hour)}:${two(local.minute)}';
    if (isToday) return hhmm;
    return l10n.sessionDateFormat(local.month, local.day, hhmm);
  }

  static bool _isRedundantPreview(String title, String preview) {
    if (preview.isEmpty) return true;
    final normalizedTitle = title.trim();
    if (normalizedTitle == preview) return true;
    if (normalizedTitle.endsWith('...') || normalizedTitle.endsWith('…')) {
      final stem = normalizedTitle
          .replaceFirst(RegExp(r'(\.\.\.|…)$'), '')
          .trim();
      if (stem.length >= 6 &&
          preview.startsWith(stem) &&
          preview.length <= stem.length + 4) {
        return true;
      }
    }
    return false;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    final editingText =
        primary?.context?.findAncestorStateOfType<EditableTextState>() != null;
    if (editingText) {
      primary!.unfocus();
      return KeyEventResult.handled;
    }
    if (_selecting) {
      setState(() {
        _selecting = false;
        _selectedIds.clear();
      });
      return KeyEventResult.handled;
    }
    if (!_busy) widget.onBack();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel.chat,
      builder: (context, _) {
        final l10n = context.l10n;
        final now = DateTime.now();
        final todayStart = DateTime(now.year, now.month, now.day);
        final sessions = widget.viewModel.chat.sessions;
        final filterOptions = _buildFilterOptions(sessions, l10n, todayStart);
        final filtered = _filterSessions(sessions, todayStart);
        final currentId = widget.viewModel.chat.currentSessionId;
        _selectedIds.retainAll(sessions.map((s) => s.id));

        return Focus(
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: widget.compact
              ? _buildCompactLayout(
                  context,
                  sessions: sessions,
                  filtered: filtered,
                  filterOptions: filterOptions,
                  currentId: currentId,
                  todayStart: todayStart,
                )
              : _buildDesktopLayout(
                  context,
                  sessions: sessions,
                  filtered: filtered,
                  filterOptions: filterOptions,
                  currentId: currentId,
                  todayStart: todayStart,
                ),
        );
      },
    );
  }

  /// 移动端全出血 3-Shape 毛玻璃舞台：
  /// 列表通顶通底，顶部柔和渐变遮罩托起 L2 正圆返回键、无底标题、胶囊操作组、
  /// 悬浮药丸搜索栏、条件筛选胶囊条与无硬影裁切的柔底批量条。
  Widget _buildCompactLayout(
    BuildContext context, {
    required List<SessionInfo> sessions,
    required List<SessionInfo> filtered,
    required List<_SessionFilterOption> filterOptions,
    required String? currentId,
    required DateTime todayStart,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hasFilters = filterOptions.isNotEmpty;
    final topReserve =
        mediaPadding.top +
        106.0 +
        (hasFilters ? 38.0 : 0.0) +
        (_selecting ? 48.0 : 0.0) +
        (_showBusyVisual ? 6.0 : 0.0);
    final bottomReserve = mediaPadding.bottom + (keyboardVisible ? 16.0 : 24.0);

    return ColoredBox(
      color: colors.cardBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _buildSessionBody(
              context,
              sessions: sessions,
              filtered: filtered,
              currentId: currentId,
              todayStart: todayStart,
              listPadding: EdgeInsets.fromLTRB(
                14,
                topReserve,
                14,
                bottomReserve,
              ),
              emptyTopInset: topReserve,
            ),
          ),

          // 顶部柔和渐隐遮罩：滚过头部的会话卡片平滑淡出，零硬边界
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topReserve + 8,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.84, 1.0],
                    colors: [
                      colors.cardBackground,
                      colors.cardBackground.withValues(alpha: 0.94),
                      colors.cardBackground.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 顶部无底悬浮毛玻璃导航 + 搜索栏 + 筛选条 + 批量选择条
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        AppIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: l10n.sessionBackTooltip,
                          size: 36,
                          iconSize: 18,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.glass,
                          onPressed: _showBusyVisual ? null : widget.onBack,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  l10n.sessionTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              if (sessions.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                AppBadge.pill(
                                  label: '${sessions.length}',
                                  variant: AppBadgeVariant.neutral,
                                  fontSize: 10.5,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (sessions.isNotEmpty) ...[
                          AppIconButton(
                            icon: _selecting
                                ? Icons.close_rounded
                                : Icons.checklist_rounded,
                            tooltip: _selecting
                                ? l10n.sessionCancel
                                : l10n.sessionManage,
                            size: 36,
                            iconSize: 18,
                            radius: AppRadius.pill,
                            iconColor: _selecting ? colors.primary : null,
                            variant: AppIconButtonVariant.glass,
                            onPressed: _showBusyVisual
                                ? null
                                : _toggleSelecting,
                          ),
                          const SizedBox(width: 6),
                        ],
                        AppActionButton(
                          icon: Icons.add_rounded,
                          label: l10n.sessionNew,
                          variant: AppActionButtonVariant.primary,
                          iconSize: 15,
                          height: 36,
                          radius: AppRadius.pill,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          onPressed: _showBusyVisual ? null : _createNewSession,
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                    child: AppSearchField(
                      controller: _searchController,
                      hintText: l10n.sessionSearchHint,
                      height: 38,
                      fontSize: 13,
                      radius: AppRadius.pill,
                      debounceDuration: Duration.zero,
                      onClear: _searchController.clear,
                    ),
                  ),

                  if (hasFilters)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _buildFilterChipsBar(
                        context,
                        options: filterOptions,
                        horizontalPadding: 12,
                      ),
                    ),

                  // 批量选择条：采用与搜索栏一致的无外阴影柔底药丸，避免展开裁剪时阴影被硬切
                  AppPanelReveal(
                    visible: _selecting,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.elevatedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          border: Border.all(color: colors.borderDefault),
                        ),
                        child: _buildBatchControlsRow(
                          context,
                          filtered: filtered,
                          checkboxSize: 18,
                        ),
                      ),
                    ),
                  ),

                  if (_showBusyVisual)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 桌面端卡片形态：对齐 AgentChatCard 顶部节奏，搜索与管理合一、筛选与批量联动。
  Widget _buildDesktopLayout(
    BuildContext context, {
    required List<SessionInfo> sessions,
    required List<SessionInfo> filtered,
    required List<_SessionFilterOption> filterOptions,
    required String? currentId,
    required DateTime todayStart,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasFilters = filterOptions.isNotEmpty;
    final hasActiveNarrowing =
        _searchQuery.isNotEmpty || _activeFilter.kind != _SessionFilterKind.all;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.cardBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部导航栏
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.borderSubtle)),
            ),
            child: Row(
              children: [
                AppIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: l10n.sessionBackTooltip,
                  size: 28,
                  iconSize: 16,
                  radius: AppRadius.pill,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: _showBusyVisual ? null : widget.onBack,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: AppIconLabel(
                          leading: Icon(
                            Icons.forum_outlined,
                            size: 15,
                            color: colors.primary,
                          ),
                          label: l10n.sessionTitle,
                          gap: 6,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (sessions.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        AppBadge.pill(
                          label: '${sessions.length}',
                          variant: AppBadgeVariant.neutral,
                          fontSize: 10,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                AppActionButton(
                  icon: Icons.add_rounded,
                  label: l10n.sessionNew,
                  variant: AppActionButtonVariant.primary,
                  iconSize: 14,
                  height: 28,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  onPressed: _showBusyVisual ? null : _createNewSession,
                ),
              ],
            ),
          ),

          // 搜索与批量管理合一工具行
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: AppSearchField(
                    controller: _searchController,
                    hintText: l10n.sessionSearchHint,
                    height: 34,
                    fontSize: 12.5,
                    radius: AppRadius.lg,
                    debounceDuration: Duration.zero,
                    onClear: _searchController.clear,
                  ),
                ),
                if (sessions.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _ManageTogglePill(
                    selecting: _selecting,
                    label: _selecting ? l10n.sessionCancel : l10n.sessionManage,
                    onTap: _showBusyVisual ? null : _toggleSelecting,
                  ),
                ],
              ],
            ),
          ),

          // 条件筛选胶囊条（空会话 / 时间范围 / 模型）
          if (hasFilters)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: _buildFilterChipsBar(
                context,
                options: filterOptions,
                horizontalPadding: 12,
              ),
            ),

          if (hasActiveNarrowing && !_selecting)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
              child: Text(
                '${filtered.length} / ${sessions.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ),

          // 批量选择条（位于列表上方保证全选复选框顺序一致）
          AppPanelReveal(
            visible: _selecting,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: _buildBatchControlsRow(
                  context,
                  filtered: filtered,
                  checkboxSize: 16,
                ),
              ),
            ),
          ),

          if (_showBusyVisual) const LinearProgressIndicator(minHeight: 2),

          Expanded(
            child: _buildSessionBody(
              context,
              sessions: sessions,
              filtered: filtered,
              currentId: currentId,
              todayStart: todayStart,
              listPadding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChipsBar(
    BuildContext context, {
    required List<_SessionFilterOption> options,
    required double horizontalPadding,
  }) {
    final colors = context.colors;
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final opt = options[index];
          final active = _activeFilter == opt.filter;
          final isModel = opt.filter.kind == _SessionFilterKind.model;

          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _busy
                  ? null
                  : () => setState(() => _activeFilter = opt.filter),
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active
                      ? colors.primaryTint.withValues(alpha: 0.72)
                      : colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: active
                        ? colors.primary.withValues(alpha: 0.55)
                        : colors.borderSubtle,
                  ),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isModel ? 132 : 96),
                      child: Text(
                        opt.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isModel ? 11 : 11.5,
                          fontFamily: isModel ? 'monospace' : null,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? colors.primary : colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${opt.count}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: active
                            ? colors.primary.withValues(alpha: 0.85)
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBatchControlsRow(
    BuildContext context, {
    required List<SessionInfo> filtered,
    required double checkboxSize,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final allSelected =
        filtered.isNotEmpty &&
        filtered.every((s) => _selectedIds.contains(s.id));

    return SizedBox(
      height: 30,
      child: Row(
        children: [
          AppCheckbox(
            value: allSelected,
            size: checkboxSize,
            onChanged: _busy || filtered.isEmpty
                ? null
                : (value) => setState(() {
                    final ids = filtered.map((s) => s.id);
                    if (value) {
                      _selectedIds.addAll(ids);
                    } else {
                      _selectedIds.removeAll(ids);
                    }
                  }),
            semanticLabel: l10n.sessionSelectAll,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.sessionSelectedCount(_selectedIds.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (filtered.isNotEmpty)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _busy ? null : () => _invertFilteredSelection(filtered),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    l10n.sessionInvertSelection,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 2),
          AppIconButton(
            icon: Icons.delete_outline_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            tooltip: l10n.sessionDeleteAction,
            iconColor: colors.error,
            variant: AppIconButtonVariant.ghost,
            onPressed: _busy || _selectedIds.isEmpty ? null : _deleteSelected,
          ),
        ],
      ),
    );
  }

  Widget _buildSessionBody(
    BuildContext context, {
    required List<SessionInfo> sessions,
    required List<SessionInfo> filtered,
    required String? currentId,
    required DateTime todayStart,
    required EdgeInsets listPadding,
    double emptyTopInset = 0,
  }) {
    final l10n = context.l10n;
    if (filtered.isEmpty) {
      final hasFilter =
          _searchQuery.isNotEmpty ||
          _activeFilter.kind != _SessionFilterKind.all;
      return Padding(
        padding: EdgeInsets.only(top: emptyTopInset),
        child: AppEmptyState(
          icon: Icons.chat_bubble_outline_rounded,
          iconSize: 32,
          title: hasFilter
              ? l10n.sessionNoMatchingTitle
              : l10n.sessionEmptyTitle,
          isCompact: true,
        ),
      );
    }

    final entries = _buildGroupedEntries(filtered, l10n, todayStart);
    final theme = ScrollbarTheme.of(context);
    final list = ListView.builder(
      controller: _scrollController,
      padding: listPadding,
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return switch (entry) {
          _SessionGroupHeader(:final label, :final isFirst) => Padding(
            padding: EdgeInsets.fromLTRB(4, isFirst ? 2 : 12, 4, 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: context.colors.textMuted,
              ),
            ),
          ),
          _SessionItemEntry(:final session) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _buildSessionCard(
              context,
              session: session,
              isCurrent: session.id == currentId,
            ),
          ),
        };
      },
    );

    return StableScrollbar(
      controller: _scrollController,
      thumbColor: theme.thumbColor?.resolve({}),
      thickness: theme.thickness?.resolve({}),
      radius: theme.radius,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: list,
      ),
    );
  }

  Widget _buildSessionCard(
    BuildContext context, {
    required SessionInfo session,
    required bool isCurrent,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isSelectedInBatch = _selecting && _selectedIds.contains(session.id);
    final preview = session.preview.trim();
    final showPreview = !_isRedundantPreview(session.title, preview);
    final modelId = session.modelId?.trim() ?? '';

    return _SessionTileSurface(
      key: ValueKey('session_item_${session.id}'),
      compact: widget.compact,
      isCurrent: isCurrent,
      isBatchSelected: isSelectedInBatch,
      onContextMenu: _selecting || _busy
          ? null
          : (pos) => _showSessionContextMenu(context, session, pos),
      onLongPress: _selecting || _busy
          ? null
          : () => _enterBatchWith(session.id),
      onTap: _busy
          ? null
          : () {
              if (_selecting) {
                _toggleSelected(session.id);
                return;
              }
              _runAction(() async {
                if (!isCurrent) {
                  await widget.viewModel.chat.switchSession(session.id);
                }
                if (mounted) widget.onBack();
              });
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部行：可选复选框 + 标题 + 当前徽章 + 时间 + 菜单键
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (_selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: AppCheckbox(
                    value: isSelectedInBatch,
                    size: widget.compact ? 18.0 : 16.0,
                    onChanged: _busy
                        ? null
                        : (_) => _toggleSelected(session.id),
                    semanticLabel: session.title,
                  ),
                ),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        session.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.compact ? 13.5 : 13,
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 6),
                      AppBadge.pill(
                        label: l10n.sessionCurrentBadge,
                        variant: AppBadgeVariant.primary,
                        customBackgroundColor: colors.primary,
                        customForegroundColor: colors.onPrimary,
                        fontSize: 10,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDateTime(session.lastModified, l10n),
                style: TextStyle(
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
              if (!_selecting) ...[
                const SizedBox(width: 2),
                Builder(
                  builder: (btnCtx) => AppIconButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: l10n.sessionMoreActions,
                    size: widget.compact ? 30 : 24,
                    iconSize: widget.compact ? 17 : 15,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: _busy
                        ? null
                        : () {
                            final box = btnCtx.findRenderObject() as RenderBox?;
                            if (box == null) return;
                            final pos = box.localToGlobal(
                              Offset(box.size.width, box.size.height),
                            );
                            _showSessionContextMenu(btnCtx, session, pos);
                          },
                  ),
                ),
              ],
            ],
          ),

          // 智能去重后的摘要预览
          if (showPreview) ...[
            const SizedBox(height: 4),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: widget.compact ? 12 : 11.5,
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],

          const SizedBox(height: 8),

          // 底部低噪元数据条：消息数 · 模型芯片 · Token 统计 (弹性截断零溢出)
          Row(
            children: [
              AppIconLabel(
                leading: Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 11.5,
                  color: colors.textMuted,
                ),
                label: l10n.sessionMessageCount(session.messageCount),
                gap: 4,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (modelId.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? colors.cardBackground.withValues(alpha: 0.72)
                          : colors.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      modelId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
              if (session.totalTokens > 0) ...[
                if (modelId.isEmpty)
                  const Spacer()
                else
                  const SizedBox(width: 8),
                AppIconLabel(
                  leading: Icon(
                    Icons.token_outlined,
                    size: 11.5,
                    color: colors.primary,
                  ),
                  label: UsageLedgerService.formatTokens(session.totalTokens),
                  gap: 3,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 桌面端搜索行右侧紧凑批量管理开关胶囊
class _ManageTogglePill extends StatefulWidget {
  final bool selecting;
  final String label;
  final VoidCallback? onTap;

  const _ManageTogglePill({
    required this.selecting,
    required this.label,
    required this.onTap,
  });

  @override
  State<_ManageTogglePill> createState() => _ManageTogglePillState();
}

class _ManageTogglePillState extends State<_ManageTogglePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fgColor = widget.selecting
        ? colors.primary
        : (_hovered ? colors.textPrimary : colors.textSecondary);
    final bgColor = widget.selecting
        ? colors.primaryTint.withValues(alpha: 0.55)
        : (_hovered
              ? colors.mutedBackground.withValues(alpha: 0.75)
              : colors.mutedBackground.withValues(alpha: 0.0));

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: widget.selecting
                  ? colors.primary.withValues(alpha: 0.45)
                  : (_hovered ? colors.borderDefault : colors.borderSubtle),
            ),
          ),
          alignment: Alignment.center,
          child: AppIconLabel(
            leading: widget.selecting
                ? null
                : Icon(Icons.checklist_rounded, size: 14, color: fgColor),
            label: widget.label,
            gap: 4,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// 会话卡片外框：沉稳柔底表面 + 克制悬停反馈 + 当前/选中态主色描边（零抖动、零暗色外发光）
class _SessionTileSurface extends StatefulWidget {
  final bool compact;
  final bool isCurrent;
  final bool isBatchSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Offset>? onContextMenu;
  final Widget child;

  const _SessionTileSurface({
    super.key,
    required this.compact,
    required this.isCurrent,
    required this.isBatchSelected,
    required this.onTap,
    this.onLongPress,
    this.onContextMenu,
    required this.child,
  });

  @override
  State<_SessionTileSurface> createState() => _SessionTileSurfaceState();
}

class _SessionTileSurfaceState extends State<_SessionTileSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final highlighted = widget.isCurrent || widget.isBatchSelected;
    final bgColor = highlighted
        ? Color.alphaBlend(
            colors.primaryTint.withValues(alpha: 0.42),
            colors.elevatedBackground,
          )
        : (_hovered
              ? Color.alphaBlend(
                  colors.mutedBackground.withValues(alpha: 0.72),
                  colors.elevatedBackground,
                )
              : colors.elevatedBackground);
    final borderColor = highlighted
        ? colors.primary.withValues(alpha: _hovered ? 0.75 : 0.48)
        : (_hovered ? colors.borderDefault : colors.borderSubtle);
    final radius = widget.compact ? AppRadius.lg : AppRadius.md;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: StudioContextMenuRegion(
        onShow: widget.onContextMenu,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            borderRadius: BorderRadius.circular(radius),
            child: AnimatedContainer(
              duration: duration,
              curve: AppMotionCurves.smoothOut,
              padding: EdgeInsets.fromLTRB(
                widget.compact ? 13 : 11,
                widget.compact ? 11 : 10,
                widget.compact ? 10 : 10,
                widget.compact ? 11 : 10,
              ),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: borderColor,
                  width: highlighted ? 1.2 : 1.0,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

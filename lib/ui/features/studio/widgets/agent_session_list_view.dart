import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_chrome.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';

/// Agent 会话管理视图 (桌面端无缝面板 + 移动端 3-Shape 毛玻璃全出血布局)
///
/// 特性：
/// - 实时订阅 `controller`，独立挂载亦保持列表与当前会话同步
/// - 按时间自然分组 (今天 / 昨天 / 近 7 天 / 更早) 与智能摘要去重
/// - 支持按空会话、时间范围与模型快速筛选，并与批量全选/反选联动（支持跨筛选累积选择）
/// - 移动端全出血表面 + 顶部渐变遮罩 + 毛玻璃悬浮胶囊控件 + 底部 SafeArea 避让
class AgentSessionListView extends StatefulWidget {
  final ChatSessionController controller;
  final VoidCallback onBack;

  /// 移动端/窄屏全出血毛玻璃形态
  final bool compact;

  const AgentSessionListView({
    super.key,
    required this.controller,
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
  SessionFilter _activeFilter = const SessionFilter.all();
  bool _selecting = false;
  bool _busy = false;
  bool _showBusyVisual = false;
  Timer? _busyVisualTimer;
  final Set<String> _selectedIds = {};

  List<SessionInfo>? _cachedSessions;
  int _cachedSessionsLength = -1;
  SessionFilter? _cachedFilterForOptions;
  DateTime? _cachedTodayStartForOptions;
  String? _cachedLocaleForOptions;
  List<SessionFilterOption> _cachedFilterOptions = const [];

  List<SessionInfo>? _cachedSessionsForFiltered;
  int _cachedSessionsLengthForFiltered = -1;
  SessionFilter? _cachedFilterForFiltered;
  String _cachedQueryForFiltered = '';
  DateTime? _cachedTodayStartForFiltered;
  List<SessionInfo> _cachedFilteredSessions = const [];

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshSessions());
  }

  @override
  void dispose() {
    _busyVisualTimer?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    final next = raw.trim().toLowerCase();
    if (next == _searchQuery) return;
    setState(() => _searchQuery = next);
  }

  void _onSearchCleared() {
    _searchController.clear();
    if (_searchQuery.isEmpty) return;
    setState(() => _searchQuery = '');
  }

  List<SessionFilterOption> _getFilterOptions(
    List<SessionInfo> sessions,
    AppLocalizations l10n,
    DateTime todayStart,
  ) {
    if (identical(_cachedSessions, sessions) &&
        _cachedSessionsLength == sessions.length &&
        _cachedFilterForOptions == _activeFilter &&
        _cachedTodayStartForOptions == todayStart &&
        _cachedLocaleForOptions == l10n.localeName) {
      return _cachedFilterOptions;
    }
    final next = buildSessionFilterOptions(
      sessions,
      l10n,
      todayStart,
      _activeFilter,
    );
    _cachedSessions = sessions;
    _cachedSessionsLength = sessions.length;
    _cachedFilterForOptions = _activeFilter;
    _cachedTodayStartForOptions = todayStart;
    _cachedLocaleForOptions = l10n.localeName;
    _cachedFilterOptions = next;
    return next;
  }

  List<SessionInfo> _getFilteredSessions(
    List<SessionInfo> sessions,
    DateTime todayStart,
  ) {
    if (identical(_cachedSessionsForFiltered, sessions) &&
        _cachedSessionsLengthForFiltered == sessions.length &&
        _cachedFilterForFiltered == _activeFilter &&
        _cachedQueryForFiltered == _searchQuery &&
        _cachedTodayStartForFiltered == todayStart) {
      return _cachedFilteredSessions;
    }
    final next = filterSessions(
      sessions,
      activeFilter: _activeFilter,
      searchQuery: _searchQuery,
      todayStart: todayStart,
    );
    _cachedSessionsForFiltered = sessions;
    _cachedSessionsLengthForFiltered = sessions.length;
    _cachedFilterForFiltered = _activeFilter;
    _cachedQueryForFiltered = _searchQuery;
    _cachedTodayStartForFiltered = todayStart;
    _cachedFilteredSessions = next;
    return next;
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  void _toggleSelectAll(List<SessionInfo> filtered, bool selectAll) {
    setState(() {
      final ids = filtered.map((s) => s.id);
      if (selectAll) {
        _selectedIds.addAll(ids);
      } else {
        _selectedIds.removeAll(ids);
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
    AppHaptics.selection();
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
    await widget.controller.createNewSession();
    if (mounted) widget.onBack();
  });

  void _handleTapSession(SessionInfo session, String? currentId) {
    if (_selecting) {
      _toggleSelected(session.id);
      return;
    }
    final isCurrent = session.id == currentId;
    unawaited(
      _runAction(() async {
        if (!isCurrent) {
          await widget.controller.switchSession(session.id);
        }
        if (mounted) widget.onBack();
      }),
    );
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.sessionDeleteTitle,
      message: l10n.sessionDeleteBatchConfirm(ids.length),
      confirmLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (!mounted || confirmed != true) return;
    await _runAction(() async {
      await widget.controller.deleteSessions(ids);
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
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
    );
    if (mounted && newName != null && newName.trim().isNotEmpty) {
      await _runAction(
        () => widget.controller.renameSession(session.id, newName.trim()),
      );
    }
  }

  Future<void> _showDeleteConfirmDialog(SessionInfo session) async {
    final l10n = context.l10n;
    ({bool wasCurrent})? snapshot;
    await _runAction(() async {
      snapshot = await widget.controller.softDeleteSession(session.id);
    });
    if (!mounted || snapshot == null) return;
    final restoredWasCurrent = snapshot!.wasCurrent;
    showUndoToast(
      context,
      message: l10n.undoDeletedSession(session.title),
      onUndo: () => unawaited(
        widget.controller.restoreSoftDeletedSession(
          session.id,
          restoreActive: restoredWasCurrent,
        ),
      ),
      onCommit: () => widget.controller.commitSoftDeletedSession(session.id),
    );
  }

  void _showSessionContextMenu(
    BuildContext anchorContext,
    SessionInfo session,
    Offset position,
  ) {
    final l10n = context.l10n;
    showAppContextMenu(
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
          label: l10n.delete,
          isDestructive: true,
          onTap: _busy ? null : () => _showDeleteConfirmDialog(session),
        ),
      ],
    );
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
      listenable: widget.controller,
      builder: (context, _) {
        final l10n = context.l10n;
        final now = DateTime.now();
        final todayStart = DateTime(now.year, now.month, now.day);
        final sessions = widget.controller.sessions;
        final filterOptions = _getFilterOptions(sessions, l10n, todayStart);
        final filtered = _getFilteredSessions(sessions, todayStart);
        final currentId = widget.controller.currentSessionId;
        final hasActiveFilter =
            _searchQuery.isNotEmpty ||
            _activeFilter.kind != SessionFilterKind.all;
        _selectedIds.retainAll(sessions.map((s) => s.id));

        return Focus(
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: widget.compact
              ? SessionListCompactLayout(
                  searchController: _searchController,
                  onSearchChanged: _onSearchChanged,
                  onSearchClear: _onSearchCleared,
                  scrollController: _scrollController,
                  sessions: sessions,
                  filtered: filtered,
                  filterOptions: filterOptions,
                  activeFilter: _activeFilter,
                  hasActiveFilter: hasActiveFilter,
                  currentId: currentId,
                  todayStart: todayStart,
                  selecting: _selecting,
                  busy: _busy,
                  showBusyVisual: _showBusyVisual,
                  selectedIds: _selectedIds,
                  onBack: widget.onBack,
                  onToggleSelecting: _toggleSelecting,
                  onCreateNewSession: _createNewSession,
                  onSelectFilter: (filter) =>
                      setState(() => _activeFilter = filter),
                  onToggleSelectAll: (value) =>
                      _toggleSelectAll(filtered, value),
                  onInvertSelection: () => _invertFilteredSelection(filtered),
                  onDeleteSelected: _deleteSelected,
                  onTapSession: (session) =>
                      _handleTapSession(session, currentId),
                  onEnterBatchWith: _enterBatchWith,
                  onToggleSelected: _toggleSelected,
                  onShowSessionContextMenu: _showSessionContextMenu,
                )
              : SessionListDesktopLayout(
                  searchController: _searchController,
                  onSearchChanged: _onSearchChanged,
                  onSearchClear: _onSearchCleared,
                  scrollController: _scrollController,
                  sessions: sessions,
                  filtered: filtered,
                  filterOptions: filterOptions,
                  activeFilter: _activeFilter,
                  hasActiveFilter: hasActiveFilter,
                  currentId: currentId,
                  todayStart: todayStart,
                  selecting: _selecting,
                  busy: _busy,
                  showBusyVisual: _showBusyVisual,
                  selectedIds: _selectedIds,
                  onBack: widget.onBack,
                  onToggleSelecting: _toggleSelecting,
                  onCreateNewSession: _createNewSession,
                  onSelectFilter: (filter) =>
                      setState(() => _activeFilter = filter),
                  onToggleSelectAll: (value) =>
                      _toggleSelectAll(filtered, value),
                  onInvertSelection: () => _invertFilteredSelection(filtered),
                  onDeleteSelected: _deleteSelected,
                  onTapSession: (session) =>
                      _handleTapSession(session, currentId),
                  onEnterBatchWith: _enterBatchWith,
                  onToggleSelected: _toggleSelected,
                  onShowSessionContextMenu: _showSessionContextMenu,
                ),
        );
      },
    );
  }
}

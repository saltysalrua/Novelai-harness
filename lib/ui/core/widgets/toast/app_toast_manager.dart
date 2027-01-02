part of '../app_toast.dart';

/// 进程内全局堆叠 Toast 队列管理器（最多同屏 3 层景深叠放 + 懒挂载单一 OverlayEntry）。
class AppToastManager extends ChangeNotifier {
  AppToastManager._();

  static final AppToastManager instance = AppToastManager._();

  static const int maxVisible = 3;
  static const Duration _minResumeGrace = AppMotionDurations.toastResumeGrace;

  final List<_ToastEntryData> _entries = <_ToastEntryData>[];
  OverlayEntry? _overlayEntry;
  OverlayState? _attachedOverlay;
  bool _paused = false;
  int _seq = 0;
  double? _preferredCenterX;
  Object? _preferredCenterOwner;

  int get activeCount => _entries.length;
  double? get preferredCenterX => _preferredCenterX;

  /// 由宽屏主工作区画布锚点注册水平视觉中心（Overlay 坐标系 X），
  /// 避免左侧导航轨+左右分栏不对称时底部 Toast 相对画布视觉偏左。
  void setPreferredCenterX(Object owner, double? centerX) {
    if (_preferredCenterOwner != null &&
        !identical(_preferredCenterOwner, owner) &&
        centerX == null) {
      return;
    }
    if (centerX == null) {
      if (_preferredCenterX == null && _preferredCenterOwner == null) return;
      _preferredCenterOwner = null;
      _preferredCenterX = null;
    } else {
      if (identical(_preferredCenterOwner, owner) &&
          _preferredCenterX != null &&
          (_preferredCenterX! - centerX).abs() < 0.5) {
        return;
      }
      _preferredCenterOwner = owner;
      _preferredCenterX = centerX;
    }
    if (_entries.isNotEmpty) {
      notifyListeners();
    }
  }

  VoidCallback show(
    BuildContext context, {
    required String message,
    String? title,
    AppToastTone tone = AppToastTone.info,
    IconData? icon,
    bool usePrimaryAccent = false,
    Duration duration = AppToastDurations.standard,
    String? actionLabel,
    VoidCallback? onAction,
    VoidCallback? onExpire,
    String? dedupeKey,
    bool showCountdownBar = false,
    bool isUndo = false,
    Alignment alignment = Alignment.topRight,
    EdgeInsetsGeometry? margin,
    bool enableBlur = true,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return () {};

    _ensureOverlayMounted(overlay);

    // 同 dedupeKey 去重更新并重置计时器
    if (dedupeKey != null && dedupeKey.isNotEmpty) {
      final idx = _entries.indexWhere((e) => e.dedupeKey == dedupeKey);
      if (idx >= 0) {
        final existing = _entries.removeAt(idx);
        existing.timer?.cancel();
        existing.timer = null;
        existing.stopwatch
          ..stop()
          ..reset();
        existing
          ..message = message
          ..title = title
          ..tone = tone
          ..icon = icon
          ..usePrimaryAccent = usePrimaryAccent
          ..duration = duration
          ..remaining = duration
          ..actionLabel = actionLabel
          ..onAction = onAction
          ..onExpire = onExpire
          ..showCountdownBar = showCountdownBar
          ..enableBlur = enableBlur
          ..isUndo = isUndo
          ..alignment = alignment
          ..margin = margin
          ..actionTaken = false
          ..settled = false;
        existing.revision++;
        _entries.insert(0, existing);
        if (!_paused) {
          _startTimer(existing);
        }
        notifyListeners();
        _announceAndHaptic(context, title: title, message: message, tone: tone);
        return () => dismiss(existing.id);
      }
    }

    final entry = _ToastEntryData(
      id: 'toast_${++_seq}',
      dedupeKey: dedupeKey,
      message: message,
      title: title,
      tone: tone,
      icon: icon,
      usePrimaryAccent: usePrimaryAccent,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
      onExpire: onExpire,
      showCountdownBar: showCountdownBar,
      enableBlur: enableBlur,
      isUndo: isUndo,
      alignment: alignment,
      margin: margin,
    );

    _entries.insert(0, entry);

    // 超出 3 条时优先淘汰最早的普通通知；若不得不淘汰撤回通知则立即触发其 onExpire
    while (_entries.length > maxVisible) {
      int evictIndex = -1;
      for (var i = _entries.length - 1; i >= 1; i--) {
        if (!_entries[i].isUndo) {
          evictIndex = i;
          break;
        }
      }
      if (evictIndex < 0) {
        evictIndex = _entries.length - 1;
      }
      final evicted = _entries.removeAt(evictIndex);
      _finalizeEntry(evicted, invokeExpire: true);
    }

    if (!_paused) {
      _startTimer(entry);
    }
    notifyListeners();
    _announceAndHaptic(context, title: title, message: message, tone: tone);
    return () => dismiss(entry.id);
  }

  void triggerAction(String id) {
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final entry = _entries.removeAt(idx);
    entry.actionTaken = true;
    final action = entry.onAction;
    _finalizeEntry(entry, invokeExpire: false);
    action?.call();
    notifyListeners();
  }

  void dismiss(String id, {bool invokeExpire = true}) {
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final entry = _entries.removeAt(idx);
    _finalizeEntry(entry, invokeExpire: invokeExpire);
    notifyListeners();
  }

  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (paused) {
      for (final entry in _entries) {
        if (entry.timer != null) {
          entry.timer!.cancel();
          entry.timer = null;
          entry.stopwatch.stop();
          final nextRemaining = entry.remaining - entry.stopwatch.elapsed;
          entry.remaining = nextRemaining > Duration.zero
              ? nextRemaining
              : Duration.zero;
        }
      }
    } else {
      for (final entry in _entries) {
        if (entry.duration <= Duration.zero) continue;
        if (entry.remaining < _minResumeGrace) {
          entry.remaining = entry.duration < _minResumeGrace
              ? entry.duration
              : _minResumeGrace;
        }
        _startTimer(entry);
      }
    }
    notifyListeners();
  }

  void _startTimer(_ToastEntryData entry) {
    entry.timer?.cancel();
    entry.timer = null;
    if (entry.remaining <= Duration.zero) return;
    entry.stopwatch
      ..reset()
      ..start();
    entry.timer = Timer(entry.remaining, () {
      dismiss(entry.id, invokeExpire: true);
    });
  }

  void _finalizeEntry(_ToastEntryData entry, {required bool invokeExpire}) {
    entry.timer?.cancel();
    entry.timer = null;
    entry.stopwatch.stop();
    if (entry.settled) return;
    entry.settled = true;
    if (invokeExpire && !entry.actionTaken) {
      entry.onExpire?.call();
    }
  }

  void _ensureOverlayMounted(OverlayState overlay) {
    if (_overlayEntry != null &&
        _overlayEntry!.mounted &&
        identical(_attachedOverlay, overlay)) {
      return;
    }
    _unmountOverlay();
    _attachedOverlay = overlay;
    _overlayEntry = OverlayEntry(
      builder: (_) =>
          AppToastStackHost(manager: this, onEmptyIdle: _handleHostEmptyIdle),
    );
    overlay.insert(_overlayEntry!);
  }

  void _handleHostDisposed() {
    for (final entry in _entries) {
      entry.timer?.cancel();
      entry.timer = null;
      entry.stopwatch.stop();
    }
    _entries.clear();
    _paused = false;
    _overlayEntry = null;
    _attachedOverlay = null;
  }

  void _handleHostEmptyIdle() {
    if (_entries.isEmpty) {
      _paused = false;
      _unmountOverlay();
    }
  }

  void _unmountOverlay() {
    final entry = _overlayEntry;
    _overlayEntry = null;
    _attachedOverlay = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  void dismissAll({bool invokeExpire = true}) {
    final current = List<_ToastEntryData>.of(_entries);
    _entries.clear();
    _paused = false;
    for (final entry in current) {
      _finalizeEntry(entry, invokeExpire: invokeExpire);
    }
    notifyListeners();
    _unmountOverlay();
  }

  @visibleForTesting
  void reset() {
    _preferredCenterX = null;
    _preferredCenterOwner = null;
    dismissAll(invokeExpire: false);
  }

  void _announceAndHaptic(
    BuildContext context, {
    required String? title,
    required String message,
    required AppToastTone tone,
  }) {
    final announcementParts = <String>[
      if (title != null && title.trim().isNotEmpty) title.trim(),
      if (message.trim().isNotEmpty) message.trim(),
    ];
    if (announcementParts.isNotEmpty) {
      final view = View.maybeOf(context);
      if (view != null) {
        unawaited(
          SemanticsService.sendAnnouncement(
            view,
            announcementParts.join(': '),
            Directionality.of(context),
          ),
        );
      }
    }
    switch (tone) {
      case AppToastTone.success:
        AppHaptics.light();
      case AppToastTone.warning || AppToastTone.error:
        AppHaptics.medium();
      case AppToastTone.info:
        break;
    }
  }
}

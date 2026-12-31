import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/models/app_toast_tone.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

export 'package:novelai_harness/ui/core/models/app_toast_tone.dart';

/// 统一的轻量化 Toast / Banner 卡片外观组件
class AppToastCard extends StatelessWidget {
  /// 主提示文案
  final String message;

  /// 可选标题 (多用于堆叠横幅)
  final String? title;

  /// 语义色调，默认 [AppToastTone.info]
  final AppToastTone tone;

  /// 自定义图标；为空时按 [tone] 自动选取
  final IconData? icon;

  /// 自定义图标强调色；为空时按 [tone] 自动选取
  final Color? accentColorOverride;

  /// 可选右侧操作按钮文案
  final String? actionLabel;

  /// 操作按钮回调
  final VoidCallback? onAction;

  /// 关闭按钮回调；非空时显示关闭按钮
  final VoidCallback? onDismiss;

  /// 最大宽度限制
  final double maxWidth;

  /// 可选底部 2px 线性倒计时进度 (`0.0..1.0`，非空时显示)
  final double? countdownProgress;

  /// 可选底部 2px 线性倒计时动画驱动器（独立重绘，避免每帧重建整张卡片）
  final Animation<double>? countdownListenable;

  /// 是否允许应用玻璃效果（堆叠后排半透明陪衬卡片应关闭，避免 SaveLayer 阻断采样与文字互叠）
  final bool enableGlass;

  const AppToastCard({
    super.key,
    required this.message,
    this.title,
    this.tone = AppToastTone.info,
    this.icon,
    this.accentColorOverride,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.maxWidth = 420,
    this.countdownProgress,
    this.countdownListenable,
    this.enableGlass = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (Color defaultAccent, IconData defaultIcon) = switch (tone) {
      AppToastTone.info => (colors.info, Icons.info_outline_rounded),
      AppToastTone.success => (
        colors.success,
        Icons.check_circle_outline_rounded,
      ),
      AppToastTone.warning => (colors.warning, Icons.warning_amber_rounded),
      AppToastTone.error => (colors.error, Icons.error_outline_rounded),
    };
    final accentColor = accentColorOverride ?? defaultAccent;

    final hasCountdown =
        countdownListenable != null || countdownProgress != null;
    final rowContent = Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm + 2,
        AppSpacing.md,
        hasCountdown ? AppSpacing.sm + 3 : AppSpacing.sm + 2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: title != null
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(top: title != null ? 1 : 0),
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: AppOpacity.tintMedium),
                borderRadius: BorderRadius.circular(AppRadius.sm + 2),
              ),
              child: Icon(icon ?? defaultIcon, size: 15, color: accentColor),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title!.isNotEmpty) ...[
                  Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                ],
                Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: title != null
                        ? colors.textSecondary
                        : colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: AppSpacing.sm),
            AppTactileSurface(
              tier: AppTactileTier.button,
              hapticTier: AppHapticTier.light,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              hoverColor: colors.primary.withValues(
                alpha: AppOpacity.tintMedium,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              semanticContainer: true,
              semanticButton: true,
              semanticLabel: actionLabel,
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ),
          ],
          if (onDismiss != null) ...[
            const SizedBox(width: AppSpacing.xs),
            AppIconButton(
              icon: Icons.close_rounded,
              variant: AppIconButtonVariant.ghost,
              size: 24,
              iconSize: 15,
              iconColor: colors.textMuted,
              semanticsLabel: context.maybeL10n?.close ?? 'Close',
              onPressed: onDismiss,
            ),
          ],
        ],
      ),
    );

    final useGlass = enableGlass && context.isGlassEffectEnabled;
    return Semantics(
      liveRegion: true,
      container: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: AppFloatingDock(
          surface: useGlass
              ? AppFloatingDockSurface.glassDock
              : AppFloatingDockSurface.card,
          enableBlur: useGlass,
          radius: AppRadius.lg,
          padding: EdgeInsets.zero,
          borderColor: useGlass ? null : colors.borderDefault,
          shadows: context.shadowElevated,
          child: !hasCountdown
              ? rowContent
              : Stack(
                  children: [
                    rowContent,
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 2,
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: countdownListenable != null
                              ? AnimatedBuilder(
                                  animation: countdownListenable!,
                                  builder: (context, child) {
                                    final progress = countdownListenable!.value
                                        .clamp(0.0, 1.0);
                                    return Transform(
                                      alignment: Alignment.centerLeft,
                                      transform: Matrix4.diagonal3Values(
                                        progress,
                                        1.0,
                                        1.0,
                                      ),
                                      child: child,
                                    );
                                  },
                                  child: ColoredBox(
                                    color: accentColor.withValues(alpha: 0.75),
                                  ),
                                )
                              : Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: countdownProgress!.clamp(
                                      0.0,
                                      1.0,
                                    ),
                                    child: ColoredBox(
                                      color: accentColor.withValues(
                                        alpha: 0.75,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Toast 停留展示时长语义令牌。
///
/// 与动效时长 [AppMotionDurations] 相互独立，不随系统「减弱动态效果」归零。
abstract final class AppToastDurations {
  /// 简短即时确认反馈（复制、增删、局部快捷操作）：1400ms
  static const Duration brief = Duration(milliseconds: 1400);

  /// 常规短提示（普通操作结果、轻量错误）：2s
  static const Duration short = Duration(seconds: 2);

  /// 标准默认提示（需要阅读的提示或状态反馈）：3s
  static const Duration standard = Duration(seconds: 3);

  /// 长驻提示（包含操作按钮或重要待处理信息）：8s
  static const Duration long = Duration(seconds: 8);
}

class _ToastEntryData {
  final String id;
  final String? dedupeKey;
  String message;
  String? title;
  AppToastTone tone;
  IconData? icon;
  bool usePrimaryAccent;
  Duration duration;
  String? actionLabel;
  VoidCallback? onAction;
  VoidCallback? onExpire;
  bool showCountdownBar;
  bool enableBlur;
  bool isUndo;
  Alignment alignment;
  EdgeInsetsGeometry? margin;

  final Stopwatch stopwatch = Stopwatch();
  Timer? timer;
  Duration remaining;
  bool actionTaken = false;
  bool settled = false;
  int revision = 0;

  _ToastEntryData({
    required this.id,
    required this.dedupeKey,
    required this.message,
    required this.title,
    required this.tone,
    required this.icon,
    required this.usePrimaryAccent,
    required this.duration,
    required this.actionLabel,
    required this.onAction,
    required this.onExpire,
    required this.showCountdownBar,
    required this.enableBlur,
    required this.isUndo,
    required this.alignment,
    required this.margin,
  }) : remaining = duration;

  double currentProgress() {
    if (duration <= Duration.zero) return 0.0;
    final left = stopwatch.isRunning
        ? remaining - stopwatch.elapsed
        : remaining;
    if (left <= Duration.zero) return 0.0;
    return (left.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
  }
}

/// 进程内全局堆叠 Toast 队列管理器（最多同屏 3 层景深叠放 + 懒挂载单一 OverlayEntry）。
class AppToastManager extends ChangeNotifier {
  AppToastManager._();

  static final AppToastManager instance = AppToastManager._();

  static const int maxVisible = 3;
  static const Duration _minResumeGrace = Duration(milliseconds: 600);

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

/// 弹出非阻塞右上角浮层 Toast（支持最多 3 条景深堆叠、悬停展开暂停、去重与倒计时进度条）
///
/// 返回手动关闭回调，调用方也可忽略返回值。
VoidCallback showAppToast(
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
  return AppToastManager.instance.show(
    context,
    message: message,
    title: title,
    tone: tone,
    icon: icon,
    usePrimaryAccent: usePrimaryAccent,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    onExpire: onExpire,
    dedupeKey: dedupeKey,
    showCountdownBar: showCountdownBar,
    isUndo: isUndo,
    alignment: alignment,
    margin: margin,
    enableBlur: enableBlur,
  );
}

/// 懒挂载的全局堆叠通知宿主（位于根 Overlay 顶层）
class AppToastStackHost extends StatefulWidget {
  final AppToastManager manager;
  final VoidCallback onEmptyIdle;

  const AppToastStackHost({
    super.key,
    required this.manager,
    required this.onEmptyIdle,
  });

  @override
  State<AppToastStackHost> createState() => _AppToastStackHostState();
}

class _ExitingToast {
  final _ToastEntryData entry;
  final int depth;

  const _ExitingToast({required this.entry, required this.depth});
}

class _AppToastStackHostState extends State<AppToastStackHost> {
  static const double _peekOffset = 10.0;
  static const double _spreadGap = 8.0;
  static const double _depthScaleStep = 0.05;
  static const double _depthFadeStep = 0.35;
  static const double _estimatedItemHeight = 52.0;

  bool _isSpread = false;
  bool _reduceMotion = false;
  List<_ToastEntryData> _lastVisible = const [];
  final Map<String, _ExitingToast> _exiting = <String, _ExitingToast>{};
  final Map<String, double> _measuredHeights = <String, double>{};

  @override
  void initState() {
    super.initState();
    _lastVisible = List<_ToastEntryData>.of(widget.manager._entries);
    widget.manager.addListener(_onManagerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion && _exiting.isNotEmpty) {
      _exiting.clear();
      _pruneMeasuredHeights();
      _checkIdleUnmount();
    }
  }

  @override
  void dispose() {
    widget.manager.removeListener(_onManagerChanged);
    widget.manager._handleHostDisposed();
    super.dispose();
  }

  void _onManagerChanged() {
    if (!mounted) return;
    final nextVisible = widget.manager._entries;
    final nextIds = <String>{for (final e in nextVisible) e.id};
    for (final id in nextIds) {
      _exiting.remove(id);
    }
    if (_reduceMotion) {
      _exiting.clear();
    } else {
      for (var depth = 0; depth < _lastVisible.length; depth++) {
        final prev = _lastVisible[depth];
        if (!nextIds.contains(prev.id)) {
          _exiting[prev.id] = _ExitingToast(entry: prev, depth: depth);
        }
      }
    }
    _lastVisible = List<_ToastEntryData>.of(nextVisible);
    _pruneMeasuredHeights();
    if (_lastVisible.isEmpty) {
      _setSpread(false);
    }
    setState(() {});
    _checkIdleUnmount();
  }

  void _setSpread(bool spread) {
    if (_isSpread == spread) return;
    _isSpread = spread;
    widget.manager.setPaused(spread);
  }

  void _removeExiting(String id) {
    if (!mounted) return;
    if (_exiting.remove(id) != null) {
      _pruneMeasuredHeights();
      setState(() {});
      _checkIdleUnmount();
    }
  }

  void _pruneMeasuredHeights() {
    if (_measuredHeights.isEmpty) return;
    final activeIds = <String>{
      for (final e in _lastVisible) e.id,
      ..._exiting.keys,
    };
    _measuredHeights.removeWhere((id, _) => !activeIds.contains(id));
  }

  void _onItemHeightMeasured(String id, double height) {
    if (!mounted || height <= 0) return;
    final previous = _measuredHeights[id];
    if (previous != null && (previous - height).abs() <= 0.5) return;
    setState(() {
      _measuredHeights[id] = height;
    });
  }

  double _heightForId(String id) =>
      _measuredHeights[id] ?? _estimatedItemHeight;

  double _spreadOffsetForDepth(
    int depth,
    List<_ToastEntryData> visible,
    List<_ExitingToast> exitingList,
  ) {
    var offset = 0.0;
    for (var i = 0; i < depth; i++) {
      final layerHeight = _heightForDepth(i, visible, exitingList);
      offset += layerHeight + _spreadGap;
    }
    return offset;
  }

  double _heightForDepth(
    int depth,
    List<_ToastEntryData> visible,
    List<_ExitingToast> exitingList,
  ) {
    if (depth < visible.length) {
      return _heightForId(visible[depth].id);
    }
    var height = _estimatedItemHeight;
    for (final ex in exitingList) {
      if (ex.depth == depth) {
        height = math.max(height, _heightForId(ex.entry.id));
      }
    }
    return height;
  }

  void _checkIdleUnmount() {
    if (_lastVisible.isEmpty && _exiting.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onEmptyIdle();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.manager._entries;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    _reduceMotion = reduceMotion;

    if (visible.isEmpty && _exiting.isEmpty) {
      return const SizedBox.shrink();
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final bottomViewPadding = MediaQuery.viewPaddingOf(context).bottom;
    final isNarrow = screenWidth < 900;
    final topEntry = visible.isNotEmpty
        ? visible.first
        : _exiting.values.first.entry;
    final alignment = topEntry.alignment;
    final stackFromTop = alignment.y < 0;
    // macOS 在 lib/main.dart 将 CustomTitleBar 挂载在根 Overlay 之上，
    // 根 Overlay 起点已在标题栏下方，因此仅需与 AppBannerStack 对齐的 AppSpacing.md。
    final double defaultTopInset = context.isMacPlatform
        ? AppSpacing.md
        : (context.isDesktopPlatform ? 46.0 : AppSpacing.md);
    final EdgeInsetsGeometry effectiveMargin =
        topEntry.margin ??
        (stackFromTop
            ? EdgeInsets.fromLTRB(
                AppSpacing.md,
                defaultTopInset,
                AppSpacing.md,
                AppSpacing.md,
              )
            : (isNarrow
                  ? EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      bottomViewPadding + 72.0,
                    )
                  : const EdgeInsets.all(AppSpacing.xxl)));

    final animDuration = reduceMotion
        ? Duration.zero
        : AppMotionDurations.toastOpen;

    final exitingList = _exiting.values.toList()
      ..sort((a, b) => b.depth.compareTo(a.depth));
    final maxExitingCount = _exiting.isEmpty
        ? 0
        : _exiting.values.map((e) => e.depth).reduce(math.max) + 1;
    final count = math.max(visible.length, maxExitingCount);
    final double stackHeight;
    if (_isSpread) {
      var total = 0.0;
      for (var depth = 0; depth < count; depth++) {
        if (depth > 0) total += _spreadGap;
        total += _heightForDepth(depth, visible, exitingList);
      }
      stackHeight = total;
    } else {
      var maxCollapsedHeight = 0.0;
      for (var depth = 0; depth < count; depth++) {
        final layerTop =
            depth * _peekOffset + _heightForDepth(depth, visible, exitingList);
        if (layerTop > maxCollapsedHeight) {
          maxCollapsedHeight = layerTop;
        }
      }
      stackHeight = maxCollapsedHeight;
    }
    final maxWidth = math.min(420.0, math.max(240.0, screenWidth - 32.0));

    final horizontalAlign = alignment.x > 0
        ? Alignment.centerRight
        : (alignment.x < 0 ? Alignment.centerLeft : Alignment.center);
    final stackAlignment = Alignment(horizontalAlign.x, stackFromTop ? -1 : 1);

    final Widget stackBody = MouseRegion(
      opaque: false,
      onEnter: visible.isNotEmpty
          ? (_) => setState(() => _setSpread(true))
          : null,
      onExit: (_) => setState(() => _setSpread(false)),
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onTap: (isNarrow && visible.length > 1)
            ? () => setState(() => _setSpread(!_isSpread))
            : null,
        child: AnimatedContainer(
          duration: animDuration,
          curve: AppMotionCurves.smoothOut,
          width: maxWidth,
          height: stackHeight,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: stackAlignment,
            children: [
              for (final ex in exitingList)
                _buildToastLayer(
                  entry: ex.entry,
                  depth: ex.depth,
                  visible: visible,
                  exitingList: exitingList,
                  maxWidth: maxWidth,
                  animDuration: animDuration,
                  reduceMotion: reduceMotion,
                  isExiting: true,
                  stackFromTop: stackFromTop,
                  layerAlignment: stackAlignment,
                ),
              for (var depth = visible.length - 1; depth >= 0; depth--)
                _buildToastLayer(
                  entry: visible[depth],
                  depth: depth,
                  visible: visible,
                  exitingList: exitingList,
                  maxWidth: maxWidth,
                  animDuration: animDuration,
                  reduceMotion: reduceMotion,
                  isExiting: false,
                  stackFromTop: stackFromTop,
                  layerAlignment: stackAlignment,
                ),
            ],
          ),
        ),
      ),
    );

    final preferredCenterX = !isNarrow && alignment == Alignment.bottomCenter
        ? widget.manager.preferredCenterX
        : null;

    if (preferredCenterX != null) {
      final resolvedMargin = effectiveMargin.resolve(
        Directionality.of(context),
      );
      final left = (preferredCenterX - maxWidth / 2)
          .clamp(16.0, math.max(16.0, screenWidth - maxWidth - 16.0))
          .toDouble();
      return IgnorePointer(
        ignoring: visible.isEmpty,
        child: Stack(
          children: [
            Positioned(
              left: left,
              bottom: resolvedMargin.bottom + bottomViewPadding,
              child: stackBody,
            ),
          ],
        ),
      );
    }

    // 无活跃通知（仅剩退场动画）时整层透传指针事件，绝不拦截下方右键菜单或按钮点击
    return IgnorePointer(
      ignoring: visible.isEmpty,
      child: SafeArea(
        bottom: !isNarrow,
        child: Align(
          alignment: alignment,
          child: Padding(padding: effectiveMargin, child: stackBody),
        ),
      ),
    );
  }

  Widget _buildToastLayer({
    required _ToastEntryData entry,
    required int depth,
    required List<_ToastEntryData> visible,
    required List<_ExitingToast> exitingList,
    required double maxWidth,
    required Duration animDuration,
    required bool reduceMotion,
    required bool isExiting,
    required bool stackFromTop,
    required Alignment layerAlignment,
  }) {
    final targetOffset = _isSpread
        ? _spreadOffsetForDepth(depth, visible, exitingList)
        : depth * _peekOffset;
    final targetScale = _isSpread
        ? 1.0
        : (1.0 - depth * _depthScaleStep).clamp(0.84, 1.0);
    final targetOpacity = _isSpread
        ? 1.0
        : (1.0 - depth * _depthFadeStep).clamp(0.25, 1.0);
    final interactive = !isExiting && (_isSpread || depth == 0);

    // 始终保留相同层级的 Dismissible，避免 isExiting 翻转时破坏子树 State 导致退场回调丢失。
    final Widget content = _ToastHeightReporter(
      onHeightChanged: (height) => _onItemHeightMeasured(entry.id, height),
      child: Dismissible(
        key: ValueKey('toast_dismissible_${entry.id}'),
        direction: interactive
            ? DismissDirection.horizontal
            : DismissDirection.none,
        onDismissed: (_) =>
            widget.manager.dismiss(entry.id, invokeExpire: true),
        child: Align(
          alignment: layerAlignment,
          child: _ToastAnimatedItem(
            key: ValueKey('toast_item_${entry.id}'),
            entry: entry,
            maxWidth: maxWidth,
            paused: _isSpread,
            reduceMotion: reduceMotion,
            exiting: isExiting,
            useGlass: !isExiting && (_isSpread || depth == 0),
            enterFromTop: stackFromTop,
            cardAlignment: layerAlignment,
            onAction: () => widget.manager.triggerAction(entry.id),
            onDismiss: () =>
                widget.manager.dismiss(entry.id, invokeExpire: true),
            onExitCompleted: () => _removeExiting(entry.id),
          ),
        ),
      ),
    );

    return AnimatedPositioned(
      key: ValueKey('toast_pos_${entry.id}'),
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      left: 0,
      right: 0,
      top: stackFromTop ? targetOffset : null,
      bottom: stackFromTop ? null : targetOffset,
      child: IgnorePointer(
        ignoring: !interactive,
        child: AnimatedOpacity(
          duration: animDuration,
          curve: AppMotionCurves.smoothOut,
          opacity: targetOpacity,
          child: AnimatedScale(
            duration: animDuration,
            curve: AppMotionCurves.smoothOut,
            scale: targetScale,
            alignment: layerAlignment,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _ToastAnimatedItem extends StatefulWidget {
  final _ToastEntryData entry;
  final double maxWidth;
  final bool paused;
  final bool reduceMotion;
  final bool exiting;
  final bool useGlass;
  final bool enterFromTop;
  final Alignment cardAlignment;
  final VoidCallback onAction;
  final VoidCallback onDismiss;
  final VoidCallback onExitCompleted;

  const _ToastAnimatedItem({
    super.key,
    required this.entry,
    required this.maxWidth,
    required this.paused,
    required this.reduceMotion,
    required this.exiting,
    this.useGlass = true,
    this.enterFromTop = false,
    required this.cardAlignment,
    required this.onAction,
    required this.onDismiss,
    required this.onExitCompleted,
  });

  @override
  State<_ToastAnimatedItem> createState() => _ToastAnimatedItemState();
}

class _ToastAnimatedItemState extends State<_ToastAnimatedItem>
    with TickerProviderStateMixin {
  late final AnimationController _enterController;
  late final CurvedAnimation _enterCurve;
  AnimationController? _countdownController;
  int _lastRevision = -1;

  @override
  void initState() {
    super.initState();
    _lastRevision = widget.entry.revision;
    _enterController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.toastOpen,
      reverseDuration: AppMotionDurations.toastClose,
      value: widget.reduceMotion ? 1.0 : 0.0,
    );
    _enterCurve = CurvedAnimation(
      parent: _enterController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
    _enterController.addStatusListener(_handleEnterStatus);

    if (widget.exiting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onExitCompleted();
      });
    } else if (!widget.reduceMotion) {
      _enterController.forward();
    }
    _syncCountdownController();
  }

  void _syncCountdownController() {
    if (!widget.entry.showCountdownBar ||
        widget.entry.duration <= Duration.zero) {
      _countdownController?.dispose();
      _countdownController = null;
      return;
    }
    _countdownController ??= AnimationController(
      vsync: this,
      duration: widget.entry.duration,
      value: widget.entry.currentProgress(),
    );
    _countdownController!.duration = widget.entry.duration;
    if (widget.exiting || widget.paused) {
      _countdownController!.stop();
    } else {
      final current = widget.entry.currentProgress();
      _countdownController!.value = current;
      if (current > 0) {
        _countdownController!.animateTo(
          0.0,
          duration: Duration(
            microseconds: (widget.entry.duration.inMicroseconds * current)
                .round(),
          ),
          curve: AppMotionCurves.linear,
        );
      }
    }
  }

  void _handleEnterStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.exiting) {
      widget.onExitCompleted();
    }
  }

  @override
  void didUpdateWidget(covariant _ToastAnimatedItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exiting && !oldWidget.exiting) {
      if (widget.reduceMotion || _enterController.value <= 0.0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onExitCompleted();
        });
      } else {
        _enterController.reverse();
      }
    } else if (!widget.exiting && oldWidget.exiting) {
      if (widget.reduceMotion) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward();
      }
    }

    if (widget.paused != oldWidget.paused ||
        widget.exiting != oldWidget.exiting ||
        widget.entry.revision != _lastRevision ||
        widget.entry.showCountdownBar != oldWidget.entry.showCountdownBar) {
      _lastRevision = widget.entry.revision;
      _syncCountdownController();
    }
  }

  @override
  void dispose() {
    _enterController.removeStatusListener(_handleEnterStatus);
    _countdownController?.dispose();
    _enterCurve.dispose();
    _enterController.dispose();
    super.dispose();
  }

  Widget _buildCard(BuildContext context, Animation<double>? countdown) {
    final entry = widget.entry;
    return AppToastCard(
      message: entry.message,
      title: entry.title,
      tone: entry.tone,
      icon: entry.icon,
      accentColorOverride: entry.usePrimaryAccent
          ? context.colors.primary
          : null,
      actionLabel: entry.actionLabel,
      onAction: entry.onAction == null ? null : widget.onAction,
      onDismiss: widget.onDismiss,
      maxWidth: widget.maxWidth,
      countdownListenable: countdown,
      enableGlass: widget.useGlass,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget card = _buildCard(context, _countdownController);
    final isGlassCard = widget.useGlass && context.isGlassEffectEnabled;

    if (widget.reduceMotion) return card;

    return AnimatedBuilder(
      animation: _enterCurve,
      builder: (context, child) {
        final t = _enterCurve.value.clamp(0.0, 1.0);
        final dy =
            (widget.enterFromTop
                ? -AppMotionDistances.toast
                : AppMotionDistances.toast) *
            (1.0 - t);
        final scale = isGlassCard
            ? (0.90 + 0.10 * t)
            : (AppMotionScales.dropdown + (1.0 - AppMotionScales.dropdown) * t);
        final transformed = Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            alignment: widget.cardAlignment,
            child: child,
          ),
        );
        // 玻璃卡片入场不套外层 Opacity / ImageFiltered SaveLayer，防止 BackdropFilter
        // 在动画帧内采样失效、落地瞬间闪变。
        if (isGlassCard) {
          return transformed;
        }
        final sigma = AppMotionBlurs.small * (1.0 - t);
        final clampedSigma = sigma.clamp(0.0, 24.0);
        return ImageFiltered(
          enabled: widget.entry.enableBlur && clampedSigma > 0.05,
          imageFilter: ImageFilter.blur(
            sigmaX: clampedSigma,
            sigmaY: clampedSigma,
          ),
          child: Opacity(opacity: t, child: transformed),
        );
      },
      child: card,
    );
  }
}

/// 声明宽屏主舞台（如中间画布）作为全局底部 Toast 的水平视觉居中锚点。
///
/// 在桌面三栏布局中，左侧导航轨与左右分栏宽度常不对称；包裹中间主舞台后，
/// 底部 Toast / 撤回弹窗将自动与主舞台正中对齐，切换全屏词库或窄屏时自动回退窗口居中。
class AppToastCenterAnchor extends StatefulWidget {
  final bool active;
  final Widget child;

  const AppToastCenterAnchor({
    super.key,
    this.active = true,
    required this.child,
  });

  @override
  State<AppToastCenterAnchor> createState() => _AppToastCenterAnchorState();
}

class _AppToastCenterAnchorState extends State<AppToastCenterAnchor> {
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant AppToastCenterAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      AppToastManager.instance.setPreferredCenterX(this, null);
    } else {
      _scheduleSync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleSync();
  }

  @override
  void dispose() {
    AppToastManager.instance.setPreferredCenterX(this, null);
    super.dispose();
  }

  void _scheduleSync() {
    if (_scheduled || !widget.active) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (!widget.active) {
        AppToastManager.instance.setPreferredCenterX(this, null);
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
      if (box == null ||
          !box.hasSize ||
          overlayBox == null ||
          !overlayBox.hasSize) {
        return;
      }
      final center = box.localToGlobal(
        Offset(box.size.width / 2, 0),
        ancestor: overlayBox,
      );
      AppToastManager.instance.setPreferredCenterX(this, center.dx);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.active) {
      _scheduleSync();
    }
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleSync();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}

class _ToastHeightReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeightChanged;

  const _ToastHeightReporter({required this.onHeightChanged, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderToastHeightReporter(onHeightChanged);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderToastHeightReporter renderObject,
  ) {
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderToastHeightReporter extends RenderProxyBox {
  ValueChanged<double> onHeightChanged;
  double? _lastReportedHeight;

  _RenderToastHeightReporter(this.onHeightChanged);

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height <= 0) return;
    if (_lastReportedHeight != null &&
        (height - _lastReportedHeight!).abs() <= 0.5) {
      return;
    }
    _lastReportedHeight = height;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) {
        onHeightChanged(height);
      }
    });
  }
}

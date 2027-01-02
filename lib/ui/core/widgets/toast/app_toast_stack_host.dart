part of '../app_toast.dart';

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
    final Widget content = AppLayoutSizeReporter(
      changeThreshold: 0.5,
      deferToPostFrame: true,
      ignoreNonPositiveHeight: true,
      onSizeChanged: (size) => _onItemHeightMeasured(entry.id, size.height),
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

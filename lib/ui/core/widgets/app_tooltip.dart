import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 全局工具提示协调器：实现“首次悬停防误触等待、相邻图标切换零延迟瞬切”。
///
/// - **Cold 态**：首次悬停等待 `450ms` 后以 `140ms smoothOut` 淡入 + 微位移出现；
/// - **Warm 态**：当任意 [AppTooltip] 正在展示或刚关闭不足 `400ms` 时，
///   鼠标移入下一个 [AppTooltip] 将以 `0ms` 延迟、零进入动画瞬时切换并静默关闭上一个；
/// - 任意全局指针按下、滚轮滚动或快捷键按下立即隐藏当前提示。
class AppTooltipCoordinator {
  AppTooltipCoordinator._();

  static final AppTooltipCoordinator instance = AppTooltipCoordinator._();

  /// 首次悬停防误触等待时长
  static const Duration defaultWaitDuration =
      AppMotionDurations.tooltipHoverWait;

  /// 关闭后维持 Warm 态的冷却窗口时长
  static const Duration cooldownDuration =
      AppMotionDurations.tooltipWarmCooldown;

  _AppTooltipState? _active;
  DateTime? _cooldownUntil;
  bool _globalListenersAttached = false;

  /// 当前是否处于 Warm 态（存在活跃提示或仍在冷却窗口内）
  bool get isWarm =>
      _active != null ||
      (_cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!));

  void _claim(_AppTooltipState next) {
    final prev = _active;
    if (prev != null && !identical(prev, next)) {
      prev._hideImmediately(releaseCoordinator: false);
    }
    _active = next;
    _cooldownUntil = null;
    _attachGlobalListeners();
  }

  void _release(_AppTooltipState state, {bool startCooldown = true}) {
    if (!identical(_active, state)) return;
    _active = null;
    if (startCooldown) {
      _cooldownUntil = DateTime.now().add(cooldownDuration);
    }
    _detachGlobalListeners();
  }

  void _attachGlobalListeners() {
    if (_globalListenersAttached) return;
    _globalListenersAttached = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleGlobalPointer);
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  void _detachGlobalListeners() {
    if (!_globalListenersAttached) return;
    _globalListenersAttached = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointer,
    );
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
  }

  void _handleGlobalPointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerScrollEvent) {
      dismissAll();
    }
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (event is KeyDownEvent) {
      dismissAll();
    }
    return false;
  }

  /// 关闭当前全部活跃的 [AppTooltip] 与原生 [Tooltip]。
  static void dismissAll() {
    final coord = instance;
    final active = coord._active;
    coord._active = null;
    coord._cooldownUntil = null;
    coord._detachGlobalListeners();
    active?._hideImmediately(releaseCoordinator: false);
    Tooltip.dismissAllToolTips();
  }

  @visibleForTesting
  void reset() {
    final active = _active;
    _active = null;
    _cooldownUntil = null;
    _detachGlobalListeners();
    active?._hideImmediately(releaseCoordinator: false);
  }
}

/// 零二次等待工具提示原子组件。
///
/// 接口对齐原生 [Tooltip]，外观直接继承 `Theme.of(context).tooltipTheme`，
/// 桌面端悬停受 [AppTooltipCoordinator] 统一协调，移动端默认不抢占自定义长按手势。
class AppTooltip extends StatefulWidget {
  final String message;
  final Widget child;
  final bool preferBelow;
  final double verticalOffset;
  final bool excludeFromSemantics;
  final Duration? waitDuration;
  final Duration? showDuration;
  final TooltipTriggerMode? triggerMode;

  const AppTooltip({
    super.key,
    required this.message,
    required this.child,
    this.preferBelow = true,
    this.verticalOffset = 8.0,
    this.excludeFromSemantics = false,
    this.waitDuration,
    this.showDuration,
    this.triggerMode,
  });

  @override
  State<AppTooltip> createState() => _AppTooltipState();
}

class _AppTooltipState extends State<AppTooltip>
    with SingleTickerProviderStateMixin {
  static const Duration _coldEnterDuration = AppMotionDurations.compactState;
  static const Duration _defaultShowDuration = AppMotionDurations.feedbackHold;

  // 与 Flutter RawTooltip 一致，鼠标只走悬停，避免长按抢走点击或拖拽。
  static const _triggerDevices = <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };

  final OverlayPortalController _portalController = OverlayPortalController();
  late final AnimationController _animController;
  late final CurvedAnimation _curved;

  Timer? _waitTimer;
  Timer? _autoHideTimer;
  bool _isVisible = false;
  bool _instantShow = false;
  bool _pointerInside = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: _coldEnterDuration,
    );
    _curved = CurvedAnimation(
      parent: _animController,
      curve: AppMotionCurves.smoothOut,
    );
  }

  @override
  void didUpdateWidget(covariant AppTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message.trim().isEmpty && _isVisible) {
      _hideImmediately(releaseCoordinator: true);
    } else if (_isVisible && widget.message != oldWidget.message) {
      // 文案变化时触发 OverlayPortal 重绘
      setState(() {});
    }
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _autoHideTimer?.cancel();
    AppTooltipCoordinator.instance._release(this, startCooldown: false);
    _curved.dispose();
    _animController.dispose();
    super.dispose();
  }

  void _handleMouseEnter(PointerEnterEvent event) {
    _pointerInside = true;
    if (widget.message.trim().isEmpty) return;
    if (widget.triggerMode == TooltipTriggerMode.manual) return;
    _waitTimer?.cancel();
    _autoHideTimer?.cancel();

    if (AppTooltipCoordinator.instance.isWarm) {
      _show(instant: true);
    } else {
      final delay =
          widget.waitDuration ?? AppTooltipCoordinator.defaultWaitDuration;
      if (delay <= Duration.zero) {
        _show(instant: false);
      } else {
        _waitTimer = Timer(delay, () {
          if (!mounted || !_pointerInside) return;
          _show(instant: false);
        });
      }
    }
  }

  void _handleMouseExit(PointerExitEvent event) {
    _pointerInside = false;
    _waitTimer?.cancel();
    _waitTimer = null;
    if (_isVisible) {
      _hideImmediately(releaseCoordinator: true);
    }
  }

  void _showFromTouch() {
    if (widget.message.trim().isEmpty) return;
    _waitTimer?.cancel();
    _autoHideTimer?.cancel();
    _show(instant: false);
  }

  void _handleTap() {
    _showFromTouch();
    _scheduleTouchDismiss();
  }

  void _scheduleTouchDismiss() {
    if (!_isVisible || _pointerInside) return;
    _autoHideTimer?.cancel();
    _autoHideTimer = Timer(widget.showDuration ?? _defaultShowDuration, () {
      if (!mounted) return;
      _hideImmediately(releaseCoordinator: true);
    });
  }

  void _show({required bool instant}) {
    if (!mounted || widget.message.trim().isEmpty) return;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    AppTooltipCoordinator.instance._claim(this);

    _isVisible = true;
    _instantShow = instant || reduceMotion;

    if (_instantShow) {
      _animController.value = 1.0;
    } else {
      _animController
        ..value = 0.0
        ..forward();
    }
    if (!_portalController.isShowing) {
      _portalController.show();
    } else {
      setState(() {});
    }
  }

  void _hideImmediately({required bool releaseCoordinator}) {
    _waitTimer?.cancel();
    _waitTimer = null;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (!_isVisible && !_portalController.isShowing) {
      if (releaseCoordinator) {
        AppTooltipCoordinator.instance._release(this);
      }
      return;
    }
    _isVisible = false;
    if (releaseCoordinator) {
      AppTooltipCoordinator.instance._release(this);
    }
    if (_portalController.isShowing) {
      _portalController.hide();
    }
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final anchorBox = context.findRenderObject() as RenderBox?;
    final overlayState = Overlay.maybeOf(context, rootOverlay: true);
    final overlayBox = overlayState?.context.findRenderObject() as RenderBox?;
    if (anchorBox == null ||
        !anchorBox.hasSize ||
        overlayBox == null ||
        !overlayBox.hasSize) {
      return const SizedBox.shrink();
    }

    final anchorTopLeft = anchorBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final anchorRect = anchorTopLeft & anchorBox.size;

    final theme = Theme.of(context);
    final tooltipTheme = theme.tooltipTheme;
    final colors = context.colors;

    final decoration =
        tooltipTheme.decoration ??
        BoxDecoration(
          color: colors.textPrimary,
          borderRadius: BorderRadius.circular(AppRadius.md),
        );
    final padding =
        tooltipTheme.padding ??
        const EdgeInsets.symmetric(
          horizontal: AppSpacing.smMd,
          vertical: AppSpacing.xsSm,
        );
    final textStyle =
        tooltipTheme.textStyle ??
        TextStyle(fontSize: 12, color: colors.cardBackground);

    final Widget bubble = IgnorePointer(
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: padding,
            decoration: decoration,
            child: Text(
              widget.message,
              style: textStyle,
              softWrap: true,
              textAlign: TextAlign.left,
            ),
          ),
        ),
      ),
    );

    Widget buildPositioned(double entranceProgress, Widget child) {
      return CustomSingleChildLayout(
        delegate: _AppTooltipPositionDelegate(
          targetRect: anchorRect,
          verticalOffset: widget.verticalOffset,
          preferBelow: widget.preferBelow,
          entranceProgress: entranceProgress,
        ),
        child: child,
      );
    }

    final Widget positionedBubble = _instantShow
        ? buildPositioned(1.0, bubble)
        : AnimatedBuilder(
            animation: _curved,
            builder: (context, child) {
              final t = _curved.value.clamp(0.0, 1.0);
              return buildPositioned(t, Opacity(opacity: t, child: child));
            },
            child: bubble,
          );

    return Positioned.fill(child: IgnorePointer(child: positionedBubble));
  }

  @override
  Widget build(BuildContext context) {
    Widget result = OverlayPortal(
      controller: _portalController,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: _buildOverlay,
      child: widget.child,
    );

    final hasMessage = widget.message.trim().isNotEmpty;
    final longPress = widget.triggerMode == TooltipTriggerMode.longPress;
    if (hasMessage &&
        (longPress || widget.triggerMode == TooltipTriggerMode.tap)) {
      result = GestureDetector(
        behavior: HitTestBehavior.translucent,
        supportedDevices: _triggerDevices,
        excludeFromSemantics: true,
        onLongPress: longPress ? _showFromTouch : null,
        onLongPressUp: longPress ? _scheduleTouchDismiss : null,
        onLongPressCancel: longPress ? _scheduleTouchDismiss : null,
        onTap: longPress ? null : _handleTap,
        child: result,
      );
    }

    result = MouseRegion(
      opaque: false,
      onEnter: _handleMouseEnter,
      onExit: _handleMouseExit,
      child: result,
    );

    if (hasMessage) {
      // TooltipVisibility(visible: false) 会跳过 Tooltip 内部的 RawTooltip 及其 Semantics：
      // 1) 在 !excludeFromSemantics 时显式挂载 Semantics(tooltip: ...)，保留平台语义识别；
      // 2) 向隐藏的 Tooltip 传入 excludeFromSemantics: true，使 Flutter 3.x 的
      //    find.byTooltip 直接匹配 Tooltip.message，同时彻底屏蔽原生弹出层与定时器冲突。
      if (!widget.excludeFromSemantics) {
        result = Semantics(tooltip: widget.message, child: result);
      }
      result = TooltipVisibility(
        visible: false,
        child: Tooltip(
          message: widget.message,
          preferBelow: widget.preferBelow,
          verticalOffset: widget.verticalOffset,
          excludeFromSemantics: true,
          child: result,
        ),
      );
    }

    return result;
  }
}

class _AppTooltipPositionDelegate extends SingleChildLayoutDelegate {
  static const double _viewportMargin = 8.0;

  final Rect targetRect;
  final double verticalOffset;
  final bool preferBelow;
  final double entranceProgress;

  const _AppTooltipPositionDelegate({
    required this.targetRect,
    required this.verticalOffset,
    required this.preferBelow,
    required this.entranceProgress,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    // 水平居中并钳制在视口左右 8px 内
    final maxX = (size.width - childSize.width - _viewportMargin).clamp(
      _viewportMargin,
      double.infinity,
    );
    final dx = (targetRect.center.dx - childSize.width / 2).clamp(
      _viewportMargin,
      maxX,
    );

    final belowY = targetRect.bottom + verticalOffset;
    final aboveY = targetRect.top - verticalOffset - childSize.height;
    final fitsBelow =
        belowY + childSize.height <= size.height - _viewportMargin;
    final fitsAbove = aboveY >= _viewportMargin;

    final bool placedBelow = preferBelow
        ? (fitsBelow || !fitsAbove)
        : (!fitsAbove && fitsBelow);
    final double resolvedY = placedBelow ? belowY : aboveY;

    final maxY = (size.height - childSize.height - _viewportMargin).clamp(
      _viewportMargin,
      double.infinity,
    );
    final double slideDy =
        (placedBelow ? -4.0 : 4.0) * (1.0 - entranceProgress);
    final double dy = resolvedY.clamp(_viewportMargin, maxY) + slideDy;

    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _AppTooltipPositionDelegate oldDelegate) =>
      oldDelegate.targetRect != targetRect ||
      oldDelegate.verticalOffset != verticalOffset ||
      oldDelegate.preferBelow != preferBelow ||
      oldDelegate.entranceProgress != entranceProgress;
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/layout/layout_controller.dart';

/// 移动端底部胶囊三合一创作入口的单个子页选项描述（纯数据，零业务耦合）
class MobileComposerDockOption {
  final StudioSidebarTab tab;
  final Key buttonKey;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool showBadge;

  const MobileComposerDockOption({
    required this.tab,
    required this.buttonKey,
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.showBadge = false,
  });
}

/// 移动端 Stage A 底部融合胶囊左侧三合一创作入口按钮：
/// - 短按：直接进入上次退出的创作子页（[activeTab]）；
/// - 长按：在按钮上方弹性召唤浮空毛玻璃子胶囊，列出 [options]；
///   - 长按后直接左右拖动手指并松手即可一气呵成选中并进入对应子页（带逐格触感反馈）；
///   - 长按后未拖动直接松手则保持浮层展开，可点击任意子按钮或点击外部空白关闭。
class MobileComposerDockSwitcher extends StatefulWidget {
  final StudioSidebarTab activeTab;
  final List<MobileComposerDockOption> options;
  final bool showBadge;
  final ValueChanged<StudioSidebarTab?>? onSelect;

  const MobileComposerDockSwitcher({
    super.key,
    required this.activeTab,
    required this.options,
    this.showBadge = false,
    this.onSelect,
  });

  @override
  State<MobileComposerDockSwitcher> createState() =>
      _MobileComposerDockSwitcherState();
}

class _MobileComposerDockSwitcherState extends State<MobileComposerDockSwitcher>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final GlobalKey _triggerKey = GlobalKey();
  final GlobalKey _popupKey = GlobalKey();
  final FocusNode _triggerFocusNode = FocusNode(
    debugLabel: 'mobile_composer_dock_trigger',
  );
  final FocusScopeNode _overlayFocusScopeNode = FocusScopeNode(
    debugLabel: 'mobile_composer_dock_overlay',
  );
  late List<GlobalKey> _itemKeys;

  late final AnimationController _animController;
  late final CurvedAnimation _openCurve;

  bool _isMenuVisible = false;
  bool _isClosing = false;
  bool _isPressed = false;
  bool _isHovered = false;
  bool _showFocusHighlight = false;
  bool _dragSelectionEngaged = false;
  int? _hoveredIndex;
  int? _keyboardFocusedIndex;
  Offset? _longPressStartGlobal;
  Rect _triggerRectInOverlay = Rect.zero;
  Size _overlaySize = Size.zero;

  /// 浮空子胶囊与内部 36px 触发按钮顶边的间距（含外层底栏 5px 上边距 + 11px 呼吸净空）
  static const double _popupGap = 16.0;
  static const double _popupHeight = 46.0;
  static const double _screenMargin = 12.0;
  static const double _dragEngageDistance = 12.0;

  @override
  void initState() {
    super.initState();
    _itemKeys = List<GlobalKey>.generate(
      widget.options.length,
      (_) => GlobalKey(),
    );
    _animController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      reverseDuration: AppMotionDurations.quick,
    );
    _openCurve = CurvedAnimation(
      parent: _animController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
  }

  @override
  void didUpdateWidget(covariant MobileComposerDockSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) {
      _itemKeys = List<GlobalKey>.generate(
        widget.options.length,
        (_) => GlobalKey(),
      );
      if (_hoveredIndex != null && _hoveredIndex! >= widget.options.length) {
        _hoveredIndex = null;
      }
      if (_keyboardFocusedIndex != null &&
          _keyboardFocusedIndex! >= widget.options.length) {
        _keyboardFocusedIndex = widget.options.isEmpty
            ? null
            : widget.options.length - 1;
      }
    }
  }

  @override
  void dispose() {
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    _overlayFocusScopeNode.dispose();
    _triggerFocusNode.dispose();
    _openCurve.dispose();
    _animController.dispose();
    super.dispose();
  }

  MobileComposerDockOption get _activeOption {
    for (final opt in widget.options) {
      if (opt.tab == widget.activeTab) return opt;
    }
    return widget.options.first;
  }

  int get _activeOptionIndex {
    final idx = widget.options.indexWhere((opt) => opt.tab == widget.activeTab);
    return idx >= 0 ? idx : 0;
  }

  RenderBox? _findOverlayBox() =>
      Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;

  Rect? _rectInOverlay(RenderBox? box, RenderBox? overlayBox) {
    if (box == null || !box.hasSize) return null;
    if (overlayBox != null && overlayBox.hasSize) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
      final bottomRight = box.localToGlobal(
        box.size.bottomRight(Offset.zero),
        ancestor: overlayBox,
      );
      return Rect.fromPoints(topLeft, bottomRight);
    }
    final topLeft = box.localToGlobal(Offset.zero);
    return topLeft & box.size;
  }

  ({Rect triggerRect, Size overlaySize}) _measureInOverlay() {
    final overlayBox = _findOverlayBox();
    final triggerBox =
        _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    final rect =
        _rectInOverlay(triggerBox, overlayBox) ?? _triggerRectInOverlay;
    final size = (overlayBox != null && overlayBox.hasSize)
        ? overlayBox.size
        : (_overlaySize.isEmpty ? MediaQuery.sizeOf(context) : _overlaySize);
    return (triggerRect: rect, overlaySize: size);
  }

  void _openMenu({required Offset longPressGlobal, bool fromKeyboard = false}) {
    if (widget.onSelect == null || widget.options.isEmpty) return;
    final measured = _measureInOverlay();
    _triggerRectInOverlay = measured.triggerRect;
    _overlaySize = measured.overlaySize;
    _longPressStartGlobal = longPressGlobal;
    _dragSelectionEngaged = false;
    _hoveredIndex = null;
    _keyboardFocusedIndex = fromKeyboard ? _activeOptionIndex : null;
    _isClosing = false;
    _isMenuVisible = true;
    AppHaptics.medium();
    if (!_overlayController.isShowing) {
      _overlayController.show();
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isMenuVisible && !_isClosing) {
        _overlayFocusScopeNode.requestFocus();
      }
    });
    if (AppMotion.shouldReduceMotion(context)) {
      _animController.value = 1.0;
    } else {
      _animController.forward(from: 0.0);
    }
  }

  Future<void> _closeMenu({
    bool immediate = false,
    bool restoreFocus = false,
  }) async {
    if (!_isMenuVisible && !_overlayController.isShowing) return;
    final shouldRestoreFocus = restoreFocus || _overlayFocusScopeNode.hasFocus;
    _isClosing = true;
    _dragSelectionEngaged = false;
    _longPressStartGlobal = null;
    if (mounted) {
      setState(() {
        _hoveredIndex = null;
        _keyboardFocusedIndex = null;
      });
    }
    if (immediate || AppMotion.shouldReduceMotion(context)) {
      _animController.value = 0.0;
    } else {
      try {
        await _animController.reverse();
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'MobileComposerDockSwitcher',
          operation: 'closeMenuReverseAnimation',
          error: e,
          stackTrace: st,
        );
      }
    }
    if (!mounted) return;
    // 若在退场期间被再次打开，不得误隐藏新浮层
    if (!_isClosing) return;
    _isMenuVisible = false;
    _isClosing = false;
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    if (shouldRestoreFocus && _triggerFocusNode.canRequestFocus) {
      _triggerFocusNode.requestFocus();
    }
    setState(() {});
  }

  void _handleShortTap() {
    if (widget.onSelect == null) return;
    if (_isMenuVisible) {
      unawaited(_closeMenu());
      return;
    }
    AppHaptics.selection();
    widget.onSelect?.call(null);
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    _openMenu(longPressGlobal: details.globalPosition);
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_isMenuVisible || _isClosing) return;
    final pos = details.globalPosition;
    final start = _longPressStartGlobal ?? pos;
    if (!_dragSelectionEngaged) {
      final delta = pos - start;
      if (delta.distance < _dragEngageDistance) {
        return;
      }
      _dragSelectionEngaged = true;
    }

    final hit = _hitTestOptionIndex(pos);
    if (hit != _hoveredIndex) {
      if (hit != null) {
        AppHaptics.selection();
      }
      setState(() => _hoveredIndex = hit);
    }
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    if (!_isMenuVisible || _isClosing) return;
    if (!_dragSelectionEngaged) {
      // 用户仅长按唤出菜单并未拖动：保留浮层以便后续点选
      return;
    }
    final chosenIndex =
        _hoveredIndex ?? _hitTestOptionIndex(details.globalPosition);
    if (chosenIndex != null &&
        chosenIndex >= 0 &&
        chosenIndex < widget.options.length) {
      final chosenTab = widget.options[chosenIndex].tab;
      unawaited(_closeMenu(immediate: true));
      widget.onSelect?.call(chosenTab);
    } else {
      unawaited(_closeMenu());
    }
  }

  void _handleLongPressCancel() {
    if (_isPressed && mounted) {
      setState(() => _isPressed = false);
    }
  }

  /// 根据手指全局坐标计算命中的选项下标：
  /// 垂直方向采用宽松吸附带（覆盖浮空胶囊上方至主按钮下方），
  /// 允许用户单手直接在原按钮行左右滑动拇指即可精准切换选项。
  int? _hitTestOptionIndex(Offset globalPos) {
    if (widget.options.isEmpty) return null;

    final overlayBox = _findOverlayBox();
    final pos = (overlayBox != null && overlayBox.hasSize)
        ? overlayBox.globalToLocal(globalPos)
        : globalPos;
    final popupBox = _popupKey.currentContext?.findRenderObject() as RenderBox?;
    final popupRect = _rectInOverlay(popupBox, overlayBox);
    final triggerRect = _measureInOverlay().triggerRect;
    final bandTop = popupRect != null
        ? popupRect.top - 72.0
        : triggerRect.top - _popupGap - _popupHeight - 72.0;
    final bandBottom = triggerRect.bottom + 56.0;

    if (pos.dy < bandTop || pos.dy > bandBottom) {
      return null;
    }

    // 优先使用各子按钮在 Overlay 坐标系下的真实边界
    final rects = <Rect>[];
    for (final key in _itemKeys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      final rect = _rectInOverlay(box, overlayBox);
      if (rect != null) {
        rects.add(rect);
      }
    }
    if (rects.length == widget.options.length) {
      final minX = rects.first.left - 36.0;
      final maxX = rects.last.right + 36.0;
      if (pos.dx < minX || pos.dx > maxX) {
        return null;
      }
      // 粘滞命中：当前悬停项优先保留半个间隙容差，
      // 防止手指停在相邻按钮接缝附近时滑块与触感来回抖动。
      final stickyIdx = _hoveredIndex;
      if (stickyIdx != null && stickyIdx >= 0 && stickyIdx < rects.length) {
        final stickyRect = rects[stickyIdx];
        if (pos.dx >= stickyRect.left - 6.0 &&
            pos.dx <= stickyRect.right + 6.0) {
          return stickyIdx;
        }
      }
      var nearestIdx = 0;
      var nearestDist = double.infinity;
      for (var i = 0; i < rects.length; i++) {
        final rect = rects[i];
        if (pos.dx >= rect.left && pos.dx <= rect.right) {
          return i;
        }
        final dist = (pos.dx - rect.center.dx).abs();
        if (dist < nearestDist) {
          nearestDist = dist;
          nearestIdx = i;
        }
      }
      return nearestIdx;
    }

    // 兜底：若刚弹出的首帧尚未布局完成，按按钮左侧横向偏移划分槽位
    final relX = pos.dx - (triggerRect.left - 8.0);
    const fallbackSlotWidth = 78.0;
    final idx = (relX / fallbackSlotWidth).floor();
    if (idx < 0 || idx >= widget.options.length) {
      return idx.clamp(0, widget.options.length - 1);
    }
    return idx;
  }

  void _selectOptionByTap(StudioSidebarTab tab, {bool restoreFocus = false}) {
    AppHaptics.selection();
    unawaited(_closeMenu(immediate: true, restoreFocus: restoreFocus));
    widget.onSelect?.call(tab);
  }

  void _moveKeyboardSelection(int delta) {
    if (widget.options.isEmpty) return;
    final current = _keyboardFocusedIndex ?? _activeOptionIndex;
    final next = (current + delta) % widget.options.length;
    final normalized = next < 0 ? next + widget.options.length : next;
    if (_keyboardFocusedIndex != normalized) {
      AppHaptics.selection();
      setState(() {
        _dragSelectionEngaged = false;
        _hoveredIndex = null;
        _keyboardFocusedIndex = normalized;
      });
    }
  }

  void _jumpKeyboardSelection(int index) {
    if (widget.options.isEmpty) return;
    final clamped = index.clamp(0, widget.options.length - 1);
    if (_keyboardFocusedIndex != clamped) {
      AppHaptics.selection();
      setState(() {
        _dragSelectionEngaged = false;
        _hoveredIndex = null;
        _keyboardFocusedIndex = clamped;
      });
    }
  }

  void _activateKeyboardSelection() {
    if (widget.options.isEmpty) return;
    final idx = (_keyboardFocusedIndex ?? _activeOptionIndex).clamp(
      0,
      widget.options.length - 1,
    );
    _selectOptionByTap(widget.options[idx].tab, restoreFocus: true);
  }

  Widget _buildOverlay(BuildContext context) {
    final measured = _measureInOverlay();
    final triggerRect = measured.triggerRect.isEmpty
        ? _triggerRectInOverlay
        : measured.triggerRect;
    final mediaPadding = MediaQuery.paddingOf(context);
    // 拖动中按真实命中索引驱动滑块（拖离感应区为 -1 隐藏滑块）；未拖动时优先跟随键盘焦点，否则停在当前页签
    final activeSliderIndex = _dragSelectionEngaged
        ? (_hoveredIndex ?? -1)
        : (_keyboardFocusedIndex ?? _activeOptionIndex);

    // 初次打开时焦点在作用域本身，快捷键必须位于其事件冒泡路径上。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            unawaited(_closeMenu(restoreFocus: true)),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _moveKeyboardSelection(1),
        const SingleActivator(LogicalKeyboardKey.home): () =>
            _jumpKeyboardSelection(0),
        const SingleActivator(LogicalKeyboardKey.end): () =>
            _jumpKeyboardSelection(widget.options.length - 1),
        const SingleActivator(LogicalKeyboardKey.enter):
            _activateKeyboardSelection,
        const SingleActivator(LogicalKeyboardKey.space):
            _activateKeyboardSelection,
      },
      child: FocusScope(
        node: _overlayFocusScopeNode,
        autofocus: true,
        child: Stack(
          children: [
            // 点击浮层外空白处时关闭并吸收点击，防止穿透误触底层按钮
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_closeMenu()),
              ),
            ),
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _MobileComposerPopupLayoutDelegate(
                  triggerRect: triggerRect,
                  popupGap: _popupGap,
                  screenMargin: _screenMargin,
                  mediaPadding: mediaPadding,
                ),
                child: AnimatedBuilder(
                  animation: _openCurve,
                  builder: (context, child) {
                    final curved = _openCurve.value.clamp(0.0, 1.0);
                    final scale = 0.92 + 0.08 * curved;
                    final translateY = AppMotionDistances.base * (1.0 - curved);
                    return Transform.translate(
                      offset: Offset(0, translateY),
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.bottomLeft,
                        child: child,
                      ),
                    );
                  },
                  child: AppFloatingDock(
                    key: _popupKey,
                    surface: AppFloatingDockSurface.glassDock,
                    radius: AppRadius.pill,
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    revealOpacity: _animController,
                    groupedBackdrop: false,
                    child: AppSlidingSelectionBar(
                      selectedIndex: activeSliderIndex,
                      spacing: 2,
                      indicatorDecorationBuilder: (context, _) {
                        final colors = context.colors;
                        return BoxDecoration(
                          color: colors.primaryTint,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        );
                      },
                      children: [
                        for (var i = 0; i < widget.options.length; i++)
                          _buildPopupOption(
                            context,
                            i,
                            widget.options[i],
                            isSelected: activeSliderIndex == i,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopupOption(
    BuildContext context,
    int index,
    MobileComposerDockOption option, {
    required bool isSelected,
  }) {
    final colors = context.colors;
    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final colorDuration = disableAnimations
        ? Duration.zero
        : AppMotionDurations.quick;
    final unselectedFg = colors.textSecondary;
    final selectedFg = colors.textPrimary;
    final selectedIconFg = colors.primary;

    return KeyedSubtree(
      key: _itemKeys[index],
      child: AppTactileSurface(
        key: option.buttonKey,
        tier: AppTactileTier.button,
        onTap: () => _selectOptionByTap(option.tab),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        semanticButton: true,
        semanticSelected: isSelected,
        child: Padding(
          padding: AppPillMetrics.paddingForContent(
            fontSize: 12.5,
            lineHeight: 1.2,
            vertical: 6.5,
            normalHorizontal: AppSpacing.sm,
            leadingIconSize: 16.0,
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: isSelected ? 1.0 : 0.0),
            duration: colorDuration,
            curve: AppMotionCurves.smoothOut,
            builder: (context, t, _) {
              final fg = Color.lerp(unselectedFg, selectedFg, t) ?? selectedFg;
              final iconFg =
                  Color.lerp(unselectedFg, selectedIconFg, t) ?? selectedIconFg;
              return AppIconLabel(
                leading: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      isSelected ? option.activeIcon : option.icon,
                      size: 16,
                      color: iconFg,
                    ),
                    if (option.showBadge)
                      Positioned(
                        top: -2,
                        right: -3,
                        child: Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: context.isDarkMode
                                  ? colors.elevatedBackground
                                  : colors.cardBackground,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                label: option.label,
                gap: 5,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = _activeOption;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final isEnabled = widget.onSelect != null;
    final isHighlighted = _isMenuVisible && !_isClosing;
    final iconColor =
        isHighlighted ||
            (active.tab == StudioSidebarTab.reference && widget.showBadge)
        ? colors.primary
        : colors.textPrimary;

    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: _buildOverlay,
      child: AppTooltip(
        message: active.label,
        child: Semantics(
          button: true,
          enabled: isEnabled,
          label: active.label,
          expanded: isHighlighted,
          child: FocusableActionDetector(
            focusNode: _triggerFocusNode,
            enabled: isEnabled,
            mouseCursor: isEnabled
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            onShowHoverHighlight: (hovered) {
              if (_isHovered != hovered) {
                setState(() => _isHovered = hovered);
              }
            },
            onShowFocusHighlight: (focused) {
              if (_showFocusHighlight != focused) {
                setState(() => _showFocusHighlight = focused);
              }
            },
            shortcuts: isEnabled
                ? const <ShortcutActivator, Intent>{
                    SingleActivator(LogicalKeyboardKey.arrowUp):
                        _OpenMobileDockMenuIntent(),
                    SingleActivator(LogicalKeyboardKey.arrowDown):
                        _OpenMobileDockMenuIntent(),
                  }
                : null,
            actions: isEnabled
                ? <Type, Action<Intent>>{
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        _handleShortTap();
                        return null;
                      },
                    ),
                    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
                      onInvoke: (_) {
                        _handleShortTap();
                        return null;
                      },
                    ),
                    _OpenMobileDockMenuIntent:
                        CallbackAction<_OpenMobileDockMenuIntent>(
                          onInvoke: (_) {
                            _openMenu(
                              longPressGlobal: Offset.zero,
                              fromKeyboard: true,
                            );
                            return null;
                          },
                        ),
                  }
                : null,
            child: GestureDetector(
              key: const Key('mobile_open_composer_button'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) {
                if (!_isPressed) setState(() => _isPressed = true);
              },
              onTapUp: (_) {
                if (_isPressed) setState(() => _isPressed = false);
              },
              onTapCancel: () {
                if (_isPressed) setState(() => _isPressed = false);
              },
              onTap: _handleShortTap,
              onLongPressStart: _handleLongPressStart,
              onLongPressMoveUpdate: _handleLongPressMoveUpdate,
              onLongPressEnd: _handleLongPressEnd,
              onLongPressCancel: _handleLongPressCancel,
              child: AnimatedScale(
                scale: (!reduceMotion && (_isPressed || isHighlighted))
                    ? 0.92
                    : 1.0,
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.mobileDockPressScale,
                ),
                curve: AppMotion.resolveCurve(
                  context,
                  AppMotionCurves.decelerate,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      key: _triggerKey,
                      duration: AppMotion.resolveDuration(
                        context,
                        AppMotionDurations.compactState,
                      ),
                      curve: AppMotion.resolveCurve(
                        context,
                        AppMotionCurves.decelerate,
                      ),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isHighlighted
                            ? colors.primaryTint
                            : (_isPressed
                                  ? colors.textPrimary.withValues(
                                      alpha: AppOpacity.tintSubtle,
                                    )
                                  : (_isHovered && isEnabled
                                        ? colors.textPrimary.withValues(
                                            alpha: AppOpacity.hoverSubtleDark,
                                          )
                                        : Colors.transparent)),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      foregroundDecoration: (_showFocusHighlight && isEnabled)
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                              border: Border.all(
                                color: colors.borderFocus,
                                width: 2.0,
                              ),
                            )
                          : null,
                      child: Center(
                        child: AppIconSwap(
                          swapKey: active.tab,
                          enableBlur: false,
                          child: Icon(
                            active.showBadge ? active.activeIcon : active.icon,
                            key: ValueKey(active.tab),
                            size: 19,
                            color: iconColor,
                          ),
                        ),
                      ),
                    ),
                    if (widget.showBadge)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: IgnorePointer(
                          child: Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: context.isDarkMode
                                    ? colors.elevatedBackground
                                    : colors.cardBackground,
                                width: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenMobileDockMenuIntent extends Intent {
  const _OpenMobileDockMenuIntent();
}

class _MobileComposerPopupLayoutDelegate extends SingleChildLayoutDelegate {
  final Rect triggerRect;
  final double popupGap;
  final double screenMargin;
  final EdgeInsets mediaPadding;

  const _MobileComposerPopupLayoutDelegate({
    required this.triggerRect,
    required this.popupGap,
    required this.screenMargin,
    required this.mediaPadding,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(
      0.0,
      constraints.maxWidth -
          mediaPadding.left -
          mediaPadding.right -
          screenMargin * 2,
    );
    final maxHeight = math.max(
      0.0,
      constraints.maxHeight -
          mediaPadding.top -
          mediaPadding.bottom -
          screenMargin * 2,
    );
    return BoxConstraints(
      minWidth: 0,
      maxWidth: maxWidth,
      minHeight: 0,
      maxHeight: maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minLeft = mediaPadding.left + screenMargin;
    final maxLeft = math.max(
      minLeft,
      size.width - mediaPadding.right - screenMargin - childSize.width,
    );
    final dx = (triggerRect.left - 6.0).clamp(minLeft, maxLeft);

    final minTop = mediaPadding.top + screenMargin;
    final maxTop = math.max(
      minTop,
      size.height - mediaPadding.bottom - screenMargin - childSize.height,
    );
    final dy = (triggerRect.top - popupGap - childSize.height).clamp(
      minTop,
      maxTop,
    );
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(
    covariant _MobileComposerPopupLayoutDelegate oldDelegate,
  ) =>
      oldDelegate.triggerRect != triggerRect ||
      oldDelegate.popupGap != popupGap ||
      oldDelegate.screenMargin != screenMargin ||
      oldDelegate.mediaPadding != mediaPadding;
}

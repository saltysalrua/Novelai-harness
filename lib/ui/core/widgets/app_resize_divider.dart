import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

class _ResizeStepIntent extends Intent {
  final double delta;

  const _ResizeStepIntent(this.delta);
}

class _ResizeResetIntent extends Intent {
  const _ResizeResetIntent();
}

class _DismissResizeControlsIntent extends Intent {
  const _DismissResizeControlsIntent();
}

/// 统一可拖拽分割调节手柄 (AppResizeDivider)
///
/// 代码证据出处：
/// - `resizable_split_view.dart` (三栏横向分割拖拽条)
/// - `prompt_resize_handle.dart` (PromptResizeHandle 提示词输入区纵向调节手柄)
///
/// 核心职责：
/// 参数化方向 `Axis.horizontal | Axis.vertical`，统一鼠标悬停反馈、`SystemMouseCursors` 方向光标、
/// 拖拽手势、双击重置、键盘方向键步进 (`24px` / `Shift` `72px`)、`Enter`/`Home` 重置，
/// 以及键盘聚焦或单击时浮现的单指针步进与重置工具条 (WCAG 2.2 SC 2.1.1 & SC 2.5.7)。
class AppResizeDivider extends StatefulWidget {
  /// 拖拽方向；[Axis.vertical] 为上下拉伸，[Axis.horizontal] 为左右拉伸
  final Axis axis;

  /// 拖拽或步进位移更新回调 (传入对应轴向的 delta)
  final ValueChanged<double> onDelta;

  /// 双击或按键重置回调 (可选)
  final VoidCallback? onReset;

  /// 拖拽开始回调 (可选)
  final VoidCallback? onDragStart;

  /// 拖拽或步进结束回调 (可选)
  final VoidCallback? onDragEnd;

  /// 悬停提示文案 (可选)
  final String? tooltip;

  /// 无障碍语义标签 (缺省回退至 [tooltip] 或方向默认文案)
  final String? semanticLabel;

  /// 交互热区厚度 (即垂直时的 height 或水平时的 width)，默认 12.0
  final double hitThickness;

  /// 默认手柄指示条长度，默认 28.0
  final double initialHandleSize;

  /// 悬停/拖拽展开时的指示条长度，默认 42.0
  final double expandedHandleSize;

  /// 手柄指示条厚度，默认 3.5
  final double handleThickness;

  /// 键盘方向键 / 单指针按钮每次调节步长，默认 24.0
  final double stepSize;

  /// 按住 Shift + 方向键的大步长，默认 72.0
  final double largeStepSize;

  /// 是否启用交互与键盘聚焦 (如侧栏折叠时置为 false 移出 Tab 顺序)
  final bool enabled;

  /// 常态（非悬停、非拖拽、非聚焦）下是否显示手柄指示条，默认 true；
  /// 设为 false 时平时保持透明隐藏，仅在悬停、拖拽或键盘聚焦时显现。
  final bool showIdleHandle;

  /// 可选外部焦点节点
  final FocusNode? focusNode;

  const AppResizeDivider({
    super.key,
    this.axis = Axis.vertical,
    required this.onDelta,
    this.onReset,
    this.onDragStart,
    this.onDragEnd,
    this.tooltip,
    this.semanticLabel,
    this.hitThickness = 12.0,
    this.initialHandleSize = 28.0,
    this.expandedHandleSize = 42.0,
    this.handleThickness = 3.5,
    this.stepSize = 24.0,
    this.largeStepSize = 72.0,
    this.enabled = true,
    this.showIdleHandle = true,
    this.focusNode,
  });

  @override
  State<AppResizeDivider> createState() => _AppResizeDividerState();
}

class _AppResizeDividerState extends State<AppResizeDivider> {
  final GlobalKey _dividerKey = GlobalKey();
  final OverlayPortalController _overlayController = OverlayPortalController();
  final Object _tapRegionGroupId = Object();

  Timer? _doubleTapTimer;
  bool _isHovered = false;
  bool _isFocused = false;
  bool _isBarFocused = false;
  bool _isTapPinned = false;
  bool _showFocusHighlight = false;
  bool _isDragging = false;

  bool get _shouldShowBar =>
      widget.enabled &&
      !_isDragging &&
      (_showFocusHighlight || _isBarFocused || _isTapPinned);

  @override
  void didUpdateWidget(covariant AppResizeDivider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _cancelDoubleTapWindow();
      _isHovered = false;
      _isFocused = false;
      _isBarFocused = false;
      _isTapPinned = false;
      _showFocusHighlight = false;
      _isDragging = false;
      _hideBarImmediately();
    }
  }

  @override
  void dispose() {
    _cancelDoubleTapWindow();
    super.dispose();
  }

  void _cancelDoubleTapWindow() {
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;
  }

  void _setOverlayVisible(bool visible) {
    void apply() {
      if (!mounted) return;
      if (visible) {
        if (_shouldShowBar &&
            !_overlayController.isShowing &&
            Overlay.maybeOf(context) != null) {
          _overlayController.show();
        }
      } else {
        if (!_shouldShowBar && _overlayController.isShowing) {
          _overlayController.hide();
        }
      }
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  void _hideBarImmediately() {
    if (_overlayController.isShowing) {
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!_shouldShowBar && _overlayController.isShowing) {
            _overlayController.hide();
          }
        });
      } else {
        _overlayController.hide();
      }
    }
  }

  void _syncBarVisibility() {
    if (_shouldShowBar) {
      _setOverlayVisible(true);
      return;
    }
    _hideBarImmediately();
  }

  void _applyStep(double delta) {
    if (!widget.enabled) return;
    widget.onDelta(delta);
    widget.onDragEnd?.call();
  }

  void _applyReset() {
    if (!widget.enabled) return;
    widget.onReset?.call();
  }

  void _dismissControls() {
    _cancelDoubleTapWindow();
    if (_isTapPinned) {
      setState(() => _isTapPinned = false);
    }
    _syncBarVisibility();
  }

  void _handleTap() {
    if (!widget.enabled) return;
    if (widget.onReset != null && _doubleTapTimer != null) {
      _cancelDoubleTapWindow();
      _dismissControls();
      _applyReset();
      return;
    }
    if (widget.onReset != null) {
      _cancelDoubleTapWindow();
      _doubleTapTimer = Timer(kDoubleTapTimeout, () {
        _doubleTapTimer = null;
      });
    }
    setState(() => _isTapPinned = !_isTapPinned);
    _syncBarVisibility();
  }

  Map<ShortcutActivator, Intent> _buildShortcuts() {
    final isVertical = widget.axis == Axis.vertical;
    return <ShortcutActivator, Intent>{
      if (isVertical) ...{
        const SingleActivator(LogicalKeyboardKey.arrowUp): _ResizeStepIntent(
          -widget.stepSize,
        ),
        const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true):
            _ResizeStepIntent(-widget.largeStepSize),
        const SingleActivator(LogicalKeyboardKey.arrowDown): _ResizeStepIntent(
          widget.stepSize,
        ),
        const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true):
            _ResizeStepIntent(widget.largeStepSize),
      } else ...{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _ResizeStepIntent(
          -widget.stepSize,
        ),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true):
            _ResizeStepIntent(-widget.largeStepSize),
        const SingleActivator(LogicalKeyboardKey.arrowRight): _ResizeStepIntent(
          widget.stepSize,
        ),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
            _ResizeStepIntent(widget.largeStepSize),
      },
      if (widget.onReset != null) ...{
        const SingleActivator(LogicalKeyboardKey.enter):
            const _ResizeResetIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            const _ResizeResetIntent(),
        const SingleActivator(LogicalKeyboardKey.home):
            const _ResizeResetIntent(),
      },
      const SingleActivator(LogicalKeyboardKey.escape):
          const _DismissResizeControlsIntent(),
    };
  }

  Map<Type, Action<Intent>> _buildActions() {
    return <Type, Action<Intent>>{
      _ResizeStepIntent: CallbackAction<_ResizeStepIntent>(
        onInvoke: (intent) {
          _applyStep(intent.delta);
          return null;
        },
      ),
      _ResizeResetIntent: CallbackAction<_ResizeResetIntent>(
        onInvoke: (_) {
          _applyReset();
          return null;
        },
      ),
      _DismissResizeControlsIntent:
          CallbackAction<_DismissResizeControlsIntent>(
            onInvoke: (_) {
              _dismissControls();
              return null;
            },
          ),
    };
  }

  Widget _buildFloatingControls(BuildContext overlayContext) {
    final dividerBox =
        _dividerKey.currentContext?.findRenderObject() as RenderBox?;
    if (dividerBox == null || !dividerBox.hasSize) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final l10n = context.maybeL10n;
    final isVertical = widget.axis == Axis.vertical;
    final hasReset = widget.onReset != null;
    final screenSize = MediaQuery.sizeOf(overlayContext);

    final double barWidth = hasReset ? 92.0 : 64.0;
    const double barHeight = 32.0;

    final dividerTopLeft = dividerBox.localToGlobal(Offset.zero);
    final dividerRect = dividerTopLeft & dividerBox.size;

    final double rawLeft = dividerRect.center.dx - barWidth / 2;
    final double rawTop = isVertical
        ? (dividerRect.top - barHeight - 4.0 >= 8.0
              ? dividerRect.top - barHeight - 4.0
              : dividerRect.bottom + 4.0)
        : dividerRect.center.dy - barHeight / 2;

    final double clampedLeft = rawLeft.clamp(
      8.0,
      math.max(8.0, screenSize.width - barWidth - 8.0),
    );
    final double clampedTop = rawTop.clamp(
      8.0,
      math.max(8.0, screenSize.height - barHeight - 8.0),
    );

    final decreaseLabel = l10n?.resizeDecreaseTooltip ?? 'Decrease size';
    final resetLabel = l10n?.resizeResetTooltip ?? 'Reset size';
    final increaseLabel = l10n?.resizeIncreaseTooltip ?? 'Increase size';

    return Positioned(
      left: clampedLeft,
      top: clampedTop,
      child: TapRegion(
        groupId: _tapRegionGroupId,
        onTapOutside: (_) => _dismissControls(),
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (hasFocus) {
            _isBarFocused = hasFocus;
            _syncBarVisibility();
          },
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: colors.borderDefault),
                boxShadow: context.shadowElevated,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('resize_step_decrease'),
                    icon: isVertical
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.chevron_left_rounded,
                    tooltip: decreaseLabel,
                    size: 24,
                    iconSize: 16,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: () => _applyStep(-widget.stepSize),
                  ),
                  if (hasReset) ...[
                    const SizedBox(width: AppSpacing.xxs),
                    AppIconButton(
                      key: const Key('resize_step_reset'),
                      icon: Icons.restart_alt_rounded,
                      tooltip: resetLabel,
                      size: 24,
                      iconSize: 14,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: _applyReset,
                    ),
                  ],
                  const SizedBox(width: AppSpacing.xxs),
                  AppIconButton(
                    key: const Key('resize_step_increase'),
                    icon: isVertical
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.chevron_right_rounded,
                    tooltip: increaseLabel,
                    size: 24,
                    iconSize: 16,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: () => _applyStep(widget.stepSize),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isVertical = widget.axis == Axis.vertical;

    final defaultTooltip = isVertical
        ? (context.maybeL10n?.promptResizeTooltip ?? '上下拖动调节高度 (双击重置)')
        : (context.maybeL10n?.commonResizeWidth ?? '左右拖动调整宽度 (双击重置)');

    final cursor = widget.enabled
        ? (isVertical
              ? SystemMouseCursors.resizeUpDown
              : SystemMouseCursors.resizeLeftRight)
        : SystemMouseCursors.basic;

    final isActive =
        widget.enabled &&
        (_isHovered || _isDragging || _isFocused || _isTapPinned);
    final showHandle = widget.showIdleHandle || isActive || _showFocusHighlight;
    final handleLength = isActive
        ? widget.expandedHandleSize
        : widget.initialHandleSize;

    final handleColor = _isDragging || _showFocusHighlight
        ? colors.borderFocus
        : (isActive
              ? colors.primary.withValues(alpha: AppOpacity.mutedFill)
              : colors.borderHover);

    final Widget handle = showHandle
        ? Center(
            child: AnimatedContainer(
              // 悬停与拖拽反馈必须瞬时生效，不对手柄尺寸和颜色做补间。
              duration: Duration.zero,
              width: isVertical ? handleLength : widget.handleThickness,
              height: isVertical ? widget.handleThickness : handleLength,
              decoration: BoxDecoration(
                color: handleColor,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
          )
        : const SizedBox.shrink();

    Widget content = Container(
      key: _dividerKey,
      width: isVertical ? null : widget.hitThickness,
      height: isVertical ? widget.hitThickness : null,
      alignment: Alignment.center,
      color: Colors.transparent,
      child: handle,
    );

    content = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: (_showFocusHighlight && widget.enabled)
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: colors.borderFocus, width: 2.0),
            )
          : const BoxDecoration(),
      child: content,
    );

    final canVerticalDrag = widget.enabled && isVertical;
    final canHorizontalDrag = widget.enabled && !isVertical;
    content = GestureDetector(
      behavior: widget.enabled
          ? HitTestBehavior.opaque
          : HitTestBehavior.deferToChild,
      onTap: widget.enabled ? _handleTap : null,
      onVerticalDragStart: canVerticalDrag
          ? (_) {
              _cancelDoubleTapWindow();
              setState(() {
                _isDragging = true;
                _isTapPinned = false;
              });
              _hideBarImmediately();
              widget.onDragStart?.call();
            }
          : null,
      onVerticalDragUpdate: canVerticalDrag
          ? (details) => widget.onDelta(details.delta.dy)
          : null,
      onVerticalDragEnd: canVerticalDrag
          ? (_) {
              setState(() => _isDragging = false);
              widget.onDragEnd?.call();
              _syncBarVisibility();
            }
          : null,
      onVerticalDragCancel: canVerticalDrag
          ? () {
              setState(() => _isDragging = false);
              widget.onDragEnd?.call();
              _syncBarVisibility();
            }
          : null,
      onHorizontalDragStart: canHorizontalDrag
          ? (_) {
              _cancelDoubleTapWindow();
              setState(() {
                _isDragging = true;
                _isTapPinned = false;
              });
              _hideBarImmediately();
              widget.onDragStart?.call();
            }
          : null,
      onHorizontalDragUpdate: canHorizontalDrag
          ? (details) => widget.onDelta(details.delta.dx)
          : null,
      onHorizontalDragEnd: canHorizontalDrag
          ? (_) {
              setState(() => _isDragging = false);
              widget.onDragEnd?.call();
              _syncBarVisibility();
            }
          : null,
      onHorizontalDragCancel: canHorizontalDrag
          ? () {
              setState(() => _isDragging = false);
              widget.onDragEnd?.call();
              _syncBarVisibility();
            }
          : null,
      child: content,
    );

    content = TapRegion(
      enabled: widget.enabled,
      groupId: _tapRegionGroupId,
      onTapOutside: widget.enabled
          ? (_) {
              if (_isTapPinned) {
                _dismissControls();
              }
            }
          : null,
      child: content,
    );

    content = FocusableActionDetector(
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      mouseCursor: widget.enabled ? cursor : MouseCursor.defer,
      shortcuts: widget.enabled ? _buildShortcuts() : null,
      actions: widget.enabled ? _buildActions() : null,
      onFocusChange: (hasFocus) {
        if (!widget.enabled) return;
        if (_isFocused != hasFocus) {
          setState(() => _isFocused = hasFocus);
        }
        if (!hasFocus && _showFocusHighlight) {
          setState(() => _showFocusHighlight = false);
        }
        _syncBarVisibility();
      },
      onShowFocusHighlight: (show) {
        if (!widget.enabled) return;
        if (_showFocusHighlight != show) {
          setState(() => _showFocusHighlight = show);
          _syncBarVisibility();
        }
      },
      onShowHoverHighlight: (hovered) {
        final next = widget.enabled && hovered;
        if (_isHovered != next) {
          setState(() => _isHovered = next);
        }
      },
      child: content,
    );

    final tooltipMsg = widget.tooltip ?? defaultTooltip;
    if (tooltipMsg.isNotEmpty) {
      content = AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: tooltipMsg,
        waitDuration: AppMotionDurations.tooltipChromeDelay,
        excludeFromSemantics: true,
        child: content,
      );
    }

    final effectiveSemanticLabel =
        (widget.semanticLabel != null && widget.semanticLabel!.isNotEmpty)
        ? widget.semanticLabel!
        : (tooltipMsg.isNotEmpty ? tooltipMsg : defaultTooltip);

    if (Overlay.maybeOf(context) != null) {
      content = OverlayPortal(
        controller: _overlayController,
        overlayChildBuilder: _buildFloatingControls,
        child: content,
      );
    }

    content = Semantics(
      container: true,
      slider: true,
      enabled: widget.enabled,
      label: effectiveSemanticLabel,
      onIncrease: widget.enabled ? () => _applyStep(widget.stepSize) : null,
      onDecrease: widget.enabled ? () => _applyStep(-widget.stepSize) : null,
      child: content,
    );

    return content;
  }
}

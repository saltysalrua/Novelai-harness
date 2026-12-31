import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_menu_navigation.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';

/// 统一上下文手势入口：鼠标右键与触屏长按共用全局坐标回调。
/// 仅注册菜单手势，不接管子组件的点击、双击或拖拽。
class AppContextMenuRegion extends StatelessWidget {
  final Widget child;
  final ValueChanged<Offset>? onShow;

  const AppContextMenuRegion({super.key, required this.child, this.onShow});

  @override
  Widget build(BuildContext context) {
    final show = onShow;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: show != null
          ? (details) => show(details.globalPosition)
          : null,
      onLongPressStart: show != null
          ? (details) {
              AppHaptics.medium();
              show(details.globalPosition);
            }
          : null,
      child: child,
    );
  }
}

/// 上下文菜单条目 (普通项或分隔线)
sealed class ContextMenuAction {
  const ContextMenuAction();
}

/// 可点击菜单项 (onTap 为 null 时置灰)
class ContextMenuItem extends ContextMenuAction {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool isDestructive;

  const ContextMenuItem({
    required this.icon,
    required this.label,
    this.onTap,
    this.isDestructive = false,
  });
}

/// 菜单分隔线
class ContextMenuDivider extends ContextMenuAction {
  const ContextMenuDivider();
}

/// 在指定窗口全局坐标弹出工作台右键菜单 (点击外部、滚轮或 ESC 关闭)。
/// 入参 [position] 传指针事件的 `globalPosition` 即可：内部会经
/// [globalToOverlayPosition] 换算到根 Overlay 布局坐标系，UI 缩放 (Ctrl+=/-)
/// 下依然精准落在点击处。样式沿用应用统一的 Notion 蓝白设计语言。
void showAppContextMenu(
  BuildContext context, {
  required Offset position,
  required List<ContextMenuAction> actions,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  // 窗口全局坐标 → 根 Overlay 布局坐标 (UI 缩放感知，zoom=1 时恒等)
  final overlayPosition = globalToOverlayPosition(overlay, position);

  final navigator = Navigator.of(context, rootNavigator: true);
  navigator.push(
    _AppContextMenuRoute(
      position: overlayPosition,
      actions: actions,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

/// 菜单独立占一层路由：Android 返回先关闭菜单，不受工作台 PopScope
/// 的 canPop=false 拦截，也不会触发其回退卡片/退出编辑动作。
class _AppContextMenuRoute extends PopupRoute<void> {
  final Offset position;
  final List<ContextMenuAction> actions;
  final CapturedThemes themes;

  _AppContextMenuRoute({
    required this.position,
    required this.actions,
    required this.themes,
    required this.barrierLabel,
  });

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  bool get _reduceMotion {
    final navContext = navigator?.context;
    return navContext != null
        ? AppMotion.shouldReduceMotion(navContext)
        : AppMotion.reduceMotionOverride;
  }

  bool get _useLiquidGlassMotion {
    final navContext = navigator?.context;
    return navContext != null && navContext.isGlassEffectEnabled;
  }

  @override
  Duration get transitionDuration => _reduceMotion
      ? Duration.zero
      : (_useLiquidGlassMotion
            ? AppMotionDurations.liquidPopoverOpen
            : AppMotionDurations.dropdownOpen);

  @override
  Duration get reverseTransitionDuration => _reduceMotion
      ? Duration.zero
      : (_useLiquidGlassMotion
            ? AppMotionDurations.liquidPopoverClose
            : AppMotionDurations.dropdownClose);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    _ContextMenuOverlay(
      position: position,
      actions: actions,
      animation: animation,
      onDismiss: () {
        if (isCurrent) {
          navigator?.pop();
        } else if (isActive) {
          navigator?.removeRoute(this);
        }
      },
    ),
  );
}

class _ContextMenuOverlay extends StatefulWidget {
  final Offset position;
  final List<ContextMenuAction> actions;
  final Animation<double> animation;
  final VoidCallback onDismiss;

  const _ContextMenuOverlay({
    required this.position,
    required this.actions,
    required this.animation,
    required this.onDismiss,
  });

  @override
  State<_ContextMenuOverlay> createState() => _ContextMenuOverlayState();
}

class _ContextMenuOverlayState extends State<_ContextMenuOverlay> {
  bool _dismissed = false;
  int _activeIndex = -1;

  bool _isActionEnabled(int index) {
    if (index < 0 || index >= widget.actions.length) return false;
    final action = widget.actions[index];
    return action is ContextMenuItem && action.onTap != null;
  }

  void _activateIndex(int index) {
    if (!_isActionEnabled(index)) return;
    final item = widget.actions[index] as ContextMenuItem;
    _handleDismiss();
    item.onTap!();
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _handleDismiss();
      return KeyEventResult.handled;
    }
    final intent = resolveMenuNavigationIntent(event.logicalKey);
    if (intent != null) {
      final next = resolveNextMenuIndex(
        itemCount: widget.actions.length,
        currentIndex: _activeIndex,
        intent: intent,
        isEnabled: _isActionEnabled,
      );
      if (next >= 0 && next != _activeIndex) {
        setState(() => _activeIndex = next);
      }
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.logicalKey == LogicalKeyboardKey.space)) {
      if (_isActionEnabled(_activeIndex)) {
        _activateIndex(_activeIndex);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  static const double _menuWidth = 200.0;
  double get _itemHeight => switch (context.platform) {
    TargetPlatform.android || TargetPlatform.iOS => 48.0,
    _ => 34.0,
  };
  static const double _dividerHeight = 9.0;
  static const double _menuPadding = 4.0;
  static const double _borderWidth = 1.0;

  void _handleDismiss() {
    if (_dismissed) return;
    setState(() => _dismissed = true);
    widget.onDismiss();
  }

  double get _menuHeight {
    final contentHeight = widget.actions
        .map((a) => a is ContextMenuDivider ? _dividerHeight : _itemHeight)
        .fold<double>(0, (sum, h) => sum + h);
    return contentHeight + (_menuPadding + _borderWidth) * 2;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildOverlay);

  Widget _buildOverlay(BuildContext context, BoxConstraints constraints) {
    final padding = MediaQuery.paddingOf(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final minLeft = padding.left + 4;
    final minTop = padding.top + 4;
    final availableWidth = (constraints.maxWidth - minLeft - padding.right - 4)
        .clamp(0.0, double.infinity);
    final availableHeight =
        (constraints.maxHeight - minTop - padding.bottom - insets.bottom - 4)
            .clamp(0.0, double.infinity);
    final menuWidth = _menuWidth.clamp(0.0, availableWidth);
    final menuHeight = _menuHeight.clamp(0.0, availableHeight);
    final left = widget.position.dx.clamp(
      minLeft,
      minLeft + availableWidth - menuWidth,
    );
    final top = widget.position.dy.clamp(
      minTop,
      minTop + availableHeight - menuHeight,
    );

    final originX = menuWidth > 0
        ? (((widget.position.dx - left) / menuWidth) * 2.0 - 1.0).clamp(
            -1.0,
            1.0,
          )
        : -1.0;
    final originY = menuHeight > 0
        ? (((widget.position.dy - top) / menuHeight) * 2.0 - 1.0).clamp(
            -1.0,
            1.0,
          )
        : -1.0;
    final originAlignment = Alignment(originX, originY);
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final isGlass = context.isGlassEffectEnabled;
    final borderColor = isGlass ? null : context.colors.borderDefault;
    final shadows = context.shadowElevated;

    final menuItemsScrollView = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.actions.length; i++)
              _buildAction(context, widget.actions[i], i),
          ],
        ),
      ),
    );

    final staticMenuCard = SizedBox(
      width: menuWidth,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: menuHeight),
        child: AppFloatingDock(
          surface: AppFloatingDockSurface.glassDock,
          radius: AppRadius.mdLg,
          padding: const EdgeInsets.all(_menuPadding),
          borderColor: borderColor,
          shadows: shadows,
          child: menuItemsScrollView,
        ),
      ),
    );

    return IgnorePointer(
      ignoring: _dismissed,
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) => _handleKeyEvent(event),
        child: Stack(
          children: [
            // 全屏屏障：点击、右键或滚轮任意处关闭菜单
            Positioned.fill(
              child: Listener(
                onPointerSignal: (_) => _handleDismiss(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => _handleDismiss(),
                  onSecondaryTapDown: (_) => _handleDismiss(),
                ),
              ),
            ),

            // 菜单本体：玻璃模式下从点击锚点液态生长 + 内容离焦聚焦，非玻璃模式沿用轻快缩放淡入
            Positioned(
              left: left,
              top: top,
              child: reduceMotion
                  ? staticMenuCard
                  : isGlass
                  ? AnimatedBuilder(
                      animation: widget.animation,
                      builder: (context, cachedList) {
                        final isClosing =
                            widget.animation.status == AnimationStatus.reverse;
                        final raw = widget.animation.value.clamp(0.0, 1.0);
                        final geoT = AppMotion.evaluateDirectionalCurve(
                          raw,
                          isClosing: isClosing,
                          forwardCurve: AppMotionCurves.segmentSnap,
                          exitCurve: AppMotionCurves.closeEaseReverse,
                        );
                        final smoothGeoT = AppMotion.evaluateDirectionalCurve(
                          raw,
                          isClosing: isClosing,
                          forwardCurve: AppMotionCurves.decelerate,
                          exitCurve: AppMotionCurves.closeEaseReverse,
                        ).clamp(0.0, 1.0);
                        final startScaleX = isClosing ? 0.56 : 0.62;
                        final startScaleY = isClosing ? 0.40 : 0.46;
                        final scaleX =
                            (startScaleX + (1.0 - startScaleX) * geoT).clamp(
                              0.32,
                              1.12,
                            );
                        final scaleY =
                            (startScaleY + (1.0 - startScaleY) * geoT).clamp(
                              0.28,
                              1.12,
                            );
                        final dynamicRadius =
                            lerpDouble(
                              AppRadius.bubble,
                              AppRadius.mdLg,
                              smoothGeoT,
                            ) ??
                            AppRadius.mdLg;
                        final shellStrength = isClosing
                            ? AppMotionCurves.out.transform(
                                (raw / 0.56).clamp(0.0, 1.0),
                              )
                            : AppMotionCurves.out.transform(
                                (raw / 0.32).clamp(0.0, 1.0),
                              );
                        final matrix = Matrix4.diagonal3Values(
                          scaleX,
                          scaleY,
                          1.0,
                        );
                        return Transform(
                          transform: matrix,
                          alignment: originAlignment,
                          child: SizedBox(
                            width: menuWidth,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: menuHeight,
                              ),
                              child: AppFloatingDock(
                                surface: AppFloatingDockSurface.glassDock,
                                radius: dynamicRadius,
                                padding: const EdgeInsets.all(_menuPadding),
                                borderColor: borderColor,
                                shadows: shadows,
                                glassStrength: shellStrength,
                                child: AppLiquidContentReveal(
                                  progress: raw,
                                  isClosing: isClosing,
                                  child: cachedList!,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                      child: menuItemsScrollView,
                    )
                  : AnimatedBuilder(
                      animation: widget.animation,
                      builder: (context, child) {
                        final isClosing =
                            widget.animation.status == AnimationStatus.reverse;
                        final raw = widget.animation.value;
                        final opacity = AppMotion.evaluateDirectionalCurve(
                          raw,
                          isClosing: isClosing,
                          forwardCurve: AppMotionCurves.smoothOut,
                          exitCurve: AppMotionCurves.smoothOutReverse,
                        ).clamp(0.0, 1.0);
                        final geoT = AppMotion.evaluateDirectionalCurve(
                          raw,
                          isClosing: isClosing,
                          forwardCurve: AppMotionCurves.segmentSnap,
                          exitCurve: AppMotionCurves.closeEaseReverse,
                        );
                        final startScale = isClosing ? 0.96 : 0.94;
                        final scale = startScale + (1.0 - startScale) * geoT;
                        final dy = isClosing ? 0.0 : -6.0 * (1.0 - geoT);
                        return Opacity(
                          opacity: opacity,
                          child: Transform.translate(
                            offset: Offset(0, dy),
                            child: Transform.scale(
                              scale: scale,
                              alignment: originAlignment,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: staticMenuCard,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAction(
    BuildContext context,
    ContextMenuAction action,
    int index,
  ) {
    final colors = context.colors;
    if (action is ContextMenuDivider) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.xs,
          horizontal: AppSpacing.sm,
        ),
        child: Container(height: 1, color: colors.borderSubtle),
      );
    }
    if (action is ContextMenuItem) {
      final isEnabled = action.onTap != null;
      final isDestructive = action.isDestructive;
      final iconColor = !isEnabled
          ? colors.textMuted
          : (isDestructive ? colors.coral : colors.textSecondary);
      final textColor = !isEnabled
          ? colors.textMuted
          : (isDestructive ? colors.coral : colors.textPrimary);
      final hoverColor = isDestructive
          ? colors.coral.withValues(alpha: AppOpacity.tintSubtle)
          : colors.mutedBackground;

      return _ContextMenuItemRow(
        icon: action.icon,
        label: action.label,
        iconColor: iconColor,
        textColor: textColor,
        hoverColor: hoverColor,
        height: _itemHeight,
        enabled: isEnabled,
        isDestructive: isDestructive,
        isHighlighted: _activeIndex == index,
        onHoverChanged: isEnabled
            ? (hovered) {
                if (hovered) {
                  if (_activeIndex != index) {
                    setState(() => _activeIndex = index);
                  }
                } else if (_activeIndex == index) {
                  setState(() => _activeIndex = -1);
                }
              }
            : null,
        onTap: isEnabled
            ? () {
                _handleDismiss();
                action.onTap!();
              }
            : null,
      );
    }
    return const SizedBox.shrink();
  }
}

class _ContextMenuItemRow extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color textColor;
  final Color hoverColor;
  final double height;
  final bool enabled;
  final bool isDestructive;
  final bool isHighlighted;
  final ValueChanged<bool>? onHoverChanged;
  final VoidCallback? onTap;

  const _ContextMenuItemRow({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.textColor,
    required this.hoverColor,
    required this.height,
    required this.enabled,
    required this.isDestructive,
    required this.isHighlighted,
    this.onHoverChanged,
    this.onTap,
  });

  @override
  State<_ContextMenuItemRow> createState() => _ContextMenuItemRowState();
}

class _ContextMenuItemRowState extends State<_ContextMenuItemRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = (widget.isHighlighted || _pressed) && widget.enabled
        ? widget.hoverColor
        : Colors.transparent;

    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => widget.onHoverChanged?.call(true),
      onExit: (_) => widget.onHoverChanged?.call(false),
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        pressScale: 0.97,
        maxTiltDeg: 3.0,
        hapticTier: widget.isDestructive
            ? AppHapticTier.heavy
            : AppHapticTier.light,
        enabled: widget.enabled,
        onPressedChanged: (pressed) {
          if (mounted && _pressed != pressed) {
            setState(() => _pressed = pressed);
          }
        },
        onTap: widget.onTap,
        child: Container(
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(AppRadius.md - 2),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 16, color: widget.iconColor),
              const SizedBox(width: AppSpacing.smMd),
              Expanded(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: widget.textColor,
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

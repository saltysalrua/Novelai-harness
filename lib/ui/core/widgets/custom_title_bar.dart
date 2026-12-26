import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/window_controls.dart';

/// 顶层壳层标题栏尾部插槽控制器
///
/// 供 macOS 根级 [CustomTitleBar] 在路由树之外动态挂载工作台状态条，
/// 保持核心标题栏组件零业务耦合。
class AppTitleBarTrailingController {
  AppTitleBarTrailingController._();

  static final AppTitleBarTrailingController instance =
      AppTitleBarTrailingController._();

  final ValueNotifier<WidgetBuilder?> trailing = ValueNotifier<WidgetBuilder?>(
    null,
  );

  void setTrailing(WidgetBuilder? builder) {
    if (!identical(trailing.value, builder)) {
      trailing.value = builder;
    }
  }

  void clear(WidgetBuilder? expected) {
    if (expected == null || identical(trailing.value, expected)) {
      trailing.value = null;
    }
  }
}

/// 自定义 Notion 风格工作台标题栏 (支持窗口拖动、双击缩放与三键控制)
class CustomTitleBar extends StatefulWidget implements PreferredSizeWidget {
  /// 标题栏背景色 (缺省跟随 [AppColorsExtension.canvasBackground])
  final Color? backgroundColor;

  /// 是否在底部绘制 1px 分隔线，默认 false 以与下方画布/页面自然融合
  final bool showBottomBorder;

  /// 可选尾部插槽，渲染在窗口控制三键左侧 (macOS 无右侧三键时右贴齐)
  final Widget? trailing;

  /// 可选窗口关闭回调（由壳层或 ViewModel 注入）
  final Future<void> Function()? onCloseWindow;

  const CustomTitleBar({
    super.key,
    this.backgroundColor,
    this.showBottomBorder = false,
    this.trailing,
    this.onCloseWindow,
  });

  @override
  Size get preferredSize => Size.fromHeight(
    !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS ? 32 : 38,
  );

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends WindowControlsState<CustomTitleBar> {
  @override
  Future<void> Function()? get onCloseWindow => widget.onCloseWindow;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        height: widget.preferredSize.height,
        decoration: BoxDecoration(
          color: widget.backgroundColor ?? colors.canvasBackground,
          border: widget.showBottomBorder
              ? Border(
                  bottom: BorderSide(color: colors.borderDefault, width: 1),
                )
              : null,
        ),
        child: Row(
          children: [
            // 左侧：可拖动区域包裹的应用 Logo 与标题
            buildWindowDragArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: usesNativeWindowControls ? 80 : 14,
                  right: 14,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'NovelAI Harness',
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 中间：占据全部剩余空间的窗口拖拽区域（支持双击最大化/向下还原）
            Expanded(
              child: buildWindowDragArea(child: const SizedBox.expand()),
            ),

            // 可选尾部插槽：位于窗口三键左侧，点击交互独立于拖拽区
            if (widget.trailing != null)
              Padding(
                padding: EdgeInsets.only(
                  right: showCustomWindowControls ? 6 : 10,
                ),
                child: Center(child: widget.trailing),
              ),

            // 右侧：窗口控制三键 (最小化、最大化/向下还原、关闭)
            if (showCustomWindowControls) ...[
              AppWindowButton(
                icon: Icons.remove,
                iconSize: 14,
                tooltip: l10n.windowMinimize,
                onPressed: minimizeWindow,
              ),
              AppWindowButton(
                icon: windowIsMaximized
                    ? Icons.filter_none_rounded
                    : Icons.crop_square_rounded,
                iconSize: windowIsMaximized ? 11 : 13,
                tooltip: windowIsMaximized
                    ? l10n.windowRestore
                    : l10n.windowMaximize,
                onPressed: toggleMaximizeWindow,
              ),
              AppWindowButton(
                icon: Icons.close_rounded,
                iconSize: 15,
                tooltip: l10n.close,
                isClose: true,
                onPressed: closeAppWindow,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 窗口控制按钮组件 (带原生平滑 Hover 动效，关闭键支持红底警示)
class AppWindowButton extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final bool isClose;
  final VoidCallback onPressed;
  final double width;
  final double height;

  const AppWindowButton({
    super.key,
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    this.isClose = false,
    required this.onPressed,
    this.width = 44,
    this.height = 38,
  });

  @override
  State<AppWindowButton> createState() => _AppWindowButtonState();
}

class _AppWindowButtonState extends State<AppWindowButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    Color backgroundColor = Colors.transparent;
    Color iconColor = colors.textSecondary;

    if (_isPressed) {
      if (widget.isClose) {
        backgroundColor = AppChromeColors.windowsClosePressed;
        iconColor = Colors.white;
      } else {
        backgroundColor = Color.alphaBlend(
          colors.borderHover,
          colors.mutedBackground,
        );
        iconColor = colors.textPrimary;
      }
    } else if (_isHovered) {
      if (widget.isClose) {
        backgroundColor = AppChromeColors.windowsCloseHover;
        iconColor = Colors.white;
      } else {
        backgroundColor = colors.borderHover;
        iconColor = colors.textPrimary;
      }
    }

    final iconWidget = AnimatedScale(
      scale: (_isPressed && !reduceMotion) ? 0.90 : 1.0,
      duration: AppMotion.resolveDuration(context, AppMotionDurations.micro),
      curve: AppMotionCurves.smoothOut,
      child: Icon(widget.icon, size: widget.iconSize, color: iconColor),
    );

    final button = MouseRegion(
      onEnter: (_) {
        if (!_isHovered) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (_isHovered) setState(() => _isHovered = false);
      },
      child: AppTactilePressable(
        pressScale: 1.0,
        maxTiltDeg: 0.0,
        hapticTier: AppHapticTier.none,
        focusBorderRadius: BorderRadius.zero,
        semanticContainer: true,
        semanticButton: true,
        semanticLabel: widget.tooltip,
        onPressedChanged: (pressed) {
          if (mounted && _isPressed != pressed) {
            setState(() => _isPressed = pressed);
          }
        },
        onTap: widget.onPressed,
        child: Container(
          width: widget.width,
          height: widget.height,
          color: backgroundColor,
          alignment: Alignment.center,
          child: iconWidget,
        ),
      ),
    );

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      excludeFromSemantics: true,
      child: button,
    );
  }
}

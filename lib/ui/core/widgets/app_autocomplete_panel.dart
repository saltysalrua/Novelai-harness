import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_hover_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_overlay_transition_shell.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 统一浮动自动补全面板容器 (AppAutocompletePanel)
///
/// 代码证据出处：
/// - `tag_autocomplete_card.dart:7-120` (Danbooru 标签自动补全浮窗面板)
/// - `slash_command_overlay.dart:93-160` (智能体斜杠指令建议面板)
///
/// 核心职责：
/// 提供通用泛型浮动补全面板外壳，
/// 内置 Notion 投影、键盘方向键平滑滚动跟随、光标静止位移防误触机制 (250ms 冷却与 2.5px 容差)
/// 以及参数化驱动的条目构建器。
class AppAutocompletePanel<T> extends StatefulWidget {
  /// 建议条目列表
  final List<T> items;

  /// 当前高亮选中的条目下标
  final int selectedIndex;

  /// 单项构建器
  final Widget Function(
    BuildContext context,
    T item,
    int index,
    bool isSelected,
  )
  itemBuilder;

  /// 选中某项回调
  final ValueChanged<T> onSelect;

  /// 鼠标悬停高亮某项回调 (可选)
  final ValueChanged<int>? onHover;

  /// 是否为键盘按键导航触发 (为 true 时自动平滑滚动对应项至可视区域)
  final bool isKeyboardNavigated;

  /// 面板最大高度约束，默认 240.0
  final double maxHeight;

  /// 面板宽度；未指定时自适应外层约束
  final double? width;

  /// 列表内边距，默认上下 4.0
  final EdgeInsetsGeometry padding;

  /// 空列表时的自定义组件 (可选)
  final WidgetBuilder? emptyBuilder;

  const AppAutocompletePanel({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.itemBuilder,
    required this.onSelect,
    this.onHover,
    this.isKeyboardNavigated = false,
    this.maxHeight = 240.0,
    this.width,
    this.padding = const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    this.emptyBuilder,
  });

  @override
  State<AppAutocompletePanel<T>> createState() =>
      _AppAutocompletePanelState<T>();
}

class _AppAutocompletePanelState<T> extends State<AppAutocompletePanel<T>>
    with AppAutocompleteHoverMixin {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    syncAutocompleteItemKeys(widget.items.length);
  }

  @override
  void didUpdateWidget(covariant AppAutocompletePanel<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      syncAutocompleteItemKeys(widget.items.length);
    }
    // 仅在键盘导航状态下选中下标变更时平滑滚动入视野，防止鼠标滑动冲突
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        widget.isKeyboardNavigated) {
      handleAutocompleteKeyboardNav(widget.selectedIndex);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    if (widget.items.isEmpty) {
      if (widget.emptyBuilder != null) {
        return widget.emptyBuilder!(context);
      }
      return const SizedBox.shrink();
    }

    final Widget list = ListView.builder(
      controller: _scrollController,
      shrinkWrap: true,
      padding: widget.padding,
      itemCount: widget.items.length,
      itemBuilder: (ctx, index) {
        final item = widget.items[index];
        final isSelected = index == widget.selectedIndex;

        return _AutocompleteItemTile(
          key: index < autocompleteItemKeys.length
              ? autocompleteItemKeys[index]
              : null,
          isSelected: isSelected,
          onHover: (event) =>
              handleAutocompletePointerHover(event, index, widget.onHover),
          onSelect: () => widget.onSelect(item),
          child: widget.itemBuilder(ctx, item, index, isSelected),
        );
      },
    );

    final isGlass = context.isGlassEffectEnabled;
    final transitionAnim = AppOverlayTransitionScope.maybeAnimationOf(context);
    final borderColor = isGlass ? null : colors.borderDefault;
    final shadows = context.shadowElevated;

    final Widget dock = (isGlass && transitionAnim != null)
        ? AnimatedBuilder(
            animation: transitionAnim,
            builder: (context, cachedList) {
              final raw = transitionAnim.value.clamp(0.0, 1.0);
              final isClosing =
                  transitionAnim.status == AnimationStatus.reverse;
              final shellStrength = isClosing
                  ? AppMotionCurves.out.transform((raw / 0.56).clamp(0.0, 1.0))
                  : AppMotionCurves.out.transform((raw / 0.34).clamp(0.0, 1.0));
              return AppFloatingDock(
                surface: AppFloatingDockSurface.glassDock,
                radius: AppRadius.lg,
                padding: EdgeInsets.zero,
                borderColor: borderColor,
                shadows: shadows,
                glassStrength: shellStrength,
                child: AppLiquidContentReveal(
                  progress: raw,
                  isClosing: isClosing,
                  maxBlurSigma: AppMotionBlurs.liquidModalDefocus,
                  child: cachedList!,
                ),
              );
            },
            child: list,
          )
        : AppFloatingDock(
            surface: AppFloatingDockSurface.glassDock,
            radius: AppRadius.lg,
            padding: EdgeInsets.zero,
            borderColor: borderColor,
            shadows: shadows,
            child: list,
          );

    return SizedBox(
      width: widget.width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: dock,
      ),
    );
  }
}

class _AutocompleteItemTile extends StatelessWidget {
  final bool isSelected;
  final ValueChanged<PointerHoverEvent> onHover;
  final VoidCallback onSelect;
  final Widget child;

  const _AutocompleteItemTile({
    super.key,
    required this.isSelected,
    required this.onHover,
    required this.onSelect,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: onHover,
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        focusBorderRadius: BorderRadius.circular(AppRadius.sm),
        semanticButton: true,
        semanticSelected: isSelected,
        onTap: onSelect,
        child: child,
      ),
    );
  }
}

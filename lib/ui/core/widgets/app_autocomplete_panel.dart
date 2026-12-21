import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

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
    this.padding = const EdgeInsets.symmetric(vertical: 4.0),
    this.emptyBuilder,
  });

  @override
  State<AppAutocompletePanel<T>> createState() =>
      _AppAutocompletePanelState<T>();
}

class _AppAutocompletePanelState<T> extends State<AppAutocompletePanel<T>>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _itemKeys = [];
  late final AnimationController _entryController;
  late final Animation<double> _entryCurved;
  Offset? _lastPointerPos;
  DateTime? _lastKeyboardNavTime;
  bool _reduceMotion = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _updateKeys();
    _entryController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
      value: 0.0,
    );
    _entryCurved = _entryController.drive(
      CurveTween(curve: AppMotionCurves.smoothOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _entryController.value = 1.0;
      _initialized = true;
    } else if (!_initialized) {
      _initialized = true;
      if (widget.items.isNotEmpty || widget.emptyBuilder != null) {
        _entryController.forward(from: 0.0);
      } else {
        _entryController.value = 1.0;
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppAutocompletePanel<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _updateKeys();
    }
    if (oldWidget.items.isEmpty && widget.items.isNotEmpty) {
      if (_reduceMotion) {
        _entryController.value = 1.0;
      } else {
        _entryController.forward(from: 0.0);
      }
    }
    // 仅在键盘导航状态下选中下标变更时平滑滚动入视野，防止鼠标滑动冲突
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        widget.isKeyboardNavigated) {
      _lastKeyboardNavTime = DateTime.now();
      _scrollToIndex(widget.selectedIndex);
    }
  }

  void _updateKeys() {
    _itemKeys.clear();
    for (int i = 0; i < widget.items.length; i++) {
      _itemKeys.add(GlobalKey());
    }
  }

  void _scrollToIndex(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (index >= 0 && index < _itemKeys.length) {
        final keyContext = _itemKeys[index].currentContext;
        if (keyContext != null) {
          Scrollable.ensureVisible(
            keyContext,
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.micro,
            ),
            curve: AppMotionCurves.out,
          );
        }
      }
    });
  }

  void _handlePointerHover(PointerHoverEvent event, int index) {
    // 1. 若最近 250ms 内刚发生过键盘方向键导航，忽略列表滚动引起的被动 hover
    if (_lastKeyboardNavTime != null &&
        DateTime.now().difference(_lastKeyboardNavTime!).inMilliseconds < 250) {
      _lastPointerPos = event.position;
      return;
    }

    // 2. 检查鼠标是否真的在屏幕上有物理位移 (防止列表被动滚动时静止光标产生伪 Hover)
    if (_lastPointerPos != null) {
      final delta = (event.position - _lastPointerPos!).distance;
      if (delta < 2.5) {
        return;
      }
    }

    _lastPointerPos = event.position;
    widget.onHover?.call(index);
  }

  @override
  void dispose() {
    _entryController.dispose();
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
          key: index < _itemKeys.length ? _itemKeys[index] : null,
          isSelected: isSelected,
          onHover: (event) => _handlePointerHover(event, index),
          onSelect: () => widget.onSelect(item),
          child: widget.itemBuilder(ctx, item, index, isSelected),
        );
      },
    );

    final panel = Material(
      color: Colors.transparent,
      child: Container(
        width: widget.width,
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderDefault),
          boxShadow: context.shadowElevated,
        ),
        clipBehavior: Clip.antiAlias,
        child: list,
      ),
    );

    if (_reduceMotion) {
      return panel;
    }

    return AnimatedBuilder(
      animation: _entryCurved,
      builder: (context, child) {
        final t = _entryCurved.value.clamp(0.0, 1.0);
        if (t >= 1.0) return child!;
        final scale =
            AppMotionScales.dropdown + (1.0 - AppMotionScales.dropdown) * t;
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topCenter,
            child: child,
          ),
        );
      },
      child: panel,
    );
  }
}

class _AutocompleteItemTile extends StatefulWidget {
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
  State<_AutocompleteItemTile> createState() => _AutocompleteItemTileState();
}

class _AutocompleteItemTileState extends State<_AutocompleteItemTile> {
  bool _showFocusHighlight = false;

  @override
  Widget build(BuildContext context) {
    Widget content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSelect,
      child: widget.child,
    );

    if (_showFocusHighlight) {
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: context.colors.borderFocus, width: 2.0),
        ),
        child: content,
      );
    }

    return Semantics(
      button: true,
      selected: widget.isSelected,
      child: MouseRegion(
        onHover: widget.onHover,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (show) {
            if (_showFocusHighlight != show) {
              setState(() => _showFocusHighlight = show);
            }
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onSelect();
                return null;
              },
            ),
            ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
              onInvoke: (_) {
                widget.onSelect();
                return null;
              },
            ),
          },
          child: content,
        ),
      ),
    );
  }
}

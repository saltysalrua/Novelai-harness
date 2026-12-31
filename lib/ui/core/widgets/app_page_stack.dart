import 'package:flutter/widgets.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 固定槽位的保活页面容器：未访问页懒构建，隐藏页复用上次 Widget，
/// 不随父级通知重复构建；再次显示时用最新参数更新，保留 State 与滚动位置。
///
/// 只对当前页面做单向入场动效 (`08-page-side-by-side`)，不同时绘制新旧两棵重页面。
/// - 标准模式：透明度渐显 (`0.78 -> 1.0`) + `8px` 方向感知水平微移；
/// - 液态玻璃模式：轻景深微缩放 (`0.985 -> 1.0`) + 更轻盈的 `4px` 方向微移与通透淡入 (`0.64 -> 1.0`)；
/// 动画不逐帧重建页面，隐藏页禁用焦点与 Ticker。槽位含义应保持稳定。
class AppPageStack extends StatefulWidget {
  final int index;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const AppPageStack({
    super.key,
    required this.index,
    required this.itemCount,
    required this.itemBuilder,
  }) : assert(itemCount > 0),
       assert(index >= 0 && index < itemCount);

  @override
  State<AppPageStack> createState() => _AppPageStackState();
}

class _AppPageStackState extends State<AppPageStack>
    with SingleTickerProviderStateMixin {
  static const double _enterStartOpacity = 0.78;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotionDurations.quick,
    value: 1,
  );
  late final Animation<double> _curved = _controller.drive(
    CurveTween(curve: AppMotionCurves.smoothOut),
  );
  late final Animation<double> _opacity = _controller.drive(
    Tween<double>(
      begin: _enterStartOpacity,
      end: 1.0,
    ).chain(CurveTween(curve: AppMotionCurves.smoothOut)),
  );
  final List<Widget?> _pages = [];
  bool _reduceMotion = false;
  int _direction = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) _controller.value = 1;
  }

  @override
  void didUpdateWidget(covariant AppPageStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
      if (_reduceMotion) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isGlass = context.isGlassEffectEnabled;
    _pages.length = widget.itemCount;
    _pages[widget.index] = widget.itemBuilder(context, widget.index);

    final stack = IndexedStack(
      index: widget.index,
      sizing: StackFit.expand,
      children: [
        for (var i = 0; i < widget.itemCount; i++)
          TickerMode(
            enabled: i == widget.index,
            child: ExcludeFocus(
              excluding: i != widget.index,
              child: RepaintBoundary(
                child: _pages[i] ?? const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );

    // 始终保持恒定 Element 树深度（FadeTransition -> AnimatedBuilder -> Transform），
    // 确保切页动效逐帧只改绘制属性、绝不卸载重建保活子页。
    return ClipRect(
      child: FadeTransition(
        opacity: _opacity,
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, child) {
            final t = _curved.value.clamp(0.0, 1.0);
            final dx =
                _direction *
                (isGlass ? AppMotionDistances.micro : AppMotionDistances.base) *
                (1.0 - t);
            final scale = isGlass
                ? AppMotionScales.liquidPageFocus +
                      (1.0 - AppMotionScales.liquidPageFocus) * t
                : 1.0;
            return Transform.translate(
              offset: Offset(dx, 0),
              child: Transform.scale(scale: scale, child: child),
            );
          },
          child: stack,
        ),
      ),
    );
  }
}

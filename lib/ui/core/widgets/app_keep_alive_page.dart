import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 懒加载视口 (PageView / 横滑卡片) 中的保活页壳。
///
/// PageView 视口默认 `cacheExtent = 0`：只有当前页会被构建，其余页在滑动
/// 离开视口时**整个 Element 树被卸载**。表现就是切页回来后滚动位置回顶、
/// 折叠状态与输入框高度一并被重置，与常驻页面 ([AppPageStack]) 的行为不一致。
///
/// 本组件把子页包成自动保活客户端，离开视口时保留 State 与 RenderObject，
/// 返回视口时原样复用；同时 [active] 为 false 的隐藏页暂停 Ticker，
/// 避免离屏动画空转。宿主视口必须开启 `addAutomaticKeepAlives`
/// (PageView / ListView 默认开启) 才会生效。
class AppKeepAlivePage extends StatefulWidget {
  final Widget child;

  /// 是否为当前可见页：false 时暂停离屏动画，交互本就被视口裁剪拦截。
  final bool active;

  /// 可选的页索引监听源：提供时仅在内部局部订阅并结合 [pageIndex] 与 [active]
  /// 切换 [TickerMode]，避免父级因切页触发整树 rebuild。
  final ValueListenable<int>? pageIndexListenable;

  /// 可选的宿主 [PageController]：提供时按视口真实可见区间切换 [TickerMode]，
  /// 保证页面仍在滑出/滑入视口期间不会在动画中段抢跑翻转 `TickerMode` 导致子图重解闪烁，
  /// 仅当完全滑出视口后才静默暂停离屏 Ticker。
  final PageController? pageController;

  /// 配合 [pageIndexListenable] / [pageController] 使用的当前页索引。
  final int? pageIndex;

  const AppKeepAlivePage({
    super.key,
    required this.child,
    this.active = true,
    this.pageIndexListenable,
    this.pageController,
    this.pageIndex,
  });

  @override
  State<AppKeepAlivePage> createState() => _AppKeepAlivePageState();
}

class _AppKeepAlivePageState extends State<AppKeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  bool _tickerEnabled = true;

  @override
  bool get wantKeepAlive => true;

  bool _computeTickerEnabled() {
    if (!widget.active) return false;
    final pageIndex = widget.pageIndex;
    if (pageIndex == null) return true;
    final controller = widget.pageController;
    if (controller != null &&
        controller.hasClients &&
        controller.positions.length == 1 &&
        controller.position.hasContentDimensions) {
      final page = controller.page;
      if (page != null) {
        return (page - pageIndex).abs() < 0.995;
      }
    }
    final listenable = widget.pageIndexListenable;
    if (listenable != null) {
      return listenable.value == pageIndex;
    }
    return true;
  }

  void _syncTickerEnabled() {
    final next = _computeTickerEnabled();
    if (next != _tickerEnabled && mounted) {
      setState(() => _tickerEnabled = next);
    }
  }

  void _attachListeners() {
    widget.pageIndexListenable?.addListener(_syncTickerEnabled);
    widget.pageController?.addListener(_syncTickerEnabled);
  }

  void _detachListeners(AppKeepAlivePage target) {
    target.pageIndexListenable?.removeListener(_syncTickerEnabled);
    target.pageController?.removeListener(_syncTickerEnabled);
  }

  @override
  void initState() {
    super.initState();
    _tickerEnabled = _computeTickerEnabled();
    _attachListeners();
  }

  @override
  void didUpdateWidget(covariant AppKeepAlivePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndexListenable != widget.pageIndexListenable ||
        oldWidget.pageController != widget.pageController) {
      _detachListeners(oldWidget);
      _attachListeners();
    }
    _tickerEnabled = _computeTickerEnabled();
  }

  @override
  void dispose() {
    _detachListeners(widget);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(enabled: _tickerEnabled, child: widget.child);
  }
}

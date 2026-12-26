import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/models/app_banner_models.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';

export 'package:novelai_harness/ui/core/models/app_banner_models.dart';

/// 多条通知叠加与悬停展开容器 (`32-banner-stacking`)
///
/// - 新条目从下方升起 (`350ms smoothOut`) 占据 depth 0；
/// - 历史条目依次后退缩小、透明化 (默认最多叠放 3 条，超出自动淘汰最旧条目)；
/// - 鼠标悬停时平滑展开为清晰可读的垂直列表，移出后收拢叠放。
class AppBannerStack extends StatefulWidget {
  /// 可选外部控制器 (与 [items] 二选一)
  final AppBannerController? controller;

  /// 声明式传入横幅列表 (最新条目在索引 0)
  final List<AppBannerItem>? items;

  /// 用户点击关闭时的回调 (使用 [controller] 时默认自动调用 `controller.dismiss`)
  final ValueChanged<String>? onDismiss;

  /// 最多同时展示的叠放层数，默认 3
  final int maxVisible;

  /// 叠放态下相邻层露出的纵向窥视偏移，默认 12.0
  final double peekOffset;

  /// 悬停展开态下条目间距，默认 8.0
  final double spreadGap;

  /// 每一层递减的缩放步长，默认 0.06
  final double depthScaleStep;

  /// 每一层递减的不透明度步长，默认 0.4
  final double depthFadeStep;

  /// 横幅宽度，默认 360.0
  final double width;

  /// 单条卡片预估高度 (用于叠放与展开高度计算)，默认 64.0
  final double itemExtent;

  /// 是否从顶部向下堆叠展开（用于右上角等顶栏下方悬浮场景），默认 false（从底部向上）
  final bool stackFromTop;

  const AppBannerStack({
    super.key,
    this.controller,
    this.items,
    this.onDismiss,
    this.maxVisible = 3,
    this.peekOffset = 12.0,
    this.spreadGap = 8.0,
    this.depthScaleStep = 0.06,
    this.depthFadeStep = 0.4,
    this.width = 360.0,
    this.itemExtent = 64.0,
    this.stackFromTop = false,
  });

  @override
  State<AppBannerStack> createState() => _AppBannerStackState();
}

class _ExitingBannerEntry {
  final AppBannerItem item;
  final int depth;

  const _ExitingBannerEntry({required this.item, required this.depth});
}

class _AppBannerStackState extends State<AppBannerStack> {
  bool _isSpread = false;
  bool _reduceMotion = false;
  List<AppBannerItem> _lastVisible = const [];
  final Map<String, _ExitingBannerEntry> _exitingBanners = {};

  List<AppBannerItem> _resolveVisibleItems() {
    final source = widget.controller?.items ?? widget.items ?? const [];
    return source.take(widget.maxVisible.clamp(1, 5)).toList();
  }

  void _syncVisibleSnapshot(List<AppBannerItem> nextVisible) {
    final nextIds = <String>{for (final item in nextVisible) item.id};
    for (final id in nextIds) {
      _exitingBanners.remove(id);
    }
    if (_reduceMotion) {
      _exitingBanners.clear();
    } else {
      for (var depth = 0; depth < _lastVisible.length; depth++) {
        final prev = _lastVisible[depth];
        if (!nextIds.contains(prev.id)) {
          _exitingBanners[prev.id] = _ExitingBannerEntry(
            item: prev,
            depth: depth,
          );
        }
      }
    }
    _lastVisible = List<AppBannerItem>.of(nextVisible);
    if (_lastVisible.isEmpty && _exitingBanners.isEmpty) {
      _setSpread(false);
    }
  }

  void _setSpread(bool spread) {
    _isSpread = spread;
    widget.controller?.setAutoDismissPaused(spread);
  }

  void _removeExiting(String id) {
    if (!mounted) return;
    if (_exitingBanners.remove(id) != null) {
      setState(() {
        if (_lastVisible.isEmpty && _exitingBanners.isEmpty) {
          _setSpread(false);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _lastVisible = _resolveVisibleItems();
    widget.controller?.addListener(_onControllerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion && _exitingBanners.isNotEmpty) {
      _exitingBanners.clear();
      if (_resolveVisibleItems().isEmpty) {
        _setSpread(false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppBannerStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.setAutoDismissPaused(false);
      oldWidget.controller?.removeListener(_onControllerChanged);
      widget.controller?.addListener(_onControllerChanged);
      if (_isSpread) {
        widget.controller?.setAutoDismissPaused(true);
      }
    }
    _syncVisibleSnapshot(_resolveVisibleItems());
  }

  @override
  void dispose() {
    widget.controller?.setAutoDismissPaused(false);
    widget.controller?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      _syncVisibleSnapshot(_resolveVisibleItems());
    });
  }

  void _handleDismiss(String id) {
    if (widget.onDismiss != null) {
      widget.onDismiss!(id);
    } else {
      widget.controller?.dismiss(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _resolveVisibleItems();
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    _reduceMotion = reduceMotion;
    if (reduceMotion && _exitingBanners.isNotEmpty) {
      _exitingBanners.clear();
      if (visible.isEmpty) {
        _isSpread = false;
      }
    }
    if (visible.isEmpty && _exitingBanners.isEmpty) {
      if (_isSpread) {
        _setSpread(false);
      }
      return const SizedBox.shrink();
    }

    final animDuration = reduceMotion
        ? Duration.zero
        : AppMotionDurations.toastOpen;

    final int maxExitingCount = _exitingBanners.isEmpty
        ? 0
        : _exitingBanners.values.map((entry) => entry.depth).reduce(math.max) +
              1;
    final int count = math.max(visible.length, maxExitingCount);
    final double stackHeight = _isSpread
        ? count * widget.itemExtent + (count - 1) * widget.spreadGap
        : widget.itemExtent + (count - 1) * widget.peekOffset;

    final exitingList = _exitingBanners.values.toList()
      ..sort((a, b) => b.depth.compareTo(a.depth));

    return MouseRegion(
      onEnter: (_) => setState(() => _setSpread(true)),
      onExit: (_) => setState(() => _setSpread(false)),
      child: AnimatedContainer(
        duration: animDuration,
        curve: AppMotionCurves.smoothOut,
        width: widget.width,
        height: stackHeight,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: widget.stackFromTop
              ? Alignment.topCenter
              : Alignment.bottomCenter,
          children: [
            // 先绘退场条目，再绘深层到浅层的活跃条目，保证 depth 0 永远位于最前且可交互
            for (final exiting in exitingList)
              _buildStackedBanner(
                item: exiting.item,
                depth: exiting.depth,
                animDuration: animDuration,
                reduceMotion: reduceMotion,
                isExiting: true,
              ),
            for (var depth = visible.length - 1; depth >= 0; depth--)
              _buildStackedBanner(
                item: visible[depth],
                depth: depth,
                animDuration: animDuration,
                reduceMotion: reduceMotion,
                isExiting: false,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStackedBanner({
    required AppBannerItem item,
    required int depth,
    required Duration animDuration,
    required bool reduceMotion,
    required bool isExiting,
  }) {
    final double offset = _isSpread
        ? depth * (widget.itemExtent + widget.spreadGap)
        : depth * widget.peekOffset;
    final double scale = _isSpread
        ? 1.0
        : (1.0 - depth * widget.depthScaleStep).clamp(0.7, 1.0);
    final double opacity = _isSpread
        ? 1.0
        : (1.0 - depth * widget.depthFadeStep * (depth >= 2 ? 1.2 : 1.0)).clamp(
            0.2,
            1.0,
          );

    return AnimatedPositioned(
      key: ValueKey<String>(item.id),
      duration: animDuration,
      curve: AppMotionCurves.smoothOut,
      left: 0,
      right: 0,
      top: widget.stackFromTop ? offset : null,
      bottom: widget.stackFromTop ? null : offset,
      child: IgnorePointer(
        ignoring: isExiting,
        child: AnimatedOpacity(
          duration: animDuration,
          curve: AppMotionCurves.smoothOut,
          opacity: opacity,
          child: AnimatedScale(
            duration: animDuration,
            curve: AppMotionCurves.smoothOut,
            scale: scale,
            alignment: widget.stackFromTop
                ? Alignment.topCenter
                : Alignment.bottomCenter,
            child: _BannerArrivalWrapper(
              reduceMotion: reduceMotion,
              fromTop: widget.stackFromTop,
              exiting: isExiting,
              onExitComplete: isExiting ? () => _removeExiting(item.id) : null,
              child: AppToastCard(
                title: item.title,
                message: item.message,
                tone: item.tone,
                icon: item.icon,
                actionLabel: item.actionLabel,
                onAction: item.onAction,
                onDismiss: () => _handleDismiss(item.id),
                maxWidth: widget.width,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerArrivalWrapper extends StatefulWidget {
  final Widget child;
  final bool reduceMotion;
  final bool fromTop;
  final bool exiting;
  final VoidCallback? onExitComplete;

  const _BannerArrivalWrapper({
    required this.child,
    required this.reduceMotion,
    this.fromTop = false,
    this.exiting = false,
    this.onExitComplete,
  });

  @override
  State<_BannerArrivalWrapper> createState() => _BannerArrivalWrapperState();
}

class _BannerArrivalWrapperState extends State<_BannerArrivalWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.toastOpen,
      reverseDuration: AppMotionDurations.toastClose,
      value: widget.reduceMotion ? (widget.exiting ? 0.0 : 1.0) : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOut.flipped,
    );
    _controller.addStatusListener(_handleStatus);
    if (!widget.reduceMotion && !widget.exiting) {
      _controller.forward();
    } else if (widget.exiting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.exiting) {
          widget.onExitComplete?.call();
        }
      });
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.exiting && mounted) {
      widget.onExitComplete?.call();
    }
  }

  @override
  void didUpdateWidget(covariant _BannerArrivalWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion) {
      _controller.value = widget.exiting ? 0.0 : 1.0;
      if (widget.exiting && !oldWidget.exiting) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.exiting) {
            widget.onExitComplete?.call();
          }
        });
      }
      return;
    }
    if (widget.exiting && !oldWidget.exiting) {
      if (_controller.value <= 0.0) {
        _controller.stop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.exiting) {
            widget.onExitComplete?.call();
          }
        });
      } else {
        _controller.reverse();
      }
    } else if (!widget.exiting && oldWidget.exiting) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion) {
      return widget.exiting ? const SizedBox.shrink() : widget.child;
    }
    return AnimatedBuilder(
      animation: _curved,
      builder: (context, innerChild) {
        final t = _curved.value.clamp(0.0, 1.0);
        final dy =
            (widget.fromTop
                ? -AppMotionDistances.toast
                : AppMotionDistances.toast) *
            (1.0 - t);
        final scale =
            AppMotionScales.dropdown + (1.0 - AppMotionScales.dropdown) * t;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: innerChild),
          ),
        );
      },
      child: widget.child,
    );
  }
}

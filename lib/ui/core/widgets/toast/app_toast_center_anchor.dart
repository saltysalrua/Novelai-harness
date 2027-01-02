part of '../app_toast.dart';

/// 声明宽屏主舞台（如中间画布）作为全局底部 Toast 的水平视觉居中锚点。
///
/// 在桌面三栏布局中，左侧导航轨与左右分栏宽度常不对称；包裹中间主舞台后，
/// 底部 Toast / 撤回弹窗将自动与主舞台正中对齐，切换全屏词库或窄屏时自动回退窗口居中。
class AppToastCenterAnchor extends StatefulWidget {
  final bool active;
  final Widget child;

  const AppToastCenterAnchor({
    super.key,
    this.active = true,
    required this.child,
  });

  @override
  State<AppToastCenterAnchor> createState() => _AppToastCenterAnchorState();
}

class _AppToastCenterAnchorState extends State<AppToastCenterAnchor> {
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant AppToastCenterAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      AppToastManager.instance.setPreferredCenterX(this, null);
    } else {
      _scheduleSync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleSync();
  }

  @override
  void dispose() {
    AppToastManager.instance.setPreferredCenterX(this, null);
    super.dispose();
  }

  void _scheduleSync() {
    if (_scheduled || !widget.active) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (!widget.active) {
        AppToastManager.instance.setPreferredCenterX(this, null);
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
      if (box == null ||
          !box.hasSize ||
          overlayBox == null ||
          !overlayBox.hasSize) {
        return;
      }
      final center = box.localToGlobal(
        Offset(box.size.width / 2, 0),
        ancestor: overlayBox,
      );
      AppToastManager.instance.setPreferredCenterX(this, center.dx);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.active) {
      _scheduleSync();
    }
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleSync();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}

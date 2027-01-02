part of '../app_toast.dart';

class _ToastAnimatedItem extends StatefulWidget {
  final _ToastEntryData entry;
  final double maxWidth;
  final bool paused;
  final bool reduceMotion;
  final bool exiting;
  final bool enterFromTop;
  final Alignment cardAlignment;
  final VoidCallback onAction;
  final VoidCallback onDismiss;
  final VoidCallback onExitCompleted;

  const _ToastAnimatedItem({
    super.key,
    required this.entry,
    required this.maxWidth,
    required this.paused,
    required this.reduceMotion,
    required this.exiting,
    this.enterFromTop = false,
    required this.cardAlignment,
    required this.onAction,
    required this.onDismiss,
    required this.onExitCompleted,
  });

  @override
  State<_ToastAnimatedItem> createState() => _ToastAnimatedItemState();
}

class _ToastAnimatedItemState extends State<_ToastAnimatedItem>
    with TickerProviderStateMixin {
  late final AnimationController _enterController;
  late final CurvedAnimation _enterCurve;
  AnimationController? _countdownController;
  int _lastRevision = -1;

  @override
  void initState() {
    super.initState();
    _lastRevision = widget.entry.revision;
    _enterController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.toastOpen,
      reverseDuration: AppMotionDurations.toastClose,
      value: widget.reduceMotion ? 1.0 : 0.0,
    );
    _enterCurve = CurvedAnimation(
      parent: _enterController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
    _enterController.addStatusListener(_handleEnterStatus);

    if (widget.exiting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onExitCompleted();
      });
    } else if (!widget.reduceMotion) {
      _enterController.forward();
    }
    _syncCountdownController();
  }

  void _syncCountdownController() {
    if (!widget.entry.showCountdownBar ||
        widget.entry.duration <= Duration.zero) {
      _countdownController?.dispose();
      _countdownController = null;
      return;
    }
    _countdownController ??= AnimationController(
      vsync: this,
      duration: widget.entry.duration,
      value: widget.entry.currentProgress(),
    );
    _countdownController!.duration = widget.entry.duration;
    if (widget.exiting || widget.paused) {
      _countdownController!.stop();
    } else {
      final current = widget.entry.currentProgress();
      _countdownController!.value = current;
      if (current > 0) {
        _countdownController!.animateTo(
          0.0,
          duration: Duration(
            microseconds: (widget.entry.duration.inMicroseconds * current)
                .round(),
          ),
          curve: AppMotionCurves.linear,
        );
      }
    }
  }

  void _handleEnterStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.exiting) {
      widget.onExitCompleted();
    }
  }

  @override
  void didUpdateWidget(covariant _ToastAnimatedItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exiting && !oldWidget.exiting) {
      if (widget.reduceMotion || _enterController.value <= 0.0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onExitCompleted();
        });
      } else {
        _enterController.reverse();
      }
    } else if (!widget.exiting && oldWidget.exiting) {
      if (widget.reduceMotion) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward();
      }
    }

    if (widget.paused != oldWidget.paused ||
        widget.exiting != oldWidget.exiting ||
        widget.entry.revision != _lastRevision ||
        widget.entry.showCountdownBar != oldWidget.entry.showCountdownBar) {
      _lastRevision = widget.entry.revision;
      _syncCountdownController();
    }
  }

  @override
  void dispose() {
    _enterController.removeStatusListener(_handleEnterStatus);
    _countdownController?.dispose();
    _enterCurve.dispose();
    _enterController.dispose();
    super.dispose();
  }

  Widget _buildCard(BuildContext context, Animation<double>? countdown) {
    final entry = widget.entry;
    return AppToastCard(
      message: entry.message,
      title: entry.title,
      tone: entry.tone,
      icon: entry.icon,
      accentColorOverride: entry.usePrimaryAccent
          ? context.colors.primary
          : null,
      actionLabel: entry.actionLabel,
      onAction: entry.onAction == null ? null : widget.onAction,
      onDismiss: widget.onDismiss,
      maxWidth: widget.maxWidth,
      countdownListenable: countdown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget card = _buildCard(context, _countdownController);

    if (widget.reduceMotion) return card;

    return AnimatedBuilder(
      animation: _enterCurve,
      builder: (context, child) {
        final t = _enterCurve.value.clamp(0.0, 1.0);
        final dy =
            (widget.enterFromTop
                ? -AppMotionDistances.toast
                : AppMotionDistances.toast) *
            (1.0 - t);
        final scale =
            AppMotionScales.dropdown + (1.0 - AppMotionScales.dropdown) * t;
        final sigma = AppMotionBlurs.small * (1.0 - t);
        final clampedSigma = sigma.clamp(0.0, 24.0);
        return ImageFiltered(
          enabled: widget.entry.enableBlur && clampedSigma > 0.05,
          imageFilter: ImageFilter.blur(
            sigmaX: clampedSigma,
            sigmaY: clampedSigma,
          ),
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                alignment: widget.cardAlignment,
                child: child,
              ),
            ),
          ),
        );
      },
      child: card,
    );
  }
}

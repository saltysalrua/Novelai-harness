part of '../agent_chat_input_bar.dart';

/// 发送/停止主按钮单实例形变容器：状态切换时触发微缩放弹入，
/// 全程不共存两个按钮 Key，保证测试与辅助功能语义即时一致。
class _ComposerActionMorph extends StatefulWidget {
  final bool isStreaming;
  final Widget child;

  const _ComposerActionMorph({required this.isStreaming, required this.child});

  @override
  State<_ComposerActionMorph> createState() => _ComposerActionMorphState();
}

class _ComposerActionMorphState extends State<_ComposerActionMorph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _scaleCurve;
  late final CurvedAnimation _turnsCurve;
  late final Animation<double> _scale;
  late final Animation<double> _turns;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
      value: 1.0,
    );
    _scaleCurve = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.bounce,
    );
    _turnsCurve = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
    );
    _scale = Tween<double>(begin: 0.78, end: 1.0).animate(_scaleCurve);
    _turns = Tween<double>(begin: -0.05, end: 0.0).animate(_turnsCurve);
  }

  @override
  void didUpdateWidget(_ComposerActionMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isStreaming != widget.isStreaming) {
      if (AppMotion.shouldReduceMotion(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _scaleCurve.dispose();
    _turnsCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.isCompleted) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.rotate(
        angle: _turns.value * 6.283185307179586,
        child: Transform.scale(scale: _scale.value, child: child),
      ),
    );
  }
}

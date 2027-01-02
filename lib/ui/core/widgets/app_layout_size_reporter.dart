import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 布局尺寸变化监听器：在子节点完成 `performLayout` 后上报渲染尺寸。
///
/// 支持同步上报或延迟至当前帧结束 (`deferToPostFrame`)、变化阈值去抖 (`changeThreshold`)、
/// 忽略零/非法高度 (`ignoreNonPositiveHeight`) 以及按业务签名重置缓存 (`resetKey`)。
class AppLayoutSizeReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSizeChanged;
  final double changeThreshold;
  final bool deferToPostFrame;
  final bool ignoreNonPositiveHeight;
  final Object? resetKey;

  const AppLayoutSizeReporter({
    super.key,
    required this.onSizeChanged,
    this.changeThreshold = 0.0,
    this.deferToPostFrame = false,
    this.ignoreNonPositiveHeight = false,
    this.resetKey,
    super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderAppLayoutSizeReporter(
      onSizeChanged: onSizeChanged,
      changeThreshold: changeThreshold,
      deferToPostFrame: deferToPostFrame,
      ignoreNonPositiveHeight: ignoreNonPositiveHeight,
      resetKey: resetKey,
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderAppLayoutSizeReporter).updateConfig(
      onSizeChanged: onSizeChanged,
      changeThreshold: changeThreshold,
      deferToPostFrame: deferToPostFrame,
      ignoreNonPositiveHeight: ignoreNonPositiveHeight,
      resetKey: resetKey,
    );
  }
}

class _RenderAppLayoutSizeReporter extends RenderProxyBox {
  ValueChanged<Size> onSizeChanged;
  double changeThreshold;
  bool deferToPostFrame;
  bool ignoreNonPositiveHeight;
  Object? resetKey;
  Size? _lastReportedSize;

  _RenderAppLayoutSizeReporter({
    required this.onSizeChanged,
    required this.changeThreshold,
    required this.deferToPostFrame,
    required this.ignoreNonPositiveHeight,
    required this.resetKey,
  });

  void updateConfig({
    required ValueChanged<Size> onSizeChanged,
    required double changeThreshold,
    required bool deferToPostFrame,
    required bool ignoreNonPositiveHeight,
    required Object? resetKey,
  }) {
    if (this.resetKey != resetKey) {
      this.resetKey = resetKey;
      _lastReportedSize = null;
    }
    this.onSizeChanged = onSizeChanged;
    this.changeThreshold = changeThreshold;
    this.deferToPostFrame = deferToPostFrame;
    this.ignoreNonPositiveHeight = ignoreNonPositiveHeight;
  }

  @override
  void performLayout() {
    super.performLayout();
    final current = size;
    if (ignoreNonPositiveHeight &&
        (!current.height.isFinite || current.height <= 0)) {
      return;
    }
    final previous = _lastReportedSize;
    if (previous != null) {
      if (changeThreshold <= 0) {
        if (previous == current) return;
      } else {
        final dw = (current.width - previous.width).abs();
        final dh = (current.height - previous.height).abs();
        if (dw < changeThreshold && dh < changeThreshold) return;
      }
    }
    _lastReportedSize = current;
    if (deferToPostFrame) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) {
          onSizeChanged(current);
        }
      });
    } else {
      onSizeChanged(current);
    }
  }
}

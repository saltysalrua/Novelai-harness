import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 自动补全列表共享的键盘跟随滚动与防伪 Hover 抑制混入
///
/// 统一封装 `AppAutocompletePanel` 与 `TagAutocompleteCard` 共用的：
/// - 条目 [GlobalKey] 同步与 [Scrollable.ensureVisible] 平滑滚动；
/// - 250ms 键盘导航冷却期 + 2.5px 物理指针位移阈值防误触机制。
mixin AppAutocompleteHoverMixin<T extends StatefulWidget> on State<T> {
  final List<GlobalKey> autocompleteItemKeys = [];
  Offset? _lastPointerPos;
  DateTime? _lastKeyboardNavTime;

  /// 同步条目 [GlobalKey] 数量
  void syncAutocompleteItemKeys(int count) {
    autocompleteItemKeys.clear();
    for (int i = 0; i < count; i++) {
      autocompleteItemKeys.add(GlobalKey());
    }
  }

  /// 记录键盘方向键导航时间，启动 250ms 伪 Hover 冷却期
  void markAutocompleteKeyboardNav() {
    _lastKeyboardNavTime = DateTime.now();
  }

  /// 标记发生键盘方向键导航并平滑滚动目标项至可视区
  void handleAutocompleteKeyboardNav(int index) {
    markAutocompleteKeyboardNav();
    scrollAutocompleteItemToVisible(index);
  }

  /// 平滑滚动指定下标条目至可视区域
  void scrollAutocompleteItemToVisible(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (index >= 0 && index < autocompleteItemKeys.length) {
        final keyContext = autocompleteItemKeys[index].currentContext;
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

  /// 带 250ms 键盘导航冷却期与 2.5px 物理位移阈值的指针悬停处理
  void handleAutocompletePointerHover(
    PointerHoverEvent event,
    int index,
    ValueChanged<int>? onHover,
  ) {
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
    onHover?.call(index);
  }
}

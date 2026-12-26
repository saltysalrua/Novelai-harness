import 'package:flutter/foundation.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';

/// 主画板互斥交互模式（底层单一事实源，零上层业务依赖）。
///
/// 位于领域控制器设计矩阵最顶层，取代 `canvas` / `board` / `workbench` / `inpaint`
/// 之间互相调用 `exitXxxQuietly()` 的四元互锁环。
enum CanvasInteractionMode {
  /// 普通看图浏览态
  view,

  /// 水印 2D 拖拽定位态
  watermarkPosition,

  /// 多角色锚点拖拽定位态
  characterPosition,

  /// 自由大画布批注态
  boardAnnotation,
}

/// 主画板互斥交互模式状态机。
///
/// 任意领域控制器只需单向切换或订阅本状态机：
/// 进入新模式时，旧模式自动退出，无需点名关闭其他控制器。
class CanvasModeController extends ChangeNotifier with SafeChangeNotifierMixin {
  CanvasInteractionMode _mode = CanvasInteractionMode.view;

  CanvasInteractionMode get mode => _mode;
  bool get isViewing => _mode == CanvasInteractionMode.view;
  bool get isEditingWatermark =>
      _mode == CanvasInteractionMode.watermarkPosition;
  bool get isEditingCharacters =>
      _mode == CanvasInteractionMode.characterPosition;
  bool get isBoardAnnotating => _mode == CanvasInteractionMode.boardAnnotation;

  /// 进入指定交互模式；若原本已在相同模式则返回 `false`。
  bool enter(CanvasInteractionMode next) {
    if (isDisposed || _mode == next) return false;
    _mode = next;
    notifyListeners();
    return true;
  }

  /// 退出指定交互模式（仅当当前正好处于 [target] 时回退为浏览态）。
  bool exit(CanvasInteractionMode target) {
    if (isDisposed || _mode != target) return false;
    _mode = CanvasInteractionMode.view;
    notifyListeners();
    return true;
  }

  /// 重置回浏览态。
  bool resetToView() {
    if (isDisposed || _mode == CanvasInteractionMode.view) return false;
    _mode = CanvasInteractionMode.view;
    notifyListeners();
    return true;
  }
}

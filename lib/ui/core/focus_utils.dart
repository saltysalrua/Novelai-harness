import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 判断当前主焦点是否位于文本输入框 ([EditableText]) 内。
///
/// 供工作台、局部修复画板与自由批注画板的全局快捷键分发统一复用，
/// 避免用户在输入框打字时误触空格漫游、方向键切换或 Ctrl+V 粘贴图片。
bool isEditingTextFocus() {
  final currentFocus = FocusManager.instance.primaryFocus;
  final focusContext = currentFocus?.context;
  if (focusContext == null) return false;
  if (focusContext.widget is EditableText) return true;
  return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// 处理交互画布的空格按住漫游按键状态机（自由批注画板与局部修复画布共用）。
///
/// 当 [isActive] 为 false 时复位 [isSpacePressedNotifier] 并返回 false；
/// 当捕获到空格键抬起、按下或重复事件（且当前未处于文本编辑焦点）时更新状态并返回 true。
bool handleSpacePanKeyEvent({
  required KeyEvent event,
  required bool isActive,
  required ValueNotifier<bool> isSpacePressedNotifier,
}) {
  if (!isActive) {
    if (isSpacePressedNotifier.value) {
      isSpacePressedNotifier.value = false;
    }
    return false;
  }
  if (event.logicalKey != LogicalKeyboardKey.space) return false;
  if (event is KeyUpEvent) {
    if (isSpacePressedNotifier.value) {
      isSpacePressedNotifier.value = false;
      return true;
    }
    return false;
  }
  if (isEditingTextFocus()) return false;
  if (event is KeyDownEvent || event is KeyRepeatEvent) {
    if (!isSpacePressedNotifier.value) {
      isSpacePressedNotifier.value = true;
    }
    return true;
  }
  return false;
}

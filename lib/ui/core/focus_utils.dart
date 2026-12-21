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

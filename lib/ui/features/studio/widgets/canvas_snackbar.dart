import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';

const Duration kCanvasSnackBarDuration = Duration(seconds: 1);

/// 画板统一的 1 秒轻提示
void showCanvasSnackBar(
  BuildContext context,
  String message, {
  AppToastTone tone = AppToastTone.info,
}) {
  showAppToast(
    context,
    message: message,
    tone: tone,
    duration: kCanvasSnackBarDuration,
  );
}

/// 复制文本到剪贴板并弹 1 秒轻提示
void copyTextWithSnackBar(BuildContext context, String text, String message) {
  unawaited(Clipboard.setData(ClipboardData(text: text)));
  showCanvasSnackBar(context, message, tone: AppToastTone.success);
}

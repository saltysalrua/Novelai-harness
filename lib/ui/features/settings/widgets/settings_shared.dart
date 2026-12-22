import 'package:flutter/material.dart';

export 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';

/// 支持变更通知的设置草稿最小接口。
abstract interface class NotifiableSettingsDraft {
  void notifyChanged();
}

/// 统一设置页分区 State 的草稿变更封装：`setState(fn)` 后同步通知草稿脏状态。
mixin SettingsDraftMutateMixin<T extends StatefulWidget> on State<T> {
  NotifiableSettingsDraft get settingsDraft;

  void mutateDraft(VoidCallback fn) {
    setState(fn);
    settingsDraft.notifyChanged();
  }
}

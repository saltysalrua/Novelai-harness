import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';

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

/// 响应式 ID / 名称 / 描述三段式表单块 (Skill 与 Tool 编辑器共用)
///
/// 窄屏 (`< 420`) 自动退化为上下堆叠，宽屏并排展示 ID 与名称。
class SettingsIdentityFormFields extends StatelessWidget {
  final TextEditingController idController;
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final String idLabel;
  final String idHint;
  final String nameLabel;
  final String nameHint;
  final String descriptionLabel;
  final String descriptionHint;
  final bool readOnlyId;

  const SettingsIdentityFormFields({
    super.key,
    required this.idController,
    required this.nameController,
    required this.descriptionController,
    required this.idLabel,
    required this.idHint,
    required this.nameLabel,
    required this.nameHint,
    required this.descriptionLabel,
    required this.descriptionHint,
    this.readOnlyId = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final idField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsFieldLabel(label: idLabel),
                const SizedBox(height: 6),
                SettingsTextField(
                  controller: idController,
                  enabled: !readOnlyId,
                  readOnly: readOnlyId,
                  monospace: true,
                  hintText: idHint,
                ),
              ],
            );
            final nameField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsFieldLabel(label: nameLabel),
                const SizedBox(height: 6),
                SettingsTextField(
                  controller: nameController,
                  hintText: nameHint,
                ),
              ],
            );
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [idField, const SizedBox(height: 10), nameField],
              );
            }
            return Row(
              children: [
                Expanded(child: idField),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: nameField),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        SettingsFieldLabel(label: descriptionLabel),
        const SizedBox(height: 6),
        TextField(
          controller: descriptionController,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(fontSize: 12, height: 1.4),
          decoration: settingsSoftInputDecoration(
            context,
            hintText: descriptionHint,
          ),
        ),
      ],
    );
  }
}

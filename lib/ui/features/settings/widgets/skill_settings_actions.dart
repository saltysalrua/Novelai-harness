import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/skill_error_l10n.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_editor_dialog.dart';

/// 设置页（预设页 & 扩展页）共用的技能 CRUD / 导出 / 恢复默认操作封装
abstract final class SkillSettingsActions {
  static bool get isDesktop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  static bool get isMobile =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };

  static void showSkillError(BuildContext context, Object error) {
    if (!context.mounted) return;
    showAppToast(
      context,
      message: skillErrorText(context.l10n, error),
      tone: AppToastTone.error,
    );
  }

  static Future<Skill?> openNewSkillDialog(
    BuildContext context,
    StudioViewModel viewModel,
  ) {
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        onSave: (skill) => viewModel.saveCustomSkill(skill, requireNew: true),
      ),
    );
  }

  static Future<Skill?> openEditSkillDialog(
    BuildContext context,
    StudioViewModel viewModel,
    Skill skill, {
    VoidCallback? onAfterResetDefault,
  }) {
    final overridden = viewModel.isBuiltinSkillOverridden(skill.id);
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        skill: skill,
        isOverridden: overridden,
        onReadResource: skill.resourcePaths.isNotEmpty
            ? (path) => viewModel.readSkillResource(skill, path)
            : null,
        onResetDefault: overridden
            ? () async {
                await viewModel.resetBuiltinSkill(skill.id);
                if (!context.mounted) return;
                onAfterResetDefault?.call();
                showAppToast(
                  context,
                  message: context.l10n.skillResetDefaultSuccess(skill.name),
                  tone: AppToastTone.success,
                );
              }
            : null,
        onSave: (edited) =>
            viewModel.saveCustomSkill(edited, originalId: skill.id),
      ),
    );
  }

  static Future<bool> resetBuiltinSkill(
    BuildContext context,
    StudioViewModel viewModel,
    Skill skill,
  ) async {
    try {
      await viewModel.resetBuiltinSkill(skill.id);
      if (!context.mounted) return false;
      showAppToast(
        context,
        message: context.l10n.skillResetDefaultSuccess(skill.name),
        tone: AppToastTone.success,
      );
      return true;
    } catch (error) {
      if (context.mounted) showSkillError(context, error);
      return false;
    }
  }

  static Future<void> exportSkillPackage(
    BuildContext context,
    StudioViewModel viewModel,
    Skill skill,
  ) async {
    try {
      final bytes = await viewModel.exportSkillPackage(skill);
      if (!context.mounted) return;
      final name = SkillPackageService.skillIdPattern.hasMatch(skill.id)
          ? skill.id
          : 'skill';
      final path = await FilePicker.platform.saveFile(
        fileName: '$name.zip',
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: isMobile ? bytes : null,
      );
      if (path == null) return;
      if (!isMobile) await viewModel.writeSkillExportFile(path, bytes);
      if (!context.mounted) return;
      showAppToast(
        context,
        message: context.l10n.presetExportSkillSuccess(skill.name),
        tone: AppToastTone.success,
      );
    } catch (error) {
      if (context.mounted) showSkillError(context, error);
    }
  }

  static Future<bool> deleteSkill(
    BuildContext context,
    StudioViewModel viewModel,
    Skill skill,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.skillConfirmDeleteTitle,
      message: l10n.skillConfirmDeleteMessage(skill.name),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (confirmed != true || !context.mounted) return false;
    try {
      await viewModel.deleteCustomSkill(skill.id);
      return true;
    } catch (error) {
      if (context.mounted) showSkillError(context, error);
      return false;
    }
  }
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/skill_error_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_editor_dialog.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';

/// 技能导入来源选项（文件/压缩包、文件夹、粘贴）
enum SkillImportSource { file, folder, paste }

/// 设置页（预设页 & 扩展页）共用的技能导入 / CRUD / 导出 / 恢复默认操作封装
abstract final class SkillSettingsActions {
  static void showSkillError(BuildContext context, Object error) {
    if (!context.mounted) return;
    showAppToast(
      context,
      message: skillErrorText(context.l10n, error),
      tone: AppToastTone.error,
    );
  }

  /// 弹出技能导入来源选择弹窗（桌面端额外展示文件夹导入项）
  static Future<SkillImportSource?> showImportSourceDialog(
    BuildContext context,
  ) {
    final l10n = context.l10n;
    final isDesktop = context.isDesktopPlatform;
    return AppDialogScaffold.show<SkillImportSource>(
      context: context,
      builder: (ctx) => AppDialogScaffold(
        minimalChrome: true,
        title: l10n.skillDialogImportTitle,
        width: 460,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.sm,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SkillImportOptionCard(
                icon: Icons.file_open_outlined,
                title: l10n.skillImportFile,
                onTap: () => Navigator.of(ctx).pop(SkillImportSource.file),
              ),
              if (isDesktop) ...[
                const SizedBox(height: AppSpacing.sm),
                _SkillImportOptionCard(
                  icon: Icons.folder_open_outlined,
                  title: l10n.skillImportFolder,
                  onTap: () => Navigator.of(ctx).pop(SkillImportSource.folder),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              _SkillImportOptionCard(
                icon: Icons.content_paste_outlined,
                title: l10n.skillImportPaste,
                onTap: () => Navigator.of(ctx).pop(SkillImportSource.paste),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 选择本地文件或压缩包并解析其中的全部技能包（兼容移动端 SAF bytes 读取）
  static Future<List<SkillPackage>?> pickArchiveOrFilePackages(
    BuildContext context,
    SettingsStudioHost viewModel,
  ) async {
    final isMobile = context.isMobilePlatform;
    final l10n = context.l10n;
    final file = await viewModel.pickLocalFile(
      type: isMobile ? PickedFileKind.any : PickedFileKind.custom,
      loadBytes: isMobile,
      allowedExtensions: isMobile ? null : const ['zip', 'skill', 'md'],
    );
    if (file == null || !context.mounted) return null;
    final bytes = file.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return viewModel.readSkillImportBytesAll(bytes, file.name);
    }
    final path = file.path;
    if (path == null || path.isEmpty) {
      throw FormatException(l10n.skillFileUnreadable);
    }
    return viewModel.readSkillImportFileAll(path, filename: file.name);
  }

  /// 选择本地文件夹并解析其中的全部技能包
  static Future<List<SkillPackage>?> pickDirectoryPackages(
    BuildContext context,
    SettingsStudioHost viewModel,
  ) async {
    final path = await viewModel.pickLocalDirectory();
    if (path == null || !context.mounted) return null;
    return viewModel.readSkillImportDirectoryAll(path);
  }

  /// 打开单技能包导入预览与保存弹窗
  static Future<Skill?> openSinglePackageImportDialog(
    BuildContext context,
    SettingsStudioHost viewModel,
    SkillPackage package,
  ) {
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        skill: package.skill,
        isImportMode: true,
        // 导入压缩包/文件时直接展示直观的结构化预览与可点击资源文件清单
        initialRawMode: false,
        previewFiles: package.files,
        existingCategories: viewModel.skillCategories,
        onSave: (skill) => viewModel.importSkillPackage(package, skill),
      ),
    );
  }

  /// 打开粘贴原始 Markdown 内容导入弹窗
  static Future<Skill?> openPasteImportDialog(
    BuildContext context,
    SettingsStudioHost viewModel,
  ) {
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        isImportMode: true,
        initialRawMode: true,
        existingCategories: viewModel.skillCategories,
        onSave: (skill) => viewModel.saveCustomSkill(skill, requireNew: true),
      ),
    );
  }

  /// 完整单技能导入向导（来源选择弹窗 -> 文件/文件夹/粘贴 -> 编辑器确认保存）
  static Future<Skill?> runInteractiveImportDialog(
    BuildContext context,
    SettingsStudioHost viewModel,
  ) async {
    final source = await showImportSourceDialog(context);
    if (source == null || !context.mounted) return null;
    try {
      if (source == SkillImportSource.paste) {
        return await openPasteImportDialog(context, viewModel);
      }
      final packages = source == SkillImportSource.file
          ? await pickArchiveOrFilePackages(context, viewModel)
          : await pickDirectoryPackages(context, viewModel);
      if (packages == null || !context.mounted) return null;
      if (packages.length != 1) {
        throw FormatException(context.l10n.skillErrorOneEntry);
      }
      return await openSinglePackageImportDialog(
        context,
        viewModel,
        packages.single,
      );
    } catch (error) {
      if (context.mounted) showSkillError(context, error);
      return null;
    }
  }

  static Future<Skill?> openNewSkillDialog(
    BuildContext context,
    SettingsStudioHost viewModel,
  ) {
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        existingCategories: viewModel.skillCategories,
        onSave: (skill) => viewModel.saveCustomSkill(skill, requireNew: true),
      ),
    );
  }

  static Future<Skill?> openEditSkillDialog(
    BuildContext context,
    SettingsStudioHost viewModel,
    Skill skill, {
    VoidCallback? onAfterResetDefault,
  }) {
    final overridden = viewModel.isBuiltinSkillOverridden(skill.id);
    return AppDialogScaffold.show<Skill>(
      context: context,
      builder: (_) => SkillEditorDialog(
        skill: skill,
        isOverridden: overridden,
        existingCategories: viewModel.skillCategories,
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
    SettingsStudioHost viewModel,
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
    SettingsStudioHost viewModel,
    Skill skill,
  ) async {
    try {
      final bytes = await viewModel.exportSkillPackage(skill);
      if (!context.mounted) return;
      final name = kSkillIdPattern.hasMatch(skill.id) ? skill.id : 'skill';
      final path = await viewModel.saveLocalFileBytes(
        fileName: '$name.zip',
        bytes: bytes,
        allowedExtensions: const ['zip'],
      );
      if (path == null) return;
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
    SettingsStudioHost viewModel,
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

/// 技能导入方式选择卡片 (Notion 风格可点击选项行)
class _SkillImportOptionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _SkillImportOptionCard({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.mdLg,
        vertical: AppSpacing.md,
      ),
      radius: AppRadius.md,
      backgroundColor: colors.elevatedBackground,
      borderWidth: 0,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.primaryTint,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(icon, size: 17, color: colors.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(Icons.chevron_right_rounded, size: 18, color: colors.textMuted),
        ],
      ),
    );
  }
}

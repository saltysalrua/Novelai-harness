import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';

/// 跨平台项目文件浏览与单文件清理弹窗（桌面端与安卓端通用）：
/// 解决安卓应用私有目录无法用系统文件管理器直接清理 Agent 中间垃圾文件的问题。
class WorkspaceFileBrowserDialog extends StatefulWidget {
  final String workspaceDirectory;
  final String projectName;
  final SettingsController controller;

  const WorkspaceFileBrowserDialog({
    super.key,
    required this.workspaceDirectory,
    required this.projectName,
    required this.controller,
  });

  static Future<bool> show(
    BuildContext context, {
    required String workspaceDirectory,
    required String projectName,
    required SettingsController controller,
  }) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => WorkspaceFileBrowserDialog(
        workspaceDirectory: workspaceDirectory,
        projectName: projectName,
        controller: controller,
      ),
    );
    return changed ?? false;
  }

  @override
  State<WorkspaceFileBrowserDialog> createState() =>
      _WorkspaceFileBrowserDialogState();
}

class _WorkspaceFileBrowserDialogState
    extends State<WorkspaceFileBrowserDialog> {
  String _currentRelDir = '.';
  List<WorkspaceEntryInfo> _entries = const [];
  bool _loading = true;
  bool _mutated = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadEntries());
  }

  Future<void> _loadEntries() async {
    setState(() => _loading = true);
    try {
      final entries = await widget.controller.listWorkspaceProjectEntries(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativeDir: _currentRelDir,
      );
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'loadEntries',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _loading = false);
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    }
  }

  Future<void> _recoverCurrentDirIfMissing() async {
    var candidate = _currentRelDir;
    while (candidate != '.' && candidate.isNotEmpty) {
      final exists = await widget.controller.workspaceProjectDirExists(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativeDir: candidate,
      );
      if (exists) break;
      final parts = candidate.split('/')..removeLast();
      candidate = parts.isEmpty ? '.' : parts.join('/');
    }
    if (candidate != _currentRelDir) {
      _currentRelDir = candidate;
    }
  }

  void _navigateUp() {
    if (_currentRelDir == '.' || _currentRelDir.isEmpty) return;
    final parts = _currentRelDir.split('/')..removeLast();
    _currentRelDir = parts.isEmpty ? '.' : parts.join('/');
    unawaited(_loadEntries());
  }

  Future<void> _deleteEntry(WorkspaceEntryInfo entry) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: l10n.settingsWorkspaceBrowserDeleteFileTitle(entry.name),
        message: l10n.settingsWorkspaceBrowserDeleteFileMessage,
        confirmLabel: l10n.settingsWorkspaceProjectDelete,
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.controller.deleteWorkspaceProjectEntry(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativePath: entry.relativePath,
      );
      _mutated = true;
      await _loadEntries();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'deleteEntry',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    }
  }

  Future<void> _cleanTemp() async {
    final l10n = context.l10n;
    try {
      final result = await widget.controller.cleanWorkspaceProjectTemp(
        workspaceDirectory: widget.workspaceDirectory,
        name: widget.projectName,
      );
      if (!mounted) return;
      if (result.removedCount > 0) {
        _mutated = true;
        showAppToast(
          context,
          message: l10n.settingsWorkspaceCleanedToast(
            result.removedCount,
            _formatSize(result.freedBytes),
          ),
          tone: AppToastTone.success,
        );
        await _recoverCurrentDirIfMissing();
        if (!mounted) return;
        await _loadEntries();
      } else {
        showAppToast(
          context,
          message: l10n.settingsWorkspaceCleanedNothingToast,
          tone: AppToastTone.info,
        );
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'cleanTemp',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    }
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final canGoUp = _currentRelDir != '.' && _currentRelDir.isNotEmpty;

    return AppDialogScaffold(
      minimalChrome: true,
      title: l10n.settingsWorkspaceBrowserTitle(widget.projectName),
      width: 560,
      onClose: () => Navigator.of(context).pop(_mutated),
      body: SizedBox(
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  if (canGoUp) ...[
                    AppIconButton(
                      icon: Icons.arrow_upward_rounded,
                      size: 28,
                      iconSize: 16,
                      tooltip: l10n.settingsWorkspaceBrowserUp,
                      onPressed: _navigateUp,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Expanded(
                    child: Text(
                      canGoUp ? '/$_currentRelDir' : '/',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _entries.isEmpty
                  ? Center(
                      child: AppEmptyState(
                        icon: Icons.folder_open_rounded,
                        title: l10n.settingsWorkspaceBrowserEmpty,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.xs,
                      ),
                      itemCount: _entries.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.xs),
                      itemBuilder: (context, index) {
                        final entry = _entries[index];
                        return Material(
                          color: colors.mutedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: entry.isDirectory
                                ? () {
                                    _currentRelDir = entry.relativePath;
                                    unawaited(_loadEntries());
                                  }
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.smMd,
                                vertical: AppSpacing.sm,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    entry.isDirectory
                                        ? Icons.folder_rounded
                                        : Icons.insert_drive_file_outlined,
                                    size: 18,
                                    color: entry.isDirectory
                                        ? colors.accent
                                        : colors.textSecondary,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      entry.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Text(
                                    _formatSize(entry.sizeBytes),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  AppIconButton(
                                    icon: Icons.delete_outline_rounded,
                                    size: 28,
                                    iconSize: 16,
                                    tooltip:
                                        l10n.settingsWorkspaceProjectDelete,
                                    onPressed: () =>
                                        unawaited(_deleteEntry(entry)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.settingsWorkspaceProjectCleanTemp,
          icon: Icons.cleaning_services_outlined,
          onPressed: () => unawaited(_cleanTemp()),
        ),
        AppActionButton(
          label: l10n.close,
          variant: AppActionButtonVariant.primary,
          onPressed: () => Navigator.of(context).pop(_mutated),
        ),
      ],
    );
  }
}

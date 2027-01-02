import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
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
    final changed = await AppDialogScaffold.show<bool>(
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
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  String _currentRelDir = '.';
  String? _failedRelDir;
  List<WorkspaceEntryInfo> _entries = const [];
  bool _loading = true;
  Object? _loadError;
  int _loadGeneration = 0;
  bool _mutated = false;
  bool _cleaningTemp = false;
  final Set<String> _openingPaths = <String>{};
  final Set<String> _exportingPaths = <String>{};
  final Set<String> _deletingPaths = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadEntries());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadEntries({String? targetRelDir}) async {
    final requestedDir = targetRelDir ?? _currentRelDir;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
      _failedRelDir = null;
    });
    try {
      final effectiveDir = requestedDir != '.' && requestedDir.isNotEmpty
          ? await _resolveExistingDir(startRelDir: requestedDir)
          : requestedDir;
      final entries = await widget.controller.listWorkspaceProjectEntries(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativeDir: effectiveDir,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _currentRelDir = effectiveDir;
        _entries = entries;
        _loading = false;
        _loadError = null;
        _failedRelDir = null;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'loadEntries',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadError = error;
        _failedRelDir = requestedDir;
      });
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    }
  }

  Future<String> _resolveExistingDir({String? startRelDir}) async {
    var candidate = startRelDir ?? _currentRelDir;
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
    return candidate;
  }

  void _navigateUp() {
    if (_currentRelDir == '.' || _currentRelDir.isEmpty) return;
    final parts = _currentRelDir.split('/')..removeLast();
    final parentDir = parts.isEmpty ? '.' : parts.join('/');
    unawaited(_loadEntries(targetRelDir: parentDir));
  }

  Future<void> _openEntry(WorkspaceEntryInfo entry) async {
    if (entry.isDirectory) {
      await _loadEntries(targetRelDir: entry.relativePath);
      return;
    }
    if (_openingPaths.contains(entry.relativePath) ||
        _exportingPaths.contains(entry.relativePath) ||
        _deletingPaths.contains(entry.relativePath)) {
      return;
    }
    setState(() => _openingPaths.add(entry.relativePath));
    try {
      final ok = await widget.controller.openWorkspaceProjectFile(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativePath: entry.relativePath,
      );
      if (!ok && mounted) {
        showAppToast(
          context,
          message: context.l10n.chatMediaOpenFailedToast,
          tone: AppToastTone.error,
        );
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'openEntry',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    } finally {
      if (mounted) {
        setState(() => _openingPaths.remove(entry.relativePath));
      }
    }
  }

  Future<void> _exportEntry(WorkspaceEntryInfo entry) async {
    if (entry.isDirectory) return;
    if (_openingPaths.contains(entry.relativePath) ||
        _exportingPaths.contains(entry.relativePath) ||
        _deletingPaths.contains(entry.relativePath)) {
      return;
    }
    final l10n = context.l10n;
    setState(() => _exportingPaths.add(entry.relativePath));
    try {
      final saved = await widget.controller.exportWorkspaceProjectFile(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativePath: entry.relativePath,
      );
      if (!mounted || saved == null || saved.isEmpty) return;
      showAppToast(
        context,
        message: l10n.settingsWorkspaceBrowserExportedToast(saved),
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceFileBrowserDialog',
        operation: 'exportEntry',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(context, message: '$error', tone: AppToastTone.error);
    } finally {
      if (mounted) {
        setState(() => _exportingPaths.remove(entry.relativePath));
      }
    }
  }

  Future<void> _deleteEntry(WorkspaceEntryInfo entry) async {
    if (_deletingPaths.contains(entry.relativePath)) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.settingsWorkspaceBrowserDeleteFileTitle(entry.name),
      message: l10n.settingsWorkspaceBrowserDeleteFileMessage,
      confirmLabel: l10n.settingsWorkspaceProjectDelete,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    if (_deletingPaths.contains(entry.relativePath)) return;
    setState(() => _deletingPaths.add(entry.relativePath));
    try {
      await widget.controller.deleteWorkspaceProjectEntry(
        workspaceDirectory: widget.workspaceDirectory,
        projectName: widget.projectName,
        relativePath: entry.relativePath,
      );
      _mutated = true;
      if (!mounted) return;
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
    } finally {
      if (mounted) {
        setState(() => _deletingPaths.remove(entry.relativePath));
      } else {
        _deletingPaths.remove(entry.relativePath);
      }
    }
  }

  Future<void> _cleanTemp() async {
    if (_cleaningTemp) return;
    final l10n = context.l10n;
    setState(() => _cleaningTemp = true);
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
        final targetDir = await _resolveExistingDir();
        if (!mounted) return;
        await _loadEntries(targetRelDir: targetDir);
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
    } finally {
      if (mounted) {
        setState(() => _cleaningTemp = false);
      } else {
        _cleaningTemp = false;
      }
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

  Widget _buildSkeletonList() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            const AppSkeletonBox(
              width: double.infinity,
              height: 44,
              radius: AppRadius.md,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntriesBody(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 28, color: colors.error),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.settingsWorkspaceBrowserLoadFailed,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '$_loadError',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              AppActionButton(
                label: l10n.settingsWorkspaceRetry,
                icon: Icons.refresh_rounded,
                onPressed: () => unawaited(
                  _loadEntries(targetRelDir: _failedRelDir ?? _currentRelDir),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_entries.isEmpty) {
      return Center(
        child: AppEmptyState(
          icon: Icons.folder_open_rounded,
          title: l10n.settingsWorkspaceBrowserEmpty,
        ),
      );
    }

    return AppScrollFadeEdge(
      scrimColor: colors.cardBackground,
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
        itemCount: _entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
        itemBuilder: (context, index) {
          final entry = _entries[index];
          final isDeleting = _deletingPaths.contains(entry.relativePath);
          final isOpening = _openingPaths.contains(entry.relativePath);
          final isExporting = _exportingPaths.contains(entry.relativePath);
          final isRowBusy = isOpening || isExporting || isDeleting;
          return AppTactileSurface(
            tier: AppTactileTier.row,
            enabled: !isRowBusy,
            onTap: isRowBusy ? null : () => unawaited(_openEntry(entry)),
            borderRadius: BorderRadius.circular(AppRadius.md),
            backgroundColor: colors.mutedBackground,
            hoverColor: context.controlHoverOver(colors.mutedBackground),
            borderColor: context.surfaceBorderColor,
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
                  child: AppTooltip(
                    message: entry.name,
                    child: Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: colors.textPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xsSm),
                Text(
                  _formatSize(entry.sizeBytes),
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
                if (entry.isDirectory) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colors.textMuted,
                  ),
                ] else ...[
                  const SizedBox(width: AppSpacing.xs),
                  AppAsyncIconButton(
                    isLoading: isOpening,
                    icon: Icons.open_in_new_rounded,
                    size: 28,
                    iconSize: 15,
                    tooltip: l10n.settingsWorkspaceBrowserOpen,
                    onPressed: isRowBusy
                        ? null
                        : () => unawaited(_openEntry(entry)),
                  ),
                  AppAsyncIconButton(
                    isLoading: isExporting,
                    icon: Icons.download_rounded,
                    size: 28,
                    iconSize: 16,
                    tooltip: l10n.settingsWorkspaceBrowserExport,
                    onPressed: isRowBusy
                        ? null
                        : () => unawaited(_exportEntry(entry)),
                  ),
                ],
                const SizedBox(width: AppSpacing.xs),
                AppAsyncIconButton(
                  isLoading: isDeleting,
                  icon: Icons.delete_outline_rounded,
                  size: 28,
                  iconSize: 16,
                  tooltip: l10n.settingsWorkspaceProjectDelete,
                  onPressed: isRowBusy
                      ? null
                      : () => unawaited(_deleteEntry(entry)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final canGoUp = _currentRelDir != '.' && _currentRelDir.isNotEmpty;
    final displayPath = canGoUp ? '/$_currentRelDir' : '/';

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
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 28),
                child: Row(
                  children: [
                    AppIconButton(
                      icon: Icons.arrow_upward_rounded,
                      size: 28,
                      iconSize: 16,
                      tooltip: l10n.settingsWorkspaceBrowserUp,
                      onPressed: canGoUp && !_loading ? _navigateUp : null,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: AppTooltip(
                        message: displayPath,
                        child: Text(
                          displayPath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.monoStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!_loading &&
                _loadError == null &&
                _entries.any((entry) => entry.isIncomplete))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: Text(
                  l10n.settingsWorkspaceBrowserPartial,
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ),
            Expanded(
              child: AppSkeletonReveal(
                isLoaded: !_loading,
                skeleton: _buildSkeletonList(),
                child: _buildEntriesBody(context),
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.settingsWorkspaceProjectCleanTemp,
          icon: Icons.cleaning_services_outlined,
          isLoading: _cleaningTemp,
          onPressed: _cleaningTemp ? null : () => unawaited(_cleanTemp()),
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

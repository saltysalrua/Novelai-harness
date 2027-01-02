import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/skill_error_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_copy_feedback_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// Skill 查看 / 编辑 / 导入对话框 (支持 Pi 标准 SKILL.md 导入导出与包内资源预览)
///
/// 采用 Notion 极简一体无分割线布局，柔底输入框与平滑滚轮。
class SkillEditorDialog extends StatefulWidget {
  final Skill? skill;
  final bool isImportMode;

  /// 指定初始视图是否为原始 SKILL.md；为空时沿用 [isImportMode]（兼容旧调用与测试）。
  final bool? initialRawMode;

  /// 导入预览阶段的内存资源映射（未落盘前即可直接点击预览）
  final Map<String, Uint8List>? previewFiles;

  /// 已安装技能包的资源读取回调（点击资源文件时按需读取）
  final Future<Uint8List> Function(String path)? onReadResource;

  /// 内置技能是否已被本地修改覆盖
  final bool isOverridden;

  /// 恢复内置技能默认版本回调
  final Future<void> Function()? onResetDefault;

  /// 可选已有分类列表（用于快捷点选填充）
  final List<String> existingCategories;

  final Future<void> Function(Skill skill)? onSave;

  const SkillEditorDialog({
    super.key,
    this.skill,
    this.isImportMode = false,
    this.initialRawMode,
    this.previewFiles,
    this.onReadResource,
    this.isOverridden = false,
    this.onResetDefault,
    this.existingCategories = const [],
    this.onSave,
  });

  @override
  State<SkillEditorDialog> createState() => _SkillEditorDialogState();
}

enum _SkillEditorViewMode { structured, raw }

class _SkillEditorDialogState extends State<SkillEditorDialog>
    with AppCopyFeedbackMixin {
  late final TextEditingController _idController;
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _categoryController;
  late final TextEditingController _promptController;
  late final TextEditingController _rawMdController;
  late final SmoothWheelScrollController _structuredScrollController;

  bool _disableInvocation = false;
  bool _saving = false;
  int _errorShakeTrigger = 0;
  Map<String, Object?> _extraFrontmatter = const {};
  _SkillEditorViewMode _viewMode = _SkillEditorViewMode.structured;

  // 包内资源预览状态
  String? _selectedResourcePath;
  bool _loadingResource = false;
  String? _previewResourceText;
  Uint8List? _previewResourceImage;
  String? _previewResourceNotice;

  @override
  void initState() {
    super.initState();
    final s = widget.skill;
    _idController = TextEditingController(text: s?.id ?? '');
    _nameController = TextEditingController(text: s?.name ?? '');
    _descController = TextEditingController(text: s?.description ?? '');
    _categoryController = TextEditingController(text: s?.category ?? '');
    _promptController = TextEditingController(text: s?.systemPrompt ?? '');
    _disableInvocation = s?.disableModelInvocation ?? false;
    _extraFrontmatter = s?.extraFrontmatter ?? const {};
    _structuredScrollController = SmoothWheelScrollController();

    _rawMdController = TextEditingController(
      text: s != null ? s.toSkillMd() : '',
    );
    final openRaw = widget.initialRawMode ?? widget.isImportMode;
    _viewMode = openRaw
        ? _SkillEditorViewMode.raw
        : _SkillEditorViewMode.structured;
  }

  @override
  void dispose() {
    _structuredScrollController.dispose();
    _idController.dispose();
    _nameController.dispose();
    _descController.dispose();
    _categoryController.dispose();
    _promptController.dispose();
    _rawMdController.dispose();
    super.dispose();
  }

  bool _syncFromRaw() {
    try {
      final parsed = Skill.fromSkillMd(
        _rawMdController.text,
        defaultId: _idController.text.trim().isNotEmpty
            ? _idController.text.trim()
            : 'imported-skill',
      );
      setState(() {
        _idController.text = parsed.id;
        _nameController.text = parsed.name;
        _descController.text = parsed.description;
        _categoryController.text = parsed.category;
        _promptController.text = parsed.systemPrompt;
        _disableInvocation = parsed.disableModelInvocation;
        _extraFrontmatter = parsed.extraFrontmatter;
      });
      return true;
    } catch (error) {
      _showError(error);
      return false;
    }
  }

  void _showError(Object error) {
    setState(() => _errorShakeTrigger++);
    showAppToast(
      context,
      message: skillErrorText(context.l10n, error),
      tone: AppToastTone.error,
    );
  }

  void _copySkillMd(AppLocalizations l10n) {
    if (_viewMode == _SkillEditorViewMode.structured) {
      _syncToRaw();
    }
    unawaited(Clipboard.setData(ClipboardData(text: _rawMdController.text)));
    triggerCopyFeedback();
    showAppToast(
      context,
      message: l10n.skillCopySuccess,
      tone: AppToastTone.success,
    );
  }

  void _syncToRaw() {
    final skill = Skill(
      id: _idController.text.trim(),
      name: _nameController.text.trim(),
      description: _descController.text.trim(),
      category: _categoryController.text.trim(),
      systemPrompt: _promptController.text.trim(),
      disableModelInvocation: _disableInvocation,
      extraFrontmatter: _extraFrontmatter,
    );
    _rawMdController.text = skill.toSkillMd();
  }

  Future<void> _selectResourcePath(String path) async {
    if (_selectedResourcePath == path) {
      setState(() {
        _selectedResourcePath = null;
        _previewResourceText = null;
        _previewResourceImage = null;
        _previewResourceNotice = null;
      });
      return;
    }
    setState(() {
      _selectedResourcePath = path;
      _loadingResource = true;
      _previewResourceText = null;
      _previewResourceImage = null;
      _previewResourceNotice = null;
    });
    try {
      Uint8List? bytes = widget.previewFiles?[path];
      bytes ??= await widget.onReadResource?.call(path);
      if (!mounted || _selectedResourcePath != path) return;
      if (bytes == null) {
        setState(() {
          _loadingResource = false;
          _previewResourceNotice = context.l10n.skillErrorMissingResource;
        });
        return;
      }
      final lower = path.toLowerCase();
      final isImage = [
        '.png',
        '.jpg',
        '.jpeg',
        '.webp',
        '.gif',
      ].any(lower.endsWith);
      if (isImage) {
        setState(() {
          _loadingResource = false;
          _previewResourceImage = bytes;
        });
        return;
      }
      try {
        final decoded = utf8.decode(bytes);
        if (decoded.contains('\u0000')) {
          throw const FormatException('binary');
        }
        final trimmed = decoded.length > 6000
            ? '${decoded.substring(0, 6000)}\n…'
            : decoded;
        setState(() {
          _loadingResource = false;
          _previewResourceText = trimmed;
        });
      } catch (_) {
        setState(() {
          _loadingResource = false;
          _previewResourceNotice = context.l10n.skillResourceBinaryHint(
            bytes!.length,
          );
        });
      }
    } catch (error) {
      if (!mounted || _selectedResourcePath != path) return;
      setState(() {
        _loadingResource = false;
        _previewResourceNotice = skillErrorText(context.l10n, error);
      });
    }
  }

  Future<void> _handleResetDefault() async {
    if (_saving || widget.onResetDefault == null) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.skillResetDefault,
      message: widget.skill?.name ?? widget.skill?.id ?? '',
      confirmLabel: l10n.skillResetDefault,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.onResetDefault!.call();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isBuiltin = widget.skill?.isBuiltin ?? false;

    return AppDialogScaffold(
      minimalChrome: true,
      title: widget.isImportMode
          ? l10n.skillDialogImportTitle
          : (widget.skill == null
                ? l10n.skillDialogNewTitle
                : l10n.skillDialogEditTitle(widget.skill!.name)),
      subtitle: widget.skill?.id,
      width: 700,
      height: 650,
      barrierDismissible: !_saving,
      onClose: _saving ? null : () => Navigator.of(context).pop(),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.smMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 视图切换模式 + 状态徽标
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppSegmentedCardBar<_SkillEditorViewMode>(
                    items: [
                      AppSegmentedItem(
                        value: _SkillEditorViewMode.structured,
                        label: l10n.skillEditorTabStructured,
                      ),
                      AppSegmentedItem(
                        value: _SkillEditorViewMode.raw,
                        label: l10n.skillEditorTabRaw,
                      ),
                    ],
                    selectedValue: _viewMode,
                    onValueChanged: (mode) {
                      if (mode == _SkillEditorViewMode.structured &&
                          _viewMode == _SkillEditorViewMode.raw) {
                        if (!_syncFromRaw()) return;
                      } else if (mode == _SkillEditorViewMode.raw &&
                          _viewMode == _SkillEditorViewMode.structured) {
                        _syncToRaw();
                      }
                      setState(() => _viewMode = mode);
                    },
                  ),
                  if (widget.skill != null)
                    AppBadge(
                      label: isBuiltin
                          ? l10n.settingsBadgeBuiltin
                          : l10n.commonCustom,
                      variant: isBuiltin
                          ? AppBadgeVariant.neutral
                          : AppBadgeVariant.warning,
                      fontSize: 10.5,
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.mdLg),
            if (widget.skill?.resourcePaths.isNotEmpty == true) ...[
              AppCollapsibleSection(
                isCard: true,
                outlined: false,
                backgroundColor: colors.elevatedBackground,
                radius: AppRadius.md,
                headerPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                contentPadding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.smMd,
                ),
                title: l10n.skillPackageFiles(
                  widget.skill!.resourcePaths.length,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 104),
                      child: ListView(
                        shrinkWrap: true,
                        children: widget.skill!.resourcePaths.map((path) {
                          final canPreview =
                              widget.previewFiles != null ||
                              widget.onReadResource != null;
                          final isSelected = _selectedResourcePath == path;
                          return AppTactileSurface(
                            tier: AppTactileTier.row,
                            enabled: canPreview,
                            onTap: canPreview
                                ? () => _selectResourcePath(path)
                                : null,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            backgroundColor: isSelected
                                ? colors.primaryTint
                                : Colors.transparent,
                            hoverColor: isSelected
                                ? colors.primaryTint
                                : context.groupedRowHoverColor,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xsSm,
                              vertical: AppSpacing.xs,
                            ),
                            semanticSelected: isSelected,
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.description_rounded
                                      : Icons.insert_drive_file_outlined,
                                  size: 12,
                                  color: isSelected
                                      ? colors.primary
                                      : colors.textMuted,
                                ),
                                const SizedBox(width: AppSpacing.xsSm),
                                Expanded(
                                  child: Text(
                                    path,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontFamily: AppTheme.monoFontFamily,
                                      fontFamilyFallback:
                                          AppTheme.monoFontFamilyFallback,
                                      color: isSelected
                                          ? colors.primary
                                          : colors.textSecondary,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    AppPanelReveal(
                      visible: _selectedResourcePath != null,
                      enableBlur: false,
                      child: Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: AppSoftContainer(
                          constraints: const BoxConstraints(maxHeight: 140),
                          padding: const EdgeInsets.all(AppSpacing.smMd),
                          radius: AppRadius.sm,
                          backgroundColor: colors.cardBackground,
                          elevation: AppSurfaceElevation.control,
                          child: _loadingResource
                              ? const Center(
                                  child: AppMatrixDotLoader(
                                    variant: AppMatrixDotVariant.orbit,
                                    dotSize: 2.5,
                                    gap: 2.0,
                                  ),
                                )
                              : _previewResourceImage != null
                              ? Center(
                                  child: Image.memory(
                                    _previewResourceImage!,
                                    fit: BoxFit.contain,
                                    height: 116,
                                    cacheHeight:
                                        (116 *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .round()
                                            .clamp(116, 512),
                                    gaplessPlayback: true,
                                  ),
                                )
                              : SingleChildScrollView(
                                  child: SelectableText(
                                    _previewResourceText ??
                                        _previewResourceNotice ??
                                        '',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontFamily: _previewResourceText != null
                                          ? AppTheme.monoFontFamily
                                          : null,
                                      fontFamilyFallback:
                                          _previewResourceText != null
                                          ? AppTheme.monoFontFamilyFallback
                                          : null,
                                      color: _previewResourceText != null
                                          ? colors.textPrimary
                                          : colors.textSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],

            // 正文区 (AppPageStack 只渲染当前页并做轻量单向入场，避免双页交叉淡入淡出导致文字叠影残留)
            Expanded(
              child: AppErrorShake(
                trigger: _errorShakeTrigger,
                child: AppPageStack(
                  index: _viewMode.index,
                  itemCount: 2,
                  itemBuilder: (context, index) =>
                      index == _SkillEditorViewMode.raw.index
                      ? _buildRawEditor(l10n)
                      : _buildStructuredEditor(isBuiltin, l10n),
                ),
              ),
            ),
          ],
        ),
      ),
      footerLeading: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppActionButton(
            label: l10n.skillCopySkillMd,
            icon: isCopied ? Icons.check_rounded : Icons.copy_rounded,
            variant: AppActionButtonVariant.tonal,
            height: AppFormMetrics.controlHeight,
            onPressed: () => _copySkillMd(l10n),
          ),
          if (isBuiltin && widget.isOverridden && widget.onResetDefault != null)
            AppActionButton(
              label: l10n.skillResetDefault,
              icon: Icons.restart_alt_rounded,
              height: AppFormMetrics.controlHeight,
              variant: AppActionButtonVariant.ghost,
              onPressed: _saving ? null : _handleResetDefault,
            ),
        ],
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.skillSave,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }

  Widget _buildStructuredEditor(bool isBuiltin, AppLocalizations l10n) {
    final colors = context.colors;

    return SingleChildScrollView(
      controller: _structuredScrollController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsIdentityFormFields(
            idController: _idController,
            nameController: _nameController,
            descriptionController: _descController,
            idLabel: l10n.toolFieldId,
            idHint: l10n.skillFieldIdHint,
            nameLabel: l10n.toolFieldName,
            nameHint: l10n.skillFieldNameHint,
            descriptionLabel: l10n.skillFieldDescription,
            descriptionHint: l10n.skillFieldDescriptionHint,
            readOnlyId: isBuiltin,
          ),
          const SizedBox(height: AppSpacing.md),
          AppFieldLabel(label: l10n.skillFieldCategory),
          const SizedBox(height: AppSpacing.xsSm),
          AppTextField(
            controller: _categoryController,
            hintText: l10n.skillFieldCategoryHint,
            onChanged: (_) => setState(() {}),
          ),
          if (widget.existingCategories.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Wrap(
              spacing: AppSpacing.xsSm,
              runSpacing: AppSpacing.xsSm,
              children: [
                for (final cat in widget.existingCategories)
                  _SkillCategoryQuickChip(
                    label: cat,
                    selected: _categoryController.text.trim() == cat,
                    onTap: () => setState(() {
                      _categoryController.text =
                          _categoryController.text.trim() == cat ? '' : cat;
                    }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  l10n.skillFieldPrompt,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                AppTactileSurface(
                  tier: AppTactileTier.row,
                  onTap: () =>
                      setState(() => _disableInvocation = !_disableInvocation),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.xxs,
                  ),
                  semanticLabel: l10n.skillFieldDisableInvocation,
                  semanticToggled: _disableInvocation,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: AppCheckbox(
                            value: _disableInvocation,
                            size: 15,
                            onChanged: (v) =>
                                setState(() => _disableInvocation = v),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                      Text(
                        l10n.skillFieldDisableInvocation,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xsSm),
          AppTextField(
            controller: _promptController,
            minLines: 12,
            maxLines: 12,
            monospace: true,
            hintText: l10n.skillFieldPromptHint,
          ),
        ],
      ),
    );
  }

  Widget _buildRawEditor(AppLocalizations l10n) {
    return AppTextField(
      controller: _rawMdController,
      maxLines: null,
      expands: true,
      monospace: true,
      style: const TextStyle(
        fontSize: 12,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
        height: 1.48,
      ),
      hintText: '---\nname: my-skill\ndescription: Skill description...\n---\n\nSkill prompt content...',
      contentPadding: const EdgeInsets.all(AppSpacing.md),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_viewMode == _SkillEditorViewMode.raw && !_syncFromRaw()) return;
    final id = _idController.text.trim();
    final name = _nameController.text.trim();
    if (id.isEmpty) {
      setState(() => _errorShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.skillIdEmptyError,
        tone: AppToastTone.error,
      );
      return;
    }

    final skill = Skill(
      id: widget.skill?.isBuiltin == true ? widget.skill!.id : id,
      name: name.isNotEmpty ? name : id,
      description: _descController.text.trim(),
      category: _categoryController.text.trim(),
      systemPrompt: _promptController.text.trim(),
      disableModelInvocation: _disableInvocation,
      isBuiltin: widget.skill?.isBuiltin ?? false,
      packageId: widget.skill?.packageId,
      resourcePaths: widget.skill?.resourcePaths ?? const [],
      extraFrontmatter: _extraFrontmatter,
    );

    setState(() => _saving = true);
    try {
      await widget.onSave?.call(skill);
      if (mounted) Navigator.of(context).pop(skill);
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _SkillCategoryQuickChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SkillCategoryQuickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      backgroundColor: selected
          ? colors.primaryTint
          : colors.elevatedBackground,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xs,
      ),
      semanticButton: true,
      semanticSelected: selected,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? colors.primary : colors.textSecondary,
        ),
      ),
    );
  }
}

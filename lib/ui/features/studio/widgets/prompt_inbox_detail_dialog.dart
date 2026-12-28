import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/library/prompt_library_controller.dart';

class _InboxCharacterDraft {
  final TextEditingController nameController;
  final TextEditingController promptController;
  final TextEditingController negativeController;

  _InboxCharacterDraft({
    String name = '',
    String prompt = '',
    String negativePrompt = '',
  }) : nameController = TextEditingController(text: name),
       promptController = TextEditingController(text: prompt),
       negativeController = TextEditingController(text: negativePrompt);

  void dispose() {
    nameController.dispose();
    promptController.dispose();
    negativeController.dispose();
  }
}

/// 待整理区条目详情与编辑弹窗：
/// 完整呈现图片、主提示词、主负面词及全部角色提示词（支持直接修改保存、手动建词条或交给后台助手整理）。
class PromptInboxDetailDialog extends StatefulWidget {
  final PromptLibraryController controller;
  final PromptInboxItem item;
  final VoidCallback onOrganizeWithAgent;
  final ValueChanged<PromptInboxItem> onManualConvert;

  const PromptInboxDetailDialog({
    super.key,
    required this.controller,
    required this.item,
    required this.onOrganizeWithAgent,
    required this.onManualConvert,
  });

  static Future<void> show(
    BuildContext context, {
    required PromptLibraryController controller,
    required PromptInboxItem item,
    required VoidCallback onOrganizeWithAgent,
    required ValueChanged<PromptInboxItem> onManualConvert,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      builder: (ctx) => PromptInboxDetailDialog(
        controller: controller,
        item: item,
        onOrganizeWithAgent: onOrganizeWithAgent,
        onManualConvert: onManualConvert,
      ),
    );
  }

  @override
  State<PromptInboxDetailDialog> createState() =>
      _PromptInboxDetailDialogState();
}

class _PromptInboxDetailDialogState extends State<PromptInboxDetailDialog> {
  late final TextEditingController _promptController;
  late final TextEditingController _negativeController;
  late final SmoothWheelScrollController _scrollController;
  final List<_InboxCharacterDraft> _characters = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(text: widget.item.prompt);
    _negativeController = TextEditingController(
      text: widget.item.negativePrompt,
    );
    _scrollController = SmoothWheelScrollController();
    for (final c in widget.item.characterPrompts) {
      _characters.add(
        _InboxCharacterDraft(
          name: c.name,
          prompt: c.prompt,
          negativePrompt: c.negativePrompt,
        ),
      );
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    _negativeController.dispose();
    _scrollController.dispose();
    for (final c in _characters) {
      c.dispose();
    }
    super.dispose();
  }

  PromptInboxItem _buildCurrentItem() {
    final chars = <PromptInboxCharacter>[];
    for (final draft in _characters) {
      final p = draft.promptController.text.trim();
      if (p.isEmpty) continue;
      chars.add(
        PromptInboxCharacter(
          name: draft.nameController.text.trim(),
          prompt: p,
          negativePrompt: draft.negativeController.text.trim(),
        ),
      );
    }
    return widget.item.copyWith(
      prompt: _promptController.text.trim(),
      negativePrompt: _negativeController.text.trim(),
      characterPrompts: chars,
      updatedAt: DateTime.now(),
    );
  }

  bool _hasUnsavedEdits(PromptInboxItem current) {
    final orig = widget.item;
    if (current.prompt != orig.prompt.trim() ||
        current.negativePrompt != orig.negativePrompt.trim() ||
        current.characterPrompts.length != orig.characterPrompts.length) {
      return true;
    }
    for (var i = 0; i < current.characterPrompts.length; i++) {
      final a = current.characterPrompts[i];
      final b = orig.characterPrompts[i];
      if (a.name != b.name.trim() ||
          a.prompt != b.prompt.trim() ||
          a.negativePrompt != b.negativePrompt.trim()) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.controller.updateInboxItem(_buildCurrentItem());
      if (!mounted) return;
      Navigator.of(context).pop();
      showAppToast(
        context,
        message: context.l10n.libraryInboxSavedChanges,
        tone: AppToastTone.success,
        duration: AppToastDurations.brief,
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.libraryEditSaveFailed(e.toString()),
        tone: AppToastTone.error,
        duration: AppToastDurations.short,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _organizeWithAgent() async {
    if (_saving) return;
    final current = _buildCurrentItem();
    if (_hasUnsavedEdits(current)) {
      setState(() => _saving = true);
      try {
        await widget.controller.updateInboxItem(current);
      } catch (e) {
        if (!mounted) return;
        setState(() => _saving = false);
        showAppToast(
          context,
          message: context.l10n.libraryEditSaveFailed(e.toString()),
          tone: AppToastTone.error,
          duration: AppToastDurations.short,
        );
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onOrganizeWithAgent();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final imgPath = widget.item.imagePath?.trim();
    final hasPath = imgPath != null && imgPath.isNotEmpty;
    final previewCacheHeight = (240 * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(240, 1440);

    return AppDialogScaffold(
      title: l10n.libraryInboxDetailTitle,
      width: 660,
      maxHeight: 680,
      minimalChrome: true,
      barrierDismissible: !_saving,
      onClose: _saving ? null : () => Navigator.of(context).pop(),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(
          22,
          AppSpacing.sm,
          22,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasPath) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ColoredBox(
                    color: colors.elevatedBackground,
                    child: LocalFileImage(
                      path: imgPath,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      cacheHeight: previewCacheHeight,
                      gaplessPlayback: true,
                      evictOnDispose: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.mdLg),
            ],
            AppFieldLabel(label: l10n.libraryInboxMainPromptLabel),
            const SizedBox(height: AppSpacing.xsSm),
            TextField(
              controller: _promptController,
              minLines: 3,
              maxLines: 7,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: colors.textPrimary,
              ),
              decoration: appSoftInputDecoration(
                context,
                hintText: l10n.libraryEditFieldPromptHint,
                contentPadding: const EdgeInsets.all(AppSpacing.smMd),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppFieldLabel(label: l10n.libraryInboxMainNegativeLabel),
            const SizedBox(height: AppSpacing.xsSm),
            TextField(
              controller: _negativeController,
              minLines: 2,
              maxLines: 4,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: colors.textPrimary,
              ),
              decoration: appSoftInputDecoration(
                context,
                hintText: l10n.libraryEditFieldNegativeHint,
                contentPadding: const EdgeInsets.all(AppSpacing.smMd),
              ),
            ),
            const SizedBox(height: AppSpacing.mdLg),
            Row(
              children: [
                Expanded(
                  child: AppFieldLabel(
                    label:
                        '${l10n.libraryInboxCharactersLabel} (${_characters.length})',
                  ),
                ),
                AppActionButton(
                  icon: Icons.person_add_alt_1_outlined,
                  label: l10n.charPromptAddCharacter,
                  variant: AppActionButtonVariant.outlined,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xs,
                  ),
                  onPressed: () {
                    setState(() => _characters.add(_InboxCharacterDraft()));
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < _characters.length; i++) ...[
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.smMd),
                padding: const EdgeInsets.all(AppSpacing.smMd),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xsSm,
                            vertical: AppSpacing.xxs,
                          ),
                          decoration: BoxDecoration(
                            color: colors.errorSurface,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Text(
                            '#${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.error,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextField(
                            controller: _characters[i].nameController,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                            decoration: appSoftInputDecoration(
                              context,
                              hintText: l10n.libraryInboxCharacterNameHint,
                              fillColor: colors.cardBackground,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.smMd,
                                vertical: AppSpacing.xsSm,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        AppIconButton(
                          icon: Icons.delete_outline,
                          size: 28,
                          iconSize: 15,
                          iconColor: colors.error,
                          variant: AppIconButtonVariant.ghost,
                          tooltip: l10n.delete,
                          onPressed: () {
                            setState(() {
                              final removed = _characters.removeAt(i);
                              removed.dispose();
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: _characters[i].promptController,
                      minLines: 2,
                      maxLines: 5,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: colors.textPrimary,
                      ),
                      decoration: appSoftInputDecoration(
                        context,
                        hintText: l10n.libraryInboxCharacterPromptHint,
                        fillColor: colors.cardBackground,
                        contentPadding: const EdgeInsets.all(AppSpacing.sm),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    TextField(
                      controller: _characters[i].negativeController,
                      minLines: 1,
                      maxLines: 3,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: colors.textPrimary,
                      ),
                      decoration: appSoftInputDecoration(
                        context,
                        hintText: l10n.libraryInboxCharacterNegativeHint,
                        fillColor: colors.cardBackground,
                        contentPadding: const EdgeInsets.all(AppSpacing.sm),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      footerLeading: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppActionButton(
            icon: Icons.library_add_outlined,
            label: l10n.libraryInboxManualConvert,
            variant: AppActionButtonVariant.outlined,
            onPressed: _saving
                ? null
                : () {
                    final snapshot = _buildCurrentItem();
                    Navigator.of(context).pop();
                    widget.onManualConvert(snapshot);
                  },
          ),
          AppActionButton(
            icon: Icons.auto_awesome_outlined,
            label: l10n.libraryInboxAskAgentOne,
            variant: AppActionButtonVariant.outlined,
            onPressed: _saving ? null : _organizeWithAgent,
          ),
        ],
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          variant: AppActionButtonVariant.ghost,
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          icon: Icons.check_rounded,
          label: l10n.save,
          variant: AppActionButtonVariant.primary,
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

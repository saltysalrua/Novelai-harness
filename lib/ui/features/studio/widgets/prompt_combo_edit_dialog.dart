import 'dart:io';
import 'dart:math' as math;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';

/// 词组合预设新建/编辑弹窗：
/// Notion 极简一体布局，零内部分割线、零图像空边框。

part 'prompt_combo_editor/prompt_combo_draft_models.dart';
part 'prompt_combo_editor/prompt_combo_editor_sections.dart';
part 'prompt_combo_editor/prompt_combo_editor_refs.dart';
part 'prompt_combo_editor/prompt_combo_picker_sheets.dart';

class PromptComboEditDialog extends StatefulWidget {
  final StudioViewModel viewModel;
  final PromptComboEntry? initialEntry;
  final String? initialCategory;
  final String? initialSeries;
  final List<PromptLibraryPreciseRef>? initialPreciseReferences;
  final List<PromptLibraryVibeRef>? initialVibeReferences;
  final Uint8List? initialPreviewBytes;

  const PromptComboEditDialog({
    super.key,
    required this.viewModel,
    this.initialEntry,
    this.initialCategory,
    this.initialSeries,
    this.initialPreciseReferences,
    this.initialVibeReferences,
    this.initialPreviewBytes,
  });

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
    PromptComboEntry? initialEntry,
    String? initialCategory,
    String? initialSeries,
    List<PromptLibraryPreciseRef>? initialPreciseReferences,
    List<PromptLibraryVibeRef>? initialVibeReferences,
    Uint8List? initialPreviewBytes,
  }) {
    return showAppModalDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (ctx) => PromptComboEditDialog(
        viewModel: viewModel,
        initialEntry: initialEntry,
        initialCategory: initialCategory,
        initialSeries: initialSeries,
        initialPreciseReferences: initialPreciseReferences,
        initialVibeReferences: initialVibeReferences,
        initialPreviewBytes: initialPreviewBytes,
      ),
    );
  }

  @override
  State<PromptComboEditDialog> createState() => _PromptComboEditDialogState();
}

class _PromptComboEditDialogState extends State<PromptComboEditDialog> {
  static const String _customCategorySentinel = '自定义...';

  late final TextEditingController _titleController;
  late final TextEditingController _seriesController;
  late final TextEditingController _customCategoryController;
  late final TextEditingController _promptController;
  late final TextEditingController _prefixPromptController;
  late final TextEditingController _suffixPromptController;
  late final TextEditingController _negativePromptController;
  late final TextEditingController _tagsController;
  late final SmoothWheelScrollController _formScrollController;
  final TransformationController _previewTransformController =
      TransformationController();

  late String _selectedCategory;
  bool _isCustomCategory = false;
  String? _previewImagePath;
  Uint8List? _previewBytes;
  double? _previewAspectRatio;
  bool _isSaving = false;
  bool _isDraggingOver = false;
  int _titleShakeTrigger = 0;
  int _promptShakeTrigger = 0;
  int _styleShakeTrigger = 0;
  int _draftRefSeq = 0;
  final List<_DraftComboCharacter> _characterDrafts = [];
  final List<String> _linkedEntryIds = [];
  final List<_DraftPreciseRef> _preciseRefs = [];
  final List<_DraftVibeRef> _vibeRefs = [];

  bool get _isEdit =>
      widget.initialEntry != null && widget.initialEntry!.id.trim().isNotEmpty;

  String get _effectiveCategory =>
      _isCustomCategory ? _customCategoryController.text : _selectedCategory;

  bool get _isStyleCategory =>
      PromptComboEntry.isStyleCategory(_effectiveCategory);

  bool get _supportsNegativePrompt =>
      PromptComboEntry.supportsNegativePrompt(_effectiveCategory);

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    _titleController = TextEditingController(text: entry?.title ?? '');
    _seriesController = TextEditingController(
      text: entry?.series.trim().isNotEmpty == true
          ? entry!.series.trim()
          : (widget.initialSeries?.trim() ?? ''),
    );
    _seriesController.addListener(() {
      if (mounted) setState(() {});
    });
    _promptController = TextEditingController(text: entry?.prompt ?? '');

    final initialPrefix = entry != null && entry.isStyle
        ? entry.effectiveStylePrefix
        : (entry?.prefixPrompt ?? '');
    _prefixPromptController = TextEditingController(text: initialPrefix);
    _suffixPromptController = TextEditingController(
      text: entry?.suffixPrompt ?? '',
    );
    _negativePromptController = TextEditingController(
      text: entry?.negativePrompt ?? '',
    );
    _tagsController = TextEditingController(text: entry?.tags.join(', ') ?? '');
    _formScrollController = SmoothWheelScrollController();

    final cat =
        entry?.category ??
        widget.initialCategory ??
        PromptComboCategories.character;
    if (PromptComboCategories.defaults.contains(cat)) {
      _selectedCategory = cat;
      _isCustomCategory = false;
      _customCategoryController = TextEditingController();
    } else {
      _selectedCategory = _customCategorySentinel;
      _isCustomCategory = true;
      _customCategoryController = TextEditingController(text: cat);
    }

    _previewImagePath = entry?.previewImagePath;
    if (widget.initialPreviewBytes != null &&
        widget.initialPreviewBytes!.isNotEmpty) {
      _previewBytes = widget.initialPreviewBytes;
      _previewAspectRatio = PromptImageProbe.probeBytes(
        widget.initialPreviewBytes!,
      );
    }
    for (final c in entry?.characterPrompts ?? const <PromptInboxCharacter>[]) {
      _characterDrafts.add(
        _DraftComboCharacter(
          name: c.name,
          prompt: c.prompt,
          negativePrompt: c.negativePrompt,
        ),
      );
    }
    _linkedEntryIds.addAll(entry?.linkedEntryIds ?? const <String>[]);
    final seedPrecise =
        widget.initialPreciseReferences ?? entry?.preciseReferences ?? const [];
    for (final ref in seedPrecise) {
      _preciseRefs.add(_DraftPreciseRef.fromSaved(ref));
    }
    final seedVibes =
        widget.initialVibeReferences ?? entry?.vibeReferences ?? const [];
    for (final vibe in seedVibes) {
      _vibeRefs.add(_DraftVibeRef.fromSaved(vibe));
    }
    _resolveInitialAspectRatio();
    _customCategoryController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  void _resolveInitialAspectRatio() {
    final path = _previewImagePath?.trim();
    if (path == null || path.isEmpty) return;
    final cached = PromptImageProbe.getCachedAspectRatio(path);
    if (cached != null) {
      _previewAspectRatio = cached;
      return;
    }
    PromptImageProbe.probeFile(path).then((ratio) {
      if (mounted && ratio != null) {
        setState(() => _previewAspectRatio = ratio);
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _seriesController.dispose();
    _customCategoryController.dispose();
    _promptController.dispose();
    _prefixPromptController.dispose();
    _suffixPromptController.dispose();
    _negativePromptController.dispose();
    _tagsController.dispose();
    _formScrollController.dispose();
    _previewTransformController.dispose();
    for (final c in _characterDrafts) {
      c.dispose();
    }
    super.dispose();
  }

  void _setPreviewBytes(Uint8List bytes, {String? path}) {
    _previewTransformController.value = Matrix4.identity();
    setState(() {
      _previewBytes = bytes;
      _previewImagePath = path;
      _previewAspectRatio = PromptImageProbe.probeBytes(bytes);
    });
  }

  Future<void> _pickLocalImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        withData: true,
      );
      if (!mounted) return;
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        if (file.bytes != null) {
          _setPreviewBytes(file.bytes!, path: file.path);
        } else if (file.path != null) {
          final bytes = await File(file.path!).readAsBytes();
          if (!mounted) return;
          _setPreviewBytes(bytes, path: file.path);
        }
      }
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.libraryEditPickImageFailed(e.toString()),
        tone: AppToastTone.error,
        duration: const Duration(seconds: 2),
      );
    }
  }

  Future<void> _handleDroppedFiles(DropDoneDetails details) async {
    for (final file in details.files) {
      final lower = file.name.toLowerCase();
      if (!lower.endsWith('.png') &&
          !lower.endsWith('.jpg') &&
          !lower.endsWith('.jpeg') &&
          !lower.endsWith('.webp')) {
        continue;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isNotEmpty) {
        _setPreviewBytes(bytes, path: file.path.isNotEmpty ? file.path : null);
        break;
      }
    }
  }

  void _useCurrentCanvasImage() {
    final bytes = widget.viewModel.library.getCurrentCanvasImageBytes();
    if (bytes != null && bytes.isNotEmpty) {
      _setPreviewBytes(bytes);
      showAppToast(
        context,
        message: context.l10n.libraryEditAdoptedCanvasImage,
        tone: AppToastTone.success,
        duration: const Duration(milliseconds: 1200),
      );
    } else {
      showAppToast(
        context,
        message: context.l10n.libraryEditCanvasNoImage,
        tone: AppToastTone.warning,
        duration: const Duration(milliseconds: 1400),
      );
    }
  }

  void _clearPreviewImage() {
    _previewTransformController.value = Matrix4.identity();
    setState(() {
      _previewBytes = null;
      _previewImagePath = null;
      _previewAspectRatio = null;
    });
  }

  void _fillFromCurrentWorkspacePrompt() {
    final current = widget.viewModel.params.prompt.trim();
    if (current.isEmpty) {
      showAppToast(
        context,
        message: context.l10n.libraryEditWorkspacePromptEmpty,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1200),
      );
      return;
    }
    setState(() {
      _promptController.text = current;
    });
  }

  void _fillFromCurrentWorkspaceNegative() {
    final current = widget.viewModel.params.negativePrompt.trim();
    if (current.isEmpty) {
      showAppToast(
        context,
        message: context.l10n.libraryEditWorkspaceNegativeEmpty,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1200),
      );
      return;
    }
    setState(() {
      _negativePromptController.text = current;
    });
  }

  void _fillStyleFromCurrentWorkspace() {
    final params = widget.viewModel.params;
    final prefix = (params.prefixPrompt ?? '').trim();
    final suffix = (params.suffixPrompt ?? '').trim();
    final negative = params.negativePrompt.trim();
    if (prefix.isEmpty && suffix.isEmpty && negative.isEmpty) {
      showAppToast(
        context,
        message: context.l10n.libraryEditWorkspaceStyleEmpty,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }
    setState(() {
      _prefixPromptController.text = prefix;
      _suffixPromptController.text = suffix;
      _negativePromptController.text = negative;
    });
  }

  Future<void> _handleSave() async {
    final title = _titleController.text.trim();
    final isStyle = _isStyleCategory;
    final prompt = isStyle ? '' : _promptController.text.trim();
    final prefixPrompt = isStyle ? _prefixPromptController.text.trim() : '';
    final suffixPrompt = isStyle ? _suffixPromptController.text.trim() : '';
    final negativeRaw = _negativePromptController.text.trim();

    if (title.isEmpty) {
      setState(() => _titleShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.libraryEditTitleEmpty,
        tone: AppToastTone.warning,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }

    final hasAttachedRefs = _preciseRefs.isNotEmpty || _vibeRefs.isNotEmpty;
    final persistedCharacters = <PromptInboxCharacter>[
      for (final d in _characterDrafts)
        if (d.promptController.text.trim().isNotEmpty)
          PromptInboxCharacter(
            name: d.nameController.text.trim(),
            prompt: d.promptController.text.trim(),
            negativePrompt: d.negativeController.text.trim(),
          ),
    ];
    final hasChars = persistedCharacters.isNotEmpty;
    if (isStyle) {
      if (prefixPrompt.isEmpty &&
          suffixPrompt.isEmpty &&
          negativeRaw.isEmpty &&
          !hasChars &&
          !hasAttachedRefs) {
        setState(() => _styleShakeTrigger++);
        showAppToast(
          context,
          message: context.l10n.libraryEditStyleContentEmpty,
          tone: AppToastTone.warning,
          duration: const Duration(milliseconds: 1400),
        );
        return;
      }
    } else if (prompt.isEmpty && !hasChars && !hasAttachedRefs) {
      setState(() => _promptShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.libraryEditPromptEmpty,
        tone: AppToastTone.warning,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final finalCategory = _isCustomCategory
          ? (_customCategoryController.text.trim().isNotEmpty
                ? _customCategoryController.text.trim()
                : PromptComboCategories.other)
          : _selectedCategory;

      final allowNeg = PromptComboEntry.supportsNegativePrompt(finalCategory);
      final negativePrompt = allowNeg ? negativeRaw : '';

      final rawTags = _tagsController.text
          .split(RegExp(r'[,，\n]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      String? savedImagePath = _previewImagePath;
      if (_previewBytes != null) {
        savedImagePath = await widget.viewModel.library.savePreviewFromBytes(
          _previewBytes!,
        );
      } else if (_previewImagePath != null &&
          !_previewImagePath!.contains('prompt_previews')) {
        savedImagePath = await widget.viewModel.library.savePreviewFromPath(
          _previewImagePath!,
        );
      }

      // 落盘所有关联精准参考图与 Vibe 原图/缩略图到托管目录
      final persistedPreciseRefs = <PromptLibraryPreciseRef>[];
      for (final draft in _preciseRefs) {
        var imgPath = draft.savedPath;
        if (draft.pendingBytes != null && draft.pendingBytes!.isNotEmpty) {
          imgPath = await widget.viewModel.library.savePreviewFromBytes(
            draft.pendingBytes!,
            prefix: 'ref',
          );
        } else if (imgPath != null && !imgPath.contains('prompt_previews')) {
          imgPath = await widget.viewModel.library.savePreviewFromPath(imgPath);
        }
        if (imgPath == null || imgPath.trim().isEmpty) continue;
        persistedPreciseRefs.add(
          PromptLibraryPreciseRef(
            id: draft.id,
            imagePath: imgPath,
            fileName: draft.fileName,
            type: draft.type,
            preferSameOutfit: draft.preferSameOutfit,
            strength: draft.strength,
            fidelity: draft.fidelity,
            informationExtracted: draft.informationExtracted,
            enabled: draft.enabled,
          ),
        );
      }

      final persistedVibeRefs = <PromptLibraryVibeRef>[];
      for (final draft in _vibeRefs) {
        var rawPath = draft.savedRawPath;
        if (draft.pendingRawBytes != null &&
            draft.pendingRawBytes!.isNotEmpty) {
          rawPath = await widget.viewModel.library.savePreviewFromBytes(
            draft.pendingRawBytes!,
            prefix: 'vibe',
          );
        } else if (rawPath != null && !rawPath.contains('prompt_previews')) {
          rawPath = await widget.viewModel.library.savePreviewFromPath(rawPath);
        }

        var thumbPath = draft.savedThumbPath;
        if (draft.pendingThumbBytes != null &&
            draft.pendingThumbBytes!.isNotEmpty &&
            !identical(draft.pendingThumbBytes, draft.pendingRawBytes)) {
          thumbPath = await widget.viewModel.library.savePreviewFromBytes(
            draft.pendingThumbBytes!,
            prefix: 'vthumb',
          );
        } else if (thumbPath != null &&
            !thumbPath.contains('prompt_previews')) {
          thumbPath = await widget.viewModel.library.savePreviewFromPath(
            thumbPath,
          );
        }

        if ((rawPath == null || rawPath.trim().isEmpty) &&
            draft.encodingsByModel.isEmpty) {
          continue;
        }
        persistedVibeRefs.add(
          PromptLibraryVibeRef(
            id: draft.id,
            displayName: draft.displayName,
            sourceType: draft.sourceType,
            rawImagePath: rawPath,
            thumbnailPath: thumbPath,
            encodingsByModel: draft.encodingsByModel,
            encodedInfoExtractedByModel: draft.encodedInfoExtractedByModel,
            strength: draft.strength,
            informationExtracted: draft.informationExtracted,
            enabled: draft.enabled,
          ),
        );
      }

      final cleanLinkedIds = _linkedEntryIds
          .where((id) => id.trim().isNotEmpty && id != widget.initialEntry?.id)
          .toSet()
          .toList(growable: false);

      final cleanSeries = _seriesController.text.trim();
      final now = DateTime.now();
      if (_isEdit) {
        final updated = widget.initialEntry!.copyWith(
          title: title,
          category: finalCategory,
          series: cleanSeries,
          prompt: prompt,
          negativePrompt: negativePrompt,
          prefixPrompt: prefixPrompt,
          suffixPrompt: suffixPrompt,
          previewImagePath: savedImagePath,
          clearPreviewImage: savedImagePath == null,
          characterPrompts: persistedCharacters,
          linkedEntryIds: cleanLinkedIds,
          preciseReferences: persistedPreciseRefs,
          vibeReferences: persistedVibeRefs,
          updatedAt: now,
          tags: rawTags,
        );
        await widget.viewModel.library.updateEntry(updated);
      } else {
        final newEntry = PromptComboEntry(
          id: 'combo_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          category: finalCategory,
          series: cleanSeries,
          prompt: prompt,
          negativePrompt: negativePrompt,
          prefixPrompt: prefixPrompt,
          suffixPrompt: suffixPrompt,
          previewImagePath: savedImagePath,
          characterPrompts: persistedCharacters,
          linkedEntryIds: cleanLinkedIds,
          preciseReferences: persistedPreciseRefs,
          vibeReferences: persistedVibeRefs,
          createdAt: now,
          updatedAt: now,
          tags: rawTags,
        );
        await widget.viewModel.library.addEntry(newEntry);
      }

      if (!mounted) return;
      final successMessage = _isEdit
          ? context.l10n.libraryEditUpdatedSuccess(title)
          : context.l10n.libraryEditCreatedSuccess(title);
      Navigator.of(context).pop();
      showAppToast(
        context,
        message: successMessage,
        tone: AppToastTone.success,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showAppToast(
        context,
        message: context.l10n.libraryEditSaveFailed(e.toString()),
        tone: AppToastTone.error,
        duration: const Duration(seconds: 2),
      );
    }
  }

  InputDecoration _softFieldDecoration(
    BuildContext context, {
    required String hintText,
    EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 10,
    ),
  }) {
    final colors = context.colors;
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(fontSize: 13, color: colors.textMuted),
      filled: true,
      fillColor: colors.elevatedBackground,
      hoverColor: colors.mutedBackground.withValues(alpha: 0.7),
      contentPadding: contentPadding,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final screenSize = MediaQuery.sizeOf(context);
    final mediaPadding = MediaQuery.paddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final hMargin = screenSize.width < 600 ? 24.0 : 48.0;
    final vMargin = screenSize.height < 600 ? 24.0 : 48.0;
    final safeBottom = math.max(mediaPadding.bottom, viewInsets.bottom);
    final availWidth = math.max(
      240.0,
      screenSize.width - mediaPadding.horizontal - hMargin,
    );
    final availHeight = math.max(
      200.0,
      screenSize.height - mediaPadding.top - safeBottom - vMargin,
    );
    final dialogWidth = (screenSize.width * 0.74).clamp(620.0, 1020.0);
    final dialogHeight = (screenSize.height * 0.80).clamp(480.0, 720.0);

    return PopScope(
      canPop: !_isSaving,
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          final primary = FocusManager.instance.primaryFocus;
          final editingText =
              primary?.context?.findAncestorStateOfType<EditableTextState>() !=
              null;
          if (editingText) {
            node.requestFocus();
            return KeyEventResult.handled;
          }
          if (!_isSaving) {
            Navigator.of(context).pop();
          }
          return KeyEventResult.handled;
        },
        child: Padding(
          padding: EdgeInsets.only(bottom: viewInsets.bottom),
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: dialogWidth,
                height: math.min(dialogHeight, availHeight),
                constraints: BoxConstraints(
                  maxWidth: availWidth,
                  maxHeight: availHeight,
                ),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: colors.borderDefault),
                  boxShadow: context.shadowDialog,
                ),
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 720;
                    if (isNarrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 10, 0),
                            child: _buildDialogTopRow(context),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _formScrollController,
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: (constraints.maxHeight * 0.34)
                                          .clamp(140.0, 240.0),
                                    ),
                                    child: _buildPreviewStage(context),
                                  ),
                                  const SizedBox(height: 8),
                                  _buildPreviewActions(context),
                                  const SizedBox(height: 14),
                                  ..._buildFormFields(context),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                            child: _buildFooterButtons(context),
                          ),
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 左侧纯净完整图片展示区 (无空底框、无垂直分隔线)
                        Expanded(
                          flex: 9,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 22, 10, 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _buildPreviewStage(context)),
                                const SizedBox(height: 10),
                                _buildPreviewActions(context),
                              ],
                            ),
                          ),
                        ),
                        // 右侧一体化 Notion 表单
                        Expanded(
                          flex: 11,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 16, 20, 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildDialogTopRow(context),
                                Expanded(
                                  child: SingleChildScrollView(
                                    controller: _formScrollController,
                                    padding: const EdgeInsets.only(
                                      top: 4,
                                      bottom: 12,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: _buildFormFields(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildFooterButtons(context),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);
}

import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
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
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_split_preview_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_panel_shared.dart';

/// 词组合预设新建/编辑弹窗：
/// Notion 极简一体布局，零内部分割线、零图像空边框。

part 'prompt_combo_editor/prompt_combo_draft_models.dart';
part 'prompt_combo_editor/prompt_combo_editor_sections.dart';
part 'prompt_combo_editor/prompt_combo_editor_style_params.dart';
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
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: true,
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
  final Map<String, ValueNotifier<_DraftPreciseRef>> _preciseRefNotifiers = {};
  final Map<String, ValueNotifier<_DraftVibeRef>> _vibeRefNotifiers = {};
  late final ValueNotifier<PromptLibraryStyleParams> _styleParamsNotifier;
  bool _styleParamsExpanded = false;

  List<PromptComboEntry>? _cachedLibraryEntriesRef;
  int _cachedLibraryEntriesLength = -1;
  List<PromptLibrarySeriesGroup> _cachedSeriesGroups = const [];
  Map<String, PromptComboEntry> _cachedEntriesById = const {};
  List<PromptComboEntry> _cachedLinkableEntries = const [];

  PromptLibraryStyleParams get _styleParams => _styleParamsNotifier.value;
  set _styleParams(PromptLibraryStyleParams value) =>
      _styleParamsNotifier.value = value;

  ValueNotifier<_DraftPreciseRef> _preciseNotifierFor(_DraftPreciseRef draft) {
    final existing = _preciseRefNotifiers[draft.id];
    if (existing != null) return existing;
    final created = ValueNotifier<_DraftPreciseRef>(draft);
    _preciseRefNotifiers[draft.id] = created;
    return created;
  }

  ValueNotifier<_DraftVibeRef> _vibeNotifierFor(_DraftVibeRef draft) {
    final existing = _vibeRefNotifiers[draft.id];
    if (existing != null) return existing;
    final created = ValueNotifier<_DraftVibeRef>(draft);
    _vibeRefNotifiers[draft.id] = created;
    return created;
  }

  void _removePreciseRefAt(int index) {
    final removed = _preciseRefs.removeAt(index);
    _preciseRefNotifiers.remove(removed.id)?.dispose();
  }

  void _removeVibeRefAt(int index) {
    final removed = _vibeRefs.removeAt(index);
    _vibeRefNotifiers.remove(removed.id)?.dispose();
  }

  void _ensureLibraryIndexCache() {
    final entries = widget.viewModel.library.entries;
    if (identical(_cachedLibraryEntriesRef, entries) &&
        _cachedLibraryEntriesLength == entries.length) {
      return;
    }
    _cachedLibraryEntriesRef = entries;
    _cachedLibraryEntriesLength = entries.length;
    _cachedSeriesGroups = groupEntriesBySeries(entries);
    _cachedEntriesById = <String, PromptComboEntry>{
      for (final e in entries)
        if (e.id.isNotEmpty) e.id: e,
    };
    final currentId = widget.initialEntry?.id;
    _cachedLinkableEntries =
        entries.where((e) => e.id.isNotEmpty && e.id != currentId).toList()
          ..sort((a, b) {
            if (a.isCharacter != b.isCharacter) return a.isCharacter ? -1 : 1;
            return a.title.compareTo(b.title);
          });
  }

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
    _styleParamsNotifier = ValueNotifier<PromptLibraryStyleParams>(
      entry?.styleParams ?? const PromptLibraryStyleParams(),
    );
    _styleParamsExpanded = _styleParams.isNotEmpty;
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
  }

  void _resolveInitialAspectRatio() {
    final path = _previewImagePath?.trim();
    if (path == null || path.isEmpty) return;
    final cached = PromptImageProbe.getCachedAspectRatio(path);
    if (cached != null) {
      _previewAspectRatio = cached;
      return;
    }
    unawaited(
      PromptImageProbe.probeFile(path).then((ratio) {
        if (mounted && ratio != null) {
          setState(() => _previewAspectRatio = ratio);
        }
      }),
    );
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
    _styleParamsNotifier.dispose();
    for (final n in _preciseRefNotifiers.values) {
      n.dispose();
    }
    _preciseRefNotifiers.clear();
    for (final n in _vibeRefNotifiers.values) {
      n.dispose();
    }
    _vibeRefNotifiers.clear();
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
      final file = await widget.viewModel.pickLocalFile(
        type: PickedFileKind.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
        loadBytes: true,
      );
      if (!mounted || file == null) return;
      final bytes = file.bytes;
      if (bytes != null && bytes.isNotEmpty) {
        _setPreviewBytes(bytes, path: file.path);
      }
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.watermarkPickImageFailed(e.toString()),
        tone: AppToastTone.error,
        duration: AppToastDurations.short,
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
        duration: AppToastDurations.brief,
      );
    } else {
      showAppToast(
        context,
        message: context.l10n.libraryEditCanvasNoImage,
        tone: AppToastTone.warning,
        duration: AppToastDurations.brief,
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
        duration: AppToastDurations.brief,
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
        duration: AppToastDurations.brief,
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
    final snapshotStyleParams = PromptLibraryStyleParams.fromGenerationParams(
      params,
    );
    setState(() {
      _prefixPromptController.text = prefix;
      _suffixPromptController.text = suffix;
      _negativePromptController.text = negative;
      _styleParams = snapshotStyleParams;
      _styleParamsExpanded = true;
    });
  }

  void _fillStyleParamsFromCurrentWorkspace() {
    final snapshotStyleParams = PromptLibraryStyleParams.fromGenerationParams(
      widget.viewModel.params,
    );
    setState(() {
      _styleParams = snapshotStyleParams;
      _styleParamsExpanded = true;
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
        duration: AppToastDurations.brief,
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
    final hasStyleParams = isStyle && _styleParams.isNotEmpty;
    if (isStyle) {
      if (prefixPrompt.isEmpty &&
          suffixPrompt.isEmpty &&
          negativeRaw.isEmpty &&
          !hasStyleParams &&
          !hasChars &&
          !hasAttachedRefs) {
        setState(() => _styleShakeTrigger++);
        showAppToast(
          context,
          message: context.l10n.libraryEditStyleContentEmpty,
          tone: AppToastTone.warning,
          duration: AppToastDurations.brief,
        );
        return;
      }
    } else if (prompt.isEmpty && !hasChars && !hasAttachedRefs) {
      setState(() => _promptShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.libraryEditPromptEmpty,
        tone: AppToastTone.warning,
        duration: AppToastDurations.brief,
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
      final allowStyle = PromptComboEntry.isStyleCategory(finalCategory);
      final negativePrompt = allowNeg ? negativeRaw : '';
      final persistedStyleParams = allowStyle
          ? _styleParams.normalizedOrNull()
          : null;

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
      for (final rawDraft in _preciseRefs) {
        final draft = _preciseRefNotifiers[rawDraft.id]?.value ?? rawDraft;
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
      for (final rawDraft in _vibeRefs) {
        final draft = _vibeRefNotifiers[rawDraft.id]?.value ?? rawDraft;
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
          styleParams: persistedStyleParams,
          clearStyleParams: persistedStyleParams == null,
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
          styleParams: persistedStyleParams,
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
        duration: AppToastDurations.short,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showAppToast(
        context,
        message: context.l10n.libraryEditSaveFailed(e.toString()),
        tone: AppToastTone.error,
        duration: AppToastDurations.short,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final dialogWidth = (screenSize.width * 0.74).clamp(620.0, 1020.0);
    final dialogHeight = (screenSize.height * 0.80).clamp(480.0, 720.0);

    return AppSplitPreviewDialog(
      width: dialogWidth,
      height: dialogHeight,
      barrierDismissible: !_isSaving,
      unfocusOnEscape: true,
      narrowBuilder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.smMd,
              0,
            ),
            child: _buildDialogTopRow(context),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _formScrollController,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (constraints.maxHeight * 0.34).clamp(
                        140.0,
                        240.0,
                      ),
                    ),
                    child: _buildPreviewStage(context),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildPreviewActions(context),
                  const SizedBox(height: AppSpacing.mdLg),
                  ..._buildFormFields(context),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xsSm,
              AppSpacing.lg,
              AppSpacing.mdLg,
            ),
            child: _buildFooterButtons(context),
          ),
        ],
      ),
      previewPane: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.smMd,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _buildPreviewStage(context)),
            const SizedBox(height: AppSpacing.smMd),
            _buildPreviewActions(context),
          ],
        ),
      ),
      detailPane: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.mdLg,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDialogTopRow(context),
            Expanded(
              child: SingleChildScrollView(
                controller: _formScrollController,
                padding: const EdgeInsets.only(
                  top: AppSpacing.xs,
                  bottom: AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _buildFormFields(context),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.smMd),
            _buildFooterButtons(context),
          ],
        ),
      ),
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);
}

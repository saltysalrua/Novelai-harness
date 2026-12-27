import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/anlas_pricing.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_edit_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

part 'reference/precise_reference_cards.dart';

/// 侧边栏「参考」统一工作区：精准参考 (Precise Reference) ↔ Vibe Transfer ↔ 图生图 (Img2Img)
///
/// - **精准参考**：支持 V5 (角色 / 角色与风格 / 风格 / 服装 + 倾向相同服装 + 强度 0~5.0)
///   与 V4.5 (角色 / 角色与风格 / 风格 + 强度 0~1.0 + 保真度 0~1.0)。
/// - **Vibe Transfer**：支持 V4 / V4.5 (编码式，支持 `.naiv4vibe` / `.naiv4vibebundle` /
///   内嵌 PNG / 原图服务端编码 + 强度归一化) 与 V3 (原图 448×448 直传)；
///   V5 官网暂未开放，V4.5 下与精准参考互斥。
/// - **图生图**：上传单张底图并调整变化强度与噪声量，可一键同步画布分辨率。
class PreciseReferencePage extends StatefulWidget {
  final StudioViewModel viewModel;
  final double topContentInset;

  const PreciseReferencePage({
    super.key,
    required this.viewModel,
    this.topContentInset = 0,
  });

  @override
  State<PreciseReferencePage> createState() => _PreciseReferencePageState();
}

class _PreciseReferencePageState extends State<PreciseReferencePage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  static const Set<String> _imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
  };

  static const Set<String> _vibeExtensions = {
    ..._imageExtensions,
    'naiv4vibe',
    'naiv4vibebundle',
  };

  bool _isDragging = false;
  late Listenable _pageListenable;

  Listenable _buildPageListenable() =>
      Listenable.merge([widget.viewModel, widget.viewModel.workbench]);

  @override
  void initState() {
    super.initState();
    _pageListenable = _buildPageListenable();
  }

  @override
  void didUpdateWidget(covariant PreciseReferencePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _pageListenable = _buildPageListenable();
    }
  }

  bool get _isVibeSubTab => widget.viewModel.workbench.referenceSubTab == 1;
  bool get _isImg2ImgSubTab => widget.viewModel.workbench.referenceSubTab == 2;

  Future<void> _pickFiles() async {
    final isVibe = _isVibeSubTab;
    final isImg2Img = _isImg2ImgSubTab;
    try {
      final files = await widget.viewModel.pickLocalFiles(
        type: PickedFileKind.custom,
        allowedExtensions: (isVibe ? _vibeExtensions : _imageExtensions)
            .toList(),
        allowMultiple: !isImg2Img,
        loadBytes: true,
      );
      if (files.isEmpty) return;

      for (final file in files) {
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) continue;

        if (isImg2Img) {
          await widget.viewModel.workbench.setImg2ImgReferenceFromBytes(
            bytes,
            fileName: file.name,
          );
          break;
        } else if (isVibe) {
          await widget.viewModel.workbench.importVibeReferencesFromFile(
            fileName: file.name,
            bytes: bytes,
          );
        } else {
          widget.viewModel.workbench.addPreciseReferenceFromBytes(
            bytes,
            fileName: file.name,
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, message: '$e', tone: AppToastTone.error);
    }
  }

  Future<void> _pasteFromClipboard() async {
    final isVibe = _isVibeSubTab;
    final isImg2Img = _isImg2ImgSubTab;
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null && bytes.isNotEmpty) {
        if (isImg2Img) {
          await widget.viewModel.workbench.setImg2ImgReferenceFromBytes(
            bytes,
            fileName: 'clipboard.png',
          );
        } else if (isVibe) {
          await widget.viewModel.workbench.importVibeReferencesFromFile(
            fileName: 'clipboard.png',
            bytes: bytes,
          );
        } else {
          widget.viewModel.workbench.addPreciseReferenceFromBytes(
            bytes,
            fileName: 'clipboard.png',
          );
        }
        return;
      }
      final files = await Pasteboard.files();
      final allowed = isVibe ? _vibeExtensions : _imageExtensions;
      var imported = 0;
      for (final path in files) {
        final ext = path.split('.').last.toLowerCase();
        if (!allowed.contains(ext)) continue;
        final data = await widget.viewModel.readLocalFileBytes(path);
        if (data != null && data.isNotEmpty) {
          final baseName = p.basename(path);
          final name = baseName.isNotEmpty ? baseName : 'pasted.$ext';
          if (isImg2Img) {
            final ok = await widget.viewModel.workbench
                .setImg2ImgReferenceFromBytes(data, fileName: name);
            if (ok) imported++;
            break;
          } else if (isVibe) {
            imported += await widget.viewModel.workbench
                .importVibeReferencesFromFile(fileName: name, bytes: data);
          } else {
            widget.viewModel.workbench.addPreciseReferenceFromBytes(
              data,
              fileName: name,
            );
            imported++;
          }
        }
      }
      if (imported == 0 && mounted) {
        showAppToast(
          context,
          message: context.l10n.referenceClipboardEmpty,
          tone: AppToastTone.info,
        );
      }
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, message: '$e', tone: AppToastTone.error);
    }
  }

  NaiGeneratedImage? _currentCanvasImage(StudioViewModel vm) =>
      vm.canvas.selectedImage ??
      (vm.canvas.gallery.isNotEmpty ? vm.canvas.gallery.first : null);

  Future<void> _addCurrentCanvasImage() async {
    final selected = _currentCanvasImage(widget.viewModel);
    if (selected == null) return;
    if (_isImg2ImgSubTab) {
      await widget.viewModel.workbench.sendImageToImg2Img(selected);
    } else if (_isVibeSubTab) {
      await widget.viewModel.workbench.sendImageToVibeTransfer(selected);
    } else {
      await widget.viewModel.workbench.sendImageToPreciseReference(selected);
    }
  }

  Future<void> _handleDropFiles(DropDoneDetails details) async {
    if (_isDragging) {
      setState(() => _isDragging = false);
    }
    final isVibe = _isVibeSubTab;
    final isImg2Img = _isImg2ImgSubTab;
    final allowed = isVibe ? _vibeExtensions : _imageExtensions;

    for (final file in details.files) {
      final name = file.name;
      final lower = name.toLowerCase();
      final ext = lower.contains('.') ? lower.split('.').last : '';
      // 若直接拖入 .naiv4vibe / .naiv4vibebundle，无论当前在哪个子页签都自动导入 Vibe 并切换
      final isExplicitVibeFile =
          ext == 'naiv4vibe' ||
          ext == 'naiv4vibebundle' ||
          lower.contains('.naiv4vibebundle');
      if (!isExplicitVibeFile && ext.isNotEmpty && !allowed.contains(ext)) {
        continue;
      }
      try {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        if (isExplicitVibeFile || isVibe) {
          await widget.viewModel.workbench.importVibeReferencesFromFile(
            fileName: name,
            bytes: bytes,
            switchToTab: isExplicitVibeFile,
          );
        } else if (isImg2Img) {
          await widget.viewModel.workbench.setImg2ImgReferenceFromBytes(
            bytes,
            fileName: name,
          );
          break;
        } else {
          widget.viewModel.workbench.addPreciseReferenceFromBytes(
            bytes,
            fileName: name,
          );
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'PreciseReferencePage',
          operation: 'importDroppedReferenceFile',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return DropTarget(
      onDragEntered: (_) {
        if (!_isDragging && mounted) setState(() => _isDragging = true);
      },
      onDragExited: (_) {
        if (_isDragging && mounted) setState(() => _isDragging = false);
      },
      onDragDone: _handleDropFiles,
      child: Stack(
        children: [
          ListenableBuilder(
            // 保活隐藏页暂停订阅，避免后台重复重建
            listenable: TickerMode.valuesOf(context).enabled
                ? _pageListenable
                : _emptyListenable,
            builder: (context, _) {
              final vm = widget.viewModel;
              final subTab = vm.workbench.referenceSubTab;
              final preciseCount = vm.workbench.effectivePreciseReferenceCount;
              final vibeCount = vm.workbench.effectiveVibeReferenceCount;
              final hasImg2Img = vm.workbench.hasEffectiveImg2Img;

              final tabs = AppSegmentedCardBar<int>(
                items: [
                  AppSegmentedItem<int>(
                    key: const Key('reference_subtab_precise'),
                    value: 0,
                    label: l10n.referenceSubTabPrecise,
                    tooltip: l10n.tabReference,
                    badgeLabel: preciseCount > 0 ? '$preciseCount' : null,
                  ),
                  AppSegmentedItem<int>(
                    key: const Key('reference_subtab_vibe'),
                    value: 1,
                    label: l10n.referenceSubTabVibe,
                    tooltip: l10n.vibeTabTitle,
                    badgeLabel: vibeCount > 0 ? '$vibeCount' : null,
                  ),
                  AppSegmentedItem<int>(
                    key: const Key('reference_subtab_img2img'),
                    value: 2,
                    label: l10n.img2imgTabTitle,
                    tooltip: l10n.img2imgTabTitle,
                    badge: hasImg2Img,
                  ),
                ],
                selectedValue: subTab,
                expand: true,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 5,
                ),
                fontSize: 12,
                onValueChanged: vm.workbench.setReferenceSubTab,
              );
              // 窄屏让分段栏随内容滚入悬浮头部，宽屏仍固定在面板顶部。
              final scrollTabs = widget.topContentInset > 0;
              final pages = AppPageStack(
                index: subTab,
                itemCount: 3,
                itemBuilder: (context, index) {
                  final body = switch (index) {
                    0 => _buildPreciseBody(context, vm),
                    1 => _buildVibeBody(context, vm),
                    _ => _buildImg2ImgBody(context, vm),
                  };
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      scrollTabs ? AppSpacing.lg + widget.topContentInset : 0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: scrollTabs
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              tabs,
                              const SizedBox(height: AppSpacing.md),
                              body,
                            ],
                          )
                        : body,
                  );
                },
              );
              if (scrollTabs) return pages;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: tabs,
                  ),
                  Expanded(child: pages),
                ],
              );
            },
          ),

          // 拖拽导入覆层
          AppDropTargetOverlay(
            isDragging: _isDragging,
            icon: _isImg2ImgSubTab
                ? Icons.transform_outlined
                : (_isVibeSubTab
                      ? Icons.auto_awesome_motion_outlined
                      : Icons.style_outlined),
            title: _isImg2ImgSubTab
                ? l10n.img2imgDropTitle
                : (_isVibeSubTab
                      ? l10n.vibeDropTitle
                      : l10n.referenceDropTitle),
            subtitle: _isImg2ImgSubTab
                ? l10n.img2imgDropSubtitle
                : (_isVibeSubTab
                      ? l10n.vibeDropSubtitle
                      : l10n.referenceDropSubtitle),
          ),
        ],
      ),
    );
  }

  Future<void> _saveCurrentRefsToLibrary(
    BuildContext context,
    StudioViewModel vm, {
    required bool isVibe,
  }) async {
    final preciseSnap = isVibe
        ? const <PromptLibraryPreciseRef>[]
        : await vm.library.snapshotWorkspacePreciseReferences();
    final vibeSnap = isVibe
        ? await vm.library.snapshotWorkspaceVibeReferences()
        : const <PromptLibraryVibeRef>[];
    if (!context.mounted) return;
    final Uint8List? previewBytes =
        !isVibe && vm.workbench.preciseReferences.isNotEmpty
        ? vm.workbench.preciseReferences.first.imageBytes
        : (isVibe && vm.workbench.vibeReferences.isNotEmpty
              ? vm.workbench.vibeReferences.first.previewBytes
              : null);
    final suggestedCategory = isVibe
        ? PromptComboCategories.style
        : (vm.workbench.preciseReferences.isNotEmpty &&
                  vm.workbench.preciseReferences.first.type ==
                      NaiPreciseRefType.style
              ? PromptComboCategories.style
              : (vm.workbench.preciseReferences.isNotEmpty &&
                        vm.workbench.preciseReferences.first.type ==
                            NaiPreciseRefType.outfit
                    ? PromptComboCategories.attire
                    : PromptComboCategories.character));
    await PromptComboEditDialog.show(
      context,
      viewModel: vm,
      initialCategory: suggestedCategory,
      initialPreciseReferences: preciseSnap,
      initialVibeReferences: vibeSnap,
      initialPreviewBytes: previewBytes,
    );
  }

  Future<void> _confirmClearPrecise(
    BuildContext context,
    StudioViewModel vm,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.referenceClearConfirmTitle,
      message: l10n.referenceClearConfirmMessage(
        vm.workbench.preciseReferences.length,
      ),
      confirmLabel: l10n.clear,
      isDestructive: true,
    );
    if (confirmed == true) {
      vm.workbench.clearPreciseReferences();
    }
  }

  Future<void> _confirmClearVibes(
    BuildContext context,
    StudioViewModel vm,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.vibeClearConfirmTitle,
      message: l10n.vibeClearConfirmMessage(vm.workbench.vibeReferences.length),
      confirmLabel: l10n.clear,
      isDestructive: true,
    );
    if (confirmed == true) {
      vm.workbench.clearVibeReferences();
    }
  }

  Widget _buildPreciseBody(BuildContext context, StudioViewModel vm) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = vm.params;
    final model = params.model;
    final refs = vm.workbench.preciseReferences;
    final activeCount = vm.workbench.effectivePreciseReferenceCount;
    final extraCost =
        activeCount *
        AnlasPricing.preciseReferenceCostPerImage *
        params.nSamples;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 页首标题 + 额外点数胶囊 + 保存/清空操作
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: PageHeader(title: l10n.tabReference)),
            if (extraCost > 0 && !vm.isComfyUiMode) ...[
              const SizedBox(width: AppSpacing.sm),
              AppBadge.pill(
                label: l10n.referenceCostPerGen(extraCost),
                variant: AppBadgeVariant.warning,
                fontSize: 10.5,
              ),
            ],
            if (refs.isNotEmpty) ...[
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.bookmark_add_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.referenceSaveToLibrary,
                onPressed: () =>
                    _saveCurrentRefsToLibrary(context, vm, isVibe: false),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.delete_sweep_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.error.withValues(alpha: 0.85),
                tooltip: l10n.clear,
                onPressed: () => _confirmClearPrecise(context, vm),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // 上下文能力提示条 (仅不可用或强制挡位时提示)
        if (vm.isComfyUiMode) ...[
          _NoticeBanner(
            icon: Icons.info_outline_rounded,
            text: l10n.referenceComfyModeHint,
            toneColor: colors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.md),
        ] else if (!model.supportsPreciseReference) ...[
          _NoticeBanner(
            icon: Icons.warning_amber_rounded,
            text: l10n.referenceUnsupportedModelHint,
            toneColor: colors.warning,
          ),
          const SizedBox(height: AppSpacing.md),
        ] else if (params.isEffortForcedByPreciseReference &&
            params.effort == NaiEffort.medium) ...[
          _NoticeBanner(
            icon: Icons.bolt_rounded,
            text: l10n.paramsEffortForcedByReferenceHint,
            toneColor: colors.warning,
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // 快捷添加按钮组
        _buildImportActionBar(context, vm, isVibe: false),
        const SizedBox(height: AppSpacing.lg),

        // 空状态或参考图卡片列表
        if (refs.isEmpty)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: context.flatFallbackBorder,
              boxShadow: context.shadowSurface,
            ),
            child: AppEmptyState(
              icon: Icons.style_outlined,
              title: l10n.referenceEmptyTitle,
              isCompact: true,
            ),
          )
        else
          Column(
            children: [
              for (var i = 0; i < refs.length; i++) ...[
                _PreciseReferenceCard(
                  key: ValueKey(refs[i].id),
                  index: i,
                  reference: refs[i],
                  model: model,
                  onChanged:
                      ({
                        NaiPreciseRefType? type,
                        bool? preferSameOutfit,
                        double? strength,
                        double? fidelity,
                        bool? enabled,
                      }) {
                        vm.workbench.updatePreciseReference(
                          refs[i].id,
                          type: type,
                          preferSameOutfit: preferSameOutfit,
                          strength: strength,
                          fidelity: fidelity,
                          enabled: enabled,
                        );
                      },
                  onRemove: () =>
                      vm.workbench.removePreciseReference(refs[i].id),
                ),
                if (i < refs.length - 1) const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildVibeBody(BuildContext context, StudioViewModel vm) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = vm.params;
    final model = params.model;
    final vibes = vm.workbench.vibeReferences;
    final activeVibes = vm.workbench.effectiveVibeReferences;
    final blockedByPrecise =
        model.supportsVibeTransfer && params.hasEffectivePreciseReferences;

    final extraSlotCount = activeVibes.length > AnlasPricing.vibeFreeSlotLimit
        ? activeVibes.length - AnlasPricing.vibeFreeSlotLimit
        : 0;
    final slotCost =
        extraSlotCount *
        AnlasPricing.vibeExtraSlotCostPerImage *
        params.nSamples;
    final pendingEncodeCount = model.usesEncodedVibeTransfer
        ? activeVibes.where((v) => v.needsServerEncodingFor(model)).length
        : 0;
    final totalExtraCost =
        slotCost + pendingEncodeCount * AnlasPricing.vibeEncodeCostPerImage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 页首标题 + 额外点数胶囊 + 保存/清空操作
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: PageHeader(title: l10n.vibeTabTitle)),
            if (totalExtraCost > 0 && !vm.isComfyUiMode) ...[
              const SizedBox(width: AppSpacing.sm),
              AppBadge.pill(
                label: l10n.referenceCostPerGen(totalExtraCost),
                variant: AppBadgeVariant.warning,
                fontSize: 10.5,
              ),
            ],
            if (vibes.isNotEmpty) ...[
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.bookmark_add_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.referenceSaveToLibrary,
                onPressed: () =>
                    _saveCurrentRefsToLibrary(context, vm, isVibe: true),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.delete_sweep_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.error.withValues(alpha: 0.85),
                tooltip: l10n.clear,
                onPressed: () => _confirmClearVibes(context, vm),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // 状态与兼容提示条
        if (vm.isComfyUiMode) ...[
          _NoticeBanner(
            icon: Icons.info_outline_rounded,
            text: l10n.referenceComfyModeHint,
            toneColor: colors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.md),
        ] else if (!model.supportsVibeTransfer) ...[
          _NoticeBanner(
            icon: Icons.warning_amber_rounded,
            text: l10n.vibeUnsupportedModelHint,
            toneColor: colors.warning,
          ),
          const SizedBox(height: AppSpacing.md),
        ] else ...[
          if (blockedByPrecise) ...[
            _NoticeBanner(
              icon: Icons.warning_amber_rounded,
              text: l10n.vibeBlockedByPreciseHint,
              toneColor: colors.warning,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (extraSlotCount > 0) ...[
            _NoticeBanner(
              icon: Icons.payments_outlined,
              text: l10n.vibeOverFourCostHint(slotCost),
              toneColor: colors.warning,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],

        // 快捷添加按钮组
        _buildImportActionBar(context, vm, isVibe: true),
        const SizedBox(height: AppSpacing.md),

        // V4 / V4.5 全局强度归一化开关 (仅编码式 Vibe 且存在条目时显示)
        if (vibes.isNotEmpty && model.usesEncodedVibeTransfer) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.flatFallbackBorder,
              boxShadow: context.shadowSurface,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.vibeNormalizeStrengths,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppSwitch(
                  value: vm.workbench.normalizeVibeStrength,
                  width: 34,
                  height: 20,
                  onChanged: vm.workbench.setNormalizeVibeStrength,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // 空状态或 Vibe 卡片列表
        if (vibes.isEmpty)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: context.flatFallbackBorder,
              boxShadow: context.shadowSurface,
            ),
            child: AppEmptyState(
              icon: Icons.auto_awesome_motion_outlined,
              title: l10n.vibeEmptyTitle,
              isCompact: true,
            ),
          )
        else
          Column(
            children: [
              for (var i = 0; i < vibes.length; i++) ...[
                _VibeReferenceCard(
                  key: ValueKey(vibes[i].id),
                  vibe: vibes[i],
                  model: model,
                  isEncoding: vm.workbench.isEncodingVibe(vibes[i].id),
                  onChanged:
                      ({
                        double? strength,
                        double? informationExtracted,
                        bool? enabled,
                      }) {
                        vm.workbench.updateVibeReference(
                          vibes[i].id,
                          strength: strength,
                          informationExtracted: informationExtracted,
                          enabled: enabled,
                        );
                      },
                  onEncodeNow: () =>
                      vm.workbench.encodeVibeReference(vibes[i].id),
                  onRemove: () => vm.workbench.removeVibeReference(vibes[i].id),
                ),
                if (i < vibes.length - 1) const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildImg2ImgBody(BuildContext context, StudioViewModel vm) {
    final colors = context.colors;
    final l10n = context.l10n;
    final img2img = vm.workbench.img2imgReference;
    final targetResolution = vm.workbench.img2imgTargetResolution;
    final needsResolutionSync =
        targetResolution != null &&
        (targetResolution.width != vm.params.width ||
            targetResolution.height != vm.params.height);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 页首标题 + 清空操作
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: PageHeader(title: l10n.img2imgTabTitle)),
            if (img2img != null) ...[
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.delete_sweep_outlined,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.error.withValues(alpha: 0.85),
                tooltip: l10n.clear,
                onPressed: vm.workbench.clearImg2ImgReference,
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        if (vm.isComfyUiMode) ...[
          _NoticeBanner(
            icon: Icons.info_outline_rounded,
            text: l10n.img2imgComfyModeHint,
            toneColor: colors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // 快捷添加按钮组
        _buildImportActionBar(context, vm, isVibe: false),
        const SizedBox(height: AppSpacing.lg),

        if (img2img == null)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: context.flatFallbackBorder,
              boxShadow: context.shadowSurface,
            ),
            child: AppEmptyState(
              icon: Icons.transform_outlined,
              title: l10n.img2imgEmptyTitle,
              isCompact: true,
            ),
          )
        else
          _Img2ImgReferenceCard(
            reference: img2img,
            targetResolution: needsResolutionSync ? targetResolution : null,
            onChanged: ({double? strength, double? noise, bool? enabled}) {
              vm.workbench.updateImg2ImgReference(
                strength: strength,
                noise: noise,
                enabled: enabled,
              );
            },
            onSyncResolution: needsResolutionSync
                ? () {
                    vm.workbench.applyImg2ImgTargetResolution();
                    showAppToast(
                      context,
                      message: l10n.img2imgResolutionSynced(
                        targetResolution.width,
                        targetResolution.height,
                      ),
                      tone: AppToastTone.success,
                    );
                  }
                : null,
            onRemove: vm.workbench.clearImg2ImgReference,
          ),
      ],
    );
  }

  Widget _buildImportActionBar(
    BuildContext context,
    StudioViewModel vm, {
    required bool isVibe,
  }) {
    final l10n = context.l10n;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        AppActionButton(
          label: isVibe ? l10n.vibePickFile : l10n.referencePickImage,
          icon: isVibe
              ? Icons.file_upload_outlined
              : Icons.add_photo_alternate_outlined,
          variant: AppActionButtonVariant.primary,
          onPressed: _pickFiles,
        ),
        if (!kIsWeb)
          AppActionButton(
            label: l10n.referencePasteImage,
            icon: Icons.content_paste_rounded,
            variant: AppActionButtonVariant.tonal,
            onPressed: _pasteFromClipboard,
          ),
        if (_currentCanvasImage(vm) != null)
          AppActionButton(
            label: l10n.referenceUseCanvasImage,
            icon: Icons.image_outlined,
            variant: AppActionButtonVariant.tonal,
            onPressed: _addCurrentCanvasImage,
          ),
      ],
    );
  }
}

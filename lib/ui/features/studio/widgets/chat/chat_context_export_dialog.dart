import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

enum _ExportDialogTab { context, bundle }

enum _CanvasBundleMode { none, all, custom }

enum _ExportBusyAction {
  contextWorkspace,
  contextFile,
  bundleWorkspace,
  bundleFile,
}

/// 会话上下文导出与图文资产 ZIP 打包对话框。
class ChatContextExportDialog extends StatefulWidget {
  final StudioViewModel viewModel;

  const ChatContextExportDialog({super.key, required this.viewModel});

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
  }) => AppDialogScaffold.show<void>(
    context: context,
    builder: (_) => ChatContextExportDialog(viewModel: viewModel),
  );

  @override
  State<ChatContextExportDialog> createState() =>
      _ChatContextExportDialogState();
}

class _ChatContextExportDialogState extends State<ChatContextExportDialog> {
  late final List<ChatExportTurnItem> _turns;
  late final List<NaiGeneratedImage> _canvasImages;
  late final Set<int> _selectedTurns;
  late final Set<String> _selectedCanvasIds;
  final Set<String> _requestedThumbnailIds = <String>{};

  final TextEditingController _contextPathController = TextEditingController();
  final TextEditingController _bundlePathController = TextEditingController();
  final SmoothWheelScrollController _contextScrollController =
      SmoothWheelScrollController();
  final SmoothWheelScrollController _bundleScrollController =
      SmoothWheelScrollController();
  final SmoothWheelScrollController _contextTurnListController =
      SmoothWheelScrollController();
  final SmoothWheelScrollController _bundleTurnListController =
      SmoothWheelScrollController();
  final SmoothWheelScrollController _canvasGridController =
      SmoothWheelScrollController();

  _ExportDialogTab _activeTab = _ExportDialogTab.context;
  ChatContextExportFormat _format = ChatContextExportFormat.markdown;
  bool _includeThoughts = false;
  bool _includeToolCalls = true;

  bool _bundleIncludeContext = true;
  bool _bundleIncludeChatImages = true;
  _CanvasBundleMode _canvasMode = _CanvasBundleMode.all;
  _ExportBusyAction? _busyAction;

  bool get _isBusy => _busyAction != null;

  @override
  void initState() {
    super.initState();
    _turns = widget.viewModel.exportableChatTurns;
    _canvasImages = List<NaiGeneratedImage>.of(widget.viewModel.canvas.gallery);
    _selectedTurns = {for (final turn in _turns) turn.turnIndex};
    _selectedCanvasIds = {for (final img in _canvasImages) img.id};
    if (_turns.isEmpty && _canvasImages.isNotEmpty) {
      _activeTab = _ExportDialogTab.bundle;
      _bundleIncludeContext = false;
      _bundleIncludeChatImages = false;
    }
    if (_canvasImages.isEmpty) {
      _canvasMode = _CanvasBundleMode.none;
    }
    for (final img in _canvasImages.take(24)) {
      _ensureThumbnailRequested(img);
    }
  }

  void _ensureThumbnailRequested(NaiGeneratedImage img) {
    if (widget.viewModel.canvas.getThumbnailBytes(img) != null ||
        img.bytes.isNotEmpty ||
        img.displayFilePath != null) {
      return;
    }
    if (_requestedThumbnailIds.add(img.id)) {
      unawaited(widget.viewModel.canvas.ensureThumbnailLoaded(img));
    }
  }

  @override
  void dispose() {
    _contextPathController.dispose();
    _bundlePathController.dispose();
    _contextScrollController.dispose();
    _bundleScrollController.dispose();
    _contextTurnListController.dispose();
    _bundleTurnListController.dispose();
    _canvasGridController.dispose();
    super.dispose();
  }

  int get _selectedChatImageCount {
    var count = 0;
    for (final turn in _turns) {
      if (_selectedTurns.contains(turn.turnIndex)) {
        count += turn.chatImageCount;
      }
    }
    return count;
  }

  Set<String> get _resolvedCanvasIds => switch (_canvasMode) {
    _CanvasBundleMode.none => const <String>{},
    _CanvasBundleMode.all => {for (final img in _canvasImages) img.id},
    _CanvasBundleMode.custom => _selectedCanvasIds,
  };

  bool get _canExportContext => !_isBusy && _selectedTurns.isNotEmpty;

  bool get _canExportBundle {
    if (_isBusy) return false;
    final hasContext = _bundleIncludeContext && _selectedTurns.isNotEmpty;
    final hasChatImages =
        _bundleIncludeChatImages && _selectedChatImageCount > 0;
    final hasCanvasImages = _resolvedCanvasIds.isNotEmpty;
    return hasContext || hasChatImages || hasCanvasImages;
  }

  Future<void> _exportContext({required bool toWorkspace}) async {
    final l10n = context.l10n;
    if (_selectedTurns.isEmpty) {
      showAppToast(
        context,
        message: l10n.chatExportNothingSelected,
        tone: AppToastTone.warning,
      );
      return;
    }
    setState(() {
      _busyAction = toWorkspace
          ? _ExportBusyAction.contextWorkspace
          : _ExportBusyAction.contextFile;
    });
    try {
      final customPath = _contextPathController.text.trim();
      final outcome = toWorkspace
          ? await widget.viewModel.exportChatContextToWorkspace(
              turnIndices: _selectedTurns,
              format: _format,
              relativePath: customPath.isEmpty ? null : customPath,
              includeThoughts: _includeThoughts,
              includeToolCalls: _includeToolCalls,
            )
          : await widget.viewModel.exportChatContextToFile(
              turnIndices: _selectedTurns,
              format: _format,
              fileName: customPath.isEmpty ? null : customPath,
              includeThoughts: _includeThoughts,
              includeToolCalls: _includeToolCalls,
              dialogTitle: l10n.chatExportSaveAsFile,
            );
      if (!mounted) return;
      final savedPath = outcome.savedPath;
      if (savedPath != null && savedPath.isNotEmpty) {
        showAppToast(
          context,
          message: l10n.chatExportContextSavedToast(
            outcome.messageCount,
            savedPath,
          ),
          tone: AppToastTone.success,
        );
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.chatExportFailedToast('$error'),
        tone: AppToastTone.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busyAction = null);
      }
    }
  }

  Future<void> _exportBundle({required bool toWorkspace}) async {
    final l10n = context.l10n;
    if (!_canExportBundle) {
      showAppToast(
        context,
        message: l10n.chatExportNothingSelected,
        tone: AppToastTone.warning,
      );
      return;
    }
    setState(() {
      _busyAction = toWorkspace
          ? _ExportBusyAction.bundleWorkspace
          : _ExportBusyAction.bundleFile;
    });
    try {
      final customPath = _bundlePathController.text.trim();
      final canvasIds = _resolvedCanvasIds;
      final outcome = toWorkspace
          ? await widget.viewModel.packSessionAssetsToWorkspace(
              turnIndices: _selectedTurns,
              includeContext:
                  _bundleIncludeContext && _selectedTurns.isNotEmpty,
              includeChatImages:
                  _bundleIncludeChatImages && _selectedTurns.isNotEmpty,
              canvasImageIds: canvasIds,
              relativePath: customPath.isEmpty ? null : customPath,
              includeThoughts: _includeThoughts,
              includeToolCalls: _includeToolCalls,
            )
          : await widget.viewModel.exportSessionAssetsZip(
              turnIndices: _selectedTurns,
              includeContext:
                  _bundleIncludeContext && _selectedTurns.isNotEmpty,
              includeChatImages:
                  _bundleIncludeChatImages && _selectedTurns.isNotEmpty,
              canvasImageIds: canvasIds,
              fileName: customPath.isEmpty ? null : customPath,
              includeThoughts: _includeThoughts,
              includeToolCalls: _includeToolCalls,
              dialogTitle: l10n.chatExportSaveZip,
            );
      if (!mounted) return;
      final savedPath = outcome.savedPath;
      if (savedPath != null && savedPath.isNotEmpty) {
        showAppToast(
          context,
          message: l10n.chatExportBundleSavedToast(
            outcome.chatImageCount,
            outcome.canvasImageCount,
            savedPath,
          ),
          tone: AppToastTone.success,
        );
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (!mounted) return;
      showAppToast(
        context,
        message: l10n.chatExportFailedToast('$error'),
        tone: AppToastTone.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busyAction = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isContextTab = _activeTab == _ExportDialogTab.context;

    return AppDialogScaffold(
      title: l10n.chatExportDialogTitle,
      width: 580,
      height: 580,
      minimalChrome: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xs,
              AppSpacing.xl,
              AppSpacing.smMd,
            ),
            child: AppSegmentedCardBar<_ExportDialogTab>(
              expand: true,
              radius: AppRadius.md,
              minHeight: 32,
              fontSize: 13,
              iconSize: 14,
              highlightSelectedIcon: true,
              enabled: !_isBusy,
              selectedValue: _activeTab,
              onValueChanged: (value) => setState(() => _activeTab = value),
              items: [
                AppSegmentedItem(
                  value: _ExportDialogTab.context,
                  label: l10n.chatExportTabContext,
                  icon: Icons.description_outlined,
                ),
                AppSegmentedItem(
                  value: _ExportDialogTab.bundle,
                  label: l10n.chatExportTabBundle,
                  icon: Icons.archive_outlined,
                ),
              ],
            ),
          ),
          Expanded(
            child: AppPageStack(
              index: _activeTab.index,
              itemCount: 2,
              itemBuilder: (context, index) => index == 0
                  ? _buildContextTab(context)
                  : _buildBundleTab(context),
            ),
          ),
        ],
      ),
      actions: [
        if (isContextTab) ...[
          AppActionButton(
            label: l10n.chatExportSaveToWorkspace,
            icon: Icons.folder_outlined,
            variant: AppActionButtonVariant.outlined,
            isLoading: _busyAction == _ExportBusyAction.contextWorkspace,
            onPressed: _canExportContext
                ? () => _exportContext(toWorkspace: true)
                : null,
          ),
          AppActionButton(
            label: l10n.chatExportSaveAsFile,
            icon: Icons.download_rounded,
            variant: AppActionButtonVariant.primary,
            isLoading: _busyAction == _ExportBusyAction.contextFile,
            onPressed: _canExportContext
                ? () => _exportContext(toWorkspace: false)
                : null,
          ),
        ] else ...[
          AppActionButton(
            label: l10n.chatExportPackToWorkspace,
            icon: Icons.folder_zip_outlined,
            variant: AppActionButtonVariant.outlined,
            isLoading: _busyAction == _ExportBusyAction.bundleWorkspace,
            onPressed: _canExportBundle
                ? () => _exportBundle(toWorkspace: true)
                : null,
          ),
          AppActionButton(
            label: l10n.chatExportSaveZip,
            icon: Icons.archive_rounded,
            variant: AppActionButtonVariant.primary,
            isLoading: _busyAction == _ExportBusyAction.bundleFile,
            onPressed: _canExportBundle
                ? () => _exportBundle(toWorkspace: false)
                : null,
          ),
        ],
      ],
    );
  }

  Widget _buildContextTab(BuildContext context) {
    final l10n = context.l10n;
    if (_turns.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: Center(
          child: AppEmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: l10n.chatExportNoTurns,
            isCompact: true,
          ),
        ),
      );
    }

    return SingleChildScrollView(
      controller: _contextScrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.mdLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTurnSelectorSection(
            context,
            scrollController: _contextTurnListController,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSettingGroup(
            children: [
              AppSettingTile(
                title: l10n.chatExportFormatLabel,
                keepInline: true,
                control: AppFormSegmentedControl<ChatContextExportFormat>(
                  selectedValue: _format,
                  onValueChanged: _isBusy
                      ? null
                      : (value) => setState(() => _format = value),
                  items: const [
                    AppSegmentedItem(
                      value: ChatContextExportFormat.markdown,
                      label: 'Markdown (.md)',
                    ),
                    AppSegmentedItem(
                      value: ChatContextExportFormat.json,
                      label: 'JSON (.json)',
                    ),
                  ],
                ),
              ),
              AppSettingTile.switchTile(
                title: l10n.chatExportIncludeThoughts,
                value: _includeThoughts,
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() => _includeThoughts = v),
              ),
              AppSettingTile.switchTile(
                title: l10n.chatExportIncludeToolCalls,
                value: _includeToolCalls,
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() => _includeToolCalls = v),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _buildPathField(
            context,
            controller: _contextPathController,
            hintText: l10n.chatExportPathHintContext,
          ),
        ],
      ),
    );
  }

  Widget _buildBundleTab(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final chatImageCount = _selectedChatImageCount;
    final hasTurns = _turns.isNotEmpty;
    final showContextSubOptions = _bundleIncludeContext && hasTurns;

    return SingleChildScrollView(
      controller: _bundleScrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.mdLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasTurns) ...[
            _buildTurnSelectorSection(
              context,
              scrollController: _bundleTurnListController,
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          AppSettingGroup(
            children: [
              AppSettingTile.switchTile(
                title: l10n.chatExportBundleContextOption,
                value: _bundleIncludeContext && hasTurns,
                onChanged: (_isBusy || !hasTurns)
                    ? null
                    : (v) => setState(() => _bundleIncludeContext = v),
              ),
              AppPanelReveal(
                visible: showContextSubOptions,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.md),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: colors.borderDefault,
                          width: 1.5,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: AppSpacing.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppSettingTile.switchTile(
                            title: l10n.chatExportIncludeThoughts,
                            value: _includeThoughts,
                            onChanged: _isBusy
                                ? null
                                : (v) => setState(() => _includeThoughts = v),
                          ),
                          AppSettingTile.switchTile(
                            title: l10n.chatExportIncludeToolCalls,
                            value: _includeToolCalls,
                            onChanged: _isBusy
                                ? null
                                : (v) => setState(() => _includeToolCalls = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              AppSettingTile.switchTile(
                title: l10n.chatExportBundleChatImagesOption(chatImageCount),
                value: _bundleIncludeChatImages && hasTurns,
                onChanged: (_isBusy || !hasTurns)
                    ? null
                    : (v) => setState(() => _bundleIncludeChatImages = v),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSettingGroup(
            title: l10n.chatExportBundleCanvasSection,
            trailing:
                (_canvasImages.isNotEmpty &&
                    _canvasMode == _CanvasBundleMode.custom)
                ? _buildSelectionLinks(
                    context,
                    allSelected:
                        _selectedCanvasIds.length == _canvasImages.length,
                    noneSelected: _selectedCanvasIds.isEmpty,
                    onSelectAll: () => setState(() {
                      _selectedCanvasIds
                        ..clear()
                        ..addAll(_canvasImages.map((e) => e.id));
                    }),
                    onClear: () => setState(() => _selectedCanvasIds.clear()),
                  )
                : null,
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              if (_canvasImages.isEmpty)
                AppEmptyState(
                  icon: Icons.photo_library_outlined,
                  title: l10n.chatExportNoCanvasImages,
                  isCompact: true,
                )
              else ...[
                AppSegmentedCardBar<_CanvasBundleMode>(
                  expand: true,
                  radius: AppRadius.md,
                  minHeight: 30,
                  fontSize: 12,
                  enabled: !_isBusy,
                  selectedValue: _canvasMode,
                  onValueChanged: (mode) => setState(() => _canvasMode = mode),
                  items: [
                    AppSegmentedItem(
                      value: _CanvasBundleMode.none,
                      label: l10n.chatExportCanvasModeNone,
                    ),
                    AppSegmentedItem(
                      value: _CanvasBundleMode.all,
                      label: l10n.chatExportCanvasModeAll(_canvasImages.length),
                    ),
                    AppSegmentedItem(
                      value: _CanvasBundleMode.custom,
                      label: l10n.chatExportCanvasModeCustom(
                        _selectedCanvasIds.length,
                      ),
                    ),
                  ],
                ),
                AppPanelReveal(
                  visible: _canvasMode == _CanvasBundleMode.custom,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.micro,
                  enableBlur: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: _buildCanvasPickerGrid(context),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _buildPathField(
            context,
            controller: _bundlePathController,
            hintText: l10n.chatExportPathHintBundle,
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionLinks(
    BuildContext context, {
    required bool allSelected,
    required bool noneSelected,
    required VoidCallback onSelectAll,
    required VoidCallback onClear,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppInlineLink(
          label: l10n.chatExportSelectAll,
          color: allSelected ? colors.textMuted : colors.primary,
          onTap: _isBusy ? () {} : onSelectAll,
        ),
        const SizedBox(width: AppSpacing.xs),
        AppInlineLink(
          label: l10n.chatExportClearSelection,
          color: noneSelected ? colors.textMuted : colors.textSecondary,
          onTap: _isBusy ? () {} : onClear,
        ),
      ],
    );
  }

  Widget _buildTurnSelectorSection(
    BuildContext context, {
    required SmoothWheelScrollController scrollController,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    final allSelected = _selectedTurns.length == _turns.length;
    final noneSelected = _selectedTurns.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Row(
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        l10n.chatExportSelectTurnsLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    AppBadge(
                      label: l10n.chatExportSelectedCount(
                        _selectedTurns.length,
                        _turns.length,
                      ),
                      shape: AppBadgeShape.pill,
                      variant: noneSelected
                          ? AppBadgeVariant.neutral
                          : AppBadgeVariant.primary,
                      fontSize: 10.5,
                      animate: false,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _buildSelectionLinks(
                context,
                allSelected: allSelected,
                noneSelected: noneSelected,
                onSelectAll: () => setState(() {
                  _selectedTurns
                    ..clear()
                    ..addAll(_turns.map((t) => t.turnIndex));
                }),
                onClear: () => setState(() => _selectedTurns.clear()),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.xsSm),
          constraints: const BoxConstraints(maxHeight: 204),
          child: ListView.separated(
            controller: scrollController,
            shrinkWrap: true,
            itemCount: _turns.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
            itemBuilder: (context, index) {
              final turn = _turns[index];
              final selected = _selectedTurns.contains(turn.turnIndex);
              final preview = turn.userPreview.isNotEmpty
                  ? turn.userPreview
                  : turn.assistantPreview;
              final replyRangeLabel = _formatReplyNumbers(turn.replyNumbers);
              final selectedBg = context.flattenOn(
                colors.primaryTint,
                colors.elevatedBackground,
              );

              return AppTactileSurface(
                tier: AppTactileTier.row,
                maxTiltDeg: 0.0,
                enabled: !_isBusy,
                borderRadius: BorderRadius.circular(AppRadius.md),
                backgroundColor: selected ? selectedBg : Colors.transparent,
                hoverColor: selected
                    ? selectedBg
                    : context.groupedRowHoverColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.sm,
                ),
                semanticButton: true,
                semanticSelected: selected,
                onTap: () => _toggleTurn(turn.turnIndex),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: ExcludeSemantics(
                        child: IgnorePointer(
                          child: AppCheckbox(
                            size: 16,
                            value: selected,
                            onChanged: _isBusy ? null : (_) {},
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.smMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.xsSm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                l10n.chatExportTurnLabel(turn.turnIndex),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? colors.primary
                                      : colors.textPrimary,
                                ),
                              ),
                              if (replyRangeLabel.isNotEmpty)
                                AppBadge(
                                  label: replyRangeLabel,
                                  variant: AppBadgeVariant.neutral,
                                  fontSize: 10.5,
                                  animate: false,
                                ),
                              if (turn.chatImageCount > 0)
                                AppBadge(
                                  label: l10n.chatExportChatImageBadge(
                                    turn.chatImageCount,
                                  ),
                                  variant: AppBadgeVariant.primary,
                                  fontSize: 10.5,
                                  animate: false,
                                ),
                            ],
                          ),
                          if (preview.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              preview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCanvasPickerGrid(BuildContext context) {
    final colors = context.colors;
    final useViewportScrolling = _canvasImages.length > 18;
    return ValueListenableBuilder<Map<String, Uint8List>>(
      valueListenable: widget.viewModel.canvas.thumbnailBytesNotifier,
      builder: (context, _, _) {
        final grid = GridView.builder(
          controller: useViewportScrolling ? _canvasGridController : null,
          shrinkWrap: !useViewportScrolling,
          physics: useViewportScrolling
              ? const ClampingScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 84,
            crossAxisSpacing: AppSpacing.sm,
            mainAxisSpacing: AppSpacing.sm,
            childAspectRatio: 1,
          ),
          itemCount: _canvasImages.length,
          itemBuilder: (context, index) {
            final img = _canvasImages[index];
            if (_canvasMode == _CanvasBundleMode.custom) {
              _ensureThumbnailRequested(img);
            }
            final selected = _selectedCanvasIds.contains(img.id);
            final thumb =
                widget.viewModel.canvas.getThumbnailBytes(img) ??
                (img.bytes.isNotEmpty ? img.bytes : null);
            final filePath = img.displayFilePath;

            return AppTactileSurface(
              tier: AppTactileTier.micro,
              enabled: !_isBusy,
              borderRadius: BorderRadius.circular(AppRadius.md),
              semanticButton: true,
              semanticSelected: selected,
              onTap: () => _toggleCanvasImage(img.id),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: selected ? colors.primary : colors.borderDefault,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: ColoredBox(
                    color: colors.mutedBackground,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (thumb != null && thumb.isNotEmpty)
                          Image.memory(
                            thumb,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          )
                        else if (filePath != null && filePath.isNotEmpty)
                          LocalFileImage(
                            path: filePath,
                            fit: BoxFit.cover,
                            cacheWidth: 180,
                            gaplessPlayback: true,
                          )
                        else
                          Icon(
                            Icons.image_outlined,
                            color: colors.textMuted,
                            size: 20,
                          ),
                        Positioned(
                          top: AppSpacing.xs,
                          right: AppSpacing.xs,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : AppChromeColors.overlayBadgeBackdrop,
                              shape: BoxShape.circle,
                              boxShadow: AppShadows.overlayBadge,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.xxs),
                              child: Icon(
                                selected
                                    ? Icons.check_rounded
                                    : Icons.circle_outlined,
                                size: 12,
                                color: selected
                                    ? colors.onPrimary
                                    : AppChromeColors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
        if (!useViewportScrolling) return grid;
        return SizedBox(height: 260, child: grid);
      },
    );
  }

  Widget _buildPathField(
    BuildContext context, {
    required TextEditingController controller,
    required String hintText,
  }) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: AppFieldLabel(label: l10n.chatExportPathLabel),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        AppTextField(
          controller: controller,
          hintText: hintText,
          enabled: !_isBusy,
          monospace: true,
        ),
      ],
    );
  }

  static String _formatReplyNumbers(List<int> numbers) {
    if (numbers.isEmpty) return '';
    if (numbers.length <= 4) {
      return numbers.map((n) => '#$n').join(', ');
    }
    var isContiguous = true;
    for (var i = 1; i < numbers.length; i++) {
      if (numbers[i] != numbers[i - 1] + 1) {
        isContiguous = false;
        break;
      }
    }
    if (isContiguous) {
      return '#${numbers.first}–#${numbers.last}';
    }
    final prefix = numbers.take(3).map((n) => '#$n').join(', ');
    return '$prefix +${numbers.length - 3}';
  }

  void _toggleTurn(int turnIndex) {
    setState(() {
      if (!_selectedTurns.remove(turnIndex)) {
        _selectedTurns.add(turnIndex);
      }
    });
  }

  void _toggleCanvasImage(String id) {
    setState(() {
      if (!_selectedCanvasIds.remove(id)) {
        _selectedCanvasIds.add(id);
      }
    });
  }
}

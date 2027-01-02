import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

enum _ExportDialogTab { context, bundle }

enum _CanvasBundleMode { none, all, custom }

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

  final TextEditingController _contextPathController = TextEditingController();
  final TextEditingController _bundlePathController = TextEditingController();

  _ExportDialogTab _activeTab = _ExportDialogTab.context;
  ChatContextExportFormat _format = ChatContextExportFormat.markdown;
  bool _includeThoughts = false;
  bool _includeToolCalls = true;

  bool _bundleIncludeContext = true;
  bool _bundleIncludeChatImages = true;
  _CanvasBundleMode _canvasMode = _CanvasBundleMode.all;
  bool _isBusy = false;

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
      if (widget.viewModel.canvas.getThumbnailBytes(img) == null &&
          img.displayFilePath == null) {
        unawaited(widget.viewModel.canvas.ensureThumbnailLoaded(img));
      }
    }
  }

  @override
  void dispose() {
    _contextPathController.dispose();
    _bundlePathController.dispose();
    super.dispose();
  }

  int get _selectedChatImageCount =>
      widget.viewModel.countExportableChatImages(turnIndices: _selectedTurns);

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
    setState(() => _isBusy = true);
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
        setState(() => _isBusy = false);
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
    setState(() => _isBusy = true);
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
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isContextTab = _activeTab == _ExportDialogTab.context;

    return AppDialogScaffold(
      title: l10n.chatExportDialogTitle,
      width: 640,
      maxHeight: 700,
      minimalChrome: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSegmentedPillBar<_ExportDialogTab>(
            expand: true,
            variant: AppPillVariant.soft,
            selectedValue: _activeTab,
            onValueChanged: (value) {
              if (_isBusy) return;
              setState(() => _activeTab = value);
            },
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
          const SizedBox(height: AppSpacing.md),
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
            isLoading: _isBusy,
            onPressed: _canExportContext
                ? () => _exportContext(toWorkspace: true)
                : null,
          ),
          AppActionButton(
            label: l10n.chatExportSaveAsFile,
            icon: Icons.download_rounded,
            variant: AppActionButtonVariant.primary,
            isLoading: _isBusy,
            onPressed: _canExportContext
                ? () => _exportContext(toWorkspace: false)
                : null,
          ),
        ] else ...[
          AppActionButton(
            label: l10n.chatExportPackToWorkspace,
            icon: Icons.folder_zip_outlined,
            variant: AppActionButtonVariant.outlined,
            isLoading: _isBusy,
            onPressed: _canExportBundle
                ? () => _exportBundle(toWorkspace: true)
                : null,
          ),
          AppActionButton(
            label: l10n.chatExportSaveZip,
            icon: Icons.archive_rounded,
            variant: AppActionButtonVariant.primary,
            isLoading: _isBusy,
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
      return Center(
        child: AppEmptyState(
          icon: Icons.chat_bubble_outline_rounded,
          title: l10n.chatExportNoTurns,
          isCompact: true,
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTurnSelectorSection(context),
          const SizedBox(height: AppSpacing.md),
          AppSectionHeader(title: l10n.chatExportFormatLabel),
          AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSegmentedPillBar<ChatContextExportFormat>(
                  expand: true,
                  variant: AppPillVariant.soft,
                  selectedValue: _format,
                  onValueChanged: (value) => setState(() => _format = value),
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
                const SizedBox(height: AppSpacing.md),
                _buildCheckboxRow(
                  context,
                  label: l10n.chatExportIncludeThoughts,
                  value: _includeThoughts,
                  onChanged: (v) => setState(() => _includeThoughts = v),
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildCheckboxRow(
                  context,
                  label: l10n.chatExportIncludeToolCalls,
                  value: _includeToolCalls,
                  onChanged: (v) => setState(() => _includeToolCalls = v),
                ),
                const SizedBox(height: AppSpacing.md),
                _buildPathField(
                  context,
                  controller: _contextPathController,
                  hintText: l10n.chatExportPathHintContext,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBundleTab(BuildContext context) {
    final l10n = context.l10n;
    final chatImageCount = _selectedChatImageCount;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_turns.isNotEmpty) ...[
            _buildTurnSelectorSection(context),
            const SizedBox(height: AppSpacing.md),
          ],
          AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCheckboxRow(
                  context,
                  label: l10n.chatExportBundleContextOption,
                  value: _bundleIncludeContext && _turns.isNotEmpty,
                  enabled: _turns.isNotEmpty,
                  onChanged: (v) => setState(() => _bundleIncludeContext = v),
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildCheckboxRow(
                  context,
                  label: l10n.chatExportBundleChatImagesOption(chatImageCount),
                  value: _bundleIncludeChatImages && _turns.isNotEmpty,
                  enabled: _turns.isNotEmpty,
                  onChanged: (v) =>
                      setState(() => _bundleIncludeChatImages = v),
                ),
                if (_bundleIncludeContext && _turns.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.lg),
                    child: Column(
                      children: [
                        _buildCheckboxRow(
                          context,
                          label: l10n.chatExportIncludeThoughts,
                          value: _includeThoughts,
                          onChanged: (v) =>
                              setState(() => _includeThoughts = v),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _buildCheckboxRow(
                          context,
                          label: l10n.chatExportIncludeToolCalls,
                          value: _includeToolCalls,
                          onChanged: (v) =>
                              setState(() => _includeToolCalls = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSectionHeader(title: l10n.chatExportBundleCanvasSection),
          AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: _canvasImages.isEmpty
                ? AppEmptyState(
                    icon: Icons.photo_library_outlined,
                    title: l10n.chatExportNoCanvasImages,
                    isCompact: true,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSegmentedPillBar<_CanvasBundleMode>(
                        expand: true,
                        variant: AppPillVariant.soft,
                        selectedValue: _canvasMode,
                        onValueChanged: (mode) =>
                            setState(() => _canvasMode = mode),
                        items: [
                          AppSegmentedItem(
                            value: _CanvasBundleMode.none,
                            label: l10n.chatExportCanvasModeNone,
                          ),
                          AppSegmentedItem(
                            value: _CanvasBundleMode.all,
                            label: l10n.chatExportCanvasModeAll(
                              _canvasImages.length,
                            ),
                          ),
                          AppSegmentedItem(
                            value: _CanvasBundleMode.custom,
                            label: l10n.chatExportCanvasModeCustom(
                              _selectedCanvasIds.length,
                            ),
                          ),
                        ],
                      ),
                      if (_canvasMode == _CanvasBundleMode.custom) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AppActionButton(
                              label: l10n.chatExportSelectAll,
                              variant: AppActionButtonVariant.ghost,
                              onPressed: () => setState(() {
                                _selectedCanvasIds
                                  ..clear()
                                  ..addAll(_canvasImages.map((e) => e.id));
                              }),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            AppActionButton(
                              label: l10n.chatExportClearSelection,
                              variant: AppActionButtonVariant.ghost,
                              onPressed: () =>
                                  setState(() => _selectedCanvasIds.clear()),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _buildCanvasPickerGrid(context),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: _buildPathField(
              context,
              controller: _bundlePathController,
              hintText: l10n.chatExportPathHintBundle,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTurnSelectorSection(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          title: l10n.chatExportSelectTurnsLabel,
          subtitle: l10n.chatExportSelectedCount(
            _selectedTurns.length,
            _turns.length,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppActionButton(
                label: l10n.chatExportSelectAll,
                variant: AppActionButtonVariant.ghost,
                onPressed: () => setState(() {
                  _selectedTurns
                    ..clear()
                    ..addAll(_turns.map((t) => t.turnIndex));
                }),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                label: l10n.chatExportClearSelection,
                variant: AppActionButtonVariant.ghost,
                onPressed: () => setState(() => _selectedTurns.clear()),
              ),
            ],
          ),
        ),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.xs),
          constraints: const BoxConstraints(maxHeight: 220),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _turns.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xxs),
            itemBuilder: (context, index) {
              final turn = _turns[index];
              final selected = _selectedTurns.contains(turn.turnIndex);
              final preview = turn.userPreview.isNotEmpty
                  ? turn.userPreview
                  : turn.assistantPreview;

              return AppTactileSurface(
                tier: AppTactileTier.micro,
                borderRadius: BorderRadius.circular(AppRadius.md),
                backgroundColor: selected
                    ? colors.primary.withValues(alpha: AppOpacity.selectedTint)
                    : Colors.transparent,
                hoverColor: colors.mutedBackground.withValues(
                  alpha: AppOpacity.mutedHover,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.sm,
                ),
                onTap: () => _toggleTurn(turn.turnIndex),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: AppCheckbox(
                        value: selected,
                        onChanged: (_) => _toggleTurn(turn.turnIndex),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                l10n.chatExportTurnLabel(turn.turnIndex),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                              if (turn.replyNumbers.isNotEmpty) ...[
                                const SizedBox(width: AppSpacing.xs),
                                AppBadge(
                                  label: turn.replyNumbers
                                      .map((n) => '#$n')
                                      .join(', '),
                                  variant: AppBadgeVariant.neutral,
                                ),
                              ],
                              if (turn.chatImageCount > 0) ...[
                                const SizedBox(width: AppSpacing.xs),
                                AppBadge(
                                  label: l10n.chatExportChatImageBadge(
                                    turn.chatImageCount,
                                  ),
                                  variant: AppBadgeVariant.primary,
                                ),
                              ],
                            ],
                          ),
                          if (preview.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              preview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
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
    return ValueListenableBuilder<Map<String, Uint8List>>(
      valueListenable: widget.viewModel.canvas.thumbnailBytesNotifier,
      builder: (context, _, _) {
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 88,
            crossAxisSpacing: AppSpacing.sm,
            mainAxisSpacing: AppSpacing.sm,
            childAspectRatio: 1,
          ),
          itemCount: _canvasImages.length,
          itemBuilder: (context, index) {
            final img = _canvasImages[index];
            final selected = _selectedCanvasIds.contains(img.id);
            final thumb =
                widget.viewModel.canvas.getThumbnailBytes(img) ??
                (img.bytes.isNotEmpty ? img.bytes : null);
            final filePath = img.displayFilePath;

            return AppTactileSurface(
              tier: AppTactileTier.micro,
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => _toggleCanvasImage(img.id),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.mutedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: selected ? colors.primary : colors.borderDefault,
                    width: selected ? 2 : 1,
                  ),
                ),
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
                              : colors.cardBackground.withValues(
                                  alpha: AppOpacity.mutedHoverStrong,
                                ),
                          shape: BoxShape.circle,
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
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCheckboxRow(
    BuildContext context, {
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
  }) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.micro,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xs,
      ),
      onTap: enabled ? () => onChanged(!value) : null,
      child: Row(
        children: [
          AppCheckbox(value: value, onChanged: enabled ? onChanged : null),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: enabled
                    ? colors.textPrimary
                    : colors.textPrimary.withValues(alpha: AppOpacity.disabled),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPathField(
    BuildContext context, {
    required TextEditingController controller,
    required String hintText,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.chatExportPathLabel,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextField(
          controller: controller,
          enabled: !_isBusy,
          decoration: appSoftInputDecoration(
            context,
            hintText: hintText,
            singleLine: true,
          ),
          style: TextStyle(fontSize: 13, color: colors.textPrimary),
        ),
      ],
    );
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

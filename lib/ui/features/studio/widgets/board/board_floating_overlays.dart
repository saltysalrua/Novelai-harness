import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_annotation_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_snackbar.dart';

/// 自由画板的浮动覆层组：拖入高亮指示器、顶部居中工具坞与底部右下角退出/发送操作坞
class BoardFloatingOverlays extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool isDraggingExternalOver;
  final bool isInternalDragOver;
  final AnnotationToolMode toolMode;
  final bool isPanMode;
  final ValueChanged<AnnotationToolMode> onToolModeChanged;
  final VoidCallback onPanModeToggled;
  final VoidCallback onResetView;
  final VoidCallback onAddNote;
  final VoidCallback onImportImage;
  final VoidCallback onPasteImage;
  final VoidCallback? onPickHistoryReference;

  const BoardFloatingOverlays({
    super.key,
    required this.viewModel,
    required this.isDraggingExternalOver,
    required this.isInternalDragOver,
    required this.toolMode,
    required this.isPanMode,
    required this.onToolModeChanged,
    required this.onPanModeToggled,
    required this.onResetView,
    required this.onAddNote,
    required this.onImportImage,
    required this.onPasteImage,
    required this.onPickHistoryReference,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 拖入高亮指示器 (外部文件或内部 History 拖入)
        AppDropTargetOverlay(
          isDragging: isDraggingExternalOver || isInternalDragOver,
          title: isInternalDragOver
              ? context.l10n.boardDropInternalHint
              : context.l10n.boardDropExternalHint,
        ),

        // 顶部居中浮动工具坞
        Positioned(
          top: 14,
          left: 12,
          right: 12,
          child: Center(
            child: BoardAnnotationToolbar(
              toolMode: toolMode,
              isPanMode: isPanMode,
              onToolModeChanged: onToolModeChanged,
              onPanModeToggled: onPanModeToggled,
              onResetView: onResetView,
              onAddNote: onAddNote,
              onImportImage: onImportImage,
              onPasteImage: onPasteImage,
              onPickHistoryReference: onPickHistoryReference,
            ),
          ),
        ),

        // 底部右下角操作浮动坞
        Positioned(
          bottom: 18,
          right: 18,
          child: AppFloatingDock(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppActionButton(
                  icon: Icons.close_rounded,
                  label: context.l10n.boardExitAnnotation,
                  variant: AppActionButtonVariant.ghost,
                  onPressed: () => viewModel.board.setAnnotatingImage(false),
                ),
                const SizedBox(width: AppSpacing.xsSm),
                AppActionButton(
                  icon: Icons.smart_toy_outlined,
                  label: context.l10n.boardSendAllToAi,
                  variant: AppActionButtonVariant.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.mdLg,
                    vertical: 9,
                  ),
                  onPressed: () => viewModel.board.sendAnnotationsToChat(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 窄屏历史参考图底部选择面板
Future<void> showMobileBoardHistoryReferenceSheet(
  BuildContext context,
  StudioViewModel viewModel,
) {
  final gallery = viewModel.canvas.gallery;
  final selectedId = viewModel.canvas.selectedImage?.id;
  final colors = context.colors;
  final l10n = context.l10n;

  return showAppBottomSheet<void>(
    context: context,
    maxHeightFactor: 0.65,
    header: Row(
      children: [
        Icon(Icons.collections_outlined, size: 16, color: colors.primary),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            l10n.history,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppBadge.pill(
          label: '${gallery.length}',
          variant: AppBadgeVariant.primary,
          fontSize: 11,
        ),
      ],
    ),
    builder: (sheetContext) {
      if (gallery.isEmpty) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            28,
          ),
          child: AppEmptyState(
            icon: Icons.photo_library_outlined,
            title: l10n.annotHistoryEmpty,
            isCompact: true,
          ),
        );
      }
      const crossAxisCount = 3;
      const mainAxisSpacing = 8.0;
      const crossAxisSpacing = 8.0;
      const childAspectRatio = 0.85;
      const gridPadding = EdgeInsets.fromLTRB(
        AppSpacing.mdLg,
        AppSpacing.xsSm,
        AppSpacing.mdLg,
        AppSpacing.mdLg,
      );
      final rowCount = (gallery.length + crossAxisCount - 1) ~/ crossAxisCount;
      return LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth = math.max(
            0.0,
            constraints.maxWidth - gridPadding.horizontal,
          );
          final tileWidth = math.max(
            0.0,
            (contentWidth - crossAxisSpacing * (crossAxisCount - 1)) /
                crossAxisCount,
          );
          final tileHeight = tileWidth / childAspectRatio;
          final contentHeight =
              rowCount * tileHeight +
              math.max(0, rowCount - 1) * mainAxisSpacing +
              gridPadding.vertical;
          final targetHeight = constraints.hasBoundedHeight
              ? math.min(contentHeight, constraints.maxHeight)
              : contentHeight;
          return SizedBox(
            height: targetHeight,
            child: GridView.builder(
              shrinkWrap: false,
              padding: gridPadding,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: mainAxisSpacing,
                crossAxisSpacing: crossAxisSpacing,
                childAspectRatio: childAspectRatio,
              ),
              itemCount: gallery.length,
              itemBuilder: (_, index) {
                final item = gallery[index];
                final isSelected = item.id == selectedId;
                return ValueListenableBuilder<Map<String, Uint8List>>(
                  valueListenable: viewModel.canvas.thumbnailBytesNotifier,
                  builder: (context, _, _) {
                    final thumb =
                        viewModel.canvas.getThumbnailBytes(item) ??
                        (item.bytes.isNotEmpty ? item.bytes : null);
                    if (thumb == null &&
                        item.displayFilePath != null &&
                        item.displayFilePath!.isNotEmpty) {
                      unawaited(viewModel.canvas.ensureThumbnailLoaded(item));
                    }
                    return AppTactileSurface(
                      tier: AppTactileTier.card,
                      onTap: () {
                        viewModel.board.addImageNodeToBoard(item);
                        Navigator.of(sheetContext).pop();
                        showCanvasSnackBar(
                          context,
                          l10n.boardAddedHistoryImage,
                        );
                      },
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Container(
                        padding: const EdgeInsets.all(1.0),
                        decoration: BoxDecoration(
                          color: colors.mutedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary
                                : colors.borderDefault,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppRadius.sm - 1.0,
                          ),
                          child: thumb != null && thumb.isNotEmpty
                              ? Image.memory(
                                  thumb,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                  cacheWidth: 240,
                                )
                              : Icon(
                                  Icons.image_outlined,
                                  color: colors.textMuted,
                                ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          );
        },
      );
    },
  );
}

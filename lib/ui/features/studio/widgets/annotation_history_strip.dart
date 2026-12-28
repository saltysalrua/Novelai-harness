import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 批注模式下右侧收缩替换面板：极简垂直历史与参考图卡片条 (支持点击切换主图，支持拖拽放置到大画布)
class AnnotationHistoryStrip extends StatelessWidget {
  final StudioViewModel viewModel;

  const AnnotationHistoryStrip({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel.canvas,
      builder: (context, _) {
        final gallery = viewModel.canvas.gallery;
        final selectedId = viewModel.canvas.selectedImage?.id;
        final colors = context.colors;
        final l10n = context.l10n;

        return StudioWorkspacePanel(
          color: colors.cardBackground,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                // 1. 极简顶栏：History 计数与收起按键 (对齐设计图 History 13 ▶)
                AppTactileSurface(
                  tier: AppTactileTier.row,
                  onTap: () => viewModel.board.setAnnotatingImage(false),
                  borderRadius: BorderRadius.zero,
                  focusBorderRadius: BorderRadius.zero,
                  semanticButton: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: colors.borderDefault),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${l10n.history} ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                TextSpan(
                                  text: '${gallery.length}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(
                          Icons.arrow_right_rounded,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. 垂直历史缩略图流 (支持 Draggable 拖拽到左侧自由大画布)
                Expanded(
                  child: gallery.isEmpty
                      ? AppEmptyState(
                          icon: Icons.photo_library_outlined,
                          title: l10n.annotHistoryEmpty,
                          isCompact: true,
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          itemCount: gallery.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.sm),
                          itemBuilder: (context, index) {
                            final item = gallery[index];
                            final isSelected = item.id == selectedId;
                            final annCount = item.annotations.length;

                            Widget buildThumbnail({
                              bool hovered = false,
                            }) => AnimatedContainer(
                              duration: AppMotion.shouldReduceMotion(context)
                                  ? Duration.zero
                                  : AppMotionDurations.quick,
                              curve: AppMotionCurves.smoothOut,
                              width: double.infinity,
                              padding: const EdgeInsets.all(1.0),
                              decoration: BoxDecoration(
                                color: colors.mutedBackground,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                              ),
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                                border: Border.all(
                                  color: isSelected
                                      ? colors.primary
                                      : (hovered
                                            ? colors.borderHover
                                            : colors.borderDefault),
                                  width: isSelected ? 2.0 : 1.0,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm - 1.0,
                                ),
                                child: AspectRatio(
                                  aspectRatio:
                                      (item.params.width / item.params.height)
                                          .clamp(0.5, 1.8),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ValueListenableBuilder<
                                        Map<String, Uint8List>
                                      >(
                                        valueListenable: viewModel
                                            .canvas
                                            .thumbnailBytesNotifier,
                                        builder: (context, _, _) {
                                          final thumb =
                                              viewModel.canvas
                                                  .getThumbnailBytes(item) ??
                                              (item.bytes.isNotEmpty
                                                  ? item.bytes
                                                  : null);
                                          if (thumb == null &&
                                              item.displayFilePath != null &&
                                              item
                                                  .displayFilePath!
                                                  .isNotEmpty) {
                                            unawaited(
                                              viewModel.canvas
                                                  .ensureThumbnailLoaded(item),
                                            );
                                          }
                                          if (thumb != null &&
                                              thumb.isNotEmpty) {
                                            return Image.memory(
                                              thumb,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                              cacheWidth: 240,
                                            );
                                          }
                                          return const AppSkeletonBox(
                                            width: double.infinity,
                                            height: double.infinity,
                                            radius: 0,
                                          );
                                        },
                                      ),
                                      // 批注条数徽章
                                      if (annCount > 0)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: AppBadge(
                                            label: '$annCount',
                                            variant: AppBadgeVariant.primary,
                                            shape: AppBadgeShape.pill,
                                            fontSize: 10,
                                          ),
                                        ),
                                      // 外部参考图 REF 标记
                                      if (item.isImportedReference)
                                        Positioned(
                                          bottom: 4,
                                          left: 4,
                                          child: AppBadge(
                                            label: l10n.referenceImageBadge,
                                            variant: AppBadgeVariant.dark,
                                            fontSize: 9,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );

                            return Draggable<NaiGeneratedImage>(
                              data: item,
                              feedback: Material(
                                elevation: 8,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: SizedBox(
                                  width: 100,
                                  height: 120,
                                  child: Builder(
                                    builder: (context) {
                                      final thumb =
                                          viewModel.canvas.getThumbnailBytes(
                                            item,
                                          ) ??
                                          (item.bytes.isNotEmpty
                                              ? item.bytes
                                              : null);
                                      if (thumb != null && thumb.isNotEmpty) {
                                        return Image.memory(
                                          thumb,
                                          fit: BoxFit.cover,
                                          cacheWidth: 240,
                                          gaplessPlayback: true,
                                        );
                                      }
                                      return const AppSkeletonBox(
                                        width: double.infinity,
                                        height: double.infinity,
                                        radius: 0,
                                      );
                                    },
                                  ),
                                ),
                              ),
                              childWhenDragging: Opacity(
                                opacity: 0.35,
                                child: buildThumbnail(),
                              ),
                              child: AppTactileSurface(
                                tier: AppTactileTier.card,
                                onTap: () {
                                  viewModel.board.addImageNodeToBoard(item);
                                  showCanvasSnackBar(
                                    context,
                                    l10n.boardAddedHistoryImage,
                                  );
                                },
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                                focusBorderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                                hoverColor: Colors.transparent,
                                semanticButton: true,
                                semanticSelected: isSelected,
                                builder: (context, hovered) =>
                                    buildThumbnail(hovered: hovered),
                              ),
                            );
                          },
                        ),
                ),

                // 3. 底部导入本地参考图入口
                Container(
                  padding: const EdgeInsets.all(AppSpacing.xsSm),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: colors.borderDefault),
                    ),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: AppTooltip(
                      triggerMode: TooltipTriggerMode.longPress,
                      message: l10n.annotHistoryImportTooltip,
                      child: AppTactileSurface(
                        tier: AppTactileTier.button,
                        onTap: () =>
                            pickAndImportReferenceImage(context, viewModel),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        focusBorderRadius: BorderRadius.circular(AppRadius.sm),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xsSm,
                        ),
                        backgroundColor: colors.mutedBackground,
                        hoverColor: colors.elevatedBackground,
                        borderColor: colors.borderDefault,
                        hoverBorderColor: colors.borderHover,
                        semanticButton: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 16,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              l10n.importImageDialogTitle,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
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
  }
}

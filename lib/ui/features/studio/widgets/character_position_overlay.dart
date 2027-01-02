import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_position_floating_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/watermark_position_overlay.dart';

// 角色位置交互层文件拆分导出：
// - CanvasPositionFloatingControls / CharacterWheelCycleListener 等 -> canvas_position_floating_controls.dart
// - WatermarkPositionOverlay (水印 2D 交互层) -> watermark_position_overlay.dart
export 'package:novelai_harness/ui/features/studio/widgets/canvas_position_floating_controls.dart';
export 'package:novelai_harness/ui/features/studio/widgets/watermark_position_overlay.dart';

class CharacterPositionOverlay extends StatefulWidget {
  final StudioViewModel viewModel;

  const CharacterPositionOverlay({super.key, required this.viewModel});

  @override
  State<CharacterPositionOverlay> createState() =>
      _CharacterPositionOverlayState();
}

class _CharacterPositionOverlayState extends State<CharacterPositionOverlay> {
  final ValueNotifier<({String id, double x, double y})?> _dragState =
      ValueNotifier(null);

  @override
  void dispose() {
    _dragState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final params = viewModel.params;
    final characters = params.characterPrompts;
    final selectedId =
        viewModel.workbench.selectedCharacterId ??
        (characters.isNotEmpty ? characters.first.id : null);

    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasSize = constraints.biggest;
        if (canvasSize.width <= 0 || canvasSize.height <= 0) {
          return const SizedBox.shrink();
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // 半透明暗化背景层，保证网格和锚点清晰可辨
            const ColoredBox(color: AppChromeColors.overlayScrim),

            // 网格与交互层
            if (params.model.supportsFreeCharacterPositioning)
              _buildFreePositionLayer(
                viewModel,
                characters,
                selectedId,
                canvasSize,
              )
            else
              _buildGridPositionLayer(
                viewModel,
                characters,
                selectedId,
                canvasSize,
              ),

            // 自由拖拽时的百分比浮签 (局部 ValueListenableBuilder，不重建底层网格)
            if (params.model.supportsFreeCharacterPositioning)
              Positioned.fill(
                child: IgnorePointer(
                  child:
                      ValueListenableBuilder<
                        ({String id, double x, double y})?
                      >(
                        valueListenable: _dragState,
                        builder: (context, drag, _) {
                          if (drag == null) return const SizedBox.shrink();
                          return Stack(
                            fit: StackFit.expand,
                            children: [_buildDragTooltip(canvasSize, drag)],
                          );
                        },
                      ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ==================== V4 / V4.5 5x5 网格层 ====================

  Widget _buildGridPositionLayer(
    StudioViewModel viewModel,
    List<NaiCharacterPrompt> characters,
    String? selectedId,
    Size canvasSize,
  ) {
    final enabledCharacters = characters.where((c) => c.enabled).toList();
    final selectedChar = characters.firstWhere(
      (c) => c.id == selectedId,
      orElse: () => characters.isNotEmpty
          ? characters.first
          : const NaiCharacterPrompt(id: '', name: '', prompt: ''),
    );

    final currentX = selectedChar.useCustomPosition
        ? selectedChar.positionX
        : selectedChar
              .resolveCenter(
                enabledCharacters.indexOf(selectedChar).clamp(0, 99),
                enabledCharacters.length,
              )
              .x;
    final currentY = selectedChar.useCustomPosition
        ? selectedChar.positionY
        : selectedChar
              .resolveCenter(
                enabledCharacters.indexOf(selectedChar).clamp(0, 99),
                enabledCharacters.length,
              )
              .y;

    final selectedCol = (currentX * 4).round().clamp(0, 4);
    final selectedRow = (currentY * 4).round().clamp(0, 4);

    return Stack(
      fit: StackFit.expand,
      children: [
        // 5x5 网格 (独立 RepaintBoundary，锚点拖拽时不重绘)
        RepaintBoundary(
          child: Column(
            children: [
              for (var row = 0; row < 5; row++)
                Expanded(
                  child: Row(
                    children: [
                      for (var col = 0; col < 5; col++)
                        Expanded(
                          child: _GridCellTile(
                            col: col,
                            row: row,
                            isSelectedCell:
                                selectedChar.id.isNotEmpty &&
                                selectedCol == col &&
                                selectedRow == row,
                            onTap: () {
                              if (selectedChar.id.isNotEmpty) {
                                viewModel.workbench.updateCharacterCoordinates(
                                  selectedChar.id,
                                  col / 4.0,
                                  row / 4.0,
                                );
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),

        // 锚点渲染 (作用域 ValueListenableBuilder，仅拖拽锚点更新)
        Positioned.fill(
          child: ValueListenableBuilder<({String id, double x, double y})?>(
            valueListenable: _dragState,
            builder: (context, drag, _) => Stack(
              fit: StackFit.expand,
              children: [
                for (var i = 0; i < enabledCharacters.length; i++)
                  _buildAnchor(
                    viewModel,
                    enabledCharacters[i],
                    i,
                    enabledCharacters.length,
                    selectedId,
                    canvasSize,
                    drag: drag,
                    isGridMode: true,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==================== V5 自由坐标层 ====================

  Widget _buildFreePositionLayer(
    StudioViewModel viewModel,
    List<NaiCharacterPrompt> characters,
    String? selectedId,
    Size canvasSize,
  ) {
    final enabledCharacters = characters.where((c) => c.enabled).toList();

    return Stack(
      fit: StackFit.expand,
      children: [
        // 三分参考线 (独立 RepaintBoundary，锚点拖拽时不重绘)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: Container(
                      width: 1,
                      color: AppChromeColors.overlayGridLine,
                    ),
                  ),
                  Center(
                    child: Container(
                      height: 1,
                      color: AppChromeColors.overlayGridLine,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 锚点渲染 (作用域 ValueListenableBuilder，仅拖拽锚点更新)
        Positioned.fill(
          child: ValueListenableBuilder<({String id, double x, double y})?>(
            valueListenable: _dragState,
            builder: (context, drag, _) => Stack(
              fit: StackFit.expand,
              children: [
                for (var i = 0; i < enabledCharacters.length; i++)
                  _buildAnchor(
                    viewModel,
                    enabledCharacters[i],
                    i,
                    enabledCharacters.length,
                    selectedId,
                    canvasSize,
                    drag: drag,
                    isGridMode: false,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 锚点渲染与拖拽 ====================

  Widget _buildAnchor(
    StudioViewModel viewModel,
    NaiCharacterPrompt character,
    int index,
    int total,
    String? selectedId,
    Size canvasSize, {
    required ({String id, double x, double y})? drag,
    required bool isGridMode,
  }) {
    final isSelected = character.id == (selectedId ?? '');
    final isDragging = drag?.id == character.id;

    double posX = character.useCustomPosition
        ? character.positionX
        : character.resolveCenter(index, total).x;
    double posY = character.useCustomPosition
        ? character.positionY
        : character.resolveCenter(index, total).y;

    if (isDragging && drag != null) {
      posX = drag.x;
      posY = drag.y;
    }

    final diameter = isDragging ? 38.0 : (isSelected ? 34.0 : 28.0);
    double centerX;
    double centerY;

    if (isGridMode) {
      if (isDragging && drag != null) {
        final col = (drag.x * 5).floor().clamp(0, 4);
        final row = (drag.y * 5).floor().clamp(0, 4);
        centerX = (col + 0.5) / 5.0 * canvasSize.width;
        centerY = (row + 0.5) / 5.0 * canvasSize.height;
      } else {
        final col = (posX * 4).round().clamp(0, 4);
        final row = (posY * 4).round().clamp(0, 4);
        centerX = (col + 0.5) / 5.0 * canvasSize.width;
        centerY = (row + 0.5) / 5.0 * canvasSize.height;
      }
    } else {
      centerX = posX * canvasSize.width;
      centerY = posY * canvasSize.height;
    }

    final chipInfo = resolveCharacterChipDisplay(character, index);

    return Positioned(
      key: ValueKey('anchor-${character.id}'),
      left: centerX - diameter / 2,
      top: centerY - diameter / 2,
      child: AppPanGestureRegion(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {
          viewModel.workbench.selectCharacterId(character.id);
          _dragState.value = (id: character.id, x: posX, y: posY);
        },
        onPanUpdate: (details) {
          final current = _dragState.value;
          if (current == null || current.id != character.id) return;
          _dragState.value = (
            id: character.id,
            x: (current.x + details.delta.dx / canvasSize.width).clamp(
              0.0,
              1.0,
            ),
            y: (current.y + details.delta.dy / canvasSize.height).clamp(
              0.0,
              1.0,
            ),
          );
        },
        onPanEnd: (_) =>
            _commitDrag(viewModel, character, isGridMode: isGridMode),
        onPanCancel: () => _dragState.value = null,
        child: _AnchorCircle(
          index: index + 1,
          diameter: diameter,
          color: chipInfo.color,
          isSelected: isSelected,
          isDragging: isDragging,
          tooltip: character.name,
        ),
      ),
    );
  }

  void _commitDrag(
    StudioViewModel viewModel,
    NaiCharacterPrompt character, {
    required bool isGridMode,
  }) {
    final drag = _dragState.value;
    if (drag == null || drag.id != character.id) return;
    _dragState.value = null;
    if (isGridMode) {
      final col = (drag.x * 5).floor().clamp(0, 4);
      final row = (drag.y * 5).floor().clamp(0, 4);
      viewModel.workbench.updateCharacterCoordinates(
        character.id,
        col / 4.0,
        row / 4.0,
      );
    } else {
      viewModel.workbench.updateCharacterCoordinates(
        character.id,
        drag.x,
        drag.y,
      );
    }
  }

  // ==================== 拖动坐标浮签 ====================

  Widget _buildDragTooltip(
    Size canvasSize,
    ({String id, double x, double y}) drag,
  ) {
    final centerX = drag.x * canvasSize.width;
    final centerY = drag.y * canvasSize.height;

    return Positioned(
      left: (centerX - 40).clamp(0.0, math.max(0.0, canvasSize.width - 80)),
      top: (centerY - 44).clamp(0.0, math.max(0.0, canvasSize.height - 24)),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.mdLg / 2,
            vertical: AppSpacing.xsSm / 2,
          ),
          decoration: BoxDecoration(
            color: AppChromeColors.overlayHudBackground,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: AppChromeColors.overlayHudBorder),
          ),
          child: Text(
            '${(drag.x * 100).toInt()}% , ${(drag.y * 100).toInt()}%',
            style: const TextStyle(
              color: AppChromeColors.white,
              fontSize: 11,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== 5x5 网格单元格 ====================

class _GridCellTile extends StatefulWidget {
  final int col;
  final int row;
  final bool isSelectedCell;
  final VoidCallback onTap;

  const _GridCellTile({
    required this.col,
    required this.row,
    required this.isSelectedCell,
    required this.onTap,
  });

  @override
  State<_GridCellTile> createState() => _GridCellTileState();
}

class _GridCellTileState extends State<_GridCellTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isSelected = widget.isSelectedCell;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.micro,
          ),
          curve: AppMotion.resolveCurve(context, AppMotionCurves.smoothOut),
          decoration: BoxDecoration(
            color: isSelected
                ? AppChromeColors.white.withValues(
                    alpha: AppOpacity.borderSubtle,
                  )
                : (_isHovered
                      ? AppChromeColors.white.withValues(
                          alpha: AppOpacity.selectedTint,
                        )
                      : Colors.transparent),
            border: Border.all(
              color: isSelected
                  ? AppChromeColors.white
                  : (_isHovered
                        ? AppChromeColors.white.withValues(
                            alpha: AppOpacity.borderActive,
                          )
                        : AppChromeColors.white.withValues(
                            alpha: AppOpacity.selectedHoverTint,
                          )),
              width: isSelected ? 2.0 : 0.8,
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== 圆形锚点 ====================

class _AnchorCircle extends StatelessWidget {
  final int index;
  final double diameter;
  final Color color;
  final bool isSelected;
  final bool isDragging;
  final String tooltip;

  const _AnchorCircle({
    required this.index,
    required this.diameter,
    required this.color,
    required this.isSelected,
    required this.isDragging,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.micro,
    );
    final curve = AppMotion.resolveCurve(context, AppMotionCurves.smoothOut);

    return MouseRegion(
      cursor: isDragging
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.grab,
      child: AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: tooltip,
        child: AnimatedContainer(
          duration: duration,
          curve: curve,
          width: diameter,
          height: diameter,
          decoration: BoxDecoration(
            color: isSelected ? AppChromeColors.white : color,
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? color : AppChromeColors.white,
              width: isSelected ? 2.5 : 2.0,
            ),
            boxShadow: AppShadows.overlayPinActive(isDragging: isDragging),
          ),
          alignment: Alignment.center,
          child: AnimatedDefaultTextStyle(
            duration: duration,
            curve: curve,
            style: TextStyle(
              fontSize: diameter * 0.42,
              fontWeight: FontWeight.w800,
              color: isSelected ? color : AppChromeColors.white,
            ),
            child: Text('$index'),
          ),
        ),
      ),
    );
  }
}

// ==================== 临时占位卡片 (比例不匹配或无图时展示) ====================

class CanvasPositionPlaceholderCard extends StatelessWidget {
  final StudioViewModel viewModel;
  final double maxCardWidth;
  final double maxCardHeight;

  const CanvasPositionPlaceholderCard({
    super.key,
    required this.viewModel,
    required this.maxCardWidth,
    required this.maxCardHeight,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = viewModel.params;
    final aspectRatio = (params.width > 0 && params.height > 0)
        ? (params.width / params.height)
        : 1.0;

    return Center(
      child: Container(
        constraints: BoxConstraints(
          maxWidth: maxCardWidth,
          maxHeight: maxCardHeight,
        ),
        padding: const EdgeInsets.all(AppSpacing.xxs / 2),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          boxShadow: context.shadowElevated,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.primary, width: 2.0),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md - 1.0),
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 优雅的浅灰微网格底纹
                CustomPaint(
                  painter: _PlaceholderGridPainter(
                    gridColor: colors.borderSubtle,
                  ),
                ),

                // 尺寸标注
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.mdLg,
                      vertical: AppSpacing.mdLg / 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.elevatedBackground,
                      borderRadius: BorderRadius.circular(AppRadius.smMd),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: Text(
                      l10n.charPosCanvasTempBoard(params.width, params.height),
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),

                // 叠加角色或水印位置交互层
                if (viewModel.canvas.isEditingWatermarkPosition)
                  WatermarkPositionOverlay(controller: viewModel.canvas)
                else
                  CharacterPositionOverlay(viewModel: viewModel),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaceholderGridPainter extends CustomPainter {
  final Color gridColor;

  _PlaceholderGridPainter({required this.gridColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PlaceholderGridPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor;
}

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/features/studio/view_models/board/board_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board/board_annotation_overlays.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';

/// 自由大画布上的便利贴节点卡片：
/// 顶栏拖拽移动 + 连线状态 + 删除 + 文本编辑 + 左侧连线端口
class BoardNoteCard extends StatefulWidget {
  final BoardController controller;
  final CanvasNoteNode noteNode;
  final BoardLiveApi live;

  /// 从左侧端口拉出连线 (参数为端口在画布坐标系中的锚点)
  final ValueChanged<Offset> onStartWireFromNote;

  /// 拖拽连线过程中指针的全局坐标 (由大画布统一转换为画布坐标)
  final ValueChanged<Offset> onUpdateWire;

  /// 松手结束连线 (由大画布统一做落点命中测试)
  final VoidCallback onEndWire;

  /// 文本输入框焦点变化回调 (用于离屏裁剪时保活正在编辑的便签)
  final ValueChanged<bool>? onFocusChanged;

  const BoardNoteCard({
    super.key,
    required this.controller,
    required this.noteNode,
    required this.live,
    this.onFocusChanged,
    required this.onStartWireFromNote,
    required this.onUpdateWire,
    required this.onEndWire,
  });

  @override
  State<BoardNoteCard> createState() => _BoardNoteCardState();
}

class _BoardNoteCardState extends State<BoardNoteCard> {
  late final TextEditingController _textController;
  late final FocusNode _focusNode;

  // 卡片本地拖拽增量 (经 Transform.translate 合批渲染，零逐帧 setState)
  final ValueNotifier<Offset> _dragDelta = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<bool> _isNoteDragging = ValueNotifier<bool>(false);

  // 卡片本地缩放尺寸 (作用域 ValueNotifier 驱动，连线层经 live 覆盖跟随)
  final ValueNotifier<Size?> _liveNoteSize = ValueNotifier<Size?>(null);
  Size? _noteResizeStartSize;
  Offset? _noteResizeAccumDelta;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.noteNode.text);
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    widget.onFocusChanged?.call(_focusNode.hasFocus);
  }

  @override
  void didUpdateWidget(covariant BoardNoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteNode.text != widget.noteNode.text &&
        _textController.text != widget.noteNode.text) {
      _textController.text = widget.noteNode.text;
    }
  }

  @override
  void dispose() {
    final hadFocus = _focusNode.hasFocus;
    _focusNode.removeListener(_handleFocusChange);
    if (hadFocus) {
      widget.onFocusChanged?.call(false);
    }
    _focusNode.dispose();
    _textController.dispose();
    _dragDelta.dispose();
    _isNoteDragging.dispose();
    _liveNoteSize.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.noteNode;
    final controller = widget.controller;
    final color = note.color;
    final colors = context.colors;

    return Positioned(
      left: note.offset.dx,
      top: note.offset.dy,
      child: RepaintBoundary(
        child: ValueListenableBuilder<Offset>(
          valueListenable: _dragDelta,
          builder: (context, delta, child) =>
              Transform.translate(offset: delta, child: child),
          child: ValueListenableBuilder<Size?>(
            valueListenable: _liveNoteSize,
            builder: (context, liveSize, child) {
              final noteSize = liveSize ?? Size(note.width, note.height);
              return SizedBox(
                width: noteSize.width,
                height: noteSize.height,
                child: child,
              );
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Material(
                    elevation: context.isFlatShadowMode ? 0 : 4,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    color: colors.cardBackground,
                    shadowColor: context.isDarkMode
                        ? AppChromeColors.black54
                        : AppChromeColors.black26,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: color.withValues(alpha: 0.6),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. 便利贴顶栏：拖拽移动手柄 + 连线状态 + 删除
                          ValueListenableBuilder<bool>(
                            valueListenable: _isNoteDragging,
                            builder: (context, dragging, child) => MouseRegion(
                              cursor: dragging
                                  ? SystemMouseCursors.grabbing
                                  : SystemMouseCursors.grab,
                              child: child,
                            ),
                            child: GestureDetector(
                              onPanStart: (_) {
                                _isNoteDragging.value = true;
                              },
                              onPanUpdate: (details) {
                                if (!_isNoteDragging.value) return;
                                final nextDelta =
                                    _dragDelta.value + details.delta;
                                _dragDelta.value = nextDelta;
                                widget.live.setNodeOffset(
                                  widget.noteNode.id,
                                  widget.noteNode.offset + nextDelta,
                                );
                              },
                              onPanEnd: (_) => _commitNoteDrag(),
                              onPanCancel: _commitNoteDrag,
                              child: Container(
                                height: 28,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.20),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(AppRadius.smMd),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: color,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.xsSm),
                                    if (note.isConnected)
                                      Icon(
                                        Icons.link_rounded,
                                        size: 13,
                                        color: colors.textSecondary,
                                      ),
                                    const Spacer(),
                                    if (note.isConnected)
                                      AppIconButton(
                                        icon: Icons.link_off_rounded,
                                        tooltip: context
                                            .l10n
                                            .boardNoteDisconnectTooltip,
                                        size: 24,
                                        iconSize: 14,
                                        variant: AppIconButtonVariant.ghost,
                                        iconColor: colors.textMuted,
                                        onPressed: () =>
                                            controller.disconnectNote(note.id),
                                      ),
                                    const SizedBox(width: AppSpacing.xs),
                                    AppIconButton(
                                      icon: Icons.close_rounded,
                                      tooltip:
                                          context.l10n.boardNoteDeleteTooltip,
                                      size: 24,
                                      iconSize: 14,
                                      variant: AppIconButtonVariant.ghost,
                                      iconColor: colors.textMuted,
                                      onPressed: () {
                                        final snapshot = controller
                                            .softRemoveNoteNode(note.id);
                                        if (snapshot == null) return;
                                        showUndoToast(
                                          context,
                                          message: context.l10n.undoDeletedNote,
                                          onUndo: () =>
                                              controller.restoreNoteNode(
                                                snapshot.note,
                                                snapshot.index,
                                              ),
                                          onCommit:
                                              controller.commitNoteRemoval,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // 2. 便利贴文本编辑区 (填满卡片剩余高度，随缩放手柄调节)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.sm,
                                AppSpacing.xs,
                                AppSpacing.sm,
                                AppSpacing.sm,
                              ),
                              child: TextField(
                                controller: _textController,
                                focusNode: _focusNode,
                                maxLines: null,
                                minLines: null,
                                expands: true,
                                textAlignVertical: TextAlignVertical.top,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textPrimary,
                                  height: 1.35,
                                ),
                                decoration: InputDecoration(
                                  hintText: context.l10n.boardNoteHint,
                                  hintStyle: TextStyle(
                                    fontSize: 12,
                                    color: colors.textMuted,
                                  ),
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                  border: InputBorder.none,
                                ),
                                onChanged: (val) {
                                  controller.updateNoteNode(
                                    note.id,
                                    text: val,
                                    broadcast: false,
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. ComfyUI 风格左侧连线端口小圆点 (12x12 视觉圆点 + AppMinHitTarget 24x24 触控区均居中于 (0, 14) 锚点)
                Positioned(
                  left: -6,
                  top: 8,
                  child: BoardWireSourcePort(
                    color: color,
                    fillColor: colors.cardBackground,
                    onPanStart: () {
                      widget.onStartWireFromNote(
                        widget.noteNode.offset +
                            _dragDelta.value +
                            const Offset(0, 14),
                      );
                    },
                    onPanUpdate: widget.onUpdateWire,
                    onPanEnd: widget.onEndWire,
                  ),
                ),

                // 4. 右下角缩放手柄 (拖拽调节便签宽高)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: BoardCardResizeHandle(
                    tooltip: context.l10n.boardNoteResizeTooltip,
                    color: color,
                    onPanStart: () {
                      _noteResizeStartSize =
                          _liveNoteSize.value ??
                          Size(widget.noteNode.width, widget.noteNode.height);
                      _noteResizeAccumDelta = Offset.zero;
                    },
                    onPanUpdate: (delta) {
                      final start =
                          _noteResizeStartSize ??
                          Size(widget.noteNode.width, widget.noteNode.height);
                      final accum =
                          (_noteResizeAccumDelta ?? Offset.zero) + delta;
                      _noteResizeAccumDelta = accum;
                      final next = Size(
                        (start.width + accum.dx).clamp(
                          kBoardNoteMinWidth,
                          kBoardCardMaxSize,
                        ),
                        (start.height + accum.dy).clamp(
                          kBoardNoteMinHeight,
                          kBoardCardMaxSize,
                        ),
                      );
                      _liveNoteSize.value = next;
                      widget.live.setNodeSize(widget.noteNode.id, next);
                    },
                    onPanEnd: _commitNoteResize,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 便利贴拖拽结束：一次性提交到 ViewModel 并清空本地实时位置
  void _commitNoteDrag() {
    if (!_isNoteDragging.value && _dragDelta.value == Offset.zero) return;
    _isNoteDragging.value = false;
    final delta = _dragDelta.value;
    if (delta != Offset.zero) {
      widget.controller.updateNoteNode(
        widget.noteNode.id,
        offset: widget.noteNode.offset + delta,
      );
    }
    _dragDelta.value = Offset.zero;
    widget.live.clearNodeOffset(widget.noteNode.id);
  }

  /// 便利贴缩放结束：一次性提交到 ViewModel 并清空本地实时尺寸
  void _commitNoteResize() {
    if (_noteResizeStartSize == null && _liveNoteSize.value == null) return;
    final finalSize = _liveNoteSize.value;
    _noteResizeStartSize = null;
    _noteResizeAccumDelta = null;
    if (finalSize != null) {
      widget.controller.updateNoteNode(
        widget.noteNode.id,
        width: finalSize.width,
        height: finalSize.height,
      );
    }
    _liveNoteSize.value = null;
    widget.live.clearNodeSize(widget.noteNode.id);
  }
}

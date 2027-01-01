import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

/// 开发者自由画板尺寸与缩放边界（与批注画板保持同一交互手感）
const double kDevBoardCanvasSize = 6000.0;
const double kDevBoardOrigin = 1200.0;
const double kDevBoardMinScale = 0.2;
const double kDevBoardMaxScale = 2.4;

/// 开发者画板可拖拽展示节点外壳（对齐批注画板卡片交互与质感）
///
/// 顶部把手支持按住拖拽自由排布；内容区保持完整组件交互（点击、输入、滑块、滚动）。
/// `GestureDetector` 处于画板局部坐标系内，拖拽增量本身即画板逻辑位移，经由外部 [ValueNotifier] 局部驱动重排，不重建整棵画板。
class DeveloperBoardCard extends StatefulWidget {
  final String nodeId;
  final String title;
  final String? subtitle;
  final String? sourcePath;
  final IconData icon;
  final double width;
  final Color? accentColor;
  final Widget? headerTrailing;
  final Widget child;
  final ValueListenable<bool> isPanActiveListenable;
  final void Function(String nodeId, Offset boardDelta) onDragDelta;
  final ValueChanged<String> onBringToFront;
  final void Function(String nodeId, Size size)? onSizeChanged;

  const DeveloperBoardCard({
    super.key,
    required this.nodeId,
    required this.title,
    this.subtitle,
    this.sourcePath,
    required this.icon,
    required this.width,
    this.accentColor,
    this.headerTrailing,
    required this.child,
    required this.isPanActiveListenable,
    required this.onDragDelta,
    required this.onBringToFront,
    this.onSizeChanged,
  });

  @override
  State<DeveloperBoardCard> createState() => _DeveloperBoardCardState();
}

class _DeveloperBoardCardState extends State<DeveloperBoardCard> {
  bool _isDragging = false;
  bool _isHeaderHovered = false;

  bool get _isPanActive => widget.isPanActiveListenable.value;

  @override
  void initState() {
    super.initState();
    widget.isPanActiveListenable.addListener(_handlePanActiveChanged);
  }

  @override
  void didUpdateWidget(covariant DeveloperBoardCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPanActiveListenable != widget.isPanActiveListenable) {
      oldWidget.isPanActiveListenable.removeListener(_handlePanActiveChanged);
      widget.isPanActiveListenable.addListener(_handlePanActiveChanged);
      _handlePanActiveChanged();
    }
  }

  @override
  void dispose() {
    widget.isPanActiveListenable.removeListener(_handlePanActiveChanged);
    super.dispose();
  }

  void _handlePanActiveChanged() {
    if (_isPanActive && _isDragging && mounted) {
      setState(() => _isDragging = false);
    }
  }

  void _handleDragStart(DragStartDetails details) {
    if (_isPanActive) return;
    AppHaptics.selection();
    widget.onBringToFront(widget.nodeId);
    setState(() => _isDragging = true);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_isPanActive || !_isDragging) return;
    widget.onDragDelta(widget.nodeId, details.delta);
  }

  void _handleDragEnd([DragEndDetails? _]) {
    if (!_isDragging) return;
    setState(() => _isDragging = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = widget.accentColor ?? colors.primary;
    final headerTitle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        if (widget.subtitle case final sub? when sub.isNotEmpty)
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: colors.textMuted),
          ),
      ],
    );

    return _BoardCardSizeReporter(
      onSizeChanged: (size) => widget.onSizeChanged?.call(widget.nodeId, size),
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.width,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.xl),
              border: _isDragging
                  ? Border.all(color: accent, width: 1.5)
                  : (_isHeaderHovered && context.showSurfaceBorders
                        ? Border.all(color: colors.borderHover)
                        : context.surfaceBorder),
              boxShadow: context.isFlatShadowMode
                  ? const <BoxShadow>[]
                  : (_isDragging
                        ? context.shadowElevated
                        : context.shadowSurface),
            ),
            clipBehavior: Clip.antiAlias,
            child: ValueListenableBuilder<bool>(
              valueListenable: widget.isPanActiveListenable,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: widget.child,
              ),
              builder: (context, isPanActive, bodyChild) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 顶部拖拽把手栏
                  MouseRegion(
                    cursor: isPanActive
                        ? MouseCursor.defer
                        : (_isDragging
                              ? SystemMouseCursors.grabbing
                              : SystemMouseCursors.grab),
                    onEnter: (_) => setState(() => _isHeaderHovered = true),
                    onExit: (_) => setState(() => _isHeaderHovered = false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: isPanActive
                          ? null
                          : () => widget.onBringToFront(widget.nodeId),
                      onPanStart: isPanActive ? null : _handleDragStart,
                      onPanUpdate: isPanActive ? null : _handleDragUpdate,
                      onPanEnd: isPanActive ? null : _handleDragEnd,
                      onPanCancel: isPanActive ? null : _handleDragEnd,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.mdLg,
                          vertical: AppSpacing.smMd,
                        ),
                        decoration: BoxDecoration(
                          color: _isDragging
                              ? accent.withValues(alpha: AppOpacity.tintMedium)
                              : colors.elevatedBackground,
                          border: context.showSurfaceBorders
                              ? Border(
                                  bottom: BorderSide(
                                    color:
                                        context.surfaceBorderColor ??
                                        colors.borderSubtle,
                                  ),
                                )
                              : null,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: accent.withValues(
                                  alpha: AppOpacity.tintMedium,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.smMd,
                                ),
                              ),
                              child: Icon(widget.icon, size: 14, color: accent),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: widget.sourcePath != null
                                  ? AppTooltip(
                                      message: widget.sourcePath!,
                                      child: headerTitle,
                                    )
                                  : headerTitle,
                            ),
                            if (widget.headerTrailing != null) ...[
                              const SizedBox(width: AppSpacing.sm),
                              widget.headerTrailing!,
                            ],
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 15,
                              color: _isDragging ? accent : colors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // 节点主体展示区（漫游或空格平移时拦截指针避免误触发控件）
                  IgnorePointer(ignoring: isPanActive, child: bodyChild),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardCardSizeReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSizeChanged;

  const _BoardCardSizeReporter({
    required this.onSizeChanged,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBoardCardSizeReporter(onSizeChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderBoardCardSizeReporter renderObject,
  ) {
    renderObject.onSizeChanged = onSizeChanged;
  }
}

class _RenderBoardCardSizeReporter extends RenderProxyBox {
  ValueChanged<Size> onSizeChanged;
  Size? _lastSize;

  _RenderBoardCardSizeReporter(this.onSizeChanged);

  @override
  void performLayout() {
    super.performLayout();
    final current = size;
    if (_lastSize != current) {
      _lastSize = current;
      onSizeChanged(current);
    }
  }
}

/// 展示板内部统一的节标题行
class DeveloperSectionLabel extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const DeveloperSectionLabel({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

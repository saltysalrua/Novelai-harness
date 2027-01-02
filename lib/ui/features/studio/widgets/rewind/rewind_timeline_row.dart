import 'dart:ui' as ui show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart';

/// Git Graph 单行节点：左侧独立静态多轨分支图 + 右侧无倾斜触感提交行。
///
/// 左侧分支轨道独立于 [AppTactileSurface] 之外绘制，避免按压缩放/倾斜造成上下轨道错位断线；
/// 右侧提交行复用 [AppTactileSurface]（关闭 3D 倾斜），并在选中/取消选中时以双向对称的
/// 裁剪高度动画展开与收起多行正文（收起过程中保持完整多行直到动画结束再恢复单行省略号）。
class RewindGraphRowTile extends StatefulWidget {
  final SessionGraphRow row;
  final int laneCount;
  final bool isSelected;
  final bool compact;
  final String formattedTime;
  final VoidCallback onTap;

  const RewindGraphRowTile({
    super.key,
    required this.row,
    required this.laneCount,
    required this.isSelected,
    required this.compact,
    required this.formattedTime,
    required this.onTap,
  });

  @override
  State<RewindGraphRowTile> createState() => _RewindGraphRowTileState();
}

class _RewindGraphRowTileState extends State<RewindGraphRowTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandController;
  late final CurvedAnimation _expandCurve;
  final GlobalKey _contentKey = GlobalKey();
  late bool _renderExpandedLines;
  double? _collapsedContentHeight;
  TextScaler? _lastTextScaler;

  @override
  void initState() {
    super.initState();
    _renderExpandedLines = widget.isSelected;
    _expandController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
      value: widget.isSelected ? 1.0 : 0.0,
    )..addStatusListener(_handleAnimationStatus);
    _expandCurve = CurvedAnimation(
      parent: _expandController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !widget.isSelected &&
        _renderExpandedLines &&
        mounted) {
      setState(() => _renderExpandedLines = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final textScaler = MediaQuery.textScalerOf(context);
    if (_lastTextScaler != null && _lastTextScaler != textScaler) {
      _collapsedContentHeight = null;
    }
    _lastTextScaler = textScaler;
    final resolved = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    _expandController.duration = resolved;
    _expandController.reverseDuration = resolved;
    if (resolved == Duration.zero) {
      _expandController.value = widget.isSelected ? 1.0 : 0.0;
      _renderExpandedLines = widget.isSelected;
    }
  }

  @override
  void didUpdateWidget(covariant RewindGraphRowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.row.node.id != widget.row.node.id) {
      _collapsedContentHeight = null;
      _expandController.value = widget.isSelected ? 1.0 : 0.0;
      _renderExpandedLines = widget.isSelected;
      return;
    }
    if (oldWidget.compact != widget.compact) {
      _collapsedContentHeight = null;
    }
    if (oldWidget.isSelected != widget.isSelected) {
      final reduceMotion = AppMotion.shouldReduceMotion(context);
      if (widget.isSelected) {
        if (!_renderExpandedLines) {
          final box =
              _contentKey.currentContext?.findRenderObject() as RenderBox?;
          if (box != null && box.hasSize) {
            _collapsedContentHeight = box.size.height;
          }
        }
        _renderExpandedLines = true;
        if (reduceMotion) {
          _expandController.value = 1.0;
        } else {
          _expandController.forward();
        }
      } else {
        if (reduceMotion) {
          _expandController.value = 0.0;
          _renderExpandedLines = false;
        } else {
          _expandController.reverse();
        }
      }
    }
  }

  @override
  void dispose() {
    _expandController.removeStatusListener(_handleAnimationStatus);
    _expandCurve.dispose();
    _expandController.dispose();
    super.dispose();
  }

  double _fallbackCollapsedHeight({
    required bool compact,
    required bool hasSecondary,
    required TextScaler textScaler,
  }) {
    final primaryLine = textScaler.scale(compact ? 13.0 : 12.5) * 1.38;
    if (!hasSecondary) return primaryLine;
    final secondaryLine = textScaler.scale(compact ? 12.0 : 11.5) * 1.35;
    return primaryLine + AppSpacing.xs + secondaryLine;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final row = widget.row;
    final node = row.node;
    final isSelected = widget.isSelected;
    final compact = widget.compact;
    final graphWidth = RewindGitGraphPainter.graphWidthFor(widget.laneCount);
    final verticalPad = compact ? AppSpacing.sm : AppSpacing.sm;
    final nodeCenterY = verticalPad + (compact ? 10.0 : 9.0);
    final radius = BorderRadius.circular(AppRadius.md);

    final primaryText = node.isReplyBranch
        ? (node.assistantPreview.isNotEmpty
              ? node.assistantPreview
              : l10n.rewindReplyBranchLabel)
        : (node.userPreview.isNotEmpty
              ? node.userPreview
              : (node.imageCount > 0
                    ? l10n.rewindImageAttachments(node.imageCount)
                    : '…'));

    final secondaryText =
        !node.isReplyBranch && node.assistantPreview.isNotEmpty
        ? node.assistantPreview
        : '';
    final hasSecondary = secondaryText.isNotEmpty;

    final branchColors = <Color>[
      colors.tagArtist.withValues(alpha: AppOpacity.mutedHover),
      colors.success.withValues(alpha: AppOpacity.mutedHover),
      colors.warning.withValues(alpha: AppOpacity.mutedFill),
      colors.info.withValues(alpha: AppOpacity.mutedHover),
    ];

    final titleColor = node.isOnActivePath || isSelected
        ? colors.textPrimary
        : colors.textSecondary;

    final collapsedHeight =
        _collapsedContentHeight ??
        _fallbackCollapsedHeight(
          compact: compact,
          hasSecondary: hasSecondary,
          textScaler: MediaQuery.textScalerOf(context),
        );

    final contentColumn = Column(
      key: _contentKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                primaryText,
                maxLines: _renderExpandedLines ? 3 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 13 : 12.5,
                  fontWeight: node.isOnActivePath || isSelected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: titleColor,
                  height: 1.38,
                ),
              ),
            ),
            if (node.isHead) ...[
              const SizedBox(width: AppSpacing.xs),
              AppBadge.pill(
                label: l10n.rewindCurrentBadge,
                variant: AppBadgeVariant.primary,
                fontSize: 10,
              ),
            ],
            if (widget.formattedTime.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(
                widget.formattedTime,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ],
          ],
        ),
        if (hasSecondary) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            secondaryText,
            maxLines: _renderExpandedLines ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 12 : 11.5,
              color: colors.textMuted,
              height: 1.35,
            ),
          ),
        ],
      ],
    );

    final selectedBg = colors.primaryTint.withValues(alpha: AppOpacity.half);
    final selectedBorder = colors.primary.withValues(
      alpha: AppOpacity.borderActive,
    );

    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: graphWidth,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: CustomPaint(
                painter: RewindGitGraphPainter(
                  row: row,
                  isSelected: isSelected,
                  nodeCenterY: nodeCenterY,
                  primaryColor: colors.primary,
                  cardBackground: colors.cardBackground,
                  mutedRailColor: colors.textMuted.withValues(
                    alpha: AppOpacity.disabled,
                  ),
                  branchLaneColors: branchColors,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: graphWidth + AppSpacing.xs),
          child: AnimatedBuilder(
            animation: _expandCurve,
            child: contentColumn,
            builder: (context, child) {
              final t = _expandCurve.value.clamp(0.0, 1.0);
              final isAnimating = _renderExpandedLines && t < 1.0;
              // 仅插值透明度而非与 Colors.transparent (0x00000000) 混色，
              // 避免收起淡出中段因 RGB 向纯黑偏移而插入发灰过渡帧；
              // 同时保留 1px 透明占位边框，避免动画起止瞬间发生 1px 布局抖动。
              final bgColor = t > 0.0
                  ? selectedBg.withValues(alpha: selectedBg.a * t)
                  : null;
              final borderColor = selectedBorder.withValues(
                alpha: selectedBorder.a * t,
              );
              return AppTactileSurface(
                key: ValueKey('rewind_graph_node_${node.id}'),
                tier: AppTactileTier.row,
                onTap: widget.onTap,
                borderRadius: radius,
                focusBorderRadius: radius,
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: verticalPad,
                ),
                backgroundColor: bgColor,
                hoverColor: isSelected
                    ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
                    : colors.mutedBackground.withValues(
                        alpha: AppOpacity.mutedFill,
                      ),
                borderColor: borderColor,
                semanticButton: true,
                semanticSelected: isSelected,
                child: isAnimating
                    ? ClipRect(
                        child: _RewindAnimatedHeightClip(
                          progress: t,
                          collapsedHeight: collapsedHeight,
                          child: child,
                        ),
                      )
                    : child!,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 在折叠单行高度与展开多行自然高度之间双向线性插值，确保展开与收起动画完全对称且无文字跳变。
class _RewindAnimatedHeightClip extends SingleChildRenderObjectWidget {
  final double progress;
  final double collapsedHeight;

  const _RewindAnimatedHeightClip({
    required this.progress,
    required this.collapsedHeight,
    super.child,
  });

  @override
  _RenderRewindAnimatedHeightClip createRenderObject(BuildContext context) =>
      _RenderRewindAnimatedHeightClip(progress, collapsedHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRewindAnimatedHeightClip renderObject,
  ) {
    renderObject
      ..progress = progress
      ..collapsedHeight = collapsedHeight;
  }
}

class _RenderRewindAnimatedHeightClip extends RenderProxyBox {
  _RenderRewindAnimatedHeightClip(this._progress, this._collapsedHeight);

  double _progress;
  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    markNeedsLayout();
  }

  double _collapsedHeight;
  set collapsedHeight(double value) {
    if (_collapsedHeight == value) return;
    _collapsedHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    final childSize = child.size;
    final targetHeight = childSize.height <= _collapsedHeight
        ? childSize.height
        : (ui.lerpDouble(_collapsedHeight, childSize.height, _progress) ??
              childSize.height);
    size = constraints.constrain(Size(childSize.width, targetHeight));
  }
}

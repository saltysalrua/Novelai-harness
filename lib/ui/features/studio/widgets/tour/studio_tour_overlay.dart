import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_steps.dart';

/// 导览锚定真实浮层预览规格（复用生产弹层组件，零仿画）。
class StudioTourAnchoredPreview {
  const StudioTourAnchoredPreview({
    required this.key,
    required this.child,
    required this.preferredWidth,
    required this.maxHeight,
    this.preferAbove = true,
    this.alignRight = false,
    this.hasOwnFrame = false,
  });

  final Key key;
  final Widget child;
  final double preferredWidth;
  final double maxHeight;
  final bool preferAbove;
  final bool alignRight;
  final bool hasOwnFrame;
}

/// 工作台功能导览聚光灯遮罩与悬浮引导卡：
/// - 入口态通过聚光灯挖空与脉冲点按环清晰指示「从哪里点进去」；
/// - 展开态直接在原位展示真实生产浮层或设置页（只读防误触），并与导览卡自动避让零遮挡；
/// - 宽屏与窄屏/手机端均严格约束在视口安全区内，顶部进度与底部操作按钮常驻可见。
class StudioTourOverlay extends StatefulWidget {
  const StudioTourOverlay({
    super.key,
    required this.step,
    required this.targetRect,
    required this.previewOpened,
    required this.onPreviewOpenedChanged,
    this.anchoredPreview,
    this.fullStagePreview,
    required this.onPrevious,
    required this.onNext,
    required this.onSkip,
  });

  final StudioTourStep step;
  final Rect? targetRect;
  final bool previewOpened;
  final ValueChanged<bool> onPreviewOpenedChanged;
  final StudioTourAnchoredPreview? anchoredPreview;
  final Widget? fullStagePreview;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  State<StudioTourOverlay> createState() => _StudioTourOverlayState();
}

class _StudioTourOverlayState extends State<StudioTourOverlay>
    with TickerProviderStateMixin {
  final FocusNode _focusNode = FocusNode(debugLabel: 'studio_tour_overlay');
  late final AnimationController _spotlightController;
  late final CurvedAnimation _spotlightCurve;
  late final AnimationController _pulseController;
  Rect? _beginRect;
  Rect? _endRect;

  @override
  void initState() {
    super.initState();
    _spotlightController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      value: 1.0,
    );
    _spotlightCurve = CurvedAnimation(
      parent: _spotlightController,
      curve: AppMotionCurves.smoothOut,
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _beginRect = widget.targetRect;
    _endRect = widget.targetRect;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _syncPulseAnimation();
    });
  }

  bool get _shouldShowTapPulse =>
      widget.step.supportsInteractivePreview &&
      !widget.previewOpened &&
      widget.targetRect != null &&
      widget.fullStagePreview == null &&
      widget.anchoredPreview == null;

  void _syncPulseAnimation() {
    if (!mounted) return;
    final active =
        _shouldShowTapPulse && !AppMotion.shouldReduceMotion(context);
    if (active) {
      if (!_pulseController.isAnimating) {
        unawaited(_pulseController.repeat());
      }
    } else if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.value = 0.0;
    }
  }

  Rect? _currentAnimatedRect() {
    if (_endRect == null) return null;
    if (_beginRect == null) return _endRect;
    return Rect.lerp(_beginRect, _endRect, _spotlightCurve.value);
  }

  @override
  void didUpdateWidget(covariant StudioTourOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetRect != widget.targetRect) {
      final current = _currentAnimatedRect();
      _endRect = widget.targetRect;
      if (_endRect == null) {
        _beginRect = null;
        _spotlightController.value = 1.0;
      } else if (current == null || AppMotion.shouldReduceMotion(context)) {
        _beginRect = _endRect;
        _spotlightController.value = 1.0;
      } else {
        _beginRect = current;
        _spotlightController.duration = AppMotion.resolveDuration(
          context,
          AppMotionDurations.fast,
        );
        unawaited(_spotlightController.forward(from: 0.0));
      }
    }
    _syncPulseAnimation();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _spotlightCurve.dispose();
    _spotlightController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onSkip();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.onNext();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (widget.step.index > 0) {
        widget.onPrevious();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.fast,
    );
    final maskColor = AppChromeColors.black.withValues(
      alpha: isDark ? AppOpacity.mutedFill : AppOpacity.half,
    );
    final hasFullStage = widget.fullStagePreview != null;
    final anchored = widget.anchoredPreview;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = Size(constraints.maxWidth, constraints.maxHeight);
          final safePadding = MediaQuery.paddingOf(context);
          final inflatedTarget = _normalizeTargetRect(
            widget.targetRect,
            viewport,
          );

          final isNarrowCard = viewport.width < 720;
          final cardWidth = isNarrowCard
              ? math
                    .min(440.0, viewport.width - AppSpacing.lg * 2)
                    .clamp(260.0, 440.0)
                    .toDouble()
              : math
                    .min(364.0, viewport.width - AppSpacing.xl * 2)
                    .clamp(280.0, 364.0)
                    .toDouble();

          final narrowDockAtTop = _shouldNarrowDockAtTop(
            viewport: viewport,
            targetRect: inflatedTarget,
            anchored: anchored,
            hasFullStage: hasFullStage,
          );
          final popoverPlacement = anchored == null
              ? null
              : _computeAnchoredPreviewPlacement(
                  spec: anchored,
                  targetRect: inflatedTarget,
                  viewport: viewport,
                  safePadding: safePadding,
                  isNarrow: isNarrowCard,
                  narrowCardAtTop: narrowDockAtTop,
                );

          final card = StudioTourCoachCard(
            step: widget.step,
            compact: isNarrowCard,
            previewOpened: widget.previewOpened,
            onPreviewOpenedChanged: widget.onPreviewOpenedChanged,
            onPrevious: widget.onPrevious,
            onNext: widget.onNext,
            onSkip: widget.onSkip,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. 整页真实预览层（如「设置 → AI 助手 → 预设」），位于导览遮罩之下清晰展示
              if (hasFullStage)
                Positioned.fill(
                  child: AnimatedOpacity(
                    opacity: 1.0,
                    duration: duration,
                    curve: AppMotionCurves.smoothOut,
                    child: widget.fullStagePreview!,
                  ),
                ),

              // 2. 阻断底图误触 + 聚光灯挖空 + 入口点按脉冲环
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: hasFullStage
                    ? ColoredBox(
                        color: AppChromeColors.black.withValues(
                          alpha: AppOpacity.tintSubtle,
                        ),
                      )
                    : AnimatedBuilder(
                        animation: Listenable.merge([
                          _spotlightCurve,
                          _pulseController,
                        ]),
                        builder: (context, _) {
                          final animatedHole = _normalizeTargetRect(
                            _currentAnimatedRect(),
                            viewport,
                          );
                          return CustomPaint(
                            size: viewport,
                            painter: _SpotlightMaskPainter(
                              holeRect: animatedHole,
                              maskColor: maskColor,
                              ringColor: colors.primary,
                              radius: AppRadius.lg,
                              pulseProgress: _shouldShowTapPulse
                                  ? _pulseController.value
                                  : null,
                            ),
                          );
                        },
                      ),
              ),

              // 3. 锚定真实浮层预览（如账号切换、模型列表、种子菜单、+ 菜单、@ 补全、模型选择器、上下文详情）
              if (anchored != null && popoverPlacement != null)
                Positioned(
                  left: popoverPlacement.left,
                  top: popoverPlacement.top,
                  width: popoverPlacement.width,
                  height: popoverPlacement.maxHeight,
                  child: Align(
                    alignment: popoverPlacement.verticalAlignment,
                    child: _StudioTourAnchoredPreviewShell(
                      key: anchored.key,
                      originAlignment: popoverPlacement.originAlignment,
                      hasOwnFrame: anchored.hasOwnFrame,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: popoverPlacement.width,
                          maxHeight: popoverPlacement.maxHeight,
                        ),
                        child: anchored.child,
                      ),
                    ),
                  ),
                ),

              // 4. 严格边界约束且自动避让真实浮层的自适应导览卡
              _buildPositionedCard(
                viewport: viewport,
                safePadding: safePadding,
                targetRect: inflatedTarget,
                avoidRect: popoverPlacement?.avoidRect(inflatedTarget),
                hasFullStage: hasFullStage,
                isNarrow: isNarrowCard,
                narrowDockAtTop: narrowDockAtTop,
                cardWidth: cardWidth,
                duration: duration,
                card: card,
              ),
            ],
          );
        },
      ),
    );
  }

  bool _shouldNarrowDockAtTop({
    required Size viewport,
    required Rect? targetRect,
    required StudioTourAnchoredPreview? anchored,
    required bool hasFullStage,
  }) {
    if (hasFullStage) return false;
    if (anchored != null) {
      if (targetRect != null) {
        return anchored.preferAbove ||
            targetRect.center.dy > viewport.height * 0.5;
      }
      return anchored.preferAbove;
    }
    return targetRect != null && targetRect.center.dy > viewport.height * 0.52;
  }

  double _computeNarrowCardMaxHeight({
    required Size viewport,
    required EdgeInsets safePadding,
    required bool hasPreview,
  }) {
    final availableHeight = math.max(
      200.0,
      viewport.height -
          safePadding.top -
          safePadding.bottom -
          AppSpacing.xl * 2,
    );
    final heightCapFactor = hasPreview ? 0.36 : 0.48;
    return math.min(
      availableHeight,
      math.max(210.0, viewport.height * heightCapFactor),
    );
  }

  _AnchoredPreviewPlacement _computeAnchoredPreviewPlacement({
    required StudioTourAnchoredPreview spec,
    required Rect? targetRect,
    required Size viewport,
    required EdgeInsets safePadding,
    required bool isNarrow,
    required bool narrowCardAtTop,
  }) {
    const margin = AppSpacing.md;
    const gap = AppSpacing.sm;
    final minLeft = safePadding.left + margin;
    final maxRight = viewport.width - safePadding.right - margin;
    final availWidth = math.max(180.0, maxRight - minLeft);
    final width = math.min(spec.preferredWidth, availWidth);

    var minTop = safePadding.top + margin;
    var maxBottom = viewport.height - safePadding.bottom - margin;

    // 窄屏展开浮层时，按对侧导览卡实测上限预留精确安全区，保证浮层与导览卡零重叠
    if (isNarrow) {
      final narrowCardCap = _computeNarrowCardMaxHeight(
        viewport: viewport,
        safePadding: safePadding,
        hasPreview: true,
      );
      final reservedCardZone = narrowCardCap + margin + gap;
      if (narrowCardAtTop) {
        minTop = math.max(minTop, safePadding.top + reservedCardZone);
      } else {
        maxBottom = math.min(
          maxBottom,
          viewport.height - safePadding.bottom - reservedCardZone,
        );
      }
      if (maxBottom - minTop < 140) {
        minTop = safePadding.top + margin;
        maxBottom = viewport.height - safePadding.bottom - margin;
      }
    }

    final double left;
    if (targetRect == null) {
      left = ((viewport.width - width) / 2).clamp(
        minLeft,
        math.max(minLeft, maxRight - width),
      );
    } else {
      final preferredLeft = spec.alignRight
          ? targetRect.right - width
          : targetRect.left;
      left = preferredLeft.clamp(minLeft, math.max(minLeft, maxRight - width));
    }

    final double top;
    final double maxHeight;
    final Alignment verticalAlignment;
    final Alignment originAlignment;

    if (targetRect == null) {
      maxHeight = math.min(spec.maxHeight, math.max(140.0, maxBottom - minTop));
      top = minTop + ((maxBottom - minTop - maxHeight) / 2).clamp(0.0, 9999.0);
      verticalAlignment = Alignment.center;
      originAlignment = Alignment.center;
    } else {
      final spaceAbove = (targetRect.top - gap - minTop)
          .clamp(0.0, double.infinity)
          .toDouble();
      final spaceBelow = (maxBottom - (targetRect.bottom + gap))
          .clamp(0.0, double.infinity)
          .toDouble();
      final placeAbove = spec.preferAbove
          ? (spaceAbove >= math.min(spec.maxHeight, 160) ||
                spaceAbove >= spaceBelow)
          : (spaceBelow < math.min(spec.maxHeight, 160) &&
                spaceAbove > spaceBelow);

      if (placeAbove) {
        final effectiveBottom = math.min(maxBottom, targetRect.top - gap);
        final availH = math.max(120.0, effectiveBottom - minTop);
        maxHeight = math.min(spec.maxHeight, availH);
        top = math.max(minTop, effectiveBottom - maxHeight);
        verticalAlignment = Alignment.bottomCenter;
        originAlignment = spec.alignRight
            ? Alignment.bottomRight
            : Alignment.bottomLeft;
      } else {
        final effectiveTop = math.max(minTop, targetRect.bottom + gap);
        final availH = math.max(120.0, maxBottom - effectiveTop);
        maxHeight = math.min(spec.maxHeight, availH);
        top = effectiveTop;
        verticalAlignment = Alignment.topCenter;
        originAlignment = spec.alignRight
            ? Alignment.topRight
            : Alignment.topLeft;
      }
    }

    return _AnchoredPreviewPlacement(
      left: left,
      top: top,
      width: width,
      maxHeight: maxHeight,
      verticalAlignment: verticalAlignment,
      originAlignment: originAlignment,
    );
  }

  Rect? _normalizeTargetRect(Rect? raw, Size viewport) {
    if (raw == null || raw.isEmpty || !raw.isFinite) return null;
    final viewportRect = Offset.zero & viewport;
    final padded = raw.inflate(AppSpacing.xs);
    final clipped = padded.intersect(viewportRect);
    if (clipped.width < 4 || clipped.height < 4) return null;
    return clipped;
  }

  Widget _buildPositionedCard({
    required Size viewport,
    required EdgeInsets safePadding,
    required Rect? targetRect,
    required Rect? avoidRect,
    required bool hasFullStage,
    required bool isNarrow,
    required bool narrowDockAtTop,
    required double cardWidth,
    required Duration duration,
    required Widget card,
  }) {
    if (isNarrow) {
      final maxNarrowHeight = _computeNarrowCardMaxHeight(
        viewport: viewport,
        safePadding: safePadding,
        hasPreview: avoidRect != null || hasFullStage,
      );
      return AnimatedAlign(
        duration: duration,
        curve: AppMotionCurves.smoothOut,
        alignment: narrowDockAtTop
            ? Alignment.topCenter
            : Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            safePadding.top + AppSpacing.md,
            AppSpacing.md,
            safePadding.bottom + AppSpacing.md,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: cardWidth,
              maxHeight: maxNarrowHeight,
            ),
            child: card,
          ),
        ),
      );
    }

    const edgePad = AppSpacing.xl;
    const gap = AppSpacing.lg;
    final minX = safePadding.left + edgePad;
    final maxX = math.max(
      minX,
      viewport.width - safePadding.right - edgePad - cardWidth,
    );
    final safeTop = safePadding.top + edgePad;
    final safeBottom = safePadding.bottom + edgePad;

    double left;
    double topBound = safeTop;
    double bottomBound = safeBottom;
    Alignment verticalAlignment = Alignment.center;

    if (hasFullStage) {
      // 整页预览（如设置页预设面板）时将导览卡优雅停靠右下角，留出左侧导航与右侧正文视野
      left = maxX;
      verticalAlignment = Alignment.bottomCenter;
    } else {
      final focusRect = avoidRect ?? targetRect;
      if (focusRect == null) {
        left = ((viewport.width - cardWidth) / 2).clamp(minX, maxX);
        verticalAlignment = Alignment.center;
      } else {
        final rightSpace =
            viewport.width - safePadding.right - edgePad - focusRect.right;
        final leftSpace = focusRect.left - safePadding.left - edgePad;
        final bottomSpace =
            viewport.height - safePadding.bottom - edgePad - focusRect.bottom;
        final topSpace = focusRect.top - safePadding.top - edgePad;

        if (rightSpace >= cardWidth + gap) {
          left = (focusRect.right + gap).clamp(minX, maxX);
          verticalAlignment = _verticalAlignmentForTarget(focusRect, viewport);
        } else if (leftSpace >= cardWidth + gap) {
          left = (focusRect.left - gap - cardWidth).clamp(minX, maxX);
          verticalAlignment = _verticalAlignmentForTarget(focusRect, viewport);
        } else if (bottomSpace >= 240) {
          left = (focusRect.center.dx - cardWidth / 2).clamp(minX, maxX);
          topBound = math.max(safeTop, focusRect.bottom + gap);
          verticalAlignment = Alignment.topCenter;
        } else if (topSpace >= 240) {
          left = (focusRect.center.dx - cardWidth / 2).clamp(minX, maxX);
          bottomBound = math.max(
            safeBottom,
            viewport.height - focusRect.top + gap,
          );
          verticalAlignment = Alignment.bottomCenter;
        } else {
          left = ((viewport.width - cardWidth) / 2).clamp(minX, maxX);
          verticalAlignment = focusRect.center.dy > viewport.height * 0.5
              ? Alignment.topCenter
              : Alignment.bottomCenter;
        }
      }
    }

    if (viewport.height - topBound - bottomBound < 220) {
      topBound = safeTop;
      bottomBound = safeBottom;
    }

    return AnimatedPositioned(
      duration: duration,
      curve: AppMotionCurves.smoothOut,
      left: left,
      top: topBound,
      bottom: bottomBound,
      width: cardWidth,
      child: AnimatedAlign(
        duration: duration,
        curve: AppMotionCurves.smoothOut,
        alignment: verticalAlignment,
        child: card,
      ),
    );
  }

  Alignment _verticalAlignmentForTarget(Rect targetRect, Size viewport) {
    final ratio = viewport.height <= 0
        ? 0.5
        : targetRect.center.dy / viewport.height;
    if (ratio < 0.34) return Alignment.topCenter;
    if (ratio > 0.66) return Alignment.bottomCenter;
    return Alignment.center;
  }
}

class _AnchoredPreviewPlacement {
  const _AnchoredPreviewPlacement({
    required this.left,
    required this.top,
    required this.width,
    required this.maxHeight,
    required this.verticalAlignment,
    required this.originAlignment,
  });

  final double left;
  final double top;
  final double width;
  final double maxHeight;
  final Alignment verticalAlignment;
  final Alignment originAlignment;

  Rect get rect => Rect.fromLTWH(left, top, width, maxHeight);

  Rect avoidRect(Rect? targetRect) =>
      targetRect == null ? rect : targetRect.expandToInclude(rect);
}

/// 锚定真实浮层预览的入场动效与生产一致外壳（几何用 segmentSnap，透明度用 smoothOut）。
class _StudioTourAnchoredPreviewShell extends StatefulWidget {
  const _StudioTourAnchoredPreviewShell({
    super.key,
    required this.originAlignment,
    required this.hasOwnFrame,
    required this.child,
  });

  final Alignment originAlignment;
  final bool hasOwnFrame;
  final Widget child;

  @override
  State<_StudioTourAnchoredPreviewShell> createState() =>
      _StudioTourAnchoredPreviewShellState();
}

class _StudioTourAnchoredPreviewShellState
    extends State<_StudioTourAnchoredPreviewShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.dropdownOpen,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (AppMotion.shouldReduceMotion(context)) {
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final framed = widget.hasOwnFrame
        ? Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.primary, width: 1.5),
            ),
            child: widget.child,
          )
        : Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                boxShadow: context.shadowElevated,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: colors.primary, width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: widget.child,
            ),
          );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final raw = _controller.value;
        final opacity = AppMotionCurves.smoothOut
            .transform(raw)
            .clamp(0.0, 1.0);
        final geoT = AppMotionCurves.segmentSnap.transform(raw);
        final scale = 0.94 + 0.06 * geoT;
        final dy = (widget.originAlignment.y >= 0 ? 6.0 : -6.0) * (1.0 - geoT);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              alignment: widget.originAlignment,
              child: child,
            ),
          ),
        );
      },
      child: framed,
    );
  }
}

/// 纯展示工作台导览卡片（顶部阶段栏与底部按钮常驻固定，仅中间正文区按需滚动）。
class StudioTourCoachCard extends StatelessWidget {
  const StudioTourCoachCard({
    super.key,
    required this.step,
    this.compact = false,
    required this.previewOpened,
    required this.onPreviewOpenedChanged,
    required this.onPrevious,
    required this.onNext,
    required this.onSkip,
  });

  final StudioTourStep step;
  final bool compact;
  final bool previewOpened;
  final ValueChanged<bool> onPreviewOpenedChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final total = StudioTourStep.values.length;
    final current = step.index + 1;
    final isFirst = step.index == 0;
    final isLast = step.index == total - 1;
    final phaseLabel = step.phase == StudioTourPhase.workspace
        ? l10n.studioTourPhaseWorkspace
        : l10n.studioTourPhaseAssistant;
    final progress = current / total;

    final bodyContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primaryTint,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(step.icon, size: 17, color: colors.primary),
            ),
            const SizedBox(width: AppSpacing.smMd),
            Expanded(
              child: Text(
                step.title(l10n),
                style: TextStyle(
                  fontSize: compact ? 14.5 : 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          step.description(l10n),
          style: TextStyle(
            fontSize: compact ? 12.5 : 13,
            height: 1.5,
            color: colors.textSecondary,
          ),
        ),
        if (step.supportsInteractivePreview)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.smMd),
            child: StudioTourStepControls(
              step: step,
              previewOpened: previewOpened,
              onPreviewOpenedChanged: onPreviewOpenedChanged,
            ),
          ),
      ],
    );

    return AppSoftContainer(
      key: const ValueKey('studio_tour_coach_card'),
      padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.lg),
      radius: AppRadius.xl,
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.panel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBoundedHeight = constraints.hasBoundedHeight;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部固定：阶段胶囊 + 步数 + 跳过
              Row(
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: AppBadge(
                            label: phaseLabel,
                            icon: step.phase == StudioTourPhase.workspace
                                ? Icons.dashboard_outlined
                                : Icons.auto_awesome_outlined,
                            variant: AppBadgeVariant.primary,
                            shape: AppBadgeShape.pill,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        Text(
                          l10n.studioTourStepCounter(current, total),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppActionButton(
                    key: const ValueKey('studio_tour_skip_button'),
                    label: l10n.studioTourSkip,
                    variant: AppActionButtonVariant.ghost,
                    height: 30,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    onPressed: () {
                      AppHaptics.light();
                      onSkip();
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),

              // 顶部细进度条
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: SizedBox(
                  height: AppSpacing.xs,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: colors.mutedBackground),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress,
                        child: ColoredBox(color: colors.primary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // 中间自适应滚动区：有界高度时允许内部滚动，保证底部按钮常驻可见
              if (hasBoundedHeight)
                Flexible(child: SingleChildScrollView(child: bodyContent))
              else
                bodyContent,
              const SizedBox(height: AppSpacing.smMd),

              // 底部固定：安全演示提示 + 上一步 / 下一步
              Text(
                l10n.studioTourPreviewBadge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: colors.textMuted),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  if (!isFirst)
                    AppActionButton(
                      key: const ValueKey('studio_tour_prev_button'),
                      label: l10n.studioTourBack,
                      icon: Icons.arrow_back_rounded,
                      variant: AppActionButtonVariant.ghost,
                      height: compact ? 34 : 36,
                      onPressed: () {
                        AppHaptics.selection();
                        onPrevious();
                      },
                    ),
                  const Spacer(),
                  AppActionButton(
                    key: const ValueKey('studio_tour_next_button'),
                    label: isLast ? l10n.studioTourFinish : l10n.studioTourNext,
                    icon: isLast
                        ? Icons.check_rounded
                        : Icons.arrow_forward_rounded,
                    variant: AppActionButtonVariant.primary,
                    height: compact ? 34 : 36,
                    stableLabels: <String>[
                      l10n.studioTourNext,
                      l10n.studioTourFinish,
                    ],
                    onPressed: () {
                      AppHaptics.selection();
                      onNext();
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SpotlightMaskPainter extends CustomPainter {
  const _SpotlightMaskPainter({
    required this.holeRect,
    required this.maskColor,
    required this.ringColor,
    required this.radius,
    this.pulseProgress,
  });

  final Rect? holeRect;
  final Color maskColor;
  final Color ringColor;
  final double radius;
  final double? pulseProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final maskPaint = Paint()..color = maskColor;
    final hole = holeRect;
    if (hole == null || hole.isEmpty) {
      canvas.drawRect(full, maskPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(hole, Radius.circular(radius));
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(full)
      ..addRRect(rrect);
    canvas.drawPath(path, maskPaint);

    // 入口态脉冲外环：直观提示「点击这个入口」，展开后自动消隐
    final pulse = pulseProgress;
    if (pulse != null) {
      final eased = AppMotionCurves.smoothOut.transform(pulse);
      final expand = 2.0 + 10.0 * eased;
      final pulseAlpha = ((1.0 - eased) * 0.55).clamp(0.0, 1.0);
      if (pulseAlpha > 0.01) {
        final pulseRect = RRect.fromRectAndRadius(
          hole.inflate(expand),
          Radius.circular(radius + expand * 0.45),
        );
        final pulsePaint = Paint()
          ..color = ringColor.withValues(alpha: pulseAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;
        canvas.drawRRect(pulseRect, pulsePaint);
      }
    }

    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRRect(rrect, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightMaskPainter oldDelegate) =>
      oldDelegate.holeRect != holeRect ||
      oldDelegate.maskColor != maskColor ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.radius != radius ||
      oldDelegate.pulseProgress != pulseProgress;
}

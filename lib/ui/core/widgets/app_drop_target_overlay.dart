import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 统一全屏/全区域拖拽吸附覆层指示器 (AppDropTargetOverlay, `07-panel-reveal`)
///
/// 代码证据出处：
/// - `freeform_annotation_board.dart:413-468` (画板外部/内部图片拖入高亮指示器)
/// - `image_canvas_card.dart:190-234` (主画布图片文件拖入高亮指示器)
///
/// 核心职责：
/// 极简参数化驱动组件 `(isDragging, icon, title, subtitle)`，拖入悬停时以平滑淡入 +
/// `0.97 -> 1.0` 缩放揭示，离开时平滑收起，并安全适配系统减弱动画设置。
class AppDropTargetOverlay extends StatefulWidget {
  /// 是否正处于拖拽悬停吸附态
  final bool isDragging;

  /// 居中提示卡片的图标，默认 [Icons.file_download_outlined]
  final IconData icon;

  /// 主标题提示文案，默认 '松开鼠标导入图片'
  final String? title;

  /// 副标题辅助文案 (可选，如 '自动识别生成元数据')
  final String? subtitle;

  /// 自定义外层背景色 (覆盖预设 10% 主题主色)
  final Color? backgroundColor;

  /// 自定义外层高亮边框色 (覆盖预设主题主色)
  final Color? borderColor;

  /// 边框粗细，默认 3.0
  final double borderWidth;

  /// 自定义圆角 (可选，默认直角贴合画布边缘；列表/卡片区域可传 AppRadius.lg)
  final BorderRadius? borderRadius;

  /// 可选外边距
  final EdgeInsetsGeometry? margin;

  /// 是否自动包裹为 [Positioned.fill] (放置在 Stack 顶层时非常方便)，默认 true
  final bool usePositionedFill;

  const AppDropTargetOverlay({
    super.key,
    required this.isDragging,
    this.icon = Icons.file_download_outlined,
    this.title,
    this.subtitle,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 3.0,
    this.borderRadius,
    this.margin,
    this.usePositionedFill = true,
  });

  @override
  State<AppDropTargetOverlay> createState() => _AppDropTargetOverlayState();
}

class _AppDropTargetOverlayState extends State<AppDropTargetOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late final Animation<double> _scaleAnimation;
  bool _reduceMotion = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _visible = widget.isDragging;
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      reverseDuration: AppMotionDurations.quick,
      value: widget.isDragging ? 1.0 : 0.0,
    )..addStatusListener(_handleStatusChanged);
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOut.flipped,
    );
    _scaleAnimation = Tween<double>(
      begin: AppMotionScales.dropdown,
      end: 1.0,
    ).animate(_curved);
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.isDragging && _visible) {
      setState(() => _visible = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = widget.isDragging ? 1.0 : 0.0;
      _visible = widget.isDragging;
    }
  }

  @override
  void didUpdateWidget(covariant AppDropTargetOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDragging != widget.isDragging) {
      if (_reduceMotion) {
        _controller.value = widget.isDragging ? 1.0 : 0.0;
        _visible = widget.isDragging;
      } else if (widget.isDragging) {
        _visible = true;
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible && !widget.isDragging) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final effectiveBg =
        widget.backgroundColor ??
        colors.primary.withValues(alpha: AppOpacity.tintSubtle);
    final effectiveBorder = widget.borderColor ?? colors.primary;

    final card = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: context.flatFallbackBorder,
          boxShadow: context.shadowElevated,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.icon, size: 22, color: effectiveBorder),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title ??
                        context.maybeL10n?.commonDropImage ??
                        '松开鼠标导入图片',
                    softWrap: true,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (widget.subtitle != null &&
                      widget.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      widget.subtitle!,
                      softWrap: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: widget.borderRadius,
        border: Border.all(color: effectiveBorder, width: widget.borderWidth),
      ),
      child: Center(
        child: ScaleTransition(scale: _scaleAnimation, child: card),
      ),
    );

    if (widget.margin != null) {
      surface = Padding(padding: widget.margin!, child: surface);
    }

    final Widget overlay = IgnorePointer(
      child: FadeTransition(opacity: _curved, child: surface),
    );

    if (widget.usePositionedFill) {
      return Positioned.fill(child: overlay);
    }

    return overlay;
  }
}

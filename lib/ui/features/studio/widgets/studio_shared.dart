import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

/// 角色性别业务身份色 (跨主题恒定的粉/蓝/紫，非主题语义色)
Color characterGenderColor(NaiCharacterGender gender) => switch (gender) {
  NaiCharacterGender.female => AppChromeColors.genderFemale,
  NaiCharacterGender.male => AppChromeColors.genderMale,
  NaiCharacterGender.other => AppChromeColors.genderOther,
};

/// 侧边栏页面标题与可选副标题 (参数设置 / 提示词管理页首复用)
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;

  const PageHeader({super.key, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// 参数小节标题 (模型 / Seed / Sampler 等)
class SectionHeader extends StatelessWidget {
  final String title;

  const SectionHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: context.colors.textPrimary,
      ),
    );
  }
}

/// 轻量"清空"文字按钮 (提示词输入框右上角复用)
class ClearTextLink extends StatelessWidget {
  final VoidCallback onTap;

  const ClearTextLink({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.micro,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      hoverColor: colors.mutedBackground.withValues(alpha: 0.7),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      semanticLabel: context.l10n.clear,
      semanticButton: true,
      child: Text(
        context.l10n.clear,
        style: TextStyle(fontSize: 11, color: colors.textMuted),
      ),
    );
  }
}

/// 桌面端主工作台无框阴影主面板壳：
/// 统一主界面三栏卡片（工作台、画布、AI 对话）、批注历史条与词库主面板的
/// 无边框表面 + L3 主面板柔和阴影 (`context.shadowPanel`)；
/// 用户关闭阴影（纯扁平模式）时通过 `foregroundDecoration` 回落 1px 极细边界，
/// 避免内边距变化引发抖动，并复用 `ClipRRect` 与透明 `Material`。
class StudioWorkspacePanel extends StatelessWidget {
  final Widget child;
  final Color? color;
  final double radius;
  final bool roundLeft;
  final bool roundRight;

  const StudioWorkspacePanel({
    super.key,
    required this.child,
    this.color,
    this.radius = AppRadius.lg,
    this.roundLeft = true,
    this.roundRight = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bgColor = color ?? colors.cardBackground;
    final leftRadius = roundLeft ? Radius.circular(radius) : Radius.zero;
    final rightRadius = roundRight ? Radius.circular(radius) : Radius.zero;
    final borderRadius = BorderRadius.horizontal(
      left: leftRadius,
      right: rightRadius,
    );
    final flatBorderColor = context.flatFallbackBorderColor;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: borderRadius,
        boxShadow: context.shadowPanel,
      ),
      foregroundDecoration: flatBorderColor == null
          ? null
          : (roundLeft && roundRight
                ? BoxDecoration(
                    borderRadius: borderRadius,
                    border: Border.all(color: flatBorderColor),
                  )
                : ShapeDecoration(
                    shape: StudioPanelShapeBorder(
                      outerSide: BorderSide(color: flatBorderColor),
                      radius: radius,
                      roundLeft: roundLeft,
                      roundRight: roundRight,
                    ),
                  )),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// 侧栏与主卡片无缝拼接专用的圆角边框形状：
/// 支持仅左端圆角（供 [StudioSidebar] 与右侧卡片紧贴）或仅右端圆角（供 [ParameterCard]、
/// [PromptLibraryView] 与左侧边栏无缝衔接），并在需要时在右侧接缝绘制 1px 细分割线，
/// 避免直接给非均匀 `Border` 传 `borderRadius` 触发 Flutter 断言错误。
class StudioPanelShapeBorder extends ShapeBorder {
  final BorderSide outerSide;
  final BorderSide? rightDividerSide;
  final double radius;
  final bool roundLeft;
  final bool roundRight;

  const StudioPanelShapeBorder({
    required this.outerSide,
    this.rightDividerSide,
    this.radius = AppRadius.lg,
    this.roundLeft = true,
    this.roundRight = true,
  });

  double get _w => outerSide.width;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.fromLTRB(
    roundLeft ? _w : 0.0,
    _w,
    roundRight ? _w : (rightDividerSide?.width ?? 0.0),
    _w,
  );

  @override
  ShapeBorder scale(double t) => StudioPanelShapeBorder(
    outerSide: outerSide.scale(t),
    rightDividerSide: rightDividerSide?.scale(t),
    radius: radius * t,
    roundLeft: roundLeft,
    roundRight: roundRight,
  );

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final leftRadius = roundLeft ? Radius.circular(radius) : Radius.zero;
    final rightRadius = roundRight ? Radius.circular(radius) : Radius.zero;
    return Path()..addRRect(
      RRect.fromRectAndCorners(
        rect,
        topLeft: leftRadius,
        bottomLeft: leftRadius,
        topRight: rightRadius,
        bottomRight: rightRadius,
      ),
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
    final inner = dimensions.resolve(textDirection).deflateRect(rect);
    final innerRadius = (radius - _w).clamp(0.0, radius);
    final leftRadius = roundLeft ? Radius.circular(innerRadius) : Radius.zero;
    final rightRadius = roundRight ? Radius.circular(innerRadius) : Radius.zero;
    return Path()..addRRect(
      RRect.fromRectAndCorners(
        inner,
        topLeft: leftRadius,
        bottomLeft: leftRadius,
        topRight: rightRadius,
        bottomRight: rightRadius,
      ),
    );
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (outerSide.style == BorderStyle.none || rect.isEmpty) return;

    final half = _w / 2;
    final strokeRadius = (radius - half).clamp(0.0, radius);
    final paint = outerSide.toPaint()..style = PaintingStyle.stroke;

    if (roundLeft && roundRight) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.deflate(half),
          Radius.circular(strokeRadius),
        ),
        paint,
      );
      return;
    }

    final path = Path();
    if (roundLeft) {
      // 上边从右端接缝向左绘制到左圆角 -> 左边 -> 下边回右端接缝
      path
        ..moveTo(rect.right, rect.top + half)
        ..lineTo(rect.left + radius, rect.top + half)
        ..arcToPoint(
          Offset(rect.left + half, rect.top + radius),
          radius: Radius.circular(strokeRadius),
          clockwise: false,
        )
        ..lineTo(rect.left + half, rect.bottom - radius)
        ..arcToPoint(
          Offset(rect.left + radius, rect.bottom - half),
          radius: Radius.circular(strokeRadius),
          clockwise: false,
        )
        ..lineTo(rect.right, rect.bottom - half);
    } else if (roundRight) {
      // 上边从左端接缝向右绘制到右圆角 -> 右边 -> 下边回左端接缝
      path
        ..moveTo(rect.left, rect.top + half)
        ..lineTo(rect.right - radius, rect.top + half)
        ..arcToPoint(
          Offset(rect.right - half, rect.top + radius),
          radius: Radius.circular(strokeRadius),
          clockwise: true,
        )
        ..lineTo(rect.right - half, rect.bottom - radius)
        ..arcToPoint(
          Offset(rect.right - radius, rect.bottom - half),
          radius: Radius.circular(strokeRadius),
          clockwise: true,
        )
        ..lineTo(rect.left, rect.bottom - half);
    } else {
      path
        ..moveTo(rect.left, rect.top + half)
        ..lineTo(rect.right, rect.top + half)
        ..moveTo(rect.left, rect.bottom - half)
        ..lineTo(rect.right, rect.bottom - half);
    }
    canvas.drawPath(path, paint);

    final divider = rightDividerSide;
    if (!roundRight && divider != null && divider.style != BorderStyle.none) {
      final dividerX = rect.right - divider.width / 2;
      canvas.drawLine(
        Offset(dividerX, rect.top + _w),
        Offset(dividerX, rect.bottom - _w),
        divider.toPaint(),
      );
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StudioPanelShapeBorder &&
        other.outerSide == outerSide &&
        other.rightDividerSide == rightDividerSide &&
        other.radius == radius &&
        other.roundLeft == roundLeft &&
        other.roundRight == roundRight;
  }

  @override
  int get hashCode =>
      Object.hash(outerSide, rightDividerSide, radius, roundLeft, roundRight);
}

/// 将标签按逗号规范追加到提示词末尾 (提示词编辑器与画板快捷标签库共用)
String appendTagToPromptText(String current, String tag) {
  final trimmed = current.trim();
  if (trimmed.isEmpty) return tag;
  return trimmed.endsWith(',') ? '$trimmed $tag' : '$trimmed, $tag';
}

/// 统一生成操作按钮文案 (GenerateDock 与画板快捷生成按钮共用)
String resolveGenerateActionLabel(
  BuildContext context, {
  required bool isGenerating,
  required int currentStep,
  required int totalSteps,
  required int estimatedCost,
  bool compact = false,
  bool forSemantics = false,
}) {
  final l10n = context.l10n;
  final useShortLabel = compact && !forSemantics;
  if (isGenerating) {
    if (totalSteps > 0 && currentStep > 0) {
      return useShortLabel
          ? '$currentStep/$totalSteps'
          : l10n.dockAbortWithSteps(currentStep, totalSteps);
    }
    return useShortLabel ? l10n.canvasQuickAbort : l10n.abortGeneration;
  }
  return switch (estimatedCost) {
    0 => useShortLabel ? l10n.canvasQuickGenerate : l10n.generateImage,
    < 0 => forSemantics ? l10n.dockGenerateNeedPoints : l10n.inpaintPointsShort,
    _ when forSemantics => l10n.dockGenerateWithCost(estimatedCost),
    _ => useShortLabel ? '$estimatedCost' : l10n.dockAnlasAmount(estimatedCost),
  };
}

/// 统一生成操作按钮主色 (GenerateDock 与画板快捷生成按钮共用)
Color resolveGenerateActionColor(
  BuildContext context, {
  required bool isGenerating,
  required int estimatedCost,
}) {
  final colors = context.colors;
  if (isGenerating) return colors.error;
  if (estimatedCost != 0) return colors.warning;
  return colors.primary;
}

/// 侧栏与移动端底栏共用的弹入式状态提示点 (`03-notification-badge`)
class StudioBadgePopDot extends StatefulWidget {
  final Color? color;

  const StudioBadgePopDot({super.key, this.color});

  @override
  State<StudioBadgePopDot> createState() => _StudioBadgePopDotState();
}

class _StudioBadgePopDotState extends State<StudioBadgePopDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.verySlow,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = 1.0;
      _initialized = true;
    } else if (!_initialized) {
      _initialized = true;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: widget.color ?? colors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: colors.cardBackground, width: 1),
      ),
    );
    if (_reduceMotion) return dot;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final v = _controller.value;
        if (v >= 1.0) return child!;
        final slideT = AppMotionCurves.smoothOut
            .transform((v / 0.52).clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
        final popT = AppMotionCurves.bounce.transform(v);
        final fadeT = AppMotionCurves.smoothOut
            .transform((v / 0.80).clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
        return Opacity(
          opacity: fadeT,
          child: Transform.translate(
            offset: Offset(-4.0 * (1.0 - slideT), 6.0 * (1.0 - slideT)),
            child: Transform.scale(scale: popT, child: child),
          ),
        );
      },
      child: dot,
    );
  }
}

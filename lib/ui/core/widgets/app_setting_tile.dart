import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';

/// 标记子树处于 [AppSettingGroup] 分组大容器内：
/// 子级 [AppSettingTile] 自动去除独立外边距与独立卡底，改为无缝内嵌行与悬停浮起态。
class _AppSettingGroupScope extends InheritedWidget {
  const _AppSettingGroupScope({required super.child});

  static bool isGrouped(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppSettingGroupScope>() !=
      null;

  @override
  bool updateShouldNotify(covariant _AppSettingGroupScope oldWidget) => false;
}

/// 统一设置分页分组大容器：顶部轻量分组标题（+ 可选尾部操作）+ 柔和圆角浅底容器，
/// 将同组 [AppSettingTile] 收拢在一张无框大卡内，彻底取代逐行漂浮小方块。
class AppSettingGroup extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final double radius;
  final Color? backgroundColor;

  const AppSettingGroup({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.padding = const EdgeInsets.all(AppSpacing.sm),
    this.spacing = AppSpacing.xs,
    this.radius = AppRadius.lg,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || trailing != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final titleWidget = title != null
                    ? ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth,
                        ),
                        child: Text(
                          title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                      )
                    : null;
                if (titleWidget != null && trailing != null) {
                  return Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [titleWidget, trailing!],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (titleWidget != null)
                      Expanded(child: titleWidget)
                    else
                      const Spacer(),
                    ?trailing,
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Container(
          padding: padding,
          decoration: BoxDecoration(
            color: backgroundColor ?? colors.elevatedBackground,
            borderRadius: BorderRadius.circular(radius),
            border: context.surfaceBorder,
            boxShadow: context.shadowSurface,
          ),
          child: AppSurfaceToneScope(
            tone:
                (backgroundColor ?? colors.elevatedBackground) ==
                    colors.elevatedBackground
                ? AppSurfaceTone.elevated
                : AppSurfaceTone.card,
            child: _AppSettingGroupScope(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0 && spacing > 0) SizedBox(height: spacing),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 统一设置项/开关卡片组件 (用于设置弹窗与参数高级选项)
///
/// 统一设置项卡片，支持开关、按钮、自定义尾部控件
/// 以及下方可折叠/常驻扩展内容。
class AppSettingTile extends StatefulWidget {
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? control;
  final Widget? bottomChild;
  final EdgeInsets? padding;

  /// 外边距 (默认仅底部留 AppSpacing.sm 间距)
  final EdgeInsets? margin;

  /// 整行点击回调 (设置后整行可点击，光标变手型；开关行用于整行切换)
  final VoidCallback? onTap;

  /// 是否为开关类型项 (开关始终保持横向紧凑 Row 排版，不受窄屏断点折行影响)
  final bool isSwitch;

  /// 强制标题与右侧控件保持同行排布（适用于 2×/4× 等紧凑分段控件，避免在双栏窄卡中被误折行）
  final bool keepInline;

  /// 可选开关语义状态（由 [AppSettingTile.switchTile] 透传，避免与内部控件 onTap 语义冲突）
  final bool? semanticToggled;

  const AppSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.control,
    this.bottomChild,
    this.padding,
    this.margin,
    this.onTap,
    this.isSwitch = false,
    this.keepInline = false,
    this.semanticToggled,
  });

  /// Switch 开关便捷工厂 (整行可点击切换，内部使用 [AppSwitch] 弹簧开关)
  factory AppSettingTile.switchTile({
    Key? key,
    required String title,
    String? subtitle,
    Color? subtitleColor,
    required bool value,
    required ValueChanged<bool>? onChanged,
    Widget? bottomChild,
    EdgeInsets? margin,
  }) {
    return AppSettingTile(
      key: key,
      title: title,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      bottomChild: bottomChild,
      margin: margin,
      isSwitch: true,
      semanticToggled: value,
      onTap: onChanged == null ? null : () => onChanged(!value),
      control: ExcludeSemantics(
        child: AppSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: title,
          canRequestFocus: false,
        ),
      ),
    );
  }

  @override
  State<AppSettingTile> createState() => _AppSettingTileState();
}

class _AppSettingTileState extends State<AppSettingTile> {
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant AppSettingTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _hovered) {
      _hovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final interactive = widget.onTap != null;

    final inGroup = _AppSettingGroupScope.isGrouped(context);
    final isSwitchRow =
        widget.isSwitch ||
        widget.control is Switch ||
        widget.control is AppSwitch;
    final resolvedMargin =
        widget.margin ??
        (inGroup
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: AppSpacing.sm));
    final resolvedPadding =
        widget.padding ??
        (inGroup
            ? const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              )
            : const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ));
    final resolvedRadius = inGroup ? AppRadius.md : AppRadius.lg;
    final resolvedBg = inGroup
        ? ((interactive && _hovered) ? context.groupedRowHoverColor : null)
        : ((interactive && _hovered)
              ? context.tintSurface(
                  colors.mutedBackground,
                  alpha: AppOpacity.mutedHoverStrong,
                  surface: colors.elevatedBackground,
                )
              : colors.elevatedBackground);

    final Widget body = LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 420;

        final titleColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(
                widget.subtitle!,
                style: TextStyle(
                  fontSize: 12,
                  color: widget.subtitleColor ?? colors.textSecondary,
                ),
              ),
            ],
          ],
        );

        final control = widget.control;
        final inlineMaxControlWidth = constraints.hasBoundedWidth
            ? math.max(
                0.0,
                math.min(
                  constraints.maxWidth - AppSpacing.md,
                  constraints.maxWidth * 0.65,
                ),
              )
            : double.infinity;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (control == null)
              titleColumn
            else if (isNarrow && !isSwitchRow && !widget.keepInline) ...[
              titleColumn,
              const SizedBox(height: AppSpacing.sm),
              AppFormStackedScope(child: control),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titleColumn),
                  const SizedBox(width: AppSpacing.md),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: inlineMaxControlWidth,
                    ),
                    child: control,
                  ),
                ],
              ),
            if (widget.bottomChild != null) ...[
              const SizedBox(height: AppSpacing.sm),
              widget.bottomChild!,
            ],
          ],
        );
      },
    );

    // 瞬时切换悬停背景（与 AppNavTile / AppTactileSurface 一致），
    // 避免鼠标扫过列表时出现透明底与阴影交叉插值的灰闪现象
    final Widget card = Container(
      padding: resolvedPadding,
      decoration: BoxDecoration(
        color: resolvedBg,
        borderRadius: BorderRadius.circular(resolvedRadius),
        border: inGroup ? null : context.surfaceBorder,
        boxShadow: inGroup ? null : context.shadowSurface,
      ),
      child: inGroup
          ? body
          : AppSurfaceToneScope(tone: AppSurfaceTone.elevated, child: body),
    );

    // 整行可点击 (如开关行整行切换)；控件自身命中时由内部手势与 AppTactilePressable 优先接管，
    // 不会与外层点击形成双下沉或双触发
    Widget result = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        maxTiltDeg: 0.0,
        hapticTier: AppHapticTier.selection,
        enabled: interactive,
        focusBorderRadius: BorderRadius.circular(resolvedRadius),
        semanticToggled: interactive ? widget.semanticToggled : null,
        onTap: widget.onTap,
        child: card,
      ),
    );

    if (resolvedMargin != EdgeInsets.zero) {
      result = Padding(padding: resolvedMargin, child: result);
    }

    if (isSwitchRow) {
      result = MergeSemantics(child: result);
    }

    return result;
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 统一模态对话框外壳 (Dialog Scaffold)
///
/// 具备：
/// 1. 统一的 Notion 质感外框、圆角、背景与亮暗自适应阴影；
/// 2. 顶部标准标题栏 (标题 + 可选副标题 + 关闭按钮)；
/// 3. ESC 快捷键自动捕获与退出——**内部输入框聚焦时首次 ESC 只退焦**，
///    不直接关弹窗丢数据 (第二次 ESC 才关闭)；
/// 4. 可选双栏布局 ([sidebar] 槽位，左侧贯穿导航/海报区，默认 200 宽)；
/// 5. 可选底部操作栏 (取消 / 确定 / 自定义操作)。
class AppDialogScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final double width;
  final double? height;
  final double? maxHeight;
  final List<Widget>? actions;
  final VoidCallback? onClose;
  final bool barrierDismissible;

  /// 左侧双栏槽位 (如设置弹窗的贯穿导航、编辑弹窗的海报区)
  final Widget? sidebar;

  /// 左侧双栏槽位宽度 (默认 200，对齐设置弹窗侧栏规格)
  final double sidebarWidth;

  /// 是否采用 Notion 极简一体无分割线样式 (参考 MetadataReaderDialog)：
  /// 去除顶栏/底栏分割线与底栏异色条，视觉更轻盈低噪。
  final bool minimalChrome;

  /// 底部操作栏左侧附加槽位 (如删除模型、复制源码等次级动作)
  final Widget? footerLeading;

  /// 外框圆角半径，默认 [AppRadius.xl] (16px，对齐设置页与云同步弹窗风格)
  final double radius;

  /// 弹窗整体底色 (未传时默认使用 [AppColorsExtension.cardBackground])
  final Color? surfaceColor;

  /// 是否使用自定义内容体模式 (不渲染默认标题栏与操作栏，仅复用安全区尺寸、ESC 守卫与卡片外框)
  final bool _isCustomBody;

  /// 桌面端水平/垂直外边距 (仅自定义外框微调使用)
  final double horizontalMarginDesktop;
  final double verticalMarginDesktop;

  /// 最小可用高度兜底
  final double minAvailHeight;

  /// ESC 键是否在内部文本框聚焦时先退焦 (默认 true，双段 ESC；设为 false 时首次 ESC 直接关闭)
  final bool unfocusOnEscape;

  /// 外层 ESC 守卫节点是否自动获取焦点 (默认 true；当内部按钮/输入框需要 autofocus 时传 false)
  final bool autofocus;

  const AppDialogScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    this.width = 680.0,
    this.height,
    this.maxHeight = 720.0,
    this.actions,
    this.onClose,
    this.barrierDismissible = true,
    this.sidebar,
    this.sidebarWidth = 200.0,
    this.minimalChrome = true,
    this.footerLeading,
    this.radius = AppRadius.xl,
    this.surfaceColor,
    this.horizontalMarginDesktop = 48.0,
    this.verticalMarginDesktop = 48.0,
    this.minAvailHeight = 180.0,
    this.unfocusOnEscape = true,
    this.autofocus = true,
  }) : _isCustomBody = false;

  /// 纯外框模式：复用安全区尺寸、PopScope、ESC 焦点守卫、Material 与卡片装饰，
  /// 由调用方完全掌控内部双栏/自定义布局。
  const AppDialogScaffold.customBody({
    super.key,
    required this.body,
    this.width = 680.0,
    this.height,
    this.maxHeight,
    this.onClose,
    this.barrierDismissible = true,
    this.radius = AppRadius.xl,
    this.surfaceColor,
    this.horizontalMarginDesktop = 48.0,
    this.verticalMarginDesktop = 48.0,
    this.minAvailHeight = 200.0,
    this.unfocusOnEscape = true,
    this.autofocus = true,
  }) : title = '',
       subtitle = null,
       actions = null,
       sidebar = null,
       sidebarWidth = 200.0,
       minimalChrome = true,
       footerLeading = null,
       _isCustomBody = true;

  /// 唤起居中弹窗便捷静态方法 (`06-modal` 动效)
  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    return showAppModalDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: AppChromeColors.modalBarrier,
      builder: builder,
    );
  }

  /// 过滤掉旧调用方手动塞入的水平间隔占位 [SizedBox]，统一由操作栏 [Wrap.spacing] 控制间距，
  /// 防止窄屏折行时行首/行尾残留空白占位导致对齐错位。
  static List<Widget> _normalizeActions(List<Widget> raw) {
    return [
      for (final item in raw)
        if (item is! SizedBox || item.child != null || item.height != null)
          item,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final screenSize = MediaQuery.sizeOf(context);
    final mediaPadding = MediaQuery.paddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final horizontalMargin = screenSize.width < 600
        ? 24.0
        : horizontalMarginDesktop;
    final verticalMargin = screenSize.height < 600
        ? 24.0
        : verticalMarginDesktop;
    // 外层路由已含 SafeArea，计算弹窗可用宽高时需同步扣除安全区与软键盘高度，
    // 防止刘海屏、底部手势条或横屏弹键盘时发生垂直溢出。
    final safeBottomInset = math.max(mediaPadding.bottom, viewInsets.bottom);
    final availWidth = math.max(
      240.0,
      screenSize.width - mediaPadding.horizontal - horizontalMargin,
    );
    final availHeight = math.max(
      minAvailHeight,
      screenSize.height - mediaPadding.top - safeBottomInset - verticalMargin,
    );
    final effectiveMaxHeight = maxHeight != null
        ? math.min(maxHeight!, availHeight)
        : availHeight;
    final effectiveHeight = height != null
        ? math.min(height!, effectiveMaxHeight)
        : null;
    final VoidCallback? effectiveClose =
        onClose ??
        (barrierDismissible ? () => Navigator.of(context).pop() : null);
    final resolvedSurface = surfaceColor ?? colors.cardBackground;
    final normalizedActions = actions == null
        ? null
        : _normalizeActions(actions!);
    final isNarrowSidebar = sidebar != null && availWidth < 560;

    return PopScope(
      canPop: barrierDismissible,
      child: Focus(
        autofocus: autofocus,
        onKeyEvent: (node, event) {
          if (event.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          // 长按 ESC 的重复事件同样消费，防止穿透到外层快捷键层
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          // 内部输入框正持有焦点时，首次 ESC 只退焦不关弹窗，避免丢数据
          // (聚焦时 primaryFocus 的 context.widget 是 Focus，
          //  需沿祖先链找 EditableTextState 判定)
          if (unfocusOnEscape) {
            final primary = FocusManager.instance.primaryFocus;
            final primaryContext = primary?.context;
            final bool editingText =
                primaryContext?.findAncestorStateOfType<EditableTextState>() !=
                null;
            if (editingText) {
              node.requestFocus();
              return KeyEventResult.handled;
            }
          }
          if (effectiveClose != null) {
            effectiveClose();
          }
          return KeyEventResult.handled;
        },
        child: Padding(
          padding: EdgeInsets.only(bottom: viewInsets.bottom),
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: width,
                height: effectiveHeight,
                constraints: BoxConstraints(
                  maxWidth: availWidth,
                  maxHeight: effectiveMaxHeight,
                ),
                decoration: BoxDecoration(
                  color: resolvedSurface,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: colors.borderDefault),
                  boxShadow: context.shadowDialog,
                ),
                clipBehavior: Clip.antiAlias,
                child: _isCustomBody
                    ? body
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 顶部标题栏
                          Container(
                            padding: minimalChrome
                                ? const EdgeInsets.fromLTRB(
                                    22,
                                    18,
                                    AppSpacing.lg,
                                    AppSpacing.sm,
                                  )
                                : const EdgeInsets.fromLTRB(
                                    AppSpacing.xl,
                                    AppSpacing.lg,
                                    AppSpacing.lg,
                                    AppSpacing.md,
                                  ),
                            decoration: BoxDecoration(
                              color: resolvedSurface,
                              border: minimalChrome
                                  ? null
                                  : Border(
                                      bottom: BorderSide(
                                        color: colors.borderDefault,
                                      ),
                                    ),
                            ),
                            child: Row(
                              crossAxisAlignment: minimalChrome
                                  ? CrossAxisAlignment.start
                                  : CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      if (subtitle != null &&
                                          subtitle!.isNotEmpty) ...[
                                        const SizedBox(height: AppSpacing.xxs),
                                        Text(
                                          subtitle!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: minimalChrome
                                                ? colors.textMuted
                                                : colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                AppIconButton(
                                  icon: Icons.close_rounded,
                                  size: 28,
                                  iconSize: 17,
                                  variant: AppIconButtonVariant.ghost,
                                  tooltip: context.maybeL10n?.close,
                                  onPressed: effectiveClose,
                                ),
                              ],
                            ),
                          ),

                          // 内容主体 (可选双栏: 宽屏左 sidebar 贯穿 + 右 body，窄屏自动退化为上下堆叠)
                          Flexible(
                            fit: effectiveHeight != null || sidebar != null
                                ? FlexFit.tight
                                : FlexFit.loose,
                            child: sidebar == null
                                ? body
                                : isNarrowSidebar
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        constraints: const BoxConstraints(
                                          maxHeight: 160,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.elevatedBackground,
                                          border: Border(
                                            bottom: BorderSide(
                                              color: colors.borderDefault,
                                            ),
                                          ),
                                        ),
                                        child: AppSurfaceToneScope(
                                          tone: AppSurfaceTone.elevated,
                                          child: sidebar!,
                                        ),
                                      ),
                                      Expanded(child: body),
                                    ],
                                  )
                                : Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        width: sidebarWidth,
                                        decoration: BoxDecoration(
                                          color: colors.elevatedBackground,
                                          border: Border(
                                            right: BorderSide(
                                              color: colors.borderDefault,
                                            ),
                                          ),
                                        ),
                                        child: AppSurfaceToneScope(
                                          tone: AppSurfaceTone.elevated,
                                          child: sidebar!,
                                        ),
                                      ),
                                      Expanded(child: body),
                                    ],
                                  ),
                          ),

                          // 可选底部操作栏
                          if (normalizedActions != null &&
                              normalizedActions.isNotEmpty)
                            Container(
                              padding: minimalChrome
                                  ? EdgeInsets.fromLTRB(
                                      availWidth < 400 ? 16 : 22,
                                      AppSpacing.smMd,
                                      availWidth < 400 ? 16 : 22,
                                      18,
                                    )
                                  : const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.xl,
                                      vertical: AppSpacing.md,
                                    ),
                              decoration: BoxDecoration(
                                color: minimalChrome
                                    ? resolvedSurface
                                    : colors.elevatedBackground,
                                border: minimalChrome
                                    ? null
                                    : Border(
                                        top: BorderSide(
                                          color: colors.borderDefault,
                                        ),
                                      ),
                              ),
                              child: minimalChrome
                                  ? SizedBox(
                                      width: double.infinity,
                                      child: Wrap(
                                        alignment: footerLeading != null
                                            ? WrapAlignment.spaceBetween
                                            : WrapAlignment.end,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: AppSpacing.md,
                                        runSpacing: AppSpacing.sm,
                                        children: [
                                          if (footerLeading != null)
                                            footerLeading is Flexible
                                                ? (footerLeading! as Flexible)
                                                      .child
                                                : footerLeading!,
                                          Wrap(
                                            alignment: WrapAlignment.end,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: AppSpacing.sm,
                                            runSpacing: AppSpacing.sm,
                                            children: normalizedActions,
                                          ),
                                        ],
                                      ),
                                    )
                                  : AppSurfaceToneScope(
                                      tone: AppSurfaceTone.elevated,
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: Wrap(
                                          alignment: footerLeading != null
                                              ? WrapAlignment.spaceBetween
                                              : WrapAlignment.end,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: AppSpacing.md,
                                          runSpacing: AppSpacing.sm,
                                          children: [
                                            if (footerLeading != null)
                                              footerLeading is Flexible
                                                  ? (footerLeading! as Flexible)
                                                        .child
                                                  : footerLeading!,
                                            Wrap(
                                              alignment: WrapAlignment.end,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              spacing: AppSpacing.sm,
                                              runSpacing: AppSpacing.sm,
                                              children: normalizedActions,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

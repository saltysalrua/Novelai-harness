import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';

/// 通用双栏媒体预览模态弹窗外壳
///
/// 复用 [AppDialogScaffold.customBody] 的安全区尺寸计算、ESC 守卫、`PopScope` 与卡片外框，
/// 统一 `< 720` 窄屏退化断点与 `9:11` 桌面端左右分栏布局。
class AppSplitPreviewDialog extends StatelessWidget {
  final double width;
  final double? height;
  final double? maxHeight;
  final bool barrierDismissible;
  final VoidCallback? onClose;
  final bool unfocusOnEscape;
  final double radius;
  final Color? surfaceColor;
  final double horizontalMarginDesktop;
  final double verticalMarginDesktop;
  final double narrowBreakpoint;

  /// 是否展示媒体预览栏；为 false 时直接渲染 [singlePaneBuilder]
  final bool hasPreview;

  /// 无预览图时的单栏内容构建器
  final WidgetBuilder? singlePaneBuilder;

  /// 窄屏 (`maxWidth < narrowBreakpoint`) 时的堆叠内容构建器
  final Widget Function(BuildContext context, BoxConstraints constraints)
  narrowBuilder;

  /// 桌面端左侧媒体预览栏 (flex: 9)
  final Widget previewPane;

  /// 桌面端右侧详情/表单栏 (flex: 11)
  final Widget detailPane;

  const AppSplitPreviewDialog({
    super.key,
    required this.width,
    this.height,
    this.maxHeight,
    this.barrierDismissible = true,
    this.onClose,
    this.unfocusOnEscape = true,
    this.radius = AppRadius.xl,
    this.surfaceColor,
    this.horizontalMarginDesktop = 48.0,
    this.verticalMarginDesktop = 48.0,
    this.narrowBreakpoint = 720.0,
    this.hasPreview = true,
    this.singlePaneBuilder,
    required this.narrowBuilder,
    required this.previewPane,
    required this.detailPane,
  });

  @override
  Widget build(BuildContext context) {
    return AppDialogScaffold.customBody(
      width: width,
      height: height,
      maxHeight: maxHeight,
      barrierDismissible: barrierDismissible,
      onClose: onClose,
      unfocusOnEscape: unfocusOnEscape,
      radius: radius,
      surfaceColor: surfaceColor,
      horizontalMarginDesktop: horizontalMarginDesktop,
      verticalMarginDesktop: verticalMarginDesktop,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (!hasPreview && singlePaneBuilder != null) {
            return singlePaneBuilder!(context);
          }
          if (constraints.maxWidth < narrowBreakpoint) {
            return narrowBuilder(context, constraints);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 9, child: previewPane),
              Expanded(flex: 11, child: detailPane),
            ],
          );
        },
      ),
    );
  }
}

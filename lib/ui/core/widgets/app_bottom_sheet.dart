import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 统一移动端底部弹层 (BottomSheet) 原子外壳：
/// - 顶部 [AppRadius.xl] 圆角与居中拖动手柄；
/// - 零四周硬边框、零硬分割线，与全站 Notion 极简浮窗视觉语言一致；
/// - 自动处理底部安全区 (`SafeArea(top: false)`) 与最大高度约束，内容少时紧凑贴合。
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Widget? header,
  double maxHeightFactor = 0.78,
  bool useRootNavigator = false,
}) {
  final colors = context.colors;
  final sheetAnimationStyle = AppMotion.shouldReduceMotion(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: AppMotionDurations.panelOpen,
          reverseDuration: AppMotionDurations.panelClose,
          curve: AppMotionCurves.smoothOut,
          reverseCurve: AppMotionCurves.smoothOutReverse,
        );
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    backgroundColor: colors.cardBackground,
    barrierColor: AppChromeColors.modalBarrier,
    isScrollControlled: true,
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: sheetAnimationStyle,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (sheetContext) {
      final sheetColors = sheetContext.colors;
      final screenSize = MediaQuery.sizeOf(sheetContext);
      final mediaPadding = MediaQuery.paddingOf(sheetContext);
      final viewInsets = MediaQuery.viewInsetsOf(sheetContext);
      final safeBottomInset = math.max(mediaPadding.bottom, viewInsets.bottom);
      final availableHeight = math.max(
        0.0,
        screenSize.height - mediaPadding.top - safeBottomInset - AppSpacing.md,
      );
      final maxHeight = math.min(
        screenSize.height * maxHeightFactor,
        availableHeight,
      );
      return AnimatedPadding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        duration: AppMotion.resolveDuration(
          sheetContext,
          AppMotionDurations.quick,
        ),
        curve: AppMotionCurves.smoothOut,
        child: SafeArea(
          top: false,
          bottom: viewInsets.bottom == 0,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.smMd),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: sheetColors.borderHover,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                ),
                if (header != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.xsSm,
                    ),
                    child: header,
                  )
                else
                  const SizedBox(height: AppSpacing.sm),
                Flexible(child: Builder(builder: builder)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

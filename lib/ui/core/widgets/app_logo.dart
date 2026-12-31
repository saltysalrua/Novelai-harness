import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 应用品牌图标（统一复用 `assets/images/app_icon.png`）。
///
/// 不设置 `cacheWidth`/`cacheHeight`，避免 Flutter/Skia 解码期低质量子采样产生锯齿，
/// 交由 GPU 使用 1024×1024 完整 mipmap 金字塔 ([FilterQuality.medium]) 做三线性抗锯齿缩放。
class AppLogo extends StatelessWidget {
  /// 应用图标资源路径（单一真相源，同时用于全平台应用图标生成）。
  static const String assetPath = 'assets/images/app_icon.png';

  /// 逻辑边长（正方形渲染）。
  final double size;

  /// 语义标签；默认为空并从语义树排除，避免装饰性品牌图重复播报。
  final String? semanticLabel;

  /// 图像采样质量（`FilterQuality.medium` 启用 mipmap，大幅缩小时最平滑清晰）。
  final FilterQuality filterQuality;

  const AppLogo({
    super.key,
    required this.size,
    this.semanticLabel,
    this.filterQuality = FilterQuality.medium,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: filterQuality,
      isAntiAlias: true,
      gaplessPlayback: true,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
      errorBuilder: (context, error, stackTrace) =>
          Icon(Icons.draw_rounded, size: size, color: context.colors.primary),
    );
  }
}

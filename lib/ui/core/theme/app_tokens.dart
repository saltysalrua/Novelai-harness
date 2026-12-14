import 'package:flutter/material.dart';

/// 全局设计系统度量令牌 (Design Tokens)
///
/// 统一管理应用内的间距、圆角与阴影规范，彻底消灭孤立魔法数字。

/// 统一间距标尺
abstract final class AppSpacing {
  /// 4.0 - 微型间距 (图标与文字间隙、内边距微调)
  static const double xs = 4.0;

  /// 8.0 - 小型间距 (紧凑排列、列表间隔、卡片内边距)
  static const double sm = 8.0;

  /// 12.0 - 中型间距 (标准卡片内边距、控件间距)
  static const double md = 12.0;

  /// 16.0 - 宽松间距 (页面边距、区域分隔)
  static const double lg = 16.0;

  /// 20.0 - 大型间距 (主卡片内边距、分组间距)
  static const double xl = 20.0;

  /// 24.0 - 超大间距 (全屏外边距、弹窗外边距)
  static const double xxl = 24.0;
}

/// 统一圆角标尺
abstract final class AppRadius {
  /// 4.0 - 胶囊微圆角 (Badge、微型 Tag)
  static const double sm = 4.0;

  /// 8.0 - 标准圆角 (输入框、按钮、下拉框、小卡片)
  static const double md = 8.0;

  /// 12.0 - 大圆角 (主面板卡片、弹窗)
  static const double lg = 12.0;

  /// 16.0 - 超大圆角 (整页浮层面板、悬浮操作坞)
  static const double xl = 16.0;

  /// 9999.0 - 药丸圆角 (Pill 选择器、椭圆徽章)
  static const double pill = 9999.0;
}

/// 同心圆角计算辅助：innerRadius = (outerRadius - padding).clamp(sm, outer)
/// 当外层为药丸圆角时，内层保持药丸/正圆弧度。
double concentricRadius(double outer, double padding) =>
    outer >= AppRadius.pill
        ? AppRadius.pill
        : (outer - padding).clamp(AppRadius.sm, outer).toDouble();

/// 悬浮毛玻璃胶囊规范 (桌面画布悬浮控制条 + 移动端顶/底悬浮栏共用)
///
/// 严格遵循暗色模式零彩色外发光原则 (spreadRadius = 0)。
abstract final class AppGlass {
  /// 次级悬浮药丸胶囊的毛玻璃模糊半径
  static const double pillBlurSigma = 18.0;

  /// 主悬浮操作坞的毛玻璃模糊半径
  static const double dockBlurSigma = 22.0;

  static Color pillFill(Brightness brightness) => switch (brightness) {
    Brightness.light => const Color(0xD6FFFFFF), // 84% white
    Brightness.dark => const Color(0xCC222222), // 80% dark
  };

  static Color dockFill(Brightness brightness) => switch (brightness) {
    Brightness.light => const Color(0xEBFFFFFF), // 92% white
    Brightness.dark => const Color(0xE6242424), // 90% dark
  };

  static Color border(Brightness brightness) => switch (brightness) {
    Brightness.light => const Color(0x12000000), // 7% black
    Brightness.dark => const Color(0x1CFFFFFF), // 11% white
  };

  static List<BoxShadow> pillShadows(Brightness brightness) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(
        color: Color(0x14000000),
        blurRadius: 16,
        offset: Offset(0, 4),
      ),
      BoxShadow(
        color: Color(0x0A000000),
        blurRadius: 2,
        offset: Offset(0, 1),
      ),
    ],
    Brightness.dark => const [
      BoxShadow(
        color: Color(0x5C000000),
        blurRadius: 16,
        offset: Offset(0, 4),
      ),
    ],
  };

  static List<BoxShadow> dockShadows(Brightness brightness) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(
        color: Color(0x1C000000),
        blurRadius: 26,
        offset: Offset(0, 8),
      ),
      BoxShadow(
        color: Color(0x0D000000),
        blurRadius: 3,
        offset: Offset(0, 1),
      ),
    ],
    Brightness.dark => const [
      BoxShadow(
        color: Color(0x7A000000),
        blurRadius: 28,
        offset: Offset(0, 8),
      ),
    ],
  };

  /// 移动端零实时模糊材质使用的轻量单层阴影 (blurRadius <= 10)
  static List<BoxShadow> mobilePillShadows(Brightness brightness) =>
      switch (brightness) {
        Brightness.light => const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
        Brightness.dark => const [
          BoxShadow(
            color: Color(0x4D000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      };

  static List<BoxShadow> mobileDockShadows(Brightness brightness) =>
      switch (brightness) {
        Brightness.light => const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
        Brightness.dark => const [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      };
}

/// 统一阴影层级 (亮暗自适应)
///
/// 亮色模式维持 Notion 轻投影；暗色模式保持克制的深色下沉投影，
/// 不做外扩发光 (spreadRadius = 0)，层级区分由表面底色与描边承担。
abstract final class AppShadows {
  /// 卡片微弱浮起 (微质感，适合工作台悬浮操作坞)
  static List<BoxShadow> subtle(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.06),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.24),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    };
  }

  /// 下拉菜单与浮动弹出层
  static List<BoxShadow> elevated(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.12),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.40),
          blurRadius: 18,
          offset: const Offset(0, 4),
        ),
      ],
    };
  }

  /// 模态居中弹窗
  static List<BoxShadow> dialog(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.20),
          blurRadius: 28,
          offset: const Offset(0, 8),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.50),
          blurRadius: 32,
          offset: const Offset(0, 10),
        ),
      ],
    };
  }
}

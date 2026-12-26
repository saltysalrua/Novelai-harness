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
  /// 2.0 - 极微圆角 (代码块装饰条、极细进度条)
  static const double xxs = 2.0;

  /// 3.0 - 超微圆角 (缩放手柄、微型状态条)
  static const double xs = 3.0;

  /// 3.5 - 半档微圆角 (内联提及胶囊标签)
  static const double xsHalf = 3.5;

  /// 4.0 - 胶囊微圆角 (Badge、微型 Tag)
  static const double sm = 4.0;

  /// 6.0 - 紧凑圆角 (悬浮芯片、画布标记、紧凑按钮)
  static const double smMd = 6.0;

  /// 8.0 - 标准圆角 (输入框、按钮、下拉框、小卡片)
  static const double md = 8.0;

  /// 10.0 - 中大圆角 (悬浮控制条缩放胶囊)
  static const double mdLg = 10.0;

  /// 12.0 - 大圆角 (主面板卡片、弹窗)
  static const double lg = 12.0;

  /// 16.0 - 超大圆角 (整页浮层面板、悬浮操作坞)
  static const double xl = 16.0;

  /// 18.0 - 聊天气泡圆角 (用户消息气泡)
  static const double bubble = 18.0;

  /// 9999.0 - 药丸圆角 (Pill 选择器、椭圆徽章)
  static const double pill = 9999.0;
}

/// 同心圆角计算辅助：innerRadius = (outerRadius - padding).clamp(sm, outer)
/// 当外层为药丸圆角时，内层保持药丸/正圆弧度。
double concentricRadius(double outer, double padding) => outer >= AppRadius.pill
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

  static List<BoxShadow> pillShadows(
    Brightness brightness,
  ) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 4)),
      BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1)),
    ],
    Brightness.dark => const [
      BoxShadow(color: Color(0x5C000000), blurRadius: 16, offset: Offset(0, 4)),
    ],
  };

  static List<BoxShadow> dockShadows(
    Brightness brightness,
  ) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(color: Color(0x1C000000), blurRadius: 26, offset: Offset(0, 8)),
      BoxShadow(color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1)),
    ],
    Brightness.dark => const [
      BoxShadow(color: Color(0x7A000000), blurRadius: 28, offset: Offset(0, 8)),
    ],
  };

  /// 移动端零实时模糊材质使用的轻量单层阴影 (blurRadius <= 10)
  static List<BoxShadow> mobilePillShadows(
    Brightness brightness,
  ) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
    Brightness.dark => const [
      BoxShadow(color: Color(0x4D000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
  };

  static List<BoxShadow> mobileDockShadows(
    Brightness brightness,
  ) => switch (brightness) {
    Brightness.light => const [
      BoxShadow(color: Color(0x18000000), blurRadius: 10, offset: Offset(0, 3)),
    ],
    Brightness.dark => const [
      BoxShadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 3)),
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

/// 跨主题恒定的 UI 铬件、浮层遮罩与预主题降级色彩令牌
///
/// 集中收口主题扩展之外的少量固定 ARGB 色值（启动失败降级页、画布遮罩、
/// 角色性别身份徽章、Windows 原生关闭按钮、大画布参考图铬件），
/// 保持像素级视觉一致并接受静态门禁统一管控。
abstract final class AppChromeColors {
  /// 预主题启动失败降级页背景与文案/卡片色
  static const Color bootFailureBackground = Color(0xFF191919);
  static const Color bootFailureWarningIcon = Color(0xFFE2B714);
  static const Color bootFailureTitleText = Color(0xFFE9E9E7);
  static const Color bootFailureHintText = Color(0xFF9B9B97);
  static const Color bootFailureCardBackground = Color(0xFF232323);
  static const Color bootFailureCardBorder = Color(0xFF333333);
  static const Color bootFailureErrorText = Color(0xFFB5B5B0);

  /// 画布定位浮层半透明暗化遮罩、实时标签底色与手柄投影色
  static const Color overlayScrim = Color(0x38000000);
  static const Color overlayHudBackground = Color(0xEE1A1A1A);
  static const Color overlayHandleShadow = Color(0x33000000);

  /// 角色性别业务身份色 (跨主题恒定的粉/蓝/紫)
  static const Color genderFemale = Color(0xFFEC4899);
  static const Color genderMale = Color(0xFF3B82F6);
  static const Color genderOther = Color(0xFF8B5CF6);

  /// Windows 原生标题栏关闭按钮悬停/按压态红底
  static const Color windowsCloseHover = Color(0xFFE81123);
  static const Color windowsClosePressed = Color(0xFFC50F1F);

  /// 自由大画布浅色模式参考图深炭铬件色与参考图连线绿
  static const Color boardLightReferenceChrome = Color(0xFF37352F);
  static const Color boardImageLink = Color(0xFF448361);
}

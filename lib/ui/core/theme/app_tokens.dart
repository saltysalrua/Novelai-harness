import 'package:flutter/material.dart';

/// 全局设计系统度量令牌 (Design Tokens)
///
/// 统一管理应用内的间距、圆角与阴影规范，彻底消灭孤立魔法数字。

/// 统一间距标尺
abstract final class AppSpacing {
  /// 2.0 - 极微间距 (徽章紧贴、极紧凑元素微调)
  static const double xxs = 2.0;

  /// 4.0 - 微型间距 (图标与文字间隙、内边距微调)
  static const double xs = 4.0;

  /// 6.0 - 紧凑间距 (图标按钮内边距、紧凑标签间隙)
  static const double xsSm = 6.0;

  /// 8.0 - 小型间距 (紧凑排列、列表间隔、卡片内边距)
  static const double sm = 8.0;

  /// 10.0 - 适中紧凑间距 (表单行内边距、紧凑卡片边距)
  static const double smMd = 10.0;

  /// 12.0 - 中型间距 (标准卡片内边距、控件间距)
  static const double md = 12.0;

  /// 14.0 - 舒展间距 (弹窗头部内边距、次级区块边距)
  static const double mdLg = 14.0;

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

/// 统一透明度语义令牌
///
/// 收口核心控件与状态反馈中高频复用的悬停、禁用、描边与语义淡彩不透明度，
/// 配合 `ThemeContextX` 混色工具消除散落魔法小数。
abstract final class AppOpacity {
  /// 0.03 - 亮色无框卡片微弱悬停叠色
  static const double hoverSubtleLight = 0.03;

  /// 0.04 - 亮色浮层按钮悬停叠色
  static const double hoverLight = 0.04;

  /// 0.05 - 暗色无框卡片微弱悬停叠色
  static const double hoverSubtleDark = 0.05;

  /// 0.06 - 暗色浮层按钮悬停叠色
  static const double hoverDark = 0.06;

  /// 0.07 - 暗色分组行悬停叠色
  static const double groupedRowHoverDark = 0.07;

  /// 0.08 - 轻度语义淡彩 (亮色状态底/深底按压微暗)
  static const double tintSubtle = 0.08;

  /// 0.09 - 列表选中行静息淡彩
  static const double selectedTint = 0.09;

  /// 0.12 - 中度语义淡彩 (徽章底/暗色状态底/滑块波纹)
  static const double tintMedium = 0.12;

  /// 0.14 - 列表选中行悬停淡彩 / 强调底色
  static const double selectedHoverTint = 0.14;

  /// 0.18 - 强化语义淡彩 (tonal 按钮悬停)
  static const double tintStrong = 0.18;

  /// 0.25 - 语义徽章轻描边
  static const double borderSubtle = 0.25;

  /// 0.35 - 选中态/激活态语义描边
  static const double borderActive = 0.35;

  /// 0.45 - 禁用态文字与图标不透明度
  static const double disabled = 0.45;

  /// 0.50 - 半透明占位图标与禁用弱底
  static const double half = 0.5;

  /// 0.55 - 柔和弱底 / 静音态强调色
  static const double mutedSoft = 0.55;

  /// 0.60 - 标准静音悬停底 / 副文案弱化
  static const double mutedHover = 0.6;

  /// 0.65 - 禁用/只读填充底色
  static const double mutedFill = 0.65;

  /// 0.72 - 强静音悬停底 (独立设置项/会话行)
  static const double mutedHoverStrong = 0.72;
}

/// 悬浮毛玻璃胶囊规范 (桌面画布悬浮控制条 + 移动端顶/底悬浮栏共用)
///
/// 严格遵循暗色模式零彩色外发光原则 (spreadRadius = 0)。
abstract final class AppGlass {
  /// 次级悬浮药丸胶囊的毛玻璃模糊半径
  static const double pillBlurSigma = 18.0;

  /// 主悬浮操作坞的毛玻璃模糊半径
  static const double dockBlurSigma = 22.0;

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

/// 统一阴影层级 (亮暗自适应轻盈多层阴影)
///
/// 采用克制的贴地接触影 (Contact Shadow) + 轻柔环境影 (Ambient) 保留扁平轻纸感，
/// 同时经 [scale] 响应外观设置中的「界面阴影」强度（`0.0` 关闭 / `1.0` 轻柔 / `1.75` 立体）；
/// 暗色模式严格保持 `spreadRadius = 0` 且零彩色外发光。
abstract final class AppShadows {
  static List<BoxShadow> _scaleLayers(
    List<({double alpha, double blur, double dy})> specs, {
    required Color shadowColor,
    required double scale,
  }) {
    if (scale <= 0.01) return const <BoxShadow>[];
    final blurFactor = 1.0 + (scale - 1.0).clamp(-0.5, 1.0) * 0.45;
    final offsetFactor = 1.0 + (scale - 1.0).clamp(-0.5, 1.0) * 0.35;
    return [
      for (final s in specs)
        BoxShadow(
          color: shadowColor.withValues(
            alpha: (s.alpha * scale).clamp(0.0, 0.72),
          ),
          blurRadius: s.blur * blurFactor,
          offset: Offset(0, s.dy * offsetFactor),
        ),
    ];
  }

  /// L1 控件层轻量双层阴影 (无边框输入框、搜索框、下拉框、柔和按钮、小卡片)
  static List<BoxShadow> control(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.045, blur: 1.0, dy: 0.5),
          (alpha: 0.028, blur: 3.0, dy: 1.0),
        ],
        Brightness.dark => const [
          (alpha: 0.22, blur: 1.5, dy: 0.5),
          (alpha: 0.14, blur: 4.0, dy: 1.5),
        ],
      },
      shadowColor: shadowColor,
      scale: scale,
    );
  }

  /// L2 分组/卡片层贴地双层阴影 (设置分组大卡、无框内容卡、折叠面板、供应商侧栏)
  static List<BoxShadow> surface(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.042, blur: 1.5, dy: 0.5),
          (alpha: 0.032, blur: 5.0, dy: 1.5),
        ],
        Brightness.dark => const [
          (alpha: 0.28, blur: 2.0, dy: 1.0),
          (alpha: 0.18, blur: 6.0, dy: 2.0),
        ],
      },
      shadowColor: shadowColor,
      scale: scale,
    );
  }

  /// L3 主面板层轻柔三层阴影 (设置整页主白卡、窄屏主容器)
  static List<BoxShadow> panel(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.04, blur: 2.0, dy: 1.0),
          (alpha: 0.042, blur: 8.0, dy: 2.5),
          (alpha: 0.03, blur: 18.0, dy: 6.0),
        ],
        Brightness.dark => const [
          (alpha: 0.34, blur: 2.0, dy: 1.0),
          (alpha: 0.24, blur: 10.0, dy: 3.0),
          (alpha: 0.18, blur: 20.0, dy: 6.0),
        ],
      },
      shadowColor: shadowColor,
      scale: scale,
    );
  }

  /// 分段选择器滑块自适应轻量双层投影 (亮暗双端均有克制的滑块边界)
  static List<BoxShadow> segmentedThumb(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.055, blur: 1.5, dy: 0.5),
          (alpha: 0.038, blur: 4.0, dy: 1.0),
        ],
        Brightness.dark => const [
          (alpha: 0.26, blur: 1.5, dy: 0.5),
          (alpha: 0.16, blur: 4.0, dy: 1.5),
        ],
      },
      shadowColor: shadowColor,
      scale: scale,
    );
  }

  /// 卡片微弱浮起 (双层微质感，适合工作台悬浮操作坞与卡片悬停)
  static List<BoxShadow> subtle(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.045),
          blurRadius: 1.5,
          offset: const Offset(0, 0.5),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.04),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.26),
          blurRadius: 2,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.18),
          blurRadius: 7,
          offset: const Offset(0, 2),
        ),
      ],
    };
  }

  /// 下拉菜单与浮动弹出层 (三层阴影)
  static List<BoxShadow> elevated(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.055),
          blurRadius: 2.5,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.075),
          blurRadius: 10,
          offset: const Offset(0, 3.5),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.055),
          blurRadius: 20,
          offset: const Offset(0, 7),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.42),
          blurRadius: 3,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.34),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.24),
          blurRadius: 22,
          offset: const Offset(0, 7),
        ),
      ],
    };
  }

  /// 模态居中弹窗 (三层深阴影)
  static List<BoxShadow> dialog(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.07),
          blurRadius: 3.5,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.10),
          blurRadius: 16,
          offset: const Offset(0, 5),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.12),
          blurRadius: 32,
          offset: const Offset(0, 10),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.50),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.40),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.32),
          blurRadius: 34,
          offset: const Offset(0, 10),
        ),
      ],
    };
  }

  /// 选色器色块/滑块微弱贴边投影
  static const List<BoxShadow> colorSwatchThumb = [
    BoxShadow(color: Color(0x26000000), blurRadius: 2),
  ];

  /// 缩略图悬浮徽章微投影
  static const List<BoxShadow> overlayBadge = [
    BoxShadow(color: Color(0x33000000), blurRadius: 3, offset: Offset(0, 1)),
  ];

  /// 开关圆形滑块投影
  static const List<BoxShadow> toggleThumb = [
    BoxShadow(color: Color(0x29000000), blurRadius: 3, offset: Offset(0, 1)),
  ];

  /// 大画布图片卡片投影
  static const List<BoxShadow> boardCard = [
    BoxShadow(color: Color(0x42000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  /// 大画布悬浮工具栏/药丸投影
  static const List<BoxShadow> boardToolbar = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  /// 画布锚点/连线端口浅阴影 (Colors.black26, blurRadius: 3)
  static const List<BoxShadow> overlayPinLight = [
    BoxShadow(color: Colors.black26, blurRadius: 3),
  ];

  /// 画布锚点/标注徽章中阴影 (Colors.black38, blurRadius: 3)
  static const List<BoxShadow> overlayPin = [
    BoxShadow(color: Colors.black38, blurRadius: 3),
  ];

  /// 画布可拖拽手柄/徽章阴影 (Colors.black38, blurRadius: 4, offset: (0, 1))
  static const List<BoxShadow> overlayHandle = [
    BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 1)),
  ];

  /// 局部修复手柄轻量阴影 (Colors.black26, blurRadius: 3, offset: (0, 1))
  static const List<BoxShadow> inpaintHandle = [
    BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1)),
  ];

  /// 局部修复选区角点锚点阴影
  static const List<BoxShadow> inpaintAnchor = [
    BoxShadow(color: Color(0x7A000000), blurRadius: 4),
  ];

  /// 局部修复悬浮操作条阴影
  static const List<BoxShadow> inpaintToolbar = [
    BoxShadow(color: Color(0x47000000), blurRadius: 8, offset: Offset(0, 2)),
  ];

  /// 角色站位浮层拖拽锚点投影
  static List<BoxShadow> overlayPinActive({required bool isDragging}) => [
    BoxShadow(
      color: const Color(0x80000000),
      blurRadius: isDragging ? 10 : 6,
      offset: const Offset(0, 2),
    ),
  ];

  /// 向上弹出的自动补全浮层投影 (亮暗自适应)
  static List<BoxShadow> upwardPopover(Brightness brightness) =>
      switch (brightness) {
        Brightness.light => const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, -2),
          ),
        ],
        Brightness.dark => const [
          BoxShadow(
            color: Color(0x47000000),
            blurRadius: 10,
            offset: Offset(0, -2),
          ),
        ],
      };

  /// 水印定位浮层选中态强调阴影
  static List<BoxShadow> watermarkActive(Color primaryColor) => [
    BoxShadow(
      color: primaryColor.withValues(alpha: 0.2),
      blurRadius: 8,
      offset: const Offset(0, 2),
    ),
  ];

  /// 水印定位浮层拖拽手柄投影
  static const List<BoxShadow> watermarkHandle = [
    BoxShadow(
      color: AppChromeColors.overlayHandleShadow,
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  /// 水印定位浮层 HUD 坐标条投影
  static const List<BoxShadow> watermarkHud = [
    BoxShadow(
      color: AppChromeColors.overlayHandleShadow,
      blurRadius: 6,
      offset: Offset(0, 2),
    ),
  ];

  /// 画布状态浮层强调色投影
  static List<BoxShadow> accentFloating(Color primaryColor) => [
    BoxShadow(
      color: primaryColor.withValues(alpha: 0.12),
      blurRadius: 12,
      offset: const Offset(0, 3),
    ),
  ];

  /// 生图流卡片阴影 (深色模式禁止彩色外发光与 spreadRadius)
  static List<BoxShadow> streamCard({
    required Color primaryColor,
    required Brightness brightness,
    required bool isSelected,
    required bool compact,
  }) {
    final isDark = brightness == Brightness.dark;
    if (compact) {
      return [
        BoxShadow(
          color: isDark ? const Color(0x3D000000) : const Color(0x0F000000),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ];
    }
    return [
      BoxShadow(
        color: isSelected && !isDark
            ? primaryColor.withValues(alpha: 0.12)
            : (isDark ? const Color(0x52000000) : const Color(0x0D000000)),
        blurRadius: isSelected ? 20 : 12,
        offset: const Offset(0, 4),
      ),
    ];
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

  /// 跨主题固定中性基准色 (仅用于浮层遮罩、控件滑块、画布遮罩与暗底前景)
  static const Color white = Colors.white;
  static const Color white70 = Colors.white70;
  static const Color white24 = Colors.white24;
  static const Color black = Colors.black;
  static const Color black26 = Colors.black26;
  static const Color black38 = Colors.black38;
  static const Color black54 = Colors.black54;
  static const Color black87 = Colors.black87;

  /// 模态遮罩、灯箱背景与暗底浮层前景/边框
  static const Color modalBarrier = Color(0x80000000);
  static const Color lightboxBarrier = Color(0xE6000000);
  static const Color overlayBadgeBackdrop = Color(0xA6000000);
  static const Color overlayPillBackdrop = Color(0xB8000000);
  static const Color overlayGlassHighlight = Color(0x14FFFFFF);
  static const Color overlaySubtleBorder = Color(0x1FFFFFFF);
  static const Color overlayGridLine = Color(0x33FFFFFF);
  static const Color overlayGuideLine = Color(0x40FFFFFF);
  static const Color overlayHudBorder = Colors.white24;
  static const Color onDarkOverlayMuted = Colors.white70;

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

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

/// 同心圆胶囊内边距度量工具 (Apple Dynamic Island Concentric Pill Metrics)
///
/// 几何公式：
/// - 胶囊两端半圆半径 `radius = height / 2`；
/// - 图标端：`padding = (height - iconSize) / 2`，使图标中心与半圆圆心同心重合；
/// - 文字端：`padding = normalHorizontal + 0.21 * radius`，抵消大圆角对矩形字形的视觉压迫。
///
/// 全部尺寸均由变量实时推导，任意调整胶囊高度、字号或图标尺寸时自动重新居中。
abstract final class AppPillMetrics {
  /// 文字端相对胶囊半圆半径的光学补偿系数 (`+ 0.21 * radius`)
  static const double textOpticalFactor = 0.21;

  /// 判断圆角值是否为全圆角胶囊形态 ([AppRadius.pill])
  static bool isPillRadius(double radius) => radius >= AppRadius.pill;

  /// 根据已知胶囊高度与两端内容形态计算同心圆内边距。
  ///
  /// - 传入 [leadingIconSize] 时，左侧先按 `(height - leadingIconSize) / 2` 计算同心距；
  ///   当 [clampIconToNormal] 为 true（默认，适用于常规方形/轮廓图标）时，会以
  ///   [normalHorizontal] 为安全下限，避免矮胶囊中图标紧贴半圆弧导致左偏拥挤；
  ///   若图标本身是圆形容器（如圆形徽章/头像），可传 `clampIconToNormal: false` 严格同心。
  /// - 未传入图标的一侧视为文字端，采用 `normalHorizontal + 0.21 * (height / 2)`。
  static EdgeInsets padding({
    required double height,
    required double normalHorizontal,
    double vertical = 0.0,
    double? leadingIconSize,
    double? trailingIconSize,
    bool clampIconToNormal = true,
  }) {
    final radius = height / 2.0;
    final textEnd = normalHorizontal + textOpticalFactor * radius;
    double resolveIconEnd(double iconSize) {
      final concentric = ((height - iconSize) / 2.0).clamp(
        0.0,
        double.infinity,
      );
      if (clampIconToNormal && concentric < normalHorizontal) {
        return normalHorizontal;
      }
      return concentric;
    }

    final left = leadingIconSize != null
        ? resolveIconEnd(leadingIconSize)
        : textEnd;
    final right = trailingIconSize != null
        ? resolveIconEnd(trailingIconSize)
        : textEnd;
    return EdgeInsets.fromLTRB(left, vertical, right, vertical);
  }

  /// 适用于未显式锁定高度、由字体行高与垂直内边距自然撑起的胶囊。
  ///
  /// 自动以 `max(leadingIconSize, trailingIconSize, fontSize * lineHeight) + vertical * 2`
  /// （且不低于 [minHeight]）推导出有效胶囊高度，再套用同心圆公式。
  static EdgeInsets paddingForContent({
    required double fontSize,
    required double normalHorizontal,
    double lineHeight = 1.2,
    double vertical = 0.0,
    double minHeight = 0.0,
    double? leadingIconSize,
    double? trailingIconSize,
    bool clampIconToNormal = true,
  }) {
    var contentHeight = fontSize * lineHeight;
    if (leadingIconSize != null && leadingIconSize > contentHeight) {
      contentHeight = leadingIconSize;
    }
    if (trailingIconSize != null && trailingIconSize > contentHeight) {
      contentHeight = trailingIconSize;
    }
    final naturalHeight = contentHeight + vertical * 2.0;
    final effectiveHeight = naturalHeight > minHeight
        ? naturalHeight
        : minHeight;
    return padding(
      height: effectiveHeight,
      normalHorizontal: normalHorizontal,
      vertical: vertical,
      leadingIconSize: leadingIconSize,
      trailingIconSize: trailingIconSize,
      clampIconToNormal: clampIconToNormal,
    );
  }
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
  static const double pillBlurSigma = 12.0;

  /// 主悬浮操作坞的毛玻璃模糊半径（与 [pillBlurSigma] 对齐以命中同屏 BackdropGroup 共享模糊缓存）
  static const double dockBlurSigma = 12.0;

  /// 兼容卡片浮层启用毛玻璃时的背景不透明度
  static const double cardBlurAlpha = 0.72;

  static final Map<(Brightness, int), List<BoxShadow>> _pillShadowCache =
      <(Brightness, int), List<BoxShadow>>{};
  static final Map<(Brightness, int), List<BoxShadow>> _dockShadowCache =
      <(Brightness, int), List<BoxShadow>>{};

  /// 次级悬浮毛玻璃胶囊的背景不透明度（配合挖空外阴影，清透不发灰）
  static double pillAlpha(Brightness brightness) => switch (brightness) {
    Brightness.light => 0.62,
    Brightness.dark => 0.54,
  };

  /// 主悬浮毛玻璃操作坞的背景不透明度（配合挖空外阴影，透而不脏且文字稳稳可读）
  static double dockAlpha(Brightness brightness) => switch (brightness) {
    Brightness.light => 0.68,
    Brightness.dark => 0.60,
  };

  static Color border(Brightness brightness) => switch (brightness) {
    Brightness.light => const Color(0x12000000), // 7% black
    Brightness.dark => const Color(0x1CFFFFFF), // 11% white
  };

  static List<BoxShadow> pillShadows(
    Brightness brightness, {
    double scale = 1.0,
  }) {
    final scaleKey = (scale * 100.0).round();
    return _pillShadowCache.putIfAbsent(
      (brightness, scaleKey),
      () => List<BoxShadow>.unmodifiable(
        AppShadows._scaleLayers(
          switch (brightness) {
            Brightness.light => const [
              (alpha: 0.09, blur: 2.0, dy: 0.0),
              (alpha: 0.068, blur: 10.0, dy: 3.5),
            ],
            Brightness.dark => const [
              (alpha: 0.46, blur: 2.5, dy: 0.0),
              (alpha: 0.30, blur: 14.0, dy: 4.5),
            ],
          },
          shadowColor: Colors.black,
          brightness: brightness,
          scale: scaleKey / 100.0,
        ),
      ),
    );
  }

  static List<BoxShadow> dockShadows(
    Brightness brightness, {
    double scale = 1.0,
  }) {
    final scaleKey = (scale * 100.0).round();
    return _dockShadowCache.putIfAbsent(
      (brightness, scaleKey),
      () => List<BoxShadow>.unmodifiable(
        AppShadows._scaleLayers(
          switch (brightness) {
            Brightness.light => const [
              (alpha: 0.095, blur: 2.5, dy: 0.0),
              (alpha: 0.082, blur: 16.0, dy: 5.5),
            ],
            Brightness.dark => const [
              (alpha: 0.50, blur: 3.0, dy: 0.0),
              (alpha: 0.36, blur: 20.0, dy: 6.5),
            ],
          },
          shadowColor: Colors.black,
          brightness: brightness,
          scale: scaleKey / 100.0,
        ),
      ),
    );
  }
}

/// 统一阴影层级 (亮暗自适应三层光学阴影)
///
/// 每级阴影由三层构成：
/// 1. 全向贴边接触影 (`dy = 0`)：无描边时稳定勾勒四边轮廓，避免顶部与左右融入相近底色；
/// 2. 短偏移定向影：建立清晰紧致的表面分离感；
/// 3. 柔和环境影：平滑拉开 L1 控件 -> L2 卡片 -> L3 主面板 -> L4 浮层的高度阶梯。
///
/// 经 [scale] 响应外观设置中的「界面阴影」强度（`0.0` 关闭 / `1.0` 轻柔 / `1.75` 立体）；
/// 暗色模式严格保持 `spreadRadius = 0` 且零彩色外发光。
abstract final class AppShadows {
  static List<BoxShadow> _scaleLayers(
    List<({double alpha, double blur, double dy})> specs, {
    required Color shadowColor,
    required double scale,
    Brightness brightness = Brightness.light,
  }) {
    if (scale <= 0.01) return const <BoxShadow>[];
    final clampedDelta = (scale - 1.0).clamp(-0.5, 1.0);
    // 接触层 (dy == 0) 负责边界可读性，随 scale 温和缩放防止 1.75× 档糊成黑框；
    // 定向/环境层 (dy > 0) 承担立体高度感，随 scale 充分舒展。
    final contactAlphaScale = 1.0 + clampedDelta * 0.42;
    final contactBlurFactor = 1.0 + clampedDelta * 0.15;
    final depthAlphaScale = 1.0 + clampedDelta * 0.72;
    final depthBlurFactor = 1.0 + clampedDelta * 0.42;
    final offsetFactor = 1.0 + clampedDelta * 0.35;
    final maxAlpha = brightness == Brightness.dark ? 0.84 : 0.36;
    return [
      for (final s in specs)
        BoxShadow(
          color: shadowColor.withValues(
            alpha:
                (s.alpha * (s.dy == 0.0 ? contactAlphaScale : depthAlphaScale))
                    .clamp(0.0, maxAlpha),
          ),
          blurRadius:
              s.blur * (s.dy == 0.0 ? contactBlurFactor : depthBlurFactor),
          offset: Offset(0, s.dy * offsetFactor),
        ),
    ];
  }

  /// L1 控件层清晰贴地阴影 (无边框输入框、搜索框、下拉框、柔和按钮、小卡片)
  static List<BoxShadow> control(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.095, blur: 1.0, dy: 0.0),
          (alpha: 0.065, blur: 2.5, dy: 1.0),
          (alpha: 0.030, blur: 5.0, dy: 2.0),
        ],
        Brightness.dark => const [
          (alpha: 0.44, blur: 1.5, dy: 0.0),
          (alpha: 0.28, blur: 3.5, dy: 1.0),
          (alpha: 0.16, blur: 6.0, dy: 2.0),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// L2 分组/卡片层贴地三层阴影 (设置分组大卡、无框内容卡、折叠面板、供应商侧栏)
  static List<BoxShadow> surface(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.085, blur: 1.25, dy: 0.0),
          (alpha: 0.060, blur: 3.5, dy: 1.5),
          (alpha: 0.042, blur: 9.0, dy: 3.0),
        ],
        Brightness.dark => const [
          (alpha: 0.46, blur: 2.0, dy: 0.0),
          (alpha: 0.30, blur: 5.0, dy: 1.5),
          (alpha: 0.20, blur: 10.0, dy: 3.5),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// L3 主面板层稳重三层阴影 (设置整页主白卡、窄屏主容器)
  static List<BoxShadow> panel(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.080, blur: 1.5, dy: 0.0),
          (alpha: 0.062, blur: 6.5, dy: 2.5),
          (alpha: 0.052, blur: 16.0, dy: 6.0),
        ],
        Brightness.dark => const [
          (alpha: 0.48, blur: 2.0, dy: 0.0),
          (alpha: 0.32, blur: 8.5, dy: 3.0),
          (alpha: 0.24, blur: 18.0, dy: 6.0),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 分段选择器滑块自适应三层投影 (在静音凹槽内清晰浮出滑块轮廓)
  static List<BoxShadow> segmentedThumb(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.11, blur: 1.0, dy: 0.0),
          (alpha: 0.075, blur: 3.0, dy: 1.0),
          (alpha: 0.035, blur: 6.0, dy: 2.0),
        ],
        Brightness.dark => const [
          (alpha: 0.48, blur: 1.5, dy: 0.0),
          (alpha: 0.32, blur: 4.0, dy: 1.5),
          (alpha: 0.18, blur: 7.0, dy: 2.5),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 卡片微弱浮起 (三层微质感，适合工作台次级浮层与卡片悬停)
  static List<BoxShadow> subtle(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.085, blur: 1.5, dy: 0.0),
          (alpha: 0.065, blur: 5.0, dy: 2.0),
          (alpha: 0.048, blur: 12.0, dy: 4.0),
        ],
        Brightness.dark => const [
          (alpha: 0.46, blur: 2.0, dy: 0.0),
          (alpha: 0.32, blur: 6.5, dy: 2.0),
          (alpha: 0.22, blur: 13.0, dy: 4.5),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 下拉菜单与浮动弹出层 (三层清晰浮空阴影)
  static List<BoxShadow> elevated(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.085, blur: 2.0, dy: 0.0),
          (alpha: 0.075, blur: 9.0, dy: 3.5),
          (alpha: 0.068, blur: 22.0, dy: 8.0),
        ],
        Brightness.dark => const [
          (alpha: 0.52, blur: 2.5, dy: 0.0),
          (alpha: 0.36, blur: 11.0, dy: 4.0),
          (alpha: 0.28, blur: 24.0, dy: 8.0),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 模态居中弹窗 (三层深阴影)
  static List<BoxShadow> dialog(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
  }) {
    return switch (brightness) {
      Brightness.light => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.085),
          blurRadius: 2.5,
          offset: Offset.zero,
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.095),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.11),
          blurRadius: 30,
          offset: const Offset(0, 10),
        ),
      ],
      Brightness.dark => [
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.52),
          blurRadius: 3,
          offset: Offset.zero,
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.38),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: shadowColor.withValues(alpha: 0.30),
          blurRadius: 32,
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

  /// 大画布图片卡片投影 (静态兜底)
  static const List<BoxShadow> boardCard = [
    BoxShadow(color: Color(0x42000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  /// 大画布悬浮工具栏/药丸投影 (静态兜底)
  static const List<BoxShadow> boardToolbar = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  /// 大画布图片卡片自适应投影 (自动响应亮暗模式与界面阴影强度，暗色模式零 spreadRadius)
  static List<BoxShadow> boardCardScaled(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.09, blur: 2.0, dy: 0.0),
          (alpha: 0.14, blur: 10.0, dy: 4.0),
          (alpha: 0.08, blur: 20.0, dy: 8.0),
        ],
        Brightness.dark => const [
          (alpha: 0.48, blur: 2.5, dy: 0.0),
          (alpha: 0.34, blur: 12.0, dy: 4.0),
          (alpha: 0.24, blur: 22.0, dy: 8.0),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 大画布悬浮工具栏自适应投影 (自动响应亮暗模式与界面阴影强度)
  static List<BoxShadow> boardToolbarScaled(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.08, blur: 1.5, dy: 0.0),
          (alpha: 0.10, blur: 5.0, dy: 1.5),
        ],
        Brightness.dark => const [
          (alpha: 0.44, blur: 2.0, dy: 0.0),
          (alpha: 0.28, blur: 6.0, dy: 2.0),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

  /// 大画布便签卡片自适应投影 (自动响应亮暗模式与界面阴影强度)
  static List<BoxShadow> boardNoteScaled(
    Color shadowColor, {
    Brightness brightness = Brightness.light,
    double scale = 1.0,
  }) {
    return _scaleLayers(
      switch (brightness) {
        Brightness.light => const [
          (alpha: 0.085, blur: 1.5, dy: 0.0),
          (alpha: 0.10, blur: 8.0, dy: 3.0),
          (alpha: 0.06, blur: 16.0, dy: 6.0),
        ],
        Brightness.dark => const [
          (alpha: 0.46, blur: 2.0, dy: 0.0),
          (alpha: 0.32, blur: 10.0, dy: 3.5),
          (alpha: 0.22, blur: 18.0, dy: 6.5),
        ],
      },
      shadowColor: shadowColor,
      brightness: brightness,
      scale: scale,
    );
  }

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
  static List<BoxShadow> accentFloating(
    Color primaryColor, {
    double scale = 1.0,
  }) => _scaleLayers(
    const [(alpha: 0.12, blur: 12.0, dy: 3.0)],
    shadowColor: primaryColor,
    scale: scale,
  );

  /// 生图流卡片阴影 (深色模式禁止彩色外发光与 spreadRadius)
  static List<BoxShadow> streamCard({
    required Color primaryColor,
    required Brightness brightness,
    required bool isSelected,
    required bool compact,
    double scale = 1.0,
  }) {
    final isDark = brightness == Brightness.dark;
    if (compact) {
      return _scaleLayers(
        [(alpha: isDark ? 0x3D / 255.0 : 0x0F / 255.0, blur: 6.0, dy: 2.0)],
        shadowColor: Colors.black,
        scale: scale,
      );
    }
    final usePrimaryTint = isSelected && !isDark;
    return _scaleLayers(
      [
        (
          alpha: usePrimaryTint ? 0.12 : (isDark ? 0x52 / 255.0 : 0x0D / 255.0),
          blur: isSelected ? 20.0 : 12.0,
          dy: 4.0,
        ),
      ],
      shadowColor: usePrimaryTint ? primaryColor : Colors.black,
      scale: scale,
    );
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

/// 响应式布局断点令牌 (Layout Breakpoints)
///
/// 收口全应用桌面/平板/窄屏的核心切换阈值，供布局容器与设计令牌检查器共同消费。
abstract final class AppLayoutBreakpoints {
  /// 720dp - 紧凑双栏与弹窗分栏阈值（侧边栏抽屉、紧凑工具栏、设置分栏）
  static const double compactSplitMinWidth = 720.0;

  /// 860dp - 引导向导双栏布局阈值（OnboardingStep 左右分栏）
  static const double onboardingWideMinWidth = 860.0;

  /// 900dp - 创作工作台宽屏三栏布局阈值（StudioPage 宽窄布局切换）
  static const double studioWideMinWidth = 900.0;
}

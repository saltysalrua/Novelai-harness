import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';

/// BuildContext 主题与色彩扩展语法糖
extension ThemeContextX on BuildContext {
  /// 当前主题下的语义调色板
  AppColorsExtension get colors {
    return Theme.of(this).extension<AppColorsExtension>() ??
        (Theme.of(this).brightness == Brightness.dark
            ? AppColorsExtension.dark
            : AppColorsExtension.light);
  }

  /// 当前文字排版规范
  TextTheme get typography => Theme.of(this).textTheme;

  /// 当前是否为深色模式
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;

  /// 当前主题亮度 (供 [AppShadows] 亮暗自适应阴影使用)
  Brightness get themeBrightness => Theme.of(this).brightness;

  /// 当前运行目标平台 (供快捷键与桌面/移动交互分支使用)
  TargetPlatform get platform => Theme.of(this).platform;

  /// 当前运行目标平台是否为桌面端 (Windows / macOS / Linux)
  bool get isDesktopPlatform =>
      !kIsWeb &&
      (platform == TargetPlatform.windows ||
          platform == TargetPlatform.macOS ||
          platform == TargetPlatform.linux);

  /// 当前运行目标平台是否为 macOS
  bool get isMacPlatform => !kIsWeb && platform == TargetPlatform.macOS;

  /// 当前运行目标平台是否为 Windows
  bool get isWindowsPlatform => !kIsWeb && platform == TargetPlatform.windows;

  /// 当前运行目标平台是否为 Linux
  bool get isLinuxPlatform => !kIsWeb && platform == TargetPlatform.linux;

  /// 当前运行目标平台是否使用自绘窗口标题栏 (Windows / Linux)
  bool get usesCustomWindowChrome =>
      !kIsWeb &&
      (platform == TargetPlatform.windows || platform == TargetPlatform.linux);

  /// 当前运行目标平台是否为移动端 (Android / iOS)
  bool get isMobilePlatform =>
      !kIsWeb &&
      (platform == TargetPlatform.android || platform == TargetPlatform.iOS);

  /// 当前运行目标平台是否为 Android
  bool get isAndroidPlatform => !kIsWeb && platform == TargetPlatform.android;

  /// 当前是否处于「关闭阴影 (纯扁平)」模式 (`shadowScale <= 0.01`)
  ///
  /// 仅控制投影本身的显隐，不再隐式触发描边兜底。
  bool get isFlatShadowMode => colors.shadowScale <= 0.01;

  /// 是否开启「界面描边」(独立于阴影强度，可与阴影叠加或单独开启)
  bool get showSurfaceBorders => colors.showSurfaceBorders;

  /// 是否开启悬浮工具条与操作坞的实时「玻璃效果」
  bool get isGlassEffectEnabled => colors.enableGlassEffect;

  /// 开启「界面描边」时为界面表面提供的 1px 极细边界色；关闭描边时返回 null
  Color? get surfaceBorderColor => showSurfaceBorders
      ? (isDarkMode ? colors.borderSubtle : colors.borderDefault)
      : null;

  /// 开启「界面描边」时为界面表面提供的 1px 细边框；关闭描边时返回 null
  Border? get surfaceBorder {
    final color = surfaceBorderColor;
    return color != null ? Border.all(color: color) : null;
  }

  /// 开启「界面描边」时用于 InputBorder 等需要 [BorderSide] 的 1px 极细描边
  BorderSide get surfaceBorderSide {
    final color = surfaceBorderColor;
    return color != null ? BorderSide(color: color, width: 1) : BorderSide.none;
  }

  /// 浅底分组容器 (`elevatedBackground`) 内交互行的悬停填充色：
  /// 亮暗双端均保持清晰可辨的色阶对比，避免回落 `cardBackground` 导致亮色隐形或暗色下陷。
  Color get groupedRowHoverColor => isDarkMode
      ? Color.alphaBlend(
          colors.textPrimary.withValues(alpha: AppOpacity.groupedRowHoverDark),
          colors.elevatedBackground,
        )
      : colors.mutedBackground;

  /// 将半透明前景 [color] 预混合到指定不透明底色 [background] 上，
  /// 用于带阴影或动画插值的表面，防止底部阴影透出半透明背景产生灰黑残影。
  Color flattenOn(Color color, Color background) =>
      color.a < 1.0 ? Color.alphaBlend(color, background) : color;

  /// 将半透明前景 [color] 预混合到当前主题的 `cardBackground` 上。
  Color flattenOnCard(Color color) => flattenOn(color, colors.cardBackground);

  /// 将主题浅描边 (`borderSubtle`) 叠加到任意控件底色 [base] 上，生成标准柔和悬停实色。
  Color hoverOver(Color base) => Color.alphaBlend(colors.borderSubtle, base);

  /// 标准 `mutedBackground` 控件的柔和悬停实色 (`borderSubtle` over `mutedBackground`)。
  Color get mutedHoverColor => hoverOver(colors.mutedBackground);

  /// 在任意表面底色 [base] 上叠加亮暗自适应的 `textPrimary` 中性微悬停实色。
  Color neutralHoverOver(
    Color base, {
    double lightAlpha = AppOpacity.hoverSubtleLight,
    double darkAlpha = AppOpacity.hoverSubtleDark,
  }) => Color.alphaBlend(
    colors.textPrimary.withValues(alpha: isDarkMode ? darkAlpha : lightAlpha),
    base,
  );

  /// 透明底控件（Ghost 按钮 / 透明行 / `InputDecoration.hoverColor` 叠层）统一悬停色：
  /// 亮色轻微压暗、暗色轻微提亮，叠加在任意深浅底面上均保持同向清晰反馈，永不倒挂或隐身。
  Color get ghostHoverColor => colors.textPrimary.withValues(
    alpha: isDarkMode ? AppOpacity.hoverDark : AppOpacity.hoverLight,
  );

  /// `InputDecoration.hoverColor` 统一半透明叠色（由 Flutter `InputDecorator` 自动与 `fillColor` 混合）。
  Color get inputHoverOverlay => ghostHoverColor;

  /// 实底交互控件（按钮 / 下拉框 / 触感表面）统一悬停实色：
  /// 在控件自身底色 [base] 上叠加亮色微暗 / 暗色微亮叠层并合成 100% 不透明实色。
  Color controlHoverOver(Color base) => neutralHoverOver(
    base,
    lightAlpha: AppOpacity.hoverLight,
    darkAlpha: AppOpacity.hoverDark,
  );

  /// 毛玻璃胶囊按钮悬停底色：开启毛玻璃时保持半透明以透出实时 BackdropFilter，
  /// 关闭毛玻璃时回退为实底色阶悬停色。
  Color get glassPillHoverColor {
    if (!isGlassEffectEnabled) {
      return controlHoverOver(
        isDarkMode ? colors.elevatedBackground : colors.cardBackground,
      );
    }
    final baseGlass = colors.cardBackground.withValues(
      alpha: AppGlass.pillAlpha(themeBrightness),
    );
    return Color.alphaBlend(
      colors.textPrimary.withValues(
        alpha: isDarkMode ? AppOpacity.hoverDark : AppOpacity.hoverLight,
      ),
      baseGlass,
    );
  }

  /// 将语义色 [tint] 按指定不透明度 [alpha] 混合到 [surface]（默认 `cardBackground`），
  /// 返回 100% 不透明实色，避免 `AnimatedContainer` 与投影叠加出现脏灰中间帧。
  Color tintSurface(Color tint, {required double alpha, Color? surface}) =>
      Color.alphaBlend(
        tint.withValues(alpha: alpha),
        surface ?? colors.cardBackground,
      );

  /// 将语义色 [tint] 按亮暗主题自适应不透明度混合到 [surface]（默认 `cardBackground`）。
  Color adaptiveTintSurface(
    Color tint, {
    required double lightAlpha,
    required double darkAlpha,
    Color? surface,
  }) => tintSurface(
    tint,
    alpha: isDarkMode ? darkAlpha : lightAlpha,
    surface: surface,
  );

  Color get _shadowTint => isDarkMode ? Colors.black : colors.textPrimary;

  /// L1 控件层轻量双层阴影 (自动响应外观设置中的「界面阴影」强度)
  List<BoxShadow> get shadowControl => AppShadows.control(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// L2 分组/卡片层贴地双层阴影 (自动响应外观设置中的「界面阴影」强度)
  List<BoxShadow> get shadowSurface => AppShadows.surface(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// L2 无框卡片悬停时的轻柔微浮起阴影 (自动响应「界面阴影」强度，关闭阴影时返回空)
  List<BoxShadow> get shadowSurfaceHover => isFlatShadowMode
      ? const <BoxShadow>[]
      : AppShadows.surface(
          _shadowTint,
          brightness: themeBrightness,
          scale: (colors.shadowScale * 1.25).clamp(0.0, 2.0),
        );

  /// L3 主面板层稳重三层阴影 (自动响应外观设置中的「界面阴影」强度)
  List<BoxShadow> get shadowPanel => AppShadows.panel(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 桌面端对话悬浮输入框静息态三层阴影 (略高于普通 L2 卡片，突出悬浮层次，关闭阴影时返回空)
  List<BoxShadow> get shadowComposer => isFlatShadowMode
      ? const <BoxShadow>[]
      : AppShadows.panel(
          _shadowTint,
          brightness: themeBrightness,
          scale: (colors.shadowScale * 1.15).clamp(0.0, 2.0),
        );

  /// 桌面端对话悬浮输入框聚焦态微抬升三层阴影 (无描边聚焦反馈，关闭阴影时返回空)
  List<BoxShadow> get shadowComposerFocused => isFlatShadowMode
      ? const <BoxShadow>[]
      : AppShadows.panel(
          _shadowTint,
          brightness: themeBrightness,
          scale: (colors.shadowScale * 1.45).clamp(0.0, 2.2),
        );

  /// 分段选择器滑块自适应轻量双层阴影 (自动响应「界面阴影」强度)
  List<BoxShadow> get shadowSegmentedThumb => AppShadows.segmentedThumb(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 卡片微弱浮起阴影 (亮暗自适应，自动响应外观设置中的「界面阴影」强度)
  List<BoxShadow> get shadowSubtle => AppShadows.subtle(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 浮动弹出层阴影 (亮暗自适应，自动响应外观设置中的「界面阴影」强度)
  List<BoxShadow> get shadowElevated => AppShadows.elevated(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 模态弹窗阴影 (亮暗自适应)
  List<BoxShadow> get shadowDialog =>
      AppShadows.dialog(_shadowTint, brightness: themeBrightness);

  /// 大画布图片卡片阴影 (亮暗自适应，自动响应「界面阴影」强度)
  List<BoxShadow> get shadowBoardCard => AppShadows.boardCardScaled(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 大画布悬浮工具栏阴影 (亮暗自适应，自动响应「界面阴影」强度)
  List<BoxShadow> get shadowBoardToolbar => AppShadows.boardToolbarScaled(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// 大画布便签卡片阴影 (亮暗自适应，自动响应「界面阴影」强度)
  List<BoxShadow> get shadowBoardNote => AppShadows.boardNoteScaled(
    _shadowTint,
    brightness: themeBrightness,
    scale: colors.shadowScale,
  );

  /// Danbooru 标签分类语义色 (UI 分类色统一事实源)
  ///
  /// 富文本高亮、分类胶囊等一律经此映射取色；general 分类回落正文色。
  Color tagCategoryColor(DanbooruTagCategory category) {
    final palette = colors;
    return switch (category) {
      DanbooruTagCategory.artist => palette.tagArtist,
      DanbooruTagCategory.character => palette.tagCharacter,
      DanbooruTagCategory.copyright => palette.tagCopyright,
      DanbooruTagCategory.meta => palette.tagMeta,
      DanbooruTagCategory.general => palette.textPrimary,
    };
  }
}

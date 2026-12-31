import 'dart:async';

import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/theme/system_accent_color_channel.dart';

/// 应用主题强调色全局单一事实源 (MD3 自适应与系统强调色取色)。
///
/// - 持有来源模式 / 取色方案 / 当前种子色 / 背景模式与阴影强度；
/// - 出厂默认使用系统强调色作为种子色 + 背景跟随强调色柔和微染；
/// - [StudioViewModel.updateConfig] 保存配置后调用 [syncFromConfig]；
/// - 自适应模式下 ViewModel 在选图/生图后调用 [applyAdaptiveSeed] 注入图片主色；
/// - `main.dart` 启动时调用 [initializeSystemAccent] 拉取并监听操作系统强调色；
/// - `main.dart` 根节点监听 [state] 局部重建 `MaterialApp.theme/darkTheme`，
///   主题切换由 MaterialApp 内建 200ms 动画平滑过渡，不经过 `notifyListeners()`。
///
/// 故意不放在 ViewModel/Mixin 上：强调色是应用级 (MaterialApp 根) 状态，
/// 生命周期长于任何一个工作台会话 (与 AppThemeModeController 同构)。
@immutable
class AccentThemeState {
  /// 来源模式
  final AppAccentMode mode;

  /// MD3 取色方案
  final AppAccentVariant variant;

  /// 当前种子色 (defaultBlue 模式下为 null；system 模式下未读取到原生色前可为 null 走兜底种子)
  final Color? seed;

  /// 背景色来源模式 (经典中性 / 跟随强调色微染 / 自定义背景色)
  final AppBackgroundMode backgroundMode;

  /// 自定义亮色画布背景色 (null = 默认暖纸)
  final Color? customLightBackground;

  /// 自定义深色画布背景色 (null = 默认暗灰)
  final Color? customDarkBackground;

  /// 界面表面阴影强度 (关闭 / 轻柔 / 立体)
  final AppShadowIntensity shadowIntensity;

  /// 界面表面 1px 描边开关 (独立于阴影)
  final bool showSurfaceBorders;

  /// 悬浮工具条与操作坞毛玻璃效果开关
  final bool enableGlassEffect;

  /// 玻璃表面主题微染开关
  final bool enableGlassTint;

  /// 玻璃模糊程度
  final AppGlassBlurIntensity glassBlurIntensity;

  /// 玻璃边缘折射与高光强度
  final AppGlassRefractionIntensity glassRefractionIntensity;

  const AccentThemeState({
    required this.mode,
    required this.variant,
    this.seed,
    this.backgroundMode = AppBackgroundMode.followAccent,
    this.customLightBackground,
    this.customDarkBackground,
    this.shadowIntensity = AppShadowIntensity.subtle,
    this.showSurfaceBorders = false,
    this.enableGlassEffect = true,
    this.enableGlassTint = true,
    this.glassBlurIntensity = AppGlassBlurIntensity.balanced,
    this.glassRefractionIntensity = AppGlassRefractionIntensity.standard,
  });

  bool get isAdaptive => mode == AppAccentMode.adaptive;
  bool get isSystem => mode == AppAccentMode.system;

  /// 种子或方案变化才视为状态变化 (mode 变化但种子未定不触发重建)
  AccentThemeState copyWith({
    Color? seed,
    AppAccentVariant? variant,
    AppBackgroundMode? backgroundMode,
    Color? customLightBackground,
    Color? customDarkBackground,
    AppShadowIntensity? shadowIntensity,
    bool? showSurfaceBorders,
    bool? enableGlassEffect,
    bool? enableGlassTint,
    AppGlassBlurIntensity? glassBlurIntensity,
    AppGlassRefractionIntensity? glassRefractionIntensity,
  }) => AccentThemeState(
    mode: mode,
    variant: variant ?? this.variant,
    seed: seed ?? this.seed,
    backgroundMode: backgroundMode ?? this.backgroundMode,
    customLightBackground: customLightBackground ?? this.customLightBackground,
    customDarkBackground: customDarkBackground ?? this.customDarkBackground,
    shadowIntensity: shadowIntensity ?? this.shadowIntensity,
    showSurfaceBorders: showSurfaceBorders ?? this.showSurfaceBorders,
    enableGlassEffect: enableGlassEffect ?? this.enableGlassEffect,
    enableGlassTint: enableGlassTint ?? this.enableGlassTint,
    glassBlurIntensity: glassBlurIntensity ?? this.glassBlurIntensity,
    glassRefractionIntensity:
        glassRefractionIntensity ?? this.glassRefractionIntensity,
  );

  @override
  bool operator ==(Object other) =>
      other is AccentThemeState &&
      other.mode == mode &&
      other.variant == variant &&
      other.seed?.toARGB32() == seed?.toARGB32() &&
      other.backgroundMode == backgroundMode &&
      other.customLightBackground?.toARGB32() ==
          customLightBackground?.toARGB32() &&
      other.customDarkBackground?.toARGB32() ==
          customDarkBackground?.toARGB32() &&
      other.shadowIntensity == shadowIntensity &&
      other.showSurfaceBorders == showSurfaceBorders &&
      other.enableGlassEffect == enableGlassEffect &&
      other.enableGlassTint == enableGlassTint &&
      other.glassBlurIntensity == glassBlurIntensity &&
      other.glassRefractionIntensity == glassRefractionIntensity;

  @override
  int get hashCode => Object.hash(
    mode,
    variant,
    seed?.toARGB32(),
    backgroundMode,
    customLightBackground?.toARGB32(),
    customDarkBackground?.toARGB32(),
    shadowIntensity,
    showSurfaceBorders,
    enableGlassEffect,
    enableGlassTint,
    glassBlurIntensity,
    glassRefractionIntensity,
  );
}

class AppAccentController {
  AppAccentController._();

  /// 全局唯一实例 (应用生命周期级别，永不 dispose)
  static final AppAccentController instance = AppAccentController._();

  /// 最近一次从操作系统获取到的强调色缓存
  Color? _systemSeed;
  bool _systemFetchInFlight = false;

  /// 当前生效的强调色与背景色状态 (出厂默认：系统强调色 + 跟随强调色微染背景)
  final ValueNotifier<AccentThemeState> state = ValueNotifier(
    const AccentThemeState(
      mode: AppAccentMode.system,
      variant: AppAccentVariant.tonalSpot,
      backgroundMode: AppBackgroundMode.followAccent,
    ),
  );

  /// 启动时初始化系统强调色监听并读取一次当前系统强调色。
  Future<void> initializeSystemAccent() async {
    SystemAccentColorChannel.setListener(applySystemSeed);
    await refreshSystemAccent();
  }

  /// 主动向原生侧刷新系统强调色（Windows/macOS/Android/Linux）。
  Future<void> refreshSystemAccent() async {
    if (_systemFetchInFlight) return;
    _systemFetchInFlight = true;
    try {
      final color = await SystemAccentColorChannel.fetchAccentColor();
      if (color != null) {
        applySystemSeed(color);
      }
    } finally {
      _systemFetchInFlight = false;
    }
  }

  /// 系统强调色变化或首次拉取完成后注入（无论当前模式均缓存，切到 system 时立即可用）。
  void applySystemSeed(Color seed) {
    _systemSeed = seed;
    final current = state.value;
    if (!current.isSystem) return;
    if (current.seed?.toARGB32() == seed.toARGB32()) return;
    state.value = AccentThemeState(
      mode: current.mode,
      variant: current.variant,
      seed: seed,
      backgroundMode: current.backgroundMode,
      customLightBackground: current.customLightBackground,
      customDarkBackground: current.customDarkBackground,
      shadowIntensity: current.shadowIntensity,
      showSurfaceBorders: current.showSurfaceBorders,
      enableGlassEffect: current.enableGlassEffect,
      enableGlassTint: current.enableGlassTint,
      glassBlurIntensity: current.glassBlurIntensity,
      glassRefractionIntensity: current.glassRefractionIntensity,
    );
  }

  /// 配置保存/加载后同步；仅状态真正变化时通知。
  void syncFromConfig(AppConfig config) {
    final seedArgb = parseSeedColorText(config.accentSeedColor);
    final lightBgArgb = parseSeedColorText(config.customLightBackgroundColor);
    final darkBgArgb = parseSeedColorText(config.customDarkBackgroundColor);
    final lightBg = lightBgArgb == null ? null : Color(lightBgArgb);
    final darkBg = darkBgArgb == null ? null : Color(darkBgArgb);

    // 跟随系统强调色：使用已缓存的原生系统色；若尚未拉取则后台补查一次
    if (config.accentMode == AppAccentMode.system) {
      final target = AccentThemeState(
        mode: AppAccentMode.system,
        variant: config.accentVariant,
        seed: _systemSeed,
        backgroundMode: config.backgroundMode,
        customLightBackground: lightBg,
        customDarkBackground: darkBg,
        shadowIntensity: config.shadowIntensity,
        showSurfaceBorders: config.showSurfaceBorders,
        enableGlassEffect: config.enableGlassEffect,
        enableGlassTint: config.enableGlassTint,
        glassBlurIntensity: config.glassBlurIntensity,
        glassRefractionIntensity: config.glassRefractionIntensity,
      );
      if (state.value != target) {
        state.value = target;
      }
      if (_systemSeed == null) {
        unawaited(refreshSystemAccent());
      }
      return;
    }

    // 自适应模式保留运行时已提取的种子 (配置里没有“当前图片色”)，
    // 只同步方案与背景色配置变化
    if (config.accentMode == AppAccentMode.adaptive) {
      final current = state.value;
      final target = AccentThemeState(
        mode: AppAccentMode.adaptive,
        variant: config.accentVariant,
        seed: current.isAdaptive ? current.seed : null,
        backgroundMode: config.backgroundMode,
        customLightBackground: lightBg,
        customDarkBackground: darkBg,
        shadowIntensity: config.shadowIntensity,
        showSurfaceBorders: config.showSurfaceBorders,
        enableGlassEffect: config.enableGlassEffect,
        enableGlassTint: config.enableGlassTint,
        glassBlurIntensity: config.glassBlurIntensity,
        glassRefractionIntensity: config.glassRefractionIntensity,
      );
      if (current != target) {
        state.value = target;
      }
      return;
    }

    final target = AccentThemeState(
      mode: config.accentMode,
      variant: config.accentVariant,
      // 默认蓝模式必须忽略持久化的旧种子：
      // 否则切回默认后旧种子仍被注入，看起来“切不回去”
      seed: config.accentMode == AppAccentMode.defaultBlue || seedArgb == null
          ? null
          : Color(seedArgb),
      backgroundMode: config.backgroundMode,
      customLightBackground: lightBg,
      customDarkBackground: darkBg,
      shadowIntensity: config.shadowIntensity,
      showSurfaceBorders: config.showSurfaceBorders,
      enableGlassEffect: config.enableGlassEffect,
      enableGlassTint: config.enableGlassTint,
      glassBlurIntensity: config.glassBlurIntensity,
      glassRefractionIntensity: config.glassRefractionIntensity,
    );
    if (state.value != target) {
      state.value = target;
    }
  }

  /// 自适应模式：注入从当前图片提取的种子色 (非自适应模式忽略)
  void applyAdaptiveSeed(Color seed) {
    final current = state.value;
    if (!current.isAdaptive) return;
    if (current.seed?.toARGB32() == seed.toARGB32()) return;
    state.value = AccentThemeState(
      mode: current.mode,
      variant: current.variant,
      seed: seed,
      backgroundMode: current.backgroundMode,
      customLightBackground: current.customLightBackground,
      customDarkBackground: current.customDarkBackground,
      shadowIntensity: current.shadowIntensity,
      showSurfaceBorders: current.showSurfaceBorders,
      enableGlassEffect: current.enableGlassEffect,
      enableGlassTint: current.enableGlassTint,
      glassBlurIntensity: current.glassBlurIntensity,
      glassRefractionIntensity: current.glassRefractionIntensity,
    );
  }

  /// 测试辅助：复位为出厂默认态（系统强调色 + 跟随强调色微染背景）
  @visibleForTesting
  void resetForTest() {
    _systemSeed = null;
    state.value = const AccentThemeState(
      mode: AppAccentMode.system,
      variant: AppAccentVariant.tonalSpot,
      backgroundMode: AppBackgroundMode.followAccent,
    );
  }
}

/// 应用外观、语言与性能偏好枚举、存储编解码及安全钳制辅助函数。
library;

/// 主题模式偏好 (跟随系统 / 亮色 / 深色)
///
/// 纯 Dart 枚举，不依赖 Flutter Material 的 [ThemeMode]；
/// 由 UI 层负责映射 (见 ui/core/theme/theme_mode_controller.dart)。
/// 阶段 3 颜色清洗完成前出厂默认锁定亮色，避免半黑半白视觉破损。
enum AppThemeModePreference { system, light, dark }

/// 存储字符串 → 枚举 (未知/缺失值一律回退亮色，保持旧行为)
AppThemeModePreference parseThemeModePreference(String? raw) => switch (raw) {
  'system' => AppThemeModePreference.system,
  'dark' => AppThemeModePreference.dark,
  _ => AppThemeModePreference.light,
};

/// 枚举 → 存储字符串
String themeModePreferenceStorage(AppThemeModePreference mode) =>
    switch (mode) {
      AppThemeModePreference.system => 'system',
      AppThemeModePreference.light => 'light',
      AppThemeModePreference.dark => 'dark',
    };

/// 语言偏好 (跟随系统 / 中文 / English)
///
/// 纯 Dart 枚举，不依赖 Flutter 的 [Locale]；
/// 由 UI 层负责映射 (见 ui/core/locale/app_locale_controller.dart)。
enum AppLocalePreference { system, zh, en }

/// 存储字符串 → 枚举 (未知/缺失值一律回退跟随系统，保持旧行为)
AppLocalePreference parseLocalePreference(String? raw) => switch (raw) {
  'zh' => AppLocalePreference.zh,
  'en' => AppLocalePreference.en,
  _ => AppLocalePreference.system,
};

/// 枚举 → 存储字符串
String localePreferenceStorage(AppLocalePreference locale) => switch (locale) {
  AppLocalePreference.system => 'system',
  AppLocalePreference.zh => 'zh',
  AppLocalePreference.en => 'en',
};

/// 主题强调色来源 (跟随系统强调色 / 默认 Notion 蓝 / 跟随当前图片自适应 / 手动指定种子色)
///
/// 纯 Dart 枚举；种子色推导与主题注入见 ui/core/theme/m3_accent_tokens.dart。
enum AppAccentMode { system, defaultBlue, adaptive, manual }

/// 存储字符串 → 枚举 (未知/缺失值默认使用系统强调色作为种子色)
AppAccentMode parseAccentMode(String? raw) => switch (raw) {
  'system' => AppAccentMode.system,
  'default' => AppAccentMode.defaultBlue,
  'adaptive' => AppAccentMode.adaptive,
  'manual' => AppAccentMode.manual,
  _ => AppAccentMode.system,
};

/// 枚举 → 存储字符串
String accentModeStorage(AppAccentMode mode) => switch (mode) {
  AppAccentMode.system => 'system',
  AppAccentMode.defaultBlue => 'default',
  AppAccentMode.adaptive => 'adaptive',
  AppAccentMode.manual => 'manual',
};

/// MD3 动态取色方案 (与 material_color_utilities Variant 一一对应)
///
/// tonalSpot 为 Android 12/13 Material You 默认方案。
enum AppAccentVariant {
  tonalSpot,
  vibrant,
  expressive,
  content,
  neutral,
  monochrome,
  rainbow,
  fruitSalad,
}

/// 存储字符串 → 枚举 (未知/缺失值回退 tonalSpot)
AppAccentVariant parseAccentVariant(String? raw) => switch (raw) {
  'vibrant' => AppAccentVariant.vibrant,
  'expressive' => AppAccentVariant.expressive,
  'content' => AppAccentVariant.content,
  'neutral' => AppAccentVariant.neutral,
  'monochrome' => AppAccentVariant.monochrome,
  'rainbow' => AppAccentVariant.rainbow,
  'fruit_salad' => AppAccentVariant.fruitSalad,
  _ => AppAccentVariant.tonalSpot,
};

/// 枚举 → 存储字符串
String accentVariantStorage(AppAccentVariant variant) => switch (variant) {
  AppAccentVariant.tonalSpot => 'tonal_spot',
  AppAccentVariant.vibrant => 'vibrant',
  AppAccentVariant.expressive => 'expressive',
  AppAccentVariant.content => 'content',
  AppAccentVariant.neutral => 'neutral',
  AppAccentVariant.monochrome => 'monochrome',
  AppAccentVariant.rainbow => 'rainbow',
  AppAccentVariant.fruitSalad => 'fruit_salad',
};

/// 种子色存储文本 (#RRGGBB) → ARGB 整型；非法/空文本返回 null
int? parseSeedColorText(String? raw) {
  if (raw == null) return null;
  final hex = raw.startsWith('#') ? raw.substring(1) : raw;
  if (hex.length != 6) return null;
  final rgb = int.tryParse(hex, radix: 16);
  if (rgb == null) return null;
  return 0xFF000000 | rgb;
}

/// ARGB 整型 → 种子色存储文本 (#RRGGBB)；null 返回 null
String? seedColorText(int? argb) {
  if (argb == null) return null;
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// UI 缩放合法范围 (80% ~ 175%)，与 AppUiZoomController 共用的单一事实源
const double kMinUiZoom = 0.8;
const double kMaxUiZoom = 1.75;

/// UI 缩放安全档位：钳到合法范围并防御 NaN/无穷 (损坏的持久化值回退 1.0)
double clampUiZoomValue(double value) {
  if (value.isNaN || value.isInfinite) return 1.0;
  return value.clamp(kMinUiZoom, kMaxUiZoom).toDouble();
}

/// 帧率上限合法档位（0 = 不限制，正整数 = 目标 FPS）
const List<int> kSupportedMaxFrameRates = [0, 30, 60, 90, 120, 144];
const int kMinFrameRate = 24;
const int kMaxFrameRateLimit = 240;

/// 帧率上限安全档位：0 或负数归一化为 0（不限制），其余钳到 24~240 FPS
int clampMaxFrameRateValue(int value) {
  if (value <= 0) return 0;
  return value.clamp(kMinFrameRate, kMaxFrameRateLimit);
}

/// 界面背景色来源 (经典中性纸本/暗灰 / 跟随强调色柔和微染 / 自定义背景色)
///
/// 纯 Dart 枚举；四层背景与对比度推导见 ui/core/theme/m3_accent_tokens.dart。
enum AppBackgroundMode { defaultNotion, followAccent, custom }

/// 存储字符串 → 枚举 (未知/缺失值默认跟随强调色柔和微染)
AppBackgroundMode parseBackgroundMode(String? raw) => switch (raw) {
  'default' => AppBackgroundMode.defaultNotion,
  'follow_accent' => AppBackgroundMode.followAccent,
  'custom' => AppBackgroundMode.custom,
  _ => AppBackgroundMode.followAccent,
};

/// 枚举 → 存储字符串
String backgroundModeStorage(AppBackgroundMode mode) => switch (mode) {
  AppBackgroundMode.defaultNotion => 'default',
  AppBackgroundMode.followAccent => 'follow_accent',
  AppBackgroundMode.custom => 'custom',
};

/// 界面表面阴影强度 (关闭纯扁平 / 轻柔微投影 / 立体鲜明分界)
enum AppShadowIntensity { off, subtle, elevated }

/// 存储字符串 → 阴影强度枚举 (未知/缺失值回退默认轻柔档)
AppShadowIntensity parseShadowIntensity(String? raw) => switch (raw) {
  'off' => AppShadowIntensity.off,
  'elevated' => AppShadowIntensity.elevated,
  _ => AppShadowIntensity.subtle,
};

/// 阴影强度枚举 → 存储字符串
String shadowIntensityStorage(AppShadowIntensity intensity) =>
    switch (intensity) {
      AppShadowIntensity.off => 'off',
      AppShadowIntensity.subtle => 'subtle',
      AppShadowIntensity.elevated => 'elevated',
    };

/// 玻璃效果模糊程度 (清透 / 平衡 / 磨砂)
enum AppGlassBlurIntensity { clear, balanced, frosted }

/// 存储字符串 → 玻璃模糊程度枚举 (未知/缺失值默认平衡档)
AppGlassBlurIntensity parseGlassBlurIntensity(String? raw) => switch (raw) {
  'clear' => AppGlassBlurIntensity.clear,
  'frosted' => AppGlassBlurIntensity.frosted,
  _ => AppGlassBlurIntensity.balanced,
};

/// 玻璃模糊程度枚举 → 存储字符串
String glassBlurIntensityStorage(AppGlassBlurIntensity intensity) =>
    switch (intensity) {
      AppGlassBlurIntensity.clear => 'clear',
      AppGlassBlurIntensity.balanced => 'balanced',
      AppGlassBlurIntensity.frosted => 'frosted',
    };

/// 玻璃效果边缘折射与定向高光强度 (关闭 / 轻柔 / 标准 / 鲜明)
enum AppGlassRefractionIntensity { off, subtle, standard, vivid }

/// 存储字符串 → 玻璃折射与高光强度枚举 (未知/缺失值默认标准档)
AppGlassRefractionIntensity parseGlassRefractionIntensity(String? raw) =>
    switch (raw) {
      'off' => AppGlassRefractionIntensity.off,
      'subtle' => AppGlassRefractionIntensity.subtle,
      'vivid' => AppGlassRefractionIntensity.vivid,
      _ => AppGlassRefractionIntensity.standard,
    };

/// 玻璃折射与高光强度枚举 → 存储字符串
String glassRefractionIntensityStorage(AppGlassRefractionIntensity intensity) =>
    switch (intensity) {
      AppGlassRefractionIntensity.off => 'off',
      AppGlassRefractionIntensity.subtle => 'subtle',
      AppGlassRefractionIntensity.standard => 'standard',
      AppGlassRefractionIntensity.vivid => 'vivid',
    };

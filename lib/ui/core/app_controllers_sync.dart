import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/locale/app_locale_controller.dart';
import 'package:novelai_harness/ui/core/network/app_network_proxy_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_frame_rate_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme_mode_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';

/// 将全局 [AppConfig] 同步到全部应用级 UI 控制器（主题模式、强调色、动效、触感、语言、缩放、帧率）。
///
/// 供 `main.dart` 启动阶段与 `StudioViewModel.updateConfig` 共用，避免重复维护同步清单。
void syncAppControllersFromConfig(AppConfig config) {
  AppThemeModeController.instance.syncFromConfig(config);
  AppAccentController.instance.syncFromConfig(config);
  AppMotionController.instance.syncFromConfig(config);
  AppHaptics.syncFromConfig(config);
  AppLocaleController.instance.syncFromConfig(config);
  AppUiZoomController.instance.syncFromConfig(config);
  AppFrameRateController.instance.syncFromConfig(config);
  AppNetworkProxyController.instance.syncFromConfig(config);
}

/// 跨特性首次使用引导协调器（零特性依赖）。
///
/// 由应用根入口（`lib/main.dart`）注入“重新打开首次引导”处理器，
/// 使设置页「关于」等模块无需反向依赖 `lib/ui/features/onboarding/` 或 `studio/`。
class AppOnboardingController {
  AppOnboardingController._();

  static final AppOnboardingController instance = AppOnboardingController._();

  Future<void> Function()? _reopenHandler;

  /// 是否已挂载根级重开处理器（纯单元测试环境未挂载时自动隐藏入口或空操作）。
  bool get hasReopenHandler => _reopenHandler != null;

  /// 由根壳层注册重新进入首次使用引导的回调。
  void registerReopenHandler(Future<void> Function()? handler) {
    _reopenHandler = handler;
  }

  /// 触发重新运行首次使用引导流程。
  Future<void> reopenOnboarding() {
    final handler = _reopenHandler;
    if (handler == null) return Future<void>.value();
    return handler();
  }
}

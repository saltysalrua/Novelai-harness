import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_showcase_board_page.dart';
import 'package:novelai_harness/ui/features/settings/widgets/open_source_licenses_page.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 设置页「关于」标签页：
/// 展示应用版本、运行环境、诊断复制与开源许可；
/// 连续点击版本行或顶部徽标 7 次可解锁并直接进入开发者组件与动效自由画板。
class AboutSettingsTab extends StatefulWidget {
  static const String appName = 'NovelAI Harness';
  static const String appVersion = '0.9.0';
  static const String buildNumber = '62';

  final Future<void> Function()? onCloseWindow;

  const AboutSettingsTab({super.key, this.onCloseWindow});

  @override
  State<AboutSettingsTab> createState() => _AboutSettingsTabState();
}

class _AboutSettingsTabState extends State<AboutSettingsTab> {
  static const int _requiredTaps = 7;
  static const int _hintStartTap = 3;
  static const Duration _tapResetWindow = Duration(seconds: 2);
  static const Alignment _toastAlignment = Alignment.topRight;
  static const EdgeInsets _toastMargin = EdgeInsets.fromLTRB(
    AppSpacing.lg,
    AppSpacing.xxl + AppSpacing.xxl + AppSpacing.xsSm,
    AppSpacing.lg,
    AppSpacing.lg,
  );

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  int _tapCount = 0;
  int _logoMotionTrigger = 0;
  bool _developerUnlocked = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  String get _versionText =>
      '${AboutSettingsTab.appVersion} (${AboutSettingsTab.buildNumber})';

  String get _platformLabel {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  String get _buildModeLabel {
    if (kReleaseMode) return 'Release';
    if (kProfileMode) return 'Profile';
    return 'Debug';
  }

  void _handleSecretTap() {
    _resetTimer?.cancel();
    final nextCount = _tapCount + 1;
    setState(() {
      _tapCount = nextCount;
      _logoMotionTrigger++;
    });

    if (nextCount >= _requiredTaps) {
      _tapCount = 0;
      AppHaptics.medium();
      if (!_developerUnlocked) {
        setState(() => _developerUnlocked = true);
      }
      showAppToast(
        context,
        message: context.l10n.aboutDeveloperUnlocked,
        tone: AppToastTone.success,
        alignment: _toastAlignment,
        margin: _toastMargin,
      );
      unawaited(_openDeveloperBoard());
      return;
    }

    if (nextCount >= _hintStartTap) {
      AppHaptics.light();
      final remaining = _requiredTaps - nextCount;
      showAppToast(
        context,
        message: context.l10n.aboutDeveloperTapRemaining(remaining),
        tone: AppToastTone.info,
        alignment: _toastAlignment,
        margin: _toastMargin,
      );
    } else {
      AppHaptics.selection();
    }

    _resetTimer = Timer(_tapResetWindow, () {
      if (mounted && _tapCount != 0) {
        setState(() => _tapCount = 0);
      }
    });
  }

  Future<void> _openDeveloperBoard() {
    return DeveloperShowcaseBoardPage.show(
      context,
      onCloseWindow: widget.onCloseWindow,
    );
  }

  Future<void> _copyDiagnostics() async {
    final zoomPercent = (AppUiZoomController.instance.zoom.value * 100).round();
    final themeLabel = context.isDarkMode ? 'Dark' : 'Light';
    final info = [
      'App: ${AboutSettingsTab.appName} v$_versionText',
      'Platform: $_platformLabel ($_buildModeLabel)',
      'Theme: $themeLabel',
      'UI Zoom: $zoomPercent%',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: info));
    if (!mounted) return;
    AppHaptics.light();
    showAppToast(
      context,
      message: context.l10n.aboutDiagnosticsCopied,
      tone: AppToastTone.success,
      alignment: _toastAlignment,
      margin: _toastMargin,
    );
  }

  void _openLicenses() {
    AppHaptics.light();
    unawaited(
      OpenSourceLicensesPage.show(
        context,
        applicationName: AboutSettingsTab.appName,
        applicationVersion: _versionText,
        onCloseWindow: widget.onCloseWindow,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
          maxContentWidth: SettingsPageMetrics.compactFormMaxWidth,
        );
        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            hPad,
            AppSpacing.lg,
            hPad,
            SettingsPageMetrics.bottomScrollPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部应用身份卡（点击徽标同样计入 7 连击隐藏入口）
              AppSoftContainer(
                padding: const EdgeInsets.all(AppSpacing.xl),
                elevation: AppSurfaceElevation.surface,
                child: Row(
                  children: [
                    AppTactilePressable(
                      key: const ValueKey('about_secret_logo_trigger'),
                      tier: AppTactileTier.button,
                      hapticTier: AppHapticTier.none,
                      focusBorderRadius: BorderRadius.circular(AppRadius.xl),
                      onTap: _handleSecretTap,
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: colors.primaryTint,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                        ),
                        child: Center(
                          child: AppTactileIconMotion(
                            semantic: AppTactileIconSemantic.star,
                            triggerCount: _logoMotionTrigger,
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 28,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AboutSettingsTab.appName,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xsSm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const AppBadge(
                                label: 'v${AboutSettingsTab.appVersion}',
                                variant: AppBadgeVariant.primary,
                                shape: AppBadgeShape.pill,
                                animate: false,
                              ),
                              AppBadge(
                                label: _platformLabel,
                                variant: AppBadgeVariant.neutral,
                                shape: AppBadgeShape.pill,
                                animate: false,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // 应用信息与运行环境（版本行即隐藏的连点 7 次触发器）
              AppSettingGroup(
                title: l10n.aboutSectionAppInfo,
                padding: const EdgeInsets.all(AppSpacing.xs),
                children: [
                  AppGroupedRowTile(
                    key: const ValueKey('about_version_secret_row'),
                    title: l10n.aboutVersionLabel,
                    leadingIcon: Icons.tag_rounded,
                    trailing: Text(
                      _versionText,
                      style: AppTheme.monoStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                    onTap: _handleSecretTap,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

              AppSettingGroup(
                title: l10n.aboutSectionEnvironment,
                padding: const EdgeInsets.all(AppSpacing.xs),
                children: [
                  AppGroupedRowTile(
                    title: l10n.aboutPlatformLabel,
                    leadingIcon: Icons.devices_outlined,
                    trailing: Text(
                      _platformLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutBuildModeLabel,
                    leadingIcon: Icons.build_outlined,
                    trailing: Text(
                      _buildModeLabel,
                      style: AppTheme.monoStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutFrameworkLabel,
                    leadingIcon: Icons.widgets_outlined,
                    trailing: Text(
                      'Flutter · Material 3',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

              // 许可与诊断
              AppSettingGroup(
                title: l10n.aboutSectionLegal,
                padding: const EdgeInsets.all(AppSpacing.xs),
                children: [
                  AppGroupedRowTile(
                    title: l10n.aboutCopyDiagnostics,
                    leadingIcon: Icons.content_copy_rounded,
                    onTap: () => unawaited(_copyDiagnostics()),
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutOpenLicenses,
                    leadingIcon: Icons.description_outlined,
                    onTap: _openLicenses,
                  ),
                ],
              ),

              // 连点 7 次解锁后浮现的开发者画板快捷入口
              AppPanelReveal(
                visible: _developerUnlocked,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  child: AppSettingGroup(
                    title: l10n.aboutDeveloperBoardTitle,
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    children: [
                      AppGroupedRowTile(
                        key: const ValueKey('about_developer_board_entry'),
                        title: l10n.aboutDeveloperBoardTitle,
                        leadingIcon: Icons.developer_board_rounded,
                        trailing: AppActionButton(
                          label: l10n.aboutDeveloperBoardOpen,
                          icon: Icons.open_in_new_rounded,
                          variant: AppActionButtonVariant.tonal,
                          onPressed: () => unawaited(_openDeveloperBoard()),
                        ),
                        onTap: () => unawaited(_openDeveloperBoard()),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

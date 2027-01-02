import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/app_onboarding_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/network/app_network_proxy_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_logo.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/diagnostic_log_viewer_page.dart';
import 'package:novelai_harness/ui/features/settings/widgets/open_source_licenses_page.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 设置页「关于」标签页：
/// 展示应用版本、作者与版权信息、运行环境、诊断复制、诊断日志与存储巡检、开源许可及使用引导；
/// 连续点击版本行或顶部徽标 7 次可在当前会话内解锁开发者画板、设计令牌巡检器与运行时调试工具。
class AboutSettingsTab extends StatefulWidget {
  static const String appName = 'SaltToast';
  static const String appAuthor = 'saltysalrua';
  static const String appCopyright = '© 2026-2027 saltysalrua · MIT';
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '0.9.7',
  );
  static const String buildNumber = String.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: '69',
  );

  /// 会话级开发者工具解锁状态（关闭设置弹窗后保持，重启应用重置）。
  static final ValueNotifier<bool> _sessionDeveloperUnlocked =
      ValueNotifier<bool>(false);

  final Future<void> Function()? onCloseWindow;
  final SettingsController? controller;
  final String configuredImageDir;
  final String configuredWorkspaceDir;
  final AndroidLinuxDistro androidLinuxDistro;
  final String Function()? localMcpStatusBuilder;

  const AboutSettingsTab({
    super.key,
    this.onCloseWindow,
    this.controller,
    this.configuredImageDir = '',
    this.configuredWorkspaceDir = '',
    this.androidLinuxDistro = AndroidLinuxDistro.ubuntu,
    this.localMcpStatusBuilder,
  });

  @override
  State<AboutSettingsTab> createState() => _AboutSettingsTabState();
}

class _AboutSettingsTabState extends State<AboutSettingsTab> {
  static const int _requiredTaps = 7;
  static const int _hintStartTap = 3;
  static const Duration _tapResetWindow = Duration(seconds: 2);
  static const List<double> _uiZoomPresets = <double>[
    0.85,
    1.0,
    1.1,
    1.25,
    1.5,
  ];
  static const List<double> _textScalePresets = <double>[
    0.85,
    1.0,
    1.15,
    1.3,
    1.5,
  ];

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  int _tapCount = 0;
  int _logoMotionTrigger = 0;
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
    if (AboutSettingsTab._sessionDeveloperUnlocked.value) {
      setState(() => _logoMotionTrigger++);
      AppHaptics.light();
      return;
    }

    final nextCount = _tapCount + 1;
    setState(() {
      _tapCount = nextCount;
      _logoMotionTrigger++;
    });

    if (nextCount >= _requiredTaps) {
      _tapCount = 0;
      AppHaptics.medium();
      AboutSettingsTab._sessionDeveloperUnlocked.value = true;
      showAppToast(
        context,
        message: context.l10n.aboutDeveloperUnlocked,
        tone: AppToastTone.success,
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
    return AppDeveloperDebugController.instance.openShowcaseBoard(
      context,
      onCloseWindow: widget.onCloseWindow,
    );
  }

  Future<void> _openDesignTokenInspector() {
    AppHaptics.light();
    return AppDeveloperDebugController.instance.openDesignTokenInspector(
      context,
      onCloseWindow: widget.onCloseWindow,
    );
  }

  static String _formatProxyMetadata(DiagnosticProxySummary summary) {
    final parts = <String>[summary.mode];
    if (summary.displayAddress case final addr? when addr.isNotEmpty) {
      parts.add(addr);
    }
    if (summary.hasOnlySocksProxy) {
      parts.add('socks-only');
    }
    return parts.join(' · ');
  }

  static String? _formatActiveDebugOverrides() {
    final debug = AppDeveloperDebugController.instance;
    if (!debug.hasAnyOverride) return null;
    final flags = <String>[
      if (debug.showPerformanceOverlay.value) 'perfOverlay',
      if (debug.showViewportHud.value) 'viewportHud',
      if (debug.debugRepaintRainbow.value) 'repaintRainbow',
      if (debug.debugPaintSize.value) 'paintSize',
      if (debug.reduceMotionOverride.value case final v?) 'reduceMotion=$v',
      if (debug.boardReduceMotionPreview.value) 'boardReduceMotion',
      if (debug.shadowScaleOverride.value case final v?)
        'shadowScale=${v.toStringAsFixed(2)}',
      if (debug.surfaceBordersOverride.value case final v?) 'surfaceBorders=$v',
      if (debug.glassEffectOverride.value case final v?) 'glassEffect=$v',
      if (debug.uiZoomOverride.value case final v?)
        'uiZoom=${(v * 100).round()}%',
      if (debug.themeModeOverride.value case final v?) 'themeMode=${v.name}',
      if (debug.localeOverride.value case final v?)
        'locale=${v.toLanguageTag()}',
      if (debug.textScaleOverride.value case final v?)
        'textScale=${v.toStringAsFixed(2)}x',
    ];
    return flags.isEmpty ? null : flags.join(', ');
  }

  Map<String, String> _buildRuntimeMetadata(BuildContext context) {
    final zoomPercent =
        (AppDeveloperDebugController.instance.effectiveUiZoom * 100).round();
    final themeLabel = context.isDarkMode ? 'Dark' : 'Light';
    final mediaQuery = MediaQuery.of(context);
    final viewport =
        '${mediaQuery.size.width.round()}x${mediaQuery.size.height.round()} '
        '@${mediaQuery.devicePixelRatio.toStringAsFixed(2)}x';
    final proxySummary =
        AppNetworkProxyController.instance.status.value.diagnosticSummary;
    final localMcpStatus = widget.localMcpStatusBuilder?.call();
    final debugOverrides = _formatActiveDebugOverrides();
    return <String, String>{
      'App': '${AboutSettingsTab.appName} v$_versionText',
      'Platform': '$_platformLabel ($_buildModeLabel)',
      'Theme': themeLabel,
      'UI Zoom': '$zoomPercent%',
      'Viewport': viewport,
      'Proxy': _formatProxyMetadata(proxySummary),
      'Local MCP': ?localMcpStatus,
      'Debug Overrides': ?debugOverrides,
    };
  }

  Future<void> _openDiagnosticViewer() {
    AppHaptics.light();
    return DiagnosticLogViewerPage.show(
      context,
      controller: widget.controller,
      configuredImageDir: widget.configuredImageDir,
      configuredWorkspaceDir: widget.configuredWorkspaceDir,
      androidLinuxDistro: widget.androidLinuxDistro,
      runtimeMetadata: _buildRuntimeMetadata(context),
      runtimeMetadataBuilder: _buildRuntimeMetadata,
      onCloseWindow: widget.onCloseWindow,
    );
  }

  Future<void> _copyDiagnostics() async {
    try {
      final runtimeMetadata = _buildRuntimeMetadata(context);

      String payload;
      final controller = widget.controller;
      if (controller != null) {
        final snapshot = await controller.loadDiagnosticsSnapshot(
          configuredImageDir: widget.configuredImageDir,
          configuredWorkspaceDir: widget.configuredWorkspaceDir,
          androidLinuxDistro: widget.androidLinuxDistro,
          proxySummary:
              AppNetworkProxyController.instance.status.value.diagnosticSummary,
        );
        payload = controller.formatDiagnosticsText(
          runtimeMetadata: runtimeMetadata,
          snapshot: snapshot,
        );
      } else {
        final allLogs = DiagnosticLogger.entries;
        final recentLogs = allLogs.length > 20
            ? allLogs.sublist(allLogs.length - 20)
            : allLogs;
        final lines = <String>[
          for (final entry in runtimeMetadata.entries)
            '${entry.key}: ${DiagnosticLogger.sanitize(entry.value)}',
          'Buffered Logs: ${allLogs.length}',
          for (final entry in recentLogs) entry.redactedFormattedLine,
        ];
        payload = lines.join('\n');
      }

      await Clipboard.setData(ClipboardData(text: payload));
      if (!mounted) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: context.l10n.aboutDiagnosticsCopied,
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AboutSettingsTab',
        operation: 'copyDiagnostics',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.aboutDiagnosticsCopyFailed,
        tone: AppToastTone.error,
      );
    }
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

  Widget _buildRuntimeDebugGroup(BuildContext context) {
    final l10n = context.l10n;
    final debug = AppDeveloperDebugController.instance;

    return ListenableBuilder(
      listenable: debug.listenable,
      builder: (context, _) {
        final currentZoom = debug.uiZoomOverride.value;
        final reduceOverride = debug.reduceMotionOverride.value;
        final shadowOverride = debug.shadowScaleOverride.value;
        final bordersOverride = debug.surfaceBordersOverride.value;
        final glassOverride = debug.glassEffectOverride.value;
        final themeModeOverride = debug.themeModeOverride.value;
        final localeOverride = debug.localeOverride.value;
        final textScaleOverride = debug.textScaleOverride.value;
        double? matchedZoomPreset;
        if (currentZoom != null) {
          for (final preset in _uiZoomPresets) {
            if ((preset - currentZoom).abs() < 0.001) {
              matchedZoomPreset = preset;
              break;
            }
          }
        }
        final dropdownZoomValue = matchedZoomPreset ?? currentZoom ?? 0.0;
        double? matchedTextScalePreset;
        if (textScaleOverride != null) {
          for (final preset in _textScalePresets) {
            if ((preset - textScaleOverride).abs() < 0.001) {
              matchedTextScalePreset = preset;
              break;
            }
          }
        }
        final dropdownTextScaleValue =
            matchedTextScalePreset ?? textScaleOverride ?? 0.0;

        return AppSettingGroup(
          title: l10n.aboutRuntimeDebugSectionTitle,
          padding: const EdgeInsets.all(AppSpacing.xs),
          children: [
            AppSettingTile.switchTile(
              title: l10n.aboutRuntimePerfOverlay,
              value: debug.showPerformanceOverlay.value,
              onChanged: (value) => debug.showPerformanceOverlay.value = value,
            ),
            AppSettingTile.switchTile(
              title: l10n.aboutRuntimeViewportHud,
              value: debug.showViewportHud.value,
              onChanged: (value) => debug.showViewportHud.value = value,
            ),
            if (kDebugMode) ...[
              AppSettingTile.switchTile(
                title: l10n.aboutRuntimeRepaintRainbow,
                value: debug.debugRepaintRainbow.value,
                onChanged: (value) => debug.debugRepaintRainbow.value = value,
              ),
              AppSettingTile.switchTile(
                title: l10n.aboutRuntimePaintSize,
                value: debug.debugPaintSize.value,
                onChanged: (value) => debug.debugPaintSize.value = value,
              ),
            ],
            AppSettingTile(
              title: l10n.aboutRuntimeReduceMotionOverride,
              control: AppSegmentedCardBar<int>(
                selectedValue: switch (reduceOverride) {
                  null => 0,
                  false => 1,
                  true => 2,
                },
                items: [
                  AppSegmentedItem(value: 0, label: l10n.aboutRuntimeFollowApp),
                  AppSegmentedItem(value: 1, label: l10n.commonOff),
                  AppSegmentedItem(value: 2, label: l10n.aboutDebugOn),
                ],
                onValueChanged: (v) {
                  debug.reduceMotionOverride.value = switch (v) {
                    1 => false,
                    2 => true,
                    _ => null,
                  };
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeShadowScaleOverride,
              control: AppDropdown<double>(
                value: shadowOverride ?? -1.0,
                variant: AppDropdownVariant.compact,
                width: 136,
                items: [
                  AppDropdownItem(
                    value: -1.0,
                    label: l10n.aboutRuntimeFollowApp,
                  ),
                  const AppDropdownItem(value: 0.0, label: '0.0×'),
                  const AppDropdownItem(value: 1.0, label: '1.0×'),
                  const AppDropdownItem(value: 1.75, label: '1.75×'),
                ],
                onChanged: (v) {
                  debug.shadowScaleOverride.value = v < 0 ? null : v;
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeSurfaceBordersOverride,
              control: AppSegmentedCardBar<int>(
                selectedValue: switch (bordersOverride) {
                  null => 0,
                  false => 1,
                  true => 2,
                },
                items: [
                  AppSegmentedItem(value: 0, label: l10n.aboutRuntimeFollowApp),
                  AppSegmentedItem(value: 1, label: l10n.commonOff),
                  AppSegmentedItem(value: 2, label: l10n.aboutDebugOn),
                ],
                onValueChanged: (v) {
                  debug.surfaceBordersOverride.value = switch (v) {
                    1 => false,
                    2 => true,
                    _ => null,
                  };
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeGlassEffectOverride,
              control: AppSegmentedCardBar<int>(
                selectedValue: switch (glassOverride) {
                  null => 0,
                  false => 1,
                  true => 2,
                },
                items: [
                  AppSegmentedItem(value: 0, label: l10n.aboutRuntimeFollowApp),
                  AppSegmentedItem(value: 1, label: l10n.commonOff),
                  AppSegmentedItem(value: 2, label: l10n.aboutDebugOn),
                ],
                onValueChanged: (v) {
                  debug.glassEffectOverride.value = switch (v) {
                    1 => false,
                    2 => true,
                    _ => null,
                  };
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeUiZoomPresets,
              control: AppDropdown<double>(
                value: dropdownZoomValue,
                variant: AppDropdownVariant.compact,
                width: 136,
                items: [
                  AppDropdownItem(
                    value: 0.0,
                    label: l10n.aboutRuntimeFollowApp,
                  ),
                  if (currentZoom != null && matchedZoomPreset == null)
                    AppDropdownItem(
                      value: currentZoom,
                      label: '${(currentZoom * 100).round()}%',
                    ),
                  for (final preset in _uiZoomPresets)
                    AppDropdownItem(
                      value: preset,
                      label: '${(preset * 100).round()}%',
                    ),
                ],
                onChanged: (v) {
                  AppHaptics.selection();
                  debug.uiZoomOverride.value = v <= 0 ? null : v;
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeThemeModeOverride,
              control: AppDropdown<int>(
                value: switch (themeModeOverride) {
                  null => 0,
                  ThemeMode.system => 1,
                  ThemeMode.light => 2,
                  ThemeMode.dark => 3,
                },
                variant: AppDropdownVariant.compact,
                width: 136,
                items: [
                  AppDropdownItem(value: 0, label: l10n.aboutRuntimeFollowApp),
                  AppDropdownItem(value: 1, label: l10n.themeModeSystem),
                  AppDropdownItem(value: 2, label: l10n.themeModeLight),
                  AppDropdownItem(value: 3, label: l10n.themeModeDark),
                ],
                onChanged: (v) {
                  AppHaptics.selection();
                  debug.themeModeOverride.value = switch (v) {
                    1 => ThemeMode.system,
                    2 => ThemeMode.light,
                    3 => ThemeMode.dark,
                    _ => null,
                  };
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeLocaleOverride,
              control: AppDropdown<String>(
                value: localeOverride?.languageCode ?? '',
                variant: AppDropdownVariant.compact,
                width: 136,
                items: [
                  AppDropdownItem(value: '', label: l10n.aboutRuntimeFollowApp),
                  const AppDropdownItem(value: 'zh', label: '中文'),
                  const AppDropdownItem(value: 'en', label: 'English'),
                ],
                onChanged: (v) {
                  AppHaptics.selection();
                  debug.localeOverride.value = v.isEmpty ? null : Locale(v);
                },
              ),
            ),
            AppSettingTile(
              title: l10n.aboutRuntimeTextScaleOverride,
              control: AppDropdown<double>(
                value: dropdownTextScaleValue,
                variant: AppDropdownVariant.compact,
                width: 136,
                items: [
                  AppDropdownItem(
                    value: 0.0,
                    label: l10n.aboutRuntimeFollowApp,
                  ),
                  if (textScaleOverride != null &&
                      matchedTextScalePreset == null)
                    AppDropdownItem(
                      value: textScaleOverride,
                      label: '${textScaleOverride.toStringAsFixed(2)}×',
                    ),
                  for (final preset in _textScalePresets)
                    AppDropdownItem(
                      value: preset,
                      label: '${preset.toStringAsFixed(2)}×',
                    ),
                ],
                onChanged: (v) {
                  AppHaptics.selection();
                  debug.textScaleOverride.value = v <= 0 ? null : v;
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: AppActionButton(
                  label: l10n.aboutRuntimeResetAll,
                  icon: Icons.restart_alt_rounded,
                  variant: AppActionButtonVariant.outlined,
                  onPressed: debug.hasAnyOverride
                      ? () {
                          AppHaptics.light();
                          debug.resetAll();
                        }
                      : null,
                ),
              ),
            ),
          ],
        );
      },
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
                      child: SizedBox.square(
                        dimension: 56,
                        child: Center(
                          child: AppTactileIconMotion(
                            semantic: AppTactileIconSemantic.star,
                            triggerCount: _logoMotionTrigger,
                            child: const AppLogo(size: 56),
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
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'v$_versionText · $_platformLabel',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // 应用信息（版本行即隐藏的连点 7 次触发器）
              AppSettingGroup(
                title: l10n.aboutSectionAppInfo,
                padding: const EdgeInsets.all(AppSpacing.xs),
                children: [
                  AppGroupedRowTile(
                    key: const ValueKey('about_version_secret_row'),
                    title: l10n.aboutVersionLabel,
                    leadingIcon: Icons.tag_rounded,
                    valueText: _versionText,
                    showChevron: false,
                    onTap: _handleSecretTap,
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutAuthorLabel,
                    leadingIcon: Icons.person_outline_rounded,
                    valueText: AboutSettingsTab.appAuthor,
                    valueMonospace: false,
                    showChevron: false,
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutCopyrightLabel,
                    leadingIcon: Icons.copyright_rounded,
                    valueText: AboutSettingsTab.appCopyright,
                    valueMonospace: false,
                    showChevron: false,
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
                    valueText: _platformLabel,
                    valueMonospace: false,
                    showChevron: false,
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutBuildModeLabel,
                    leadingIcon: Icons.build_outlined,
                    valueText: _buildModeLabel,
                    showChevron: false,
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutFrameworkLabel,
                    leadingIcon: Icons.widgets_outlined,
                    valueText: 'Flutter · Material 3',
                    valueMonospace: false,
                    showChevron: false,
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
                    showChevron: false,
                    onTap: () => unawaited(_copyDiagnostics()),
                  ),
                  AppGroupedRowTile(
                    key: const ValueKey('about_diagnostic_viewer_entry'),
                    title: l10n.aboutOpenDiagnosticViewer,
                    leadingIcon: Icons.monitor_heart_outlined,
                    onTap: () => unawaited(_openDiagnosticViewer()),
                  ),
                  AppGroupedRowTile(
                    title: l10n.aboutOpenLicenses,
                    leadingIcon: Icons.description_outlined,
                    onTap: _openLicenses,
                  ),
                ],
              ),

              // 使用引导（独立分组：首次配置引导 / 工作台与助手导览）
              if (AppOnboardingController.instance.hasReopenHandler ||
                  AppOnboardingController
                      .instance
                      .hasStartStudioTourHandler) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSettingGroup(
                  title: l10n.aboutSectionGuides,
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  children: [
                    if (AppOnboardingController.instance.hasReopenHandler)
                      AppGroupedRowTile(
                        key: const ValueKey('about_reopen_onboarding_row'),
                        title: l10n.onboardingReopenTitle,
                        leadingIcon: Icons.waving_hand_outlined,
                        onTap: () {
                          AppHaptics.light();
                          unawaited(
                            AppOnboardingController.instance.reopenOnboarding(),
                          );
                        },
                      ),
                    if (AppOnboardingController
                        .instance
                        .hasStartStudioTourHandler)
                      AppGroupedRowTile(
                        key: const ValueKey('about_start_studio_tour_row'),
                        title: l10n.studioTourReopenTitle,
                        leadingIcon: Icons.explore_outlined,
                        onTap: () {
                          AppHaptics.light();
                          unawaited(
                            AppOnboardingController.instance.startStudioTour(),
                          );
                        },
                      ),
                  ],
                ),
              ],

              // 连点 7 次解锁后在当前会话内持久浮现的开发者工具区
              ValueListenableBuilder<bool>(
                valueListenable: AboutSettingsTab._sessionDeveloperUnlocked,
                builder: (context, unlocked, _) {
                  return AppPanelReveal(
                    visible: unlocked,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppSettingGroup(
                            title: l10n.aboutDeveloperBoardTitle,
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            children: [
                              AppGroupedRowTile(
                                key: const ValueKey(
                                  'about_developer_board_entry',
                                ),
                                title: l10n.aboutDeveloperBoardTitle,
                                leadingIcon: Icons.developer_board_rounded,
                                showChevron: false,
                                trailing: AppActionButton(
                                  label: l10n.aboutDeveloperBoardOpen,
                                  icon: Icons.open_in_new_rounded,
                                  variant: AppActionButtonVariant.tonal,
                                  onPressed: () =>
                                      unawaited(_openDeveloperBoard()),
                                ),
                                onTap: () => unawaited(_openDeveloperBoard()),
                              ),
                              AppGroupedRowTile(
                                key: const ValueKey(
                                  'about_design_token_inspector_entry',
                                ),
                                title: l10n.aboutDesignTokenInspectorTitle,
                                leadingIcon: Icons.palette_outlined,
                                showChevron: false,
                                trailing: AppActionButton(
                                  label: l10n.aboutDesignTokenInspectorOpen,
                                  icon: Icons.open_in_new_rounded,
                                  variant: AppActionButtonVariant.outlined,
                                  onPressed: () =>
                                      unawaited(_openDesignTokenInspector()),
                                ),
                                onTap: () =>
                                    unawaited(_openDesignTokenInspector()),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          _buildRuntimeDebugGroup(context),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

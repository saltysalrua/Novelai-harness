import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart';
import 'package:novelai_harness/data/services/window_state_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/app_controllers_sync.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/app_onboarding_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/locale/app_locale_controller.dart';
import 'package:novelai_harness/ui/core/locale/web_document_lang.dart';
import 'package:novelai_harness/ui/core/network/app_network_proxy_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_frame_rate_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_theme_mode_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/widgets/app_title_bar_trailing_controller.dart';
import 'package:novelai_harness/ui/core/widgets/app_viewport_hud.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/developer/developer_showcase_board_page.dart';
import 'package:novelai_harness/ui/developer/token_inspector/design_token_inspector_page.dart';
import 'package:novelai_harness/ui/features/onboarding/views/onboarding_view.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/views/studio_view.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_launcher.dart';
import 'package:window_manager/window_manager.dart';

bool _bundledThirdPartyLicensesRegistered = false;

void _ensureSettingsLauncherRegistered() {
  if (SettingsLauncher.instance.isRegistered) return;
  SettingsLauncher.instance.register(
    onShow: SettingsDialog.show,
    onBuildPreview:
        ({
          Key? key,
          required host,
          int initialTabIndex = SettingsTabIndex.drawing,
          bool previewMode = true,
        }) => SettingsDialog(
          key: key,
          viewModel: host,
          initialTabIndex: initialTabIndex,
          previewMode: previewMode,
        ),
  );
}

void _registerBundledThirdPartyLicenses() {
  if (_bundledThirdPartyLicensesRegistered) return;
  _bundledThirdPartyLicensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    const prootHeader =
        'PRoot Subprocess Binaries Notice\n'
        '================================\n\n'
        'Files:\n'
        '- arm64-v8a/libproot_exec.so, arm64-v8a/libproot_loader.so\n'
        '- x86_64/libproot_exec.so, x86_64/libproot_loader.so\n\n'
        'These standalone executable binaries are packaged in jniLibs so Android 10+\n'
        'extracts them into the application\'s executable nativeLibraryDir. They are\n'
        'invoked exclusively as isolated child processes (via ProcessBuilder) to provide\n'
        'a rootless user-space Linux workspace (Ubuntu Base / Alpine Linux).\n\n'
        'PRoot is licensed under the GNU General Public License v2.0 (GPL-2.0).\n'
        'Upstream source: https://github.com/proot-me/proot (with Android/Termux\n'
        'patches as maintained by https://github.com/termux/proot and packaged for\n'
        'Android by https://github.com/rikkahub/rikkahub).';
    String prootBody = prootHeader;
    try {
      final gplText = await rootBundle.loadString(
        'assets/licenses/GPL-2.0.txt',
      );
      if (gplText.trim().isNotEmpty) {
        prootBody = '$prootHeader\n\n---\n\n${gplText.trim()}';
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LicenseRegistry',
        operation: 'loadGpl2Text',
        error: error,
        stackTrace: stackTrace,
      );
    }
    yield LicenseEntryWithLineBreaks(<String>['PRoot'], prootBody);
    yield const LicenseEntryWithLineBreaks(
      <String>['MiSans'],
      'MiSans Font Notice\n'
      '==================\n\n'
      'Files: MiSans/ttf/MiSans-{Regular,Medium,Demibold,Bold}.ttf\n'
      'Copyright: Xiaomi Inc.\n'
      'License: MiSans Font Intellectual Property License Agreement '
      '(free for commercial use, embedding, and distribution within software; '
      'standalone resale of font files is prohibited).\n'
      'Homepage: https://hyperos.mi.com/font/zh/',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Danbooru Tag Dataset'],
      'Danbooru Tag Dataset Notice\n'
      '===========================\n\n'
      'File: assets/danbooru.tsv.gz\n'
      'Sources:\n'
      '- https://github.com/ffdkj/Danbooru_Tag-Chinese-English-Translation-Table\n'
      '- Danbooru official tag aliases API (https://danbooru.donmai.us/tag_aliases.json)\n\n'
      'Used offline for bilingual tag search and autocomplete.\n'
      'Data remains the property of its respective upstream communities and contributors.',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['T5 / Qwen3.5 Tokenizers'],
      'Bundled Offline Tokenizer Vocabularies Notice\n'
      '=============================================\n\n'
      'Files:\n'
      '- assets/tokenizers/t5_spiece.model (T5 SentencePiece vocabulary, Apache-2.0)\n'
      '- assets/tokenizers/qwen35_bpe.txt.gz (Qwen BPE vocabulary, Apache-2.0)\n\n'
      'Used locally to estimate NovelAI prompt token counts offline.',
    );
  });
}

Future<void> main() async {
  AppWidgetsFlutterBinding.ensureInitialized();
  AppNetworkProxyController.instance.installHttpOverrides();
  AppDeveloperDebugController.instance.registerDeveloperPages(
    openShowcaseBoard: DeveloperShowcaseBoardPage.show,
    openDesignTokenInspector: DesignTokenInspectorPage.show,
  );
  _ensureSettingsLauncherRegistered();
  _registerBundledThirdPartyLicenses();
  DiagnosticLogger.setSink((
    message, {
    required scope,
    required operation,
    required sanitizedError,
    stackTrace,
  }) {
    if (kDebugMode && stackTrace != null) {
      debugPrint('$message\n$stackTrace');
    } else {
      debugPrint(message);
    }
  });
  DiagnosticLogger.setInfoSink((
    message, {
    required scope,
    required operation,
    required sanitizedMessage,
  }) {
    debugPrint(message);
  });

  final isDesktop =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  // 按平台差异化设置 Flutter 全局 ImageCache 预算，避免多张 2K/4K 纹理和流式预览把内存撑爆。
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = isDesktop ? 250 : 50;
  imageCache.maximumSizeBytes = isDesktop ? (128 << 20) : (28 << 20);

  // 启动阶段并行初始化窗口插件、读取窗口几何与全局配置，
  // 避免先 show 空白窗再串行 loadConfig，也避免在 StudioViewModel.init() 重复解析第二遍。
  final bootConfigFuture = _loadAndSyncBootConfig();

  if (isDesktop) {
    final desktopSetup = await Future.wait<Object?>([
      windowManager.ensureInitialized(),
      ConfigService.instance.loadWindowState(),
      bootConfigFuture,
    ]);
    final windowState =
        desktopSetup[1]
            as ({
              double width,
              double height,
              double? posX,
              double? posY,
              bool isMaximized,
            });
    final bootResult = desktopSetup[2] as ({AppConfig? config, Object? error});

    final bool hasValidPosition =
        windowState.posX != null &&
        windowState.posY != null &&
        windowState.posX! >= -200 &&
        windowState.posY! >= -200;

    final windowOptions = WindowOptions(
      size: Size(windowState.width, windowState.height),
      minimumSize: const Size(
        ConfigService.minWindowWidth,
        ConfigService.minWindowHeight,
      ),
      center: !hasValidPosition,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: defaultTargetPlatform == TargetPlatform.macOS,
      title: 'SaltToast',
    );

    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      if (hasValidPosition) {
        await windowManager.setPosition(
          Offset(windowState.posX!, windowState.posY!),
        );
      }
      if (windowState.isMaximized) {
        await windowManager.maximize();
      }
      await windowManager.show();
      await windowManager.focus();
    });

    // 关闭拦截注册不阻塞首帧 runApp。
    unawaited(WindowStateService.instance.initialize());
    _launchApp(bootResult);
  } else {
    final bootResult = await bootConfigFuture;
    _launchApp(bootResult);
  }
}

void _launchApp(({AppConfig? config, Object? error}) bootResult) {
  if (bootResult.error == null) {
    runApp(NovelAiHarnessApp(initialConfig: bootResult.config));
  } else {
    runApp(_BootFailureApp(initialError: bootResult.error));
  }
}

/// 加载启动配置并同步全局控制器：成功返回配置实例供工作台复用，
/// 失败返回原始异常对象供 [_BootFailureApp] 展示诊断信息与降级恢复。
Future<({AppConfig? config, Object? error})> _loadAndSyncBootConfig({
  bool tolerateStorageDirectoryFailure = false,
}) async {
  try {
    final bootConfig = tolerateStorageDirectoryFailure
        ? await ConfigService.instance.loadConfigTolerant()
        : await ConfigService.instance.loadConfig();
    syncAppControllersFromConfig(bootConfig);
    await Future.wait<void>([
      AppAccentController.instance.initializeSystemAccent(),
      AppNetworkProxyController.instance.initialize(),
    ]);
    return (config: bootConfig, error: null);
  } catch (error, stackTrace) {
    DiagnosticLogger.logError(
      scope: 'Boot',
      operation: 'loadAndSyncBootConfig',
      error: error,
      stackTrace: stackTrace,
    );
    return (config: null, error: error);
  }
}

/// 启动配置加载失败的轻量降级页：展示原因提示、Android 存储权限引导、
/// 原地重试以及降级进入工作台能力，避免用户被永久挡在应用门外。
/// 预主题阶段，直接用内置中性色，不依赖未同步的主题控制器。
class _BootFailureApp extends StatefulWidget {
  const _BootFailureApp({this.initialError});

  final Object? initialError;

  @override
  State<_BootFailureApp> createState() => _BootFailureAppState();
}

class _BootFailureAppState extends State<_BootFailureApp> {
  bool _retrying = false;
  bool _requestingPermission = false;
  bool _permissionDenied = false;
  late Object? _error = widget.initialError;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final result = await _loadAndSyncBootConfig();
    if (result.error == null) {
      runApp(NovelAiHarnessApp(initialConfig: result.config));
      return;
    }
    if (mounted) {
      setState(() {
        _error = result.error;
        _retrying = false;
      });
    }
  }

  Future<void> _grantPermission() async {
    if (_requestingPermission) return;
    setState(() => _requestingPermission = true);
    final granted = _permissionDenied
        ? await MediaStoreService.instance.openAppSettings().then(
            (_) => MediaStoreService.instance.hasStoragePermission(),
          )
        : await MediaStoreService.instance.requestStoragePermission();
    if (!mounted) return;
    setState(() {
      _requestingPermission = false;
      _permissionDenied = !granted;
    });
    if (granted) {
      await _retry();
    }
  }

  Future<void> _continueAnyway() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final result = await _loadAndSyncBootConfig(
      tolerateStorageDirectoryFailure: true,
    );
    runApp(NovelAiHarnessApp(initialConfig: result.config));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      home: Builder(
        builder: (context) {
          final l10n = context.l10n;
          return Scaffold(
            backgroundColor: AppChromeColors.bootFailureBackground,
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 44,
                                color: AppChromeColors.bootFailureWarningIcon,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                l10n.bootLoadFailedTitle,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppChromeColors.bootFailureTitleText,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                l10n.bootLoadFailedHint,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppChromeColors.bootFailureHintText,
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppChromeColors
                                        .bootFailureCardBackground,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.md,
                                    ),
                                    border: Border.all(
                                      color:
                                          AppChromeColors.bootFailureCardBorder,
                                    ),
                                  ),
                                  child: SelectableText(
                                    DiagnosticLogger.sanitizeError(_error!),
                                    maxLines: 4,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color:
                                          AppChromeColors.bootFailureErrorText,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton(
                                    onPressed: _retrying ? null : _retry,
                                    child: _retrying
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text(l10n.bootRetry),
                                  ),
                                  if (_isAndroid)
                                    OutlinedButton(
                                      onPressed:
                                          (_retrying || _requestingPermission)
                                          ? null
                                          : _grantPermission,
                                      child: Text(
                                        _permissionDenied
                                            ? l10n.bootOpenSettings
                                            : l10n.bootGrantPermission,
                                      ),
                                    ),
                                  TextButton(
                                    onPressed: _retrying
                                        ? null
                                        : _continueAnyway,
                                    child: Text(l10n.bootContinueAnyway),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class NovelAiHarnessApp extends StatelessWidget {
  const NovelAiHarnessApp({super.key, this.initialConfig});

  final AppConfig? initialConfig;

  static AccentThemeState _resolveEffectiveAccent(
    AccentThemeState base, {
    double? shadowScaleOverride,
    bool? surfaceBordersOverride,
    bool? glassEffectOverride,
  }) {
    if (shadowScaleOverride == null &&
        surfaceBordersOverride == null &&
        glassEffectOverride == null) {
      return base;
    }
    final AppShadowIntensity? shadowIntensityOverride =
        shadowScaleOverride == null
        ? null
        : (shadowScaleOverride <= 0.0
              ? AppShadowIntensity.off
              : (shadowScaleOverride >= 1.5
                    ? AppShadowIntensity.elevated
                    : AppShadowIntensity.subtle));
    return base.copyWith(
      shadowIntensity: shadowIntensityOverride,
      showSurfaceBorders: surfaceBordersOverride,
      enableGlassEffect: glassEffectOverride,
    );
  }

  static ThemeData _applyCustomShadowScaleIfNeeded(
    ThemeData theme,
    double? shadowScaleOverride,
  ) {
    if (shadowScaleOverride == null) return theme;
    final colors = theme.extension<AppColorsExtension>();
    if (colors == null ||
        (colors.shadowScale - shadowScaleOverride).abs() < 0.001) {
      return theme;
    }
    return theme.copyWith(
      extensions: [colors.copyWith(shadowScale: shadowScaleOverride)],
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureSettingsLauncherRegistered();
    final debugController = AppDeveloperDebugController.instance;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppThemeModeController.instance.mode,
      builder: (context, themeMode, _) {
        // 强调色同理：根级局部监听驱动 MaterialApp.theme/darkTheme，
        // MD3 自适应取色切换只重建主题层 (MaterialApp 内建 200ms 平滑切色)
        return ValueListenableBuilder<AccentThemeState>(
          valueListenable: AppAccentController.instance.state,
          builder: (context, accent, _) {
            // 语言同理：根级局部监听驱动 MaterialApp.locale，切换只重建 Localizations 层。
            // null = 跟随系统，交由平台 locale 解析。
            return ValueListenableBuilder<Locale?>(
              valueListenable: AppLocaleController.instance.locale,
              builder: (context, locale, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: AppMotionController.instance.reduceMotion,
                  builder: (context, reduceMotion, _) {
                    return ListenableBuilder(
                      listenable: debugController.listenable,
                      builder: (context, _) {
                        final bool? forcedReduceMotion =
                            debugController.boardReduceMotionPreview.value
                            ? true
                            : debugController.reduceMotionOverride.value;
                        final effectiveReduceMotion =
                            forcedReduceMotion ?? reduceMotion;
                        AppMotion.debugReduceMotionOverride =
                            forcedReduceMotion;
                        final shadowScaleOverride =
                            debugController.shadowScaleOverride.value;
                        final surfaceBordersOverride =
                            debugController.surfaceBordersOverride.value;
                        final glassEffectOverride =
                            debugController.glassEffectOverride.value;
                        final effectiveAccent = _resolveEffectiveAccent(
                          accent,
                          shadowScaleOverride: shadowScaleOverride,
                          surfaceBordersOverride: surfaceBordersOverride,
                          glassEffectOverride: glassEffectOverride,
                        );
                        final lightTheme = _applyCustomShadowScaleIfNeeded(
                          AppTheme.lightThemeFor(effectiveAccent),
                          shadowScaleOverride,
                        );
                        final darkTheme = _applyCustomShadowScaleIfNeeded(
                          AppTheme.darkThemeFor(effectiveAccent),
                          shadowScaleOverride,
                        );
                        final effectiveThemeMode =
                            debugController.themeModeOverride.value ??
                            themeMode;
                        final effectiveLocale =
                            debugController.localeOverride.value ?? locale;
                        final textScaleOverride =
                            debugController.textScaleOverride.value;
                        return MaterialApp(
                          title: 'SaltToast',
                          locale: effectiveLocale,
                          scrollBehavior: const _AppScrollBehavior(),
                          theme: lightTheme,
                          darkTheme: darkTheme,
                          showPerformanceOverlay:
                              debugController.showPerformanceOverlay.value,
                          themeAnimationDuration: effectiveReduceMotion
                              ? Duration.zero
                              : kThemeAnimationDuration,
                          // 阶段 3 主题模式实装：跟随设置页「主题模式」选择器与持久化配置；
                          // MaterialApp 内建 200ms 主题动画平滑过渡，切换只重建主题层不触发全局重绘。
                          themeMode: effectiveThemeMode,
                          localizationsDelegates: const [
                            AppLocalizations.delegate,
                            GlobalMaterialLocalizations.delegate,
                            GlobalWidgetsLocalizations.delegate,
                            GlobalCupertinoLocalizations.delegate,
                          ],
                          supportedLocales: AppLocalizations.supportedLocales,
                          debugShowCheckedModeBanner: false,
                          // Keep the existing Windows accessibility workaround
                          // (#175041, #182444). macOS exposes the application tree;
                          // native bridge limitations and validation are in MACOS.md.
                          // UI 缩放：浏览器式整体缩放 (Ctrl+=/-/0)，布局坐标系缩小后 Transform 放大，
                          // 只重建包裹层，不触发业务树重建。
                          builder: (context, child) {
                            syncWebDocumentLang(
                              Localizations.maybeLocaleOf(context),
                              fallbackLocale:
                                  effectiveLocale ??
                                  WidgetsBinding
                                      .instance
                                      .platformDispatcher
                                      .locale,
                            );
                            // 不可变局部：闭包必须捕获原始 Navigator 子树，
                            // 若捕获可变变量会在赋值后指向自身造成无限嵌套 (栈溢出)
                            final Widget navigatorChild =
                                child ?? const SizedBox.shrink();
                            final mq = MediaQuery.of(context);
                            final effectiveTextScaler =
                                textScaleOverride != null
                                ? TextScaler.linear(textScaleOverride)
                                : mq.textScaler;
                            final activeTextScaleFactor = effectiveTextScaler
                                .scale(1.0);
                            Widget content = ValueListenableBuilder<double>(
                              valueListenable:
                                  AppUiZoomController.instance.zoom,
                              builder: (context, zoom, _) {
                                final effectiveZoom =
                                    debugController.uiZoomOverride.value ??
                                    zoom;
                                final zoomedChild = AppUiZoomScope(
                                  zoom: effectiveZoom,
                                  child: navigatorChild,
                                );
                                if (!debugController.showViewportHud.value) {
                                  return zoomedChild;
                                }
                                return LayoutBuilder(
                                  builder: (hudContext, constraints) {
                                    final hudMq = MediaQuery.of(hudContext);
                                    final baseSize =
                                        constraints.hasBoundedWidth &&
                                            constraints.hasBoundedHeight
                                        ? constraints.biggest
                                        : hudMq.size;
                                    final appLogicalSize = Size(
                                      baseSize.width / effectiveZoom,
                                      baseSize.height / effectiveZoom,
                                    );
                                    final appDpr =
                                        hudMq.devicePixelRatio * effectiveZoom;
                                    return Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        zoomedChild,
                                        MediaQuery.withNoTextScaling(
                                          child: AppViewportHud(
                                            zoom: effectiveZoom,
                                            wideLayoutMinWidth:
                                                StudioView.wideLayoutMinWidth,
                                            viewportSize: appLogicalSize,
                                            devicePixelRatio: appDpr,
                                            textScaleFactor:
                                                activeTextScaleFactor,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                );
                              },
                            );
                            if (!kIsWeb &&
                                defaultTargetPlatform == TargetPlatform.macOS) {
                              // Native traffic lights use macOS logical points, so
                              // keep window chrome outside application UI scaling.
                              content = Column(
                                children: [
                                  ValueListenableBuilder<WidgetBuilder?>(
                                    valueListenable:
                                        AppTitleBarTrailingController
                                            .instance
                                            .trailing,
                                    builder: (context, trailingBuilder, _) =>
                                        CustomTitleBar(
                                          trailing: trailingBuilder?.call(
                                            context,
                                          ),
                                          onCloseWindow: WindowStateService
                                              .instance
                                              .closeWindow,
                                        ),
                                  ),
                                  Expanded(child: content),
                                ],
                              );
                            }
                            content = MediaQuery(
                              data: mq.copyWith(
                                disableAnimations:
                                    forcedReduceMotion ??
                                    (mq.disableAnimations || reduceMotion),
                                textScaler: textScaleOverride != null
                                    ? effectiveTextScaler
                                    : null,
                              ),
                              child: content,
                            );
                            if (!kIsWeb &&
                                defaultTargetPlatform ==
                                    TargetPlatform.windows) {
                              return ExcludeSemantics(child: content);
                            }
                            return content;
                          },
                          home: _AppRootShell(initialConfig: initialConfig),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// 全局滚动行为：关闭桌面端自动注入原生滚动条的默认行为，
/// 仅由真正需要定位/拖拽的长列表显式挂载 [StableScrollbar]。
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// 根壳层：按本机 [AppConfig.onboardingCompleted] 分流首次使用引导与主工作台，
/// 并向 [AppOnboardingController] 注册“重新运行首次使用引导”处理器。
class _AppRootShell extends StatefulWidget {
  const _AppRootShell({this.initialConfig});

  final AppConfig? initialConfig;

  @override
  State<_AppRootShell> createState() => _AppRootShellState();
}

class _AppRootShellState extends State<_AppRootShell> {
  late AppConfig? _config = widget.initialConfig;
  late bool _showOnboarding =
      widget.initialConfig != null &&
      !widget.initialConfig!.onboardingCompleted;
  int _studioEpoch = 0;

  @override
  void initState() {
    super.initState();
    AppOnboardingController.instance.registerReopenHandler(_reopenOnboarding);
  }

  @override
  void dispose() {
    AppOnboardingController.instance.registerReopenHandler(null);
    super.dispose();
  }

  Future<void> _reopenOnboarding() async {
    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst);
    AppConfig latest;
    try {
      latest = await ConfigService.instance.loadConfig();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AppRootShell',
        operation: 'reopenOnboardingLoadConfig',
        error: error,
        stackTrace: stackTrace,
      );
      latest = _config ?? const AppConfig();
    }
    if (!mounted) return;
    setState(() {
      _config = latest;
      _showOnboarding = true;
    });
  }

  void _handleOnboardingCompleted(AppConfig finalConfig) {
    if (!mounted) return;
    setState(() {
      _config = finalConfig;
      _showOnboarding = false;
      _studioEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showOnboarding) {
      return OnboardingView(
        key: ValueKey('onboarding_$_studioEpoch'),
        initialConfig: _config ?? const AppConfig(),
        onCloseWindow: WindowStateService.instance.closeWindow,
        onCompleted: _handleOnboardingCompleted,
      );
    }
    final cfg = _config;
    return StudioView(
      key: ValueKey('studio_$_studioEpoch'),
      initialConfig: cfg,
      autoStartStudioTour:
          cfg != null && cfg.onboardingCompleted && !cfg.studioTourCompleted,
    );
  }
}

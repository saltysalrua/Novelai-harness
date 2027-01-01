import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/network/app_network_proxy_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/zoom_safe_scrollable_selection.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

enum _LogLevelFilter { all, error, info }

/// In-app Sanitized Diagnostic Log & Storage Inspector accessible from About.
class DiagnosticLogViewerPage extends StatefulWidget {
  final SettingsController? controller;
  final String configuredImageDir;
  final String configuredWorkspaceDir;
  final AndroidLinuxDistro androidLinuxDistro;
  final Map<String, String> runtimeMetadata;
  final Map<String, String> Function(BuildContext context)?
  runtimeMetadataBuilder;
  final Future<void> Function()? onCloseWindow;

  const DiagnosticLogViewerPage({
    super.key,
    required this.controller,
    required this.configuredImageDir,
    this.configuredWorkspaceDir = '',
    this.androidLinuxDistro = AndroidLinuxDistro.ubuntu,
    required this.runtimeMetadata,
    this.runtimeMetadataBuilder,
    this.onCloseWindow,
  });

  static Future<void> show(
    BuildContext context, {
    required SettingsController? controller,
    required String configuredImageDir,
    String configuredWorkspaceDir = '',
    AndroidLinuxDistro androidLinuxDistro = AndroidLinuxDistro.ubuntu,
    required Map<String, String> runtimeMetadata,
    Map<String, String> Function(BuildContext context)? runtimeMetadataBuilder,
    Future<void> Function()? onCloseWindow,
  }) {
    return showAppModalPage<void>(
      context: context,
      builder: (_) => DiagnosticLogViewerPage(
        controller: controller,
        configuredImageDir: configuredImageDir,
        configuredWorkspaceDir: configuredWorkspaceDir,
        androidLinuxDistro: androidLinuxDistro,
        runtimeMetadata: runtimeMetadata,
        runtimeMetadataBuilder: runtimeMetadataBuilder,
        onCloseWindow: onCloseWindow,
      ),
    );
  }

  @override
  State<DiagnosticLogViewerPage> createState() =>
      _DiagnosticLogViewerPageState();
}

class _DiagnosticLogViewerPageState extends State<DiagnosticLogViewerPage> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(
    debugLabel: 'diagnostics_search',
  );

  _LogLevelFilter _filter = _LogLevelFilter.all;
  String _query = '';
  List<DiagnosticLogEntry> _entries = DiagnosticLogger.entries;
  AppDiagnosticsSnapshot? _snapshot;
  Future<AppDiagnosticsSnapshot?>? _snapshotLoadFuture;
  bool _loadingSnapshot = false;
  bool _snapshotLoadFailed = false;

  @override
  void initState() {
    super.initState();
    DiagnosticLogger.addListener(_onLogsChanged);
    unawaited(_loadSnapshot());
  }

  @override
  void dispose() {
    DiagnosticLogger.removeListener(_onLogsChanged);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onLogsChanged() {
    if (!mounted) return;
    setState(() => _entries = DiagnosticLogger.entries);
  }

  DiagnosticProxySummary _buildRedactedProxySummary() {
    final status = AppNetworkProxyController.instance.status.value;
    switch (status.mode) {
      case AppProxyMode.direct:
        return const DiagnosticProxySummary(mode: 'direct');
      case AppProxyMode.system:
        final addr = status.activeSystemAddress;
        return DiagnosticProxySummary(
          mode: 'system',
          displayAddress: addr != null && addr.trim().isNotEmpty
              ? DiagnosticLogger.sanitize(addr.trim())
              : null,
          hasOnlySocksProxy: status.hasOnlySocksProxy,
        );
      case AppProxyMode.custom:
        final parsed = parseHttpProxyEndpoint(status.customProxyUrl);
        final display = parsed.endpoint != null
            ? '${parsed.endpoint!.scheme}://${parsed.endpoint!.host}:${parsed.endpoint!.port}'
            : (status.customProxyUrl.trim().isEmpty ? null : '(invalid)');
        return DiagnosticProxySummary(
          mode: 'custom',
          displayAddress: display != null
              ? DiagnosticLogger.sanitize(display)
              : null,
        );
    }
  }

  Future<AppDiagnosticsSnapshot?> _loadSnapshot() {
    final controller = widget.controller;
    if (controller == null) return Future<AppDiagnosticsSnapshot?>.value(null);
    if (_snapshotLoadFuture case final inFlight?) {
      return inFlight;
    }
    if (mounted) {
      setState(() {
        _loadingSnapshot = true;
        _snapshotLoadFailed = false;
      });
    } else {
      _loadingSnapshot = true;
      _snapshotLoadFailed = false;
    }
    final future = () async {
      try {
        final snapshot = await controller.loadDiagnosticsSnapshot(
          configuredImageDir: widget.configuredImageDir,
          configuredWorkspaceDir: widget.configuredWorkspaceDir,
          androidLinuxDistro: widget.androidLinuxDistro,
          proxySummary: _buildRedactedProxySummary(),
        );
        if (mounted) {
          setState(() {
            _snapshot = snapshot;
            _loadingSnapshot = false;
            _snapshotLoadFailed = false;
          });
        } else {
          _snapshot = snapshot;
          _loadingSnapshot = false;
          _snapshotLoadFailed = false;
        }
        return snapshot;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'DiagnosticLogViewerPage',
          operation: 'loadSnapshot',
          error: error,
          stackTrace: stackTrace,
        );
        if (mounted) {
          setState(() {
            _loadingSnapshot = false;
            _snapshotLoadFailed = true;
          });
        } else {
          _loadingSnapshot = false;
          _snapshotLoadFailed = true;
        }
        return _snapshot;
      } finally {
        _snapshotLoadFuture = null;
      }
    }();
    _snapshotLoadFuture = future;
    return future;
  }

  Future<AppDiagnosticsSnapshot?> _ensureSnapshotLoaded() async {
    if (_snapshotLoadFuture case final inFlight?) {
      return inFlight;
    }
    if (_snapshot != null || widget.controller == null) {
      return _snapshot;
    }
    return _loadSnapshot();
  }

  List<DiagnosticLogEntry> get _filteredEntries {
    final normalized = _query.trim().toLowerCase();
    return _entries.reversed
        .where((entry) {
          final levelOk = switch (_filter) {
            _LogLevelFilter.all => true,
            _LogLevelFilter.error => entry.level == DiagnosticLogLevel.error,
            _LogLevelFilter.info => entry.level == DiagnosticLogLevel.info,
          };
          if (!levelOk) return false;
          if (normalized.isEmpty) return true;
          return entry.scope.toLowerCase().contains(normalized) ||
              entry.operation.toLowerCase().contains(normalized) ||
              entry.message.toLowerCase().contains(normalized);
        })
        .toList(growable: false);
  }

  Future<void> _copyText(String text, String successMessage) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: successMessage,
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DiagnosticLogViewerPage',
        operation: 'copyText',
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

  Map<String, String> get _currentRuntimeMetadata =>
      widget.runtimeMetadataBuilder?.call(context) ?? widget.runtimeMetadata;

  String _storageDirLabel(BuildContext context, String key) {
    final l10n = context.l10n;
    return switch (key) {
      'documents' => l10n.aboutLogsStorageDirDocuments,
      'support' => l10n.aboutLogsStorageDirSupport,
      'imageOutput' => l10n.aboutLogsStorageDirImageOutput,
      'sessionLogs' => l10n.aboutLogsStorageDirSessionLogs,
      'codingWorkspace' => l10n.aboutLogsStorageDirCodingWorkspace,
      'androidProotRootfs' => l10n.aboutLogsStorageDirAndroidProotRootfs,
      _ => key,
    };
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _filter = _LogLevelFilter.all;
      _query = '';
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isControlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (isControlOrMeta && event.logicalKey == LogicalKeyboardKey.keyF) {
      _searchFocusNode.requestFocus();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      final primaryContext = FocusManager.instance.primaryFocus?.context;
      final editingText =
          primaryContext?.findAncestorStateOfType<EditableTextState>() != null;
      if (editingText || _searchFocusNode.hasFocus) {
        node.requestFocus();
        return KeyEventResult.handled;
      }
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  Future<void> _copyAllSummary() async {
    final controller = widget.controller;
    final snapshot = await _ensureSnapshotLoaded();
    if (!mounted) return;
    final runtimeMetadata = _currentRuntimeMetadata;
    final text = controller != null
        ? controller.formatDiagnosticsText(
            runtimeMetadata: runtimeMetadata,
            snapshot: snapshot,
            logs: _entries,
          )
        : [
            for (final e in runtimeMetadata.entries)
              '${e.key}: ${DiagnosticLogger.sanitize(e.value)}',
            for (final log in _entries) log.redactedFormattedLine,
          ].join('\n');
    await _copyText(text, context.l10n.aboutDiagnosticsCopied);
  }

  Future<void> _export(DiagnosticExportFormat format) async {
    final controller = widget.controller;
    if (controller == null) return;
    try {
      final snapshot = await _ensureSnapshotLoaded();
      if (!mounted) return;
      final savedPath = await controller.exportDiagnosticsFile(
        format: format,
        runtimeMetadata: _currentRuntimeMetadata,
        snapshot: snapshot,
        logs: _entries,
        dialogTitle: context.l10n.diagnosticsViewerTitle,
      );
      if (!mounted || savedPath == null) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: context.l10n.diagnosticsExported,
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DiagnosticLogViewerPage',
        operation: 'exportDiagnostics',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.diagnosticsExportFailed,
        tone: AppToastTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final filtered = _filteredEntries;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: colors.canvasBackground,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showCustomTitleBar)
              CustomTitleBar(onCloseWindow: widget.onCloseWindow),
            Expanded(
              child: SafeArea(
                top: !showCustomTitleBar,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontalPadding =
                        SettingsPageMetrics.horizontalPadding(
                          constraints.maxWidth,
                          maxContentWidth: SettingsPageMetrics.billMaxWidth,
                        );
                    return ZoomSafeScrollableSelection(
                      controller: _scrollController,
                      child: CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverList.list(
                            children: [
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  horizontalPadding,
                                  AppSpacing.md,
                                  horizontalPadding,
                                  AppSpacing.sm,
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    AppIconButton(
                                      icon: Icons.arrow_back_rounded,
                                      size: 32,
                                      iconSize: 18,
                                      radius: AppRadius.pill,
                                      variant: AppIconButtonVariant.outlined,
                                      tooltip: l10n.close,
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                    ),
                                    Text(
                                      l10n.diagnosticsViewerTitle,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                    AppActionButton(
                                      label: l10n.aboutCopyDiagnostics,
                                      icon: Icons.content_copy_rounded,
                                      variant: AppActionButtonVariant.tonal,
                                      onPressed: () =>
                                          unawaited(_copyAllSummary()),
                                    ),
                                    if (widget.controller != null) ...[
                                      AppActionButton(
                                        label: l10n.diagnosticsExportTxt,
                                        icon: Icons.download_rounded,
                                        variant:
                                            AppActionButtonVariant.outlined,
                                        onPressed: () => unawaited(
                                          _export(DiagnosticExportFormat.txt),
                                        ),
                                      ),
                                      AppActionButton(
                                        label: l10n.diagnosticsExportJson,
                                        icon: Icons.data_object_rounded,
                                        variant:
                                            AppActionButtonVariant.outlined,
                                        onPressed: () => unawaited(
                                          _export(DiagnosticExportFormat.json),
                                        ),
                                      ),
                                    ],
                                    AppActionButton(
                                      label: l10n.diagnosticsClearLogs,
                                      icon: Icons.delete_sweep_outlined,
                                      variant: AppActionButtonVariant.ghost,
                                      onPressed: _entries.isEmpty
                                          ? null
                                          : () {
                                              AppHaptics.light();
                                              DiagnosticLogger.clearEntries();
                                            },
                                    ),
                                  ],
                                ),
                              ),
                              if (_snapshot != null ||
                                  _loadingSnapshot ||
                                  _snapshotLoadFailed)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: horizontalPadding,
                                    vertical: AppSpacing.xs,
                                  ),
                                  child: AppSoftContainer(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    elevation: AppSurfaceElevation.surface,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Wrap(
                                          spacing: AppSpacing.xs,
                                          runSpacing: AppSpacing.xs,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          alignment: WrapAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              l10n.diagnosticsStorageSection,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (_snapshot
                                                    case final snap?) ...[
                                                  Flexible(
                                                    child: AppBadge(
                                                      label:
                                                          '${l10n.diagnosticsSecretStoreHealth}: ${snap.isSecretStoreHealthy ? l10n.diagnosticsSecretStoreHealthy : l10n.diagnosticsSecretStoreWarning}',
                                                      variant:
                                                          snap.isSecretStoreHealthy
                                                          ? AppBadgeVariant
                                                                .success
                                                          : AppBadgeVariant
                                                                .warning,
                                                      shape: AppBadgeShape.pill,
                                                      animate: false,
                                                    ),
                                                  ),
                                                  const SizedBox(
                                                    width: AppSpacing.xs,
                                                  ),
                                                ],
                                                if (widget.controller != null)
                                                  AppIconButton(
                                                    icon: Icons.refresh_rounded,
                                                    size: 28,
                                                    iconSize: 16,
                                                    variant:
                                                        AppIconButtonVariant
                                                            .ghost,
                                                    tooltip: l10n
                                                        .aboutLogsRefreshStorage,
                                                    onPressed: _loadingSnapshot
                                                        ? null
                                                        : () {
                                                            AppHaptics.light();
                                                            unawaited(
                                                              _loadSnapshot(),
                                                            );
                                                          },
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        if (_loadingSnapshot &&
                                            _snapshot == null) ...[
                                          const SizedBox(height: AppSpacing.sm),
                                          for (var i = 0; i < 4; i++)
                                            const Padding(
                                              padding: EdgeInsets.only(
                                                bottom: AppSpacing.xs,
                                              ),
                                              child: AppSkeletonBox(
                                                height: 16,
                                                radius: AppRadius.sm,
                                              ),
                                            ),
                                        ] else if (_snapshotLoadFailed &&
                                            _snapshot == null) ...[
                                          const SizedBox(height: AppSpacing.sm),
                                          Text(
                                            l10n.diagnosticsStorageLoadFailed,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: colors.error,
                                            ),
                                          ),
                                        ] else if (_snapshot
                                            case final snap?) ...[
                                          if (_snapshotLoadFailed) ...[
                                            const SizedBox(
                                              height: AppSpacing.xs,
                                            ),
                                            Text(
                                              l10n.diagnosticsStorageLoadFailed,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: colors.error,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: AppSpacing.sm),
                                          for (final dir in snap.directories)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: AppSpacing.xs,
                                              ),
                                              child: LayoutBuilder(
                                                builder:
                                                    (context, constraints) {
                                                      final compactRow =
                                                          constraints.maxWidth <
                                                          360;
                                                      final labelText = Text(
                                                        _storageDirLabel(
                                                          context,
                                                          dir.key,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: colors
                                                              .textSecondary,
                                                        ),
                                                      );
                                                      final pathText = Text(
                                                        dir.available
                                                            ? dir.path
                                                            : '--',
                                                        maxLines: compactRow
                                                            ? 2
                                                            : 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style:
                                                            AppTheme.monoStyle(
                                                              fontSize: 11,
                                                              color: colors
                                                                  .textPrimary,
                                                            ),
                                                      );
                                                      if (compactRow) {
                                                        return Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            labelText,
                                                            pathText,
                                                          ],
                                                        );
                                                      }
                                                      return Row(
                                                        children: [
                                                          SizedBox(
                                                            width: 132,
                                                            child: labelText,
                                                          ),
                                                          const SizedBox(
                                                            width:
                                                                AppSpacing.xs,
                                                          ),
                                                          Expanded(
                                                            child: pathText,
                                                          ),
                                                        ],
                                                      );
                                                    },
                                              ),
                                            ),
                                          if (snap.secretStoreWarning
                                              case final warning?)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: AppSpacing.xs,
                                              ),
                                              child: Text(
                                                warning,
                                                style: AppTheme.monoStyle(
                                                  fontSize: 11,
                                                  color: colors.warning,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  horizontalPadding,
                                  AppSpacing.sm,
                                  horizontalPadding,
                                  AppSpacing.sm,
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    AppSegmentedPillBar<_LogLevelFilter>(
                                      selectedValue: _filter,
                                      variant: AppPillVariant.soft,
                                      items: [
                                        AppSegmentedItem(
                                          value: _LogLevelFilter.all,
                                          label: l10n.diagnosticsFilterAll,
                                        ),
                                        AppSegmentedItem(
                                          value: _LogLevelFilter.error,
                                          label: l10n.diagnosticsFilterError,
                                        ),
                                        AppSegmentedItem(
                                          value: _LogLevelFilter.info,
                                          label: l10n.diagnosticsFilterInfo,
                                        ),
                                      ],
                                      onValueChanged: (next) =>
                                          setState(() => _filter = next),
                                    ),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 280,
                                      ),
                                      child: AppSearchField(
                                        controller: _searchController,
                                        focusNode: _searchFocusNode,
                                        hintText: l10n.diagnosticsSearchHint,
                                        debounceDuration: const Duration(
                                          milliseconds: 100,
                                        ),
                                        onChanged: (v) =>
                                            setState(() => _query = v),
                                        onClear: () =>
                                            setState(() => _query = ''),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (filtered.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: _entries.isEmpty
                                    ? AppEmptyState(
                                        icon: Icons.article_outlined,
                                        title: l10n.diagnosticsLogsEmpty,
                                        isCompact: true,
                                      )
                                    : AppEmptyState(
                                        icon: Icons.filter_alt_off_outlined,
                                        title: l10n.aboutLogsFilteredEmpty,
                                        isCompact: true,
                                        action: AppActionButton(
                                          label: l10n.aboutLogsResetFilters,
                                          icon: Icons.refresh_rounded,
                                          variant: AppActionButtonVariant.tonal,
                                          onPressed: _resetFilters,
                                        ),
                                      ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                horizontalPadding,
                                AppSpacing.xs,
                                horizontalPadding,
                                AppSpacing.xxl,
                              ),
                              sliver: SliverList.separated(
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppSpacing.xsSm),
                                itemBuilder: (context, index) {
                                  final entry = filtered[index];
                                  final isError =
                                      entry.level == DiagnosticLogLevel.error;
                                  return AppSoftContainer(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    elevation: AppSurfaceElevation.surface,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: AppSpacing.xsSm,
                                          runSpacing: AppSpacing.xs,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            AppBadge(
                                              label: isError ? 'ERROR' : 'INFO',
                                              variant: isError
                                                  ? AppBadgeVariant.error
                                                  : AppBadgeVariant.primary,
                                              shape: AppBadgeShape.pill,
                                              fontSize: 10,
                                              animate: false,
                                            ),
                                            Text(
                                              '[${entry.scope}] ${entry.operation}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              '${entry.timestamp.toUtc().toIso8601String().split('.').first}Z',
                                              style: AppTheme.monoStyle(
                                                fontSize: 10.5,
                                                color: colors.textMuted,
                                              ),
                                            ),
                                            AppIconButton(
                                              icon: Icons.content_copy_rounded,
                                              size: 24,
                                              iconSize: 13,
                                              variant:
                                                  AppIconButtonVariant.ghost,
                                              tooltip:
                                                  l10n.aboutCopyDiagnostics,
                                              onPressed: () => unawaited(
                                                _copyText(
                                                  entry.stackTracePreview !=
                                                          null
                                                      ? '${entry.formattedLine}\n${entry.stackTracePreview}'
                                                      : entry.formattedLine,
                                                  l10n.aboutDiagnosticsCopied,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: AppSpacing.xsSm),
                                        ZoomSafeSelectableItem(
                                          child: Text(
                                            entry.message,
                                            style: AppTheme.monoStyle(
                                              fontSize: 11.5,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ),
                                        if (entry.stackTracePreview
                                            case final stack?) ...[
                                          const SizedBox(height: AppSpacing.xs),
                                          ZoomSafeSelectableItem(
                                            child: Text(
                                              stack,
                                              style: AppTheme.monoStyle(
                                                fontSize: 10.5,
                                                color: colors.textMuted,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

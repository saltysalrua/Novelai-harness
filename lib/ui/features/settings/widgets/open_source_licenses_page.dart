import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show LicenseEntry, LicenseParagraph, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/zoom_safe_scrollable_selection.dart';

part 'licenses/open_source_licenses_detail.dart';
part 'licenses/open_source_licenses_sidebar.dart';

/// 自研开源许可整页视图（完全沿用设置页的 Notion 极简圆润双栏 / 窄屏目录设计语言）
class OpenSourceLicensesPage extends StatefulWidget {
  final String applicationName;
  final String applicationVersion;
  final Future<void> Function()? onCloseWindow;

  const OpenSourceLicensesPage({
    super.key,
    required this.applicationName,
    required this.applicationVersion,
    this.onCloseWindow,
  });

  static Future<void> show(
    BuildContext context, {
    required String applicationName,
    required String applicationVersion,
    Future<void> Function()? onCloseWindow,
  }) {
    return showAppModalPage<void>(
      context: context,
      builder: (_) => OpenSourceLicensesPage(
        applicationName: applicationName,
        applicationVersion: applicationVersion,
        onCloseWindow: onCloseWindow,
      ),
    );
  }

  @override
  State<OpenSourceLicensesPage> createState() => _OpenSourceLicensesPageState();
}

class _OpenSourceLicensesPageState extends State<OpenSourceLicensesPage> {
  static const double _sidebarWidth = 264.0;
  static const double _minPackageItemExtent = 40.0;

  double _packageItemExtentFor(BuildContext context) {
    final scaledTextHeight =
        MediaQuery.textScalerOf(context).scale(13.0) * 1.45;
    final computed =
        scaledTextHeight.ceilToDouble() + AppSpacing.sm * 2 + AppSpacing.xxs;
    return math.max(_minPackageItemExtent, computed);
  }

  late final SmoothWheelScrollController _listScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _detailScrollController =
      SmoothWheelScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'licenses_search');

  List<_PackageLicenseGroup> _allGroups = const [];
  List<_PackageLicenseGroup> _filteredGroups = const [];
  final _LicenseDocumentCache _documentCache = _LicenseDocumentCache();

  String? _selectedPackage;
  String _query = '';
  bool _isLoading = true;
  bool _hasLoadError = false;
  bool _narrowShowingDetail = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLicenses());
  }

  @override
  void dispose() {
    _listScrollController.dispose();
    _detailScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadLicenses() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _hasLoadError = false;
      });
    }
    try {
      final grouped = <String, List<LicenseEntry>>{};
      await for (final entry in LicenseRegistry.licenses) {
        for (final pkg in entry.packages) {
          grouped.putIfAbsent(pkg, () => <LicenseEntry>[]).add(entry);
        }
      }
      final sortedNames = grouped.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      final groups = [
        for (final name in sortedNames)
          _PackageLicenseGroup(packageName: name, rawEntries: grouped[name]!),
      ];
      if (!mounted) return;
      _documentCache.clear();
      final filtered = _query.isEmpty
          ? groups
          : groups
                .where((g) => g.packageName.toLowerCase().contains(_query))
                .toList(growable: false);
      setState(() {
        _allGroups = groups;
        _filteredGroups = filtered;
        _selectedPackage = filtered.isNotEmpty
            ? filtered.first.packageName
            : null;
        _isLoading = false;
        _hasLoadError = false;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OpenSourceLicensesPage',
        operation: 'loadLicenses',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  void _onSearchChanged(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == _query) return;
    final filtered = normalized.isEmpty
        ? _allGroups
        : _allGroups
              .where((g) => g.packageName.toLowerCase().contains(normalized))
              .toList(growable: false);
    final previousSelected = _selectedPackage;
    String? nextSelected = _selectedPackage;
    if (filtered.isNotEmpty &&
        !filtered.any((g) => g.packageName == _selectedPackage)) {
      nextSelected = filtered.first.packageName;
    }
    if (nextSelected != previousSelected &&
        _detailScrollController.hasClients) {
      _detailScrollController.jumpTo(0);
    }
    setState(() {
      _query = normalized;
      _filteredGroups = filtered;
      _selectedPackage = nextSelected;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _onSearchChanged('');
  }

  void _retryLoadLicenses() => unawaited(_loadLicenses());

  void _onCopyLicense(_PackageLicenseGroup group) =>
      unawaited(_copyActiveLicense(group));

  void _closeNarrowDetail() => setState(() => _narrowShowingDetail = false);

  _PackageLicenseGroup? get _activeGroup {
    if (_filteredGroups.isEmpty) return null;
    for (final group in _filteredGroups) {
      if (group.packageName == _selectedPackage) return group;
    }
    return _filteredGroups.first;
  }

  void _selectGroup(_PackageLicenseGroup group, {bool openDetail = false}) {
    if (_selectedPackage != group.packageName) {
      AppHaptics.selection();
      if (_detailScrollController.hasClients) {
        _detailScrollController.jumpTo(0);
      }
    }
    setState(() {
      _selectedPackage = group.packageName;
      if (openDetail) _narrowShowingDetail = true;
    });
  }

  void _moveSelectionBy(int delta) {
    if (_filteredGroups.isEmpty) return;
    final currentIndex = _filteredGroups.indexWhere(
      (g) => g.packageName == _selectedPackage,
    );
    final nextIndex = currentIndex < 0
        ? 0
        : (currentIndex + delta).clamp(0, _filteredGroups.length - 1);
    if (nextIndex == currentIndex) return;
    _selectGroup(_filteredGroups[nextIndex]);
    if (_listScrollController.hasClients) {
      final itemExtent = _packageItemExtentFor(context);
      final position = _listScrollController.position;
      final itemTop = AppSpacing.xs + nextIndex * itemExtent;
      final itemBottom = itemTop + itemExtent;
      final viewTop = position.pixels;
      final viewBottom = viewTop + position.viewportDimension;
      double? targetOffset;
      if (itemTop < viewTop) {
        targetOffset = itemTop - AppSpacing.xs;
      } else if (itemBottom > viewBottom) {
        targetOffset = itemBottom - position.viewportDimension + AppSpacing.xs;
      }
      if (targetOffset != null) {
        unawaited(
          AppMotion.scrollTo(
            _listScrollController,
            targetOffset.clamp(0.0, position.maxScrollExtent),
            context: context,
          ),
        );
      }
    }
  }

  Future<void> _copyActiveLicense(_PackageLicenseGroup group) async {
    try {
      await Clipboard.setData(
        ClipboardData(text: _documentCache.plainTextFor(group)),
      );
      if (!mounted) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: context.l10n.licensesCopied,
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OpenSourceLicensesPage',
        operation: 'copyActiveLicense',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      showAppToast(
        context,
        message: context.l10n.aboutLicensesCopyFailed,
        tone: AppToastTone.error,
      );
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final isControlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (isControlOrMeta && event.logicalKey == LogicalKeyboardKey.keyF) {
      final isNarrow = MediaQuery.sizeOf(context).width < 768;
      if (isNarrow && _narrowShowingDetail) {
        setState(() => _narrowShowingDetail = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _searchFocusNode.requestFocus();
        });
      } else {
        _searchFocusNode.requestFocus();
      }
      return KeyEventResult.handled;
    }

    final primaryContext = FocusManager.instance.primaryFocus?.context;
    final editingText =
        primaryContext?.findAncestorStateOfType<EditableTextState>() != null;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (editingText) {
        node.requestFocus();
        return KeyEventResult.handled;
      }
      final isNarrow = MediaQuery.sizeOf(context).width < 768;
      if (isNarrow && _narrowShowingDetail) {
        setState(() => _narrowShowingDetail = false);
        return KeyEventResult.handled;
      }
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (!editingText && MediaQuery.sizeOf(context).width >= 768) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _moveSelectionBy(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _moveSelectionBy(-1);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  int get _displayedPackageCount =>
      _query.isNotEmpty ? _filteredGroups.length : _allGroups.length;

  Widget _buildPackageListWidget(
    BuildContext context, {
    required bool openDetailOnTap,
  }) {
    return _LicensesPackageList(
      isLoading: _isLoading,
      hasLoadError: _hasLoadError,
      isAllEmpty: _allGroups.isEmpty,
      hasQuery: _query.isNotEmpty,
      filteredGroups: _filteredGroups,
      activePackageName: _activeGroup?.packageName,
      openDetailOnTap: openDetailOnTap,
      scrollController: _listScrollController,
      itemExtent: _packageItemExtentFor(context),
      onSelectGroup: (group) =>
          _selectGroup(group, openDetail: openDetailOnTap),
      onRetry: _retryLoadLicenses,
      onClearSearch: _clearSearch,
    );
  }

  Widget _buildDetailPanelWidget({required bool isNarrow}) {
    final group = _activeGroup;
    return _LicensesDetailPanel(
      isNarrow: isNarrow,
      isLoading: _isLoading,
      hasLoadError: _hasLoadError,
      group: group,
      rows: group != null ? _documentCache.flattenedRowsFor(group) : null,
      scrollController: _detailScrollController,
      emptyOrErrorState: _LicensesEmptyOrErrorState(
        hasLoadError: _hasLoadError,
        isAllEmpty: _allGroups.isEmpty,
        hasQuery: _query.isNotEmpty,
        onRetry: _retryLoadLicenses,
        onClearSearch: _clearSearch,
      ),
      onBack: _closeNarrowDetail,
      onCopy: _onCopyLicense,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isNarrow = MediaQuery.sizeOf(context).width < 768;
    final showCustomTitleBar = context.usesCustomWindowChrome;

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: PopScope<void>(
        canPop: !(isNarrow && _narrowShowingDetail),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && isNarrow && _narrowShowingDetail) {
            setState(() => _narrowShowingDetail = false);
          }
        },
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
                  bottom: isNarrow,
                  child: isNarrow
                      ? _buildNarrowBody(context)
                      : _buildWideBody(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideBody(BuildContext context) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: _sidebarWidth,
          child: _LicensesSidebar(
            applicationName: widget.applicationName,
            applicationVersion: widget.applicationVersion,
            displayedPackageCount: _displayedPackageCount,
            isLoading: _isLoading,
            hasLoadError: _hasLoadError,
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            onSearchChanged: _onSearchChanged,
            onClose: () => Navigator.of(context).pop(),
            packageList: _buildPackageListWidget(
              context,
              openDetailOnTap: false,
            ),
          ),
        ),
        Expanded(
          child: AppSoftContainer(
            margin: const EdgeInsets.fromLTRB(
              0,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            padding: EdgeInsets.zero,
            radius: AppRadius.xl,
            backgroundColor: colors.cardBackground,
            elevation: AppSurfaceElevation.panel,
            clipBehavior: Clip.antiAlias,
            child: _buildDetailPanelWidget(isNarrow: false),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowBody(BuildContext context) {
    final colors = context.colors;
    return AppPageStack(
      index: _narrowShowingDetail ? 1 : 0,
      itemCount: 2,
      itemBuilder: (context, index) => AppSoftContainer(
        margin: const EdgeInsets.all(AppSpacing.sm),
        padding: EdgeInsets.zero,
        radius: AppRadius.xl,
        backgroundColor: colors.cardBackground,
        elevation: AppSurfaceElevation.panel,
        clipBehavior: Clip.antiAlias,
        child: index == 0
            ? _LicensesNarrowDirectory(
                displayedPackageCount: _displayedPackageCount,
                isLoading: _isLoading,
                hasLoadError: _hasLoadError,
                searchController: _searchController,
                searchFocusNode: _searchFocusNode,
                onSearchChanged: _onSearchChanged,
                onClose: () => Navigator.of(context).pop(),
                packageList: _buildPackageListWidget(
                  context,
                  openDetailOnTap: true,
                ),
              )
            : _buildDetailPanelWidget(isNarrow: true),
      ),
    );
  }
}

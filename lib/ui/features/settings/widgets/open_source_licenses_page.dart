import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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

class _PackageLicenseGroup {
  final String packageName;
  final List<LicenseEntry> rawEntries;

  const _PackageLicenseGroup({
    required this.packageName,
    required this.rawEntries,
  });

  int get entryCount => rawEntries.length;
}

sealed class _LicenseDetailRow {
  const _LicenseDetailRow();
}

final class _LicenseCardTopRow extends _LicenseDetailRow {
  final int entryIndex;
  final int totalEntries;

  const _LicenseCardTopRow({
    required this.entryIndex,
    required this.totalEntries,
  });
}

final class _LicenseParagraphRow extends _LicenseDetailRow {
  final LicenseParagraph paragraph;
  final bool isFirstInCard;

  const _LicenseParagraphRow({
    required this.paragraph,
    required this.isFirstInCard,
  });
}

final class _LicenseCardBottomRow extends _LicenseDetailRow {
  final bool hasSpacingBelow;

  const _LicenseCardBottomRow({required this.hasSpacingBelow});
}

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
  final Map<String, List<List<LicenseParagraph>>> _materializedCache = {};
  final Map<String, List<_LicenseDetailRow>> _flattenedRowCache = {};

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
      _materializedCache.clear();
      _flattenedRowCache.clear();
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

  List<List<LicenseParagraph>> _materializeGroup(_PackageLicenseGroup group) {
    return _materializedCache.putIfAbsent(group.packageName, () {
      return [
        for (final entry in group.rawEntries)
          entry.paragraphs.toList(growable: false),
      ];
    });
  }

  List<_LicenseDetailRow> _flattenedRowsFor(_PackageLicenseGroup group) {
    return _flattenedRowCache.putIfAbsent(group.packageName, () {
      final entries = _materializeGroup(group);
      final rows = <_LicenseDetailRow>[];
      for (var i = 0; i < entries.length; i++) {
        rows.add(
          _LicenseCardTopRow(entryIndex: i + 1, totalEntries: entries.length),
        );
        final paragraphs = entries[i];
        for (var p = 0; p < paragraphs.length; p++) {
          rows.add(
            _LicenseParagraphRow(
              paragraph: paragraphs[p],
              isFirstInCard: p == 0,
            ),
          );
        }
        rows.add(
          _LicenseCardBottomRow(hasSpacingBelow: i < entries.length - 1),
        );
      }
      return rows;
    });
  }

  String _plainTextFor(_PackageLicenseGroup group) {
    final entries = _materializeGroup(group);
    final buffer = StringBuffer();
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) buffer.writeln('\n---\n');
      for (final p in entries[i]) {
        buffer.writeln(p.text);
      }
    }
    return buffer.toString().trim();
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
      await Clipboard.setData(ClipboardData(text: _plainTextFor(group)));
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isNarrow = MediaQuery.sizeOf(context).width < 768;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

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
        SizedBox(width: _sidebarWidth, child: _buildSidebar(context)),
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
            child: _buildDetailPanel(context, isNarrow: false),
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
            ? _buildNarrowDirectory(context)
            : _buildDetailPanel(context, isNarrow: true),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.smMd,
            AppSpacing.mdLg,
            AppSpacing.smMd,
            AppSpacing.xsSm,
          ),
          child: _LicensesBackBar(
            title: l10n.aboutOpenLicenses,
            tooltip: l10n.close,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.md,
            AppSpacing.smMd,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.applicationName} ${widget.applicationVersion}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ),
              if (!_isLoading && !_hasLoadError)
                Text(
                  l10n.licensesPackageCount(_displayedPackageCount),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: AppSearchField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: l10n.licensesSearchHint,
            debounceDuration: const Duration(milliseconds: 120),
            onChanged: _onSearchChanged,
            onClear: () => _onSearchChanged(''),
          ),
        ),
        Expanded(child: _buildPackageList(context, openDetailOnTap: false)),
      ],
    );
  }

  Widget _buildNarrowDirectory(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.smMd,
          ),
          child: Row(
            children: [
              AppIconButton(
                icon: Icons.arrow_back_rounded,
                size: 32,
                iconSize: 18,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  l10n.aboutOpenLicenses,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (!_isLoading && !_hasLoadError)
                Text(
                  l10n.licensesPackageCount(_displayedPackageCount),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: AppSearchField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: l10n.licensesSearchHint,
            debounceDuration: const Duration(milliseconds: 120),
            onChanged: _onSearchChanged,
            onClear: () => _onSearchChanged(''),
          ),
        ),
        Expanded(child: _buildPackageList(context, openDetailOnTap: true)),
      ],
    );
  }

  Widget _buildEmptyOrErrorState(BuildContext context) {
    final l10n = context.l10n;
    if (_hasLoadError) {
      return Center(
        child: AppEmptyState(
          icon: Icons.error_outline_rounded,
          title: l10n.licensesLoadError,
          isCompact: true,
          action: AppActionButton(
            label: l10n.licensesRetry,
            icon: Icons.refresh_rounded,
            variant: AppActionButtonVariant.tonal,
            onPressed: () => unawaited(_loadLicenses()),
          ),
        ),
      );
    }
    if (_allGroups.isEmpty) {
      return Center(
        child: AppEmptyState(
          icon: Icons.description_outlined,
          title: l10n.licensesEmptyList,
          isCompact: true,
        ),
      );
    }
    return Center(
      child: AppEmptyState(
        icon: Icons.search_off_rounded,
        title: l10n.licensesEmptySearch,
        isCompact: true,
        action: _query.isNotEmpty
            ? AppActionButton(
                label: l10n.licensesClearSearch,
                icon: Icons.close_rounded,
                variant: AppActionButtonVariant.tonal,
                onPressed: _clearSearch,
              )
            : null,
      ),
    );
  }

  Widget _buildPackageList(
    BuildContext context, {
    required bool openDetailOnTap,
  }) {
    final colors = context.colors;

    if (_isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          children: [
            for (var i = 0; i < 8; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.sm),
                child: AppSkeletonBox(height: 36, radius: AppRadius.lg),
              ),
          ],
        ),
      );
    }

    if (_hasLoadError || _filteredGroups.isEmpty) {
      return _buildEmptyOrErrorState(context);
    }

    final activeName = _activeGroup?.packageName;
    return Stack(
      children: [
        ListView.builder(
          controller: _listScrollController,
          itemExtent: _packageItemExtentFor(context),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.smMd,
            AppSpacing.xs,
            AppSpacing.smMd,
            AppSpacing.lg,
          ),
          itemCount: _filteredGroups.length,
          itemBuilder: (context, index) {
            final group = _filteredGroups[index];
            final isSelected =
                !openDetailOnTap && group.packageName == activeName;
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: AppTactileSurface(
                tier: AppTactileTier.row,
                hapticTier: AppHapticTier.none,
                semanticButton: true,
                semanticSelected: isSelected,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                backgroundColor: isSelected
                    ? colors.primaryTint
                    : Colors.transparent,
                hoverColor: isSelected
                    ? colors.primaryTint
                    : colors.mutedBackground.withValues(
                        alpha: AppOpacity.mutedHover,
                      ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                onTap: () => _selectGroup(group, openDetail: openDetailOnTap),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        group.packageName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                    Text(
                      '${group.entryCount}',
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: isSelected ? colors.primary : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AppEdgeScrim.smooth(
            side: AppEdgeScrimSide.top,
            height: AppEdgeScrim.heightXs,
            scrimColor: openDetailOnTap
                ? colors.cardBackground
                : colors.canvasBackground,
          ),
        ),
      ],
    );
  }

  Widget _buildDetailHeader(
    BuildContext context, {
    required bool isNarrow,
    required _PackageLicenseGroup? group,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;

    if (isNarrow) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AppIconButton(
              icon: Icons.arrow_back_rounded,
              size: 32,
              iconSize: 18,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.outlined,
              tooltip: l10n.aboutOpenLicenses,
              onPressed: () => setState(() => _narrowShowingDetail = false),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppTextSwap(
                    text: group?.packageName ?? l10n.aboutOpenLicenses,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    distance: AppMotionDistances.micro,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  if (group != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      l10n.licensesEntryCount(group.entryCount),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (group != null) ...[
              const SizedBox(width: AppSpacing.sm),
              AppIconButton(
                icon: Icons.content_copy_rounded,
                size: 32,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.licensesCopyAll,
                onPressed: () => unawaited(_copyActiveLicense(group)),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxl,
        AppSpacing.lg,
        AppSpacing.xxl,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: AppTextSwap(
                    text: group?.packageName ?? l10n.aboutOpenLicenses,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    distance: AppMotionDistances.micro,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (group != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    l10n.licensesEntryCount(group.entryCount),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (group != null) ...[
            const SizedBox(width: AppSpacing.sm),
            AppActionButton(
              label: l10n.licensesCopyAll,
              icon: Icons.content_copy_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => unawaited(_copyActiveLicense(group)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDetailPanel(BuildContext context, {required bool isNarrow}) {
    final group = _activeGroup;
    final rows = group != null ? _flattenedRowsFor(group) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDetailHeader(context, isNarrow: isNarrow, group: group),
        Expanded(
          child: Stack(
            children: [
              if (_isLoading)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                    vertical: AppSpacing.md,
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSkeletonBox(width: 220, height: 18),
                      SizedBox(height: AppSpacing.md),
                      AppSkeletonBox(height: 12),
                      SizedBox(height: AppSpacing.sm),
                      AppSkeletonBox(height: 12),
                      SizedBox(height: AppSpacing.sm),
                      AppSkeletonBox(width: 280, height: 12),
                    ],
                  ),
                )
              else if (_hasLoadError || group == null || rows == null)
                _buildEmptyOrErrorState(context)
              else
                ZoomSafeScrollableSelection(
                  controller: _detailScrollController,
                  child: ListView.builder(
                    controller: _detailScrollController,
                    padding: EdgeInsets.fromLTRB(
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.md,
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.xxl,
                    ),
                    itemCount: rows.length,
                    itemBuilder: (context, index) => ZoomSafeSelectableItem(
                      child: _VirtualizedLicenseDetailItem(row: rows[index]),
                    ),
                  ),
                ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AppEdgeScrim.smooth(
                  side: AppEdgeScrimSide.top,
                  height: AppEdgeScrim.heightMd,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VirtualizedLicenseDetailItem extends StatelessWidget {
  final _LicenseDetailRow row;

  const _VirtualizedLicenseDetailItem({required this.row});

  BorderSide _cardBorderSide(BuildContext context) {
    final color = context.surfaceBorderColor ?? context.colors.borderSubtle;
    return BorderSide(color: color, width: 1);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = _cardBorderSide(context);

    return switch (row) {
      _LicenseCardTopRow(
        entryIndex: final entryIndex,
        totalEntries: final totalEntries,
      ) =>
        Container(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            totalEntries > 1 ? AppSpacing.smMd : 0,
          ),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.lg),
            ),
            border: Border(top: side, left: side, right: side),
          ),
          child: totalEntries > 1
              ? Row(
                  children: [
                    Text(
                      '#$entryIndex',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      _LicenseParagraphRow(
        paragraph: final paragraph,
        isFirstInCard: final isFirstInCard,
      ) =>
        _buildParagraphRow(
          context,
          paragraph,
          isFirstInCard: isFirstInCard,
          side: side,
        ),
      _LicenseCardBottomRow(hasSpacingBelow: final hasSpacingBelow) => Padding(
        padding: EdgeInsets.only(bottom: hasSpacingBelow ? AppSpacing.md : 0),
        child: Container(
          height: AppSpacing.lg,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(AppRadius.lg),
            ),
            border: Border(bottom: side, left: side, right: side),
          ),
        ),
      ),
    };
  }

  Widget _buildParagraphRow(
    BuildContext context,
    LicenseParagraph paragraph, {
    required bool isFirstInCard,
    required BorderSide side,
  }) {
    final colors = context.colors;
    final isCentered = paragraph.indent == LicenseParagraph.centeredIndent;
    final indentFactor = paragraph.indent > 0
        ? paragraph.indent.clamp(0, 4)
        : 0;

    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg + indentFactor * AppSpacing.md,
        isFirstInCard ? 0 : AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        border: Border(left: side, right: side),
      ),
      child: Text(
        paragraph.text,
        textAlign: isCentered ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: isCentered ? 13 : 12.5,
          height: 1.6,
          fontWeight: isCentered ? FontWeight.w600 : FontWeight.w400,
          color: isCentered ? colors.textPrimary : colors.textSecondary,
        ),
      ),
    );
  }
}

class _LicensesBackBar extends StatefulWidget {
  final String title;
  final String tooltip;
  final VoidCallback onTap;

  const _LicensesBackBar({
    required this.title,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_LicensesBackBar> createState() => _LicensesBackBarState();
}

class _LicensesBackBarState extends State<_LicensesBackBar> {
  bool _hovered = false;
  int _hoverTrigger = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() {
          _hovered = true;
          _hoverTrigger++;
        }),
        onExit: (_) => setState(() => _hovered = false),
        child: AppTactilePressable(
          tier: AppTactileTier.row,
          hapticTier: AppHapticTier.light,
          focusBorderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: _hovered
                  ? colors.mutedBackground.withValues(
                      alpha: AppOpacity.mutedHover,
                    )
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTactileIconMotion(
                  semantic: AppTactileIconSemantic.none,
                  triggerCount: _hoverTrigger,
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 16,
                    color: _hovered ? colors.primary : colors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

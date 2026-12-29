import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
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

class _PackageLicenseGroup {
  final String packageName;
  final List<List<LicenseParagraph>> entries;

  const _PackageLicenseGroup({
    required this.packageName,
    required this.entries,
  });

  String toPlainText() {
    final buffer = StringBuffer();
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) buffer.writeln('\n---\n');
      for (final p in entries[i]) {
        buffer.writeln(p.text);
      }
    }
    return buffer.toString().trim();
  }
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
    AppTooltipCoordinator.dismissAll();
    final navigator = Navigator.of(context, rootNavigator: true);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: navigator.context,
    );
    return navigator.push<void>(
      PageRouteBuilder<void>(
        transitionDuration: AppMotion.shouldReduceMotion(context)
            ? Duration.zero
            : AppMotionDurations.fast,
        reverseTransitionDuration: AppMotion.shouldReduceMotion(context)
            ? Duration.zero
            : AppMotionDurations.quick,
        pageBuilder: (ctx, _, _) => capturedThemes.wrap(
          OpenSourceLicensesPage(
            applicationName: applicationName,
            applicationVersion: applicationVersion,
            onCloseWindow: onCloseWindow,
          ),
        ),
        transitionsBuilder: (ctx, animation, _, child) {
          if (AppMotion.shouldReduceMotion(ctx)) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: AppMotionCurves.smoothOut,
            reverseCurve: AppMotionCurves.closeEaseReverse,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: AppMotionScales.modal,
                end: 1.0,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<OpenSourceLicensesPage> createState() => _OpenSourceLicensesPageState();
}

class _OpenSourceLicensesPageState extends State<OpenSourceLicensesPage> {
  static const double _sidebarWidth = 264.0;
  static const Alignment _toastAlignment = Alignment.topRight;
  static const EdgeInsets _toastMargin = EdgeInsets.fromLTRB(
    AppSpacing.lg,
    AppSpacing.xxl + AppSpacing.xxl + AppSpacing.xsSm,
    AppSpacing.lg,
    AppSpacing.lg,
  );

  late final SmoothWheelScrollController _listScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _detailScrollController =
      SmoothWheelScrollController();
  final TextEditingController _searchController = TextEditingController();

  List<_PackageLicenseGroup> _allGroups = const [];
  List<_PackageLicenseGroup> _filteredGroups = const [];
  String? _selectedPackage;
  String _query = '';
  bool _isLoading = true;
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
    super.dispose();
  }

  Future<void> _loadLicenses() async {
    final grouped = <String, List<List<LicenseParagraph>>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final paragraphs = entry.paragraphs.toList(growable: false);
      for (final pkg in entry.packages) {
        grouped.putIfAbsent(pkg, () => []).add(paragraphs);
      }
    }
    final sortedNames = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final groups = [
      for (final name in sortedNames)
        _PackageLicenseGroup(packageName: name, entries: grouped[name]!),
    ];
    if (!mounted) return;
    setState(() {
      _allGroups = groups;
      _filteredGroups = groups;
      _selectedPackage = groups.isNotEmpty ? groups.first.packageName : null;
      _isLoading = false;
    });
  }

  void _onSearchChanged(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == _query) return;
    final filtered = normalized.isEmpty
        ? _allGroups
        : _allGroups
              .where((g) => g.packageName.toLowerCase().contains(normalized))
              .toList(growable: false);
    setState(() {
      _query = normalized;
      _filteredGroups = filtered;
      if (filtered.isNotEmpty &&
          !filtered.any((g) => g.packageName == _selectedPackage)) {
        _selectedPackage = filtered.first.packageName;
      }
    });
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

  Future<void> _copyActiveLicense(_PackageLicenseGroup group) async {
    await Clipboard.setData(ClipboardData(text: group.toPlainText()));
    if (!mounted) return;
    AppHaptics.light();
    showAppToast(
      context,
      message: context.l10n.licensesCopied,
      tone: AppToastTone.success,
      alignment: _toastAlignment,
      margin: _toastMargin,
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final primaryContext = FocusManager.instance.primaryFocus?.context;
    final editingText =
        primaryContext?.findAncestorStateOfType<EditableTextState>() != null;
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
                child: isNarrow
                    ? _buildNarrowBody(context)
                    : _buildWideBody(context),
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
              if (!_isLoading)
                AppBadge(
                  label: l10n.licensesPackageCount(_allGroups.length),
                  variant: AppBadgeVariant.neutral,
                  shape: AppBadgeShape.pill,
                  fontSize: 10.5,
                  animate: false,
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
                variant: AppIconButtonVariant.tonal,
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
              if (!_isLoading)
                AppBadge(
                  label: l10n.licensesPackageCount(_allGroups.length),
                  variant: AppBadgeVariant.neutral,
                  shape: AppBadgeShape.pill,
                  animate: false,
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

  Widget _buildPackageList(
    BuildContext context, {
    required bool openDetailOnTap,
  }) {
    final l10n = context.l10n;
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

    if (_filteredGroups.isEmpty) {
      return Center(
        child: AppEmptyState(
          icon: Icons.search_off_rounded,
          title: l10n.licensesEmptySearch,
          isCompact: true,
        ),
      );
    }

    final activeName = _activeGroup?.packageName;
    return ListView.builder(
      controller: _listScrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.smMd,
        AppSpacing.xs,
        AppSpacing.smMd,
        AppSpacing.lg,
      ),
      itemCount: _filteredGroups.length,
      itemBuilder: (context, index) {
        final group = _filteredGroups[index];
        final isSelected = !openDetailOnTap && group.packageName == activeName;
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
          child: AppTactileSurface(
            tier: AppTactileTier.row,
            hapticTier: AppHapticTier.none,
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
                      color: isSelected ? colors.primary : colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xsSm),
                Text(
                  '${group.entries.length}',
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
    );
  }

  Widget _buildDetailPanel(BuildContext context, {required bool isNarrow}) {
    final l10n = context.l10n;
    final colors = context.colors;
    final group = _activeGroup;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            isNarrow ? AppSpacing.lg : AppSpacing.xxl,
            AppSpacing.lg,
            isNarrow ? AppSpacing.lg : AppSpacing.xxl,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              if (isNarrow) ...[
                AppIconButton(
                  icon: Icons.arrow_back_rounded,
                  size: 32,
                  iconSize: 18,
                  radius: AppRadius.pill,
                  variant: AppIconButtonVariant.tonal,
                  tooltip: l10n.aboutOpenLicenses,
                  onPressed: () => setState(() => _narrowShowingDetail = false),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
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
                          fontSize: isNarrow ? 17 : 20,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (group != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      AppBadge(
                        label: l10n.licensesEntryCount(group.entries.length),
                        variant: AppBadgeVariant.primary,
                        shape: AppBadgeShape.pill,
                        animate: false,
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
        ),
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
              else if (group == null)
                Center(
                  child: AppEmptyState(
                    icon: Icons.description_outlined,
                    title: l10n.licensesEmptySearch,
                    isCompact: true,
                  ),
                )
              else
                SelectionArea(
                  child: ListView.separated(
                    controller: _detailScrollController,
                    padding: EdgeInsets.fromLTRB(
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.md,
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.xxl,
                    ),
                    itemCount: group.entries.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.md),
                    itemBuilder: (context, index) => _LicenseEntryCard(
                      index: index + 1,
                      total: group.entries.length,
                      paragraphs: group.entries[index],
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

class _LicenseEntryCard extends StatelessWidget {
  final int index;
  final int total;
  final List<LicenseParagraph> paragraphs;

  const _LicenseEntryCard({
    required this.index,
    required this.total,
    required this.paragraphs,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.lg),
      radius: AppRadius.lg,
      backgroundColor: colors.elevatedBackground,
      elevation: AppSurfaceElevation.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (total > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
              child: Row(
                children: [
                  AppBadge(
                    label: '#$index',
                    variant: AppBadgeVariant.neutral,
                    shape: AppBadgeShape.pill,
                    fontSize: 10.5,
                    animate: false,
                  ),
                ],
              ),
            ),
          for (var i = 0; i < paragraphs.length; i++)
            _buildParagraph(context, paragraphs[i], isFirst: i == 0),
        ],
      ),
    );
  }

  Widget _buildParagraph(
    BuildContext context,
    LicenseParagraph paragraph, {
    required bool isFirst,
  }) {
    final colors = context.colors;
    final isCentered = paragraph.indent == LicenseParagraph.centeredIndent;
    final indentFactor = paragraph.indent > 0
        ? paragraph.indent.clamp(0, 4)
        : 0;

    return Padding(
      padding: EdgeInsets.only(
        top: isFirst ? 0 : AppSpacing.sm,
        left: indentFactor * AppSpacing.md,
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
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Semantics(
      container: true,
      button: true,
      label: widget.tooltip,
      child: AppTooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: AppTactilePressable(
              tier: AppTactileTier.button,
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
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: _isHovered
                      ? colors.mutedBackground.withValues(alpha: 0.7)
                      : colors.mutedBackground.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: AppIconLabel(
                  leading: Icon(
                    Icons.arrow_back_rounded,
                    size: 17,
                    color: _isHovered
                        ? colors.textPrimary
                        : colors.textSecondary,
                  ),
                  label: widget.title,
                  gap: AppSpacing.smMd,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

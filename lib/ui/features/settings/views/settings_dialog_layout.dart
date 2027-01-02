part of 'settings_dialog.dart';

extension _SettingsDialogLayout on _SettingsDialogState {
  /// 窄屏设置目录首页：无框圆角主卡片 + 三大领域分组直达，彻底取代拥挤的横向胶囊条。
  Widget _buildNarrowDirectoryView(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return AppSoftContainer(
      margin: const EdgeInsets.all(AppSpacing.sm),
      padding: EdgeInsets.zero,
      radius: AppRadius.xl,
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.panel,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.md,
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
                  onPressed: () {
                    AppTooltipCoordinator.dismissAll();
                    unawaited(_handleExitRequest());
                  },
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.settings,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xxl * 3 + AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var groupIndex = 0;
                    groupIndex < _SettingsDialogState._desktopNavGroups.length;
                    groupIndex++
                  ) ...[
                    if (groupIndex > 0) const SizedBox(height: AppSpacing.lg),
                    AppSettingGroup(
                      title: _SettingsDialogState._desktopNavGroups[groupIndex]
                          .labelOf(l10n),
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      children: [
                        for (final i
                            in _SettingsDialogState
                                ._desktopNavGroups[groupIndex]
                                .tabIndices)
                          AppGroupedRowTile(
                            key: ValueKey('settings_narrow_dir_tab_$i'),
                            title: _SettingsDialogState._settingsTabLabel(
                              l10n,
                              i,
                            ),
                            leadingIcon:
                                _SettingsDialogState._settingsTabIcons[i],
                            onTap: () {
                              if (i == SettingsDialog.modelsTabIndex &&
                                  _modelsShowingProvidersNotifier.value) {
                                _modelsShowingProvidersNotifier.value = false;
                              }
                              _mutateState(() {
                                _activeTabIndex = i;
                                _narrowShowingDetail = true;
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 窄屏设置分页内页：返回目录标头 + 分组胶囊 + 等宽无框页内分段条 + 保活分页内容。
  Widget _buildNarrowDetailView(
    BuildContext context, {
    required Widget pageStack,
    required Widget topScrollFadeScrim,
    required Widget? narrowSegmentBar,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    final title = _SettingsDialogState._settingsTabLabel(l10n, _activeTabIndex);

    return AppSoftContainer(
      margin: const EdgeInsets.all(AppSpacing.sm),
      padding: EdgeInsets.zero,
      radius: AppRadius.xl,
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.panel,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: _modelsShowingProvidersNotifier,
            builder: (context, showingProviders, _) {
              final inProvidersSubpage =
                  _activeTabIndex == SettingsDialog.modelsTabIndex &&
                  showingProviders;
              final displayTitle = inProvidersSubpage
                  ? l10n.settingsModelsProviderSettings
                  : title;
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    AppIconButton(
                      key: ValueKey(
                        inProvidersSubpage
                            ? 'models_providers_back_to_overview'
                            : 'settings_narrow_back_to_dir',
                      ),
                      icon: Icons.arrow_back_rounded,
                      size: 32,
                      iconSize: 18,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.outlined,
                      tooltip: inProvidersSubpage
                          ? l10n.settingsTabModels
                          : l10n.settings,
                      onPressed: () {
                        AppTooltipCoordinator.dismissAll();
                        if (inProvidersSubpage) {
                          _modelsShowingProvidersNotifier.value = false;
                          return;
                        }
                        _mutateState(() => _narrowShowingDetail = false);
                      },
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppTextSwap(
                        text: displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        distance: AppMotionDistances.micro,
                        enableBlur: false,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (narrowSegmentBar != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: narrowSegmentBar,
            ),
          Expanded(child: Stack(children: [pageStack, topScrollFadeScrim])),
        ],
      ),
    );
  }

  /// 左侧导航栏 (融入 canvasBackground，按业务域轻量分组，无硬分隔线与边框)
  Widget _buildSidebar(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return SizedBox(
      width: _SettingsDialogState._desktopSidebarWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.smMd,
              AppSpacing.mdLg,
              AppSpacing.smMd,
              AppSpacing.sm,
            ),
            child: _SettingsBackBar(
              title: l10n.settings,
              tooltip: l10n.close,
              onTap: () {
                AppTooltipCoordinator.dismissAll();
                unawaited(_handleExitRequest());
              },
            ),
          ),

          // 分组导航选项卡 (与窄屏顶部胶囊栏共用同一份分类索引源)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var groupIndex = 0;
                    groupIndex < _SettingsDialogState._desktopNavGroups.length;
                    groupIndex++
                  ) ...[
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.xl + AppSpacing.xxs,
                        groupIndex == 0 ? AppSpacing.xsSm : AppSpacing.mdLg,
                        AppSpacing.lg,
                        AppSpacing.xs,
                      ),
                      child: Text(
                        _SettingsDialogState._desktopNavGroups[groupIndex]
                            .labelOf(l10n),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    for (final i
                        in _SettingsDialogState
                            ._desktopNavGroups[groupIndex]
                            .tabIndices)
                      _buildSidebarItem(
                        index: i,
                        icon: _SettingsDialogState._settingsTabIcons[i],
                        label: _SettingsDialogState._settingsTabLabel(l10n, i),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarItem({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final colors = context.colors;
    final isSelected = _activeTabIndex == index;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xxs,
      ),
      child: AppNavTile(
        title: label,
        icon: icon,
        isSelected: isSelected,
        radius: AppRadius.lg,
        activeBackgroundColor: colors.primaryTint,
        activeBorderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + AppSpacing.xxs / 2,
        ),
        onTap: () {
          if (index == SettingsDialog.modelsTabIndex &&
              _activeTabIndex == index &&
              _modelsShowingProvidersNotifier.value) {
            _modelsShowingProvidersNotifier.value = false;
            return;
          }
          _mutateState(() => _activeTabIndex = index);
        },
      ),
    );
  }

  static const EdgeInsets _headerSegmentItemPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.md,
    vertical: AppSpacing.xsSm,
  );
  static const EdgeInsets _compactHeaderSegmentItemPadding =
      EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      );
  static const double _headerSegmentFontSize = 12.5;
  static const double _headerSegmentIconSize = 14.0;

  double _measureHeaderSegmentItemContentWidth<T>(
    BuildContext context,
    AppSegmentedItem<T> item,
  ) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final baseFontFamily = DefaultTextStyle.of(context).style.fontFamily;
    var width = 0.0;
    if (item.icon != null) {
      width += _headerSegmentIconSize;
      if (item.label.isNotEmpty) {
        width += 5.0;
      }
    }
    if (item.label.isNotEmpty) {
      final labelPainter = TextPainter(
        text: TextSpan(
          text: item.label,
          style: TextStyle(
            fontSize: _headerSegmentFontSize,
            fontWeight: FontWeight.w600,
            height: 1.2,
            fontFamily: baseFontFamily,
          ),
        ),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      width += labelPainter.width.ceilToDouble() + 2.0;
      labelPainter.dispose();
    }
    if (item.badge) {
      width += 10.0;
    }
    final badgeLabel = item.badgeLabel;
    if (badgeLabel != null && badgeLabel.isNotEmpty) {
      final badgePainter = TextPainter(
        text: TextSpan(
          text: badgeLabel,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            fontFamily: baseFontFamily,
          ),
        ),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      // 5px gap + 10px badge horizontal padding + 4px 边框/圆角余量
      width += badgePainter.width.ceilToDouble() + 19.0;
      badgePainter.dispose();
    }
    return width;
  }

  Widget _buildAdaptiveHeaderSegmentedBar<T>({
    Key? key,
    required List<AppSegmentedItem<T>> items,
    required T selectedValue,
    required ValueChanged<T> onValueChanged,
    required bool expandCompact,
  }) {
    if (!expandCompact) {
      return AppSegmentedCardBar<T>(
        key: key,
        highlightSelectedIcon: true,
        expand: false,
        scrollable: true,
        fontSize: _headerSegmentFontSize,
        iconSize: _headerSegmentIconSize,
        itemPadding: _headerSegmentItemPadding,
        items: items,
        selectedValue: selectedValue,
        onValueChanged: onValueChanged,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        var maxContentWidth = 0.0;
        for (final item in items) {
          final w = _measureHeaderSegmentItemContentWidth(context, item);
          if (w > maxContentWidth) {
            maxContentWidth = w;
          }
        }
        // 外轨全向 3px padding + 项间 3px spacing + 2px 描边容差
        final trackOverhead =
            6.0 + (items.length > 1 ? (items.length - 1) * 3.0 : 0.0) + 2.0;
        final canExpandStandard =
            items.length <= 3 &&
            availableWidth.isFinite &&
            (maxContentWidth + _headerSegmentItemPadding.horizontal) *
                        items.length +
                    trackOverhead <=
                availableWidth;
        final canExpandCompact =
            !canExpandStandard &&
            items.length <= 3 &&
            availableWidth.isFinite &&
            (maxContentWidth + _compactHeaderSegmentItemPadding.horizontal) *
                        items.length +
                    trackOverhead <=
                availableWidth;
        final shouldExpand = canExpandStandard || canExpandCompact;
        final padding = canExpandStandard
            ? _headerSegmentItemPadding
            : _compactHeaderSegmentItemPadding;

        return AppSegmentedCardBar<T>(
          key: key,
          highlightSelectedIcon: true,
          expand: shouldExpand,
          scrollable: !shouldExpand,
          fontSize: _headerSegmentFontSize,
          iconSize: _headerSegmentIconSize,
          itemPadding: padding,
          items: items,
          selectedValue: selectedValue,
          onValueChanged: onValueChanged,
        );
      },
    );
  }

  Widget _buildHeaderSegmentedBar<T>({
    Key? key,
    required ValueNotifier<T> notifier,
    required List<AppSegmentedItem<T>> items,
    bool expandCompact = false,
  }) {
    return ValueListenableBuilder<T>(
      valueListenable: notifier,
      builder: (context, segment, _) => _buildAdaptiveHeaderSegmentedBar<T>(
        key: key,
        items: items,
        selectedValue: segment,
        onValueChanged: (next) => notifier.value = next,
        expandCompact: expandCompact,
      ),
    );
  }

  /// 当前分页若有二级分段，返回紧凑分段胶囊（宽屏置于标头同行右侧，窄屏置于白卡顶部）
  Widget? _buildHeaderSegmentBar(
    BuildContext context, {
    bool expandCompact = false,
  }) {
    final l10n = context.l10n;

    return switch (_activeTabIndex) {
      SettingsDialog.drawingTabIndex => _buildHeaderSegmentedBar(
        notifier: _drawingSegmentNotifier,
        items: DrawingSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      SettingsDialog.librarySearchTabIndex => _buildHeaderSegmentedBar(
        notifier: _librarySegmentNotifier,
        items: LibrarySearchSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      SettingsDialog.assistantTabIndex => _buildHeaderSegmentedBar(
        notifier: _assistantSegmentNotifier,
        items: AssistantSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      SettingsDialog.extensionsTabIndex => ListenableBuilder(
        listenable: Listenable.merge([
          widget.viewModel,
          widget.viewModel.localMcpServerStateNotifier,
          _extensionsSegmentNotifier,
        ]),
        builder: (context, _) {
          final items = ExtensionsSettingsTab.buildSegmentItems(
            l10n,
            skillCount: widget.viewModel.availableSkills.length,
            mcpCount: widget.viewModel.config.mcpServers.length,
            localMcpRunning: widget.viewModel.isLocalMcpServerRunning,
          );
          return _buildAdaptiveHeaderSegmentedBar<ExtensionsSettingsSegment>(
            items: items,
            selectedValue: _extensionsSegmentNotifier.value,
            onValueChanged: (next) => _extensionsSegmentNotifier.value = next,
            expandCompact: expandCompact,
          );
        },
      ),
      SettingsDialog.appearanceTabIndex => _buildHeaderSegmentedBar(
        notifier: _appearanceSegmentNotifier,
        items: AppearanceSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      SettingsDialog.billTabIndex => _buildHeaderSegmentedBar(
        notifier: _billSegmentNotifier,
        items: BillSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      SettingsDialog.cloudSyncTabIndex => _buildHeaderSegmentedBar(
        key: const Key('cloud_sync_history_button'),
        notifier: _cloudSyncSegmentNotifier,
        items: CloudSyncSettingsTab.buildSegmentItems(l10n),
        expandCompact: expandCompact,
      ),
      _ => null,
    };
  }

  /// 右侧顶部开放式标头 (宽屏将二级分段胶囊并入同行右侧以节省垂直高度，零底部分隔线)
  Widget _buildContentHeader(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = _SettingsDialogState._settingsTabLabel(l10n, _activeTabIndex);
    final trailingSegment = isNarrow ? null : _buildHeaderSegmentBar(context);

    return Padding(
      padding: isNarrow
          ? const EdgeInsets.all(AppSpacing.md)
          : const EdgeInsets.fromLTRB(
              AppSpacing.lg * 2,
              AppSpacing.lg,
              AppSpacing.lg * 2,
              AppSpacing.sm,
            ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: isNarrow ? 0 : 36),
        child: Row(
          children: [
            if (isNarrow)
              Expanded(
                child: _SettingsBackBar(
                  title: title,
                  tooltip: l10n.close,
                  fontSize: 18,
                  iconSize: 18,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xsSm,
                    vertical: AppSpacing.xsSm,
                  ),
                  onTap: () {
                    AppTooltipCoordinator.dismissAll();
                    unawaited(_handleExitRequest());
                  },
                ),
              )
            else
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _modelsShowingProvidersNotifier,
                  builder: (context, showingProviders, _) {
                    final inProvidersSubpage =
                        _activeTabIndex == SettingsDialog.modelsTabIndex &&
                        showingProviders;
                    final displayTitle = inProvidersSubpage
                        ? l10n.settingsModelsProviderSettings
                        : title;
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final maxSegmentWidth =
                            ((constraints.maxWidth - 16) * 0.65).clamp(
                              0.0,
                              double.infinity,
                            );
                        return Row(
                          children: [
                            if (inProvidersSubpage) ...[
                              AppIconButton(
                                key: const ValueKey(
                                  'models_providers_back_to_overview',
                                ),
                                icon: Icons.arrow_back_rounded,
                                size: 32,
                                iconSize: 18,
                                radius: AppRadius.pill,
                                variant: AppIconButtonVariant.outlined,
                                tooltip: l10n.settingsTabModels,
                                onPressed: () {
                                  AppTooltipCoordinator.dismissAll();
                                  _modelsShowingProvidersNotifier.value = false;
                                },
                              ),
                              const SizedBox(width: AppSpacing.sm),
                            ],
                            Expanded(
                              child: AppTextSwap(
                                text: displayTitle,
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
                            if (trailingSegment != null) ...[
                              const SizedBox(width: AppSpacing.lg),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: maxSegmentWidth,
                                ),
                                child: trailingSegment,
                              ),
                            ],
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 按需浮现的右下角悬浮保存胶囊：仅存在未保存更改时平滑弹出，无更改时彻底隐藏。
  Widget _buildFloatingSaveBar(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.fast,
    );

    return Positioned(
      right: isNarrow ? 20 : 28,
      bottom: isNarrow ? 20 : 22,
      child: ValueListenableBuilder<bool>(
        valueListenable: _hasUnsavedChangesNotifier,
        builder: (context, hasChanges, _) {
          return IgnorePointer(
            ignoring: !hasChanges,
            child: AnimatedSlide(
              duration: duration,
              curve: hasChanges
                  ? AppMotionCurves.smoothOut
                  : AppMotionCurves.closeEase,
              offset: hasChanges ? Offset.zero : const Offset(0, 0.35),
              child: AnimatedOpacity(
                duration: duration,
                curve: hasChanges
                    ? AppMotionCurves.smoothOut
                    : AppMotionCurves.inEase,
                opacity: hasChanges ? 1.0 : 0.0,
                child: Container(
                  key: const ValueKey('settings_floating_save_bar'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xsSm,
                  ),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: context.surfaceBorder,
                    boxShadow: context.shadowElevated,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppActionButton(
                        label: l10n.settingsDiscardChanges,
                        variant: AppActionButtonVariant.ghost,
                        radius: AppRadius.pill,
                        height: AppFormMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.mdLg,
                        ),
                        onPressed: hasChanges ? _handleDiscardChanges : null,
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                      AppActionButton(
                        label: l10n.settingsSaveButton,
                        variant: AppActionButtonVariant.primary,
                        radius: AppRadius.pill,
                        height: AppFormMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg + AppSpacing.xxs,
                        ),
                        onPressed: hasChanges ? _handleSave : null,
                      ),
                    ],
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

/// 整行可点击的设置页返回标题条：热区覆盖箭头与文字整条区域，图标与中文字形视觉居中对齐
class _SettingsBackBar extends StatefulWidget {
  final String title;
  final String tooltip;
  final VoidCallback onTap;
  final double fontSize;
  final double iconSize;
  final EdgeInsetsGeometry padding;

  const _SettingsBackBar({
    required this.title,
    required this.tooltip,
    required this.onTap,
    this.fontSize = 15,
    this.iconSize = 17,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm + AppSpacing.xxs / 2,
    ),
  });

  @override
  State<_SettingsBackBar> createState() => _SettingsBackBarState();
}

class _SettingsBackBarState extends State<_SettingsBackBar> {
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
                padding: widget.padding,
                decoration: BoxDecoration(
                  color: _isHovered
                      ? context.ghostHoverColor
                      : context.ghostHoverColor.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: AppIconLabel(
                  leading: Icon(
                    Icons.arrow_back_rounded,
                    size: widget.iconSize,
                    color: _isHovered
                        ? colors.textPrimary
                        : colors.textSecondary,
                  ),
                  label: widget.title,
                  gap: AppSpacing.smMd,
                  style: TextStyle(
                    fontSize: widget.fontSize,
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

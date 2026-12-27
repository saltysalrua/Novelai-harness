part of 'settings_dialog.dart';

extension _SettingsDialogLayout on _SettingsDialogState {
  /// 窄屏顶部横向滚动分类胶囊栏 (无分隔线，直接融入柔和画布底)
  Widget _buildHorizontalTabs(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, 6),
      child: AppSegmentedPillBar<int>(
        scrollable: true,
        variant: AppPillVariant.soft,
        selectedValue: _activeTabIndex,
        onValueChanged: (index) => _mutateState(() => _activeTabIndex = index),
        items: [
          for (
            var i = 0;
            i < _SettingsDialogState._settingsTabIcons.length;
            i++
          )
            AppSegmentedItem<int>(
              value: i,
              label: _SettingsDialogState._settingsTabLabel(l10n, i),
              icon: _SettingsDialogState._settingsTabIcons[i],
            ),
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
            padding: const EdgeInsets.fromLTRB(10, 14, 10, AppSpacing.sm),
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
                        22,
                        groupIndex == 0 ? 6 : 14,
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: AppNavTile(
        title: label,
        icon: icon,
        isSelected: _activeTabIndex == index,
        radius: AppRadius.lg,
        activeBackgroundColor: colors.primaryTint,
        activeBorderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 9,
        ),
        onTap: () => _mutateState(() => _activeTabIndex = index),
      ),
    );
  }

  /// 当前分页若有二级分段，返回紧凑分段胶囊（宽屏置于标头同行右侧，窄屏置于白卡顶部）
  Widget? _buildHeaderSegmentBar(BuildContext context) {
    final l10n = context.l10n;
    const itemPadding = EdgeInsets.symmetric(horizontal: 11, vertical: 5);

    return switch (_activeTabIndex) {
      SettingsDialog.drawingTabIndex =>
        ValueListenableBuilder<DrawingSettingsSegment>(
          valueListenable: _drawingSegmentNotifier,
          builder: (context, segment, _) =>
              AppSegmentedCardBar<DrawingSettingsSegment>(
                highlightSelectedIcon: true,
                scrollable: true,
                fontSize: 12.5,
                itemPadding: itemPadding,
                items: [
                  AppSegmentedItem(
                    value: DrawingSettingsSegment.engine,
                    icon: Icons.brush_outlined,
                    label: l10n.drawingSegmentEngine,
                  ),
                  AppSegmentedItem(
                    value: DrawingSettingsSegment.storage,
                    icon: Icons.folder_outlined,
                    label: l10n.drawingSegmentStorage,
                  ),
                ],
                selectedValue: segment,
                onValueChanged: (next) => _drawingSegmentNotifier.value = next,
              ),
        ),
      SettingsDialog.librarySearchTabIndex =>
        ValueListenableBuilder<LibrarySearchSettingsSegment>(
          valueListenable: _librarySegmentNotifier,
          builder: (context, segment, _) =>
              AppSegmentedCardBar<LibrarySearchSettingsSegment>(
                highlightSelectedIcon: true,
                scrollable: true,
                fontSize: 12.5,
                itemPadding: itemPadding,
                items: [
                  AppSegmentedItem(
                    value: LibrarySearchSettingsSegment.tagsAndSemantic,
                    icon: Icons.manage_search_rounded,
                    label: l10n.librarySegmentTagsAndSemantic,
                  ),
                  AppSegmentedItem(
                    value: LibrarySearchSettingsSegment.organizer,
                    icon: Icons.auto_awesome_mosaic_outlined,
                    label: l10n.librarySegmentOrganizer,
                  ),
                ],
                selectedValue: segment,
                onValueChanged: (next) => _librarySegmentNotifier.value = next,
              ),
        ),
      SettingsDialog.assistantTabIndex =>
        ValueListenableBuilder<AssistantSettingsSegment>(
          valueListenable: _assistantSegmentNotifier,
          builder: (context, segment, _) =>
              AppSegmentedCardBar<AssistantSettingsSegment>(
                highlightSelectedIcon: true,
                scrollable: true,
                fontSize: 12.5,
                itemPadding: itemPadding,
                items: [
                  AppSegmentedItem(
                    value: AssistantSettingsSegment.presets,
                    icon: Icons.psychology_outlined,
                    label: l10n.assistantSegmentPresets,
                  ),
                  AppSegmentedItem(
                    value: AssistantSettingsSegment.runtime,
                    icon: Icons.settings_suggest_outlined,
                    label: l10n.assistantSegmentRuntime,
                  ),
                ],
                selectedValue: segment,
                onValueChanged: (next) =>
                    _assistantSegmentNotifier.value = next,
              ),
        ),
      SettingsDialog.extensionsTabIndex => ListenableBuilder(
        listenable: Listenable.merge([
          widget.viewModel,
          _extensionsSegmentNotifier,
        ]),
        builder: (context, _) {
          final skillCount = widget.viewModel.availableSkills.length;
          final mcpCount = widget.viewModel.mcpServers.length;
          return AppSegmentedCardBar<ExtensionsSettingsSegment>(
            highlightSelectedIcon: true,
            scrollable: true,
            fontSize: 12.5,
            itemPadding: itemPadding,
            items: [
              AppSegmentedItem(
                value: ExtensionsSettingsSegment.skills,
                icon: Icons.auto_stories_outlined,
                label: l10n.extensionsSegmentSkills,
                badgeLabel: '$skillCount',
              ),
              AppSegmentedItem(
                value: ExtensionsSettingsSegment.mcp,
                icon: Icons.hub_outlined,
                label: l10n.extensionsSegmentMcp,
                badgeLabel: '$mcpCount',
              ),
            ],
            selectedValue: _extensionsSegmentNotifier.value,
            onValueChanged: (next) => _extensionsSegmentNotifier.value = next,
          );
        },
      ),
      SettingsDialog.cloudSyncTabIndex =>
        ValueListenableBuilder<CloudSyncSettingsSegment>(
          valueListenable: _cloudSyncSegmentNotifier,
          builder: (context, segment, _) =>
              AppSegmentedCardBar<CloudSyncSettingsSegment>(
                key: const Key('cloud_sync_history_button'),
                highlightSelectedIcon: true,
                scrollable: true,
                fontSize: 12.5,
                itemPadding: itemPadding,
                items: [
                  AppSegmentedItem(
                    value: CloudSyncSettingsSegment.config,
                    icon: Icons.tune_rounded,
                    label: l10n.cloudSyncConfigTab,
                  ),
                  AppSegmentedItem(
                    value: CloudSyncSettingsSegment.history,
                    icon: Icons.history_rounded,
                    label: l10n.cloudSyncHistoryButton,
                  ),
                ],
                selectedValue: segment,
                onValueChanged: (next) =>
                    _cloudSyncSegmentNotifier.value = next,
              ),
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
          : const EdgeInsets.fromLTRB(32, AppSpacing.lg, 32, AppSpacing.sm),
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
                    horizontal: 6,
                    vertical: 6,
                  ),
                  onTap: () {
                    AppTooltipCoordinator.dismissAll();
                    unawaited(_handleExitRequest());
                  },
                ),
              )
            else
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final maxSegmentWidth = ((constraints.maxWidth - 16) * 0.65)
                        .clamp(0.0, double.infinity);
                    return Row(
                      children: [
                        Expanded(
                          child: AppTextSwap(
                            text: title,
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
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: colors.borderDefault),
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
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onPressed: hasChanges ? _handleDiscardChanges : null,
                      ),
                      const SizedBox(width: 6),
                      AppActionButton(
                        label: l10n.settingsSaveButton,
                        variant: AppActionButtonVariant.primary,
                        radius: AppRadius.pill,
                        height: AppFormMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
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
      vertical: 9,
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
                      ? colors.mutedBackground.withValues(alpha: 0.7)
                      : colors.mutedBackground.withValues(alpha: 0),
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
                  gap: 10,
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

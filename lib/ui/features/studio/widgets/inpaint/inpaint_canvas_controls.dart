part of '../inpaint_canvas_overlay.dart';

/// 局部修复画板工具坞、费用标签与底部控制栏分部
extension _InpaintCanvasControls on _InpaintRepairCanvasState {
  // ---------------------------------------------------------------------------
  // 顶部工具坞 & 右上点数标识 & 左下角辅助胶囊 & 右下角操作坞
  // ---------------------------------------------------------------------------

  Widget _buildCostBadge(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint,
  ) {
    final l10n = context.l10n;
    final geometry = vm.inpaint.geometry;
    final inpaintModel = inpaint.customModel ?? vm.params.model;
    final mediumEffort =
        inpaintModel == NaiModel.v5Full && vm.params.isMediumEffort;
    final steps = mediumEffort
        ? NaiEffort.mediumSteps
        : (inpaint.customSteps ?? vm.params.steps);
    final isFree = geometry.isOpusFree && steps <= 28;
    return AppBadge(
      label: isFree ? l10n.opusFree : l10n.inpaintRequiresPoints,
      variant: isFree ? AppBadgeVariant.success : AppBadgeVariant.warning,
      shape: AppBadgeShape.pill,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      animate: false,
    );
  }

  Widget _buildToolDock(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required int srcW,
    required int srcH,
    required double btnSize,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final dockRadius = (btnSize + 8.0) / 2;
    final iconBtnRadius = btnSize / 2;

    if (inpaint.mode == InpaintMode.aiEdit) {
      return AppFloatingDock(
        radius: dockRadius,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        enableBlur: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: AppIconLabel(
            leading: Icon(Icons.auto_awesome, size: 13, color: colors.primary),
            label: l10n.inpaintOverlayAiEditHint,
            gap: 5,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        ),
      );
    }

    final showBrushSize =
        vm.inpaint.tool == InpaintTool.brush ||
        vm.inpaint.tool == InpaintTool.eraser;
    final hasMask =
        inpaint.selectionRect != null || inpaint.brushStrokes.isNotEmpty;
    final minSide = math.min(srcW, srcH);

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Container(width: 1, height: 15, color: colors.borderDefault),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: _isPanModeNotifier,
      builder: (context, isPanMode, _) {
        Widget toolChip(InpaintTool tool, IconData icon, String label) {
          final selected =
              !isPanMode &&
              !vm.inpaint.isReviewingResult &&
              vm.inpaint.tool == tool;
          return AppToolChip(
            icon: icon,
            label: label,
            isSelected: selected,
            variant: AppToolChipVariant.tinted,
            fontSize: 11.5,
            iconSize: 13.5,
            height: btnSize,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            radius: iconBtnRadius,
            onTap: () {
              _isPanModeNotifier.value = false;
              vm.inpaint.setTool(tool);
            },
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppFloatingDock(
              radius: dockRadius,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              enableBlur: false,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      key: const Key('inpaint_pan_toggle_button'),
                      icon: Icons.pan_tool_outlined,
                      tooltip: l10n.inpaintToolPan,
                      size: btnSize,
                      iconSize: 15,
                      radius: iconBtnRadius,
                      variant: isPanMode
                          ? AppIconButtonVariant.primary
                          : AppIconButtonVariant.ghost,
                      onPressed: () =>
                          _isPanModeNotifier.value = !_isPanModeNotifier.value,
                    ),
                    divider(),
                    toolChip(
                      InpaintTool.rect,
                      Icons.crop_free_rounded,
                      l10n.inpaintToolRect,
                    ),
                    const SizedBox(width: 2),
                    toolChip(
                      InpaintTool.brush,
                      Icons.brush_rounded,
                      l10n.inpaintToolBrush,
                    ),
                    const SizedBox(width: 2),
                    toolChip(
                      InpaintTool.eraser,
                      Icons.layers_clear_rounded,
                      l10n.inpaintToolEraser,
                    ),
                    divider(),
                    AppToolChip(
                      key: const Key('inpaint_clear_mask_button'),
                      icon: Icons.delete_sweep_outlined,
                      label: l10n.inpaintClearMask,
                      variant: AppToolChipVariant.tinted,
                      unselectedBackgroundColor: hasMask
                          ? colors.errorSurface
                          : Colors.transparent,
                      unselectedForegroundColor: colors.error,
                      fontSize: 11.5,
                      iconSize: 13.5,
                      height: btnSize,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      radius: iconBtnRadius,
                      onTap: hasMask ? vm.inpaint.clearMask : null,
                    ),
                  ],
                ),
              ),
            ),
            AppPanelReveal(
              visible:
                  showBrushSize && !isPanMode && !vm.inpaint.isReviewingResult,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.micro,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _buildBrushSizePill(
                  context,
                  vm,
                  inpaint,
                  minSide: minSide,
                  glass: false,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBottomControlsBar(
    BuildContext context,
    StudioViewModel vm, {
    required double canvasWidth,
    required double edge,
    required double btnSize,
    required bool isAiEdit,
    required bool isExecuting,
    required bool showStartAction,
  }) {
    final l10n = context.l10n;
    final btnRadius = btnSize / 2;
    final dockRadius = (btnSize + 8.0) / 2;
    // 仅在真正放不下右侧操作坞的极窄宽度下才折两行；360px 手机屏默认保持单行不阶梯错位
    final isTightBottom = canvasWidth < (showStartAction ? 430.0 : 300.0);

    final statusPill = isExecuting
        ? AppFloatingDock(
            key: const ValueKey('inpaint-status'),
            radius: dockRadius,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            enableBlur: false,
            child: AppIconLabel(
              leading: SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.colors.primary,
                  ),
                ),
              ),
              label: l10n.inpaintOverlayInProgress,
              gap: 8,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
          )
        : null;

    final leftControls = _buildBottomLeftCluster(
      context,
      vm,
      isAiEdit: isAiEdit,
      btnSize: btnSize,
      btnRadius: btnRadius,
      dockRadius: dockRadius,
    );
    final rightDock = _buildBottomActionCard(
      context,
      vm,
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      showStartAction: showStartAction,
      btnSize: btnSize,
    );

    return Positioned(
      bottom: edge,
      left: edge,
      right: edge,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (statusPill != null) ...[
            Align(alignment: Alignment.centerLeft, child: statusPill),
            const SizedBox(height: 6),
          ] else if (vm.inpaint.hasResults) ...[
            Center(
              child: _buildResultReviewPill(
                context,
                vm,
                isAiEdit: isAiEdit,
                glass: false,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (isTightBottom) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: leftControls,
              ),
            ),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: rightDock),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: leftControls,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                rightDock,
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildBottomLeftCluster(
    BuildContext context,
    StudioViewModel vm, {
    required bool isAiEdit,
    required double btnSize,
    required double btnRadius,
    required double dockRadius,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Row(
      key: const ValueKey('inpaint-zoom-dock'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AppFloatingDock(
          radius: dockRadius,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          enableBlur: false,
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: _transformController,
            builder: (context, _, _) {
              final scale = _currentScale;
              final percentText = '${(scale * 100).round()}%';
              final isDefaultView =
                  (scale - 1.0).abs() < 0.01 &&
                  _transformController.value.storage[12].abs() < 0.5 &&
                  _transformController.value.storage[13].abs() < 0.5;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_zoom_out_button'),
                    icon: Icons.remove_rounded,
                    tooltip: l10n.inpaintZoomOut,
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: scale > _InpaintRepairCanvasState._minZoom + 0.01
                        ? () => _zoomBy(1 / 1.25)
                        : null,
                  ),
                  Tooltip(
                    message: l10n.inpaintZoomReset,
                    child: InkWell(
                      key: const Key('inpaint_zoom_reset_text'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: isDefaultView ? null : _resetViewport,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 38),
                          child: Text(
                            percentText,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: isDefaultView
                                  ? colors.textSecondary
                                  : colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  AppIconButton(
                    key: const Key('inpaint_zoom_in_button'),
                    icon: Icons.add_rounded,
                    tooltip: l10n.inpaintZoomIn,
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: scale < _InpaintRepairCanvasState._maxZoom - 0.01
                        ? () => _zoomBy(1.25)
                        : null,
                  ),
                  if (!isDefaultView)
                    AppIconButton(
                      key: const Key('inpaint_fit_view_button'),
                      icon: Icons.fit_screen_rounded,
                      tooltip: l10n.inpaintZoomReset,
                      size: btnSize,
                      iconSize: 14,
                      radius: btnRadius,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: _resetViewport,
                    ),
                ],
              );
            },
          ),
        ),
        if (!isAiEdit) ...[
          SizedBox(width: widget.compact ? 6 : 8),
          AppFloatingDock(
            key: const ValueKey('inpaint-history-dock'),
            radius: dockRadius,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            enableBlur: false,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  key: const Key('inpaint_undo_button'),
                  icon: Icons.undo_rounded,
                  tooltip: l10n.inpaintUndoMask,
                  size: btnSize,
                  iconSize: 15,
                  radius: btnRadius,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: vm.inpaint.canUndoMask ? vm.inpaint.undoMask : null,
                ),
                AppIconButton(
                  key: const Key('inpaint_redo_button'),
                  icon: Icons.redo_rounded,
                  tooltip: l10n.inpaintRedoMask,
                  size: btnSize,
                  iconSize: 15,
                  radius: btnRadius,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: vm.inpaint.canRedoMask ? vm.inpaint.redoMask : null,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: _maskVisibleNotifier,
                  builder: (context, visible, _) => AppIconButton(
                    key: const Key('inpaint_mask_visibility_button'),
                    icon: visible
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    tooltip: visible
                        ? l10n.inpaintToggleMaskVisibility
                        : l10n.inpaintShowMask,
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: visible
                        ? AppIconButtonVariant.ghost
                        : AppIconButtonVariant.primary,
                    onPressed: () => _maskVisibleNotifier.value = !visible,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomActionCard(
    BuildContext context,
    StudioViewModel vm, {
    required bool isAiEdit,
    required bool isExecuting,
    required bool showStartAction,
    required double btnSize,
  }) {
    final l10n = context.l10n;
    final btnRadius = btnSize / 2;
    final dockRadius = (btnSize + 8.0) / 2;

    return AppFloatingDock(
      radius: dockRadius,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      enableBlur: false,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppActionButton(
              key: const Key('inpaint_exit_button'),
              icon: Icons.close_rounded,
              label: l10n.inpaintExit,
              variant: AppActionButtonVariant.ghost,
              iconSize: 14,
              height: btnSize,
              radius: btnRadius,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: isExecuting
                  ? null
                  : (widget.onExit ??
                        () => vm.layout.exitInpaintMode(expandSidebar: false)),
            ),
            if (showStartAction) ...[
              const SizedBox(width: 4),
              AppActionButton(
                key: const Key('inpaint_canvas_start_button'),
                icon: isAiEdit
                    ? Icons.auto_awesome
                    : (vm.inpaint.hasResults
                          ? Icons.refresh_rounded
                          : Icons.auto_fix_high_outlined),
                label: isExecuting
                    ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
                    : (isAiEdit
                          ? l10n.startAiEdit
                          : (vm.inpaint.hasResults
                                ? l10n.inpaintRetry
                                : l10n.startInpaint)),
                variant: AppActionButtonVariant.primary,
                isLoading: isExecuting,
                iconSize: 14,
                height: btnSize,
                radius: btnRadius,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: (isExecuting || vm.isGenerating)
                    ? null
                    : () => vm.inpaint.executeInpaint(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 共享笔刷尺寸胶囊 & 修复结果对比/应用浮条 (桌面 + 手机共用)
  // ---------------------------------------------------------------------------

  Widget _buildBrushSizePill(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required int minSide,
    required bool glass,
  }) {
    final colors = context.colors;
    return AppFloatingDock(
      key: const ValueKey('inpaint-brush-size-dock'),
      surface: glass
          ? AppFloatingDockSurface.glassPill
          : AppFloatingDockSurface.card,
      radius: AppRadius.pill,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      enableBlur: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            vm.inpaint.tool == InpaintTool.eraser
                ? Icons.layers_clear_rounded
                : Icons.circle,
            size: vm.inpaint.tool == InpaintTool.eraser ? 12 : 9,
            color: vm.inpaint.tool == InpaintTool.eraser
                ? colors.textSecondary
                : AppTheme.coral,
          ),
          const SizedBox(width: 4),
          _BrushSizeSlider(
            value: inpaint.brushRadius,
            min: _InpaintRepairCanvasState._minBrushRadius,
            max: _InpaintRepairCanvasState._maxBrushRadius,
            onPreviewChanged: (v) => _brushSliderPreviewNotifier.value = v,
            onCommit: (v) {
              _brushSliderPreviewNotifier.value = null;
              vm.inpaint.setBrushRadius(v);
            },
          ),
          const SizedBox(width: 4),
          ValueListenableBuilder<double?>(
            valueListenable: _brushSliderPreviewNotifier,
            builder: (context, preview, _) {
              final r = preview ?? inpaint.brushRadius;
              final px = (r * minSide * 2).round();
              return SizedBox(
                width: 34,
                child: Text(
                  '${px}px',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textSecondary,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildResultReviewPill(
    BuildContext context,
    StudioViewModel vm, {
    required bool isAiEdit,
    required bool glass,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final ctrl = vm.inpaint;
    final surface = glass
        ? AppFloatingDockSurface.glassDock
        : AppFloatingDockSurface.card;

    if (!ctrl.isReviewingResult) {
      final count = ctrl.resultCount;
      final label = count > 1
          ? '${l10n.inpaintViewResult} ($count)'
          : l10n.inpaintViewResult;
      return AppFloatingDock(
        key: const ValueKey('inpaint-result-resume-pill'),
        surface: surface,
        radius: AppRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        enableBlur: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppToolChip(
              key: const Key('inpaint_view_result_button'),
              icon: Icons.compare_rounded,
              label: label,
              isSelected: true,
              variant: AppToolChipVariant.tinted,
              fontSize: 11.5,
              iconSize: 14,
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              radius: AppRadius.pill,
              onTap: () => ctrl.setReviewingResult(true),
            ),
            const SizedBox(width: 2),
            AppIconButton(
              key: const Key('inpaint_dismiss_results_button'),
              icon: Icons.close_rounded,
              tooltip: l10n.inpaintDiscardResults,
              size: 26,
              iconSize: 14,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              onPressed: ctrl.dismissResults,
            ),
          ],
        ),
      );
    }

    final compareMode = ctrl.compareViewMode;
    Widget modeChip({
      required Key key,
      required InpaintCompareViewMode mode,
      required String label,
    }) {
      final selected = compareMode == mode;
      return AppTactilePressable(
        key: key,
        tier: AppTactileTier.micro,
        hapticTier: AppHapticTier.light,
        onTap: () => ctrl.setCompareViewMode(mode),
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
          curve: AppMotionCurves.smoothOut,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? colors.primaryTint : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.primary : colors.textSecondary,
            ),
          ),
        ),
      );
    }

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Container(width: 1, height: 16, color: colors.borderDefault),
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: AppFloatingDock(
        key: const ValueKey('inpaint-result-review-pill'),
        surface: surface,
        radius: AppRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        enableBlur: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (ctrl.resultCount > 1) ...[
              AppIconButton(
                key: const Key('inpaint_prev_result_button'),
                icon: Icons.chevron_left_rounded,
                tooltip: l10n.inpaintPrevResult,
                size: 26,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                onPressed: ctrl.selectPreviousResult,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  '${ctrl.activeResultIndex + 1}/${ctrl.resultCount}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textSecondary,
                  ),
                ),
              ),
              AppIconButton(
                key: const Key('inpaint_next_result_button'),
                icon: Icons.chevron_right_rounded,
                tooltip: l10n.inpaintNextResult,
                size: 26,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                onPressed: ctrl.selectNextResult,
              ),
              divider(),
            ],
            modeChip(
              key: const Key('inpaint_compare_original_button'),
              mode: InpaintCompareViewMode.original,
              label: l10n.inpaintCompareOriginal,
            ),
            modeChip(
              key: const Key('inpaint_compare_split_button'),
              mode: InpaintCompareViewMode.split,
              label: l10n.inpaintCompareSplit,
            ),
            modeChip(
              key: const Key('inpaint_compare_result_button'),
              mode: InpaintCompareViewMode.result,
              label: l10n.inpaintCompareResult,
            ),
            divider(),
            if (!widget.compact && !isAiEdit) ...[
              AppToolChip(
                key: const Key('inpaint_edit_mask_button'),
                icon: Icons.brush_outlined,
                label: l10n.inpaintEditMask,
                variant: AppToolChipVariant.tinted,
                fontSize: 11.5,
                iconSize: 13.5,
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                radius: AppRadius.pill,
                onTap: () => ctrl.setReviewingResult(false),
              ),
              const SizedBox(width: 4),
            ],
            AppActionButton(
              key: const Key('inpaint_adopt_result_button'),
              icon: Icons.check_rounded,
              label: l10n.inpaintAdoptAsSource,
              variant: AppActionButtonVariant.primary,
              iconSize: 14,
              height: 28,
              radius: AppRadius.pill,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: () => ctrl.adoptActiveResultAsSource(),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 移动端 (compact == true) 3-Shape 悬浮毛玻璃顶栏 / 缩放重置 / 底部融合工具坞
  // ---------------------------------------------------------------------------

  Widget _buildCompactTopBar(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required bool isAiEdit,
    required bool isExecuting,
    required bool hasImage,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isReviewing = vm.inpaint.isReviewingResult;
    final activeResult = vm.inpaint.activeResult;
    final hasMask =
        inpaint.selectionRect != null || inpaint.brushStrokes.isNotEmpty;

    final modeLabel = switch (inpaint.mode) {
      InpaintMode.focus => l10n.inpaintModeFocus,
      InpaintMode.standard => l10n.inpaintModeStandard,
      InpaintMode.aiEdit => l10n.inpaintModeAiEdit,
    };

    final Color dotColor;
    final String? costShort;
    final Color costColor;
    if (isAiEdit) {
      dotColor = colors.primary;
      costShort = null;
      costColor = colors.textSecondary;
    } else {
      final geometry = vm.inpaint.geometry;
      final inpaintModel = inpaint.customModel ?? vm.params.model;
      final mediumEffort =
          inpaintModel == NaiModel.v5Full && vm.params.isMediumEffort;
      final steps = mediumEffort
          ? NaiEffort.mediumSteps
          : (inpaint.customSteps ?? vm.params.steps);
      final isFree = geometry.isOpusFree && steps <= 28;
      dotColor = isFree ? colors.success : colors.warning;
      costShort = isFree ? l10n.inpaintFreeShort : l10n.inpaintPointsShort;
      costColor = isFree ? colors.success : colors.warning;
    }

    return Positioned(
      top: _topSafeInset + 8,
      left: 12,
      right: 12,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // 左：融合毛玻璃胶囊 [ 返回 | ● 模式 · 免费 ] (30px 控件 + 3px 边距 + 1px 描边 = 38px，与右侧胶囊像素级等高同心)
          Flexible(
            child: AppFloatingDock(
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.fromLTRB(3, 3, 11, 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_exit_button'),
                    icon: Icons.arrow_back_rounded,
                    size: 30,
                    iconSize: 17,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.inpaintExit,
                    onPressed: isExecuting
                        ? null
                        : (widget.onExit ??
                              () => vm.layout.exitInpaintMode(
                                expandSidebar: false,
                              )),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Container(
                      width: 1,
                      height: 15,
                      color: colors.borderSubtle,
                    ),
                  ),
                  Flexible(
                    child: AppTactilePressable(
                      tier: AppTactileTier.micro,
                      hapticTier: AppHapticTier.light,
                      onTap: widget.onToggleParams,
                      child: SizedBox(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: modeLabel,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    if (costShort != null) ...[
                                      TextSpan(
                                        text: ' · ',
                                        style: TextStyle(
                                          color: colors.textMuted,
                                        ),
                                      ),
                                      TextSpan(
                                        text: costShort,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: costColor,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),

          // 右：合并毛玻璃动作胶囊 (全 3px 同心内边距，与左胶囊 38px 严格等高齐平)
          if (hasImage && !isAiEdit && !isReviewing)
            AppFloatingDock(
              key: const ValueKey('inpaint-history-dock'),
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_undo_button'),
                    icon: Icons.undo_rounded,
                    tooltip: l10n.inpaintUndoMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: vm.inpaint.canUndoMask
                        ? vm.inpaint.undoMask
                        : null,
                  ),
                  const SizedBox(width: 2),
                  AppIconButton(
                    key: const Key('inpaint_redo_button'),
                    icon: Icons.redo_rounded,
                    tooltip: l10n.inpaintRedoMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: vm.inpaint.canRedoMask
                        ? vm.inpaint.redoMask
                        : null,
                  ),
                  const SizedBox(width: 2),
                  ValueListenableBuilder<bool>(
                    valueListenable: _maskVisibleNotifier,
                    builder: (context, visible, _) => AppIconButton(
                      key: const Key('inpaint_mask_visibility_button'),
                      icon: visible
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      tooltip: visible
                          ? l10n.inpaintToggleMaskVisibility
                          : l10n.inpaintShowMask,
                      size: 30,
                      iconSize: 16,
                      radius: AppRadius.pill,
                      variant: visible
                          ? AppIconButtonVariant.ghost
                          : AppIconButtonVariant.primary,
                      onPressed: () => _maskVisibleNotifier.value = !visible,
                    ),
                  ),
                  const SizedBox(width: 2),
                  AppIconButton(
                    key: const Key('inpaint_clear_mask_button'),
                    icon: Icons.delete_sweep_outlined,
                    tooltip: l10n.inpaintClearMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    iconColor: hasMask ? colors.error : null,
                    backgroundColor: hasMask ? colors.errorSurface : null,
                    onPressed: hasMask ? vm.inpaint.clearMask : null,
                  ),
                ],
              ),
            )
          else if (hasImage &&
              isReviewing &&
              activeResult != null &&
              activeResult.isUnsaved)
            AppFloatingDock(
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.all(3),
              child: AppIconButton(
                key: const Key('inpaint_save_result_button'),
                icon: Icons.download_rounded,
                tooltip: l10n.save,
                size: 30,
                iconSize: 17,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.primary,
                onPressed: () {
                  if (vm.canvas.selectedImage?.id != activeResult.id) {
                    vm.canvas.selectImage(activeResult);
                  }
                  saveOrExportSelectedCanvasImage(context, vm);
                },
              ),
            ),
        ],
      ),
    );
  }

  /// 移动端缩放复位胶囊：仅在双指缩放或明显平移偏离默认视图时居中轻盈浮现，默认态零占位
  Widget _buildCompactZoomResetPill(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Positioned(
      top: _topSafeInset + 54,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<Matrix4>(
        valueListenable: _transformController,
        builder: (context, _, _) {
          final scale = _currentScale;
          final isDefaultView =
              (scale - 1.0).abs() < 0.02 &&
              _transformController.value.storage[12].abs() < 8.0 &&
              _transformController.value.storage[13].abs() < 8.0;
          if (isDefaultView) return const SizedBox.shrink();
          return Center(
            child: Tooltip(
              message: l10n.inpaintZoomReset,
              child: AppTactilePressable(
                key: const Key('inpaint_zoom_reset_text'),
                tier: AppTactileTier.button,
                hapticTier: AppHapticTier.light,
                onTap: _resetViewport,
                child: AppFloatingDock(
                  surface: AppFloatingDockSurface.glassPill,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.fit_screen_rounded,
                        size: 13.5,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${(scale * 100).round()}%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: colors.primary,
                        ),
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

  /// 移动端底部融合悬浮操作区：上方条件浮现状态/对比/笔刷条 + 底部单一毛玻璃主坞
  Widget _buildCompactBottomStack(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required int srcW,
    required int srcH,
    required bool isAiEdit,
    required bool isExecuting,
    required bool hasImage,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final minSide = math.min(srcW, srcH);
    final showBrushSize =
        hasImage &&
        !isAiEdit &&
        !isExecuting &&
        !vm.inpaint.isReviewingResult &&
        (vm.inpaint.tool == InpaintTool.brush ||
            vm.inpaint.tool == InpaintTool.eraser);

    final ctaLabel = isExecuting
        ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
        : (isAiEdit
              ? l10n.startAiEdit
              : (vm.inpaint.hasResults ? l10n.inpaintRetry : l10n.startInpaint));
    final ctaEnabled = hasImage && !isExecuting && !vm.isGenerating;
    final ctaBg = ctaEnabled ? colors.primary : colors.mutedBackground;
    final ctaFg = ctaEnabled ? colors.onPrimary : colors.textMuted;

    return Positioned(
      bottom: _bottomSafeInset + 12,
      left: 12,
      right: 12,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 1. 条件浮现二级胶囊 (运行状态 / 修复对比应用 / 笔刷尺寸，三者互斥永不堆叠)
          if (isExecuting) ...[
            AppFloatingDock(
              key: const ValueKey('inpaint-status'),
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: AppIconLabel(
                leading: SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
                  ),
                ),
                label: l10n.inpaintOverlayInProgress,
                gap: 8,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ] else if (hasImage && vm.inpaint.hasResults) ...[
            _buildResultReviewPill(
              context,
              vm,
              isAiEdit: isAiEdit,
              glass: true,
            ),
            const SizedBox(height: 8),
          ] else if (showBrushSize)
            ValueListenableBuilder<bool>(
              valueListenable: _isPanModeNotifier,
              builder: (context, isPanMode, _) => AppPanelReveal(
                visible: !isPanMode,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _buildBrushSizePill(
                    context,
                    vm,
                    inpaint,
                    minSide: minSide,
                    glass: true,
                  ),
                ),
              ),
            ),

          // 2. 底部单一融合毛玻璃操作坞 (对齐 Stage A MobileStudioFloatingDock 视觉标尺)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ValueListenableBuilder<bool>(
              valueListenable: _isPanModeNotifier,
              builder: (context, isPanMode, _) {
                Widget toolIcon({
                  required Key key,
                  required InpaintTool tool,
                  required IconData icon,
                  required String tooltip,
                }) {
                  final selected =
                      !isPanMode &&
                      !vm.inpaint.isReviewingResult &&
                      vm.inpaint.tool == tool;
                  return AppIconButton(
                    key: key,
                    icon: icon,
                    tooltip: tooltip,
                    size: 36,
                    iconSize: 18.5,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    iconColor: selected ? colors.primary : null,
                    backgroundColor: selected ? colors.primaryTint : null,
                    onPressed: hasImage
                        ? () {
                            _isPanModeNotifier.value = false;
                            vm.inpaint.setTool(tool);
                          }
                        : null,
                  );
                }

                return AppFloatingDock(
                  key: const Key('mobile_inpaint_floating_dock'),
                  surface: AppFloatingDockSurface.glassDock,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.fromLTRB(6, 5, 5, 5),
                  child: SizedBox(
                    height: 40,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isAiEdit) ...[
                          AppIconButton(
                            key: const Key('inpaint_pan_toggle_button'),
                            icon: Icons.pan_tool_outlined,
                            tooltip: l10n.inpaintToolPan,
                            size: 36,
                            iconSize: 18,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.ghost,
                            iconColor: isPanMode ? colors.primary : null,
                            backgroundColor: isPanMode
                                ? colors.primaryTint
                                : null,
                            onPressed: hasImage
                                ? () => _isPanModeNotifier.value = !isPanMode
                                : null,
                          ),
                          const SizedBox(width: 1),
                          toolIcon(
                            key: const Key('inpaint_tool_rect_button'),
                            tool: InpaintTool.rect,
                            icon: Icons.crop_free_rounded,
                            tooltip: l10n.inpaintToolRect,
                          ),
                          const SizedBox(width: 1),
                          toolIcon(
                            key: const Key('inpaint_tool_brush_button'),
                            tool: InpaintTool.brush,
                            icon: Icons.brush_rounded,
                            tooltip: l10n.inpaintToolBrush,
                          ),
                          const SizedBox(width: 1),
                          toolIcon(
                            key: const Key('inpaint_tool_eraser_button'),
                            tool: InpaintTool.eraser,
                            icon: Icons.layers_clear_rounded,
                            tooltip: l10n.inpaintToolEraser,
                          ),
                        ] else ...[
                          AppIconButton(
                            key: const Key('inpaint_mobile_import_button'),
                            icon: Icons.add_photo_alternate_outlined,
                            tooltip: l10n.inpaintImportImage,
                            size: 36,
                            iconSize: 18.5,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.ghost,
                            onPressed: () =>
                                pickAndImportImageForInpaint(context, vm),
                          ),
                        ],
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Container(
                            width: 1,
                            height: 18,
                            color: colors.borderDefault,
                          ),
                        ),
                        AppIconButton(
                          key: const Key('mobile_inpaint_params_toggle'),
                          icon: Icons.tune_rounded,
                          tooltip: l10n.inpaintParamsToggleTooltip,
                          size: 36,
                          iconSize: 18.5,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.ghost,
                          iconColor: widget.paramsExpanded
                              ? colors.primary
                              : null,
                          backgroundColor: widget.paramsExpanded
                              ? colors.primaryTint
                              : null,
                          onPressed: widget.onToggleParams,
                        ),
                        const SizedBox(width: 5),
                        Semantics(
                          container: true,
                          button: true,
                          enabled: ctaEnabled,
                          child: AppTactilePressable(
                            key: const Key('inpaint_canvas_start_button'),
                            tier: AppTactileTier.button,
                            hapticTier: AppHapticTier.medium,
                            enabled: ctaEnabled,
                            onTap: ctaEnabled
                                ? () => vm.inpaint.executeInpaint()
                                : null,
                            child: AnimatedContainer(
                              duration: AppMotion.resolveDuration(
                                context,
                                AppMotionDurations.quick,
                              ),
                              curve: AppMotionCurves.smoothOut,
                              height: 40,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: ctaBg,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                                border: Border.all(
                                  color: ctaFg.withValues(alpha: 0.14),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isExecuting)
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              ctaFg,
                                            ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      isAiEdit
                                          ? Icons.auto_awesome
                                          : (vm.inpaint.hasResults
                                                ? Icons.refresh_rounded
                                                : Icons.auto_fix_high_outlined),
                                      size: 15.5,
                                      color: ctaFg,
                                    ),
                                  const SizedBox(width: 5),
                                  Text(
                                    ctaLabel,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: ctaFg,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 本地拖动、松手提交的非线性笔刷大小滑条 (平方映射：小笔刷区间更细腻，
/// 拖动期间零 notifyListeners，同时通过回调驱动画布中心圆环实时预览)
class _BrushSizeSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final ValueChanged<double?> onPreviewChanged;
  final ValueChanged<double> onCommit;

  const _BrushSizeSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onPreviewChanged,
    required this.onCommit,
  });

  @override
  State<_BrushSizeSlider> createState() => _BrushSizeSliderState();
}

class _BrushSizeSliderState extends State<_BrushSizeSlider> {
  double? _dragNormalized;

  double _toSlider(double radius) {
    final norm = ((radius - widget.min) / (widget.max - widget.min)).clamp(
      0.0,
      1.0,
    );
    return math.sqrt(norm);
  }

  double _fromSlider(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return widget.min + clamped * clamped * (widget.max - widget.min);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sliderValue =
        _dragNormalized ??
        _toSlider(widget.value.clamp(widget.min, widget.max));
    return SizedBox(
      width: 92,
      height: 28,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 3,
          activeTrackColor: colors.primary,
          inactiveTrackColor: colors.mutedBackground,
          thumbColor: colors.primary,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        ),
        child: Slider(
          value: sliderValue,
          min: 0.0,
          max: 1.0,
          onChanged: (t) {
            setState(() => _dragNormalized = t);
            widget.onPreviewChanged(_fromSlider(t));
          },
          onChangeEnd: (t) {
            final radius = _fromSlider(t);
            setState(() => _dragNormalized = null);
            widget.onCommit(radius);
          },
        ),
      ),
    );
  }
}

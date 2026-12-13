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
          final selected = !isPanMode && vm.inpaint.tool == tool;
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
              visible: showBrushSize && !isPanMode,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.micro,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: AppFloatingDock(
                  key: const ValueKey('inpaint-brush-size-dock'),
                  radius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 2,
                  ),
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
                        onPreviewChanged: (v) =>
                            _brushSliderPreviewNotifier.value = v,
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
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: colors.textSecondary,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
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
                    : Icons.auto_fix_high_outlined,
                label: isExecuting
                    ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
                    : (isAiEdit ? l10n.startAiEdit : l10n.startInpaint),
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

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/board_dot_grid_painter.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_business_mirror_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_component_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_extended_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_motion_cards.dart';

enum _DevBoardCategory {
  core,
  motion,
  layout,
  business;

  String labelOf(AppLocalizations l10n) => switch (this) {
    _DevBoardCategory.core => l10n.devBoardCategoryCore,
    _DevBoardCategory.motion => l10n.devBoardCategoryMotion,
    _DevBoardCategory.layout => l10n.devBoardCategoryLayout,
    _DevBoardCategory.business => l10n.devBoardCategoryBusiness,
  };
}

class _DevBoardNodeMeta {
  final String id;
  final _DevBoardCategory category;
  final IconData icon;
  final String Function(AppLocalizations l10n) labelOf;
  final Offset initialOffset;
  final double width;
  final double estimatedHeight;

  const _DevBoardNodeMeta({
    required this.id,
    required this.category,
    required this.icon,
    required this.labelOf,
    required this.initialOffset,
    required this.width,
    required this.estimatedHeight,
  });
}

/// 开发者组件与动效自由画板（对齐批注页的 6000×6000 点阵无限画板交互）
///
/// - 空白区域拖拽、中键/右键、按住空格或切换漫游模式均可平滑平移；
/// - 滚轮/双指以光标或质心为不动点精准缩放；
/// - 全部组件与动效展示板均可按住顶栏自由拖拽排布，支持顶部飞镜跳转与一键触发全部动画。
class DeveloperShowcaseBoardPage extends StatefulWidget {
  final Future<void> Function()? onCloseWindow;

  const DeveloperShowcaseBoardPage({super.key, this.onCloseWindow});

  static Future<void> show(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    return showAppModalPage<void>(
      context: context,
      builder: (_) => DeveloperShowcaseBoardPage(onCloseWindow: onCloseWindow),
    );
  }

  @override
  State<DeveloperShowcaseBoardPage> createState() =>
      _DeveloperShowcaseBoardPageState();
}

class _DeveloperShowcaseBoardPageState extends State<DeveloperShowcaseBoardPage>
    with SingleTickerProviderStateMixin {
  static const double _colGap = 456.0;
  static const int _columnsPerRow = 4;
  static const double _rowVerticalGap = 56.0;
  static const double _boardEdgeMargin = 40.0;
  static const double _boardOuterPadding = 600.0;
  static const double _topChromeSafeInset = 84.0;
  static const double _bottomChromeSafeInset = 88.0;

  static final List<_DevBoardNodeMeta> _nodeMetas = [
    _DevBoardNodeMeta(
      id: 'buttons',
      category: _DevBoardCategory.core,
      icon: Icons.touch_app_outlined,
      labelOf: (l10n) => l10n.devBoardGroupButtons,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 580,
    ),
    _DevBoardNodeMeta(
      id: 'badges',
      category: _DevBoardCategory.core,
      icon: Icons.verified_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBadges,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 480,
    ),
    _DevBoardNodeMeta(
      id: 'forms',
      category: _DevBoardCategory.core,
      icon: Icons.input_rounded,
      labelOf: (l10n) => l10n.devBoardGroupForms,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 740,
    ),
    _DevBoardNodeMeta(
      id: 'navigation',
      category: _DevBoardCategory.core,
      icon: Icons.view_carousel_outlined,
      labelOf: (l10n) => l10n.devBoardGroupNavigation,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 680,
    ),
    _DevBoardNodeMeta(
      id: 'containers',
      category: _DevBoardCategory.core,
      icon: Icons.dashboard_outlined,
      labelOf: (l10n) => l10n.devBoardGroupContainers,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 760,
    ),
    _DevBoardNodeMeta(
      id: 'motion_states',
      category: _DevBoardCategory.motion,
      icon: Icons.animation_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionBasic,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 620,
    ),
    _DevBoardNodeMeta(
      id: 'motion_reveal',
      category: _DevBoardCategory.motion,
      icon: Icons.auto_awesome_motion_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionReveal,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 820,
    ),
    _DevBoardNodeMeta(
      id: 'overlays',
      category: _DevBoardCategory.layout,
      icon: Icons.layers_outlined,
      labelOf: (l10n) => l10n.devBoardGroupOverlays,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 780,
    ),
    _DevBoardNodeMeta(
      id: 'layout_chrome',
      category: _DevBoardCategory.layout,
      icon: Icons.view_column_outlined,
      labelOf: (l10n) => l10n.devBoardGroupLayoutChrome,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 860,
    ),
    _DevBoardNodeMeta(
      id: 'media_dialogs',
      category: _DevBoardCategory.layout,
      icon: Icons.collections_outlined,
      labelOf: (l10n) => l10n.devBoardGroupMediaDialogs,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 620,
    ),
    _DevBoardNodeMeta(
      id: 'motion_curves',
      category: _DevBoardCategory.motion,
      icon: Icons.show_chart_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionCurves,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 520,
    ),
    _DevBoardNodeMeta(
      id: 'surface_dropdowns',
      category: _DevBoardCategory.layout,
      icon: Icons.palette_outlined,
      labelOf: (l10n) => l10n.devBoardGroupSurfaceDropdowns,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 760,
    ),
    _DevBoardNodeMeta(
      id: 'pan_gestures',
      category: _DevBoardCategory.layout,
      icon: Icons.open_with_rounded,
      labelOf: (l10n) => l10n.devBoardGroupPanGestures,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 300,
    ),
    _DevBoardNodeMeta(
      id: 'business_shared',
      category: _DevBoardCategory.business,
      icon: Icons.cloud_sync_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessShared,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 920,
    ),
    _DevBoardNodeMeta(
      id: 'business_settings',
      category: _DevBoardCategory.business,
      icon: Icons.receipt_long_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessSettings,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 1680,
    ),
    _DevBoardNodeMeta(
      id: 'business_studio',
      category: _DevBoardCategory.business,
      icon: Icons.brush_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessStudio,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 1320,
    ),
    _DevBoardNodeMeta(
      id: 'business_studio_controls',
      category: _DevBoardCategory.business,
      icon: Icons.tune_rounded,
      labelOf: (l10n) => l10n.devBoardGroupBusinessStudioControls,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 760,
    ),
    _DevBoardNodeMeta(
      id: 'viewport_hud',
      category: _DevBoardCategory.layout,
      icon: Icons.monitor_heart_outlined,
      labelOf: (l10n) => l10n.devBoardGroupViewportHud,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 460,
    ),
    _DevBoardNodeMeta(
      id: 'business_workspace_proot',
      category: _DevBoardCategory.business,
      icon: Icons.terminal_rounded,
      labelOf: (l10n) => l10n.devBoardGroupBusinessWorkspaceProot,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 440,
    ),
    _DevBoardNodeMeta(
      id: 'business_studio_chat_media',
      category: _DevBoardCategory.business,
      icon: Icons.auto_awesome_mosaic_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessStudioChatMedia,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin,
      ),
      width: 416,
      estimatedHeight: 440,
    ),
  ];

  static final Map<String, _DevBoardNodeMeta> _metaById = {
    for (final m in _nodeMetas) m.id: m,
  };

  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _cameraAnimController = AnimationController(
    vsync: this,
    duration: AppMotionDurations.medium,
  );
  Animation<Matrix4>? _cameraAnimation;

  final ValueNotifier<bool> _isSpacePressedNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _isPanActiveNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isBoardDraggingNotifier = ValueNotifier<bool>(
    false,
  );
  late final Listenable _panCursorListenable = Listenable.merge([
    _isSpacePressedNotifier,
    _isBoardDraggingNotifier,
  ]);
  final GlobalKey _canvasListenerKey = GlobalKey();
  final Map<String, double> _measuredHeights = <String, double>{};
  final Set<String> _manuallyMovedNodeIds = <String>{};
  late final Map<String, ValueNotifier<Offset>> _nodeOffsetNotifiers =
      _createOffsetNotifiers(_buildDefaultOffsets());
  late final ValueNotifier<double> _boardCanvasExtentNotifier =
      ValueNotifier<double>(_computeCanvasExtent(_currentOffsetsSnapshot()));
  late final ValueNotifier<List<String>> _nodeOrderNotifier =
      ValueNotifier<List<String>>([for (final m in _nodeMetas) m.id]);

  bool _isPanMode = false;
  int _triggerAllEpoch = 0;
  bool _hasInitialCentered = false;
  bool _hasInitialMeasuredFit = false;
  bool _initialLayoutSettled = false;
  bool _hasUserInteractedWithCamera = false;
  bool _layoutSyncScheduled = false;
  Size _viewportSize = Size.zero;

  final Set<int> _boardPointers = {};
  Offset _lastViewportFocal = Offset.zero;
  double _lastGestureScale = 1.0;
  int _gesturePointerCount = 0;

  Map<String, ValueNotifier<Offset>> _createOffsetNotifiers(
    Map<String, Offset> initialOffsets,
  ) {
    return <String, ValueNotifier<Offset>>{
      for (final meta in _nodeMetas)
        meta.id: ValueNotifier<Offset>(
          initialOffsets[meta.id] ?? meta.initialOffset,
        ),
    };
  }

  Map<String, Offset> _currentOffsetsSnapshot() {
    return <String, Offset>{
      for (final entry in _nodeOffsetNotifiers.entries)
        entry.key: entry.value.value,
    };
  }

  double _heightOf(_DevBoardNodeMeta meta) =>
      _measuredHeights[meta.id] ?? meta.estimatedHeight;

  Map<String, Offset> _buildDefaultOffsets() {
    final offsets = <String, Offset>{};
    var currentY = kDevBoardOrigin;
    for (
      var rowStart = 0;
      rowStart < _nodeMetas.length;
      rowStart += _columnsPerRow
    ) {
      final rowEnd = (rowStart + _columnsPerRow).clamp(0, _nodeMetas.length);
      var maxRowHeight = 0.0;
      for (var i = rowStart; i < rowEnd; i++) {
        final meta = _nodeMetas[i];
        final col = i - rowStart;
        offsets[meta.id] = Offset(kDevBoardOrigin + _colGap * col, currentY);
        final h = _heightOf(meta);
        if (h > maxRowHeight) maxRowHeight = h;
      }
      currentY += maxRowHeight + _rowVerticalGap;
    }
    return offsets;
  }

  void _syncPanActive() {
    final next = _isPanMode || _isSpacePressedNotifier.value;
    if (_isPanActiveNotifier.value != next) {
      _isPanActiveNotifier.value = next;
    }
  }

  void _setPanMode(bool value) {
    if (_isPanMode == value) return;
    setState(() => _isPanMode = value);
    _syncPanActive();
  }

  double _computeCanvasExtent(Map<String, Offset> offsets) {
    var maxRight = 0.0;
    var maxBottom = 0.0;
    for (final meta in _nodeMetas) {
      final pos = offsets[meta.id] ?? meta.initialOffset;
      final right = pos.dx + meta.width;
      final bottom = pos.dy + _heightOf(meta);
      if (right > maxRight) maxRight = right;
      if (bottom > maxBottom) maxBottom = bottom;
    }
    final requiredExtent =
        (maxRight > maxBottom ? maxRight : maxBottom) + _boardOuterPadding;
    return requiredExtent > kDevBoardCanvasSize
        ? requiredExtent
        : kDevBoardCanvasSize;
  }

  Offset _clampNodeOffset(
    Offset pos,
    _DevBoardNodeMeta meta,
    double canvasExtent,
  ) {
    final maxX = (canvasExtent - meta.width - _boardEdgeMargin).clamp(
      _boardEdgeMargin,
      double.infinity,
    );
    final maxY = (canvasExtent - _heightOf(meta) - _boardEdgeMargin).clamp(
      _boardEdgeMargin,
      double.infinity,
    );
    return Offset(
      pos.dx.clamp(_boardEdgeMargin, maxX),
      pos.dy.clamp(_boardEdgeMargin, maxY),
    );
  }

  void _handleNodeSizeChanged(String nodeId, Size size) {
    if (!size.height.isFinite || size.height <= 0) return;
    final prev = _measuredHeights[nodeId];
    final threshold = _initialLayoutSettled ? 1.0 : 0.5;
    if (prev != null && (prev - size.height).abs() < threshold) return;
    _measuredHeights[nodeId] = size.height;
    _scheduleMeasuredLayoutSync();
  }

  void _scheduleMeasuredLayoutSync() {
    if (_layoutSyncScheduled) return;
    _layoutSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutSyncScheduled = false;
      if (!mounted) return;
      _syncMeasuredLayout();
    });
  }

  void _syncMeasuredLayout() {
    final defaults = _buildDefaultOffsets();
    final nextOffsets = <String, Offset>{};

    for (final meta in _nodeMetas) {
      final id = meta.id;
      final existing = _nodeOffsetNotifiers[id]?.value;
      final desired = _manuallyMovedNodeIds.contains(id) && existing != null
          ? existing
          : (defaults[id] ?? meta.initialOffset);
      nextOffsets[id] = desired;
    }

    final nextExtent = _computeCanvasExtent(nextOffsets);
    for (final id in _manuallyMovedNodeIds) {
      final pos = nextOffsets[id];
      final meta = _metaById[id];
      if (pos == null || meta == null) continue;
      final clamped = _clampNodeOffset(pos, meta, nextExtent);
      if ((clamped - pos).distance > 0.5) {
        nextOffsets[id] = clamped;
      }
    }

    if ((_boardCanvasExtentNotifier.value - nextExtent).abs() > 0.5) {
      _boardCanvasExtentNotifier.value = nextExtent;
    }
    for (final entry in nextOffsets.entries) {
      final notifier = _nodeOffsetNotifiers[entry.key];
      if (notifier != null && (notifier.value - entry.value).distance > 0.5) {
        notifier.value = entry.value;
      }
    }
    if (!_initialLayoutSettled &&
        _measuredHeights.length >= _nodeMetas.length) {
      _initialLayoutSettled = true;
      if (!_hasInitialMeasuredFit &&
          !_hasUserInteractedWithCamera &&
          !_viewportSize.isEmpty) {
        _hasInitialMeasuredFit = true;
        _fitAll(animate: false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    AppDeveloperDebugController.instance.enterBoard();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    _isSpacePressedNotifier.addListener(_syncPanActive);
    _cameraAnimController.addListener(_onCameraTick);
  }

  @override
  void dispose() {
    AppDeveloperDebugController.instance.leaveBoard();
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _isSpacePressedNotifier.removeListener(_syncPanActive);
    _cameraAnimController.removeListener(_onCameraTick);
    _cameraAnimController.dispose();
    _isSpacePressedNotifier.dispose();
    _isPanActiveNotifier.dispose();
    _isBoardDraggingNotifier.dispose();
    for (final notifier in _nodeOffsetNotifiers.values) {
      notifier.dispose();
    }
    _boardCanvasExtentNotifier.dispose();
    _nodeOrderNotifier.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _onCameraTick() {
    final anim = _cameraAnimation;
    if (anim != null) {
      _transformController.value = anim.value;
    }
  }

  void _animateCameraTo(Matrix4 target) {
    if (AppMotion.shouldReduceMotion(context)) {
      _cameraAnimController.stop();
      _transformController.value = target;
      return;
    }
    _cameraAnimation =
        Matrix4Tween(
          begin: _transformController.value.clone(),
          end: target,
        ).animate(
          CurvedAnimation(
            parent: _cameraAnimController,
            curve: AppMotionCurves.smoothOut,
          ),
        );
    _cameraAnimController.forward(from: 0.0);
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!mounted) return false;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent == true;

    if (event.logicalKey == LogicalKeyboardKey.escape &&
        event is KeyDownEvent) {
      if (!isCurrentRoute) return false;
      if (isEditingTextFocus()) {
        FocusManager.instance.primaryFocus?.unfocus();
        return true;
      }
      Navigator.of(context).pop();
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyUpEvent) {
        if (_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = false;
          return true;
        }
        return false;
      }
      if (!isCurrentRoute || isEditingTextFocus()) return false;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (!_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = true;
        }
        return true;
      }
    }

    if (!isCurrentRoute || event is! KeyDownEvent || isEditingTextFocus()) {
      return false;
    }

    final keyboard = HardwareKeyboard.instance;
    final hasPrimaryModifier =
        keyboard.isControlPressed || keyboard.isMetaPressed;
    if (hasPrimaryModifier) {
      if (event.logicalKey == LogicalKeyboardKey.equal ||
          event.logicalKey == LogicalKeyboardKey.add ||
          event.logicalKey == LogicalKeyboardKey.numpadAdd) {
        _zoomByFactor(1.18);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.minus ||
          event.logicalKey == LogicalKeyboardKey.numpadSubtract) {
        _zoomByFactor(0.84);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit0 ||
          event.logicalKey == LogicalKeyboardKey.numpad0) {
        _resetZoomToOne();
        return true;
      }
    } else if (!keyboard.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyR) {
      _triggerAllAnimations();
      return true;
    }
    return false;
  }

  Matrix4 _scaleAround(
    double targetScale,
    Offset anchor, {
    Offset? nextAnchor,
  }) {
    final current = _transformController.value;
    final scale = targetScale.clamp(kDevBoardMinScale, kDevBoardMaxScale);
    final scenePoint = MatrixUtils.transformPoint(
      Matrix4.inverted(current),
      anchor,
    );
    final destination = nextAnchor ?? anchor;
    return Matrix4.identity()
      ..storage[0] = scale
      ..storage[5] = scale
      ..storage[10] = 1.0
      ..storage[12] = destination.dx - scenePoint.dx * scale
      ..storage[13] = destination.dy - scenePoint.dy * scale
      ..storage[15] = 1.0;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final scrollDelta = event.scrollDelta.dy;
      if (!scrollDelta.isFinite || scrollDelta == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        _hasUserInteractedWithCamera = true;
        _cameraAnimController.stop();
        final zoomFactor = scrollDelta < 0 ? 1.08 : 0.92;
        final currentScale = _transformController.value.storage[0];
        final targetScale = (currentScale * zoomFactor).clamp(
          kDevBoardMinScale,
          kDevBoardMaxScale,
        );
        if ((targetScale / currentScale - 1.0).abs() < 0.001) return;
        _transformController.value = _scaleAround(
          targetScale,
          event.localPosition,
        );
      });
    } else if (event is PointerScaleEvent) {
      if (!event.scale.isFinite || event.scale <= 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        _hasUserInteractedWithCamera = true;
        _cameraAnimController.stop();
        final currentScale = _transformController.value.storage[0];
        _transformController.value = _scaleAround(
          currentScale * event.scale,
          event.localPosition,
        );
      });
    }
  }

  Offset _viewportFocalOf(Offset globalPos) {
    final box =
        _canvasListenerKey.currentContext?.findRenderObject() as RenderBox? ??
        context.findRenderObject() as RenderBox?;
    return box != null ? box.globalToLocal(globalPos) : globalPos;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _boardPointers.add(event.pointer);
    final isMidOrRight =
        (event.buttons & kMiddleMouseButton) != 0 ||
        (event.buttons & kSecondaryMouseButton) != 0;
    final isPrimaryPan =
        (event.buttons & kPrimaryMouseButton) != 0 &&
        (_isPanMode || _isSpacePressedNotifier.value);
    if (_boardPointers.length == 1 && (isMidOrRight || isPrimaryPan)) {
      _hasUserInteractedWithCamera = true;
      _cameraAnimController.stop();
      _isBoardDraggingNotifier.value = true;
    } else if (_boardPointers.length >= 2 && _isBoardDraggingNotifier.value) {
      _isBoardDraggingNotifier.value = false;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_isBoardDraggingNotifier.value) return;
    final m = _transformController.value.clone();
    m.storage[12] += event.localDelta.dx;
    m.storage[13] += event.localDelta.dy;
    _transformController.value = m;
  }

  void _handlePointerUpOrCancel(PointerEvent event) {
    _boardPointers.remove(event.pointer);
    if (_boardPointers.isEmpty && _isBoardDraggingNotifier.value) {
      _isBoardDraggingNotifier.value = false;
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_isBoardDraggingNotifier.value) return;
    _hasUserInteractedWithCamera = true;
    _cameraAnimController.stop();
    _lastViewportFocal = _viewportFocalOf(details.focalPoint);
    _lastGestureScale = 1.0;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (_isBoardDraggingNotifier.value) return;
    if (!details.scale.isFinite || details.scale <= 0) return;
    final viewportFocal = _viewportFocalOf(details.focalPoint);
    if (_gesturePointerCount == details.pointerCount) {
      _transformController.value = _scaleAround(
        _transformController.value.storage[0] *
            details.scale /
            _lastGestureScale,
        _lastViewportFocal,
        nextAnchor: viewportFocal,
      );
    }
    _lastViewportFocal = viewportFocal;
    _lastGestureScale = details.scale;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _gesturePointerCount = 0;
    _lastGestureScale = 1.0;
  }

  Matrix4 _computeFitAllMatrix(Size viewSize) {
    if (viewSize.isEmpty) return Matrix4.identity();
    final offsets = _currentOffsetsSnapshot();
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final meta in _nodeMetas) {
      final pos = offsets[meta.id] ?? meta.initialOffset;
      final nodeHeight = _heightOf(meta);
      if (pos.dx < minX) minX = pos.dx;
      if (pos.dy < minY) minY = pos.dy;
      if (pos.dx + meta.width > maxX) maxX = pos.dx + meta.width;
      if (pos.dy + nodeHeight > maxY) {
        maxY = pos.dy + nodeHeight;
      }
    }
    final contentWidth = (maxX - minX).clamp(1.0, double.infinity);
    final contentHeight = (maxY - minY).clamp(1.0, double.infinity);
    final availWidth = (viewSize.width - 96).clamp(160.0, double.infinity);
    final availHeight =
        (viewSize.height - _topChromeSafeInset - _bottomChromeSafeInset).clamp(
          160.0,
          double.infinity,
        );
    final scale =
        (availWidth / contentWidth < availHeight / contentHeight
                ? availWidth / contentWidth
                : availHeight / contentHeight)
            .clamp(kDevBoardMinScale, 0.92);
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    final safeCenterY =
        _topChromeSafeInset +
        (viewSize.height - _topChromeSafeInset - _bottomChromeSafeInset) / 2;
    final tx = viewSize.width / 2 - centerX * scale;
    final ty = safeCenterY - centerY * scale;
    return Matrix4.identity()
      ..storage[0] = scale
      ..storage[5] = scale
      ..storage[10] = 1.0
      ..storage[12] = tx
      ..storage[13] = ty
      ..storage[15] = 1.0;
  }

  void _fitAll({bool animate = true}) {
    if (_viewportSize.isEmpty) return;
    final target = _computeFitAllMatrix(_viewportSize);
    if (animate) {
      _animateCameraTo(target);
    } else {
      _transformController.value = target;
    }
  }

  void _focusNode(_DevBoardNodeMeta meta) {
    if (_viewportSize.isEmpty) return;
    _hasUserInteractedWithCamera = true;
    AppHaptics.selection();
    _bringToFront(meta.id);
    final pos = _nodeOffsetNotifiers[meta.id]?.value ?? meta.initialOffset;
    final nodeHeight = _heightOf(meta);
    final availWidth = (_viewportSize.width - 64).clamp(160.0, double.infinity);
    final availHeight =
        (_viewportSize.height - _topChromeSafeInset - _bottomChromeSafeInset)
            .clamp(160.0, double.infinity);
    final maxFocusScale = _viewportSize.width < 600 ? 0.78 : 1.0;
    final fitWidthScale = availWidth / meta.width;
    final fitHeightScale = availHeight / nodeHeight;
    final targetScale =
        (fitWidthScale < fitHeightScale ? fitWidthScale : fitHeightScale).clamp(
          kDevBoardMinScale,
          maxFocusScale,
        );
    final centerX = pos.dx + meta.width / 2;
    final centerY = pos.dy + nodeHeight / 2;
    final safeCenterY =
        _topChromeSafeInset +
        (_viewportSize.height - _topChromeSafeInset - _bottomChromeSafeInset) /
            2;
    final tx = _viewportSize.width / 2 - centerX * targetScale;
    final ty = safeCenterY - centerY * targetScale;
    final target = Matrix4.identity()
      ..storage[0] = targetScale
      ..storage[5] = targetScale
      ..storage[10] = 1.0
      ..storage[12] = tx
      ..storage[13] = ty
      ..storage[15] = 1.0;
    _animateCameraTo(target);
  }

  void _zoomByFactor(double factor) {
    if (_viewportSize.isEmpty) return;
    _hasUserInteractedWithCamera = true;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final currentScale = _transformController.value.storage[0];
    final target = _scaleAround(currentScale * factor, center);
    _animateCameraTo(target);
  }

  void _resetZoomToOne() {
    if (_viewportSize.isEmpty) return;
    _hasUserInteractedWithCamera = true;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _animateCameraTo(_scaleAround(1.0, center));
  }

  void _handleNodeDragDelta(String nodeId, Offset delta) {
    final notifier = _nodeOffsetNotifiers[nodeId];
    final meta = _metaById[nodeId];
    if (notifier == null || meta == null) return;
    _hasUserInteractedWithCamera = true;
    _manuallyMovedNodeIds.add(nodeId);
    final clamped = _clampNodeOffset(
      notifier.value + delta,
      meta,
      _boardCanvasExtentNotifier.value,
    );
    notifier.value = clamped;
  }

  void _bringToFront(String nodeId) {
    final order = _nodeOrderNotifier.value;
    if (order.isNotEmpty && order.last == nodeId) return;
    _nodeOrderNotifier.value = [
      for (final id in order)
        if (id != nodeId) id,
      nodeId,
    ];
  }

  void _resetLayout() {
    AppHaptics.light();
    _manuallyMovedNodeIds.clear();
    final defaults = _buildDefaultOffsets();
    _boardCanvasExtentNotifier.value = _computeCanvasExtent(defaults);
    for (final entry in defaults.entries) {
      _nodeOffsetNotifiers[entry.key]?.value = entry.value;
    }
    _nodeOrderNotifier.value = [for (final m in _nodeMetas) m.id];
    _fitAll();
  }

  void _triggerAllAnimations() {
    AppHaptics.medium();
    setState(() => _triggerAllEpoch++);
  }

  Color _accentForNode(BuildContext context, String id) {
    final colors = context.colors;
    return switch (id) {
      'buttons' => colors.primary,
      'badges' => colors.success,
      'forms' => colors.info,
      'navigation' => colors.tagArtist,
      'containers' => colors.warning,
      'motion_states' => colors.tagCopyright,
      'motion_reveal' => colors.tagCharacter,
      'overlays' => colors.coral,
      'layout_chrome' => colors.info,
      'media_dialogs' => colors.tagArtist,
      'motion_curves' => colors.warning,
      'surface_dropdowns' => colors.primary,
      'pan_gestures' => colors.tagCharacter,
      'business_shared' => colors.success,
      'business_settings' => colors.primary,
      'business_studio' => colors.coral,
      'business_studio_controls' => colors.info,
      'viewport_hud' => colors.success,
      'business_workspace_proot' => colors.warning,
      'business_studio_chat_media' => colors.tagCharacter,
      _ => colors.primary,
    };
  }

  Widget _buildNodeContent(String id) {
    return switch (id) {
      'buttons' => DeveloperButtonsShowcase(triggerAllEpoch: _triggerAllEpoch),
      'badges' => DeveloperBadgesShowcase(triggerAllEpoch: _triggerAllEpoch),
      'forms' => DeveloperFormsShowcase(triggerAllEpoch: _triggerAllEpoch),
      'navigation' => DeveloperNavigationShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'containers' => DeveloperContainersShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'motion_states' => DeveloperMotionStatesShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'motion_reveal' => DeveloperMotionRevealShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'overlays' => DeveloperOverlaysTokensShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'layout_chrome' => DeveloperLayoutChromeShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'media_dialogs' => DeveloperMediaDialogsShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'motion_curves' => DeveloperMotionCurvesShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'surface_dropdowns' => DeveloperSurfaceDropdownsShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'pan_gestures' => DeveloperPanGesturesShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_shared' => DeveloperSharedBusinessShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_settings' => DeveloperSettingsBusinessShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_studio' => DeveloperStudioMirrorShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_studio_controls' => DeveloperStudioControlsLibraryShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'viewport_hud' => DeveloperViewportHudShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_workspace_proot' => DeveloperWorkspaceProotMirrorShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_studio_chat_media' => DeveloperStudioChatMediaMirrorShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final nextSize = constraints.biggest;
                if (nextSize != _viewportSize && !nextSize.isEmpty) {
                  _viewportSize = nextSize;
                  if (!_hasInitialCentered) {
                    _hasInitialCentered = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fitAll(animate: false);
                    });
                  }
                }

                final isCompactToolbar = constraints.maxWidth < 900;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 无限自由点阵画板核心交互表面（减少动态预览已接入全局 AppDeveloperDebugController）
                    ListenableBuilder(
                      listenable: _panCursorListenable,
                      builder: (context, child) {
                        final cursor = _isBoardDraggingNotifier.value
                            ? SystemMouseCursors.grabbing
                            : (_isPanMode || _isSpacePressedNotifier.value)
                            ? SystemMouseCursors.grab
                            : MouseCursor.defer;
                        return MouseRegion(cursor: cursor, child: child);
                      },
                      child: Listener(
                        key: _canvasListenerKey,
                        onPointerSignal: _handlePointerSignal,
                        onPointerDown: _handlePointerDown,
                        onPointerMove: _handlePointerMove,
                        onPointerUp: _handlePointerUpOrCancel,
                        onPointerCancel: _handlePointerUpOrCancel,
                        child: ClipRect(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: ValueListenableBuilder<double>(
                                      valueListenable:
                                          _boardCanvasExtentNotifier,
                                      builder: (context, canvasExtent, _) =>
                                          CustomPaint(
                                            isComplex: true,
                                            painter: BoardDotGridPainter(
                                              dotColor: colors.borderHover,
                                              transformListenable:
                                                  _transformController,
                                              canvasSize: canvasExtent,
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              InteractiveViewer(
                                transformationController: _transformController,
                                constrained: false,
                                boundaryMargin: const EdgeInsets.all(
                                  double.infinity,
                                ),
                                minScale: kDevBoardMinScale,
                                maxScale: kDevBoardMaxScale,
                                panEnabled: false,
                                scaleEnabled: false,
                                child: AppScaleGestureRegion(
                                  multitouchOnly: true,
                                  onScaleStart: _handleScaleStart,
                                  onScaleUpdate: _handleScaleUpdate,
                                  onScaleEnd: _handleScaleEnd,
                                  child: ValueListenableBuilder<double>(
                                    valueListenable: _boardCanvasExtentNotifier,
                                    builder: (context, canvasExtent, child) =>
                                        SizedBox(
                                          width: canvasExtent,
                                          height: canvasExtent,
                                          child: child,
                                        ),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                                          child: AppScaleGestureRegion(
                                            onTap: () => FocusManager
                                                .instance
                                                .primaryFocus
                                                ?.unfocus(),
                                            onScaleStart: _handleScaleStart,
                                            onScaleUpdate: _handleScaleUpdate,
                                            onScaleEnd: _handleScaleEnd,
                                            child: const SizedBox.expand(),
                                          ),
                                        ),
                                        ValueListenableBuilder<List<String>>(
                                          valueListenable: _nodeOrderNotifier,
                                          builder: (context, order, _) {
                                            return Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                for (final id in order)
                                                  if (_metaById[id]
                                                      case final meta?)
                                                    if (_nodeOffsetNotifiers[id]
                                                        case final offsetNotifier?)
                                                      ValueListenableBuilder<
                                                        Offset
                                                      >(
                                                        key: ValueKey<String>(
                                                          'dev_node_$id',
                                                        ),
                                                        valueListenable:
                                                            offsetNotifier,
                                                        child: DeveloperBoardCard(
                                                          nodeId: id,
                                                          title: meta.labelOf(
                                                            l10n,
                                                          ),
                                                          icon: meta.icon,
                                                          width: meta.width,
                                                          accentColor:
                                                              _accentForNode(
                                                                context,
                                                                id,
                                                              ),
                                                          isPanActiveListenable:
                                                              _isPanActiveNotifier,
                                                          onDragDelta:
                                                              _handleNodeDragDelta,
                                                          onBringToFront:
                                                              _bringToFront,
                                                          onSizeChanged:
                                                              _handleNodeSizeChanged,
                                                          child:
                                                              _buildNodeContent(
                                                                id,
                                                              ),
                                                        ),
                                                        builder:
                                                            (
                                                              context,
                                                              pos,
                                                              card,
                                                            ) => Positioned(
                                                              left: pos.dx,
                                                              top: pos.dy,
                                                              child: card!,
                                                            ),
                                                      ),
                                              ],
                                            );
                                          },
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
                    ),

                    // 顶部居中浮动工具坞（对齐批注画板工具栏，自动适配安全区与窄屏紧凑态）
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        top: !showCustomTitleBar,
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.mdLg,
                            AppSpacing.md,
                            0,
                          ),
                          child: Center(
                            child: _buildTopToolbar(
                              context,
                              compact: isCompactToolbar,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 右下角浮动操作坞（一键触发全部动画 + 退出画板）
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: SafeArea(
                        top: false,
                        left: false,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            right: AppSpacing.lg,
                            bottom: AppSpacing.lg,
                          ),
                          child: AppFloatingDock(
                            surface: AppFloatingDockSurface.glassDock,
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppActionButton(
                                  icon: Icons.close_rounded,
                                  label: l10n.devBoardExit,
                                  variant: AppActionButtonVariant.ghost,
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                                const SizedBox(width: AppSpacing.xsSm),
                                AppActionButton(
                                  icon: Icons.play_arrow_rounded,
                                  label: l10n.devBoardTriggerAll,
                                  variant: AppActionButtonVariant.primary,
                                  onPressed: _triggerAllAnimations,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openJumpMenuPopover(BuildContext anchorContext) async {
    AppHaptics.selection();
    final rows = <_JumpPopoverEntry>[];
    for (final category in _DevBoardCategory.values) {
      final nodes = _nodeMetas
          .where((m) => m.category == category)
          .toList(growable: false);
      if (nodes.isEmpty) continue;
      rows.add(_JumpPopoverCategoryHeader(category));
      for (final node in nodes) {
        rows.add(_JumpPopoverNodeItem(node));
      }
    }
    final selected = await showAnchoredPopover<_DevBoardNodeMeta>(
      context: anchorContext,
      preferAbove: false,
      minWidth: 248,
      maxWidth: 300,
      maxHeight: 420,
      builder: (popoverContext) {
        final colors = popoverContext.colors;
        final l10n = popoverContext.l10n;
        return AppPopoverListView(
          itemCount: rows.length,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          itemBuilder: (context, index) {
            final entry = rows[index];
            return switch (entry) {
              _JumpPopoverCategoryHeader(:final category) => Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  index == 0 ? AppSpacing.xs : AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.xxs,
                ),
                child: Text(
                  category.labelOf(l10n),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textMuted,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              _JumpPopoverNodeItem(:final meta) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                ),
                child: AppTactileSurface(
                  tier: AppTactileTier.row,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xsSm,
                  ),
                  onTap: () => Navigator.of(popoverContext).pop(meta),
                  child: Row(
                    children: [
                      Icon(meta.icon, size: 15, color: colors.textSecondary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          meta.labelOf(l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            };
          },
        );
      },
    );
    if (selected != null && mounted) {
      _focusNode(selected);
    }
  }

  void _cycleShadowScaleOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.shadowScaleOverride;
    final current = notifier.value;
    notifier.value = switch (current) {
      null => 0.0,
      <= 0.0 => 1.0,
      < 1.5 => 1.75,
      _ => null,
    };
  }

  void _toggleSurfaceBordersOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier =
        AppDeveloperDebugController.instance.surfaceBordersOverride;
    final effective = notifier.value ?? context.showSurfaceBorders;
    notifier.value = !effective;
  }

  void _toggleGlassEffectOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.glassEffectOverride;
    final effective = notifier.value ?? context.isGlassEffectEnabled;
    notifier.value = !effective;
  }

  Widget _buildTopToolbar(BuildContext context, {required bool compact}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final debug = AppDeveloperDebugController.instance;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: AppScrollFadeEdge(
        axis: Axis.horizontal,
        height: AppEdgeScrim.heightXs,
        useAlphaMask: true,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (compact) ...[
                AppIconButton(
                  icon: Icons.near_me_outlined,
                  tooltip: l10n.devBoardPointerTool,
                  size: 28,
                  variant: !_isPanMode
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => _setPanMode(false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppIconButton(
                  icon: Icons.pan_tool_outlined,
                  tooltip: l10n.devBoardPanTool,
                  size: 28,
                  variant: _isPanMode
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => _setPanMode(true),
                ),
              ] else ...[
                AppToolChip(
                  icon: Icons.near_me_outlined,
                  label: l10n.devBoardPointerTool,
                  isSelected: !_isPanMode,
                  onTap: () => _setPanMode(false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppToolChip(
                  icon: Icons.pan_tool_outlined,
                  label: l10n.devBoardPanTool,
                  isSelected: _isPanMode,
                  onTap: () => _setPanMode(true),
                ),
              ],
              _ToolbarDivider(color: colors.borderDefault),
              Builder(
                builder: (anchorContext) => AppToolChip(
                  icon: Icons.explore_outlined,
                  label: l10n.devBoardJumpMenu,
                  variant: AppToolChipVariant.tinted,
                  onTap: () => _openJumpMenuPopover(anchorContext),
                ),
              ),
              _ToolbarDivider(color: colors.borderDefault),
              AppIconButton(
                icon: Icons.remove_rounded,
                tooltip: l10n.devBoardZoomOut,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                onPressed: () => _zoomByFactor(0.84),
              ),
              ValueListenableBuilder<Matrix4>(
                valueListenable: _transformController,
                builder: (context, matrix, _) {
                  final percent = (matrix.storage[0] * 100).round();
                  return AppToolChip(
                    label: '$percent%',
                    variant: AppToolChipVariant.tinted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xsSm,
                      vertical: AppSpacing.xs,
                    ),
                    onTap: _resetZoomToOne,
                  );
                },
              ),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: l10n.devBoardZoomIn,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                onPressed: () => _zoomByFactor(1.18),
              ),
              _ToolbarDivider(color: colors.borderDefault),
              ListenableBuilder(
                listenable: debug.listenable,
                builder: (context, _) {
                  final previewReduceMotion =
                      debug.boardReduceMotionPreview.value;
                  final glassActive =
                      debug.glassEffectOverride.value ??
                      context.isGlassEffectEnabled;
                  final bordersActive =
                      debug.surfaceBordersOverride.value ??
                      context.showSurfaceBorders;
                  final shadowOverride = debug.shadowScaleOverride.value;
                  final shadowLabel = shadowOverride == null
                      ? l10n.devBoardToggleShadow
                      : '${shadowOverride.toStringAsFixed(shadowOverride == 1.75 ? 2 : 1)}×';

                  if (compact) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          icon: Icons.blur_on_rounded,
                          tooltip: l10n.aboutRuntimeGlassEffectOverride,
                          size: 28,
                          variant: glassActive
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () => _toggleGlassEffectOverride(context),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.border_outer_rounded,
                          tooltip: l10n.aboutRuntimeSurfaceBordersOverride,
                          size: 28,
                          variant: bordersActive
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () =>
                              _toggleSurfaceBordersOverride(context),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.layers_outlined,
                          tooltip:
                              '${l10n.aboutRuntimeShadowScaleOverride} ($shadowLabel)',
                          size: 28,
                          variant: shadowOverride != null
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: _cycleShadowScaleOverride,
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        AppIconButton(
                          icon: Icons.motion_photos_off_outlined,
                          tooltip: l10n.devBoardReduceMotionPreview,
                          size: 28,
                          variant: previewReduceMotion
                              ? AppIconButtonVariant.tonal
                              : AppIconButtonVariant.ghost,
                          onPressed: () {
                            debug.boardReduceMotionPreview.value =
                                !previewReduceMotion;
                          },
                        ),
                      ],
                    );
                  }

                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppToolChip(
                        icon: Icons.blur_on_rounded,
                        label: l10n.devBoardToggleGlass,
                        isSelected: glassActive,
                        onTap: () => _toggleGlassEffectOverride(context),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.border_outer_rounded,
                        label: l10n.devBoardToggleBorders,
                        isSelected: bordersActive,
                        onTap: () => _toggleSurfaceBordersOverride(context),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.layers_outlined,
                        label: shadowLabel,
                        isSelected: shadowOverride != null,
                        onTap: _cycleShadowScaleOverride,
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      AppToolChip(
                        icon: Icons.motion_photos_off_outlined,
                        label: l10n.devBoardReduceMotionPreview,
                        isSelected: previewReduceMotion,
                        onTap: () {
                          debug.boardReduceMotionPreview.value =
                              !previewReduceMotion;
                        },
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(width: AppSpacing.xxs),
              AppIconButton(
                icon: Icons.center_focus_strong_outlined,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.devBoardResetView,
                onPressed: _fitAll,
              ),
              AppIconButton(
                icon: Icons.grid_view_rounded,
                size: 28,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.devBoardResetLayout,
                onPressed: _resetLayout,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

sealed class _JumpPopoverEntry {
  const _JumpPopoverEntry();
}

final class _JumpPopoverCategoryHeader extends _JumpPopoverEntry {
  final _DevBoardCategory category;
  const _JumpPopoverCategoryHeader(this.category);
}

final class _JumpPopoverNodeItem extends _JumpPopoverEntry {
  final _DevBoardNodeMeta meta;
  const _JumpPopoverNodeItem(this.meta);
}

class _ToolbarDivider extends StatelessWidget {
  final Color color;

  const _ToolbarDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xsSm),
      color: color,
    );
  }
}

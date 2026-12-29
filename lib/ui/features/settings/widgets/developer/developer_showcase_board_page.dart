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
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_business_mirror_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_component_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_extended_cards.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_motion_cards.dart';

class _DevBoardNodeMeta {
  final String id;
  final IconData icon;
  final String Function(AppLocalizations l10n) labelOf;
  final Offset initialOffset;
  final double width;
  final double estimatedHeight;

  const _DevBoardNodeMeta({
    required this.id,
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
          DeveloperShowcaseBoardPage(onCloseWindow: onCloseWindow),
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
  State<DeveloperShowcaseBoardPage> createState() =>
      _DeveloperShowcaseBoardPageState();
}

class _DeveloperShowcaseBoardPageState extends State<DeveloperShowcaseBoardPage>
    with SingleTickerProviderStateMixin {
  static const double _colGap = 456.0;
  static const double _rowGap = 820.0;

  static final List<_DevBoardNodeMeta> _nodeMetas = [
    _DevBoardNodeMeta(
      id: 'buttons',
      icon: Icons.touch_app_outlined,
      labelOf: (l10n) => l10n.devBoardGroupButtons,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 580,
    ),
    _DevBoardNodeMeta(
      id: 'badges',
      icon: Icons.verified_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBadges,
      initialOffset: const Offset(kDevBoardOrigin + _colGap, kDevBoardOrigin),
      width: 416,
      estimatedHeight: 480,
    ),
    _DevBoardNodeMeta(
      id: 'forms',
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
      icon: Icons.dashboard_outlined,
      labelOf: (l10n) => l10n.devBoardGroupContainers,
      initialOffset: const Offset(kDevBoardOrigin, kDevBoardOrigin + _rowGap),
      width: 416,
      estimatedHeight: 760,
    ),
    _DevBoardNodeMeta(
      id: 'motion_states',
      icon: Icons.animation_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionBasic,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap,
        kDevBoardOrigin + _rowGap,
      ),
      width: 416,
      estimatedHeight: 620,
    ),
    _DevBoardNodeMeta(
      id: 'motion_reveal',
      icon: Icons.auto_awesome_motion_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionReveal,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin + _rowGap,
      ),
      width: 416,
      estimatedHeight: 790,
    ),
    _DevBoardNodeMeta(
      id: 'overlays',
      icon: Icons.layers_outlined,
      labelOf: (l10n) => l10n.devBoardGroupOverlays,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin + _rowGap,
      ),
      width: 416,
      estimatedHeight: 640,
    ),
    _DevBoardNodeMeta(
      id: 'layout_chrome',
      icon: Icons.view_column_outlined,
      labelOf: (l10n) => l10n.devBoardGroupLayoutChrome,
      initialOffset: const Offset(
        kDevBoardOrigin,
        kDevBoardOrigin + _rowGap * 2,
      ),
      width: 416,
      estimatedHeight: 640,
    ),
    _DevBoardNodeMeta(
      id: 'media_dialogs',
      icon: Icons.collections_outlined,
      labelOf: (l10n) => l10n.devBoardGroupMediaDialogs,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap,
        kDevBoardOrigin + _rowGap * 2,
      ),
      width: 416,
      estimatedHeight: 600,
    ),
    _DevBoardNodeMeta(
      id: 'motion_curves',
      icon: Icons.show_chart_rounded,
      labelOf: (l10n) => l10n.devBoardGroupMotionCurves,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 2,
        kDevBoardOrigin + _rowGap * 2,
      ),
      width: 416,
      estimatedHeight: 520,
    ),
    _DevBoardNodeMeta(
      id: 'business_shared',
      icon: Icons.cloud_sync_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessShared,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap * 3,
        kDevBoardOrigin + _rowGap * 2,
      ),
      width: 416,
      estimatedHeight: 640,
    ),
    _DevBoardNodeMeta(
      id: 'business_settings',
      icon: Icons.receipt_long_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessSettings,
      initialOffset: const Offset(
        kDevBoardOrigin,
        kDevBoardOrigin + _rowGap * 3,
      ),
      width: 416,
      estimatedHeight: 660,
    ),
    _DevBoardNodeMeta(
      id: 'business_studio',
      icon: Icons.brush_outlined,
      labelOf: (l10n) => l10n.devBoardGroupBusinessStudio,
      initialOffset: const Offset(
        kDevBoardOrigin + _colGap,
        kDevBoardOrigin + _rowGap * 3,
      ),
      width: 416,
      estimatedHeight: 620,
    ),
  ];

  final TransformationController _transformController =
      TransformationController();
  final AppFloatingDockMotionController _dockMotionController =
      AppFloatingDockMotionController();
  late final AnimationController _cameraAnimController = AnimationController(
    vsync: this,
    duration: AppMotionDurations.medium,
  );
  Animation<Matrix4>? _cameraAnimation;

  final ValueNotifier<bool> _isSpacePressedNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _isBoardDraggingNotifier = ValueNotifier<bool>(
    false,
  );
  late final Listenable _panCursorListenable = Listenable.merge([
    _isSpacePressedNotifier,
    _isBoardDraggingNotifier,
  ]);
  late final ValueNotifier<Map<String, Offset>> _nodeOffsetsNotifier =
      ValueNotifier<Map<String, Offset>>(_buildDefaultOffsets());
  late final ValueNotifier<List<String>> _nodeOrderNotifier =
      ValueNotifier<List<String>>([for (final m in _nodeMetas) m.id]);

  bool _isPanMode = false;
  bool _previewReduceMotion = false;
  int _triggerAllEpoch = 0;
  bool _hasInitialCentered = false;
  Size _viewportSize = Size.zero;

  final Set<int> _boardPointers = {};
  Offset _lastViewportFocal = Offset.zero;
  double _lastGestureScale = 1.0;
  int _gesturePointerCount = 0;

  static Map<String, Offset> _buildDefaultOffsets() => {
    for (final m in _nodeMetas) m.id: m.initialOffset,
  };

  @override
  void initState() {
    super.initState();
    AppDeveloperDebugController.instance.enterBoard();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    _transformController.addListener(_onTransformChanged);
    _cameraAnimController.addListener(_onCameraTick);
  }

  @override
  void dispose() {
    AppDeveloperDebugController.instance.leaveBoard();
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _transformController.removeListener(_onTransformChanged);
    _cameraAnimController.removeListener(_onCameraTick);
    _cameraAnimController.dispose();
    _dockMotionController.dispose();
    _isSpacePressedNotifier.dispose();
    _isBoardDraggingNotifier.dispose();
    _nodeOffsetsNotifier.dispose();
    _nodeOrderNotifier.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    _dockMotionController.pulseMotion();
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
      if (isEditingTextFocus()) {
        FocusManager.instance.primaryFocus?.unfocus();
        return true;
      }
      if (isCurrentRoute) {
        Navigator.of(context).pop();
        return true;
      }
      return false;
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
    final box = context.findRenderObject() as RenderBox?;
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
      _cameraAnimController.stop();
      _isBoardDraggingNotifier.value = true;
    } else if (_boardPointers.length >= 2 && _isBoardDraggingNotifier.value) {
      _isBoardDraggingNotifier.value = false;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_isBoardDraggingNotifier.value) return;
    final m = _transformController.value.clone();
    m.storage[12] += event.delta.dx;
    m.storage[13] += event.delta.dy;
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
    final offsets = _nodeOffsetsNotifier.value;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final meta in _nodeMetas) {
      final pos = offsets[meta.id] ?? meta.initialOffset;
      if (pos.dx < minX) minX = pos.dx;
      if (pos.dy < minY) minY = pos.dy;
      if (pos.dx + meta.width > maxX) maxX = pos.dx + meta.width;
      if (pos.dy + meta.estimatedHeight > maxY) {
        maxY = pos.dy + meta.estimatedHeight;
      }
    }
    final contentWidth = (maxX - minX).clamp(1.0, double.infinity);
    final contentHeight = (maxY - minY).clamp(1.0, double.infinity);
    final availWidth = (viewSize.width - 96).clamp(160.0, double.infinity);
    final availHeight = (viewSize.height - 160).clamp(160.0, double.infinity);
    final scale =
        (availWidth / contentWidth < availHeight / contentHeight
                ? availWidth / contentWidth
                : availHeight / contentHeight)
            .clamp(kDevBoardMinScale, 0.92);
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    final tx = viewSize.width / 2 - centerX * scale;
    final ty = viewSize.height / 2 - centerY * scale + 16;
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
    AppHaptics.selection();
    _bringToFront(meta.id);
    final pos = _nodeOffsetsNotifier.value[meta.id] ?? meta.initialOffset;
    final targetScale = _viewportSize.width < 600 ? 0.78 : 1.0;
    final centerX = pos.dx + meta.width / 2;
    final centerY = pos.dy + meta.estimatedHeight * 0.45;
    final tx = _viewportSize.width / 2 - centerX * targetScale;
    final ty = _viewportSize.height / 2 - centerY * targetScale + 18;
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
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final currentScale = _transformController.value.storage[0];
    final target = _scaleAround(currentScale * factor, center);
    _animateCameraTo(target);
  }

  void _resetZoomToOne() {
    if (_viewportSize.isEmpty) return;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _animateCameraTo(_scaleAround(1.0, center));
  }

  void _handleNodeDragDelta(String nodeId, Offset delta) {
    final current = _nodeOffsetsNotifier.value;
    final prev = current[nodeId];
    if (prev == null) return;
    final nextX = (prev.dx + delta.dx).clamp(40.0, kDevBoardCanvasSize - 460.0);
    final nextY = (prev.dy + delta.dy).clamp(40.0, kDevBoardCanvasSize - 200.0);
    _nodeOffsetsNotifier.value = {...current, nodeId: Offset(nextX, nextY)};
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
    _nodeOffsetsNotifier.value = _buildDefaultOffsets();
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
      'business_shared' => colors.success,
      'business_settings' => colors.primary,
      'business_studio' => colors.coral,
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
      'business_shared' => DeveloperSharedBusinessShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_settings' => DeveloperSettingsBusinessShowcase(
        triggerAllEpoch: _triggerAllEpoch,
      ),
      'business_studio' => DeveloperStudioMirrorShowcase(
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
    final metaById = {for (final m in _nodeMetas) m.id: m};

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: AppFloatingDockBlurScope(
              suspendBlur: _dockMotionController,
              controller: _dockMotionController,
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
                  final mediaQuery = MediaQuery.of(context);
                  final effectiveMediaQuery = _previewReduceMotion
                      ? mediaQuery.copyWith(disableAnimations: true)
                      : mediaQuery;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 无限自由点阵画板核心交互表面（支持画板级减少动态预览覆盖）
                      MediaQuery(
                        data: effectiveMediaQuery,
                        child: ListenableBuilder(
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
                                        child: CustomPaint(
                                          isComplex: true,
                                          painter: DeveloperBoardGridPainter(
                                            dotColor: colors.borderHover,
                                            transformListenable:
                                                _transformController,
                                            canvasSize: kDevBoardCanvasSize,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  InteractiveViewer(
                                    transformationController:
                                        _transformController,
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
                                      child: SizedBox(
                                        width: kDevBoardCanvasSize,
                                        height: kDevBoardCanvasSize,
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
                                                onScaleUpdate:
                                                    _handleScaleUpdate,
                                                onScaleEnd: _handleScaleEnd,
                                                child: const SizedBox.expand(),
                                              ),
                                            ),
                                            ListenableBuilder(
                                              listenable: Listenable.merge([
                                                _nodeOffsetsNotifier,
                                                _nodeOrderNotifier,
                                              ]),
                                              builder: (context, _) {
                                                final offsets =
                                                    _nodeOffsetsNotifier.value;
                                                final order =
                                                    _nodeOrderNotifier.value;
                                                return Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    for (final id in order)
                                                      if (metaById[id]
                                                          case final meta?)
                                                        Positioned(
                                                          key: ValueKey<String>(
                                                            'dev_node_$id',
                                                          ),
                                                          left:
                                                              (offsets[id] ??
                                                                      meta.initialOffset)
                                                                  .dx,
                                                          top:
                                                              (offsets[id] ??
                                                                      meta.initialOffset)
                                                                  .dy,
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
                                                            isPanMode:
                                                                _isPanMode,
                                                            transformListenable:
                                                                _transformController,
                                                            onDragDelta:
                                                                _handleNodeDragDelta,
                                                            onBringToFront:
                                                                _bringToFront,
                                                            child:
                                                                _buildNodeContent(
                                                                  id,
                                                                ),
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
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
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
          ),
        ],
      ),
    );
  }

  Widget _buildTopToolbar(BuildContext context, {required bool compact}) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: AppScrollFadeEdge(
        axis: Axis.horizontal,
        height: AppEdgeScrim.heightXs,
        scrimColor: colors.cardBackground,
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
                  onPressed: () => setState(() => _isPanMode = false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppIconButton(
                  icon: Icons.pan_tool_outlined,
                  tooltip: l10n.devBoardPanTool,
                  size: 28,
                  variant: _isPanMode
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => setState(() => _isPanMode = true),
                ),
              ] else ...[
                AppToolChip(
                  icon: Icons.near_me_outlined,
                  label: l10n.devBoardPointerTool,
                  isSelected: !_isPanMode,
                  onTap: () => setState(() => _isPanMode = false),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AppToolChip(
                  icon: Icons.pan_tool_outlined,
                  label: l10n.devBoardPanTool,
                  isSelected: _isPanMode,
                  onTap: () => setState(() => _isPanMode = true),
                ),
              ],
              _ToolbarDivider(color: colors.borderDefault),
              for (final meta in _nodeMetas) ...[
                if (compact)
                  AppIconButton(
                    icon: meta.icon,
                    tooltip: meta.labelOf(l10n),
                    size: 28,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: () => _focusNode(meta),
                  )
                else
                  AppToolChip(
                    icon: meta.icon,
                    label: meta.labelOf(l10n),
                    variant: AppToolChipVariant.tinted,
                    onTap: () => _focusNode(meta),
                  ),
                const SizedBox(width: AppSpacing.xxs),
              ],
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
              if (compact)
                AppIconButton(
                  icon: Icons.motion_photos_off_outlined,
                  tooltip: l10n.devBoardReduceMotionPreview,
                  size: 28,
                  variant: _previewReduceMotion
                      ? AppIconButtonVariant.tonal
                      : AppIconButtonVariant.ghost,
                  onPressed: () => setState(
                    () => _previewReduceMotion = !_previewReduceMotion,
                  ),
                )
              else
                AppToolChip(
                  icon: Icons.motion_photos_off_outlined,
                  label: l10n.devBoardReduceMotionPreview,
                  isSelected: _previewReduceMotion,
                  onTap: () => setState(
                    () => _previewReduceMotion = !_previewReduceMotion,
                  ),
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

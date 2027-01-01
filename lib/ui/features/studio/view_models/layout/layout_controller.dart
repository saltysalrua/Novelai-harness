import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';

enum StudioSidebarTab { parameters, prompts, reference, inpaint, library }

/// 布局持久化领域控制器的宿主最小接口。
abstract interface class LayoutHost {
  void syncUiZoomInMemory(double zoom);
  void requestGlobalNotify();
}

/// 工作台布局与持久化偏好独立领域控制器：
/// 集中管理三栏分割线、侧栏页签与折叠、提示词输入框高度与 UI 缩放防抖落盘。
class LayoutController extends ChangeNotifier with SafeChangeNotifierMixin {
  LayoutController({
    required this._host,
    required this._configService,
    AppUiZoomController? uiZoomController,
  }) : _uiZoomController = uiZoomController ?? AppUiZoomController.instance;

  final LayoutHost _host;
  final ConfigService _configService;
  final AppUiZoomController _uiZoomController;

  double _splitLeftWidth = 320.0;
  double _splitRightWidth = 400.0;
  StudioSidebarTab _activeSidebarTab = StudioSidebarTab.parameters;
  StudioSidebarTab _tabBeforeInpaint = StudioSidebarTab.parameters;
  bool _promptTabbedMode = false;
  int _promptActiveTab = 0;
  int _deckActiveTab = 0;
  bool _canvasHistoryOpen = false;
  bool _leftSidebarCollapsed = false;
  bool _resolutionRatioMpMode = false;
  bool? _resolutionOpusFreeLocked;

  double _promptHeightStacked = 116.0;
  double _negativePromptHeightStacked = 92.0;
  double _promptHeightTabbed = 212.0;
  double _negativePromptHeightTabbed = 212.0;
  double _prefixPromptHeight = 88.0;
  double _suffixPromptHeight = 64.0;
  double _characterPromptHeight = 72.0;
  double _characterNegativePromptHeight = 56.0;

  late final DebouncedAction _promptHeightsSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
  );
  late final DebouncedAction _splitWidthSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
  );
  late final DebouncedAction _uiZoomSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
  );
  bool _uiZoomDirty = false;

  double get splitLeftWidth => _splitLeftWidth;
  double get splitRightWidth => _splitRightWidth;
  double get uiZoom => _uiZoomController.zoom.value;
  StudioSidebarTab get activeSidebarTab => _activeSidebarTab;
  bool get promptTabbedMode => _promptTabbedMode;
  int get promptActiveTab => _promptActiveTab;
  int get deckActiveTab => _deckActiveTab;
  bool get canvasHistoryOpen => _canvasHistoryOpen;
  bool get isLeftSidebarCollapsed => _leftSidebarCollapsed;
  bool get resolutionRatioMpMode => _resolutionRatioMpMode;
  bool? get resolutionOpusFreeLocked => _resolutionOpusFreeLocked;

  double get promptHeightStacked => _promptHeightStacked;
  double get negativePromptHeightStacked => _negativePromptHeightStacked;
  double get promptHeightTabbed => _promptHeightTabbed;
  double get negativePromptHeightTabbed => _negativePromptHeightTabbed;
  double get prefixPromptHeight => _prefixPromptHeight;
  double get suffixPromptHeight => _suffixPromptHeight;
  double get characterPromptHeight => _characterPromptHeight;
  double get characterNegativePromptHeight => _characterNegativePromptHeight;

  void _broadcastLocal() {
    notifyListeners();
  }

  void _broadcastShell() {
    if (!isAlive) return;
    notifyListeners();
    _host.requestGlobalNotify();
  }

  /// 启动恢复持久化布局偏好（不触发写盘）
  void restoreLayout({
    required double splitLeftWidth,
    required double splitRightWidth,
    required String sidebarActiveTab,
    required bool promptTabbedMode,
    required int promptActiveTab,
    required int deckActiveTab,
    required bool canvasHistoryOpen,
    required bool leftSidebarCollapsed,
    bool resolutionRatioMpMode = false,
    bool? resolutionOpusFreeLocked,
    required double promptStacked,
    required double negativeStacked,
    required double promptTabbed,
    required double negativeTabbed,
    required double prefixHeight,
    required double suffixHeight,
    required double characterPromptHeight,
    required double characterNegativeHeight,
  }) {
    _splitLeftWidth = splitLeftWidth;
    _splitRightWidth = splitRightWidth;
    _activeSidebarTab = switch (sidebarActiveTab) {
      'prompts' => StudioSidebarTab.prompts,
      'reference' => StudioSidebarTab.reference,
      'inpaint' => StudioSidebarTab.inpaint,
      'library' => StudioSidebarTab.library,
      _ => StudioSidebarTab.parameters,
    };
    if (_activeSidebarTab == StudioSidebarTab.parameters ||
        _activeSidebarTab == StudioSidebarTab.prompts ||
        _activeSidebarTab == StudioSidebarTab.reference) {
      _tabBeforeInpaint = _activeSidebarTab;
    }

    _promptTabbedMode = promptTabbedMode;
    _promptActiveTab = promptActiveTab;
    _deckActiveTab = deckActiveTab;
    _canvasHistoryOpen = canvasHistoryOpen;
    _leftSidebarCollapsed = leftSidebarCollapsed;
    _resolutionRatioMpMode = resolutionRatioMpMode;
    _resolutionOpusFreeLocked = resolutionOpusFreeLocked;

    _promptHeightStacked = promptStacked;
    _negativePromptHeightStacked = negativeStacked;
    _promptHeightTabbed = promptTabbed;
    _negativePromptHeightTabbed = negativeTabbed;
    _prefixPromptHeight = prefixHeight;
    _suffixPromptHeight = suffixHeight;
    _characterPromptHeight = characterPromptHeight;
    _characterNegativePromptHeight = characterNegativeHeight;
  }

  // ------------------------- UI 缩放 -------------------------

  double zoomInUi() => _applyUiZoom(AppUiZoomController.step);

  double zoomOutUi() => _applyUiZoom(-AppUiZoomController.step);

  void resetUiZoom() {
    _host.syncUiZoomInMemory(1.0);
    _uiZoomController.reset();
    _uiZoomSaveDebounce.cancel();
    _uiZoomDirty = false;
    unawaited(_configService.saveUiZoom(1.0));
  }

  double _applyUiZoom(double delta) {
    final nextZoom = AppUiZoomController.resolveAdjusted(
      _uiZoomController.zoom.value,
      delta,
    );
    _host.syncUiZoomInMemory(nextZoom);
    final value = _uiZoomController.adjust(delta);
    _uiZoomDirty = true;
    _uiZoomSaveDebounce.schedule(() {
      _uiZoomDirty = false;
      unawaited(_configService.saveUiZoom(value));
    });
    return value;
  }

  Future<void> flushPendingUiZoomSave(double currentZoom) async {
    if (_uiZoomDirty || _uiZoomSaveDebounce.isActive) {
      _uiZoomSaveDebounce.cancel();
      _uiZoomDirty = false;
      await _configService.saveUiZoom(currentZoom);
    }
  }

  // ------------------------- 提示词高度与分割线 -------------------------

  void _schedulePromptHeightsSave() {
    if (!isAlive) return;
    _promptHeightsSaveDebounce.schedule(() {
      unawaited(
        _configService.savePromptFieldHeights(
          promptStacked: _promptHeightStacked,
          negativeStacked: _negativePromptHeightStacked,
          promptTabbed: _promptHeightTabbed,
          negativeTabbed: _negativePromptHeightTabbed,
          prefix: _prefixPromptHeight,
          suffix: _suffixPromptHeight,
          characterPrompt: _characterPromptHeight,
          characterNegative: _characterNegativePromptHeight,
        ),
      );
    });
  }

  void updatePromptHeightStacked(double height) {
    if ((_promptHeightStacked - height).abs() < 0.5) return;
    _promptHeightStacked = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateNegativePromptHeightStacked(double height) {
    if ((_negativePromptHeightStacked - height).abs() < 0.5) return;
    _negativePromptHeightStacked = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updatePromptHeightTabbed(double height) {
    if ((_promptHeightTabbed - height).abs() < 0.5) return;
    _promptHeightTabbed = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateNegativePromptHeightTabbed(double height) {
    if ((_negativePromptHeightTabbed - height).abs() < 0.5) return;
    _negativePromptHeightTabbed = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updatePrefixPromptHeight(double height) {
    if ((_prefixPromptHeight - height).abs() < 0.5) return;
    _prefixPromptHeight = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateSuffixPromptHeight(double height) {
    if ((_suffixPromptHeight - height).abs() < 0.5) return;
    _suffixPromptHeight = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateCharacterPromptHeight(double height) {
    if ((_characterPromptHeight - height).abs() < 0.5) return;
    _characterPromptHeight = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateCharacterNegativePromptHeight(double height) {
    if ((_characterNegativePromptHeight - height).abs() < 0.5) return;
    _characterNegativePromptHeight = height;
    _schedulePromptHeightsSave();
    _broadcastLocal();
  }

  void updateSplitWidths(double left, double right) {
    if ((_splitLeftWidth - left).abs() < 0.5 &&
        (_splitRightWidth - right).abs() < 0.5) {
      return;
    }
    _splitLeftWidth = left;
    _splitRightWidth = right;
    _splitWidthSaveDebounce.schedule(() {
      unawaited(
        _configService.saveSplitWidths(_splitLeftWidth, _splitRightWidth),
      );
    });
  }

  Future<void> flushPendingLayoutSave() async {
    if (_splitWidthSaveDebounce.isActive) {
      _splitWidthSaveDebounce.cancel();
      await _configService.saveSplitWidths(_splitLeftWidth, _splitRightWidth);
    }
    if (_promptHeightsSaveDebounce.isActive) {
      _promptHeightsSaveDebounce.cancel();
      await _configService.savePromptFieldHeights(
        promptStacked: _promptHeightStacked,
        negativeStacked: _negativePromptHeightStacked,
        promptTabbed: _promptHeightTabbed,
        negativeTabbed: _negativePromptHeightTabbed,
        prefix: _prefixPromptHeight,
        suffix: _suffixPromptHeight,
        characterPrompt: _characterPromptHeight,
        characterNegative: _characterNegativePromptHeight,
      );
    }
  }

  // ------------------------- 页签与开关 -------------------------

  void setActiveSidebarTab(
    StudioSidebarTab tab, {
    bool expandSidebar = true,
    bool persist = true,
  }) {
    final tabChanged = _activeSidebarTab != tab;
    final shouldExpand = expandSidebar && _leftSidebarCollapsed;
    if (!tabChanged && !shouldExpand) return;
    if (tabChanged) {
      if (tab == StudioSidebarTab.inpaint &&
          (_activeSidebarTab == StudioSidebarTab.parameters ||
              _activeSidebarTab == StudioSidebarTab.prompts ||
              _activeSidebarTab == StudioSidebarTab.reference)) {
        _tabBeforeInpaint = _activeSidebarTab;
      } else if (tab == StudioSidebarTab.parameters ||
          tab == StudioSidebarTab.prompts ||
          tab == StudioSidebarTab.reference) {
        _tabBeforeInpaint = tab;
      }
      _activeSidebarTab = tab;
      if (persist) {
        unawaited(_configService.saveSidebarActiveTab(tab.name));
      }
    }
    if (shouldExpand) {
      _leftSidebarCollapsed = false;
      if (persist) {
        unawaited(_configService.saveLeftSidebarCollapsed(false));
      }
    }
    _broadcastShell();
  }

  void exitInpaintMode({bool expandSidebar = false}) {
    if (_activeSidebarTab != StudioSidebarTab.inpaint) return;
    final target =
        (_tabBeforeInpaint == StudioSidebarTab.parameters ||
            _tabBeforeInpaint == StudioSidebarTab.prompts ||
            _tabBeforeInpaint == StudioSidebarTab.reference)
        ? _tabBeforeInpaint
        : StudioSidebarTab.parameters;
    setActiveSidebarTab(target, expandSidebar: expandSidebar);
  }

  void setPromptTabbedMode(bool isTabbed) {
    if (_promptTabbedMode == isTabbed) return;
    _promptTabbedMode = isTabbed;
    unawaited(_configService.savePromptTabbedMode(isTabbed));
    _broadcastLocal();
  }

  void setPromptActiveTab(int tab) {
    if (_promptActiveTab == tab) return;
    _promptActiveTab = tab;
    unawaited(_configService.savePromptActiveTab(tab));
    _broadcastLocal();
  }

  /// 合并切换提示词堆叠/标签模式与激活页签，避免连发两次局部通知
  void setPromptTabState({required bool isTabbed, required int activeTab}) {
    final modeChanged = _promptTabbedMode != isTabbed;
    final tabChanged = _promptActiveTab != activeTab;
    if (!modeChanged && !tabChanged) return;
    if (modeChanged) {
      _promptTabbedMode = isTabbed;
      unawaited(_configService.savePromptTabbedMode(isTabbed));
    }
    if (tabChanged) {
      _promptActiveTab = activeTab;
      unawaited(_configService.savePromptActiveTab(activeTab));
    }
    _broadcastLocal();
  }

  void setDeckActiveTab(int tab) {
    if (_deckActiveTab == tab) return;
    _deckActiveTab = tab;
    unawaited(_configService.saveDeckActiveTab(tab));
    _broadcastLocal();
  }

  void setCanvasHistoryOpen(bool isOpen) {
    if (_canvasHistoryOpen == isOpen) return;
    _canvasHistoryOpen = isOpen;
    unawaited(_configService.saveCanvasHistoryOpen(isOpen));
    _broadcastLocal();
  }

  void setLeftSidebarCollapsed(bool collapsed, {bool persist = true}) {
    if (_leftSidebarCollapsed == collapsed) return;
    _leftSidebarCollapsed = collapsed;
    if (persist) {
      unawaited(_configService.saveLeftSidebarCollapsed(collapsed));
    }
    _broadcastShell();
  }

  void toggleLeftSidebarCollapsed() =>
      setLeftSidebarCollapsed(!_leftSidebarCollapsed);

  void setResolutionRatioMpMode(bool isRatioMp, {bool persist = true}) {
    if (_resolutionRatioMpMode == isRatioMp) return;
    _resolutionRatioMpMode = isRatioMp;
    if (persist) {
      unawaited(_configService.saveResolutionRatioMpMode(isRatioMp));
    }
    _broadcastLocal();
  }

  void setResolutionOpusFreeLocked(bool isLocked) {
    if (_resolutionOpusFreeLocked == isLocked) return;
    _resolutionOpusFreeLocked = isLocked;
    unawaited(_configService.saveResolutionOpusFreeLocked(isLocked));
    _broadcastLocal();
  }

  @override
  void dispose() {
    markDisposed();
    _splitWidthSaveDebounce.dispose();
    _uiZoomSaveDebounce.dispose();
    _promptHeightsSaveDebounce.dispose();
    super.dispose();
  }
}

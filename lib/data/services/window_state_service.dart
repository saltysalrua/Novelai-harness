import 'dart:async';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:window_manager/window_manager.dart';

/// 桌面端窗口尺寸、坐标与最大化状态监听与防抖持久化服务
class WindowStateService with WindowListener {
  static final WindowStateService instance = WindowStateService._();
  WindowStateService._({ConfigService? configService})
    : _configService = configService ?? ConfigService.instance;

  @visibleForTesting
  WindowStateService.forTesting({required ConfigService configService})
    : this._(configService: configService);

  final ConfigService _configService;
  Timer? _saveTimer;
  Future<void>? _lastSaveFuture;
  bool _isInitialized = false;
  Future<void>? _closeFuture;

  /// 宿主注入的关闭前落盘动作；服务不依赖具体 ViewModel。
  Future<void> Function()? beforeClose;

  /// 所有落盘成功后、真正销毁窗口前的轻量资源回收钩子（如终止 MCP 子进程）。
  FutureOr<void> Function()? beforeDestroy;

  bool get isInitialized => _isInitialized;

  @visibleForTesting
  bool get hasPendingSave => _saveTimer != null && _saveTimer!.isActive;

  @visibleForTesting
  Future<void>? get lastSaveFuture => _lastSaveFuture;

  bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// 初始化窗口监听
  Future<void> initialize() async {
    if (_isInitialized) return;
    if (_isDesktop) {
      // 同时拦截标题栏关闭、Alt+F4 与系统关闭请求，等待异步落盘。
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
    }
    _isInitialized = true;
  }

  /// 销毁监听与计时器
  void dispose() {
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _isInitialized = false;
    beforeClose = null;
    beforeDestroy = null;
  }

  /// 调度防抖保存 (500ms 节流)
  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), saveCurrentState);
  }

  /// 立即冲刷保存 (测试与关闭时调用)
  Future<void> flushPendingSave() async {
    final timer = _saveTimer;
    if (timer != null && timer.isActive) {
      timer.cancel();
      _saveTimer = null;
      await saveCurrentState();
    } else if (_lastSaveFuture != null) {
      await _lastSaveFuture;
    }
  }

  Future<({bool isMaximized, bool isFullScreen, Rect? bounds})?>
  _captureWindowSnapshot() async {
    if (!_isDesktop) return null;
    try {
      final results = await Future.wait<bool>([
        windowManager.isMaximized(),
        windowManager.isFullScreen(),
      ]);
      final isMaximized = results[0];
      final isFullScreen = results[1];
      if (isMaximized || isFullScreen) {
        return (
          isMaximized: isMaximized,
          isFullScreen: isFullScreen,
          bounds: null,
        );
      }
      // 一次 getBounds IPC 同时拿到尺寸与坐标，替代 getSize + getPosition 两次往返。
      final bounds = await windowManager.getBounds();
      return (isMaximized: false, isFullScreen: false, bounds: bounds);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistWindowSnapshot(
    ({bool isMaximized, bool isFullScreen, Rect? bounds})? snapshot,
  ) async {
    if (snapshot == null) return;
    try {
      if (snapshot.isMaximized || snapshot.isFullScreen) {
        _lastSaveFuture = _configService.saveWindowMaximized(
          snapshot.isMaximized,
        );
        await _lastSaveFuture;
        return;
      }
      final bounds = snapshot.bounds;
      if (bounds == null) return;
      _lastSaveFuture = _configService.saveWindowState(
        width: bounds.width,
        height: bounds.height,
        posX: bounds.left,
        posY: bounds.top,
        isMaximized: false,
      );
      await _lastSaveFuture;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WindowStateService',
        operation: 'persistWindowSnapshot',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 立即获取当前窗口状态并持久化
  Future<void> saveCurrentState() async {
    if (!_isDesktop) return;
    final snapshot = await _captureWindowSnapshot();
    await _persistWindowSnapshot(snapshot);
  }

  @override
  void onWindowResize() {
    _scheduleSave();
  }

  @override
  void onWindowResized() {
    _scheduleSave();
  }

  @override
  void onWindowMove() {
    _scheduleSave();
  }

  @override
  void onWindowMoved() {
    _scheduleSave();
  }

  @override
  void onWindowMaximize() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _lastSaveFuture = _configService.saveWindowMaximized(true);
  }

  @override
  void onWindowUnmaximize() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _lastSaveFuture = _configService.saveWindowMaximized(false);
    _scheduleSave();
  }

  @override
  void onWindowRestore() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _lastSaveFuture = _configService.saveWindowMaximized(false);
    _scheduleSave();
  }

  /// 重复关闭请求共用一个任务；保存失败时保留窗口，允许再次关闭重试。
  Future<void> closeWindow() =>
      _closeFuture ??= _flushAndClose().whenComplete(() => _closeFuture = null);

  Future<void> _flushAndClose() async {
    if (!_isDesktop) return;
    // 同步启动宿主落盘动作，使其与采集窗口几何并发推进。
    final beforeCloseFuture = Future<void>.sync(() => beforeClose?.call());
    // 防止 await 窗口采集期间早抛的异常被 Zone 误报为未捕获错误；下方仍会 await 抛出。
    beforeCloseFuture.ignore();
    // 关闭时只采集最终状态一次，不先冲刷计时器再重复采集/写盘。
    _saveTimer?.cancel();
    _saveTimer = null;

    var hidden = false;
    try {
      // 隐藏前采集最终几何坐标与尺寸，保证隐藏后仍落盘准确值。
      final snapshot = await _captureWindowSnapshot();
      try {
        await windowManager.hide();
        hidden = true;
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'WindowStateService',
          operation: 'flushAndClose.hide',
          error: e,
          stackTrace: st,
        );
      }

      await beforeCloseFuture;
      await _lastSaveFuture;
      await _persistWindowSnapshot(snapshot);
    } catch (_) {
      // 落盘失败时恢复窗口显示，确保用户可重试关闭且不丢数据。
      if (hidden) {
        try {
          await windowManager.show();
        } catch (e, st) {
          DiagnosticLogger.logError(
            scope: 'WindowStateService',
            operation: 'flushAndClose.showOnFallback',
            error: e,
            stackTrace: st,
          );
        }
      }
      rethrow;
    }

    try {
      await Future<void>.sync(
        () => beforeDestroy?.call(),
      ).timeout(const Duration(milliseconds: 250));
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'WindowStateService',
        operation: 'beforeDestroy',
        error: e,
        stackTrace: st,
      );
    }
    // 主动销毁常驻检索 Isolate，减少 Dart VM 退出等待。
    TagDictionaryService.instance.disposeWorker();
    await windowManager.destroy();
  }

  @override
  void onWindowClose() {
    unawaited(
      closeWindow().catchError((Object error, StackTrace stack) {
        DiagnosticLogger.logError(
          scope: 'WindowStateService',
          operation: 'closeWindow',
          error: error,
          stackTrace: stack,
        );
      }),
    );
  }
}

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';

/// 安卓端 PRoot 微型 Linux 沙箱的原生通道客户端。
class AndroidProotService {
  AndroidProotService._()
    : _isAndroid = !kIsWeb && Platform.isAndroid,
      _channel = const MethodChannel(channelName);

  @visibleForTesting
  AndroidProotService.forTesting({bool? isAndroid, MethodChannel? channel})
    : _isAndroid = isAndroid ?? (!kIsWeb && Platform.isAndroid),
      _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'novelai_harness/proot_workspace';
  static final AndroidProotService instance = AndroidProotService._();

  final bool _isAndroid;
  final MethodChannel _channel;
  final Set<AndroidLinuxDistro> _busyDistros = <AndroidLinuxDistro>{};

  bool get isSupportedPlatform => _isAndroid;

  bool isDistroBusy(AndroidLinuxDistro distro) => _busyDistros.contains(distro);

  Future<AndroidLinuxStatus> getStatus(AndroidLinuxDistro distro) async {
    if (!_isAndroid) return AndroidLinuxStatus.unsupported(distro);
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getStatus',
        {'distro': distro.id},
      );
      if (raw == null) {
        return AndroidLinuxStatus.unsupported(
          distro,
          busy: isDistroBusy(distro),
        );
      }
      return AndroidLinuxStatus.fromMap(
        raw,
        busyOverride: raw['busy'] == true || isDistroBusy(distro),
      );
    } on PlatformException {
      return AndroidLinuxStatus.unsupported(distro, busy: isDistroBusy(distro));
    } on MissingPluginException {
      return AndroidLinuxStatus.unsupported(distro, busy: isDistroBusy(distro));
    }
  }

  Future<AndroidLinuxStatus> setupRootfs(
    AndroidLinuxDistro distro, {
    String? customUrl,
    String? expectedSha256,
  }) async {
    if (!_isAndroid) {
      throw UnsupportedError('仅 Android 平台支持内置 PRoot 微型 Linux 环境。');
    }
    final trimmedUrl = customUrl?.trim() ?? '';
    final trimmedSha256 = expectedSha256?.trim() ?? '';
    if (trimmedUrl.isNotEmpty && trimmedSha256.isEmpty) {
      throw ArgumentError('使用自定义 rootfs 下载地址时必须显式提供 expectedSha256 校验值。');
    }
    if (!_busyDistros.add(distro)) {
      throw StateError('微型 Linux 环境 (${distro.id}) 正在初始化或重置中，请稍候。');
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'setupRootfs',
        {
          'distro': distro.id,
          if (trimmedUrl.isNotEmpty) 'customUrl': trimmedUrl,
          if (trimmedSha256.isNotEmpty) 'expectedSha256': trimmedSha256,
        },
      );
      if (raw == null) {
        throw StateError('初始化微型 Linux 环境未返回状态。');
      }
      return AndroidLinuxStatus.fromMap(raw);
    } on PlatformException catch (e) {
      throw StateError(e.message ?? '初始化微型 Linux 环境失败');
    } finally {
      _busyDistros.remove(distro);
    }
  }

  Future<AndroidLinuxStatus> resetRootfs(AndroidLinuxDistro distro) async {
    if (!_isAndroid) {
      throw UnsupportedError('仅 Android 平台支持内置 PRoot 微型 Linux 环境。');
    }
    if (!_busyDistros.add(distro)) {
      throw StateError('微型 Linux 环境 (${distro.id}) 正在初始化或重置中，请稍候。');
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'resetRootfs',
        {'distro': distro.id},
      );
      if (raw == null) return AndroidLinuxStatus.unsupported(distro);
      return AndroidLinuxStatus.fromMap(raw);
    } on PlatformException catch (e) {
      throw StateError(e.message ?? '重置微型 Linux 环境失败');
    } finally {
      _busyDistros.remove(distro);
    }
  }

  Future<WorkspaceExecResult> exec({
    required AndroidLinuxDistro distro,
    required String command,
    required String workingDir,
    required String workspaceDir,
    required Duration timeout,
    String? execId,
  }) async {
    if (!_isAndroid) {
      throw UnsupportedError('仅 Android 平台支持内置 PRoot 微型 Linux 环境。');
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('exec', {
        'distro': distro.id,
        'command': command,
        'workingDir': workingDir,
        'workspaceDir': workspaceDir,
        'timeoutMs': timeout.inMilliseconds,
        if (execId != null && execId.trim().isNotEmpty) 'execId': execId.trim(),
      });
      if (raw == null) {
        throw StateError('PRoot 执行未返回结果');
      }
      int readInt(Object? v, int fallback) => switch (v) {
        final int i => i,
        final double d => d.round(),
        _ => fallback,
      };
      return WorkspaceExecResult(
        exitCode: readInt(raw['exitCode'], -1),
        stdout: raw['stdout'] is String ? raw['stdout']! as String : '',
        stderr: raw['stderr'] is String ? raw['stderr']! as String : '',
        timedOut: raw['timedOut'] == true,
        cancelled: raw['cancelled'] == true,
        durationMs: readInt(raw['durationMs'], 0),
        workingDir: workingDir.isEmpty
            ? '/workspace'
            : '/workspace/$workingDir',
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'PRoot 执行失败');
    }
  }

  Future<bool> cancelExec(String execId) async {
    if (!_isAndroid || execId.trim().isEmpty) return false;
    try {
      final cancelled = await _channel.invokeMethod<bool>('cancelExec', {
        'execId': execId.trim(),
      });
      return cancelled == true;
    } on PlatformException catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AndroidProotService',
        operation: 'cancelExec',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<int> cancelAll() async {
    if (!_isAndroid) return 0;
    try {
      final count = await _channel.invokeMethod<int>('cancelAll');
      return count ?? 0;
    } on PlatformException catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AndroidProotService',
        operation: 'cancelAll',
        error: error,
        stackTrace: stackTrace,
      );
      return 0;
    } on MissingPluginException {
      return 0;
    }
  }
}

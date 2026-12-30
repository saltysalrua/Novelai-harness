import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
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

  bool get isSupportedPlatform => _isAndroid;

  Future<AndroidLinuxStatus> getStatus(AndroidLinuxDistro distro) async {
    if (!_isAndroid) return AndroidLinuxStatus.unsupported(distro);
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getStatus',
        {'distro': distro.id},
      );
      if (raw == null) return AndroidLinuxStatus.unsupported(distro);
      return AndroidLinuxStatus.fromMap(raw);
    } on PlatformException {
      return AndroidLinuxStatus.unsupported(distro);
    } on MissingPluginException {
      return AndroidLinuxStatus.unsupported(distro);
    }
  }

  Future<AndroidLinuxStatus> setupRootfs(
    AndroidLinuxDistro distro, {
    String? customUrl,
  }) async {
    if (!_isAndroid) {
      throw UnsupportedError('仅 Android 平台支持内置 PRoot 微型 Linux 环境。');
    }
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('setupRootfs', {
            'distro': distro.id,
            if (customUrl != null && customUrl.trim().isNotEmpty)
              'customUrl': customUrl.trim(),
          });
      if (raw == null) {
        throw StateError('初始化微型 Linux 环境未返回状态。');
      }
      return AndroidLinuxStatus.fromMap(raw);
    } on PlatformException catch (e) {
      throw StateError(e.message ?? '初始化微型 Linux 环境失败');
    }
  }

  Future<AndroidLinuxStatus> resetRootfs(AndroidLinuxDistro distro) async {
    if (!_isAndroid) {
      throw UnsupportedError('仅 Android 平台支持内置 PRoot 微型 Linux 环境。');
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
    }
  }

  Future<WorkspaceExecResult> exec({
    required AndroidLinuxDistro distro,
    required String command,
    required String workingDir,
    required String workspaceDir,
    required Duration timeout,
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
        durationMs: readInt(raw['durationMs'], 0),
        workingDir: workingDir.isEmpty
            ? '/workspace'
            : '/workspace/$workingDir',
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'PRoot 执行失败');
    }
  }
}

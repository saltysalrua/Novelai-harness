import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show FlutterError, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 敏感凭证存储抽象边界，隔离 API Key / Token 与普通应用偏好配置。
abstract interface class SecretStore {
  Future<String?> read(String key);

  Future<Map<String, String>> readAll();

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// 系统安全凭证存储不可用或操作失败时抛出的安全异常（绝不包含敏感明文值）。
class SecretStoreException implements Exception {
  const SecretStoreException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => code == null
      ? 'SecretStoreException: $message'
      : 'SecretStoreException($code): $message';
}

/// 基于操作系统安全存储（Android Keystore / Apple Keychain / Windows DPAPI / Linux libsecret）的凭证存储实现。
class FlutterSecureStorageSecretStore implements SecretStore {
  FlutterSecureStorageSecretStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Ad-hoc signed sandboxed macOS builds lack Apple Developer
            // keychain-access-groups entitlements, which causes the Data
            // Protection Keychain to fail with errSecMissingEntitlement (-34018).
            // Using the standard macOS Login Keychain avoids this while keeping
            // credentials in the OS keystore.
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  final FlutterSecureStorage _storage;

  @visibleForTesting
  FlutterSecureStorage get debugStorage => _storage;

  /// 仅在 `flutter test` 且未注册原生 Platform Channel 时使用的进程内内存存储，
  /// 严禁落盘至 SharedPreferences，生产环境永不启用。
  final Map<String, String> _testMemoryFallback = <String, String>{};
  bool _useTestMemoryFallback = false;

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  SecretStoreException _wrapPlatformException(
    String operation,
    PlatformException error,
  ) {
    final isLinux = !kIsWeb && Platform.isLinux;
    final detail = isLinux
        ? 'Linux 系统密钥环服务（Secret Service / libsecret，如 gnome-keyring 或 kwallet）不可用。'
              '出于安全原因，应用不会降级为明文存储；请启动密钥环守护进程后重试。'
        : '系统安全凭证存储不可用（$operation 失败）。出于安全原因，应用不会降级为明文存储。';
    return SecretStoreException(detail, code: error.code);
  }

  static bool _isUninitializedTestBinding(FlutterError error) =>
      _isFlutterTest &&
      error.message.contains('Binding has not yet been initialized');

  @override
  Future<String?> read(String key) async {
    if (_useTestMemoryFallback) {
      return _testMemoryFallback[key];
    }
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      if (_isFlutterTest) {
        _useTestMemoryFallback = true;
        return _testMemoryFallback[key];
      }
      throw const SecretStoreException('当前平台未注册安全凭证存储插件，出于安全原因不会降级为明文存储。');
    } on FlutterError catch (error) {
      if (_isUninitializedTestBinding(error)) {
        _useTestMemoryFallback = true;
        return _testMemoryFallback[key];
      }
      rethrow;
    } on PlatformException catch (error) {
      throw _wrapPlatformException('read', error);
    }
  }

  @override
  Future<Map<String, String>> readAll() async {
    if (_useTestMemoryFallback) {
      return Map<String, String>.of(_testMemoryFallback);
    }
    try {
      return Map<String, String>.of(await _storage.readAll());
    } on MissingPluginException {
      if (_isFlutterTest) {
        _useTestMemoryFallback = true;
        return Map<String, String>.of(_testMemoryFallback);
      }
      throw const SecretStoreException('当前平台未注册安全凭证存储插件，出于安全原因不会降级为明文存储。');
    } on FlutterError catch (error) {
      if (_isUninitializedTestBinding(error)) {
        _useTestMemoryFallback = true;
        return Map<String, String>.of(_testMemoryFallback);
      }
      rethrow;
    } on PlatformException catch (error) {
      throw _wrapPlatformException('readAll', error);
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (_useTestMemoryFallback) {
      _testMemoryFallback[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      if (_isFlutterTest) {
        _useTestMemoryFallback = true;
        _testMemoryFallback[key] = value;
        return;
      }
      throw const SecretStoreException('当前平台未注册安全凭证存储插件，出于安全原因不会降级为明文存储。');
    } on FlutterError catch (error) {
      if (_isUninitializedTestBinding(error)) {
        _useTestMemoryFallback = true;
        _testMemoryFallback[key] = value;
        return;
      }
      rethrow;
    } on PlatformException catch (error) {
      throw _wrapPlatformException('write', error);
    }
  }

  @override
  Future<void> delete(String key) async {
    if (_useTestMemoryFallback) {
      _testMemoryFallback.remove(key);
      return;
    }
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      if (_isFlutterTest) {
        _useTestMemoryFallback = true;
        _testMemoryFallback.remove(key);
        return;
      }
      throw const SecretStoreException('当前平台未注册安全凭证存储插件，出于安全原因不会降级为明文存储。');
    } on FlutterError catch (error) {
      if (_isUninitializedTestBinding(error)) {
        _useTestMemoryFallback = true;
        _testMemoryFallback.remove(key);
        return;
      }
      rethrow;
    } on PlatformException catch (error) {
      throw _wrapPlatformException('delete', error);
    }
  }
}

/// 旧版基于 SharedPreferences 的明文凭证存储实现，仅保留用于兼容引用，严禁作为生产默认存储。
@Deprecated(
  'Use FlutterSecureStorageSecretStore for production credential storage.',
)
class SharedPreferencesSecretStore implements SecretStore {
  const SharedPreferencesSecretStore();

  @override
  Future<String?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  @override
  Future<Map<String, String>> readAll() async {
    final prefs = await SharedPreferences.getInstance();
    return <String, String>{
      for (final key in prefs.getKeys())
        if (prefs.get(key) case final String value) key: value,
    };
  }

  @override
  Future<void> write(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, value)) {
      throw StateError('密钥保存失败: $key');
    }
  }

  @override
  Future<void> delete(String key) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(key)) {
      throw StateError('密钥删除失败: $key');
    }
  }
}

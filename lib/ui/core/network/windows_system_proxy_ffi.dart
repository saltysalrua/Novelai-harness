import 'dart:ffi';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';

typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

typedef _HeapAllocNative =
    Pointer<Void> Function(IntPtr hHeap, Uint32 dwFlags, IntPtr dwBytes);
typedef _HeapAllocDart =
    Pointer<Void> Function(int hHeap, int dwFlags, int dwBytes);

typedef _HeapFreeNative =
    Int32 Function(IntPtr hHeap, Uint32 dwFlags, Pointer<Void> lpMem);
typedef _HeapFreeDart =
    int Function(int hHeap, int dwFlags, Pointer<Void> lpMem);

typedef _RegGetValueWNative =
    Int32 Function(
      IntPtr hkey,
      Pointer<Uint16> lpSubKey,
      Pointer<Uint16> lpValue,
      Uint32 dwFlags,
      Pointer<Uint32> pdwType,
      Pointer<Void> pvData,
      Pointer<Uint32> pcbData,
    );
typedef _RegGetValueWDart =
    int Function(
      int hkey,
      Pointer<Uint16> lpSubKey,
      Pointer<Uint16> lpValue,
      int dwFlags,
      Pointer<Uint32> pdwType,
      Pointer<Void> pvData,
      Pointer<Uint32> pcbData,
    );

/// Win32 注册表同步读取器：零第三方依赖直接查询当前用户的 Windows Internet Settings。
///
/// 解决两类痛点：
/// 1. 启动瞬间或开发者 Hot Restart（未重编原生 Runner）时无需依赖 MethodChannel 也能立即可用；
/// 2. `HttpClient.findProxy` 同步回调中可直接刷新，用户中途开关 Clash 系统代理零延迟生效。
abstract final class WindowsSystemProxyFfi {
  static const int _errorSuccess = 0;
  static const int _heapZeroMemory = 0x00000008;
  static const int _rrfRtRegSz = 0x00000002;
  static const int _rrfRtRegDword = 0x00000010;
  // Win32 `HKEY_CURRENT_USER` = ((HKEY)(ULONG_PTR)((LONG)0x80000001))，
  // 在 64 位与 32 位 Windows 上均为有符号 32 位 -2147483647 的符号扩展值。
  static const int _hkeyCurrentUser = -2147483647;
  static const String _internetSettingsSubKey =
      r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  static bool _loadAttempted = false;
  static bool _available = false;
  static int _processHeap = 0;
  static _HeapAllocDart? _heapAlloc;
  static _HeapFreeDart? _heapFree;
  static _RegGetValueWDart? _regGetValueW;

  static bool _ensureLoaded() {
    if (!Platform.isWindows) return false;
    if (_loadAttempted) return _available;
    _loadAttempted = true;
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final advapi32 = DynamicLibrary.open('advapi32.dll');
      final getProcessHeap = kernel32
          .lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
            'GetProcessHeap',
          );
      _processHeap = getProcessHeap();
      if (_processHeap == 0) return false;
      _heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
        'HeapAlloc',
      );
      _heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>(
        'HeapFree',
      );
      _regGetValueW = advapi32
          .lookupFunction<_RegGetValueWNative, _RegGetValueWDart>(
            'RegGetValueW',
          );
      _available = true;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WindowsSystemProxyFfi',
        operation: 'loadLibraries',
        error: error,
        stackTrace: stackTrace,
      );
      _available = false;
    }
    return _available;
  }

  static Pointer<Void> _alloc(int bytes) {
    final ptr = _heapAlloc!(_processHeap, _heapZeroMemory, bytes);
    if (ptr.address == 0) {
      throw StateError('HeapAlloc($bytes) failed');
    }
    return ptr;
  }

  static void _free(Pointer<Void> ptr) {
    if (ptr.address != 0) {
      _heapFree!(_processHeap, 0, ptr);
    }
  }

  static Pointer<Uint16> _toWideString(String text) {
    final units = text.codeUnits;
    final ptr = _alloc((units.length + 1) * 2).cast<Uint16>();
    for (var i = 0; i < units.length; i++) {
      ptr[i] = units[i];
    }
    ptr[units.length] = 0;
    return ptr;
  }

  static int? _readDword(Pointer<Uint16> subKeyPtr, String valueName) {
    final valueNamePtr = _toWideString(valueName);
    final dataPtr = _alloc(4).cast<Uint32>();
    final sizePtr = _alloc(4).cast<Uint32>();
    try {
      sizePtr.value = 4;
      final status = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valueNamePtr,
        _rrfRtRegDword,
        nullptr,
        dataPtr.cast<Void>(),
        sizePtr,
      );
      if (status != _errorSuccess) return null;
      return dataPtr.value;
    } finally {
      _free(valueNamePtr.cast<Void>());
      _free(dataPtr.cast<Void>());
      _free(sizePtr.cast<Void>());
    }
  }

  static String? _readString(Pointer<Uint16> subKeyPtr, String valueName) {
    final valueNamePtr = _toWideString(valueName);
    final sizePtr = _alloc(4).cast<Uint32>();
    Pointer<Void> dataPtr = nullptr;
    try {
      final probe = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valueNamePtr,
        _rrfRtRegSz,
        nullptr,
        nullptr,
        sizePtr,
      );
      final byteSize = sizePtr.value;
      if (probe != _errorSuccess || byteSize < 2) return null;

      dataPtr = _alloc(byteSize + 2);
      sizePtr.value = byteSize;
      final status = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valueNamePtr,
        _rrfRtRegSz,
        nullptr,
        dataPtr,
        sizePtr,
      );
      if (status != _errorSuccess) return null;

      final wide = dataPtr.cast<Uint16>();
      final maxUnits = sizePtr.value ~/ 2;
      var length = 0;
      while (length < maxUnits && wide[length] != 0) {
        length++;
      }
      if (length == 0) return null;
      final codeUnits = List<int>.generate(length, (i) => wide[i]);
      final decoded = String.fromCharCodes(codeUnits).trim();
      return decoded.isEmpty ? null : decoded;
    } finally {
      _free(valueNamePtr.cast<Void>());
      _free(sizePtr.cast<Void>());
      _free(dataPtr);
    }
  }

  /// 同步读取 Windows 当前用户系统代理配置；非 Windows 或读取失败返回 `null`。
  static SystemProxySnapshot? readSystemProxySync() {
    if (!_ensureLoaded()) return null;
    final subKeyPtr = _toWideString(_internetSettingsSubKey);
    try {
      final proxyEnable = _readDword(subKeyPtr, 'ProxyEnable') ?? 0;
      final manualEnabled = proxyEnable != 0;
      final proxyServer = _readString(subKeyPtr, 'ProxyServer');
      final proxyOverride = _readString(subKeyPtr, 'ProxyOverride');
      final pacUrl = _readString(subKeyPtr, 'AutoConfigURL');

      final enabled = (manualEnabled && proxyServer != null) || pacUrl != null;
      final rawMap = <Object?, Object?>{
        'enabled': enabled,
        if (manualEnabled && proxyServer != null) 'proxyServer': proxyServer,
        'bypass': ?proxyOverride,
        'pacUrl': ?pacUrl,
      };
      return SystemProxySnapshot.fromPlatformMap(rawMap);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WindowsSystemProxyFfi',
        operation: 'readSystemProxySync',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } finally {
      _free(subKeyPtr.cast<Void>());
    }
  }
}

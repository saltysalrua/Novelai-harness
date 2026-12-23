import 'dart:async';
import 'dart:isolate';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';

/// Typed startup envelope passed to an [IsolateRpcWorker] entry point.
class IsolateRpcInit<TArgs> {
  final SendPort mainSendPort;
  final TArgs args;

  const IsolateRpcInit({required this.mainSendPort, required this.args});
}

/// Shared resident-isolate RPC transport with handshake, request correlation,
/// fire-and-forget notifications, unexpected-exit handling, and clean shutdown.
class IsolateRpcWorker {
  IsolateRpcWorker._(
    this.debugName,
    this._isolate,
    this._sendPort,
    this._receivePort,
    this._exitPort,
    this._errorPort,
  );

  final String debugName;
  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final ReceivePort _exitPort;
  final ReceivePort _errorPort;

  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 1;
  bool _closed = false;

  bool get isClosed => _closed;

  /// Spawns a background isolate using [entryPoint] and waits for its command
  /// [SendPort] handshake.
  static Future<IsolateRpcWorker> spawn<TArgs>({
    required void Function(IsolateRpcInit<TArgs> init) entryPoint,
    required TArgs args,
    required String debugName,
    void Function()? onUnexpectedExit,
  }) async {
    final receivePort = ReceivePort();
    final exitPort = ReceivePort();
    final errorPort = ReceivePort();
    final readyCompleter = Completer<SendPort>();

    IsolateRpcWorker? worker;
    var terminatedEarly = false;
    Object? earlyError;

    void handleTermination([Object? err]) {
      final error = err ?? StateError('$debugName exited unexpectedly');
      if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(error);
      }
      final active = worker;
      if (active == null) {
        terminatedEarly = true;
        earlyError ??= error;
        return;
      }
      if (!active._closed) {
        active._closeInternal(error: error);
        onUnexpectedExit?.call();
      }
    }

    receivePort.listen((Object? message) {
      if (!readyCompleter.isCompleted && message is SendPort) {
        readyCompleter.complete(message);
        return;
      }
      final active = worker;
      if (active != null && message is List && message.length == 3) {
        final id = message[0] as int;
        final ok = message[1] as bool;
        final payload = message[2];
        final completer = active._pending.remove(id);
        if (completer != null && !completer.isCompleted) {
          if (ok) {
            completer.complete(payload);
          } else {
            completer.completeError(
              payload is Object
                  ? payload
                  : StateError('$debugName request failed'),
            );
          }
        }
      }
    });
    exitPort.listen((_) => handleTermination());
    errorPort.listen(handleTermination);

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<IsolateRpcInit<TArgs>>(
        entryPoint,
        IsolateRpcInit<TArgs>(mainSendPort: receivePort.sendPort, args: args),
        onExit: exitPort.sendPort,
        onError: errorPort.sendPort,
        debugName: debugName,
      );
      final sendPort = await readyCompleter.future;
      if (terminatedEarly) {
        throw earlyError ?? StateError('$debugName exited during startup');
      }
      worker = IsolateRpcWorker._(
        debugName,
        isolate,
        sendPort,
        receivePort,
        exitPort,
        errorPort,
      );
      return worker;
    } catch (_) {
      receivePort.close();
      exitPort.close();
      errorPort.close();
      isolate?.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  /// Sends a request expecting a correlated response from the worker isolate.
  Future<T> call<T>(Map<String, Object?> request) {
    if (_closed) {
      return Future<T>.error(StateError('$debugName is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _sendPort.send(<Object?>[id, request]);
    return completer.future.then((value) => value as T);
  }

  /// Sends a fire-and-forget notification (no response expected).
  void notify(Map<String, Object?> request) {
    if (_closed) return;
    _sendPort.send(<Object?>[-1, request]);
  }

  /// Shuts down the worker isolate.
  ///
  /// When [gracefulTimeout] is provided, sends [shutdownRequest] as an RPC call
  /// and waits up to [gracefulTimeout] before closing ports and killing the
  /// isolate. Otherwise sends [shutdownRequest] as a fire-and-forget signal and
  /// terminates immediately.
  Future<void> shutdown({
    Map<String, Object?> shutdownRequest = const <String, Object?>{
      'op': 'shutdown',
    },
    Duration? gracefulTimeout,
    int killPriority = Isolate.immediate,
  }) async {
    if (_closed) return;
    if (gracefulTimeout != null) {
      try {
        await call<Object?>(
          shutdownRequest,
        ).timeout(gracefulTimeout, onTimeout: () => null);
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: debugName,
          operation: 'graceful shutdown',
          error: e,
          stackTrace: st,
        );
      }
    } else {
      try {
        _sendPort.send(<Object?>[-1, shutdownRequest]);
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: debugName,
          operation: 'send shutdown',
          error: e,
          stackTrace: st,
        );
      }
    }
    _closeInternal(error: StateError('$debugName shut down'));
    _isolate.kill(priority: killPriority);
  }

  /// Synchronously notifies shutdown, closes all ports, fails pending calls,
  /// and kills the isolate.
  void dispose({
    Map<String, Object?> shutdownRequest = const <String, Object?>{
      'op': 'shutdown',
    },
    int killPriority = Isolate.beforeNextEvent,
  }) {
    if (_closed) return;
    try {
      _sendPort.send(<Object?>[-1, shutdownRequest]);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: debugName,
        operation: 'send shutdown signal',
        error: e,
        stackTrace: st,
      );
    }
    _closeInternal(error: StateError('$debugName disposed'));
    _isolate.kill(priority: killPriority);
  }

  void _closeInternal({required Object error}) {
    if (_closed) return;
    _closed = true;
    _receivePort.close();
    _exitPort.close();
    _errorPort.close();
    final pending = List<Completer<Object?>>.of(_pending.values);
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  /// Helper for worker isolates to send a successful RPC response.
  static void replyOk(SendPort mainSendPort, int id, Object? result) {
    if (id >= 0) {
      mainSendPort.send(<Object?>[id, true, result]);
    }
  }

  /// Helper for worker isolates to send an error RPC response.
  static void replyError(SendPort mainSendPort, int id, Object error) {
    if (id >= 0) {
      mainSendPort.send(<Object?>[id, false, error]);
    }
  }
}

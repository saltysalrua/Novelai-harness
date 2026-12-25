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
  bool _shuttingDown = false;
  Future<void>? _shutdownFuture;
  Completer<Object?>? _shutdownCompleter;

  bool get isClosed => _closed || _shuttingDown;

  static ({Object error, StackTrace? stackTrace}) _normalizeIsolateError(
    String debugName,
    Object? rawError,
  ) {
    if (rawError is Error) {
      return (error: rawError, stackTrace: rawError.stackTrace);
    }
    if (rawError is Exception) {
      return (error: rawError, stackTrace: null);
    }
    if (rawError is List && rawError.isNotEmpty) {
      final message = rawError[0]?.toString() ?? 'unknown isolate error';
      StackTrace? stackTrace;
      if (rawError.length >= 2 && rawError[1] is String) {
        final rawStack = (rawError[1] as String).trim();
        if (rawStack.isNotEmpty) {
          stackTrace = StackTrace.fromString(rawStack);
        }
      }
      return (
        error: StateError('$debugName error: $message'),
        stackTrace: stackTrace,
      );
    }
    return (
      error: StateError(
        rawError == null
            ? '$debugName exited unexpectedly'
            : '$debugName error: $rawError',
      ),
      stackTrace: null,
    );
  }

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
    StackTrace? earlyStackTrace;

    void handleTermination({Object? rawError, required bool isExit}) {
      final active = worker;
      if (isExit && active != null && active._shuttingDown) {
        final shutdownCompleter = active._shutdownCompleter;
        if (shutdownCompleter != null && !shutdownCompleter.isCompleted) {
          shutdownCompleter.complete(null);
        }
        active._closeInternal(error: StateError('$debugName shut down'));
        return;
      }

      final normalized = isExit
          ? (
              error: StateError('$debugName exited unexpectedly'),
              stackTrace: null,
            )
          : _normalizeIsolateError(debugName, rawError);

      if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(normalized.error, normalized.stackTrace);
      }
      if (active == null) {
        terminatedEarly = true;
        earlyError ??= normalized.error;
        earlyStackTrace ??= normalized.stackTrace;
        return;
      }
      if (!active._closed) {
        final wasShuttingDown = active._shuttingDown;
        active._closeInternal(
          error: normalized.error,
          stackTrace: normalized.stackTrace,
        );
        if (!wasShuttingDown) {
          onUnexpectedExit?.call();
        }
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
    exitPort.listen((_) => handleTermination(isExit: true));
    errorPort.listen(
      (Object? err) => handleTermination(rawError: err, isExit: false),
    );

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
        final error =
            earlyError ?? StateError('$debugName exited during startup');
        if (earlyStackTrace != null) {
          Error.throwWithStackTrace(error, earlyStackTrace!);
        }
        throw error;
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
    if (isClosed) {
      return Future<T>.error(StateError('$debugName is closed'));
    }
    return _sendRequest<T>(request);
  }

  Future<T> _sendRequest<T>(
    Map<String, Object?> request, {
    bool isShutdown = false,
  }) {
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    if (isShutdown) {
      _shutdownCompleter = completer;
    }
    _sendPort.send(<Object?>[id, request]);
    return completer.future.then((value) => value as T);
  }

  /// Sends a fire-and-forget notification (no response expected).
  void notify(Map<String, Object?> request) {
    if (isClosed) return;
    _sendPort.send(<Object?>[-1, request]);
  }

  /// Shuts down the worker isolate.
  ///
  /// Entering [shutdown] immediately marks [isClosed] as `true` to reject
  /// concurrent requests and deduplicates reentrant [shutdown] calls via an
  /// idempotent future. When [gracefulTimeout] is provided, sends
  /// [shutdownRequest] as an RPC call and waits up to [gracefulTimeout] before
  /// closing ports and killing the isolate; isolate exit during shutdown is
  /// treated as expected and does not trigger `onUnexpectedExit`.
  Future<void> shutdown({
    Map<String, Object?> shutdownRequest = const <String, Object?>{
      'op': 'shutdown',
    },
    Duration? gracefulTimeout,
    int killPriority = Isolate.immediate,
  }) {
    if (_shutdownFuture != null) return _shutdownFuture!;
    if (_closed) return Future<void>.value();
    _shuttingDown = true;

    final future = () async {
      if (gracefulTimeout != null) {
        try {
          await _sendRequest<Object?>(
            shutdownRequest,
            isShutdown: true,
          ).timeout(gracefulTimeout, onTimeout: () => null);
        } catch (e, st) {
          DiagnosticLogger.logError(
            scope: debugName,
            operation: 'graceful shutdown',
            error: e,
            stackTrace: st,
          );
        } finally {
          _shutdownCompleter = null;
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
    }();

    _shutdownFuture = future;
    return future;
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
    final alreadyShuttingDown = _shuttingDown;
    _shuttingDown = true;
    if (!alreadyShuttingDown) {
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
    }
    final shutdownCompleter = _shutdownCompleter;
    _shutdownCompleter = null;
    if (shutdownCompleter != null && !shutdownCompleter.isCompleted) {
      shutdownCompleter.complete(null);
    }
    _closeInternal(error: StateError('$debugName disposed'));
    _isolate.kill(priority: killPriority);
  }

  void _closeInternal({required Object error, StackTrace? stackTrace}) {
    if (_closed) return;
    _closed = true;
    _shuttingDown = true;
    _shutdownCompleter = null;
    _receivePort.close();
    _exitPort.close();
    _errorPort.close();
    final pending = List<Completer<Object?>>.of(_pending.values);
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    }
  }

  /// Shared worker-side RPC event loop handling the [ReceivePort] handshake,
  /// `[id, req]` envelope decoding, `shutdown` cleanup, and `replyOk`/`replyError`
  /// framing.
  ///
  /// For fire-and-forget notifications (`id < 0`), [replyOk] and [replyError]
  /// automatically suppress replies. If [wrapError] is provided, caught errors
  /// are transformed before being sent back across the isolate boundary.
  static void runWorkerLoop<TArgs>({
    required IsolateRpcInit<TArgs> init,
    required Object? Function(String? op, Map<Object?, Object?> request)
    onRequest,
    void Function()? onShutdown,
    Object Function(Object error)? wrapError,
  }) {
    final mainSendPort = init.mainSendPort;
    final receivePort = ReceivePort();
    mainSendPort.send(receivePort.sendPort);

    receivePort.listen((Object? message) {
      if (message is! List || message.length != 2) return;
      final id = message[0] as int;
      final rawReq = message[1];
      if (rawReq is! Map<Object?, Object?>) return;
      final op = rawReq['op'] as String?;

      if (op == 'shutdown') {
        try {
          onShutdown?.call();
          replyOk(mainSendPort, id, true);
        } catch (e) {
          replyError(mainSendPort, id, wrapError != null ? wrapError(e) : e);
        } finally {
          receivePort.close();
        }
        return;
      }

      try {
        final result = onRequest(op, rawReq);
        replyOk(mainSendPort, id, result);
      } catch (e) {
        replyError(mainSendPort, id, wrapError != null ? wrapError(e) : e);
      }
    });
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

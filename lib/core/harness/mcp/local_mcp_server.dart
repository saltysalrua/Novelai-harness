import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 应用内置 Streamable HTTP MCP Server（仅绑定 `127.0.0.1`），
/// 供 Claude Code / Cursor / Antigravity 等外部 Agent 调用 SaltToast 应用能力。
///
/// 遵循 MCP Streamable HTTP 规范（`2025-03-26`，兼容 `2024-11-05`）：
/// - `POST /mcp`：处理 JSON-RPC 2.0 请求、通知与批量调用（`initialize` / `ping` / `tools/list` / `tools/call`）；
/// - `DELETE /mcp`：主动注销 `Mcp-Session-Id` 会话；
/// - `GET /mcp`：无服务端主动推送流时按规范返回 `405 Method Not Allowed`；
/// - 安全边界：严格仅监听环回网卡、Host/Origin 环回校验（防 DNS Rebinding 与跨站调用）、
///   常量时间 Bearer Token 鉴权、2 MiB 请求体上限，以及串行工具队列保护。
class LocalMcpServer {
  static const String defaultProtocolVersion = kMcpProtocolVersion;
  static const Set<String> _supportedProtocolVersions = {
    kMcpProtocolVersion,
    '2024-11-05',
  };
  static const int _maxBodyBytes = 2 * 1024 * 1024;
  static const int _maxSessions = 64;
  static const String _serverInstructions =
      'SaltToast local MCP server. Controls the live NovelAI / ComfyUI creative workbench, '
      'studio parameters, character prompts, reference guides, canvas history, annotations, '
      'local prompt library, offline Danbooru tag dictionary, and built-in prompt skills. '
      'Call load_skill with {"list_skills": true} to discover available skill IDs before loading a skill.';
  static final Object _cancelSignalZoneKey = Object();

  /// Returns a [Future] that completes if the currently executing MCP tool call
  /// is cancelled via `notifications/cancelled`, client disconnect, or server stop.
  static Future<void>? get currentCallCancelSignal =>
      Zone.current[_cancelSignalZoneKey] as Future<void>?;

  final List<AgentTool> Function() toolsProvider;
  final String serverName;
  final String serverVersion;
  final void Function()? onStateChanged;
  final Future<T> Function<T>(Future<T> Function() action)?
  sequentialExecutionGate;

  HttpServer? _httpServer;
  LocalMcpServerConfig _config = const LocalMcpServerConfig();
  LocalMcpServerRuntimeState _state = const LocalMcpServerRuntimeState();
  final LinkedHashMap<String, DateTime> _sessions =
      LinkedHashMap<String, DateTime>();
  // JSON-RPC 请求编号仅在会话内唯一，且数字与同名字符串不是同一请求。
  final _activeCallCancellations = <(String, Object), Completer<void>>{};
  Future<void> _lifecycleQueue = Future<void>.value();
  Future<void> _sequentialToolQueue = Future<void>.value();
  int _callSequence = 0;
  bool _disposed = false;

  LocalMcpServer({
    required this.toolsProvider,
    this.serverName = 'salttoast',
    this.serverVersion = '1.0.0',
    this.onStateChanged,
    this.sequentialExecutionGate,
  });

  LocalMcpServerRuntimeState get state => _state;

  LocalMcpServerConfig get config => _config;

  bool get isRunning =>
      _httpServer != null && _state.status == LocalMcpServerStatus.running;

  /// 同步最新配置：按需启停、热更新 Token/工具白名单，或在端口变化时平滑重启。
  Future<LocalMcpServerRuntimeState> syncConfig(LocalMcpServerConfig next) {
    return _enqueueLifecycle(() => _syncConfigInternal(next));
  }

  /// 强制重启当前已启用的服务（用于端口冲突恢复等场景）。
  Future<LocalMcpServerRuntimeState> restart() {
    return _enqueueLifecycle(() async {
      await _closeHttpServer();
      if (!_config.enabled) {
        _setState(
          LocalMcpServerRuntimeState(
            status: LocalMcpServerStatus.stopped,
            exposedToolCount: _resolveExposedTools().length,
            totalRequests: _state.totalRequests,
            lastToolCallName: _state.lastToolCallName,
            lastToolCallAt: _state.lastToolCallAt,
          ),
        );
        return _state;
      }
      if (_config.authToken.trim().isEmpty) {
        _setState(
          _state.copyWith(
            status: LocalMcpServerStatus.error,
            clearBoundPort: true,
            activeSessions: 0,
            exposedToolCount: _resolveExposedTools().length,
            errorMessage: 'Local MCP auth token cannot be empty.',
          ),
        );
        return _state;
      }
      return _startHttpServer(_config);
    });
  }

  /// 当外部工具列表或技能集变化时刷新运行态工具计数。
  void refreshExposedTools() {
    if (_disposed) return;
    final count = _resolveExposedTools().length;
    if (count == _state.exposedToolCount) return;
    _setState(_state.copyWith(exposedToolCount: count));
  }

  /// 停止监听并释放资源。
  Future<void> stop() => _enqueueLifecycle(_stopInternal);

  Future<void> dispose() async {
    _disposed = true;
    await _enqueueLifecycle(_stopInternal);
  }

  Future<T> _enqueueLifecycle<T>(Future<T> Function() action) {
    final task = _lifecycleQueue.then((_) => action());
    _lifecycleQueue = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'LocalMcpServer',
          operation: 'lifecycleQueue',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    return task;
  }

  Future<LocalMcpServerRuntimeState> _syncConfigInternal(
    LocalMcpServerConfig next,
  ) async {
    if (_disposed) return _state;
    final previous = _config;
    _config = next;

    if (!next.enabled) {
      await _stopInternal();
      return _state;
    }

    if (next.authToken.trim().isEmpty) {
      await _closeHttpServer();
      _setState(
        _state.copyWith(
          status: LocalMcpServerStatus.error,
          clearBoundPort: true,
          activeSessions: 0,
          exposedToolCount: _resolveExposedTools().length,
          errorMessage: 'Local MCP auth token cannot be empty.',
        ),
      );
      return _state;
    }

    final needsRebind =
        _httpServer == null ||
        _state.status != LocalMcpServerStatus.running ||
        previous.port != next.port;

    if (!needsRebind) {
      if (previous.authToken != next.authToken) {
        _sessions.clear();
        _cancelAllActiveCalls();
      }
      _setState(
        _state.copyWith(
          activeSessions: _sessions.length,
          exposedToolCount: _resolveExposedTools().length,
          clearError: true,
        ),
      );
      return _state;
    }

    await _closeHttpServer();
    return _startHttpServer(next);
  }

  Future<LocalMcpServerRuntimeState> _startHttpServer(
    LocalMcpServerConfig target,
  ) async {
    _setState(
      _state.copyWith(
        status: LocalMcpServerStatus.starting,
        clearBoundPort: true,
        activeSessions: 0,
        exposedToolCount: _resolveExposedTools().length,
        clearError: true,
      ),
    );
    try {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        target.port,
      );
      if (_disposed || !_config.enabled) {
        await server.close(force: true);
        _setState(
          _state.copyWith(
            status: LocalMcpServerStatus.stopped,
            clearBoundPort: true,
            activeSessions: 0,
          ),
        );
        return _state;
      }
      _httpServer = server;
      _sessions.clear();
      server.listen(
        (request) => unawaited(_handleRequestSafely(request)),
        onError: (Object error, StackTrace stackTrace) {
          DiagnosticLogger.logError(
            scope: 'LocalMcpServer',
            operation: 'httpServerStream',
            error: error,
            stackTrace: stackTrace,
          );
        },
        cancelOnError: false,
      );
      _setState(
        _state.copyWith(
          status: LocalMcpServerStatus.running,
          boundPort: server.port,
          activeSessions: 0,
          exposedToolCount: _resolveExposedTools().length,
          clearError: true,
        ),
      );
      DiagnosticLogger.logInfo(
        scope: 'LocalMcpServer',
        operation: 'start',
        message: 'Listening on http://127.0.0.1:${server.port}/mcp',
      );
      return _state;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalMcpServer',
        operation: 'start',
        error: error,
        stackTrace: stackTrace,
      );
      _setState(
        _state.copyWith(
          status: LocalMcpServerStatus.error,
          clearBoundPort: true,
          activeSessions: 0,
          exposedToolCount: _resolveExposedTools().length,
          errorMessage: _formatBindError(error, target.port),
        ),
      );
      return _state;
    }
  }

  Future<void> _stopInternal() async {
    await _closeHttpServer();
    _setState(
      _state.copyWith(
        status: LocalMcpServerStatus.stopped,
        clearBoundPort: true,
        activeSessions: 0,
        exposedToolCount: _resolveExposedTools().length,
        clearError: true,
      ),
    );
  }

  void _cancelAllActiveCalls() {
    if (_activeCallCancellations.isEmpty) return;
    final pending = _activeCallCancellations.values.toList(growable: false);
    _activeCallCancellations.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> _closeHttpServer() async {
    final server = _httpServer;
    _httpServer = null;
    _sessions.clear();
    _cancelAllActiveCalls();
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'LocalMcpServer',
          operation: 'close',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void _setState(LocalMcpServerRuntimeState next) {
    _state = next;
    if (!_disposed) {
      onStateChanged?.call();
    }
  }

  List<AgentTool> _resolveExposedTools() {
    final allowed = _config.enabledTools.toSet();
    final tools = toolsProvider();
    final byName = <String, AgentTool>{};
    for (final tool in tools) {
      if (LocalMcpToolCatalog.isExposable(tool.name) &&
          allowed.contains(tool.name)) {
        byName[tool.name] = tool;
      }
    }
    return [
      for (final name in LocalMcpToolCatalog.allExposableTools)
        if (byName.containsKey(name)) byName[name]!,
    ];
  }

  Future<void> _handleRequestSafely(HttpRequest request) async {
    try {
      await _handleRequest(request);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalMcpServer',
        operation: 'handleRequest',
        error: error,
        stackTrace: stackTrace,
      );
      try {
        await _writeJsonResponse(
          request.response,
          HttpStatus.internalServerError,
          _jsonRpcError(null, -32603, 'Internal server error'),
        );
      } catch (writeError, writeStack) {
        DiagnosticLogger.logError(
          scope: 'LocalMcpServer',
          operation: 'writeErrorResponse',
          error: writeError,
          stackTrace: writeStack,
        );
      }
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    response.headers.set('Cache-Control', 'no-store');

    final path = request.uri.path;
    if (path != '/mcp' && path != '/mcp/') {
      await _writeJsonResponse(response, HttpStatus.notFound, {
        'error': 'Not Found',
      });
      return;
    }

    if (!_isLoopbackHost(request.headers.host)) {
      await _writeJsonResponse(response, HttpStatus.forbidden, {
        'error': 'Forbidden host header',
      });
      return;
    }

    final origin = request.headers.value('origin');
    if (origin != null &&
        origin.trim().isNotEmpty &&
        !_isLoopbackOrigin(origin)) {
      await _writeJsonResponse(response, HttpStatus.forbidden, {
        'error': 'Forbidden origin',
      });
      return;
    }

    if (!_isAuthorized(
      request.headers.value(HttpHeaders.authorizationHeader),
    )) {
      response.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        'Bearer realm="salttoast-mcp"',
      );
      await _writeJsonResponse(response, HttpStatus.unauthorized, {
        'error': 'Unauthorized',
      });
      return;
    }

    switch (request.method.toUpperCase()) {
      case 'POST':
        await _handlePost(request);
      case 'DELETE':
        await _handleDelete(request);
      case 'GET':
        response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
        await _writeJsonResponse(response, HttpStatus.methodNotAllowed, {
          'error': 'SSE stream is not enabled on GET; use POST /mcp',
        });
      default:
        response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
        await _writeJsonResponse(response, HttpStatus.methodNotAllowed, {
          'error': 'Method Not Allowed',
        });
    }
  }

  Future<void> _handleDelete(HttpRequest request) async {
    final sessionId = request.headers.value('mcp-session-id')?.trim();
    if (sessionId != null && sessionId.isNotEmpty) {
      final removed = _removeSession(sessionId);
      _setState(_state.copyWith(activeSessions: _sessions.length));
      if (!removed) {
        await _writeJsonResponse(request.response, HttpStatus.notFound, {
          'error': 'Unknown MCP session',
        });
        return;
      }
    }
    request.response.statusCode = HttpStatus.noContent;
    await request.response.close();
  }

  Future<void> _handlePost(HttpRequest request) async {
    final response = request.response;
    final bodyResult = await _readBodyWithLimit(request);
    if (bodyResult.tooLarge) {
      await _writeJsonResponse(
        response,
        HttpStatus.requestEntityTooLarge,
        _jsonRpcError(null, -32600, 'Request body exceeds 2 MiB limit'),
      );
      return;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(bodyResult.body);
    } on FormatException catch (e) {
      await _writeJsonResponse(
        response,
        HttpStatus.badRequest,
        _jsonRpcError(null, -32700, 'Parse error: ${e.message}'),
      );
      return;
    }

    final incomingSessionId = request.headers.value('mcp-session-id')?.trim();
    String? createdSessionId;
    var responseStarted = false;
    final connectionClosed = Completer<void>();
    unawaited(
      response.done.then(
        (_) {
          if (!responseStarted && !connectionClosed.isCompleted) {
            connectionClosed.complete();
          }
        },
        onError: (Object _, StackTrace _) {
          if (!responseStarted && !connectionClosed.isCompleted) {
            connectionClosed.complete();
          }
        },
      ),
    );

    if (decoded case final List<Object?> batch) {
      if (batch.isEmpty) {
        responseStarted = true;
        await _writeJsonResponse(
          response,
          HttpStatus.badRequest,
          _jsonRpcError(null, -32600, 'Invalid Request: empty batch'),
        );
        return;
      }
      final replies = <Map<String, Object?>>[];
      for (final item in batch) {
        final outcome = await _dispatchJsonRpcMessage(
          item,
          incomingSessionId: incomingSessionId,
          connectionClosed: connectionClosed.future,
        );
        if (outcome.sessionNotFound) {
          responseStarted = true;
          await _writeJsonResponse(response, HttpStatus.notFound, {
            'error': 'Unknown or expired Mcp-Session-Id',
          });
          return;
        }
        if (outcome.createdSessionId != null) {
          createdSessionId = outcome.createdSessionId;
        }
        if (outcome.reply != null) {
          replies.add(outcome.reply!);
        }
      }
      if (createdSessionId != null) {
        response.headers.set('Mcp-Session-Id', createdSessionId);
      }
      responseStarted = true;
      if (replies.isEmpty) {
        response.statusCode = HttpStatus.accepted;
        await response.close();
        return;
      }
      await _writeJsonResponse(response, HttpStatus.ok, replies);
      return;
    }

    final outcome = await _dispatchJsonRpcMessage(
      decoded,
      incomingSessionId: incomingSessionId,
      connectionClosed: connectionClosed.future,
    );
    if (outcome.sessionNotFound) {
      responseStarted = true;
      await _writeJsonResponse(response, HttpStatus.notFound, {
        'error': 'Unknown or expired Mcp-Session-Id',
      });
      return;
    }
    if (outcome.createdSessionId != null) {
      response.headers.set('Mcp-Session-Id', outcome.createdSessionId!);
    }
    responseStarted = true;
    if (outcome.reply == null) {
      response.statusCode = HttpStatus.accepted;
      await response.close();
      return;
    }
    await _writeJsonResponse(response, HttpStatus.ok, outcome.reply);
  }

  Future<
    ({
      Map<String, Object?>? reply,
      String? createdSessionId,
      bool sessionNotFound,
    })
  >
  _dispatchJsonRpcMessage(
    Object? raw, {
    String? incomingSessionId,
    Future<void>? connectionClosed,
  }) async {
    if (raw is! Map<Object?, Object?>) {
      return (
        reply: _jsonRpcError(null, -32600, 'Invalid Request'),
        createdSessionId: null,
        sessionNotFound: false,
      );
    }
    final msg = Map<String, dynamic>.from(raw);
    final hasId = msg.containsKey('id');
    final id = msg['id'];
    final jsonrpc = msg['jsonrpc'];
    final method = msg['method'];

    if (jsonrpc != '2.0' || method is! String || method.trim().isEmpty) {
      return (
        reply: hasId
            ? _jsonRpcError(id, -32600, 'Invalid Request')
            : _jsonRpcError(null, -32600, 'Invalid Request'),
        createdSessionId: null,
        sessionNotFound: false,
      );
    }

    final rawParams = msg['params'];
    final Map<String, dynamic> params;
    if (rawParams == null) {
      params = const <String, dynamic>{};
    } else if (rawParams is Map<Object?, Object?>) {
      params = Map<String, dynamic>.from(rawParams);
    } else {
      return (
        reply: hasId
            ? _jsonRpcError(id, -32602, 'Invalid params: expected object')
            : null,
        createdSessionId: null,
        sessionNotFound: false,
      );
    }

    final isInitialize = method == 'initialize';
    if (!isInitialize &&
        incomingSessionId != null &&
        incomingSessionId.isNotEmpty) {
      if (!_touchSession(incomingSessionId)) {
        return (reply: null, createdSessionId: null, sessionNotFound: true);
      }
    }

    // JSON-RPC 通知（无 id 字段）无需返回 JSON-RPC 响应体。
    if (!hasId) {
      if (method == 'notifications/cancelled') {
        final key = _requestKey(incomingSessionId, params['requestId']);
        if (key != null) {
          final active = _activeCallCancellations[key];
          if (active != null && !active.isCompleted) {
            active.complete();
          }
        }
      }
      return (reply: null, createdSessionId: null, sessionNotFound: false);
    }

    switch (method) {
      case 'initialize':
        final requestedVersion = params['protocolVersion']?.toString().trim();
        final negotiatedVersion =
            requestedVersion != null &&
                _supportedProtocolVersions.contains(requestedVersion)
            ? requestedVersion
            : defaultProtocolVersion;
        final sessionId = _createSession();
        _recordRequest();
        return (
          reply: _jsonRpcResult(id, {
            'protocolVersion': negotiatedVersion,
            'capabilities': const {
              'tools': {'listChanged': false},
            },
            'serverInfo': {'name': serverName, 'version': serverVersion},
            'instructions': _serverInstructions,
          }),
          createdSessionId: sessionId,
          sessionNotFound: false,
        );

      case 'ping':
        _recordRequest();
        return (
          reply: _jsonRpcResult(id, const <String, Object?>{}),
          createdSessionId: null,
          sessionNotFound: false,
        );

      case 'tools/list':
        final tools = _resolveExposedTools();
        _recordRequest(exposedToolCount: tools.length);
        return (
          reply: _jsonRpcResult(id, {
            'tools': [
              for (final tool in tools)
                {
                  'name': tool.name,
                  'description': tool.description,
                  'inputSchema': _normalizeInputSchema(tool.parameters),
                },
            ],
          }),
          createdSessionId: null,
          sessionNotFound: false,
        );

      case 'tools/call':
        final reply = await _handleToolCall(
          id,
          params,
          sessionId: incomingSessionId,
          connectionClosed: connectionClosed,
        );
        return (reply: reply, createdSessionId: null, sessionNotFound: false);

      case 'resources/list':
        _recordRequest();
        return (
          reply: _jsonRpcResult(id, const {'resources': <Object?>[]}),
          createdSessionId: null,
          sessionNotFound: false,
        );

      case 'prompts/list':
        _recordRequest();
        return (
          reply: _jsonRpcResult(id, const {'prompts': <Object?>[]}),
          createdSessionId: null,
          sessionNotFound: false,
        );

      default:
        _recordRequest();
        return (
          reply: _jsonRpcError(id, -32601, 'Method not found: $method'),
          createdSessionId: null,
          sessionNotFound: false,
        );
    }
  }

  static (String, Object)? _requestKey(String? sessionId, Object? id) =>
      id == null ? null : (sessionId ?? '', id);

  Future<Map<String, Object?>> _handleToolCall(
    Object? id,
    Map<String, dynamic> params, {
    required String? sessionId,
    Future<void>? connectionClosed,
  }) async {
    final toolName = params['name']?.toString().trim() ?? '';
    if (toolName.isEmpty) {
      return _jsonRpcError(id, -32602, 'Invalid params: missing tool name');
    }

    final rawArgs = params['arguments'];
    final Map<String, dynamic> args;
    if (rawArgs == null) {
      args = <String, dynamic>{};
    } else if (rawArgs is Map<Object?, Object?>) {
      args = Map<String, dynamic>.from(rawArgs);
    } else {
      return _jsonRpcError(
        id,
        -32602,
        'Invalid params: arguments must be a JSON object',
      );
    }

    final exposed = _resolveExposedTools();
    AgentTool? target;
    for (final tool in exposed) {
      if (tool.name == toolName) {
        target = tool;
        break;
      }
    }
    if (target == null) {
      return _jsonRpcError(id, -32602, 'Tool not found or disabled: $toolName');
    }

    final callId = 'mcp_srv_${++_callSequence}';
    _recordRequest(
      exposedToolCount: exposed.length,
      lastToolCallName: toolName,
      lastToolCallAt: DateTime.now(),
    );

    final cancelCompleter = Completer<void>();
    final requestKey = _requestKey(sessionId, id);
    if (requestKey != null) {
      if (_activeCallCancellations.containsKey(requestKey)) {
        return _jsonRpcError(id, -32600, 'Request ID already in use');
      }
      _activeCallCancellations[requestKey] = cancelCompleter;
    }
    if (connectionClosed != null) {
      unawaited(
        connectionClosed.then(
          (_) {
            if (!cancelCompleter.isCompleted) {
              cancelCompleter.complete();
            }
          },
          onError: (Object _, StackTrace _) {
            if (!cancelCompleter.isCompleted) {
              cancelCompleter.complete();
            }
          },
        ),
      );
    }

    try {
      final tool = target;
      Future<ToolResult> executeWithCancellation() {
        if (cancelCompleter.isCompleted) {
          return Future<ToolResult>.value(
            ToolResult.error(
              toolCallId: callId,
              content: '工具调用已取消 ($toolName)',
            ),
          );
        }
        return runZoned(
          () => tool.execute(callId, args),
          zoneValues: <Object?, Object?>{
            _cancelSignalZoneKey: cancelCompleter.future,
          },
        );
      }

      final ToolResult result;
      if (tool.executionMode == ToolExecutionMode.sequential) {
        result = await _runSequential(executeWithCancellation);
      } else {
        result = await executeWithCancellation();
      }
      return _jsonRpcResult(id, await _toolResultToMcpPayload(result));
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'LocalMcpServer',
        operation: 'tools/call($toolName)',
        error: error,
        stackTrace: stackTrace,
      );
      return _jsonRpcResult(id, {
        'content': [
          {'type': 'text', 'text': '工具执行异常 ($toolName): $error'},
        ],
        'isError': true,
      });
    } finally {
      if (requestKey != null &&
          identical(_activeCallCancellations[requestKey], cancelCompleter)) {
        _activeCallCancellations.remove(requestKey);
      }
    }
  }

  Future<T> _runSequential<T>(Future<T> Function() action) {
    final gate = sequentialExecutionGate;
    if (gate != null) {
      return gate(action);
    }
    final task = _sequentialToolQueue.then((_) => action());
    _sequentialToolQueue = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'LocalMcpServer',
          operation: 'sequentialToolQueue',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    return task;
  }

  void _recordRequest({
    int? exposedToolCount,
    String? lastToolCallName,
    DateTime? lastToolCallAt,
  }) {
    _setState(
      _state.copyWith(
        activeSessions: _sessions.length,
        exposedToolCount: exposedToolCount ?? _state.exposedToolCount,
        totalRequests: _state.totalRequests + 1,
        lastToolCallName: lastToolCallName,
        lastToolCallAt: lastToolCallAt,
      ),
    );
  }

  String _createSession() {
    final random = Random.secure();
    final bytes = List<int>.generate(18, (_) => random.nextInt(256));
    final id = base64UrlEncode(bytes).replaceAll('=', '');
    _sessions[id] = DateTime.now();
    while (_sessions.length > _maxSessions) {
      _removeSession(_sessions.keys.first);
    }
    return id;
  }

  bool _removeSession(String sessionId) {
    if (_sessions.remove(sessionId) == null) return false;
    for (final entry in _activeCallCancellations.entries) {
      if (entry.key.$1 == sessionId && !entry.value.isCompleted) {
        entry.value.complete();
      }
    }
    return true;
  }

  bool _touchSession(String sessionId) {
    if (!_sessions.containsKey(sessionId)) return false;
    _sessions.remove(sessionId);
    _sessions[sessionId] = DateTime.now();
    return true;
  }

  bool _isAuthorized(String? authorizationHeader) {
    final expectedToken = _config.authToken.trim();
    if (expectedToken.isEmpty) return false;
    if (authorizationHeader == null) return false;
    final trimmed = authorizationHeader.trim();
    if (trimmed.length < 7) return false;
    final prefix = trimmed.substring(0, 7).toLowerCase();
    if (prefix != 'bearer ') return false;
    final providedToken = trimmed.substring(7).trim();
    if (providedToken.isEmpty) return false;
    return _constantTimeTokenEquals(expectedToken, providedToken);
  }

  static bool _constantTimeTokenEquals(String a, String b) {
    final digestA = sha256.convert(utf8.encode(a)).bytes;
    final digestB = sha256.convert(utf8.encode(b)).bytes;
    var diff = digestA.length ^ digestB.length;
    for (var i = 0; i < digestA.length && i < digestB.length; i++) {
      diff |= digestA[i] ^ digestB[i];
    }
    return diff == 0;
  }

  static bool _isLoopbackHost(String? host) {
    if (host == null || host.trim().isEmpty) return false;
    final normalized = host.trim().toLowerCase();
    return normalized == '127.0.0.1' ||
        normalized == 'localhost' ||
        normalized == '::1' ||
        normalized == '[::1]';
  }

  static bool _isLoopbackOrigin(String rawOrigin) {
    final uri = Uri.tryParse(rawOrigin.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    return _isLoopbackHost(uri.host);
  }

  static Map<String, Object?> _normalizeInputSchema(
    Map<String, dynamic> rawSchema,
  ) {
    if (rawSchema.isEmpty) {
      return const {'type': 'object', 'properties': <String, Object?>{}};
    }
    final normalized = Map<String, Object?>.from(rawSchema);
    normalized.putIfAbsent('type', () => 'object');
    normalized.putIfAbsent('properties', () => const <String, Object?>{});
    return normalized;
  }

  static Future<Map<String, Object?>> _toolResultToMcpPayload(
    ToolResult result,
  ) async {
    final content = <Map<String, Object?>>[];
    if (result.content.isNotEmpty) {
      content.add({'type': 'text', 'text': result.content});
    }

    final seenImages = <String>{};
    void addImage(String data, String mimeType) {
      if (data.isEmpty || !seenImages.add(data)) return;
      content.add({
        'type': 'image',
        'data': data,
        'mimeType': mimeType.isNotEmpty ? mimeType : 'image/png',
      });
    }

    if (result.imageBase64 != null && result.imageBase64!.isNotEmpty) {
      addImage(result.imageBase64!, result.imageMimeType);
    }
    for (final img in result.images) {
      final data = await img.loadBase64();
      if (data.isNotEmpty) {
        addImage(data, img.mimeType);
      }
    }

    if (content.isEmpty) {
      content.add(const {'type': 'text', 'text': ''});
    }

    return {'content': content, if (result.isError) 'isError': true};
  }

  static Map<String, Object?> _jsonRpcResult(Object? id, Object? result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, Object?> _jsonRpcError(
    Object? id,
    int code,
    String message,
  ) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  Future<({String body, bool tooLarge})> _readBodyWithLimit(
    HttpRequest request,
  ) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > _maxBodyBytes) {
        return (body: '', tooLarge: true);
      }
      builder.add(chunk);
    }
    return (
      body: utf8.decode(builder.takeBytes(), allowMalformed: true),
      tooLarge: false,
    );
  }

  Future<void> _writeJsonResponse(
    HttpResponse response,
    int statusCode,
    Object? payload,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    response.write(jsonEncode(payload));
    await response.close();
  }

  static String _formatBindError(Object error, int port) {
    if (error is SocketException) {
      return '无法监听 127.0.0.1:$port（端口可能已被占用）: ${error.message}';
    }
    return '启动本机 MCP 服务失败: $error';
  }
}

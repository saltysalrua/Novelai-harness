import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/mcp/local_mcp_server.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_client.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/services/config/config_storage_keys.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/in_memory_secret_store.dart';

class _FakeTool extends AgentTool {
  final Future<ToolResult> Function(
    String toolCallId,
    Map<String, dynamic> args,
  )
  handler;

  _FakeTool({
    required super.name,
    required super.description,
    required this.handler,
    super.executionMode = ToolExecutionMode.parallel,
    super.parameters = const {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
      },
    },
  }) : super(label: name);

  @override
  Future<ToolResult> execute(String toolCallId, Map<String, dynamic> args) =>
      handler(toolCallId, args);
}

Future<({int statusCode, HttpHeaders headers, String body})> _sendHttp({
  required String method,
  required Uri uri,
  Map<String, String> headers = const {},
  String? body,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, uri);
    headers.forEach(request.headers.set);
    if (body != null) {
      request.write(body);
    }
    final response = await request.close();
    final responseBody = await utf8.decoder.bind(response).join();
    return (
      statusCode: response.statusCode,
      headers: response.headers,
      body: responseBody,
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('LocalMcpServer Streamable HTTP protocol', () {
    test('interoperates end-to-end with HttpMcpClient and returns text + image blocks', () async {
      final token = LocalMcpServerConfig.generateAuthToken();
      final server = LocalMcpServer(
        toolsProvider: () => [
          _FakeTool(
            name: PresetToolKeys.getParams,
            description: 'Read studio params',
            handler: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'prompt=${args['query'] ?? 'default'}',
            ),
          ),
          _FakeTool(
            name: PresetToolKeys.viewCanvasImage,
            description: 'Inspect canvas image',
            handler: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'canvas snapshot',
              imageBase64: 'aW1hZ2UtYnl0ZXM=',
              imageMimeType: 'image/png',
            ),
          ),
          // 非白名单高危/内部工具即使传入也绝不能对外暴露
          _FakeTool(
            name: PresetToolKeys.workspaceExec,
            description: 'Should never be exposed',
            handler: (id, args) async =>
                ToolResult(toolCallId: id, content: 'forbidden'),
          ),
          _FakeTool(
            name: PresetToolKeys.askUser,
            description: 'Internal chat only',
            handler: (id, args) async =>
                ToolResult(toolCallId: id, content: 'forbidden'),
          ),
        ],
      );
      addTearDown(server.dispose);

      final runtime = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [
            PresetToolKeys.getParams,
            PresetToolKeys.viewCanvasImage,
            PresetToolKeys.workspaceExec,
          ],
        ),
      );
      expect(runtime.status, LocalMcpServerStatus.running);
      expect(runtime.boundPort, isNotNull);
      expect(runtime.boundPort, greaterThan(0));

      // 验证导出的 mcpServers JSON 可被标准客户端解析器原样还原并直连
      final exportedJson = server.config.buildClientConfigJson(
        activePort: runtime.boundPort,
      );
      final parsedConfigs = McpServerConfig.parseMcpServersJson(exportedJson);
      expect(parsedConfigs, hasLength(1));

      final client = HttpMcpClient(config: parsedConfigs.single);
      addTearDown(client.close);

      await client.connect();
      final tools = await client.listTools();
      expect(tools.map((t) => t.originalName).toList(), [
        PresetToolKeys.getParams,
        PresetToolKeys.viewCanvasImage,
      ]);

      final textCall = await client.callTool(PresetToolKeys.getParams, {
        'query': 'blue sky',
      });
      expect(textCall.isError, isFalse);
      expect(textCall.text, 'prompt=blue sky');

      final imageCall = await client.callTool(
        PresetToolKeys.viewCanvasImage,
        const {},
      );
      expect(imageCall.isError, isFalse);
      expect(imageCall.text, 'canvas snapshot');
      expect(imageCall.imageBase64, 'aW1hZ2UtYnl0ZXM=');
      expect(imageCall.imageMimeType, 'image/png');
      expect(server.state.lastToolCallName, PresetToolKeys.viewCanvasImage);
      expect(server.state.totalRequests, greaterThanOrEqualTo(4));
    });

    test('cancellation is scoped to the originating MCP session', () async {
      final token = LocalMcpServerConfig.generateAuthToken();
      final started = [Completer<void>(), Completer<void>()];
      final finish = Completer<void>();
      final server = LocalMcpServer(
        toolsProvider: () => [
          _FakeTool(
            name: PresetToolKeys.getParams,
            description: 'Wait for cancellation',
            handler: (id, args) async {
              final index = args['index'] as int;
              started[index].complete();
              final result = await Future.any([
                LocalMcpServer.currentCallCancelSignal!.then(
                  (_) => 'cancelled',
                ),
                finish.future.then((_) => 'finished'),
              ]);
              return ToolResult(toolCallId: id, content: result);
            },
          ),
        ],
      );
      addTearDown(server.dispose);
      final state = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [PresetToolKeys.getParams],
        ),
      );
      final uri = Uri.parse(state.endpointUrl!);
      Future<({String? session, String body})> post(
        String method, {
        String? session,
        int? index,
      }) async {
        final response = await _sendHttp(
          method: 'POST',
          uri: uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'Mcp-Session-Id': ?session,
          },
          body: jsonEncode({
            'jsonrpc': '2.0',
            'method': method,
            if (method != 'notifications/cancelled')
              'id': method == 'initialize' ? 1 : 2,
            if (index != null)
              'params': {
                'name': PresetToolKeys.getParams,
                'arguments': {'index': index},
              },
            if (method == 'notifications/cancelled') 'params': {'requestId': 2},
          }),
        );
        return (
          session: response.headers.value('mcp-session-id'),
          body: response.body,
        );
      }

      const limit = Duration(seconds: 3);
      final a = (await post('initialize')).session!;
      final b = (await post('initialize')).session!;
      final first = post('tools/call', session: a, index: 0);
      await started[0].future.timeout(limit);
      final second = post('tools/call', session: b, index: 1);
      await started[1].future.timeout(limit);
      await post('notifications/cancelled', session: a);
      finish.complete();
      final results = await Future.wait([first, second]).timeout(limit);
      expect(results.first.body, contains('cancelled'));
      expect(results.last.body, contains('finished'));
    });

    test('enforces Bearer auth, loopback origin check, method rules, and session lifecycle', () async {
      final token = LocalMcpServerConfig.generateAuthToken();
      final server = LocalMcpServer(
        toolsProvider: () => [
          _FakeTool(
            name: PresetToolKeys.accountInfo,
            description: 'Account info',
            handler: (id, _) async => ToolResult(toolCallId: id, content: 'ok'),
          ),
        ],
      );
      addTearDown(server.dispose);

      final runtime = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [PresetToolKeys.accountInfo],
        ),
      );
      final uri = Uri.parse(runtime.endpointUrl!);

      // 未带 Bearer Token -> 401
      final unauth = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
          'params': const <String, Object?>{},
        }),
      );
      expect(unauth.statusCode, HttpStatus.unauthorized);
      expect(
        unauth.headers.value(HttpHeaders.wwwAuthenticateHeader),
        isNotEmpty,
      );

      // 非法跨站 Origin -> 403
      final badOrigin = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'Origin': 'https://evil.example',
        },
        body: jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'}),
      );
      expect(badOrigin.statusCode, HttpStatus.forbidden);

      // GET /mcp -> 405
      final getResp = await _sendHttp(
        method: 'GET',
        uri: uri,
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(getResp.statusCode, HttpStatus.methodNotAllowed);

      // initialize 签发 Mcp-Session-Id，随后 DELETE 注销后返回 404
      final initResp = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': const {'protocolVersion': '2025-03-26'},
        }),
      );
      expect(initResp.statusCode, HttpStatus.ok);
      final sessionId = initResp.headers.value('mcp-session-id');
      expect(sessionId, isNotNull);
      expect(sessionId, isNotEmpty);

      final deleteResp = await _sendHttp(
        method: 'DELETE',
        uri: uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Mcp-Session-Id': sessionId!,
        },
      );
      expect(deleteResp.statusCode, HttpStatus.noContent);

      final staleResp = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'Mcp-Session-Id': sessionId,
        },
        body: jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}),
      );
      expect(staleResp.statusCode, HttpStatus.notFound);
    });

    test('hot-updates enabled tools without rebinding and serializes sequential tools', () async {
      final token = LocalMcpServerConfig.generateAuthToken();
      var activeCount = 0;
      var maxConcurrent = 0;
      final server = LocalMcpServer(
        toolsProvider: () => [
          _FakeTool(
            name: PresetToolKeys.generate,
            description: 'Sequential generator',
            executionMode: ToolExecutionMode.sequential,
            handler: (id, _) async {
              activeCount++;
              if (activeCount > maxConcurrent) {
                maxConcurrent = activeCount;
              }
              await Future<void>.delayed(const Duration(milliseconds: 35));
              activeCount--;
              return ToolResult(toolCallId: id, content: 'generated');
            },
          ),
          _FakeTool(
            name: PresetToolKeys.danbooruTags,
            description: 'Tag search',
            handler: (id, _) async =>
                ToolResult(toolCallId: id, content: 'tags'),
          ),
        ],
      );
      addTearDown(server.dispose);

      final runtime1 = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [
            PresetToolKeys.generate,
            PresetToolKeys.danbooruTags,
          ],
        ),
      );
      final uri = Uri.parse(runtime1.endpointUrl!);

      Future<int> callGenerate(int rpcId) async {
        final resp = await _sendHttp(
          method: 'POST',
          uri: uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'jsonrpc': '2.0',
            'id': rpcId,
            'method': 'tools/call',
            'params': {
              'name': PresetToolKeys.generate,
              'arguments': const <String, Object?>{},
            },
          }),
        );
        return resp.statusCode;
      }

      final statuses = await Future.wait([callGenerate(1), callGenerate(2)]);
      expect(statuses, [HttpStatus.ok, HttpStatus.ok]);
      expect(maxConcurrent, 1);

      // 热关闭 novelai_generate，端口不变但立刻拒绝该工具调用
      final runtime2 = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [PresetToolKeys.danbooruTags],
        ),
      );
      expect(runtime2.boundPort, runtime1.boundPort);

      final disabledCall = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {
            'name': PresetToolKeys.generate,
            'arguments': const <String, Object?>{},
          },
        }),
      );
      expect(disabledCall.statusCode, HttpStatus.ok);
      final decoded = jsonDecode(disabledCall.body) as Map<String, Object?>;
      expect(decoded['error'], isNotNull);
    });
  });

  group('LocalMcpServerConfig persistence boundary', () {
    test('stores authToken exclusively in SecretStore and preserves settings across reload', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final secretStore = InMemorySecretStore();
      final configService = ConfigService.forTesting(secretStore: secretStore);
      final token = LocalMcpServerConfig.generateAuthToken();

      final saved = AppConfig(
        localMcpServer: LocalMcpServerConfig(
          enabled: true,
          port: 18422,
          authToken: token,
          paidPolicy: LocalMcpPaidPolicy.freeOnly,
          enabledTools: const [
            PresetToolKeys.getParams,
            PresetToolKeys.danbooruTags,
          ],
        ),
      );

      await configService.saveConfig(saved);

      final prefs = await SharedPreferences.getInstance();
      final rawPublicJson =
          prefs.getString(ConfigStorageKeys.localMcpServerConfig) ?? '';
      expect(rawPublicJson, isNot(contains(token)));
      expect(
        prefs.containsKey(ConfigStorageKeys.localMcpServerAuthToken),
        isFalse,
      );
      expect(
        await secretStore.read(ConfigStorageKeys.localMcpServerAuthToken),
        token,
      );

      final reloaded = await configService.loadConfigTolerant();
      expect(reloaded.localMcpServer, saved.localMcpServer);
    });

    test('fails closed into error state when enabled with blank authToken and unblocks sequential queue on notifications/cancelled', () async {
      final blockedToolStarted = Completer<void>();
      final server = LocalMcpServer(
        toolsProvider: () => [
          _FakeTool(
            name: PresetToolKeys.generate,
            description: 'Cancellable sequential tool',
            executionMode: ToolExecutionMode.sequential,
            handler: (id, _) async {
              if (!blockedToolStarted.isCompleted) {
                blockedToolStarted.complete();
              }
              final cancelSignal = LocalMcpServer.currentCallCancelSignal;
              if (cancelSignal != null) {
                await cancelSignal;
              }
              return ToolResult.error(toolCallId: id, content: 'cancelled');
            },
          ),
          _FakeTool(
            name: PresetToolKeys.upscale,
            description: 'Second sequential tool',
            executionMode: ToolExecutionMode.sequential,
            handler: (id, _) async =>
                ToolResult(toolCallId: id, content: 'upscaled'),
          ),
        ],
      );
      addTearDown(server.dispose);

      // Blank token must fail closed and refuse to bind.
      final failedState = await server.syncConfig(
        const LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: '   ',
          enabledTools: [PresetToolKeys.generate, PresetToolKeys.upscale],
        ),
      );
      expect(failedState.status, LocalMcpServerStatus.error);
      expect(failedState.boundPort, isNull);
      expect(server.isRunning, isFalse);

      // Now start with a valid token and verify instructions + cancellation unblocking.
      final token = LocalMcpServerConfig.generateAuthToken();
      final running = await server.syncConfig(
        LocalMcpServerConfig(
          enabled: true,
          port: 0,
          authToken: token,
          enabledTools: const [PresetToolKeys.generate, PresetToolKeys.upscale],
        ),
      );
      expect(running.status, LocalMcpServerStatus.running);
      final uri = Uri.parse(running.endpointUrl!);

      final initResp = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': const {'protocolVersion': '2025-03-26'},
        }),
      );
      final initBody = jsonDecode(initResp.body) as Map<String, Object?>;
      final result = initBody['result']! as Map<String, Object?>;
      expect(result['instructions'], contains('list_skills'));

      final firstCallFuture = _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 42,
          'method': 'tools/call',
          'params': {
            'name': PresetToolKeys.generate,
            'arguments': const <String, Object?>{},
          },
        }),
      );

      await blockedToolStarted.future.timeout(const Duration(seconds: 2));

      // Enqueue a second sequential call, then cancel the first via notifications/cancelled.
      final secondCallFuture = _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'id': 43,
          'method': 'tools/call',
          'params': {
            'name': PresetToolKeys.upscale,
            'arguments': const <String, Object?>{},
          },
        }),
      );

      final cancelResp = await _sendHttp(
        method: 'POST',
        uri: uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'method': 'notifications/cancelled',
          'params': const {'requestId': 42},
        }),
      );
      expect(cancelResp.statusCode, HttpStatus.accepted);

      final responses = await Future.wait([firstCallFuture, secondCallFuture])
          .timeout(const Duration(seconds: 2));
      expect(responses[0].statusCode, HttpStatus.ok);
      expect(responses[1].statusCode, HttpStatus.ok);
      expect(responses[1].body, contains('upscaled'));
    });
  });
}

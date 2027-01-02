import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';

/// Cloudflare REST API v4 传输层客户端（负责 JSON / multipart 请求、统一信封解包与列表资源解码）。
class CloudflareApiClient {
  const CloudflareApiClient();

  static const String _apiBaseUrl = 'https://api.cloudflare.com/client/v4';

  /// 构造符合 Cloudflare Workers Script Upload API 规范的 `multipart/form-data` 请求体。
  static List<int> buildWorkerMultipartBody({
    required String boundary,
    required Map<String, dynamic> metadata,
    required Map<String, String> modules,
  }) {
    final buffer = <int>[];
    void writeStr(String s) => buffer.addAll(utf8.encode(s));

    final metadataJson = jsonEncode(metadata);
    writeStr('--$boundary\r\n');
    writeStr('Content-Disposition: form-data; name="metadata"\r\n');
    writeStr('Content-Type: application/json\r\n\r\n');
    writeStr(metadataJson);
    writeStr('\r\n');

    final sortedNames = modules.keys.toList()..sort();
    for (final name in sortedNames) {
      final safeName = name.replaceAll('"', '');
      final source = (modules[name] ?? '').replaceAll('\r\n', '\n');
      writeStr('--$boundary\r\n');
      writeStr(
        'Content-Disposition: form-data; name="$safeName"; filename="$safeName"\r\n',
      );
      writeStr('Content-Type: application/javascript+module\r\n\r\n');
      writeStr(source);
      writeStr('\r\n');
    }

    writeStr('--$boundary--\r\n');
    return buffer;
  }

  Future<List<CloudflareAccountInfo>> listAccounts(
    http.Client client, {
    required String apiToken,
  }) async {
    final data = await _sendCfJson(
      client,
      method: 'GET',
      path: '/accounts?per_page=50',
      apiToken: apiToken,
    );
    return _decodeResourceList(
      data,
      fromJson: CloudflareAccountInfo.fromJson,
      idOf: (info) => info.id,
    );
  }

  Future<String?> fetchSubdomainOrNull(
    http.Client client, {
    required String apiToken,
    required String accountId,
  }) async {
    try {
      final data = await _sendCfJson(
        client,
        method: 'GET',
        path: '/accounts/$accountId/workers/subdomain',
        apiToken: apiToken,
      );
      final result = asStringMap(data['result']);
      final sub = (result?['subdomain'] as String?)?.trim();
      return (sub != null && sub.isNotEmpty) ? sub : null;
    } on CloudflareWorkerDeployException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<String> registerAccountSubdomain(
    http.Client client, {
    required String apiToken,
    required String accountId,
    required String subdomain,
  }) async {
    final data = await _sendCfJson(
      client,
      method: 'PUT',
      path: '/accounts/$accountId/workers/subdomain',
      apiToken: apiToken,
      body: <String, dynamic>{'subdomain': subdomain},
    );
    final result = asStringMap(data['result']);
    final registered = (result?['subdomain'] as String?)?.trim();
    return (registered != null && registered.isNotEmpty)
        ? registered
        : subdomain;
  }

  Future<List<CloudflareWorkerScriptInfo>> listWorkerScripts(
    http.Client client, {
    required String apiToken,
    required String accountId,
  }) async {
    final data = await _sendCfJson(
      client,
      method: 'GET',
      path: '/accounts/$accountId/workers/scripts',
      apiToken: apiToken,
    );
    return _decodeResourceList(
      data,
      fromJson: CloudflareWorkerScriptInfo.fromJson,
      idOf: (info) => info.id,
    );
  }

  Future<List<CloudflareD1DatabaseInfo>> listD1Databases(
    http.Client client, {
    required String apiToken,
    required String accountId,
  }) async {
    final data = await _sendCfJson(
      client,
      method: 'GET',
      path: '/accounts/$accountId/d1/database?per_page=100',
      apiToken: apiToken,
    );
    return _decodeResourceList(
      data,
      fromJson: CloudflareD1DatabaseInfo.fromJson,
      idOf: (info) => info.uuid,
    );
  }

  Future<CloudflareD1DatabaseInfo> createD1Database(
    http.Client client, {
    required String apiToken,
    required String accountId,
    required String name,
  }) async {
    final data = await _sendCfJson(
      client,
      method: 'POST',
      path: '/accounts/$accountId/d1/database',
      apiToken: apiToken,
      body: <String, dynamic>{'name': name},
    );
    final result = asStringMap(data['result']);
    final info = result != null
        ? CloudflareD1DatabaseInfo.fromJson(result)
        : const CloudflareD1DatabaseInfo(uuid: '', name: '');
    if (info.uuid.isEmpty) {
      throw const CloudflareWorkerDeployException(
        'Cloudflare D1 创建响应缺少数据库 UUID',
      );
    }
    return info;
  }

  Future<CloudflareWorkerSettingsInfo?> getWorkerSettings(
    http.Client client, {
    required String apiToken,
    required String accountId,
    required String scriptName,
  }) async {
    final encodedName = Uri.encodeComponent(scriptName);
    try {
      final data = await _sendCfJson(
        client,
        method: 'GET',
        path: '/accounts/$accountId/workers/scripts/$encodedName/settings',
        apiToken: apiToken,
      );
      final result = asStringMap(data['result']);
      if (result == null) return null;
      return CloudflareWorkerSettingsInfo.fromJson(scriptName, result);
    } on CloudflareWorkerDeployException catch (e) {
      if (e.statusCode == 404 || e.apiErrorCode == 10007) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> uploadWorkerModules(
    http.Client client, {
    required String apiToken,
    required String accountId,
    required String scriptName,
    required Map<String, dynamic> metadata,
    required Map<String, String> modules,
  }) async {
    if (modules.isEmpty ||
        !modules.containsKey(CloudflareWorkerBundle.mainModule)) {
      throw const CloudflareWorkerDeployException('客户端内置 Worker 源码资产缺失');
    }
    final encodedName = Uri.encodeComponent(scriptName);
    final uri = Uri.parse(
      '$_apiBaseUrl/accounts/$accountId/workers/scripts/$encodedName',
    );
    final boundary =
        '----NovelAIHarnessCF${DateTime.now().microsecondsSinceEpoch}';
    final bodyBytes = buildWorkerMultipartBody(
      boundary: boundary,
      metadata: metadata,
      modules: modules,
    );
    final request = http.Request('PUT', uri)
      ..headers['Authorization'] = 'Bearer $apiToken'
      ..headers['Content-Type'] = 'multipart/form-data; boundary=$boundary'
      ..bodyBytes = bodyBytes;

    final streamed = await client
        .send(request)
        .timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);
    _decodeCloudflareEnvelope(response);
  }

  Future<void> enableScriptSubdomain(
    http.Client client, {
    required String apiToken,
    required String accountId,
    required String scriptName,
  }) async {
    final encodedName = Uri.encodeComponent(scriptName);
    await _sendCfJson(
      client,
      method: 'POST',
      path: '/accounts/$accountId/workers/scripts/$encodedName/subdomain',
      apiToken: apiToken,
      body: const <String, dynamic>{'enabled': true},
    );
  }

  List<T> _decodeResourceList<T>(
    Map<String, dynamic> envelope, {
    required T Function(Map<String, dynamic> json) fromJson,
    required String Function(T item) idOf,
  }) {
    final rawList = envelope['result'];
    if (rawList is! List<Object?>) return <T>[];
    final out = <T>[];
    for (final item in rawList) {
      final map = asStringMap(item);
      if (map == null) continue;
      final parsed = fromJson(map);
      if (idOf(parsed).isNotEmpty) {
        out.add(parsed);
      }
    }
    return out;
  }

  Future<Map<String, dynamic>> _sendCfJson(
    http.Client client, {
    required String method,
    required String path,
    required String apiToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_apiBaseUrl$path');
    final headers = <String, String>{
      'Authorization': 'Bearer $apiToken',
      if (body != null) 'Content-Type': 'application/json',
    };
    final encodedBody = body != null ? jsonEncode(body) : null;
    final http.Response resp;
    switch (method) {
      case 'GET':
        resp = await client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
      case 'POST':
        resp = await client
            .post(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 45));
      case 'PUT':
        resp = await client
            .put(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 45));
      default:
        throw CloudflareWorkerDeployException('不支持的 HTTP 方法: $method');
    }
    return _decodeCloudflareEnvelope(resp);
  }

  Map<String, dynamic> _decodeCloudflareEnvelope(http.Response resp) {
    Map<String, dynamic>? decoded;
    if (resp.body.isNotEmpty) {
      try {
        final raw = jsonDecode(resp.body);
        decoded = asStringMap(raw);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudflareWorkerDeployService',
          operation: 'decodeCloudflareEnvelope',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    final success = decoded?['success'] == true;
    if (resp.statusCode >= 400 || !success) {
      int? firstCode;
      String? firstMessage;
      final errors = decoded?['errors'];
      if (errors is List && errors.isNotEmpty) {
        final first = asStringMap(errors.first);
        if (first != null) {
          firstCode = readJsonNullableInt(first, 'code');
          firstMessage = (first['message'] as String?)?.trim();
        }
      }
      final hint = switch (resp.statusCode) {
        401 => 'Cloudflare API Token 无效或已过期 (401)',
        403 =>
          'Cloudflare API Token 权限不足 (403)：升级需 Workers Scripts: Edit，首次部署还需 D1: Edit',
        _ => null,
      };
      final detail = (firstMessage != null && firstMessage.isNotEmpty)
          ? (hint != null ? '$hint · $firstMessage' : firstMessage)
          : (hint ?? 'Cloudflare API 请求失败 (HTTP ${resp.statusCode})');
      throw CloudflareWorkerDeployException(
        detail,
        statusCode: resp.statusCode,
        apiErrorCode: firstCode,
      );
    }

    if (decoded == null) {
      throw CloudflareWorkerDeployException(
        'Cloudflare API 返回了无法解析的响应',
        statusCode: resp.statusCode,
      );
    }
    return decoded;
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/services/cloud_sync_service.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';

/// 模拟 Cloudflare Worker + D1 内存服务端，用于多端同步端到端测试。
class FakeCloudflareSyncServer {
  FakeCloudflareSyncServer({required this.expectedToken});

  final String expectedToken;
  int revision = 0;
  final Map<String, Map<String, Map<String, dynamic>>> entriesByNs = {};
  final Map<String, ({Uint8List bytes, String mime, String ext})> images = {};

  int imageUploadCount = 0;
  int imageDownloadCount = 0;
  int syncPushCount = 0;

  late final MockClient client = MockClient(handleRequest);

  http.Response _jsonResponse(Object data, {int status = 200}) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Future<http.Response> handleRequest(http.Request req) async {
    final auth = req.headers['Authorization'] ?? '';
    if (auth != 'Bearer $expectedToken') {
      return _jsonResponse({'ok': false, 'error': '同步密钥验证失败'}, status: 401);
    }

    final path = req.url.path;
    final ns = req.url.queryParameters['namespace'] ?? 'default';

    if (req.method == 'GET' && path == '/api/health') {
      final nsMap = entriesByNs[ns] ?? const {};
      final active = nsMap.values.where((e) => e['deletedAt'] == null).length;
      final tombstones = nsMap.values
          .where((e) => e['deletedAt'] != null)
          .length;
      final imgBytes = images.values.fold<int>(
        0,
        (sum, item) => sum + item.bytes.length,
      );
      return _jsonResponse({
        'ok': true,
        'namespace': ns,
        'revision': revision,
        'activeEntries': active,
        'tombstoneEntries': tombstones,
        'imageCount': images.length,
        'imageBytes': imgBytes,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
      });
    }

    if (req.method == 'GET' && path == '/api/sync') {
      final nsMap = entriesByNs[ns] ?? const {};
      return _jsonResponse({
        'ok': true,
        'namespace': ns,
        'revision': revision,
        'entries': nsMap.values.toList(),
        'serverTime': DateTime.now().toUtc().toIso8601String(),
      });
    }

    if (req.method == 'POST' && path == '/api/sync/push') {
      syncPushCount++;
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final bodyNs = body['namespace'] as String? ?? 'default';
      final mode = body['mode'] as String? ?? 'merge';
      final incoming = (body['entries'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final nsMap = entriesByNs.putIfAbsent(bodyNs, () => {});
      revision++;
      final nowIso = DateTime.now().toUtc().toIso8601String();

      if (mode == 'replace') {
        final incomingIds = incoming
            .where((e) => e['deletedAt'] == null)
            .map((e) => e['id'] as String)
            .toSet();
        for (final key in nsMap.keys.toList()) {
          if (!incomingIds.contains(key)) {
            nsMap[key] = {
              ...nsMap[key]!,
              'deletedAt': nowIso,
              'updatedAt': nowIso,
              'previewHash': null,
              'previewExt': null,
              'revision': revision,
            };
          }
        }
        for (final item in incoming) {
          nsMap[item['id'] as String] = {...item, 'revision': revision};
        }
      } else {
        for (final item in incoming) {
          final id = item['id'] as String;
          nsMap[id] = {...item, 'revision': revision};
        }
      }

      return _jsonResponse({
        'ok': true,
        'namespace': bodyNs,
        'mode': mode,
        'revision': revision,
        'appliedCount': incoming.length,
        'serverTime': nowIso,
      });
    }

    if (req.method == 'POST' && path == '/api/images/check') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final hashes = (body['hashes'] as List<dynamic>)
          .map((e) => e.toString())
          .toList();
      final existing = <String>[];
      final missing = <String>[];
      for (final h in hashes) {
        if (images.containsKey(h)) {
          existing.add(h);
        } else {
          missing.add(h);
        }
      }
      return _jsonResponse({
        'ok': true,
        'existing': existing,
        'missing': missing,
      });
    }

    final imgMatch = RegExp(r'^/api/images/([a-f0-9]{64})$').firstMatch(path);
    if (imgMatch != null) {
      final hash = imgMatch.group(1)!;
      if (req.method == 'PUT') {
        final bytes = req.bodyBytes;
        final actual = sha256.convert(bytes).toString();
        if (actual != hash) {
          return _jsonResponse({
            'ok': false,
            'error': 'SHA-256 mismatch',
          }, status: 400);
        }
        images[hash] = (
          bytes: bytes,
          mime: req.headers['Content-Type'] ?? 'image/png',
          ext: req.headers['X-Image-Ext'] ?? 'png',
        );
        imageUploadCount++;
        return _jsonResponse({'ok': true, 'hash': hash, 'deduplicated': false});
      }
      if (req.method == 'GET') {
        final img = images[hash];
        if (img == null) {
          return _jsonResponse({
            'ok': false,
            'error': 'Not found',
          }, status: 404);
        }
        imageDownloadCount++;
        return http.Response.bytes(
          img.bytes,
          200,
          headers: {'Content-Type': img.mime},
        );
      }
    }

    return _jsonResponse({'ok': false, 'error': 'Not found'}, status: 404);
  }
}

Uint8List sampleSyncPngBytes(int marker) {
  return Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    marker,
  ]);
}

Future<void> waitUntilCondition(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
  Duration pollInterval = const Duration(milliseconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) break;
    await Future<void>.delayed(pollInterval);
  }
}

class TestCloudSyncAdapter implements CloudSyncLocalAdapter {
  TestCloudSyncAdapter({
    required this.config,
    this.usageLedger,
    this.sessionLog,
    this.skillPackageService,
    this.vectorService,
  });

  AppConfig config;

  @override
  final UsageLedgerService? usageLedger;

  @override
  final SessionLogService? sessionLog;

  @override
  final SkillPackageService? skillPackageService;

  @override
  final PromptLibraryVectorService? vectorService;

  @override
  AppConfig readConfig() => config;

  @override
  Future<void> applyConfig(AppConfig nextConfig) async {
    config = nextConfig;
  }

  @override
  Future<void> onPromptLibraryApplied() async {}

  @override
  Future<void> onSessionsApplied() async {}

  @override
  Future<void> onUsageLedgerApplied() async {}

  @override
  Future<void> onVectorsApplied() async {}
}

class FakeV2CloudSyncServer {
  FakeV2CloudSyncServer({required this.expectedToken});

  final String expectedToken;
  final Map<String, int> scopeRevs = {};
  final Map<String, Map<String, Map<String, dynamic>>> entriesByNs = {};
  final Map<String, Map<String, Map<String, dynamic>>> docsByNsScope = {};
  final Map<String, Uint8List> blobs = {};

  late final MockClient client = MockClient(handleRequest);

  http.Response _json(Object data, {int status = 200}) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );

  Future<http.Response> handleRequest(http.Request req) async {
    if (req.headers['Authorization'] != 'Bearer $expectedToken') {
      return _json({'ok': false, 'error': 'unauthorized'}, status: 401);
    }
    final path = req.url.path;
    if (req.method == 'POST' && path == '/api/v2/sync/pull') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final ns = body['namespace'] as String? ?? 'default';
      final scopes = (body['scopes'] as List).map((e) => e.toString()).toList();
      final cursors = (body['cursors'] as Map?) ?? const {};
      final fullSet = ((body['fullScopes'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
      final outScopes = <String, dynamic>{};
      for (final scope in scopes) {
        final key = '$ns::$scope';
        final rev = scopeRevs[key] ?? 0;
        final cursor = fullSet.contains(scope)
            ? null
            : (cursors[scope] as num?)?.toInt();
        if (cursor != null && rev <= cursor) {
          outScopes[scope] = scope == 'prompt_library'
              ? {'revision': rev, 'unchanged': true, 'entries': <dynamic>[]}
              : {'revision': rev, 'unchanged': true, 'documents': <dynamic>[]};
          continue;
        }
        if (scope == 'prompt_library') {
          final entries = (entriesByNs[ns]?.values ?? const [])
              .where((e) => cursor == null || (e['revision'] as int) > cursor)
              .toList();
          outScopes[scope] = {
            'revision': rev,
            'unchanged': false,
            'entries': entries,
          };
        } else {
          final docs = (docsByNsScope[key]?.values ?? const [])
              .where((d) => cursor == null || (d['revision'] as int) > cursor)
              .toList();
          outScopes[scope] = {
            'revision': rev,
            'unchanged': false,
            'documents': docs,
          };
        }
      }
      return _json({
        'ok': true,
        'protocolVersion': 2,
        'namespace': ns,
        'scopes': outScopes,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
      });
    }

    if (req.method == 'POST' && path == '/api/v2/sync/push') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final ns = body['namespace'] as String? ?? 'default';
      final resScopes = <String, dynamic>{};

      if (body['prompt_library'] is Map) {
        final entries =
            ((body['prompt_library'] as Map)['entries'] as List?) ?? const [];
        final key = '$ns::prompt_library';
        final nextRev = (scopeRevs[key] ?? 0) + 1;
        scopeRevs[key] = nextRev;
        final nsMap = entriesByNs.putIfAbsent(ns, () => {});
        for (final item in entries) {
          final m = Map<String, dynamic>.from(item as Map);
          m['revision'] = nextRev;
          nsMap[m['id'] as String] = m;
        }
        resScopes['prompt_library'] = {
          'revision': nextRev,
          'appliedCount': entries.length,
        };
      }

      if (body['documents'] is Map) {
        for (final entry in (body['documents'] as Map).entries) {
          final scope = entry.key.toString();
          final docs = (entry.value as List?) ?? const [];
          final key = '$ns::$scope';
          final nextRev = (scopeRevs[key] ?? 0) + 1;
          scopeRevs[key] = nextRev;
          final map = docsByNsScope.putIfAbsent(key, () => {});
          for (final item in docs) {
            final m = Map<String, dynamic>.from(item as Map);
            final payloadJson = jsonEncode(m['payload'] ?? const {});
            if (payloadJson.length > 512 * 1024) {
              return _json({
                'ok': false,
                'error': '文档 ${m['docKey']} 超过 512 KiB 上限，请改用 Blob 存储',
              }, status: 400);
            }
            m['revision'] = nextRev;
            map[m['docKey'] as String] = m;
          }
          resScopes[scope] = {'revision': nextRev, 'appliedCount': docs.length};
        }
      }
      return _json({
        'ok': true,
        'protocolVersion': 2,
        'namespace': ns,
        'scopes': resScopes,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
      });
    }

    if (req.method == 'POST' && path == '/api/blobs/check') {
      final hashes = ((jsonDecode(req.body) as Map)['hashes'] as List)
          .map((e) => e.toString())
          .toList();
      final existing = hashes.where(blobs.containsKey).toList();
      final missing = hashes.where((h) => !blobs.containsKey(h)).toList();
      return _json({'ok': true, 'existing': existing, 'missing': missing});
    }

    final blobMatch = RegExp(r'^/api/blobs/([a-f0-9]{64})$').firstMatch(path);
    if (blobMatch != null) {
      final hash = blobMatch.group(1)!;
      if (req.method == 'PUT') {
        blobs[hash] = Uint8List.fromList(req.bodyBytes);
        return _json({'ok': true, 'hash': hash, 'deduplicated': false});
      }
      if (req.method == 'GET') {
        final b = blobs[hash];
        if (b == null) return _json({'ok': false}, status: 404);
        return http.Response.bytes(b, 200);
      }
    }

    return _json({'ok': false, 'error': 'not found'}, status: 404);
  }
}

class FakeOrganizerLlmProvider extends LlmProvider {
  final Stream<HarnessEvent> Function(int turn, List<AgentMessage> messages)
  onTurn;
  int _turn = 0;

  FakeOrganizerLlmProvider({required this.onTurn});

  @override
  String get modelId => 'fake-organizer-model';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) {
    final currentTurn = _turn++;
    return onTurn(currentTurn, messages);
  }
}

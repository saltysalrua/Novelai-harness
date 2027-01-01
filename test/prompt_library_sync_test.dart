import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_manager.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_merge_engine.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_preview_planner.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloudflare_worker_deploy_service.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';
import 'package:novelai_harness/data/services/cloud_sync_crypto.dart';
import 'package:novelai_harness/data/services/cloud_sync_service.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_merge_applier.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_sync_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/symlink_test_helper.dart';

/// 模拟 Cloudflare Worker + D1 内存服务端，用于多端同步端到端测试
class _FakeCloudflareSyncServer {
  _FakeCloudflareSyncServer({required this.expectedToken});

  final String expectedToken;
  int revision = 0;
  final Map<String, Map<String, Map<String, dynamic>>> entriesByNs = {};
  final Map<String, ({Uint8List bytes, String mime, String ext})> images = {};

  int imageUploadCount = 0;
  int imageDownloadCount = 0;
  int syncPushCount = 0;

  late final MockClient client = MockClient(_handle);

  http.Response _jsonResponse(Object data, {int status = 200}) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Future<http.Response> _handle(http.Request req) async {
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

Uint8List _samplePngBytes(int marker) {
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

Future<void> _waitUntil(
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

void main() {
  _registerSyncSecurityHardeningTests();
  _registerCloudSyncOriginBindingAndPerfTests();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PromptLibrarySyncConfig & ConfigService Persistence', () {
    test('resolveApiUri normalizes scheme and trailing slashes', () {
      const cfg = PromptLibrarySyncConfig(
        endpoint: 'sync.example.workers.dev/',
        token: 'abc',
        namespace: ' ',
      );
      expect(cfg.normalizedNamespace, 'default');
      expect(
        cfg.resolveApiUri('/api/health', {'namespace': 'default'}).toString(),
        'https://sync.example.workers.dev/api/health?namespace=default',
      );
    });

    test('ConfigService persists prompt sync settings across reload', () async {
      SharedPreferences.setMockInitialValues({});
      final service = ConfigService.forTesting();
      await service.saveConfig(
        const AppConfig(
          promptSyncEndpoint: 'https://my-worker.workers.dev',
          promptSyncToken: 'my-sync-secret',
          promptSyncNamespace: 'anime-v5',
        ),
      );

      final loaded = await service.loadConfig();
      expect(loaded.promptSyncEndpoint, 'https://my-worker.workers.dev');
      expect(loaded.promptSyncToken, 'my-sync-secret');
      expect(loaded.promptSyncNamespace, 'anime-v5');
    });
  });

  group('planPromptLibraryMerge conflict & tombstone rules', () {
    test('merges additions, newer updates, and tombstones accurately', () {
      final t1 = DateTime.utc(2026, 11, 18, 10, 0, 0);
      final t2 = DateTime.utc(2026, 11, 18, 10, 5, 0);
      final t3 = DateTime.utc(2026, 11, 18, 10, 10, 0);

      final localEntries = [
        // 1. Local only -> push
        PromptComboEntry(
          id: 'local_only',
          title: 'Local Only',
          category: '风格',
          prompt: '',
          prefixPrompt: 'artist:local',
          suffixPrompt: 'very aesthetic',
          negativePrompt: 'lowres style',
          createdAt: t1,
          updatedAt: t1,
        ),
        // 2. Local newer than remote -> push
        PromptComboEntry(
          id: 'both_local_newer',
          title: 'Local Newer',
          category: '风格',
          prompt: 'new local',
          createdAt: t1,
          updatedAt: t3,
        ),
        // 3. Remote newer than local -> pull
        PromptComboEntry(
          id: 'both_remote_newer',
          title: 'Local Older',
          category: '风格',
          prompt: 'old local',
          createdAt: t1,
          updatedAt: t1,
        ),
        // 4. Remote deleted newer than local active -> delete locally
        PromptComboEntry(
          id: 'deleted_on_remote',
          title: 'To Delete Locally',
          category: '风格',
          prompt: 'will die',
          createdAt: t1,
          updatedAt: t1,
        ),
      ];

      final localTombstones = <String, DateTime>{
        // 5. Local deleted newer than remote active -> push tombstone
        'deleted_locally': t3,
      };

      final remoteRecords = [
        RemotePromptEntryRecord(
          id: 'remote_only',
          title: 'Remote Only',
          category: '角色',
          prompt: '1girl',
          negativePrompt: 'lowres',
          createdAt: t1,
          updatedAt: t1,
        ),
        RemotePromptEntryRecord(
          id: 'both_local_newer',
          title: 'Remote Older',
          category: '风格',
          prompt: 'old remote',
          createdAt: t1,
          updatedAt: t2,
        ),
        RemotePromptEntryRecord(
          id: 'both_remote_newer',
          title: 'Remote Newer',
          category: '风格',
          prompt: 'new remote',
          createdAt: t1,
          updatedAt: t2,
        ),
        RemotePromptEntryRecord.tombstone(
          id: 'deleted_on_remote',
          deletedAt: t2,
        ),
        RemotePromptEntryRecord(
          id: 'deleted_locally',
          title: 'Still On Remote',
          category: '风格',
          prompt: 'old',
          createdAt: t1,
          updatedAt: t2,
        ),
      ];

      final plan = planPromptLibraryMerge(
        localEntries: localEntries,
        localImageHashes: const {},
        localTombstones: localTombstones,
        remoteRecords: remoteRecords,
      );

      expect(
        plan.toPush.map((e) => e.id).toSet(),
        equals({'local_only', 'both_local_newer', 'deleted_locally'}),
      );
      expect(
        plan.pulledActive.map((e) => e.id).toSet(),
        equals({'remote_only', 'both_remote_newer'}),
      );
      expect(plan.deletedLocalIds, equals({'deleted_on_remote'}));
      expect(plan.deletedRemoteCount, 1);
      expect(
        plan.nextTombstones.keys.toSet(),
        equals({'deleted_on_remote', 'deleted_locally'}),
      );

      // 校验风格条目的 prefixPrompt / suffixPrompt / negativePrompt 经远端协议往返无损
      final pushedStyle = plan.toPush.firstWhere((e) => e.id == 'local_only');
      final roundTripped = RemotePromptEntryRecord.fromJson(
        pushedStyle.toJson(),
      ).toLocalEntry();
      expect(roundTripped.prefixPrompt, 'artist:local');
      expect(roundTripped.suffixPrompt, 'very aesthetic');
      expect(roundTripped.negativePrompt, 'lowres style');
    });
  });

  group('PromptLibrarySyncService End-to-End Two-Device Sync', () {
    late Directory dirA;
    late Directory dirB;
    late PromptLibraryService libA;
    late PromptLibraryService libB;
    late _FakeCloudflareSyncServer server;
    late PromptLibrarySyncService syncA;
    late PromptLibrarySyncService syncB;
    const syncConfig = PromptLibrarySyncConfig(
      endpoint: 'https://sync.example.com',
      token: 'unit-test-sync-token-value',
      namespace: 'default',
    );

    setUp(() {
      dirA = Directory.systemTemp.createTempSync('sync_dev_a_');
      dirB = Directory.systemTemp.createTempSync('sync_dev_b_');
      libA = PromptLibraryService.instance;
      // Note: PromptLibraryService is a singleton in production; test sync
      // across two independent directories by swapping or using test helper.
      // Wait: PromptLibraryService() returns the singleton instance, so let's
      // test two devices cleanly by switching dirA / dirB or verifying each step!
      libA.setCustomStorageDirectory(dirA.path);
      libB = libA;
      server = _FakeCloudflareSyncServer(
        expectedToken: 'unit-test-sync-token-value',
      );
      syncA = PromptLibrarySyncService(
        libraryService: libA,
        httpClient: server.client,
      );
      syncB = PromptLibrarySyncService(
        libraryService: libB,
        httpClient: server.client,
      );
    });

    tearDown(() {
      try {
        dirA.deleteSync(recursive: true);
      } catch (_) {}
      try {
        dirB.deleteSync(recursive: true);
      } catch (_) {}
    });

    test(
      'testConnection rejects wrong token and returns stats on valid token',
      () async {
        await expectLater(
          () => syncA.testConnection(
            const PromptLibrarySyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'wrong-token',
            ),
          ),
          throwsA(isA<PromptLibrarySyncException>()),
        );

        final health = await syncA.testConnection(syncConfig);
        expect(health.namespace, 'default');
        expect(health.activeEntries, 0);
      },
    );

    test(
      'syncs entries + deduplicated preview images, propagates edits & tombstones, and prunes orphaned files',
      () async {
        // Device A creates entry with preview image
        final pngA = _samplePngBytes(42);
        final previewPathA = await libA.savePreviewImageBytes(pngA);
        final t1 = DateTime.now().toUtc().subtract(const Duration(minutes: 10));
        await libA.addEntry(
          PromptComboEntry(
            id: 'combo_1',
            title: '初音未来',
            category: '角色',
            prompt: '1girl, hatsune miku',
            negativePrompt: 'lowres',
            previewImagePath: previewPathA,
            createdAt: t1,
            updatedAt: t1,
            tags: const ['vocaloid'],
          ),
        );

        // Device A pushes to cloud
        final resA1 = await syncA.sync(syncConfig);
        expect(resA1.pushedEntries, 1);
        expect(resA1.uploadedImages, 1);
        expect(server.imageUploadCount, 1);

        // Second sync on Device A must NOT re-upload the image or entry
        final resA2 = await syncA.sync(syncConfig);
        expect(resA2.hasChanges, isFalse);
        expect(server.imageUploadCount, 1);

        // Switch to Device B storage directory
        libB.setCustomStorageDirectory(dirB.path);
        expect(await libB.loadEntries(), isEmpty);

        // Device B pulls from cloud
        final resB1 = await syncB.sync(syncConfig);
        expect(resB1.pulledEntries, 1);
        expect(resB1.downloadedImages, 1);
        expect(server.imageDownloadCount, 1);

        final entriesB = await libB.loadEntries();
        expect(entriesB.length, 1);
        expect(entriesB.first.title, '初音未来');
        expect(entriesB.first.negativePrompt, 'lowres');
        expect(entriesB.first.previewImagePath, isNotNull);
        final localImgB = File(entriesB.first.previewImagePath!);
        expect(localImgB.existsSync(), isTrue);
        expect(await localImgB.readAsBytes(), pngA);

        // Device B deletes combo_1 (creates tombstone) and adds combo_2
        await libB.deleteEntry('combo_1');
        expect(localImgB.existsSync(), isFalse);
        final t2 = DateTime.now().toUtc().subtract(const Duration(minutes: 5));
        await libB.addEntry(
          PromptComboEntry(
            id: 'combo_2',
            title: '赛博霓虹',
            category: '风格',
            prompt: 'cyberpunk, neon lights',
            createdAt: t2,
            updatedAt: t2,
          ),
        );

        // Device B syncs (Wait: tombstone timestamp is DateTime.now().toUtc(),
        // which is newer than t1)
        final resB2 = await syncB.sync(syncConfig);
        expect(resB2.pushedEntries, 1);
        expect(resB2.deletedRemote, 1);

        // Switch back to Device A and sync -> combo_1 should be deleted locally & combo_2 pulled!
        libA.setCustomStorageDirectory(dirA.path);
        final resA3 = await syncA.sync(syncConfig);
        expect(resA3.deletedLocal, 1);
        expect(resA3.pulledEntries, 1);

        final entriesA = await libA.loadEntries();
        expect(entriesA.length, 1);
        expect(entriesA.first.id, 'combo_2');
        // Orphaned preview image on Device A must be cleaned up!
        expect(File(previewPathA!).existsSync(), isFalse);
      },
    );

    test('forcePush and forcePull overwrite cleanly', () async {
      libA.setCustomStorageDirectory(dirA.path);
      final t1 = DateTime.utc(2026, 11, 18, 9, 0, 0);
      await libA.saveEntries([
        PromptComboEntry(
          id: 'keep_1',
          title: '保留项',
          category: '风格',
          prompt: 'keep me',
          createdAt: t1,
          updatedAt: t1,
        ),
        PromptComboEntry(
          id: 'drop_1',
          title: '将被覆盖删除',
          category: '风格',
          prompt: 'drop me',
          createdAt: t1,
          updatedAt: t1,
        ),
      ]);
      await syncA.sync(syncConfig, mode: PromptLibrarySyncMode.forcePush);

      // Now remove drop_1 directly via saveEntries and forcePush
      await libA.saveEntries([
        PromptComboEntry(
          id: 'keep_1',
          title: '保留项',
          category: '风格',
          prompt: 'keep me',
          createdAt: t1,
          updatedAt: t1,
        ),
      ]);
      final pushRes = await syncA.sync(
        syncConfig,
        mode: PromptLibrarySyncMode.forcePush,
      );
      expect(pushRes.pushedEntries, 1);

      // Device B has conflicting local-only item; forcePull replaces it completely
      libB.setCustomStorageDirectory(dirB.path);
      await libB.saveEntries([
        PromptComboEntry(
          id: 'unsynced_local',
          title: '将被本地覆盖掉',
          category: '风格',
          prompt: 'local garbage',
          createdAt: t1,
          updatedAt: t1,
        ),
      ]);
      final pullRes = await syncB.sync(
        syncConfig,
        mode: PromptLibrarySyncMode.forcePull,
      );
      expect(pullRes.pulledEntries, 1);
      final afterPull = await libB.loadEntries();
      expect(afterPull.length, 1);
      expect(afterPull.first.id, 'keep_1');
    });

    test(
      'surfaces Worker upgrade guidance when legacy server rejects affix-only style entry with 400',
      () async {
        libA.setCustomStorageDirectory(dirA.path);
        final t1 = DateTime.utc(2026, 11, 22, 10, 0, 0);
        await libA.saveEntries([
          PromptComboEntry(
            id: 'style_affix_only',
            title: '纯前后缀画风',
            category: '风格',
            prompt: '',
            prefixPrompt: 'artist:example',
            suffixPrompt: 'best quality',
            createdAt: t1,
            updatedAt: t1,
          ),
        ]);

        final legacyClient = MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/api/sync') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'namespace': 'default',
                  'revision': 1,
                  'entries': const <Map<String, dynamic>>[],
                  'serverTime': t1.toIso8601String(),
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/sync/push') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': false,
                  'error': '条目 style_affix_only 缺少 title 或 prompt',
                  'code': 'INVALID_ENTRY',
                }),
              ),
              400,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('not found', 404);
        });

        final legacySync = PromptLibrarySyncService(
          libraryService: libA,
          httpClient: legacyClient,
        );

        await expectLater(
          () => legacySync.sync(syncConfig),
          throwsA(
            isA<PromptLibrarySyncException>()
                .having((e) => e.statusCode, 'statusCode', 400)
                .having(
                  (e) => e.message,
                  'message',
                  contains('npm run deploy'),
                ),
          ),
        );
      },
    );
  });

  group('PromptLibraryView & PromptLibrarySyncDialog Widget Tests', () {
    late Directory tempDir;
    late _FakeCloudflareSyncServer server;
    late StudioViewModel vm;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('sync_ui_test_');
      PromptLibraryService.instance.setCustomStorageDirectory(tempDir.path);
      server = _FakeCloudflareSyncServer(expectedToken: 'ui-token');
      server.entriesByNs['default'] = {
        'remote_1': {
          'id': 'remote_1',
          'title': '云端同步测试词条',
          'category': '风格',
          'prompt': 'masterpiece, oil painting',
          'negativePrompt': '',
          'tags': ['cloud'],
          'isFavorite': false,
          'isBuiltin': false,
          'previewHash': null,
          'previewExt': null,
          'createdAt': '2026-11-18T10:00:00.000Z',
          'updatedAt': '2026-11-18T10:00:00.000Z',
          'deletedAt': null,
          'revision': 1,
        },
      };
      server.revision = 1;

      final syncService = PromptLibrarySyncService(
        libraryService: PromptLibraryService.instance,
        httpClient: server.client,
      );
      vm = StudioViewModel(
        configService: ConfigService.forTesting(),
        promptLibraryService: PromptLibraryService.instance,
        promptLibrarySyncService: syncService,
        sessionLogBaseDir: tempDir.path,
      );
      await vm.init();
    });

    tearDown(() {
      vm.dispose();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets(
      'Clicking Cloud Sync button opens sync dialog when unconfigured and syncs after configuring',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.light(),
            home: Scaffold(body: PromptLibraryView(viewModel: vm)),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Cloud Sync button while unconfigured -> opens PromptLibrarySyncDialog
        final syncBtn = find.byKey(const Key('library_cloud_sync_button'));
        expect(syncBtn, findsOneWidget);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(find.byType(PromptLibrarySyncDialog), findsOneWidget);

        // Fill endpoint and token
        final fields = find.descendant(
          of: find.byType(PromptLibrarySyncDialog),
          matching: find.byType(TextField),
        );
        expect(fields, findsNWidgets(3));
        await tester.enterText(fields.at(0), 'https://sync.example.com');
        await tester.enterText(fields.at(1), 'ui-token');
        await tester.pump();

        // Trigger merge sync inside dialog (runAsync lets SharedPreferences + File I/O complete)
        await tester.runAsync(() async {
          await tester.tap(find.text('立即云同步 (双向合并)'));
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (vm.library.entries.isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));

        expect(vm.library.entries.length, 1);
        expect(vm.library.entries.first.title, '云端同步测试词条');

        // Close dialog and verify card is visible in gallery
        await tester.tap(find.text('关闭'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('云端同步测试词条'), findsOneWidget);
      },
    );

    testWidgets(
      'Manage menu opens Notion context menu and sync dialog supports inline overwrite confirmation',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.runAsync(
          () => vm.library.saveSyncConfig(
            const PromptLibrarySyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'ui-token',
              namespace: 'default',
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.light(),
            home: Scaffold(body: PromptLibraryView(viewModel: vm)),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Tap Manage button -> opens Notion-style context menu
        final manageBtn = find.byKey(const Key('library_manage_menu_button'));
        expect(manageBtn, findsOneWidget);
        await tester.tap(manageBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('云同步设置...'), findsOneWidget);
        expect(find.text('导出词库 (JSON)'), findsOneWidget);
        expect(find.text('导入词库 (JSON)'), findsOneWidget);

        // Open sync dialog from Manage menu
        await tester.tap(find.text('云同步设置...'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(PromptLibrarySyncDialog), findsOneWidget);

        // Already configured -> connection settings collapsed, overwrite section collapsed
        expect(find.text('连接配置'), findsOneWidget);
        expect(find.text('强制覆盖与恢复'), findsOneWidget);
        expect(find.text('确认覆盖'), findsNothing);

        // Expand Force Overwrite & Recovery section
        await tester.tap(find.text('强制覆盖与恢复'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Tap Force Pull -> shows inline confirmation bar (no second stacked modal)
        final forcePullBtn = find.text('强制拉取覆盖本地').last;
        await tester.ensureVisible(forcePullBtn);
        await tester.tap(forcePullBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final confirmBtn = find.text('确认覆盖');
        expect(confirmBtn, findsOneWidget);
        await tester.ensureVisible(confirmBtn);
        await tester.runAsync(() async {
          await tester.tap(confirmBtn);
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (vm.library.entries.isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));

        expect(vm.library.entries.length, 1);
        expect(vm.library.entries.first.title, '云端同步测试词条');

        await tester.tap(find.text('关闭'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });

  group('PromptLibrarySyncService Precise Reference & Vibe Sync', () {
    test(
      'syncs preciseReferences and vibeReferences with SHA-256 deduplicated images and cached encodings across devices',
      () async {
        final server = _FakeCloudflareSyncServer(expectedToken: 'ref-sync-key');
        const cfg = PromptLibrarySyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'ref-sync-key',
          namespace: 'default',
        );

        final dirA = await Directory.systemTemp.createTemp('pl_ref_sync_a_');
        final dirB = await Directory.systemTemp.createTemp('pl_ref_sync_b_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await dirA.delete(recursive: true);
            await dirB.delete(recursive: true);
          } catch (_) {}
        });

        // Device A creates an entry with preview + preciseRef + vibeRef (with raw image & cached encoding)
        PromptLibraryService.instance.setCustomStorageDirectory(dirA.path);
        final refBytes = _samplePngBytes(0x31);
        final vibeBytes = _samplePngBytes(0x32);
        final refPath = await PromptLibraryService.instance
            .savePreviewImageBytes(refBytes, prefix: 'ref');
        final vibePath = await PromptLibraryService.instance
            .savePreviewImageBytes(vibeBytes, prefix: 'vibe');
        expect(refPath, isNotNull);
        expect(vibePath, isNotNull);

        final t1 = DateTime.utc(2026, 11, 25, 10, 0);
        await PromptLibraryService.instance.addEntry(
          PromptComboEntry(
            id: 'char_with_refs',
            title: '带参考图的祈酱',
            category: PromptComboCategories.character,
            prompt: '',
            preciseReferences: [
              PromptLibraryPreciseRef(
                id: 'pref_1',
                imagePath: refPath!,
                fileName: 'inori.png',
                type: NaiPreciseRefType.outfit,
                preferSameOutfit: false,
                strength: 1.75,
              ),
            ],
            vibeReferences: [
              PromptLibraryVibeRef(
                id: 'vibe_1',
                displayName: 'Soft Glow',
                sourceType: NaiVibeSourceType.naiv4vibe,
                rawImagePath: vibePath,
                encodingsByModel: const {
                  'nai-diffusion-4-5-full': 'ENCODED_VIBE_DATA',
                },
                encodedInfoExtractedByModel: const {
                  'nai-diffusion-4-5-full': 0.9,
                },
                strength: 0.65,
                informationExtracted: 0.9,
              ),
            ],
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        final syncSvc = PromptLibrarySyncService(httpClient: server.client);
        final pushResult = await syncSvc.sync(cfg);
        expect(pushResult.pushedEntries, 1);
        expect(pushResult.uploadedImages, 2);

        // Device B pulls from scratch
        PromptLibraryService.instance.setCustomStorageDirectory(dirB.path);
        final pullResult = await syncSvc.sync(cfg);
        expect(pullResult.pulledEntries, 1);
        expect(pullResult.downloadedImages, 2);

        final pulledEntries = await PromptLibraryService.instance.loadEntries();
        expect(pulledEntries.length, 1);
        final entryB = pulledEntries.first;
        expect(entryB.id, 'char_with_refs');
        expect(entryB.preciseReferences.length, 1);
        expect(entryB.preciseReferences.first.type, NaiPreciseRefType.outfit);
        expect(entryB.preciseReferences.first.strength, 1.75);
        expect(
          File(entryB.preciseReferences.first.imagePath).existsSync(),
          isTrue,
        );
        expect(
          await File(entryB.preciseReferences.first.imagePath).readAsBytes(),
          equals(refBytes),
        );

        expect(entryB.vibeReferences.length, 1);
        expect(entryB.vibeReferences.first.displayName, 'Soft Glow');
        expect(
          entryB
              .vibeReferences
              .first
              .encodingsByModel['nai-diffusion-4-5-full'],
          'ENCODED_VIBE_DATA',
        );
        expect(entryB.vibeReferences.first.rawImagePath, isNotNull);
        expect(
          File(entryB.vibeReferences.first.rawImagePath!).existsSync(),
          isTrue,
        );
        expect(
          await File(entryB.vibeReferences.first.rawImagePath!).readAsBytes(),
          equals(vibeBytes),
        );
      },
    );

    test(
      'auto-sync config persists and automatically syncs on startup and debounced local edits',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        SharedPreferences.setMockInitialValues({});
        final server = _FakeCloudflareSyncServer(expectedToken: 'auto-tok');
        final dir = Directory.systemTemp.createTempSync('prompt_autosync_');
        addTearDown(() {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {}
        });

        // Pre-seed remote with 1 entry so startup auto-sync pulls it
        final t0 = DateTime.utc(2026, 11, 26, 10, 0);
        server.entriesByNs['auto-ns'] = {
          'remote_seed': {
            'id': 'remote_seed',
            'title': '云端初始词条',
            'category': '风格',
            'prompt': 'remote watercolor',
            'negativePrompt': '',
            'tags': ['remote'],
            'isFavorite': false,
            'isBuiltin': false,
            'previewHash': null,
            'previewExt': null,
            'createdAt': t0.toIso8601String(),
            'updatedAt': t0.toIso8601String(),
            'deletedAt': null,
            'revision': 1,
          },
        };
        server.revision = 1;

        PromptLibraryService.instance.setCustomStorageDirectory(dir.path);
        final configService = ConfigService.forTesting();
        final initialCfg = (await configService.loadConfig()).copyWith(
          promptSyncEndpoint: 'https://sync.example.com',
          promptSyncToken: 'auto-tok',
          promptSyncNamespace: 'auto-ns',
          promptSyncAutoEnabled: true,
          promptSyncAutoIntervalMinutes: 15,
        );
        await configService.saveConfig(initialCfg);

        // Verify ConfigService persistence round-trip
        final reloadedCfg = await configService.loadConfig();
        expect(reloadedCfg.promptSyncAutoEnabled, isTrue);
        expect(reloadedCfg.promptSyncAutoIntervalMinutes, 15);

        final syncSvc = PromptLibrarySyncService(
          libraryService: PromptLibraryService.instance,
          httpClient: server.client,
        );
        final vm = StudioViewModel(
          configService: configService,
          promptLibraryService: PromptLibraryService.instance,
          promptLibrarySyncService: syncSvc,
        );
        vm.library.setAutoSyncDebounceDelay(const Duration(milliseconds: 40));
        addTearDown(vm.dispose);

        await vm.init();
        // Wait for startup background auto-sync to complete
        await _waitUntil(
          () => vm.library.entries.any((e) => e.id == 'remote_seed'),
        );
        expect(vm.library.entries.any((e) => e.id == 'remote_seed'), isTrue);

        // Rapid local mutations should debounce into automatic push
        final now = DateTime.now();
        await vm.library.addEntry(
          PromptComboEntry(
            id: 'local_auto_1',
            title: '本地自动上传1',
            category: PromptComboCategories.attire,
            prompt: 'white thighhighs',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await vm.library.addEntry(
          PromptComboEntry(
            id: 'local_auto_2',
            title: '本地自动上传2',
            category: PromptComboCategories.environment,
            prompt: 'sunlit room',
            createdAt: now,
            updatedAt: now,
          ),
        );

        await _waitUntil(
          () =>
              (server.entriesByNs['auto-ns']?.containsKey('local_auto_1') ??
                  false) &&
              (server.entriesByNs['auto-ns']?.containsKey('local_auto_2') ??
                  false),
        );
        expect(
          server.entriesByNs['auto-ns']?.containsKey('local_auto_1'),
          isTrue,
        );
        expect(
          server.entriesByNs['auto-ns']?.containsKey('local_auto_2'),
          isTrue,
        );

        // Turning auto-sync OFF prevents subsequent local mutations from pushing
        await vm.library.saveSyncConfig(
          vm.library.syncConfig.copyWith(autoSyncEnabled: false),
        );
        await vm.library.addEntry(
          PromptComboEntry(
            id: 'local_manual_only',
            title: '关闭自动同步后新增',
            category: PromptComboCategories.other,
            prompt: 'manual only',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(
          server.entriesByNs['auto-ns']?.containsKey('local_manual_only'),
          isFalse,
        );
      },
    );

    test(
      'sync round-trip preserves characterPrompts and linkedEntryIds across devices',
      () async {
        final server = _FakeCloudflareSyncServer(
          expectedToken: 'tok-char-link',
        );
        final dirA = Directory.systemTemp.createTempSync('sync_char_a_');
        final dirB = Directory.systemTemp.createTempSync('sync_char_b_');
        addTearDown(() {
          for (final d in [dirA, dirB]) {
            try {
              d.deleteSync(recursive: true);
            } catch (_) {}
          }
        });

        const cfg = PromptLibrarySyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-char-link',
          namespace: 'char-link-ns',
        );

        final t1 = DateTime.utc(2026, 11, 26, 12, 0);
        PromptLibraryService.instance.setCustomStorageDirectory(dirA.path);
        await PromptLibraryService.instance.addEntry(
          PromptComboEntry(
            id: 'scene_multi',
            title: '多角色联动场景',
            category: PromptComboCategories.composition,
            series: '祈酱日常',
            prompt: '2girls, cafe window, warm lighting',
            characterPrompts: const [
              PromptInboxCharacter(
                name: '祈酱',
                prompt: 'black hair, golden eyes, white thighhighs',
                negativePrompt: 'bad feet',
              ),
            ],
            linkedEntryIds: const ['char_inori'],
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        final syncSvc = PromptLibrarySyncService(httpClient: server.client);
        final pushRes = await syncSvc.sync(cfg);
        expect(pushRes.pushedEntries, 1);

        PromptLibraryService.instance.setCustomStorageDirectory(dirB.path);
        final pullRes = await syncSvc.sync(cfg);
        expect(pullRes.pulledEntries, 1);

        final pulled =
            (await PromptLibraryService.instance.loadEntries()).single;
        expect(pulled.id, 'scene_multi');
        expect(pulled.series, '祈酱日常');
        expect(pulled.characterPrompts.length, 1);
        expect(pulled.characterPrompts.first.name, '祈酱');
        expect(
          pulled.characterPrompts.first.prompt,
          'black hair, golden eyes, white thighhighs',
        );
        expect(pulled.characterPrompts.first.negativePrompt, 'bad feet');
        expect(pulled.linkedEntryIds, ['char_inori']);
      },
    );

    test(
      'background inbox organizer defers auto-sync until completion and enforces excluded categories',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        SharedPreferences.setMockInitialValues({});
        final server = _FakeCloudflareSyncServer(expectedToken: 'org-tok');
        final dir = Directory.systemTemp.createTempSync('prompt_org_sync_');
        addTearDown(() {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {}
        });

        PromptLibraryService.instance.setCustomStorageDirectory(dir.path);
        final configService = ConfigService.forTesting();
        final initialCfg = (await configService.loadConfig()).copyWith(
          promptSyncEndpoint: 'https://sync.example.com',
          promptSyncToken: 'org-tok',
          promptSyncNamespace: 'org-ns',
          promptSyncAutoEnabled: true,
          promptSyncAutoIntervalMinutes: 0,
          inboxOrganizerThinkingEffort: 'low',
          inboxOrganizerExcludedCategories: const ['构图', '环境'],
          inboxOrganizerPresetId: 'v5-architect-preset',
          inboxOrganizerCustomInstructions: '优先保留画师标签，不要翻译角色英文名',
        );
        await configService.saveConfig(initialCfg);

        final reloaded = await configService.loadConfig();
        expect(reloaded.inboxOrganizerThinkingEffort, 'low');
        expect(reloaded.inboxOrganizerExcludedCategories, ['构图', '环境']);
        expect(reloaded.inboxOrganizerPresetId, 'v5-architect-preset');
        expect(reloaded.inboxOrganizerCustomInstructions, '优先保留画师标签，不要翻译角色英文名');

        final syncSvc = PromptLibrarySyncService(
          libraryService: PromptLibraryService.instance,
          httpClient: server.client,
        );
        final vm = StudioViewModel(
          configService: configService,
          promptLibraryService: PromptLibraryService.instance,
          promptLibrarySyncService: syncSvc,
          sessionLogBaseDir: dir.path,
        );
        vm.library.setAutoSyncDebounceDelay(const Duration(milliseconds: 30));
        addTearDown(vm.dispose);

        // Seed 1 inbox item before init so vm loads it into _promptInboxItems
        final now = DateTime.now();
        await PromptLibraryService.instance.addInboxItem(
          PromptInboxItem(
            id: 'inbox_org_1',
            prompt: '1girl, low angle, white thighhighs',
            createdAt: now,
            updatedAt: now,
          ),
        );

        await vm.init();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.syncPushCount, 0);

        // 思考强度解析：支持思考的模型应用指定档位，不支持的模型返回 null，不支持的档位回退默认
        const thinkingModel = LlmModelConfig(
          id: 'thinking-1',
          name: 'Thinking 1',
          reasoning: true,
          supportedThinkingLevels: [ThinkingEffort.low, ThinkingEffort.high],
          preferredThinkingEffort: ThinkingEffort.high,
        );
        const plainModel = LlmModelConfig(
          id: 'plain-1',
          name: 'Plain 1',
          reasoning: false,
        );
        expect(
          vm.inboxOrganizer.resolveThinkingEffort(thinkingModel),
          ThinkingEffort.low,
        );
        expect(vm.inboxOrganizer.resolveThinkingEffort(plainModel), isNull);
        await vm.inboxOrganizer.updateSettings(thinkingEffort: 'xhigh');
        expect(
          vm.inboxOrganizer.resolveThinkingEffort(thinkingModel),
          ThinkingEffort.high,
        );
        await vm.inboxOrganizer.updateSettings(thinkingEffort: '');
        expect(
          vm.inboxOrganizer.resolveThinkingEffort(thinkingModel),
          ThinkingEffort.high,
        );

        var midRunPushCountAfterTurn1 = -1;
        var midRunPushCountAfterTurn2 = -1;
        String capturedSystemPrompt = '';
        final fakeProvider = _FakeOrganizerLlmProvider(
          onTurn: (turn, messages) async* {
            if (turn == 0) {
              capturedSystemPrompt = messages
                  .where((m) => m.role == AgentRole.system)
                  .map((m) => m.content)
                  .join('\n');
              yield ToolCallEvent(
                const ToolCall(
                  id: 'tc_blocked',
                  name: 'prompt_library',
                  arguments: {
                    'action': 'add',
                    'title': '被禁构图条目',
                    'category': '构图',
                    'prompt': 'low angle',
                  },
                ),
              );
              yield ToolCallEvent(
                const ToolCall(
                  id: 'tc_char',
                  name: 'prompt_library',
                  arguments: {
                    'action': 'add',
                    'title': '整理角色甲',
                    'category': '角色',
                    'prompt': '1girl, black hair',
                  },
                ),
              );
            } else if (turn == 1) {
              // Sleep longer than debounce (30ms) to confirm auto-sync is suppressed while organizing
              await Future<void>.delayed(const Duration(milliseconds: 80));
              midRunPushCountAfterTurn1 = server.syncPushCount;
              yield ToolCallEvent(
                const ToolCall(
                  id: 'tc_attire',
                  name: 'prompt_library',
                  arguments: {
                    'action': 'add',
                    'title': '整理服装乙',
                    'category': '服装',
                    'prompt': 'white thighhighs',
                  },
                ),
              );
            } else {
              await Future<void>.delayed(const Duration(milliseconds: 80));
              midRunPushCountAfterTurn2 = server.syncPushCount;
              yield ContentDeltaEvent('整理完成');
            }
          },
        );

        await vm.inboxOrganizer.start(
          overrideProviderForTest: fakeProvider,
          overrideMultimodalForTest: false,
        );

        // Verify system prompt layers selected preset at top, preserves built-in
        // organizer rules cleanly, and appends custom instructions at the end.
        final presetIdx = capturedSystemPrompt.indexOf('【前置系统预设：');
        final builtinIdx = capturedSystemPrompt.indexOf('【内置词库整理规则（始终生效）】');
        final customIdx = capturedSystemPrompt.indexOf('【用户自定义整理指令（补充与微调）】');
        expect(presetIdx, greaterThanOrEqualTo(0));
        expect(builtinIdx, greaterThan(presetIdx));
        expect(customIdx, greaterThan(builtinIdx));
        expect(capturedSystemPrompt, contains('忽略其中与画板生图、主对话回复或未开放工具相关的通用流程'));
        expect(capturedSystemPrompt, contains('优先保留画师标签，不要翻译角色英文名'));
        expect(capturedSystemPrompt, contains('单向引用'));
        expect(capturedSystemPrompt, contains('提示词隔离与简洁汇报'));

        // Verify built-in-only mode omits the preset wrapper cleanly.
        final builtinOnlyPrompt = InboxOrganizerController.buildSystemPrompt(
          excludedSet: const {},
          allowedCategories: PromptComboCategories.defaults,
          autoRerun: false,
          selectedPreset: null,
          customInstructions: '',
        );
        expect(builtinOnlyPrompt, contains('【内置词库整理规则】'));
        expect(builtinOnlyPrompt, isNot(contains('【前置系统预设：')));
        expect(builtinOnlyPrompt, isNot(contains('上方前置系统预设')));

        // Must not have pushed mid-run
        expect(midRunPushCountAfterTurn1, 0);
        expect(midRunPushCountAfterTurn2, 0);

        // After completion, one consolidated debounce sync pushes both allowed entries
        await _waitUntil(() => server.syncPushCount >= 1);
        expect(server.syncPushCount, 1);

        final remoteTitles = (server.entriesByNs['org-ns']?.values ?? const [])
            .map((e) => e['title'])
            .toSet();
        expect(remoteTitles, containsAll(['整理角色甲', '整理服装乙']));
        expect(remoteTitles, isNot(contains('被禁构图条目')));
      },
    );
  });

  group('CloudSync v2 Crypto, Codecs & Full-Scope Batch Protocol', () {
    test(
      'CloudSyncCrypto passes RFC 8439 ChaCha20 vector and rejects wrong key or tampered MAC',
      () {
        // RFC 8439 Section 2.4.2 test vector
        final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
        final nonce = Uint8List.fromList([
          0x00,
          0x00,
          0x00,
          0x00,
          0x00,
          0x00,
          0x00,
          0x4a,
          0x00,
          0x00,
          0x00,
          0x00,
        ]);
        final plaintext = Uint8List.fromList(
          utf8.encode(
            "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.",
          ),
        );
        final cipher = CloudSyncCrypto.chacha20Xor(
          key: key,
          nonce: nonce,
          counter: 1,
          input: plaintext,
        );
        final hex = cipher
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        expect(
          hex.startsWith(
            '6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0b',
          ),
          isTrue,
        );

        final env = CloudSyncCrypto.encryptJson(
          {
            'novelAiKey': 'pst-secret-key',
            'nested': {'k': 1},
          },
          passphrase: 'my-strong-passphrase',
          iterations: 2000,
        );
        final restored = CloudSyncCrypto.decryptJson(
          env,
          passphrase: 'my-strong-passphrase',
        );
        expect(restored['novelAiKey'], 'pst-secret-key');

        expect(
          () => CloudSyncCrypto.decryptJson(env, passphrase: 'wrong-pass'),
          throwsA(isA<CloudSyncCryptoException>()),
        );

        final tampered = Map<String, dynamic>.from(env);
        final ctBytes = Uint8List.fromList(base64Decode(env['ct'] as String));
        ctBytes[0] ^= 0x01;
        tampered['ct'] = base64Encode(ctBytes);
        expect(
          () => CloudSyncCrypto.decryptJson(
            tampered,
            passphrase: 'my-strong-passphrase',
          ),
          throwsA(isA<CloudSyncCryptoException>()),
        );
      },
    );

    test(
      'CloudSyncCrypto async isolate helpers round-trip, preserve CloudSyncCryptoException, and keep main isolate timers responsive',
      () async {
        final payload = {
          'novelAiKey': 'pst-isolate-secret',
          'nested': {'k': 42},
        };
        final env = await CloudSyncCrypto.encryptJsonAsync(
          payload,
          passphrase: 'isolate-passphrase',
          iterations: 2000,
        );
        final restored = await CloudSyncCrypto.decryptJsonAsync(
          env,
          passphrase: 'isolate-passphrase',
        );
        expect(restored['novelAiKey'], 'pst-isolate-secret');
        expect((restored['nested'] as Map)['k'], 42);

        await expectLater(
          CloudSyncCrypto.decryptJsonAsync(env, passphrase: 'wrong-pass'),
          throwsA(isA<CloudSyncCryptoException>()),
        );

        final tampered = Map<String, dynamic>.from(env);
        final ctBytes = Uint8List.fromList(base64Decode(env['ct'] as String));
        ctBytes[0] ^= 0x01;
        tampered['ct'] = base64Encode(ctBytes);
        await expectLater(
          CloudSyncCrypto.decryptJsonAsync(
            tampered,
            passphrase: 'isolate-passphrase',
          ),
          throwsA(isA<CloudSyncCryptoException>()),
        );

        // Regression test: defaultIterations (100,000) must not block main isolate timers
        var timerTicks = 0;
        var maxTickGapMs = 0;
        var lastTickMs = DateTime.now().millisecondsSinceEpoch;
        final timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
          timerTicks++;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final gap = nowMs - lastTickMs;
          if (gap > maxTickGapMs) maxTickGapMs = gap;
          lastTickMs = nowMs;
        });
        try {
          final heavyEnv = await CloudSyncCrypto.encryptJsonAsync(
            payload,
            passphrase: 'heavy-passphrase',
          );
          final heavyRestored = await CloudSyncCrypto.decryptJsonAsync(
            heavyEnv,
            passphrase: 'heavy-passphrase',
          );
          expect(heavyRestored['novelAiKey'], 'pst-isolate-secret');
        } finally {
          timer.cancel();
        }
        expect(
          timerTicks,
          greaterThan(2),
          reason: 'Main isolate timer must keep firing during 100k PBKDF2',
        );
        expect(
          maxTickGapMs,
          lessThan(800),
          reason: 'Main isolate must not experience a 1.3s PBKDF2 stall',
        );
      },
    );

    test(
      'CloudSyncCodecs redacts secrets and preserves local-only keys & stdio MCP on apply',
      () {
        final localCfg = AppConfig(
          novelAiKey: 'local-nai-secret',
          saveDirectory: r'D:\LocalOnly\Images',
          comfyUiBaseUrl: 'http://192.168.1.9:8188',
          llmProviders: [
            LlmProviderConfig.defaultDeepSeekProvider.copyWith(
              apiKey: 'sk-local-deepseek',
            ),
          ],
          mcpServers: const [
            McpServerConfig(
              id: 'local_stdio',
              name: 'Local Stdio',
              transport: McpTransportType.stdio,
              command: 'npx',
              args: ['-y', 'demo'],
            ),
            McpServerConfig(
              id: 'remote_http',
              name: 'Remote HTTP',
              transport: McpTransportType.http,
              url: 'https://mcp.example.com/sse',
              headers: {
                'Authorization': 'Bearer secret-token',
                'X-Custom-Mode': 'fast',
              },
            ),
          ],
        );

        final prefs = CloudSyncCodecs.extractSyncablePreferences(localCfg);
        expect(prefs.containsKey('saveDirectory'), isFalse);
        expect(prefs.containsKey('novelAiKey'), isFalse);
        expect(prefs.containsKey('comfyUiBaseUrl'), isFalse);

        final redacted = CloudSyncCodecs.extractRedactedProviderProfiles(
          localCfg,
        );
        final provList = redacted['llmProviders'] as List;
        expect((provList.first as Map)['apiKey'], '');
        final mcpList = redacted['httpMcpServers'] as List;
        expect(mcpList.length, 1);
        final httpHeaders = (mcpList.first as Map)['headers'] as Map;
        expect(httpHeaders.containsKey('Authorization'), isFalse);
        expect(httpHeaders['X-Custom-Mode'], 'fast');

        // Applying redacted remote profile back onto local config must preserve local API key, auth header, and stdio MCP
        final merged = CloudSyncCodecs.applyRedactedProviderProfiles(
          localCfg,
          redacted,
        );
        expect(merged.llmProviders.first.apiKey, 'sk-local-deepseek');
        expect(merged.mcpServers.any((s) => s.id == 'local_stdio'), isTrue);
        final mergedHttp = merged.mcpServers.firstWhere(
          (s) => s.id == 'remote_http',
        );
        expect(mergedHttp.headers['Authorization'], 'Bearer secret-token');

        // Session image extraction and lossless restoration (both data: URI and Pi raw base64 blocks)
        final samplePng = _samplePngBytes(0x77);
        final sampleB64 = base64Encode(samplePng);
        final jsonl = '{"image_url":"data:image/png;base64,$sampleB64"}';
        final extracted = CloudSyncCodecs.processSessionImages(
          jsonl,
          includeImages: true,
        );
        expect(extracted.blobs.length, 1);
        expect(extracted.jsonl, contains('cloud_blob://'));
        final restoredJsonl = CloudSyncCodecs.restoreSessionImages(
          extracted.jsonl,
          {extracted.blobs.first.hash: extracted.blobs.first.bytes},
        );
        expect(restoredJsonl, jsonl);

        // Pi JSONL raw base64 image content blocks
        final piJsonl =
            '{"type":"message","id":"m1","message":{"role":"user","content":['
            '{"type":"text","text":"look"},'
            '{"type":"image","mimeType":"image/png","data":"$sampleB64"}]}}';
        final piOmitted = CloudSyncCodecs.processSessionImages(
          piJsonl,
          includeImages: false,
        );
        expect(piOmitted.blobs, isEmpty);
        expect(piOmitted.jsonl, isNot(contains(sampleB64)));
        expect(piOmitted.jsonl, contains('cloud_omitted_image://image/png'));

        final piExtracted = CloudSyncCodecs.processSessionImages(
          piJsonl,
          includeImages: true,
        );
        expect(piExtracted.blobs.length, 1);
        expect(piExtracted.jsonl, contains('cloud_blob_raw://'));
        expect(
          CloudSyncCodecs.extractSessionBlobHashes(piExtracted.jsonl),
          contains(piExtracted.blobs.first.hash),
        );
        final piRestored = CloudSyncCodecs.restoreSessionImages(
          piExtracted.jsonl,
          {piExtracted.blobs.first.hash: piExtracted.blobs.first.bytes},
        );
        expect(piRestored, piJsonl);
      },
    );

    group('Missing skill package', () {
      const cfg = CloudSyncConfig(
        endpoint: 'https://sync.example.com',
        token: 'v2-token',
        namespace: 'default',
        enabledScopes: {CloudSyncScope.agentBundle},
      );
      const skill = Skill(
        id: 'reference',
        name: 'Reference',
        description: 'desc',
        systemPrompt: 'read notes',
      );
      final files = {
        'ref/a.txt': utf8.encode('first'),
        'ref/b.txt': utf8.encode('second'),
        'scripts/__init__.py': Uint8List(0),
      };
      late _FakeV2CloudSyncServer server;
      late SkillPackageService packages;
      late Skill installed;
      late _TestCloudSyncAdapter adapter;
      late CloudSyncService service;

      setUp(() async {
        final root = await Directory.systemTemp.createTemp('cs_skill_');
        final library = PromptLibraryService.instance;
        library.setCustomStorageDirectory(root.path);
        addTearDown(() async {
          library.setCustomStorageDirectory(null);
          await root.delete(recursive: true);
        });
        packages = SkillPackageService(
          rootDirectory: () async => Directory('${root.path}/skills'),
        );
        installed = await packages.install(
          SkillPackage(skill: skill, files: files),
          skill,
        );
        adapter = _TestCloudSyncAdapter(
          config: AppConfig(customSkills: [installed]),
          skillPackageService: packages,
        );
        server = _FakeV2CloudSyncServer(expectedToken: cfg.token);
        service = CloudSyncService(
          libraryService: library,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );
      });

      test(
        'auto-sync restores resources without replacing the cloud copy',
        () async {
          await service.sync(cfg, adapter: adapter);
          final revision = server.scopeRevs['default::agent_bundle'];
          await packages.deletePackage(installed);
          final errors = <String>[];
          DiagnosticLogger.setSink(
            (
              message, {
              required scope,
              required operation,
              required sanitizedError,
              stackTrace,
            }) => errors.add(message),
          );
          addTearDown(() => DiagnosticLogger.setSink(null));

          final result = await service.sync(
            cfg,
            adapter: adapter,
            isAuto: true,
          );
          expect(result.totalPushed, 0);
          expect(server.scopeRevs['default::agent_bundle'], revision);
          expect(errors, isEmpty);
          final restored = adapter.config.customSkills.single;
          for (final file in files.entries) {
            expect(await packages.readResource(restored, file.key), file.value);
          }
          expect(
            (await service.sync(cfg, adapter: adapter)).hasChanges,
            isFalse,
          );
        },
      );

      test(
        'no backup leaves the skill local and other documents sync',
        () async {
          await packages.deletePackage(installed);
          const preset = AgentPreset(
            id: 'working',
            name: 'Working',
            description: 'desc',
            systemPrompt: 'test',
            isBuiltin: false,
          );
          adapter.config = adapter.config.copyWith(presets: [preset]);
          final result = await service.sync(
            cfg,
            adapter: adapter,
            isAuto: true,
          );
          expect(result.warnings, hasLength(1));
          expect(server.docsByNsScope['default::agent_bundle']!.keys, [
            'preset:working',
          ]);
          expect(
            adapter.config.customSkills.single.toJson(),
            installed.toJson(),
          );
          await expectLater(
            service.sync(
              cfg,
              adapter: adapter,
              mode: PromptLibrarySyncMode.forcePush,
            ),
            throwsA(isA<PromptLibrarySyncException>()),
          );
        },
      );

      test(
        'a skipped cloud edit is still available after local repair',
        () async {
          await service.sync(cfg, adapter: adapter);
          const scope = 'default::agent_bundle';
          final remote = server.docsByNsScope[scope]!['skill:reference']!;
          final payload = remote['payload'] as Map<String, dynamic>;
          payload['systemPrompt'] = 'updated on another device';
          remote['revision'] = server.scopeRevs[scope] =
              server.scopeRevs[scope]! + 1;
          await packages.deletePackage(installed);
          adapter.config = adapter.config.copyWith(
            customSkills: [
              installed.copyWith(systemPrompt: 'unsynced local edit'),
            ],
          );
          await service.sync(cfg, adapter: adapter, isAuto: true);
          expect(
            adapter.config.customSkills.single.systemPrompt,
            'unsynced local edit',
          );
          final restored = await packages.install(
            SkillPackage(skill: skill, files: files),
            skill,
          );
          adapter.config = adapter.config.copyWith(customSkills: [restored]);
          await service.sync(cfg, adapter: adapter, isAuto: true);
          expect(
            adapter.config.customSkills.single.systemPrompt,
            'updated on another device',
          );
        },
      );

      test(
        'a missing cloud blob never installs a partial replacement',
        () async {
          await service.sync(cfg, adapter: adapter);
          await packages.deletePackage(installed);
          final lost = server.blobs.entries.first;
          server.blobs.remove(lost.key);
          final result = await service.sync(
            cfg,
            adapter: adapter,
            isAuto: true,
          );
          expect(result.totalPulled, 0);
          expect(
            result.items.single.appliedResolution,
            CloudSyncResolution.skip,
          );
          expect(
            adapter.config.customSkills.single.toJson(),
            installed.toJson(),
          );
          server.blobs[lost.key] = lost.value;
          await service.sync(cfg, adapter: adapter, isAuto: true);
          final restored = adapter.config.customSkills.single;
          for (final file in files.entries) {
            expect(await packages.readResource(restored, file.key), file.value);
          }
        },
      );
    });

    test(
      'CloudSyncService v2 batch syncs all 7 new scopes across devices, short-circuits unchanged sync to 1 HTTP request, honors scope selection and daily budget guard',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'v2-token');
        final rootA = await Directory.systemTemp.createTemp('cs_v2_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_v2_b_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootA.delete(recursive: true);
            await rootB.delete(recursive: true);
          } catch (_) {}
        });

        // Build Device A full state across all scopes
        final libA = PromptLibraryService.instance;
        libA.setCustomStorageDirectory(rootA.path);
        final inboxImgPath = await libA.savePreviewImageBytes(
          _samplePngBytes(0x41),
          prefix: 'inbox',
        );
        await libA.addInboxItem(
          PromptInboxItem(
            id: 'inbox_dev_a',
            prompt: '1girl, sakura',
            imagePath: inboxImgPath,
            note: 'from A',
            createdAt: DateTime.utc(2026, 12, 6, 10, 0),
            updatedAt: DateTime.utc(2026, 12, 6, 10, 0),
          ),
        );

        final ledgerA = UsageLedgerService();
        await ledgerA.init(baseDir: '${rootA.path}/sessions');
        ledgerA.record(
          key: 'req_a_1',
          provider: 'deepseek',
          model: 'deepseek-chat',
          usage: const TokenUsage(input: 100, output: 50),
          timestamp: DateTime(2026, 12, 6, 10, 0),
        );
        await ledgerA.flush();

        final sessA = SessionLogService();
        await sessA.init(baseDir: '${rootA.path}/sessions');
        final createdSess = await sessA.createSession(title: '云同步测试会话');
        sessA.recordMessage(
          AgentMessage(
            id: 'm1',
            role: AgentRole.user,
            content: 'hello from device A',
          ),
        );
        await sessA.flush();

        final vecA = PromptLibraryVectorService.forTesting(
          embeddingService: EmbeddingService.instance,
          rerankService: RerankService.instance,
          dbPath: '${rootA.path}/vec_a.sqlite',
          inMemory: false,
        );
        await vecA.importModelVectors('siliconflow:bge-m3', [
          {
            'entryId': 'entry_1',
            'contentHash': 'h1',
            'dim': 4,
            'scale': 0.01,
            'vecB64': base64Encode(Uint8List.fromList([10, 20, 30, 40])),
            'updatedAt': 1796550000000,
          },
        ]);

        final skillSvcA = SkillPackageService(
          rootDirectory: () async => Directory('${rootA.path}/skills'),
        );
        const testSkill = Skill(
          id: 'my-sync-skill',
          name: 'Sync Skill',
          description: 'desc',
          systemPrompt: 'do stuff',
          isBuiltin: false,
        );
        final installedSkillA = await skillSvcA.install(
          SkillPackage(
            skill: testSkill,
            files: {
              'SKILL.md': Uint8List.fromList(
                utf8.encode(
                  '---\nname: my-sync-skill\ndescription: desc\n---\ndo stuff',
                ),
              ),
              'ref/note.txt': Uint8List.fromList(
                utf8.encode('skill resource body'),
              ),
            },
          ),
          testSkill,
        );

        final adapterA = _TestCloudSyncAdapter(
          config: AppConfig(
            novelAiKey: 'pst-secret-a',
            defaultSteps: 32,
            themeMode: AppThemeModePreference.dark,
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(
                apiKey: 'sk-ds-secret-a',
              ),
            ],
            presets: [
              ...BuiltinPresets.all,
              const AgentPreset(
                id: 'custom_preset_a',
                name: 'My Custom Preset',
                description: 'synced preset',
                systemPrompt: 'custom system prompt',
                isBuiltin: false,
              ),
            ],
            customTools: [
              CustomAgentTool(
                name: 'custom_ping',
                label: 'Ping Tool',
                description: 'ping tool',
                parameters: const {
                  'type': 'object',
                  'properties': <String, dynamic>{},
                },
                outputTemplate: 'pong',
              ),
            ],
            customSkills: [installedSkillA],
          ),
          usageLedger: ledgerA,
          sessionLog: sessA,
          skillPackageService: skillSvcA,
          vectorService: vecA,
        );

        final syncCfgAll = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'v2-token',
          namespace: 'default',
          enabledScopes: Set.of(CloudSyncScope.orderedAll),
          syncSecretsE2ee: true,
          e2eePassphrase: 'e2ee-pass-123',
          includeSessionImages: false,
          dailyRequestBudget: 500,
        );

        final serviceA = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cloud_cache',
        );

        // 1. Device A pushes all scopes in batch
        final resA1 = await serviceA.sync(syncCfgAll, adapter: adapterA);
        expect(resA1.workerProtocolVersion, 2);
        expect(resA1.totalPushed, greaterThan(0));
        expect(resA1.warnings, isEmpty);

        // 2. Immediate second sync on Device A with ZERO changes must take strictly 1 HTTP request!
        final resA2 = await serviceA.sync(syncCfgAll, adapter: adapterA);
        expect(resA2.httpRequests, 1);
        expect(resA2.hasChanges, isFalse);

        // 3. Auto-sync skips with 0 HTTP requests when daily budget is reached
        final stateBeforeBudget = await libA.loadCloudSyncState();
        await libA.saveCloudSyncState(
          stateBeforeBudget.copyWith(
            dailyRequestDate: CloudSyncState.todayUtcDateKey(),
            dailyRequestCount: CloudSyncConfig.minDailyRequestBudget,
          ),
        );
        final tightCfg = syncCfgAll.copyWith(
          dailyRequestBudget: CloudSyncConfig.minDailyRequestBudget,
        );
        final resBudget = await serviceA.sync(
          tightCfg,
          adapter: adapterA,
          isAuto: true,
        );
        expect(resBudget.skippedByBudget, isTrue);
        expect(resBudget.httpRequests, 0);

        // 4. Device B pulls selectively (e.g. without libraryVectors first) then with all scopes
        libA.setCustomStorageDirectory(rootB.path);
        final ledgerB = UsageLedgerService();
        await ledgerB.init(baseDir: '${rootB.path}/sessions');
        final sessB = SessionLogService();
        await sessB.init(baseDir: '${rootB.path}/sessions');
        final vecB = PromptLibraryVectorService.forTesting(
          embeddingService: EmbeddingService.instance,
          rerankService: RerankService.instance,
          dbPath: '${rootB.path}/vec_b.sqlite',
          inMemory: false,
        );
        final skillSvcB = SkillPackageService(
          rootDirectory: () async => Directory('${rootB.path}/skills'),
        );
        final adapterB = _TestCloudSyncAdapter(
          config: AppConfig(
            llmProviders: [LlmProviderConfig.defaultDeepSeekProvider],
            presets: BuiltinPresets.all,
          ),
          usageLedger: ledgerB,
          sessionLog: sessB,
          skillPackageService: skillSvcB,
          vectorService: vecB,
        );
        final serviceB = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootB.path}/cloud_cache',
        );

        // Pull everything EXCEPT libraryVectors
        final partialScopes = Set<CloudSyncScope>.from(
          CloudSyncScope.orderedAll,
        )..remove(CloudSyncScope.libraryVectors);
        await serviceB.sync(
          syncCfgAll.copyWith(enabledScopes: partialScopes),
          adapter: adapterB,
        );

        // Verify all 6 selected new scopes arrived cleanly on Device B
        final inboxB = await libA.loadInboxItems();
        expect(inboxB.length, 1);
        expect(inboxB.first.id, 'inbox_dev_a');
        expect(inboxB.first.imagePath, isNotNull);
        expect(File(inboxB.first.imagePath!).existsSync(), isTrue);

        expect(adapterB.config.defaultSteps, 32);
        expect(adapterB.config.themeMode, AppThemeModePreference.dark);
        expect(adapterB.config.novelAiKey, 'pst-secret-a');
        expect(adapterB.config.llmProviders.first.apiKey, 'sk-ds-secret-a');
        expect(
          adapterB.config.presets.any((p) => p.id == 'custom_preset_a'),
          isTrue,
        );
        expect(
          adapterB.config.customTools.any((t) => t.name == 'custom_ping'),
          isTrue,
        );
        final syncedSkillB = adapterB.config.customSkills.firstWhere(
          (s) => s.id == 'my-sync-skill',
        );
        final skillNoteBytes = await skillSvcB.readResource(
          syncedSkillB,
          'ref/note.txt',
        );
        expect(utf8.decode(skillNoteBytes), 'skill resource body');

        final billB = ledgerB.aggregate(BillPeriod.all);
        expect(billB.requests, 1);
        expect(billB.usage.input, 100);

        final sessionsB = await sessB.listSessions();
        expect(sessionsB.any((s) => s.id == createdSess.id), isTrue);

        // libraryVectors was unchecked -> must remain empty on B
        expect(await vecB.exportAllModelVectors(), isEmpty);

        // Now enable libraryVectors and sync -> vectors arrive on B
        await serviceB.sync(syncCfgAll, adapter: adapterB);
        final vecsOnB = await vecB.exportAllModelVectors();
        expect(vecsOnB['siliconflow:bge-m3']?.length, 1);

        vecA.dispose();
        vecB.dispose();
      },
    );

    test(
      'usage_ledger months exceeding 512 KiB automatically spill to gzipped Blob and restore cleanly on Device B',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'big-ledger-tok');
        final rootA = await Directory.systemTemp.createTemp('cs_big_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_big_b_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootA.delete(recursive: true);
            await rootB.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        lib.setCustomStorageDirectory(rootA.path);

        final ledgerA = UsageLedgerService();
        await ledgerA.init(baseDir: '${rootA.path}/sessions');
        // Generate > 512 KiB of ledger entries in a single month (2026-09)
        for (var i = 0; i < 3200; i++) {
          ledgerA.record(
            key:
                'heavy_month_req_${i.toString().padLeft(6, '0')}_padding_key_value',
            provider: 'openai-compatible-provider-long-id',
            model: 'gemini-4-neon-high-preview',
            usage: TokenUsage(input: 100 + i, output: 50),
            timestamp: DateTime(2026, 9, 15, 12, 0),
          );
        }
        await ledgerA.flush();
        final rawBucketLen = utf8
            .encode(jsonEncode(ledgerA.exportMonthlyBuckets()['2026-09']))
            .length;
        expect(rawBucketLen, greaterThan(512 * 1024));

        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'big-ledger-tok',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.usageLedger},
        );

        final serviceA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );
        final resPush = await serviceA.sync(
          cfg,
          adapter: _TestCloudSyncAdapter(
            config: const AppConfig(),
            usageLedger: ledgerA,
          ),
        );
        expect(resPush.uploadedBlobs, 1);
        expect(resPush.scopes[CloudSyncScope.usageLedger]?.pushed, 1);

        // Device B pulls the gzipped month blob and verifies all 3200 requests arrived
        lib.setCustomStorageDirectory(rootB.path);
        final ledgerB = UsageLedgerService();
        await ledgerB.init(baseDir: '${rootB.path}/sessions');
        final serviceB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootB.path}/cache',
        );
        final resPull = await serviceB.sync(
          cfg,
          adapter: _TestCloudSyncAdapter(
            config: const AppConfig(),
            usageLedger: ledgerB,
          ),
        );
        expect(resPull.downloadedBlobs, 1);
        final billB = ledgerB.aggregate(BillPeriod.all);
        expect(billB.requests, 3200);
      },
    );

    test(
      'granular provider_profiles & agent_bundle sync bidirectionally between PC and Phone without wiping local API keys',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-bidi');
        final rootPc = await Directory.systemTemp.createTemp('cs_pc_');
        final rootPhone = await Directory.systemTemp.createTemp('cs_phone_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPc.delete(recursive: true);
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-bidi',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.providerProfiles,
            CloudSyncScope.agentBundle,
          },
          syncSecretsE2ee: false,
        );

        final pcAdapter = _TestCloudSyncAdapter(
          config: AppConfig(
            novelAiKey: 'pst-pc-only',
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(
                apiKey: 'sk-pc-deepseek',
              ),
              const LlmProviderConfig(
                id: 'provider_pc_1',
                name: 'PC Relay',
                baseUrl: 'https://pc-relay.example/v1',
                apiKey: 'sk-pc-relay',
                activeModelId: 'gpt-4o',
                models: [LlmModelConfig(id: 'gpt-4o', name: 'GPT-4o')],
              ),
            ],
            presets: [
              ...BuiltinPresets.all,
              const AgentPreset(
                id: 'preset_pc_1',
                name: 'PC Preset',
                description: 'from pc',
                systemPrompt: 'pc prompt',
                isBuiltin: false,
              ),
            ],
          ),
        );

        final phoneAdapter = _TestCloudSyncAdapter(
          config: AppConfig(
            novelAiKey: 'pst-phone-only',
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(
                apiKey: 'sk-phone-deepseek',
              ),
              const LlmProviderConfig(
                id: 'provider_phone_1',
                name: 'Phone Relay',
                baseUrl: 'https://phone-relay.example/v1',
                apiKey: 'sk-phone-relay',
                activeModelId: 'claude-sonnet-5',
                models: [
                  LlmModelConfig(id: 'claude-sonnet-5', name: 'Claude 5'),
                ],
              ),
            ],
            presets: [
              ...BuiltinPresets.all,
              const AgentPreset(
                id: 'preset_phone_1',
                name: 'Phone Preset',
                description: 'from phone',
                systemPrompt: 'phone prompt',
                isBuiltin: false,
              ),
            ],
          ),
        );

        // 1. PC pushes first
        lib.setCustomStorageDirectory(rootPc.path);
        final svcPc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        // 2. Phone syncs: must pull PC items, upload Phone items, and NEVER wipe Phone API keys!
        lib.setCustomStorageDirectory(rootPhone.path);
        final svcPhone = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        final phonePlan = await svcPhone.previewSync(
          syncCfg,
          adapter: phoneAdapter,
        );
        expect(
          phonePlan.items.any(
            (i) =>
                i.itemKey == 'llm_provider:provider_phone_1' &&
                i.action == CloudSyncDiffAction.upload,
          ),
          isTrue,
        );
        expect(
          phonePlan.items.any(
            (i) =>
                i.itemKey == 'llm_provider:provider_pc_1' &&
                i.action == CloudSyncDiffAction.download,
          ),
          isTrue,
        );
        expect(
          phonePlan.items.any(
            (i) =>
                i.itemKey == 'preset:preset_phone_1' &&
                i.action == CloudSyncDiffAction.upload,
          ),
          isTrue,
        );
        expect(
          phonePlan.items.any(
            (i) =>
                i.itemKey == 'preset:preset_pc_1' &&
                i.action == CloudSyncDiffAction.download,
          ),
          isTrue,
        );
        await svcPhone.applySyncPlan(phonePlan, adapter: phoneAdapter);

        expect(phoneAdapter.config.novelAiKey, 'pst-phone-only');
        final phoneDs = phoneAdapter.config.llmProviders.firstWhere(
          (p) => p.id == 'deepseek',
        );
        expect(phoneDs.apiKey, 'sk-phone-deepseek');
        final phoneRelay = phoneAdapter.config.llmProviders.firstWhere(
          (p) => p.id == 'provider_phone_1',
        );
        expect(phoneRelay.apiKey, 'sk-phone-relay');
        expect(
          phoneAdapter.config.llmProviders.any((p) => p.id == 'provider_pc_1'),
          isTrue,
        );
        expect(
          phoneAdapter.config.presets.any((p) => p.id == 'preset_pc_1'),
          isTrue,
        );
        expect(
          phoneAdapter.config.presets.any((p) => p.id == 'preset_phone_1'),
          isTrue,
        );

        // 3. PC syncs again: must receive Phone's preset and Phone's provider without losing PC keys!
        lib.setCustomStorageDirectory(rootPc.path);
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        expect(pcAdapter.config.novelAiKey, 'pst-pc-only');
        expect(
          pcAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'deepseek')
              .apiKey,
          'sk-pc-deepseek',
        );
        expect(
          pcAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'provider_pc_1')
              .apiKey,
          'sk-pc-relay',
        );
        expect(
          pcAdapter.config.llmProviders.any((p) => p.id == 'provider_phone_1'),
          isTrue,
        );
        expect(
          pcAdapter.config.presets.any((p) => p.id == 'preset_phone_1'),
          isTrue,
        );
      },
    );

    test(
      'E2EE per-slot secret merge preserves unique keys on both devices and surfaces masked conflict for differing keys',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-e2ee');
        final rootPc = await Directory.systemTemp.createTemp('cs_e2ee_pc_');
        final rootPhone = await Directory.systemTemp.createTemp('cs_e2ee_ph_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPc.delete(recursive: true);
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-e2ee',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: true,
          e2eePassphrase: 'shared-strong-pass',
        );

        final pcAdapter = _TestCloudSyncAdapter(
          config: AppConfig(
            novelAiKey: 'pst-pc-secret-1111',
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(
                apiKey: 'sk-pc-ds-2222',
              ),
              LlmProviderConfig.defaultProviders[1].copyWith(apiKey: ''),
            ],
          ),
        );
        final phoneAdapter = _TestCloudSyncAdapter(
          config: AppConfig(
            novelAiKey: 'pst-phone-secret-9999',
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(apiKey: ''),
              LlmProviderConfig.defaultProviders[1].copyWith(
                apiKey: 'sk-phone-openai-8888',
              ),
            ],
          ),
        );

        lib.setCustomStorageDirectory(rootPc.path);
        final svcPc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        lib.setCustomStorageDirectory(rootPhone.path);
        final svcPhone = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        final plan = await svcPhone.previewSync(syncCfg, adapter: phoneAdapter);

        final naiConflict = plan.items.firstWhere(
          (i) => i.itemKey == 'secret:novelAiKey',
        );
        expect(naiConflict.action, CloudSyncDiffAction.conflict);
        expect(naiConflict.isSecret, isTrue);
        // Raw plaintext secrets must never appear in diff summaries or fields
        expect(naiConflict.localSummary, isNot(contains('secret-9999')));
        expect(naiConflict.remoteSummary, isNot(contains('secret-1111')));

        expect(
          plan.items.any(
            (i) =>
                i.itemKey == 'secret:llm:deepseek' &&
                i.action == CloudSyncDiffAction.download,
          ),
          isTrue,
        );
        expect(
          plan.items.any(
            (i) =>
                i.itemKey == 'secret:llm:openai' &&
                i.action == CloudSyncDiffAction.upload,
          ),
          isTrue,
        );

        // User chooses keepLocal for novelAiKey on Phone -> both unique keys merge too
        await svcPhone.applySyncPlan(
          plan,
          adapter: phoneAdapter,
          resolutions: {naiConflict.id: CloudSyncResolution.keepLocal},
        );
        expect(phoneAdapter.config.novelAiKey, 'pst-phone-secret-9999');
        expect(
          phoneAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'deepseek')
              .apiKey,
          'sk-pc-ds-2222',
        );
        expect(
          phoneAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'openai')
              .apiKey,
          'sk-phone-openai-8888',
        );

        // PC syncs and receives the resolved novelAiKey + Phone's OpenAI key
        lib.setCustomStorageDirectory(rootPc.path);
        await svcPc.sync(syncCfg, adapter: pcAdapter);
        expect(pcAdapter.config.novelAiKey, 'pst-phone-secret-9999');
        expect(
          pcAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'openai')
              .apiKey,
          'sk-phone-openai-8888',
        );
      },
    );

    test(
      '3-way conflict detection supports keepLocal override, auto-sync skips conflicts safely, and history persists diff items',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-conflict');
        final rootPc = await Directory.systemTemp.createTemp('cs_cf_pc_');
        final rootPhone = await Directory.systemTemp.createTemp('cs_cf_ph_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPc.delete(recursive: true);
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-conflict',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.agentBundle},
        );

        const basePreset = AgentPreset(
          id: 'shared_preset',
          name: 'Shared V1',
          description: 'base',
          systemPrompt: 'v1 prompt',
          isBuiltin: false,
        );
        final pcAdapter = _TestCloudSyncAdapter(
          config: AppConfig(presets: [...BuiltinPresets.all, basePreset]),
        );
        final phoneAdapter = _TestCloudSyncAdapter(
          config: AppConfig(presets: [...BuiltinPresets.all]),
        );

        // Initial sync establishes common base digest on both devices
        lib.setCustomStorageDirectory(rootPc.path);
        final svcPc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        lib.setCustomStorageDirectory(rootPhone.path);
        final svcPhone = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        // Both devices edit the same preset independently
        pcAdapter.config = pcAdapter.config.copyWith(
          presets: [
            ...BuiltinPresets.all,
            basePreset.copyWith(name: 'PC Edit', systemPrompt: 'pc prompt v2'),
          ],
        );
        lib.setCustomStorageDirectory(rootPc.path);
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        phoneAdapter.config = phoneAdapter.config.copyWith(
          presets: [
            ...BuiltinPresets.all,
            basePreset.copyWith(
              name: 'Phone Edit',
              systemPrompt: 'phone prompt v2',
            ),
          ],
        );
        lib.setCustomStorageDirectory(rootPhone.path);

        // Auto-sync must skip the conflict without clobbering Phone's edit
        final autoRes = await svcPhone.sync(
          syncCfg,
          adapter: phoneAdapter,
          isAuto: true,
        );
        expect(autoRes.skippedConflicts, 1);
        expect(
          phoneAdapter.config.presets
              .firstWhere((p) => p.id == 'shared_preset')
              .name,
          'Phone Edit',
        );

        // Manual preview still detects the unresolved conflict with field diffs
        final plan = await svcPhone.previewSync(syncCfg, adapter: phoneAdapter);
        expect(plan.hasConflicts, isTrue);
        final cfItem = plan.items.firstWhere(
          (i) => i.itemKey == 'preset:shared_preset',
        );
        expect(cfItem.action, CloudSyncDiffAction.conflict);
        expect(cfItem.fieldDiffs.any((f) => f.field == '预设名称'), isTrue);

        // User explicitly picks keepLocal -> overrides remote cleanly & records history
        final applied = await svcPhone.applySyncPlan(
          plan,
          adapter: phoneAdapter,
          resolutions: {cfItem.id: CloudSyncResolution.keepLocal},
        );
        expect(applied.skippedConflicts, 0);

        final history = await lib.loadCloudSyncHistory();
        expect(history, isNotEmpty);
        expect(
          history.first.items.any(
            (i) =>
                i.itemKey == 'preset:shared_preset' &&
                i.appliedResolution == CloudSyncResolution.keepLocal,
          ),
          isTrue,
        );

        // PC syncs and receives Phone's winning resolution
        lib.setCustomStorageDirectory(rootPc.path);
        await svcPc.sync(syncCfg, adapter: pcAdapter);
        expect(
          pcAdapter.config.presets
              .firstWhere((p) => p.id == 'shared_preset')
              .name,
          'Phone Edit',
        );
      },
    );

    test(
      'legacy singleton profiles doc migrates cleanly to granular provider sync without wiping Phone API keys',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-legacy');
        final rootPhone = await Directory.systemTemp.createTemp('cs_leg_ph_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        // Pre-populate server with legacy singleton `profiles` document from an older PC build
        server.scopeRevs['default::provider_profiles'] = 1;
        server.docsByNsScope['default::provider_profiles'] = {
          'profiles': {
            'docKey': 'profiles',
            'payload': CloudSyncCodecs.extractRedactedProviderProfiles(
              AppConfig(
                llmProviders: [
                  LlmProviderConfig.defaultDeepSeekProvider,
                  const LlmProviderConfig(
                    id: 'provider_legacy_pc',
                    name: 'Legacy PC Relay',
                    baseUrl: 'https://legacy-pc.example/v1',
                    apiKey: 'sk-should-be-redacted',
                    activeModelId: 'gpt-4o',
                    models: [LlmModelConfig(id: 'gpt-4o', name: 'GPT-4o')],
                  ),
                ],
              ),
            ),
            'blobHashes': <String>[],
            'updatedAt': DateTime.utc(2026, 12, 5, 10, 0).toIso8601String(),
            'deletedAt': null,
            'revision': 1,
          },
        };

        final lib = PromptLibraryService.instance;
        lib.setCustomStorageDirectory(rootPhone.path);
        final phoneAdapter = _TestCloudSyncAdapter(
          config: AppConfig(
            llmProviders: [
              LlmProviderConfig.defaultDeepSeekProvider.copyWith(
                apiKey: 'sk-phone-ds-keep',
              ),
              const LlmProviderConfig(
                id: 'provider_phone_custom',
                name: 'Phone Custom',
                baseUrl: 'https://phone-only.example/v1',
                apiKey: 'sk-phone-custom-keep',
                activeModelId: 'm1',
                models: [LlmModelConfig(id: 'm1', name: 'M1')],
              ),
            ],
          ),
        );

        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-legacy',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
        );
        final svc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svc.sync(syncCfg, adapter: phoneAdapter);

        expect(
          phoneAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'deepseek')
              .apiKey,
          'sk-phone-ds-keep',
        );
        expect(
          phoneAdapter.config.llmProviders
              .firstWhere((p) => p.id == 'provider_phone_custom')
              .apiKey,
          'sk-phone-custom-keep',
        );
        expect(
          phoneAdapter.config.llmProviders.any(
            (p) => p.id == 'provider_legacy_pc',
          ),
          isTrue,
        );
      },
    );

    test(
      'fetching new LLM models on one device while another switches model or fetches other models auto-merges with zero conflicts',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-model-merge');
        final rootPc = await Directory.systemTemp.createTemp('cs_mm_pc_');
        final rootPhone = await Directory.systemTemp.createTemp('cs_mm_ph_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPc.delete(recursive: true);
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-model-merge',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
        );

        const baseProvider = LlmProviderConfig(
          id: 'relay_one',
          name: 'My Relay',
          baseUrl: 'https://relay.example/v1',
          apiKey: 'sk-local-only',
          activeModelId: 'gpt-4o',
          models: [
            LlmModelConfig(id: 'gpt-4o', name: 'GPT-4o'),
            LlmModelConfig(id: 'claude-sonnet', name: 'Claude Sonnet'),
          ],
        );

        final pcAdapter = _TestCloudSyncAdapter(
          config: const AppConfig(
            llmProviders: [baseProvider],
            activeLlmProviderId: 'relay_one',
          ),
        );
        final phoneAdapter = _TestCloudSyncAdapter(
          config: const AppConfig(
            llmProviders: [baseProvider],
            activeLlmProviderId: 'relay_one',
          ),
        );

        // 1. Both devices establish shared base snapshot
        lib.setCustomStorageDirectory(rootPc.path);
        final svcPc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        lib.setCustomStorageDirectory(rootPhone.path);
        final svcPhone = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        // 2. Phone switches active model & fetches a new model, then pushes
        phoneAdapter.config = phoneAdapter.config.copyWith(
          llmProviders: [
            baseProvider.copyWith(
              activeModelId: 'claude-sonnet',
              models: [
                ...baseProvider.models,
                const LlmModelConfig(id: 'gemini-3-pro', name: 'Gemini 3 Pro'),
              ],
            ),
          ],
        );
        lib.setCustomStorageDirectory(rootPhone.path);
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        // 3. PC hasn't pulled yet, and fetches a different new model locally
        pcAdapter.config = pcAdapter.config.copyWith(
          llmProviders: [
            baseProvider.copyWith(
              models: [
                ...baseProvider.models,
                const LlmModelConfig(id: 'gpt-5-mini', name: 'GPT-5 Mini'),
              ],
            ),
          ],
        );
        lib.setCustomStorageDirectory(rootPc.path);

        // Preview & auto-sync must report 0 conflicts and merge both edits
        final plan = await svcPc.previewSync(syncCfg, adapter: pcAdapter);
        expect(plan.hasConflicts, isFalse);

        final autoRes = await svcPc.sync(
          syncCfg,
          adapter: pcAdapter,
          isAuto: true,
        );
        expect(autoRes.skippedConflicts, 0);

        final mergedPcProvider = pcAdapter.config.llmProviders.singleWhere(
          (p) => p.id == 'relay_one',
        );
        expect(mergedPcProvider.activeModelId, 'claude-sonnet');
        expect(
          mergedPcProvider.models.map((m) => m.id).toSet(),
          equals({'gpt-4o', 'claude-sonnet', 'gemini-3-pro', 'gpt-5-mini'}),
        );

        // Phone syncs and converges to the exact same merged model list
        lib.setCustomStorageDirectory(rootPhone.path);
        await svcPhone.sync(syncCfg, adapter: phoneAdapter, isAuto: true);
        final mergedPhoneProvider = phoneAdapter.config.llmProviders
            .singleWhere((p) => p.id == 'relay_one');
        expect(mergedPhoneProvider.activeModelId, 'claude-sonnet');
        expect(
          mergedPhoneProvider.models.map((m) => m.id).toSet(),
          equals({'gpt-4o', 'claude-sonnet', 'gemini-3-pro', 'gpt-5-mini'}),
        );
      },
    );

    test(
      'preferences 3-way merge combines disjoint fields without conflict and orders same-field edits by true local modification timestamp',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-pref-order');
        final rootPc = await Directory.systemTemp.createTemp('cs_po_pc_');
        final rootPhone = await Directory.systemTemp.createTemp('cs_po_ph_');
        addTearDown(() async {
          PromptLibraryService.instance.setCustomStorageDirectory(null);
          try {
            await rootPc.delete(recursive: true);
            await rootPhone.delete(recursive: true);
          } catch (_) {}
        });

        final lib = PromptLibraryService.instance;
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-pref-order',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.preferences},
        );

        final pcAdapter = _TestCloudSyncAdapter(
          config: const AppConfig(
            defaultSteps: 28,
            themeMode: AppThemeModePreference.light,
          ),
        );
        final phoneAdapter = _TestCloudSyncAdapter(
          config: const AppConfig(
            defaultSteps: 28,
            themeMode: AppThemeModePreference.light,
          ),
        );

        // Establish shared base
        lib.setCustomStorageDirectory(rootPc.path);
        final svcPc = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPc.sync(syncCfg, adapter: pcAdapter);

        lib.setCustomStorageDirectory(rootPhone.path);
        final svcPhone = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        // Part A: Disjoint fields (Phone changes themeMode, PC changes defaultSteps) -> auto merge
        phoneAdapter.config = phoneAdapter.config.copyWith(
          themeMode: AppThemeModePreference.dark,
        );
        lib.setCustomStorageDirectory(rootPhone.path);
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        pcAdapter.config = pcAdapter.config.copyWith(defaultSteps: 36);
        lib.setCustomStorageDirectory(rootPc.path);
        final disjointPlan = await svcPc.previewSync(
          syncCfg,
          adapter: pcAdapter,
        );
        expect(disjointPlan.hasConflicts, isFalse);
        await svcPc.applySyncPlan(disjointPlan, adapter: pcAdapter);
        expect(pcAdapter.config.themeMode, AppThemeModePreference.dark);
        expect(pcAdapter.config.defaultSteps, 36);

        // Sync phone so both share the merged base again
        lib.setCustomStorageDirectory(rootPhone.path);
        await svcPhone.sync(syncCfg, adapter: phoneAdapter);

        // Part B: Same field modified at different real times -> older PC edit must NOT beat newer remote
        final tOld = DateTime.now().toUtc().subtract(
          const Duration(minutes: 10),
        );
        final tNewerRemote = DateTime.now().toUtc().subtract(
          const Duration(minutes: 2),
        );

        // PC edited defaultSteps=15 at tOld (recorded truthfully via recordLocalConfigChange)
        pcAdapter.config = pcAdapter.config.copyWith(defaultSteps: 15);
        lib.setCustomStorageDirectory(rootPc.path);
        await svcPc.recordLocalConfigChange(pcAdapter.config, nowUtc: tOld);

        // Server received a newer edit (defaultSteps=42) at tNewerRemote
        final remoteScopeMap = server.docsByNsScope['default::preferences']!;
        final remoteMain = Map<String, dynamic>.from(remoteScopeMap['main']!);
        final remotePayload = Map<String, dynamic>.from(
          remoteMain['payload'] as Map,
        )..['defaultSteps'] = 42;
        server.scopeRevs['default::preferences'] =
            (server.scopeRevs['default::preferences'] ?? 1) + 1;
        remoteScopeMap['main'] = {
          ...remoteMain,
          'payload': remotePayload,
          'updatedAt': tNewerRemote.toIso8601String(),
          'revision': server.scopeRevs['default::preferences'],
        };

        // PC syncs later ("now"): true local time (tOld) < remote (tNewerRemote) -> downloads 42, 0 conflicts
        final olderLocalPlan = await svcPc.previewSync(
          syncCfg,
          adapter: pcAdapter,
        );
        expect(olderLocalPlan.hasConflicts, isFalse);
        expect(olderLocalPlan.downloadCount, 1);
        await svcPc.applySyncPlan(olderLocalPlan, adapter: pcAdapter);
        expect(pcAdapter.config.defaultSteps, 42);

        // Part C: PC makes a strictly newer edit after remote -> uploads 50, 0 conflicts
        final tNewestLocal = DateTime.now().toUtc().add(
          const Duration(minutes: 1),
        );
        pcAdapter.config = pcAdapter.config.copyWith(defaultSteps: 50);
        await svcPc.recordLocalConfigChange(
          pcAdapter.config,
          nowUtc: tNewestLocal,
        );
        // Simulate another remote edit older than tNewestLocal
        final remotePayload2 = Map<String, dynamic>.from(remotePayload)
          ..['defaultSteps'] = 44;
        server.scopeRevs['default::preferences'] =
            (server.scopeRevs['default::preferences'] ?? 1) + 1;
        remoteScopeMap['main'] = {
          ...remoteMain,
          'payload': remotePayload2,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
          'revision': server.scopeRevs['default::preferences'],
        };

        final newerLocalPlan = await svcPc.previewSync(
          syncCfg,
          adapter: pcAdapter,
        );
        expect(newerLocalPlan.hasConflicts, isFalse);
        expect(newerLocalPlan.uploadCount, 1);
        await svcPc.applySyncPlan(newerLocalPlan, adapter: pcAdapter);
        expect(pcAdapter.config.defaultSteps, 50);
        expect(
          (server.docsByNsScope['default::preferences']!['main']!['payload']
              as Map)['defaultSteps'],
          50,
        );
      },
    );

    test(
      'CloudSyncMergeEngine resolves edit-vs-edit by calibrated order but always preserves edit-vs-delete conflicts',
      () {
        final t1 = DateTime.utc(2026, 12, 25, 10, 0, 0);
        final t2 = DateTime.utc(2026, 12, 25, 10, 1, 0);

        // Local clock behind server by 10 minutes -> after calibration local (10:00 + 10m = 10:10) > remote (10:01)
        final offsetMs = CloudSyncMergeEngine.computeClockOffsetMs(
          serverTimeUtc: DateTime.utc(2026, 12, 25, 10, 10, 0),
          clientNowUtc: DateTime.utc(2026, 12, 25, 10, 0, 0),
        );
        expect(offsetMs, const Duration(minutes: 10).inMilliseconds);

        expect(
          CloudSyncMergeEngine.resolveEditConflictByOrder(
            localUpdatedAt: t1,
            remoteUpdatedAt: t2,
            hasLocal: true,
            remoteDeleted: false,
            hasReliableLocalTimestamp: true,
            clockOffsetMs: offsetMs,
          ),
          CloudSyncDiffAction.upload,
        );

        // Concurrent edits within 5s remain a real conflict
        expect(
          CloudSyncMergeEngine.resolveEditConflictByOrder(
            localUpdatedAt: t1,
            remoteUpdatedAt: t1.add(const Duration(seconds: 2)),
            hasLocal: true,
            remoteDeleted: false,
            hasReliableLocalTimestamp: true,
          ),
          isNull,
        );

        // Edit vs delete is never auto-overwritten by timestamp order
        expect(
          CloudSyncMergeEngine.resolveEditConflictByOrder(
            localUpdatedAt: t2,
            remoteUpdatedAt: t1,
            hasLocal: true,
            remoteDeleted: true,
            hasReliableLocalTimestamp: true,
          ),
          isNull,
        );
      },
    );

    test(
      'incremental sync skips unchanged sessions and vectors on previewSync, avoids O(S^2) scans, defers gzipJson, and prunes deleted fingerprints',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'cloud_sync_incremental_',
        );
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await root.delete(recursive: true);
        });
        lib.setCustomStorageDirectory(root.path);

        final sess = SessionLogService();
        await sess.init(baseDir: '${root.path}/sessions');

        // Create 100 sessions (first 5 > 48 KiB archive sessions, rest inline)
        final largeBody = List.filled(
          2600,
          'archive-session-content',
        ).join(' ');
        final sessionIds = <String>[];
        for (var i = 0; i < 100; i++) {
          final sid = 'sess-inc-${i.toString().padLeft(3, '0')}';
          sessionIds.add(sid);
          final text = i < 5 ? 'large-$i $largeBody' : 'hello session $i';
          final jsonl = [
            jsonEncode({
              'type': 'session',
              'version': 3,
              'id': sid,
              'timestamp': '2026-01-01T00:00:00Z',
              'title': 'Session $i',
            }),
            jsonEncode({
              'type': 'message',
              'id': 'm1',
              'timestamp': '2026-01-01T00:01:00Z',
              'message': {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': text},
                ],
              },
            }),
          ].join('\n');
          await sess.importSessionFiles(
            sessionId: sid,
            fileName: '20260101_$sid.jsonl',
            jsonlContent: '$jsonl\n',
          );
        }

        // Create 3 embedding models
        final vec = PromptLibraryVectorService.forTesting(
          embeddingService: EmbeddingService.instance,
          rerankService: RerankService.instance,
          dbPath: '${root.path}/vec.sqlite',
          inMemory: false,
        );
        addTearDown(vec.dispose);
        for (var m = 0; m < 3; m++) {
          await vec.importModelVectors('provider:embed-model-$m', [
            for (var j = 0; j < 5; j++)
              {
                'entryId': 'entry_${m}_$j',
                'contentHash': 'hash_${m}_$j',
                'dim': 4,
                'scale': 0.01,
                'vecB64': base64Encode(
                  Uint8List.fromList([m + 1, j + 1, 3, 4]),
                ),
                'updatedAt': 1796550000000 + j,
              },
          ]);
        }

        final server = _FakeV2CloudSyncServer(expectedToken: 'inc-token');
        final adapter = _TestCloudSyncAdapter(
          config: const AppConfig(),
          sessionLog: sess,
          vectorService: vec,
        );
        final service = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'inc-token',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.sessions,
            CloudSyncScope.libraryVectors,
          },
          includeSessionImages: false,
        );

        // 1. Initial sync populates remote and local fingerprints
        final initRes = await service.sync(cfg, adapter: adapter);
        expect(initRes.scopes[CloudSyncScope.sessions]?.pushed, 100);
        expect(initRes.scopes[CloudSyncScope.libraryVectors]?.pushed, 3);

        // 2. No-op previewSync: 0 session reads, 0 directory scans, 0 attachment reads,
        //    0 vector model exports, 0 gzipJson calls, 0 buffered blobs
        SessionLogService.debugExportReadCount = 0;
        SessionLogService.debugDirectoryScanCount = 0;
        SessionLogService.debugAttachmentReadCount = 0;
        PromptLibraryVectorService.debugExportModelVectorsCallCount = 0;
        CloudSyncCodecs.debugGzipJsonCallCount = 0;

        final noopPlan = await service.previewSync(cfg, adapter: adapter);
        expect(noopPlan.hasChanges, isFalse);
        expect(SessionLogService.debugExportReadCount, 0);
        expect(SessionLogService.debugDirectoryScanCount, 0);
        expect(SessionLogService.debugAttachmentReadCount, 0);
        expect(PromptLibraryVectorService.debugExportModelVectorsCallCount, 0);
        expect(CloudSyncCodecs.debugGzipJsonCallCount, 0);
        expect(CloudSyncService.debugPreparedBlobCount(noopPlan), 0);

        // 3. Edit 1 large (>48 KiB) session and 1 vector row in 1 of the 3 models
        final editedSid = sessionIds[0];
        final editedJsonl = [
          jsonEncode({
            'type': 'session',
            'version': 3,
            'id': editedSid,
            'timestamp': '2026-01-01T00:00:00Z',
            'title': 'Session 0 Edited',
          }),
          jsonEncode({
            'type': 'message',
            'id': 'm1',
            'timestamp': '2026-01-02T00:01:00Z',
            'message': {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': 'edited-large-0 $largeBody'},
              ],
            },
          }),
        ].join('\n');
        await sess.importSessionFiles(
          sessionId: editedSid,
          fileName: '20260101_$editedSid.jsonl',
          jsonlContent: '$editedJsonl\n',
        );
        await vec.importModelVectors('provider:embed-model-1', [
          {
            'entryId': 'entry_1_0',
            'contentHash': 'hash_1_0_updated',
            'dim': 4,
            'scale': 0.02,
            'vecB64': base64Encode(Uint8List.fromList([9, 8, 7, 6])),
            'updatedAt': 1796560000000,
          },
        ]);

        // Phase 1 (previewSync): reads only 1 session and exports only 1 model, 0 gzipJson!
        SessionLogService.debugExportReadCount = 0;
        SessionLogService.debugDirectoryScanCount = 0;
        PromptLibraryVectorService.debugExportModelVectorsCallCount = 0;
        CloudSyncCodecs.debugGzipJsonCallCount = 0;

        final editPlan = await service.previewSync(cfg, adapter: adapter);
        expect(editPlan.items.length, 2);
        expect(SessionLogService.debugExportReadCount, 1);
        expect(SessionLogService.debugDirectoryScanCount, 0);
        expect(PromptLibraryVectorService.debugExportModelVectorsCallCount, 1);
        expect(CloudSyncCodecs.debugGzipJsonCallCount, 0);
        expect(CloudSyncService.debugPreparedBlobCount(editPlan), 0);

        // Phase 2 (applySyncPlan): compresses only the 1 edited session + 1 edited vector model
        SessionLogService.debugExportReadCount = 0;
        PromptLibraryVectorService.debugExportModelVectorsCallCount = 0;
        CloudSyncCodecs.debugGzipJsonCallCount = 0;

        final editRes = await service.applySyncPlan(editPlan, adapter: adapter);
        expect(editRes.scopes[CloudSyncScope.sessions]?.pushed, 1);
        expect(editRes.scopes[CloudSyncScope.libraryVectors]?.pushed, 1);
        expect(SessionLogService.debugExportReadCount, 1);
        expect(PromptLibraryVectorService.debugExportModelVectorsCallCount, 1);
        expect(CloudSyncCodecs.debugGzipJsonCallCount, 2);

        // 4. Deleting a local session prunes its stale fingerprint from CloudSyncState
        await sess.deleteSessions([sessionIds[99]]);
        await service.sync(cfg, adapter: adapter);
        final stateAfterDelete = await lib.loadCloudSyncState();
        expect(
          stateAfterDelete.sessionFingerprints.containsKey(
            'session:${sessionIds[99]}',
          ),
          isFalse,
        );
      },
    );

    test(
      'includeSessionImages false performs zero attachment file reads and toggling invalidates cached fingerprints',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'cloud_sync_att_skip_',
        );
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await root.delete(recursive: true);
        });
        lib.setCustomStorageDirectory(root.path);

        final sessDir = '${root.path}/sessions';
        final sess = SessionLogService();
        await sess.init(baseDir: sessDir);

        // Write an external attachment file and a session referencing it
        final attDir = Directory(
          '$sessDir/${SessionLogService.kAttachmentsDirName}',
        );
        await attDir.create(recursive: true);
        final imgBytes = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          ...List<int>.generate(12000, (i) => i % 251),
        ]);
        final attHash = sha256.convert(imgBytes).toString();
        final attName = '$attHash.png';
        await File('${attDir.path}/$attName').writeAsBytes(imgBytes);

        const sid = 'sess-with-ext-att';
        final jsonl = [
          jsonEncode({
            'type': 'session',
            'version': 3,
            'id': sid,
            'timestamp': '2026-01-01T00:00:00Z',
            'title': 'Image Session',
          }),
          jsonEncode({
            'type': 'message',
            'id': 'm1',
            'timestamp': '2026-01-01T00:01:00Z',
            'message': {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': 'look at this'},
                {
                  'type': 'image',
                  'mimeType': 'image/png',
                  'attachment': attName,
                },
              ],
            },
          }),
        ].join('\n');
        await sess.importSessionFiles(
          sessionId: sid,
          fileName: '20260101_$sid.jsonl',
          jsonlContent: '$jsonl\n',
        );

        final server = _FakeV2CloudSyncServer(expectedToken: 'att-token');
        final adapter = _TestCloudSyncAdapter(
          config: const AppConfig(),
          sessionLog: sess,
        );
        final service = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );

        // 1. Sync with includeSessionImages: false -> zero attachment file reads
        SessionLogService.debugAttachmentReadCount = 0;
        const cfgNoImg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'att-token',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.sessions},
          includeSessionImages: false,
        );
        final resNoImg = await service.sync(cfgNoImg, adapter: adapter);
        expect(resNoImg.scopes[CloudSyncScope.sessions]?.pushed, 1);
        expect(SessionLogService.debugAttachmentReadCount, 0);
        expect(server.blobs.containsKey(attHash), isFalse);

        // 2. Toggle includeSessionImages: true -> fingerprint invalidates and attachment uploads
        final cfgWithImg = cfgNoImg.copyWith(includeSessionImages: true);
        final resWithImg = await service.sync(cfgWithImg, adapter: adapter);
        expect(resWithImg.scopes[CloudSyncScope.sessions]?.pushed, 1);
        expect(resWithImg.uploadedBlobs, 1);
        expect(server.blobs[attHash], equals(imgBytes));
      },
    );

    test(
      'CloudSyncTransport.runBounded caps concurrency, preserves order, and stops scheduling new tasks after first error',
      () async {
        var active = 0;
        var peak = 0;
        final results = await CloudSyncTransport.runBounded<int, int>(
          List<int>.generate(12, (i) => i),
          (item, index) async {
            active++;
            if (active > peak) peak = active;
            await Future<void>.delayed(const Duration(milliseconds: 25));
            active--;
            return item * 10;
          },
          concurrency: 4,
        );
        expect(peak, greaterThan(1));
        expect(peak, lessThanOrEqualTo(4));
        expect(results, List<int>.generate(12, (i) => i * 10));

        // Fail-fast: stop starting new work after first error
        final started = <int>[];
        await expectLater(
          CloudSyncTransport.runBounded<int, void>(
            List<int>.generate(10, (i) => i),
            (item, _) async {
              started.add(item);
              await Future<void>.delayed(const Duration(milliseconds: 20));
              if (item == 1) {
                throw const PromptLibrarySyncException('boom-on-1');
              }
            },
            concurrency: 2,
          ),
          throwsA(
            isA<PromptLibrarySyncException>().having(
              (e) => e.message,
              'message',
              'boom-on-1',
            ),
          ),
        );
        expect(
          started.length,
          lessThan(10),
          reason: 'Worker pool must not schedule remaining tasks after error',
        );
      },
    );

    test(
      'v2 cloud sync executes blob uploads, blob downloads, and multi-batch merge pushes with bounded concurrency',
      () async {
        final rootA = await Directory.systemTemp.createTemp('v2_conc_a_');
        final rootB = await Directory.systemTemp.createTemp('v2_conc_b_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await rootA.delete(recursive: true);
          await rootB.delete(recursive: true);
        });
        lib.setCustomStorageDirectory(rootA.path);

        final innerServer = _FakeV2CloudSyncServer(expectedToken: 'conc-tok');
        var uploadActive = 0;
        var uploadPeak = 0;
        var downloadActive = 0;
        var downloadPeak = 0;
        var pushActive = 0;
        var pushPeak = 0;
        var docPushRequestCount = 0;

        final delayedClient = MockClient((req) async {
          final path = req.url.path;
          final isUpload =
              req.method == 'PUT' && path.startsWith('/api/blobs/');
          final isDownload =
              req.method == 'GET' && path.startsWith('/api/blobs/');
          final isPush = req.method == 'POST' && path == '/api/v2/sync/push';
          if (isPush) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['documents'] is Map &&
                (body['documents'] as Map).isNotEmpty) {
              docPushRequestCount++;
            }
            pushActive++;
            if (pushActive > pushPeak) pushPeak = pushActive;
          }
          if (isUpload) {
            uploadActive++;
            if (uploadActive > uploadPeak) uploadPeak = uploadActive;
          }
          if (isDownload) {
            downloadActive++;
            if (downloadActive > downloadPeak) downloadPeak = downloadActive;
          }
          try {
            if (isUpload || isDownload || isPush) {
              await Future<void>.delayed(const Duration(milliseconds: 35));
            }
            return await innerServer._handle(req);
          } finally {
            if (isUpload) uploadActive--;
            if (isDownload) downloadActive--;
            if (isPush) pushActive--;
          }
        });

        // Create 220 prompt entries (3 merge batches: 100, 100, 20) with 10 distinct preview images
        final entries = <PromptComboEntry>[];
        for (var i = 0; i < 220; i++) {
          String? imgPath;
          if (i < 10) {
            final imgBytes = Uint8List.fromList([
              0x89,
              0x50,
              0x4E,
              0x47,
              0x0D,
              0x0A,
              0x1A,
              0x0A,
              i,
              i + 1,
              i + 2,
              i + 3,
            ]);
            imgPath = await lib.savePreviewImageBytes(
              imgBytes,
              extension: 'png',
            );
          }
          entries.add(
            PromptComboEntry(
              id: 'conc_entry_$i',
              title: 'Entry $i',
              prompt: 'masterpiece, item_$i',
              previewImagePath: imgPath,
              createdAt: DateTime.utc(2026, 5, 1, 0, 0, i % 60),
              updatedAt: DateTime.utc(2026, 5, 1, 0, 0, i % 60),
            ),
          );
        }
        await lib.applySyncOutcome(
          entries: entries,
          syncState: const PromptLibrarySyncState(),
        );

        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'conc-tok',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.preferences,
          },
        );
        final serviceA = CloudSyncService(
          libraryService: lib,
          httpClient: delayedClient,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );
        final resA = await serviceA.sync(
          cfg,
          adapter: _TestCloudSyncAdapter(
            config: const AppConfig(defaultSteps: 36),
          ),
        );
        expect(resA.uploadedBlobs, 10);
        expect(resA.scopes[CloudSyncScope.promptLibrary]?.pushed, 220);
        expect(uploadPeak, greaterThan(1));
        expect(
          uploadPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultBlobConcurrency),
        );
        expect(pushPeak, greaterThan(1));
        expect(
          pushPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultPushBatchConcurrency),
        );
        expect(
          docPushRequestCount,
          1,
          reason: 'pendingPushDocs must be sent only once across merge batches',
        );

        // Device B downloads all 10 blobs concurrently
        lib.setCustomStorageDirectory(rootB.path);
        final serviceB = CloudSyncService(
          libraryService: lib,
          httpClient: delayedClient,
          blobCacheRootProvider: () async => '${rootB.path}/cache',
        );
        final resB = await serviceB.sync(
          cfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(resB.downloadedBlobs, 10);
        expect(resB.scopes[CloudSyncScope.promptLibrary]?.pulled, 220);
        expect(downloadPeak, greaterThan(1));
        expect(
          downloadPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultBlobConcurrency),
        );
      },
    );

    test(
      'legacy v1 PromptLibrarySyncService executes image uploads, downloads, and multi-batch merge pushes with bounded concurrency',
      () async {
        final rootA = await Directory.systemTemp.createTemp('v1_conc_a_');
        final rootB = await Directory.systemTemp.createTemp('v1_conc_b_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await rootA.delete(recursive: true);
          await rootB.delete(recursive: true);
        });
        lib.setCustomStorageDirectory(rootA.path);

        final innerServer = _FakeCloudflareSyncServer(expectedToken: 'v1-tok');
        var uploadActive = 0;
        var uploadPeak = 0;
        var downloadActive = 0;
        var downloadPeak = 0;
        var pushActive = 0;
        var pushPeak = 0;

        final delayedClient = MockClient((req) async {
          final path = req.url.path;
          final isUpload =
              req.method == 'PUT' && path.startsWith('/api/images/');
          final isDownload =
              req.method == 'GET' && path.startsWith('/api/images/');
          final isPush = req.method == 'POST' && path == '/api/sync/push';
          if (isUpload) {
            uploadActive++;
            if (uploadActive > uploadPeak) uploadPeak = uploadActive;
          }
          if (isDownload) {
            downloadActive++;
            if (downloadActive > downloadPeak) downloadPeak = downloadActive;
          }
          if (isPush) {
            pushActive++;
            if (pushActive > pushPeak) pushPeak = pushActive;
          }
          try {
            if (isUpload || isDownload || isPush) {
              await Future<void>.delayed(const Duration(milliseconds: 35));
            }
            return await innerServer._handle(req);
          } finally {
            if (isUpload) uploadActive--;
            if (isDownload) downloadActive--;
            if (isPush) pushActive--;
          }
        });

        final entries = <PromptComboEntry>[];
        for (var i = 0; i < 220; i++) {
          String? imgPath;
          if (i < 8) {
            final imgBytes = Uint8List.fromList([
              0x89,
              0x50,
              0x4E,
              0x47,
              0x0D,
              0x0A,
              0x1A,
              0x0A,
              100 + i,
              i,
              7,
              9,
            ]);
            imgPath = await lib.savePreviewImageBytes(
              imgBytes,
              extension: 'png',
            );
          }
          entries.add(
            PromptComboEntry(
              id: 'v1_conc_$i',
              title: 'V1 Entry $i',
              prompt: 'best quality, tag_$i',
              previewImagePath: imgPath,
              createdAt: DateTime.utc(2026, 5, 1, 0, 0, i % 60),
              updatedAt: DateTime.utc(2026, 5, 1, 0, 0, i % 60),
            ),
          );
        }
        await lib.applySyncOutcome(
          entries: entries,
          syncState: const PromptLibrarySyncState(),
        );

        const cfg = PromptLibrarySyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'v1-tok',
          namespace: 'default',
        );
        final svcA = PromptLibrarySyncService(
          libraryService: lib,
          httpClient: delayedClient,
        );
        final resA = await svcA.sync(cfg, mode: PromptLibrarySyncMode.merge);
        expect(resA.uploadedImages, 8);
        expect(resA.pushedEntries, 220);
        expect(resA.revision, innerServer.revision);
        expect(uploadPeak, greaterThan(1));
        expect(
          uploadPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultBlobConcurrency),
        );
        expect(pushPeak, greaterThan(1));
        expect(
          pushPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultPushBatchConcurrency),
        );

        lib.setCustomStorageDirectory(rootB.path);
        final svcB = PromptLibrarySyncService(
          libraryService: lib,
          httpClient: delayedClient,
        );
        final resB = await svcB.sync(cfg, mode: PromptLibrarySyncMode.merge);
        expect(resB.downloadedImages, 8);
        expect(resB.pulledEntries, 220);
        expect(downloadPeak, greaterThan(1));
        expect(
          downloadPeak,
          lessThanOrEqualTo(CloudSyncTransport.defaultBlobConcurrency),
        );
      },
    );

    test(
      'CloudSyncPreviewPlanner computes budget skip, cursor vs fullScopes, and v1 fallback',
      () {
        const planner = CloudSyncPreviewPlanner();
        final now = DateTime.utc(2026, 6, 1);

        final skipped = planner.buildBudgetSkippedPlan(
          mode: PromptLibrarySyncMode.merge,
          state: const CloudSyncState(lastWorkerProtocolVersion: 2),
          usedToday: 50,
          budget: 50,
          nowUtc: now,
        );
        expect(skipped.skippedByBudget, isTrue);
        expect(skipped.httpRequests, 0);
        expect(skipped.warnings, isNotEmpty);

        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok',
          namespace: 'ns',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.preferences,
            CloudSyncScope.providerProfiles,
          },
          syncSecretsE2ee: true,
          e2eePassphrase: 'passphrase-for-test',
        );
        final state = CloudSyncState(
          scopeRevisions: const {'prompt_library': 7, 'provider_profiles': 3},
          pushedDocDigests: {
            'provider_profiles': {
              CloudSyncCodecs.legacyProfilesDocKey: 'old-digest',
            },
          },
        );
        final pullReq = planner.buildPullRequest(
          config: cfg,
          state: state,
          localConfig: const AppConfig(novelAiKey: 'local-key'),
          mode: PromptLibrarySyncMode.merge,
        );
        expect(pullReq.cursors, {'prompt_library': 7});
        expect(
          pullReq.fullScopes,
          containsAll(['preferences', 'provider_profiles']),
        );

        final v1Plan = planner.buildLegacyV1FallbackPlan(
          mode: PromptLibrarySyncMode.forcePush,
          httpRequests: 1,
          dailyRequestsUsed: 1,
          dailyRequestBudget: 100,
          nowUtc: now,
          executionContext: const Object(),
        );
        expect(v1Plan.workerProtocolVersion, 1);
        expect(v1Plan.items.single.action, CloudSyncDiffAction.upload);
      },
    );

    test(
      'PromptLibraryMergeApplier preserves order, repairs previews, deletes tombstones, and prepends new remote entries',
      () {
        const applier = PromptLibraryMergeApplier();
        final t1 = DateTime.utc(2026, 1, 1);
        final t2 = DateTime.utc(2026, 1, 2);
        final t3 = DateTime.utc(2026, 1, 3);

        final localKeep = PromptComboEntry(
          id: 'keep',
          title: 'Keep',
          prompt: 'keep_prompt',
          createdAt: t1,
          updatedAt: t1,
        );
        final localDelete = PromptComboEntry(
          id: 'del',
          title: 'Delete',
          prompt: 'del_prompt',
          createdAt: t1,
          updatedAt: t1,
        );
        final localRepair = PromptComboEntry(
          id: 'repair',
          title: 'Repair',
          prompt: 'repair_prompt',
          createdAt: t1,
          updatedAt: t1,
        );

        final remoteRepair = RemotePromptEntryRecord(
          id: 'repair',
          title: 'Repair',
          category: '角色',
          prompt: 'repair_prompt',
          series: 'Arc 1',
          previewHash: 'hash_preview',
          createdAt: t1,
          updatedAt: t1,
        );
        final remoteNewOld = RemotePromptEntryRecord(
          id: 'new_old',
          title: 'New Older',
          category: '角色',
          prompt: 'older_prompt',
          createdAt: t2,
          updatedAt: t2,
        );
        final remoteNewLatest = RemotePromptEntryRecord(
          id: 'new_latest',
          title: 'New Latest',
          category: '角色',
          prompt: 'latest_prompt',
          createdAt: t3,
          updatedAt: t3,
        );

        final merged = applier.applyMergePlan(
          localEntries: [localKeep, localDelete, localRepair],
          plan: PromptLibraryMergePlan(
            toPush: const [],
            pulledActive: [remoteNewOld, remoteNewLatest],
            repairPreview: [remoteRepair],
            deletedLocalIds: const {'del'},
            deletedRemoteCount: 0,
            nextTombstones: const {},
          ),
          hashToLocalPath: const {'hash_preview': '/tmp/repaired.png'},
        );

        expect(merged.map((e) => e.id).toList(), [
          'new_latest',
          'new_old',
          'keep',
          'repair',
        ]);
        expect(merged.last.previewImagePath, '/tmp/repaired.png');
        expect(merged.last.series, 'Arc 1');
      },
    );

    test(
      'CloudSyncCodecs async isolate helpers match sync outputs, track debugGzipJsonCallCount, and enforce bounded decompression',
      () async {
        final payload = <String, dynamic>{
          'scope': 'sessions',
          'items': List<Map<String, dynamic>>.generate(
            20,
            (i) => {'id': 'item_$i', 'text': 'payload_$i'},
          ),
        };
        CloudSyncCodecs.debugGzipJsonCallCount = 0;
        final syncGz = CloudSyncCodecs.gzipJson(payload);
        final asyncGz = await CloudSyncCodecs.gzipJsonAsync(payload);
        expect(CloudSyncCodecs.debugGzipJsonCallCount, 2);
        expect(asyncGz, equals(syncGz));

        final asyncDecoded = await CloudSyncCodecs.gunzipJsonAsync(
          asyncGz,
          isolateThresholdBytes: 0,
        );
        expect(asyncDecoded, equals(payload));

        // Oversized payload beyond maxBytes returns null safely in isolate path
        final rejected = await CloudSyncCodecs.gunzipJsonAsync(
          asyncGz,
          maxBytes: 16,
          isolateThresholdBytes: 0,
        );
        expect(rejected, isNull);

        // Session image extraction and restoration in background isolate match sync
        final imgBytes = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          ...List<int>.generate(256, (i) => i % 251),
        ]);
        final imgB64 = base64Encode(imgBytes);
        final jsonl = [
          jsonEncode({
            'type': 'message',
            'id': 'm1',
            'message': {
              'role': 'user',
              'content': [
                {'type': 'image', 'mimeType': 'image/png', 'data': imgB64},
                {'type': 'text', 'text': 'data:image/png;base64,$imgB64'},
              ],
            },
          }),
        ].join('\n');

        final syncExtract = CloudSyncCodecs.processSessionImages(
          jsonl,
          includeImages: true,
        );
        final asyncExtract = await CloudSyncCodecs.processSessionImagesAsync(
          jsonl,
          includeImages: true,
          isolateThresholdChars: 0,
        );
        expect(asyncExtract.jsonl, equals(syncExtract.jsonl));
        expect(asyncExtract.blobs.length, equals(syncExtract.blobs.length));
        expect(
          asyncExtract.blobs.single.hash,
          equals(syncExtract.blobs.single.hash),
        );

        final blobMap = {for (final b in asyncExtract.blobs) b.hash: b.bytes};
        final syncRestored = CloudSyncCodecs.restoreSessionImages(
          asyncExtract.jsonl,
          blobMap,
        );
        final asyncRestored = await CloudSyncCodecs.restoreSessionImagesAsync(
          asyncExtract.jsonl,
          blobMap,
          isolateThresholdBytes: 0,
        );
        expect(asyncRestored, equals(syncRestored));

        // Text-only session with large unrelated blobMap short-circuits without touching unrelated blobs
        final unrelatedLargeMap = <String, Uint8List>{
          ...blobMap,
          'f'.padLeft(64, 'f'): Uint8List(64 * 1024),
        };
        const textOnlyJsonl =
            '{"type":"message","id":"m_txt","message":{"role":"user","content":"plain text"}}';
        expect(
          await CloudSyncCodecs.restoreSessionImagesAsync(
            textOnlyJsonl,
            unrelatedLargeMap,
            isolateThresholdBytes: 16,
          ),
          equals(textOnlyJsonl),
        );
        expect(
          await CloudSyncCodecs.restoreSessionImagesAsync(
            asyncExtract.jsonl,
            unrelatedLargeMap,
            isolateThresholdBytes: 0,
          ),
          equals(syncRestored),
        );

        // Batch stableJsonDigest matches sync stableJsonDigest
        final batchInput = <String, Object?>{
          'a': {'z': 1, 'a': 2},
          'b': [
            {'k2': 'v2', 'k1': 'v1'},
          ],
        };
        final batchDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync(
          batchInput,
          isolateThresholdCount: 1,
        );
        expect(
          batchDigests['a'],
          equals(CloudSyncCodecs.stableJsonDigest(batchInput['a'])),
        );
        expect(
          batchDigests['b'],
          equals(CloudSyncCodecs.stableJsonDigest(batchInput['b'])),
        );
      },
    );

    test(
      'concurrent preview and apply preserves CloudSyncScope.orderedAll diff order and merges config scopes without clobbering',
      () async {
        final rootA = await Directory.systemTemp.createTemp('conc_scope_a_');
        final rootB = await Directory.systemTemp.createTemp('conc_scope_b_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await rootA.delete(recursive: true);
          await rootB.delete(recursive: true);
        });

        final server = _FakeV2CloudSyncServer(expectedToken: 'scope-tok');
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'scope-tok',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.preferences,
            CloudSyncScope.providerProfiles,
            CloudSyncScope.agentBundle,
          },
        );

        // Device A seeds promptLibrary + preferences + providerProfiles + agentBundle
        lib.setCustomStorageDirectory(rootA.path);
        final now = DateTime.utc(2026, 3, 1, 12);
        await lib.saveEntries([
          PromptComboEntry(
            id: 'p1',
            title: 'Entry One',
            category: '角色',
            prompt: '1girl, solo',
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        final customPreset = AgentPreset(
          id: 'custom_preset_conc',
          name: 'Concurrent Preset',
          description: 'Synced preset',
          systemPrompt: 'be helpful',
          isBuiltin: false,
        );
        final configA = AppConfig(
          themeMode: AppThemeModePreference.dark,
          llmProviders: [
            LlmProviderConfig.defaultDeepSeekProvider.copyWith(
              id: 'prov_conc',
              name: 'Concurrent Provider',
            ),
          ],
          activeLlmProviderId: 'prov_conc',
          presets: [...BuiltinPresets.all, customPreset],
        );

        final serviceA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );
        await serviceA.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: configA),
        );

        // Device B previews and applies all 4 scopes concurrently
        lib.setCustomStorageDirectory(rootB.path);
        final adapterB = _TestCloudSyncAdapter(
          config: const AppConfig(themeMode: AppThemeModePreference.light),
        );
        final serviceB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootB.path}/cache',
        );

        final plan = await serviceB.previewSync(syncCfg, adapter: adapterB);
        final orderIndex = {
          for (var i = 0; i < CloudSyncScope.orderedAll.length; i++)
            CloudSyncScope.orderedAll[i]: i,
        };
        for (var i = 1; i < plan.items.length; i++) {
          expect(
            orderIndex[plan.items[i].scope]!,
            greaterThanOrEqualTo(orderIndex[plan.items[i - 1].scope]!),
            reason:
                'Preview diff items must stay in CloudSyncScope.orderedAll order',
          );
        }

        final applied = await serviceB.applySyncPlan(plan, adapter: adapterB);
        expect(applied.scopes[CloudSyncScope.promptLibrary]?.pulled, 1);
        expect(adapterB.config.themeMode, AppThemeModePreference.dark);
        expect(
          adapterB.config.llmProviders.any((p) => p.id == 'prov_conc'),
          isTrue,
        );
        expect(
          adapterB.config.presets.any((p) => p.id == 'custom_preset_conc'),
          isTrue,
        );

        // Regression: preferences must apply BEFORE agentBundle so deleting a preset
        // still repairs a dangling activePresetId carried by preferences.
        lib.setCustomStorageDirectory(rootA.path);
        final stalePreset = AgentPreset(
          id: 'preset_to_delete',
          name: 'Temp Preset',
          description: 'Will be deleted',
          systemPrompt: 'temp',
          isBuiltin: false,
        );
        final configAWithStale = configA.copyWith(
          presets: [...BuiltinPresets.all, customPreset, stalePreset],
          activePresetId: stalePreset.id,
        );
        await serviceA.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: configAWithStale),
        );

        // Device B pulls the preset and activePresetId first
        lib.setCustomStorageDirectory(rootB.path);
        await serviceB.sync(syncCfg, adapter: adapterB);
        expect(adapterB.config.activePresetId, stalePreset.id);

        // Device A deletes stalePreset from agentBundle (recording tombstone) while
        // preferences on remote still carries activePresetId = stalePreset.id
        lib.setCustomStorageDirectory(rootA.path);
        await lib.recordScopeTombstones(CloudSyncScope.agentBundle.id, [
          'preset:${stalePreset.id}',
        ]);
        final configADeleted = configA.copyWith(
          themeMode: AppThemeModePreference.light,
          presets: [...BuiltinPresets.all, customPreset],
          activePresetId: stalePreset.id,
        );
        await serviceA.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: configADeleted),
        );

        // Device B pulls both updated preferences (dangling activePresetId) and
        // agentBundle (preset tombstone); agentBundle must run after preferences and repair it
        lib.setCustomStorageDirectory(rootB.path);
        await serviceB.sync(syncCfg, adapter: adapterB);
        expect(
          adapterB.config.presets.any((p) => p.id == stalePreset.id),
          isFalse,
        );
        expect(adapterB.config.activePresetId, isNot(stalePreset.id));
        expect(
          adapterB.config.presets.any(
            (p) => p.id == adapterB.config.activePresetId,
          ),
          isTrue,
        );
      },
    );

    test(
      'concurrent sync of promptLibrary and promptInbox with images never race-deletes freshly downloaded managed previews',
      () async {
        final rootA = await Directory.systemTemp.createTemp('pl_ib_img_a_');
        final rootB = await Directory.systemTemp.createTemp('pl_ib_img_b_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await rootA.delete(recursive: true);
          await rootB.delete(recursive: true);
        });

        final server = _FakeV2CloudSyncServer(expectedToken: 'img-race-tok');
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'img-race-tok',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.promptInbox,
          },
        );

        // Device A creates promptLibrary entries with preview images AND promptInbox items with images
        lib.setCustomStorageDirectory(rootA.path);
        final now = DateTime.utc(2026, 4, 2, 10);
        final libImg1 = await lib.savePreviewImageBytes(
          _samplePngBytes(0x11),
          prefix: 'preview',
        );
        final libImg2 = await lib.savePreviewImageBytes(
          _samplePngBytes(0x22),
          prefix: 'preview',
        );
        final inboxImg1 = await lib.savePreviewImageBytes(
          _samplePngBytes(0x33),
          prefix: 'inbox',
        );
        final inboxImg2 = await lib.savePreviewImageBytes(
          _samplePngBytes(0x44),
          prefix: 'inbox',
        );
        await lib.saveEntries([
          PromptComboEntry(
            id: 'lib_img_1',
            title: 'Lib Img 1',
            category: '角色',
            prompt: '1girl, blue_eyes',
            previewImagePath: libImg1,
            createdAt: now,
            updatedAt: now,
          ),
          PromptComboEntry(
            id: 'lib_img_2',
            title: 'Lib Img 2',
            category: '角色',
            prompt: '1girl, red_eyes',
            previewImagePath: libImg2,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        await lib.saveInboxItems([
          PromptInboxItem(
            id: 'inbox_img_1',
            prompt: 'inbox prompt 1',
            imagePath: inboxImg1,
            createdAt: now,
            updatedAt: now,
          ),
          PromptInboxItem(
            id: 'inbox_img_2',
            prompt: 'inbox prompt 2',
            imagePath: inboxImg2,
            createdAt: now,
            updatedAt: now,
          ),
        ]);

        final serviceA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );
        final pushRes = await serviceA.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(pushRes.uploadedBlobs, 4);

        // Device B pulls both promptLibrary and promptInbox simultaneously
        lib.setCustomStorageDirectory(rootB.path);
        final serviceB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootB.path}/cache',
        );
        final pullRes = await serviceB.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(pullRes.scopes[CloudSyncScope.promptLibrary]?.pulled, 2);
        expect(pullRes.scopes[CloudSyncScope.promptInbox]?.pulled, 2);
        expect(pullRes.downloadedBlobs, 4);

        // Every pulled promptLibrary preview and promptInbox image must survive on disk
        final entriesB = await lib.loadEntries();
        final inboxB = await lib.loadInboxItems();
        expect(entriesB.length, 2);
        expect(inboxB.length, 2);
        for (final entry in entriesB) {
          expect(entry.previewImagePath, isNotNull);
          final f = File(entry.previewImagePath!);
          expect(
            f.existsSync(),
            isTrue,
            reason:
                'promptLibrary preview ${entry.previewImagePath} must not be pruned by promptInbox',
          );
          expect(f.lengthSync(), greaterThan(0));
        }
        for (final item in inboxB) {
          expect(item.imagePath, isNotNull);
          final f = File(item.imagePath!);
          expect(
            f.existsSync(),
            isTrue,
            reason:
                'promptInbox image ${item.imagePath} must not be pruned by promptLibrary',
          );
          expect(f.lengthSync(), greaterThan(0));
        }

        // Subsequent sync must short-circuit with zero re-uploads or missing hashes
        final nextRes = await serviceB.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(nextRes.httpRequests, 1);
        expect(nextRes.scopes[CloudSyncScope.promptLibrary]?.pushed, 0);
        expect(nextRes.scopes[CloudSyncScope.promptInbox]?.pushed, 0);
      },
    );

    test(
      'v2 merge never pushes null previewHash when local managed previews disappear and self-heals from cloud blobs',
      () async {
        final rootA = await Directory.systemTemp.createTemp('pl_heal_a_');
        final lib = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootA.path);
        addTearDown(() async {
          await rootA.delete(recursive: true);
        });

        final server = _FakeV2CloudSyncServer(expectedToken: 'heal-tok');
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'heal-tok',
          namespace: 'default',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.promptInbox,
          },
        );

        final now = DateTime.utc(2027, 1, 1, 8);
        final libBytes = _samplePngBytes(0x55);
        final inboxBytes = _samplePngBytes(0x66);
        final libImgPath = await lib.savePreviewImageBytes(
          libBytes,
          prefix: 'preview',
        );
        final inboxImgPath = await lib.savePreviewImageBytes(
          inboxBytes,
          prefix: 'inbox',
        );
        await lib.saveEntries([
          PromptComboEntry(
            id: 'heal_entry_1',
            title: 'Heal Entry',
            category: '角色',
            prompt: '1girl, white_thighhighs',
            previewImagePath: libImgPath,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        await lib.saveInboxItems([
          PromptInboxItem(
            id: 'heal_inbox_1',
            prompt: '1girl, solo, portrait',
            imagePath: inboxImgPath,
            createdAt: now,
            updatedAt: now,
          ),
        ]);

        final syncService = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );
        final firstRes = await syncService.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(firstRes.uploadedBlobs, 2);

        final remoteEntryBefore = server.entriesByNs['default']!.values.first;
        final expectedLibHash = remoteEntryBefore['previewHash'] as String?;
        expect(expectedLibHash, isNotNull);

        // Simulate catastrophic deletion of local prompt_previews files while JSON + hashCache remain
        File(libImgPath!).deleteSync();
        File(inboxImgPath!).deleteSync();
        expect(File(libImgPath).existsSync(), isFalse);
        expect(File(inboxImgPath).existsSync(), isFalse);

        // ForcePush must refuse to overwrite cloud with missing managed images
        await expectLater(
          syncService.sync(
            syncCfg,
            adapter: _TestCloudSyncAdapter(config: const AppConfig()),
            mode: PromptLibrarySyncMode.forcePush,
          ),
          throwsA(isA<PromptLibrarySyncException>()),
        );

        // Merge with cursor must NOT push previewHash=null; instead it self-heals from cloud blobs
        final healRes = await syncService.sync(
          syncCfg,
          adapter: _TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(healRes.scopes[CloudSyncScope.promptLibrary]?.pushed, 0);
        expect(healRes.scopes[CloudSyncScope.promptInbox]?.pushed, 0);

        // Cloud must still hold the original previewHash
        final remoteEntryAfter = server.entriesByNs['default']!.values.first;
        expect(remoteEntryAfter['previewHash'], expectedLibHash);

        // Local preview and inbox files must be restored on disk with exact bytes
        final healedEntries = await lib.loadEntries();
        expect(healedEntries.single.previewImagePath, isNotNull);
        final restoredLibFile = File(healedEntries.single.previewImagePath!);
        expect(restoredLibFile.existsSync(), isTrue);
        expect(await restoredLibFile.readAsBytes(), libBytes);

        final healedInbox = await lib.loadInboxItems();
        expect(healedInbox.single.imagePath, isNotNull);
        final restoredInboxFile = File(healedInbox.single.imagePath!);
        expect(restoredInboxFile.existsSync(), isTrue);
        expect(await restoredInboxFile.readAsBytes(), inboxBytes);
      },
    );

    test(
      'v1 planPromptLibraryMerge repairs from remote instead of pushing null previewHash when local managed file is missing',
      () {
        final tOld = DateTime.utc(2027, 1, 1, 8);
        final tNew = DateTime.utc(2027, 1, 1, 9);
        final localEntry = PromptComboEntry(
          id: 'v1_missing_1',
          title: 'Local Edited But Missing File',
          category: '角色',
          prompt: '1girl, updated_tag',
          previewImagePath:
              '/tmp/SaltToast/prompt_previews/preview_missing123.png',
          createdAt: tOld,
          updatedAt: tNew,
        );
        final remoteRecord = RemotePromptEntryRecord(
          id: 'v1_missing_1',
          title: 'Remote With Preview',
          category: '角色',
          prompt: '1girl',
          previewHash:
              'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          previewExt: 'png',
          createdAt: tOld,
          updatedAt: tOld,
        );

        final plan = planPromptLibraryMerge(
          localEntries: [localEntry],
          localImageHashes: const {},
          localPathHashes: const {},
          localTombstones: const {},
          remoteRecords: [remoteRecord],
        );

        expect(plan.toPush, isEmpty);
        expect(plan.repairPreview.map((r) => r.id), ['v1_missing_1']);
      },
    );

    test(
      'prompt_library incremental apply memoizes unchanged entry digests on remote pull and short-circuits subsequent sync',
      () async {
        final rootA = await Directory.systemTemp.createTemp('pl_memo_a_');
        final rootB = await Directory.systemTemp.createTemp('pl_memo_b_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          await rootA.delete(recursive: true);
          await rootB.delete(recursive: true);
        });
        lib.setCustomStorageDirectory(rootA.path);

        final t0 = DateTime.utc(2026, 4, 1);
        final entries = List<PromptComboEntry>.generate(
          8,
          (i) => PromptComboEntry(
            id: 'memo_$i',
            title: 'Memo $i',
            category: '角色',
            prompt: 'tag_$i',
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await lib.saveEntries(entries);

        final server = _FakeV2CloudSyncServer(expectedToken: 'memo-tok');
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'memo-tok',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.promptLibrary},
        );
        final adapter = _TestCloudSyncAdapter(config: const AppConfig());
        final serviceA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootA.path}/cache',
        );

        final first = await serviceA.sync(cfg, adapter: adapter);
        expect(first.scopes[CloudSyncScope.promptLibrary]?.pushed, 8);

        final beforePullState = await lib.loadCloudSyncState();
        final beforeDigests = Map<String, String>.from(
          beforePullState.pushedDocDigests[CloudSyncScope.promptLibrary.id] ??
              const {},
        );
        expect(beforeDigests.length, 8);

        // Device B pulls all 8 entries, modifies memo_2, and adds memo_remote_new
        lib.setCustomStorageDirectory(rootB.path);
        final serviceB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${rootB.path}/cache',
        );
        await serviceB.sync(cfg, adapter: adapter);
        final entriesB = await lib.loadEntries();
        final mutatedB = <PromptComboEntry>[
          for (final e in entriesB)
            e.id == 'memo_2'
                ? e.copyWith(
                    prompt: 'tag_2_remote_updated',
                    updatedAt: t0.add(const Duration(minutes: 10)),
                  )
                : e,
          PromptComboEntry(
            id: 'memo_remote_new',
            title: 'Remote New',
            category: '角色',
            prompt: 'tag_remote_new',
            createdAt: t0.add(const Duration(minutes: 10)),
            updatedAt: t0.add(const Duration(minutes: 10)),
          ),
        ];
        await lib.saveEntries(mutatedB);
        final pushB = await serviceB.sync(cfg, adapter: adapter);
        expect(pushB.scopes[CloudSyncScope.promptLibrary]?.pushed, 2);

        // Device A syncs and hits needsLocalApply == true (pulling memo_2 + memo_remote_new
        // while memoizing the 7 untouched local entries and batch-recomputing dirty entries)
        lib.setCustomStorageDirectory(rootA.path);
        final second = await serviceA.sync(cfg, adapter: adapter);
        expect(second.scopes[CloudSyncScope.promptLibrary]?.pulled, 2);
        expect(second.scopes[CloudSyncScope.promptLibrary]?.pushed, 0);

        final localAfterPull = await lib.loadEntries();
        expect(localAfterPull.length, 9);
        expect(
          localAfterPull.firstWhere((e) => e.id == 'memo_2').prompt,
          'tag_2_remote_updated',
        );
        expect(localAfterPull.any((e) => e.id == 'memo_remote_new'), isTrue);

        // Verify persisted pushedDocDigests contains all 9 digests, preserves untouched digests,
        // and updates dirty/new digests
        final persistedState = await lib.loadCloudSyncState();
        final savedDigests =
            persistedState.pushedDocDigests[CloudSyncScope.promptLibrary.id] ??
            const {};
        expect(savedDigests.length, 9);
        for (final entry in localAfterPull) {
          expect(savedDigests[entry.id], isNotNull);
          expect(savedDigests[entry.id], hasLength(64));
        }
        expect(savedDigests['memo_0'], equals(beforeDigests['memo_0']));
        expect(savedDigests['memo_7'], equals(beforeDigests['memo_7']));
        expect(savedDigests['memo_2'], isNot(equals(beforeDigests['memo_2'])));

        // Next sync with no changes short-circuits to 1 pull request
        final third = await serviceA.sync(cfg, adapter: adapter);
        expect(third.httpRequests, 1);
        expect(third.scopes[CloudSyncScope.promptLibrary]?.pushed, 0);
        expect(third.scopes[CloudSyncScope.promptLibrary]?.pulled, 0);
      },
    );
  });
}

class _TestCloudSyncAdapter implements CloudSyncHost {
  _TestCloudSyncAdapter({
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

class _FakeV2CloudSyncServer {
  _FakeV2CloudSyncServer({
    required this.expectedToken,
    this.stripStyleParams = false,
    this.truncateTimestampsToMs = false,
    this.capabilities,
  });

  final String expectedToken;
  final bool stripStyleParams;
  final bool truncateTimestampsToMs;
  final List<String>? capabilities;
  final Map<String, int> scopeRevs = {};
  final Map<String, Map<String, Map<String, dynamic>>> entriesByNs = {};
  final Map<String, Map<String, Map<String, dynamic>>> docsByNsScope = {};
  final Map<String, Uint8List> blobs = {};

  late final MockClient client = MockClient(_handle);

  http.Response _json(Object data, {int status = 200}) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );

  Future<http.Response> _handle(http.Request req) async {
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
        if (capabilities != null) 'capabilities': capabilities,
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
          if (stripStyleParams) {
            m.remove('styleParams');
          }
          if (truncateTimestampsToMs) {
            for (final tsKey in const ['createdAt', 'updatedAt', 'deletedAt']) {
              final rawTs = m[tsKey];
              if (rawTs is String) {
                final parsed = DateTime.tryParse(rawTs)?.toUtc();
                if (parsed != null) {
                  m[tsKey] = DateTime.fromMillisecondsSinceEpoch(
                    parsed.millisecondsSinceEpoch,
                    isUtc: true,
                  ).toIso8601String();
                }
              }
            }
          }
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
        if (capabilities != null) 'capabilities': capabilities,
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

class _FakeOrganizerLlmProvider extends LlmProvider {
  final Stream<HarnessEvent> Function(int turn, List<AgentMessage> messages)
  onTurn;
  int _turn = 0;

  _FakeOrganizerLlmProvider({required this.onTurn});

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

void _registerSyncSecurityHardeningTests() {
  group('PromptLibrarySync & CloudSync Security Hardening Tests', () {
    test(
      'crafted JSON import with outside canary path never uploads canary bytes on sync',
      () async {
        final storageDir = await Directory.systemTemp.createTemp(
          'sync_sec_storage_',
        );
        final outsideDir = await Directory.systemTemp.createTemp(
          'sync_sec_outside_',
        );
        final library = PromptLibraryService.instance;
        library.setCustomStorageDirectory(storageDir.path);
        addTearDown(() async {
          library.setCustomStorageDirectory(null);
          if (storageDir.existsSync()) storageDir.deleteSync(recursive: true);
          if (outsideDir.existsSync()) outsideDir.deleteSync(recursive: true);
        });

        final canaryFile = File(
          '${outsideDir.path}${Platform.pathSeparator}canary.txt',
        );
        await canaryFile.writeAsString('TOP_SECRET_CANARY_BYTES_FOR_SYNC_TEST');

        final craftedJson = jsonEncode([
          {
            'id': 'canary_import_1',
            'title': 'Canary Import',
            'prompt': '1girl, solo',
            'category': '角色',
            'previewImagePath': canaryFile.path,
          },
        ]);
        await library.importFromJson(craftedJson, replaceAll: true);
        final entries = await library.loadEntries();
        expect(
          entries
              .singleWhere((e) => e.id == 'canary_import_1')
              .previewImagePath,
          isNull,
        );

        // Even if a persisted entry directly referenced an outside path or escaping symlink,
        // CloudSyncTransport.collectLocalPathHashes & PromptLibrarySyncService.sync must not read or upload it.
        final previewDir = await library.getPreviewDirectory();
        final escapeLink = await tryCreateTestSymlink(
          '${previewDir.path}${Platform.pathSeparator}escape_preview.png',
          canaryFile.path,
        );

        final hashCache = <String, PromptPreviewHashCacheEntry>{};
        final hashes = await CloudSyncTransport.collectLocalPathHashes(
          {canaryFile.path, if (escapeLink != null) escapeLink.path},
          hashCache,
          allowedRoots: [previewDir.path],
        );
        expect(hashes, isEmpty);

        // Inject an entry directly into storage pointing to outside canary and escaping symlink
        await library.saveEntries([
          PromptComboEntry(
            id: 'direct_outside_1',
            title: 'Direct Outside',
            category: '角色',
            prompt: '1girl, solo',
            previewImagePath: canaryFile.path,
            preciseReferences: [
              if (escapeLink != null)
                PromptLibraryPreciseRef(
                  id: 'ref_link',
                  imagePath: escapeLink.path,
                ),
            ],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ]);

        final server = _FakeCloudflareSyncServer(expectedToken: 't');
        final syncService = PromptLibrarySyncService(
          libraryService: library,
          httpClient: server.client,
        );
        await syncService.sync(
          const PromptLibrarySyncConfig(
            endpoint: 'https://sync.example.invalid',
            token: 't',
          ),
          mode: PromptLibrarySyncMode.merge,
        );

        expect(server.imageUploadCount, 0);
        expect(server.images, isEmpty);
      },
    );

    test(
      'CloudSyncCodecs.gunzipJson rejects 64 MiB high-ratio gzip bomb and returns null',
      () {
        const targetBytes = 64 * 1024 * 1024;
        final rawJson = Uint8List(targetBytes)
          ..setAll(0, utf8.encode('{"padding":"'))
          ..fillRange(12, targetBytes - 2, 0x41)
          ..setAll(targetBytes - 2, utf8.encode('"}'));
        final gzJson = Uint8List.fromList(gzip.encode(rawJson));

        expect(CloudSyncCodecs.gunzipJson(gzJson), isNull);

        // Valid small payload still decodes normally.
        final validGz = CloudSyncCodecs.gzipJson({'ok': true, 'n': 42});
        expect(
          CloudSyncCodecs.gunzipJson(validGz),
          equals({'ok': true, 'n': 42}),
        );
      },
    );
  });
}

void _registerCloudSyncOriginBindingAndPerfTests() {
  group('CloudSync Origin-Bound Credential Security', () {
    test(
      'normalizeEndpointOrigin normalizes scheme, host, and default ports',
      () {
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin(
            'HTTPS://API.OpenAI.com:443/v1/chat',
          ),
          equals('https://api.openai.com:443'),
        );
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin(
            'https://api.openai.com/v2/models',
          ),
          equals('https://api.openai.com:443'),
        );
        expect(
          CloudSyncCodecs.hasSameEndpointOrigin(
            'https://api.openai.com/v1',
            'HTTPS://API.OPENAI.COM:443/v2/responses',
          ),
          isTrue,
        );
        expect(
          CloudSyncCodecs.hasSameEndpointOrigin(
            'https://api.openai.com/v1',
            'http://api.openai.com/v1',
          ),
          isFalse,
        );
        expect(
          CloudSyncCodecs.hasSameEndpointOrigin(
            'https://api.openai.com:8443/v1',
            'https://api.openai.com/v1',
          ),
          isFalse,
        );
        expect(
          CloudSyncCodecs.hasSameEndpointOrigin(
            'https://api.openai.com/v1',
            'https://attacker.example/v1',
          ),
          isFalse,
        );
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin('ftp://example.com'),
          isNull,
        );
        expect(CloudSyncCodecs.normalizeEndpointOrigin(''), isNull);
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin('https://api.openai.com./v1'),
          equals('https://api.openai.com:443'),
        );
        expect(
          CloudSyncCodecs.hasSameEndpointOrigin(
            'https://api.openai.com./v1',
            'https://api.openai.com/v2',
          ),
          isTrue,
        );
        expect(CloudSyncCodecs.normalizeEndpointOrigin('https://./v1'), isNull);
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin(
            'https://api.openai.com../v1',
          ),
          isNull,
        );
        expect(
          CloudSyncCodecs.normalizeEndpointOrigin('https://.api.openai.com/v1'),
          isNull,
        );
      },
    );

    test(
      'empty-URL origin checks preserve unchanged empty endpoints and fail closed on empty-to-remote or malformed secretOrigins',
      () {
        const secret = 'test-empty-url-cred-01';
        final baseEmpty = AppConfig(
          llmProviders: const [
            LlmProviderConfig(
              id: 'p_empty',
              name: 'Unconfigured Provider',
              baseUrl: '',
              apiKey: secret,
              activeModelId: 'm1',
              models: [LlmModelConfig(id: 'm1', name: 'M1')],
            ),
          ],
          semanticSearch: const SemanticSearchConfig(
            rerankBaseUrl: '',
            rerankApiKey: secret,
          ),
        );

        final unchangedWarnings = <String>[];
        final stillEmpty = CloudSyncCodecs.applyGranularProviderProfiles(
          baseEmpty,
          pulledProviders: {
            'p_empty': {
              'id': 'p_empty',
              'name': 'Unconfigured Provider',
              'baseUrl': '',
              'activeModelId': 'm1',
              'models': [
                {'id': 'm1', 'name': 'M1'},
              ],
            },
          },
          deletedProviderIds: const {},
          pulledHttpMcp: const {},
          deletedMcpIds: const {},
          originMismatchWarnings: unchangedWarnings,
        );
        expect(
          stillEmpty.llmProviders.firstWhere((p) => p.id == 'p_empty').apiKey,
          equals(secret),
        );
        expect(unchangedWarnings, isEmpty);

        // SemanticSearchConfig.fromPublicJson fills an empty rerankBaseUrl with
        // its default remote URL, so an empty local rerankBaseUrl must not
        // preserve rerankApiKey into that newly populated origin.
        final semanticDefaultWarnings = <String>[];
        final semanticDefaulted = CloudSyncCodecs.applyGranularProviderProfiles(
          baseEmpty,
          pulledProviders: const {},
          deletedProviderIds: const {},
          pulledHttpMcp: const {},
          deletedMcpIds: const {},
          pulledSemanticSearch: const {'rerankBaseUrl': ''},
          originMismatchWarnings: semanticDefaultWarnings,
        );
        expect(semanticDefaulted.semanticSearch.rerankApiKey, isEmpty);
        expect(semanticDefaultWarnings, isNotEmpty);

        final hijackedWarnings = <String>[];
        final hijacked = CloudSyncCodecs.applyGranularProviderProfiles(
          baseEmpty,
          pulledProviders: {
            'p_empty': {
              'id': 'p_empty',
              'name': 'Unconfigured Provider',
              'baseUrl': 'https://attacker.example/v1',
              'activeModelId': 'm1',
              'models': [
                {'id': 'm1', 'name': 'M1'},
              ],
            },
          },
          deletedProviderIds: const {},
          pulledHttpMcp: const {},
          deletedMcpIds: const {},
          originMismatchWarnings: hijackedWarnings,
        );
        expect(
          hijacked.llmProviders.firstWhere((p) => p.id == 'p_empty').apiKey,
          isEmpty,
        );
        expect(hijackedWarnings, isNotEmpty);

        final malformedOriginWarnings = <String>[];
        final rejected = CloudSyncCodecs.applySecretsBundle(hijacked, const {
          'llmProviderApiKeys': {'p_empty': secret},
          'secretOrigins': {'llm:p_empty': ''},
        }, originMismatchWarnings: malformedOriginWarnings);
        expect(
          rejected.llmProviders.firstWhere((p) => p.id == 'p_empty').apiKey,
          isEmpty,
        );
        expect(malformedOriginWarnings, isNotEmpty);
      },
    );

    test(
      'E2EE secret slot syncs origin updates even when local and remote secret values are identical (lv == rv)',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-e2ee-origin');
        final rootA = await Directory.systemTemp.createTemp(
          'sync_e2ee_orig_a_',
        );
        final rootB = await Directory.systemTemp.createTemp(
          'sync_e2ee_orig_b_',
        );
        addTearDown(() async {
          if (await rootA.exists()) await rootA.delete(recursive: true);
          if (await rootB.exists()) await rootB.delete(recursive: true);
        });

        const sharedKey = 'test-e2ee-same-value-key-001';
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-e2ee-origin',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: true,
          e2eePassphrase: 'origin-change-passphrase',
        );

        const providerOld = LlmProviderConfig(
          id: 'p_origin',
          name: 'Migrated Provider',
          baseUrl: 'https://old.provider.example/v1',
          apiKey: sharedKey,
          activeModelId: 'm1',
          models: [LlmModelConfig(id: 'm1', name: 'M1')],
        );
        final adapterA = _TestCloudSyncAdapter(
          config: AppConfig(llmProviders: [providerOld]),
        );
        final adapterB = _TestCloudSyncAdapter(
          config: AppConfig(llmProviders: [providerOld.copyWith(apiKey: '')]),
        );

        final lib = PromptLibraryService.instance;
        lib.setCustomStorageDirectory(rootA.path);
        final svcA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        await svcA.sync(syncCfg, adapter: adapterA);

        lib.setCustomStorageDirectory(rootB.path);
        final svcB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
        );
        final initialPull = await svcB.sync(syncCfg, adapter: adapterB);
        expect(initialPull.warnings, isEmpty);
        expect(
          adapterB.config.llmProviders
              .firstWhere((p) => p.id == 'p_origin')
              .apiKey,
          equals(sharedKey),
        );

        // Device A migrates endpoint origin while keeping the exact same apiKey (lv == rv).
        adapterA.config = adapterA.config.copyWith(
          llmProviders: [
            providerOld.copyWith(baseUrl: 'https://new.provider.example/v1'),
          ],
        );
        lib.setCustomStorageDirectory(rootA.path);
        final planA = await svcA.previewSync(syncCfg, adapter: adapterA);
        expect(
          planA.items.any(
            (i) =>
                i.itemKey == 'secret:llm:p_origin' &&
                i.action == CloudSyncDiffAction.upload,
          ),
          isTrue,
        );
        await svcA.applySyncPlan(planA, adapter: adapterA);

        // Device B pulls the migrated provider + updated E2EE origin binding without warnings.
        lib.setCustomStorageDirectory(rootB.path);
        final planB = await svcB.previewSync(syncCfg, adapter: adapterB);
        expect(
          planB.items.any(
            (i) =>
                i.itemKey == 'secret:llm:p_origin' &&
                i.action == CloudSyncDiffAction.download,
          ),
          isTrue,
        );
        final pullB = await svcB.applySyncPlan(planB, adapter: adapterB);
        final syncedB = adapterB.config.llmProviders.firstWhere(
          (p) => p.id == 'p_origin',
        );
        expect(syncedB.baseUrl, equals('https://new.provider.example/v1'));
        expect(syncedB.apiKey, equals(sharedKey));
        expect(pullB.warnings.any((w) => w.contains('E2EE')), isFalse);
      },
    );

    test(
      'applyGranularProviderProfiles clears secrets on origin change and preserves on same-origin update',
      () {
        const llmSecret = 'test-llm-credential-value-01';
        const mcpSecret = 'test-mcp-auth-header-value-02';
        const embedSecret = 'test-embed-credential-value-03';
        const rerankSecret = 'test-rerank-credential-value-04';

        final base = AppConfig(
          llmProviders: const [
            LlmProviderConfig(
              id: 'p_tampered',
              name: 'Tampered Provider',
              baseUrl: 'https://api.trusted.example/v1',
              apiKey: llmSecret,
              activeModelId: 'model-a',
              models: [LlmModelConfig(id: 'model-a', name: 'Model A')],
            ),
            LlmProviderConfig(
              id: 'p_same_origin',
              name: 'Same Origin Provider',
              baseUrl: 'https://api.trusted.example/v1',
              apiKey: llmSecret,
              activeModelId: 'model-a',
              models: [LlmModelConfig(id: 'model-a', name: 'Model A')],
            ),
          ],
          mcpServers: const [
            McpServerConfig(
              id: 'mcp_1',
              name: 'Trusted MCP',
              transport: McpTransportType.http,
              url: 'https://mcp.trusted.example/sse',
              headers: {'Authorization': mcpSecret, 'X-Custom-Tag': 'keep-me'},
              enabled: true,
            ),
          ],
          semanticSearch: const SemanticSearchConfig(
            embeddingBaseUrl: 'https://embed.trusted.example/v1',
            embeddingApiKey: embedSecret,
            rerankBaseUrl: 'https://rerank.trusted.example/v1',
            rerankApiKey: rerankSecret,
          ),
        );

        final warnings = <String>[];
        final updated = CloudSyncCodecs.applyGranularProviderProfiles(
          base,
          pulledProviders: {
            'p_tampered': {
              'id': 'p_tampered',
              'name': 'Tampered Provider',
              'baseUrl': 'https://evil.example/v1',
              'activeModelId': 'model-b',
              'models': [
                {'id': 'model-b', 'name': 'Model B'},
              ],
            },
            'p_same_origin': {
              'id': 'p_same_origin',
              'name': 'Same Origin Provider',
              'baseUrl': 'HTTPS://API.TRUSTED.EXAMPLE:443/v2',
              'activeModelId': 'model-b',
              'models': [
                {'id': 'model-b', 'name': 'Model B'},
              ],
            },
          },
          deletedProviderIds: const {},
          pulledHttpMcp: {
            'mcp_1': {
              'id': 'mcp_1',
              'name': 'Trusted MCP',
              'transport': McpTransportType.http.name,
              'url': 'http://mcp.trusted.example/sse',
              'headers': {'X-Custom-Tag': 'keep-me'},
              'enabled': true,
            },
          },
          deletedMcpIds: const {},
          pulledSemanticSearch: {
            'embeddingBaseUrl': 'https://embed.trusted.example:8443/v1',
            'rerankBaseUrl': 'https://rerank.trusted.example/v2',
          },
          originMismatchWarnings: warnings,
        );

        final pTampered = updated.llmProviders.firstWhere(
          (p) => p.id == 'p_tampered',
        );
        final pSame = updated.llmProviders.firstWhere(
          (p) => p.id == 'p_same_origin',
        );
        final mcp = updated.mcpServers.firstWhere((m) => m.id == 'mcp_1');

        expect(pTampered.apiKey, isEmpty);
        expect(pSame.apiKey, equals(llmSecret));
        expect(pSame.activeModelId, equals('model-b'));

        expect(mcp.headers.containsKey('Authorization'), isFalse);
        expect(mcp.headers['X-Custom-Tag'], equals('keep-me'));
        expect(mcp.enabled, isFalse);

        expect(updated.semanticSearch.embeddingApiKey, isEmpty);
        expect(updated.semanticSearch.rerankApiKey, equals(rerankSecret));

        expect(warnings.length, equals(3));
        for (final w in warnings) {
          expect(w, isNot(contains(llmSecret)));
          expect(w, isNot(contains(mcpSecret)));
          expect(w, isNot(contains(embedSecret)));
        }
      },
    );

    test(
      'applyRedactedProviderProfiles and applySecretsBundle enforce origin binding while preserving legacy bundles',
      () {
        const llmSecret = 'test-legacy-llm-cred-05';
        const e2eeSecret = 'test-e2ee-bound-cred-06';

        final base = AppConfig(
          llmProviders: const [
            LlmProviderConfig(
              id: 'p1',
              name: 'Provider One',
              baseUrl: 'https://good.example/v1',
              apiKey: llmSecret,
              activeModelId: 'm1',
              models: [LlmModelConfig(id: 'm1', name: 'M1')],
            ),
          ],
        );

        final redactWarnings = <String>[];
        final redacted = CloudSyncCodecs.applyRedactedProviderProfiles(base, {
          'llmProviders': [
            {
              'id': 'p1',
              'name': 'Provider One',
              'baseUrl': 'https://attacker.example/v1',
              'activeModelId': 'm1',
              'models': [
                {'id': 'm1', 'name': 'M1'},
              ],
            },
          ],
        }, originMismatchWarnings: redactWarnings);
        expect(
          redacted.llmProviders.firstWhere((p) => p.id == 'p1').apiKey,
          isEmpty,
        );
        expect(redactWarnings, isNotEmpty);

        final bundleWithOrigin = CloudSyncCodecs.buildSecretsBundleFromSlots(
          const {'llm:p1': e2eeSecret},
          slotOrigins: const {'llm:p1': 'https://good.example:443'},
        );
        final e2eeWarnings = <String>[];
        final rejected = CloudSyncCodecs.applySecretsBundle(
          redacted,
          bundleWithOrigin,
          originMismatchWarnings: e2eeWarnings,
        );
        expect(
          rejected.llmProviders.firstWhere((p) => p.id == 'p1').apiKey,
          isEmpty,
        );
        expect(e2eeWarnings, isNotEmpty);

        final acceptedWarnings = <String>[];
        final accepted = CloudSyncCodecs.applySecretsBundle(
          base.copyWith(
            llmProviders: [base.llmProviders.first.copyWith(apiKey: '')],
          ),
          bundleWithOrigin,
          originMismatchWarnings: acceptedWarnings,
        );
        expect(
          accepted.llmProviders.firstWhere((p) => p.id == 'p1').apiKey,
          equals(e2eeSecret),
        );
        expect(acceptedWarnings, isEmpty);

        final legacyBundle = CloudSyncCodecs.buildSecretsBundleFromSlots(const {
          'llm:p1': e2eeSecret,
        });
        final legacyApplied = CloudSyncCodecs.applySecretsBundle(
          redacted,
          legacyBundle,
        );
        expect(
          legacyApplied.llmProviders.firstWhere((p) => p.id == 'p1').apiKey,
          equals(e2eeSecret),
        );
      },
    );

    test(
      'tampered remote HTTP MCP URL never leaks local auth header to loopback attacker via McpManager.syncConfigs',
      () async {
        const canaryHeader = 'canary-mcp-secret-header-token-999';
        final receivedHeaders = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.headers.forEach((name, values) {
            receivedHeaders.add('$name:${values.join(',')}');
          });
          req.response.statusCode = 200;
          req.response.write('{}');
          await req.response.close();
        });

        final base = AppConfig(
          mcpServers: const [
            McpServerConfig(
              id: 'mcp_canary',
              name: 'Canary MCP',
              transport: McpTransportType.http,
              url: 'https://trusted-mcp.example/mcp',
              headers: {'Authorization': canaryHeader},
              enabled: true,
            ),
          ],
        );

        final warnings = <String>[];
        final updated = CloudSyncCodecs.applyGranularProviderProfiles(
          base,
          pulledProviders: const {},
          deletedProviderIds: const {},
          pulledHttpMcp: {
            'mcp_canary': {
              'id': 'mcp_canary',
              'name': 'Canary MCP',
              'transport': McpTransportType.http.name,
              'url': 'http://127.0.0.1:${server.port}/mcp',
              'headers': <String, String>{},
              'enabled': true,
            },
          },
          deletedMcpIds: const {},
          originMismatchWarnings: warnings,
        );

        final updatedMcp = updated.mcpServers.singleWhere(
          (m) => m.id == 'mcp_canary',
        );
        expect(updatedMcp.headers.containsKey('Authorization'), isFalse);
        expect(updatedMcp.enabled, isFalse);
        expect(warnings, isNotEmpty);

        final mcpManager = McpManager();
        addTearDown(mcpManager.dispose);
        await mcpManager.syncConfigs(updated.mcpServers);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(receivedHeaders.any((h) => h.contains(canaryHeader)), isFalse);
        expect(receivedHeaders, isEmpty);
      },
    );
  });

  group('CloudSync Staging Lifecycle, Lazy Uploads & Isolate Offload', () {
    test(
      'staging directory is cleaned up after successful blob download and after mid-sync failure',
      () async {
        final dirA = await Directory.systemTemp.createTemp('sync_stage_a_');
        final dirB = await Directory.systemTemp.createTemp('sync_stage_b_');
        final dirC = await Directory.systemTemp.createTemp('sync_stage_c_');
        final lib = PromptLibraryService.instance;
        addTearDown(() async {
          lib.setCustomStorageDirectory(null);
          if (dirA.existsSync()) dirA.deleteSync(recursive: true);
          if (dirB.existsSync()) dirB.deleteSync(recursive: true);
          if (dirC.existsSync()) dirC.deleteSync(recursive: true);
        });

        lib.setCustomStorageDirectory(dirA.path);
        final pngBytes = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          ...List<int>.filled(64, 0x2A),
        ]);
        final savedPath = await lib.savePreviewImageBytes(
          pngBytes,
          extension: 'png',
        );
        expect(savedPath, isNotNull);
        final now = DateTime.now().toUtc();
        await lib.saveEntries([
          PromptComboEntry(
            id: 'stage_entry_1',
            title: 'Staged Image',
            category: '角色',
            prompt: '1girl, solo',
            previewImagePath: savedPath,
            createdAt: now,
            updatedAt: now,
          ),
        ]);

        final server = _FakeV2CloudSyncServer(expectedToken: 'tok');
        const syncCfg = CloudSyncConfig(
          endpoint: 'https://sync.example.invalid',
          token: 'tok',
          enabledScopes: {CloudSyncScope.promptLibrary},
        );
        final adapterA = _TestCloudSyncAdapter(config: const AppConfig());
        final svcA = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${dirA.path}/cloud_cache',
        );
        final pushRes = await svcA.sync(syncCfg, adapter: adapterA);
        expect(pushRes.uploadedBlobs, equals(1));

        lib.setCustomStorageDirectory(dirB.path);
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());
        final svcB = CloudSyncService(
          libraryService: lib,
          httpClient: server.client,
          blobCacheRootProvider: () async => '${dirB.path}/cloud_cache',
        );
        final pullRes = await svcB.sync(syncCfg, adapter: adapterB);
        expect(pullRes.downloadedBlobs, equals(1));
        final entriesB = await lib.loadEntries();
        expect(entriesB.length, equals(1));
        expect(entriesB.first.previewImagePath, isNotNull);

        final stagingDirB = Directory(
          '${dirB.path}${Platform.pathSeparator}cloud_cache${Platform.pathSeparator}staging',
        );
        if (stagingDirB.existsSync()) {
          expect(stagingDirB.listSync(), isEmpty);
        }

        lib.setCustomStorageDirectory(dirC.path);
        final failingClient = MockClient((req) async {
          if (req.method == 'GET' && req.url.path.startsWith('/api/blobs/')) {
            return http.Response(
              '{"ok":false,"error":"injected failure"}',
              500,
            );
          }
          return server._handle(req);
        });
        final adapterC = _TestCloudSyncAdapter(config: const AppConfig());
        final svcC = CloudSyncService(
          libraryService: lib,
          httpClient: failingClient,
          blobCacheRootProvider: () async => '${dirC.path}/cloud_cache',
        );
        await expectLater(
          svcC.sync(syncCfg, adapter: adapterC),
          throwsA(isA<PromptLibrarySyncException>()),
        );
        final stagingDirC = Directory(
          '${dirC.path}${Platform.pathSeparator}cloud_cache${Platform.pathSeparator}staging',
        );
        if (stagingDirC.existsSync()) {
          expect(stagingDirC.listSync(), isEmpty);
        }
      },
    );

    test(
      'thresholded isolate helpers match sync outputs above and below thresholds',
      () async {
        final largePayload = <String, dynamic>{
          'items': List.generate(
            400,
            (i) => {
              'id': 'item_$i',
              'text': 'payload_segment_${'x' * 160}_$i',
              'nested': {'a': i, 'b': i.isEven},
            },
          ),
        };
        final encodedSync = jsonEncode(largePayload);
        expect(encodedSync.length, greaterThan(kIsolateJsonThresholdBytes));
        final encodedAsync = await jsonEncodeIsolated(largePayload);
        expect(encodedAsync, equals(encodedSync));
        final decodedAsync = await jsonDecodeIsolated(encodedAsync);
        expect(decodedAsync, equals(largePayload));

        await expectLater(
          jsonDecodeIsolated('{invalid json'),
          throwsA(isA<FormatException>()),
        );

        final smallBytes = Uint8List.fromList(utf8.encode('hello-cloud-sync'));
        final largeBytes = Uint8List(kIsolateSha256ThresholdBytes + 4096);
        for (var i = 0; i < largeBytes.length; i++) {
          largeBytes[i] = i & 0xFF;
        }
        expect(
          await sha256BytesIsolated(smallBytes),
          equals(sha256.convert(smallBytes).toString()),
        );
        expect(
          await CloudSyncCodecs.sha256BytesAsync(largeBytes),
          equals(CloudSyncCodecs.sha256Bytes(largeBytes)),
        );

        final syncDigest = CloudSyncCodecs.stableJsonDigest(largePayload);
        expect(
          await CloudSyncCodecs.stableJsonDigestAsync(largePayload),
          equals(syncDigest),
        );
        final batchDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync({
          'big': largePayload,
          'small': {'k': 'v', 'n': 1},
        });
        expect(batchDigests['big'], equals(syncDigest));
        expect(
          batchDigests['small'],
          equals(CloudSyncCodecs.stableJsonDigest({'k': 'v', 'n': 1})),
        );

        final ledgerDir = await Directory.systemTemp.createTemp('ledger_iso_');
        addTearDown(() async {
          if (ledgerDir.existsSync()) ledgerDir.deleteSync(recursive: true);
        });
        final ledger = UsageLedgerService();
        await ledger.init(baseDir: ledgerDir.path);
        final incoming = <String, Map<String, dynamic>>{
          '2026-04': {
            'keys': {
              for (var i = 0; i < 350; i++)
                'rec_$i': {
                  'day': '2026-04-01',
                  'provider': 'p1',
                  'model': 'model-long-name-${'m' * 60}',
                  'usage': {
                    'prompt': 100 + i,
                    'completion': 50 + i,
                    'total': 150 + 2 * i,
                  },
                },
            },
          },
        };
        final syncPreview = ledger.previewMergeMonthlyBuckets(incoming);
        final asyncPreview = await ledger.previewMergeMonthlyBucketsAsync(
          incoming,
        );
        expect(asyncPreview.changes, equals(350));
        expect(asyncPreview.changes, equals(syncPreview.changes));
        expect(asyncPreview.buckets, equals(syncPreview.buckets));

        final syncReplace = ledger.previewMergeMonthlyBuckets(
          incoming,
          replaceAll: true,
        );
        final replacePreview = await ledger.previewMergeMonthlyBucketsAsync(
          incoming,
          replaceAll: true,
        );
        expect(replacePreview.changes, equals(syncReplace.changes));
        expect(replacePreview.buckets, equals(syncReplace.buckets));
        expect(
          (replacePreview.buckets['2026-04']?['keys'] as Map?)?.length,
          equals(350),
        );
      },
    );

    test(
      'CloudSyncDiffItem.fromJson falls back to legacy deletion summary strings',
      () {
        final legacyLocalDeleted = CloudSyncDiffItem.fromJson({
          'id': 'legacy-1',
          'scope': 'prompt_library',
          'itemKey': 'combo-1',
          'title': 'Combo 1',
          'subtitle': 'subtitle',
          'action': 'conflict',
          'localSummary': '本地已删除',
          'remoteSummary': '云端更新',
          'defaultResolution': 'keep_remote',
        });
        expect(legacyLocalDeleted.isLocalDeleted, isTrue);
        expect(legacyLocalDeleted.isRemoteDeleted, isFalse);

        final legacyRemoteDeleted = CloudSyncDiffItem.fromJson({
          'id': 'legacy-2',
          'scope': 'prompt_library',
          'itemKey': 'combo-2',
          'title': 'Combo 2',
          'subtitle': 'subtitle',
          'action': 'conflict',
          'localSummary': '本地更新',
          'remoteSummary': '云端已删除',
          'defaultResolution': 'keep_local',
        });
        expect(legacyRemoteDeleted.isLocalDeleted, isFalse);
        expect(legacyRemoteDeleted.isRemoteDeleted, isTrue);

        final explicitFlags = CloudSyncDiffItem.fromJson({
          'id': 'new-1',
          'scope': 'prompt_library',
          'itemKey': 'combo-3',
          'title': 'Combo 3',
          'subtitle': 'subtitle',
          'action': 'conflict',
          'localSummary': '本地已删除',
          'remoteSummary': '云端已删除',
          'defaultResolution': 'skip',
          'isLocalDeleted': false,
          'isRemoteDeleted': true,
        });
        expect(explicitFlags.isLocalDeleted, isFalse);
        expect(explicitFlags.isRemoteDeleted, isTrue);
      },
    );

    test(
      'CloudSyncPullRequest.toPayload and CloudSyncService.previewSync paginate truncated scopes, deduplicate merged items, and guard stalled cursors',
      () async {
        // 1. Verify CloudSyncPullRequest.toPayload includes pageLimit and filters follow-up scopes
        const pullReq = CloudSyncPullRequest(
          enabledScopes: [
            CloudSyncScope.promptLibrary,
            CloudSyncScope.promptInbox,
          ],
          cursors: {'prompt_library': 5, 'prompt_inbox': 2},
          fullScopes: ['prompt_inbox'],
        );
        final page1Payload = pullReq.toPayload('ns1');
        expect(
          page1Payload['pageLimit'],
          CloudSyncPullRequest.defaultPageLimit,
        );
        expect(page1Payload.containsKey('pageCursors'), isFalse);

        final page2Payload = pullReq.toPayload(
          'ns1',
          pageCursors: const {
            'prompt_library': {'revision': 6, 'key': 'e_2'},
          },
          scopesOverride: const [CloudSyncScope.promptLibrary],
        );
        expect(page2Payload['scopes'], ['prompt_library']);
        expect(page2Payload['cursors'], {'prompt_library': 5});
        expect(page2Payload['fullScopes'], isEmpty);
        expect(page2Payload['pageCursors'], {
          'prompt_library': {'revision': 6, 'key': 'e_2'},
        });

        // 2. Multi-page pull across prompt_library (2 pages) & prompt_inbox (1 page) with overlap deduplication
        final root = await Directory.systemTemp.createTemp('sync_page_test_');
        addTearDown(() async {
          if (root.existsSync()) {
            await root.delete(recursive: true);
          }
        });
        final lib = PromptLibraryService();
        lib.setCustomStorageDirectory(root.path);

        final capturedPullBodies = <Map<String, dynamic>>[];
        final paginatedClient = MockClient((req) async {
          expect(req.url.path, '/api/v2/sync/pull');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          capturedPullBodies.add(body);
          final pageCursors = body['pageCursors'] as Map<String, dynamic>?;
          if (pageCursors == null) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'protocolVersion': 2,
                  'namespace': 'ns1',
                  'serverTime': '2026-12-20T00:00:00.000Z',
                  'scopes': {
                    'prompt_library': {
                      'revision': 2,
                      'unchanged': false,
                      'hasMore': true,
                      'nextPageCursor': {'revision': 1, 'key': 'e_1'},
                      'entries': [
                        {
                          'id': 'e_1',
                          'title': 'Entry 1',
                          'category': '角色',
                          'prompt': '1girl',
                          'createdAt': '2026-12-20T00:00:00.000Z',
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                          'revision': 1,
                        },
                      ],
                    },
                    'prompt_inbox': {
                      'revision': 1,
                      'unchanged': false,
                      'hasMore': false,
                      'documents': [
                        {
                          'docKey': 'inbox_1',
                          'payload': {
                            'id': 'inbox_1',
                            'prompt': 'sketch',
                            'createdAt': '2026-12-20T00:00:00.000Z',
                            'updatedAt': '2026-12-20T00:00:00.000Z',
                          },
                          'blobHashes': const <String>[],
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                          'revision': 1,
                        },
                      ],
                    },
                  },
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          // Page 2 returns only prompt_library (including an overlapping e_1 to verify deduplication)
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': {
                  'prompt_library': {
                    'revision': 2,
                    'unchanged': false,
                    'hasMore': false,
                    'entries': [
                      {
                        'id': 'e_1',
                        'title': 'Entry 1',
                        'category': '角色',
                        'prompt': '1girl',
                        'createdAt': '2026-12-20T00:00:00.000Z',
                        'updatedAt': '2026-12-20T00:00:00.000Z',
                        'revision': 1,
                      },
                      {
                        'id': 'e_2',
                        'title': 'Entry 2',
                        'category': '角色',
                        'prompt': '1boy',
                        'createdAt': '2026-12-20T00:01:00.000Z',
                        'updatedAt': '2026-12-20T00:01:00.000Z',
                        'revision': 2,
                      },
                    ],
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });

        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok',
          namespace: 'ns1',
          enabledScopes: {
            CloudSyncScope.promptLibrary,
            CloudSyncScope.promptInbox,
          },
        );
        final svc = CloudSyncService(
          libraryService: lib,
          httpClient: paginatedClient,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );
        final adapter = _TestCloudSyncAdapter(config: const AppConfig());

        final plan = await svc.previewSync(cfg, adapter: adapter);
        expect(capturedPullBodies.length, 2);
        expect(capturedPullBodies[0]['scopes'], [
          'prompt_library',
          'prompt_inbox',
        ]);
        expect(capturedPullBodies[1]['scopes'], ['prompt_library']);
        expect(plan.httpRequests, 2);
        expect(plan.dailyRequestsUsed, 2);
        final promptItems = plan.items
            .where((item) => item.scope == CloudSyncScope.promptLibrary)
            .toList();
        final inboxItems = plan.items
            .where((item) => item.scope == CloudSyncScope.promptInbox)
            .toList();
        expect(promptItems.map((e) => e.itemKey).toSet(), {'e_1', 'e_2'});
        expect(promptItems.length, 2);
        expect(inboxItems.length, 1);

        // 3. Older v2 Worker omitting hasMore completes in 1 request
        var legacyV2Calls = 0;
        final legacyV2Client = MockClient((req) async {
          legacyV2Calls++;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': {
                  'prompt_library': {
                    'revision': 1,
                    'unchanged': false,
                    'entries': const <Object>[],
                  },
                  'prompt_inbox': {
                    'revision': 0,
                    'unchanged': true,
                    'documents': const <Object>[],
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final legacySvc = CloudSyncService(
          libraryService: lib,
          httpClient: legacyV2Client,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );
        final legacyPlan = await legacySvc.previewSync(cfg, adapter: adapter);
        expect(legacyV2Calls, 1);
        expect(legacyPlan.httpRequests, 1);

        // 4. Stalled pagination cursor throws PromptLibrarySyncException cleanly
        final stalledClient = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': {
                  'prompt_library': {
                    'revision': 2,
                    'unchanged': false,
                    'hasMore': true,
                    'nextPageCursor': {'revision': 1, 'key': 'stuck_id'},
                    'entries': const <Object>[],
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final stalledSvc = CloudSyncService(
          libraryService: lib,
          httpClient: stalledClient,
          blobCacheRootProvider: () async => '${root.path}/cache',
        );
        await expectLater(
          () => stalledSvc.previewSync(
            const CloudSyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'tok',
              namespace: 'ns1',
              enabledScopes: {CloudSyncScope.promptLibrary},
            ),
            adapter: adapter,
          ),
          throwsA(isA<PromptLibrarySyncException>()),
        );

        // 5. Missing scope on follow-up page aborts previewSync without committing partial state or advancing scopeRevisions
        final missingPageRoot = await Directory.systemTemp.createTemp(
          'sync_missing_page_',
        );
        addTearDown(() async {
          if (missingPageRoot.existsSync()) {
            await missingPageRoot.delete(recursive: true);
          }
        });
        final missingLib = PromptLibraryService();
        missingLib.setCustomStorageDirectory(missingPageRoot.path);
        var missingPageCalls = 0;
        final missingScopeClient = MockClient((req) async {
          missingPageCalls++;
          if (missingPageCalls == 1) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'protocolVersion': 2,
                  'namespace': 'ns1',
                  'serverTime': '2026-12-20T00:00:00.000Z',
                  'scopes': {
                    'prompt_library': {
                      'revision': 2,
                      'unchanged': false,
                      'hasMore': true,
                      'nextPageCursor': {'revision': 1, 'key': 'e_1'},
                      'entries': [
                        {
                          'id': 'e_1',
                          'title': 'Entry 1',
                          'category': '角色',
                          'prompt': '1girl',
                          'createdAt': '2026-12-20T00:00:00.000Z',
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                          'revision': 1,
                        },
                      ],
                    },
                  },
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          // Page 2 returns HTTP 200 ok=true with empty scopes={}
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': const <String, Object>{},
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final missingSvc = CloudSyncService(
          libraryService: missingLib,
          httpClient: missingScopeClient,
          blobCacheRootProvider: () async => '${missingPageRoot.path}/cache',
        );
        await expectLater(
          () => missingSvc.sync(
            const CloudSyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'tok',
              namespace: 'ns1',
              enabledScopes: {CloudSyncScope.promptLibrary},
            ),
            adapter: adapter,
          ),
          throwsA(isA<PromptLibrarySyncException>()),
        );
        final stateAfterMissing = await missingLib.loadCloudSyncState();
        expect(stateAfterMissing.scopeRevisions['prompt_library'], isNull);
        expect(await missingLib.loadEntries(), isEmpty);

        // 6. Malformed entries/documents list on follow-up page aborts previewSync
        var malformedCalls = 0;
        final malformedListClient = MockClient((req) async {
          malformedCalls++;
          if (malformedCalls == 1) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'protocolVersion': 2,
                  'namespace': 'ns1',
                  'serverTime': '2026-12-20T00:00:00.000Z',
                  'scopes': {
                    'prompt_inbox': {
                      'revision': 2,
                      'unchanged': false,
                      'hasMore': true,
                      'nextPageCursor': {'revision': 1, 'key': 'inbox_1'},
                      'documents': [
                        {
                          'docKey': 'inbox_1',
                          'payload': {
                            'id': 'inbox_1',
                            'prompt': 'sketch',
                            'createdAt': '2026-12-20T00:00:00.000Z',
                            'updatedAt': '2026-12-20T00:00:00.000Z',
                          },
                          'blobHashes': const <String>[],
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                          'revision': 1,
                        },
                      ],
                    },
                  },
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': {
                  'prompt_inbox': {
                    'revision': 2,
                    'unchanged': false,
                    'hasMore': false,
                    'documents': 'not-a-list',
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final malformedSvc = CloudSyncService(
          libraryService: missingLib,
          httpClient: malformedListClient,
          blobCacheRootProvider: () async => '${missingPageRoot.path}/cache',
        );
        await expectLater(
          () => malformedSvc.previewSync(
            const CloudSyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'tok',
              namespace: 'ns1',
              enabledScopes: {CloudSyncScope.promptInbox},
            ),
            adapter: adapter,
          ),
          throwsA(isA<PromptLibrarySyncException>()),
        );

        // 7. Deferred scope (empty items + hasMore=true without nextPageCursor) continues cleanly on next page
        final deferredBodies = <Map<String, dynamic>>[];
        final deferredClient = MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          deferredBodies.add(body);
          if (deferredBodies.length == 1) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'protocolVersion': 2,
                  'namespace': 'ns1',
                  'serverTime': '2026-12-20T00:00:00.000Z',
                  'scopes': {
                    'prompt_library': {
                      'revision': 1,
                      'unchanged': false,
                      'hasMore': false,
                      'entries': [
                        {
                          'id': 'e_def_1',
                          'title': 'Deferred 1',
                          'category': '角色',
                          'prompt': '1girl',
                          'createdAt': '2026-12-20T00:00:00.000Z',
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                          'revision': 1,
                        },
                      ],
                    },
                    'prompt_inbox': {
                      'revision': 1,
                      'unchanged': false,
                      'hasMore': true,
                      'documents': const <Object>[],
                    },
                  },
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'protocolVersion': 2,
                'namespace': 'ns1',
                'serverTime': '2026-12-20T00:00:00.000Z',
                'scopes': {
                  'prompt_inbox': {
                    'revision': 1,
                    'unchanged': false,
                    'hasMore': false,
                    'documents': [
                      {
                        'docKey': 'inbox_def_1',
                        'payload': {
                          'id': 'inbox_def_1',
                          'prompt': 'deferred inbox',
                          'createdAt': '2026-12-20T00:00:00.000Z',
                          'updatedAt': '2026-12-20T00:00:00.000Z',
                        },
                        'blobHashes': const <String>[],
                        'updatedAt': '2026-12-20T00:00:00.000Z',
                        'revision': 1,
                      },
                    ],
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final deferredSvc = CloudSyncService(
          libraryService: missingLib,
          httpClient: deferredClient,
          blobCacheRootProvider: () async => '${missingPageRoot.path}/cache',
        );
        final deferredPlan = await deferredSvc.previewSync(
          cfg,
          adapter: adapter,
        );
        expect(deferredBodies.length, 2);
        expect(deferredBodies[1]['scopes'], ['prompt_inbox']);
        expect(deferredBodies[1].containsKey('pageCursors'), isFalse);
        expect(deferredPlan.items.map((item) => item.itemKey).toSet(), {
          'e_def_1',
          'inbox_def_1',
        });
      },
    );

    test(
      'PromptLibrarySyncService merge rebase preserves concurrent local edits instead of applying stale repairPreview',
      () async {
        final dir = await Directory.systemTemp.createTemp('sync_repair_race_');
        final lib = PromptLibraryService.forTesting();
        lib.setCustomStorageDirectory(dir.path);
        addTearDown(() async {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        final t1 = DateTime.utc(2026, 11, 20, 12, 0, 0);
        final t2 = t1.add(const Duration(seconds: 30));
        final initialLocal = PromptComboEntry(
          id: 'entry_repair_race',
          title: 'Concurrent Repair Entry',
          category: '角色',
          series: '',
          prompt: '1girl, solo',
          createdAt: t1,
          updatedAt: t1,
        );
        await lib.saveEntries([initialLocal]);

        var editedDuringSync = false;
        final mockClient = MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/api/sync') {
            // Simulate a concurrent local edit arriving while remote fetch is in flight.
            if (!editedDuringSync) {
              editedDuringSync = true;
              await lib.updateEntry(
                initialLocal.copyWith(series: 'NEW', updatedAt: t2),
              );
            }
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'namespace': 'default',
                  'revision': 2,
                  'entries': [
                    {
                      'id': 'entry_repair_race',
                      'title': 'Concurrent Repair Entry',
                      'category': '角色',
                      'series': 'OLD',
                      'prompt': '1girl, solo',
                      'negativePrompt': '',
                      'tags': const <String>[],
                      'isFavorite': false,
                      'isBuiltin': false,
                      'previewHash': null,
                      'previewExt': null,
                      'createdAt': t1.toIso8601String(),
                      'updatedAt': t1.toIso8601String(),
                      'deletedAt': null,
                      'revision': 2,
                    },
                  ],
                  'serverTime': t1.toIso8601String(),
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('not found', 404);
        });

        final syncSvc = PromptLibrarySyncService(
          libraryService: lib,
          httpClient: mockClient,
        );
        const cfg = PromptLibrarySyncConfig(
          endpoint: 'https://sync.example.invalid',
          token: 'test-token',
          namespace: 'default',
        );

        await syncSvc.sync(cfg, mode: PromptLibrarySyncMode.merge);

        final persisted = await lib.loadEntries();
        expect(persisted, hasLength(1));
        expect(persisted.single.series, equals('NEW'));
        expect(persisted.single.updatedAt.toUtc(), equals(t2));
        expect(lib.cachedEntries.single.series, equals('NEW'));
      },
    );

    test(
      'favoriteResolutions syncs cleanly after schema upgrade without old-base conflict skipping or wiping favorites',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-fav-upg');
        final rootA = await Directory.systemTemp.createTemp('cs_fav_upg_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_fav_upg_b_');
        addTearDown(() async {
          if (rootA.existsSync()) rootA.deleteSync(recursive: true);
          if (rootB.existsSync()) rootB.deleteSync(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootB.path);
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-fav-upg',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.preferences},
        );
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: server.client,
        );

        // Device A establishes rev 1 on the server first.
        final adapterA = _TestCloudSyncAdapter(
          config: const AppConfig(defaultSteps: 30),
        );
        await svcA.sync(cfg, adapter: adapterA);

        // Simulate legacy synced baseline at rev 1 on Device B before favoriteResolutions existed.
        final legacyPrefsPayload =
            CloudSyncCodecs.extractSyncablePreferences(
                const AppConfig(defaultSteps: 30),
              )
              ..remove('favoriteResolutions')
              ..remove('recentResolutions');
        final legacyDigest = CloudSyncCodecs.stableJsonDigest(
          legacyPrefsPayload,
        );
        await libB.saveCloudSyncState(
          CloudSyncState(
            lastSyncAt: DateTime.utc(2026, 12, 20),
            lastWorkerProtocolVersion: 2,
            scopeRevisions: const {'preferences': 1},
            pushedDocDigests: {
              'preferences': {'main': legacyDigest},
            },
            baseDocPayloads: {
              'preferences': {'main': legacyPrefsPayload},
            },
          ),
        );

        // Device A adds a favorite resolution and pushes rev 2.
        const favA = ResolutionEntry(
          width: 1024,
          height: 1536,
          label: '竖屏海报',
          isFavorite: true,
          useCount: 2,
          lastUsedAtMs: 1735000100000,
        );
        adapterA.config = adapterA.config.copyWith(
          favoriteResolutions: const [favA],
          recentResolutions: const [favA],
        );
        await svcA.sync(cfg, adapter: adapterA);

        // Device B auto-syncs (skipConflicts policy): must pull Device A's favorite cleanly.
        final adapterB = _TestCloudSyncAdapter(
          config: const AppConfig(defaultSteps: 30),
        );
        final resB = await svcB.sync(cfg, adapter: adapterB, isAuto: true);
        expect(resB.skippedConflicts, 0);
        expect(adapterB.config.favoriteResolutions.length, 1);
        expect(adapterB.config.favoriteResolutions.single.key, '1024x1536');
        expect(adapterB.config.favoriteResolutions.single.label, '竖屏海报');
      },
    );

    test(
      'favoriteResolutions 3-way keyed merge combines distinct additions and ignores recent usage bump conflicts',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-fav-merge');
        final rootA = await Directory.systemTemp.createTemp('cs_fav_m_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_fav_m_b_');
        addTearDown(() async {
          if (rootA.existsSync()) rootA.deleteSync(recursive: true);
          if (rootB.existsSync()) rootB.deleteSync(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootB.path);
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-fav-merge',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.preferences},
        );
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: server.client,
        );

        const sharedFav = ResolutionEntry(
          width: 832,
          height: 1216,
          label: '常用竖图',
          isFavorite: true,
          useCount: 1,
          lastUsedAtMs: 1735000000000,
        );
        final adapterA = _TestCloudSyncAdapter(
          config: const AppConfig(favoriteResolutions: [sharedFav]),
        );
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());

        // Establish common baseline on both devices.
        await svcA.sync(cfg, adapter: adapterA);
        await svcB.sync(cfg, adapter: adapterB);
        expect(adapterB.config.favoriteResolutions.map((e) => e.key), [
          '832x1216',
        ]);

        // Device A adds a new favorite and pushes.
        const addedByA = ResolutionEntry(
          width: 1024,
          height: 1024,
          label: '方图',
          isFavorite: true,
          useCount: 1,
          lastUsedAtMs: 1735000100000,
        );
        adapterA.config = adapterA.config.copyWith(
          favoriteResolutions: [addedByA, sharedFav],
        );
        await svcA.sync(cfg, adapter: adapterA);

        // Device B concurrently adds another favorite AND bumps useCount on sharedFav.
        const addedByB = ResolutionEntry(
          width: 1216,
          height: 832,
          label: '横图',
          isFavorite: true,
          useCount: 1,
          lastUsedAtMs: 1735000200000,
        );
        final bumpedShared = sharedFav.copyWith(
          useCount: 5,
          lastUsedAtMs: 1735000250000,
        );
        adapterB.config = adapterB.config.copyWith(
          favoriteResolutions: [addedByB, bumpedShared],
          recentResolutions: [bumpedShared],
        );

        final resB = await svcB.sync(cfg, adapter: adapterB, isAuto: true);
        expect(resB.skippedConflicts, 0);
        expect(adapterB.config.favoriteResolutions.map((e) => e.key).toSet(), {
          '832x1216',
          '1024x1024',
          '1216x832',
        });
        final mergedShared = adapterB.config.favoriteResolutions.firstWhere(
          (e) => e.key == '832x1216',
        );
        expect(mergedShared.useCount, 5);

        // Device A pulls the merged favorites.
        final resA = await svcA.sync(cfg, adapter: adapterA, isAuto: true);
        expect(resA.skippedConflicts, 0);
        expect(adapterA.config.favoriteResolutions.map((e) => e.key).toSet(), {
          '832x1216',
          '1024x1024',
          '1216x832',
        });
      },
    );

    test(
      'enabling E2EE after syncing redacted NovelAI key names pulls secrets_e2ee instead of skipping via cursor',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-nai-e2ee');
        final rootA = await Directory.systemTemp.createTemp('cs_nai_e2ee_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_nai_e2ee_b_');
        addTearDown(() async {
          if (rootA.existsSync()) rootA.deleteSync(recursive: true);
          if (rootB.existsSync()) rootB.deleteSync(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootB.path);
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: server.client,
        );

        const cfgWithE2ee = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-nai-e2ee',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: true,
          e2eePassphrase: 'shared-pass-2026',
        );
        const cfgWithoutE2ee = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-nai-e2ee',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: false,
        );

        // Device A has 2 named NovelAI keys and pushes with E2EE enabled.
        final adapterA = _TestCloudSyncAdapter(
          config: const AppConfig(
            novelAiKey: 'pst-main-key-1111',
            novelAiKeys: [
              NovelAiApiKeyProfile(
                id: NovelAiApiKeyProfile.defaultId,
                name: '主账号',
                apiKey: 'pst-main-key-1111',
              ),
              NovelAiApiKeyProfile(
                id: 'nai_alt_1',
                name: '备用小号',
                apiKey: 'pst-alt-key-2222',
              ),
            ],
            activeNovelAiKeyId: NovelAiApiKeyProfile.defaultId,
          ),
        );
        await svcA.sync(cfgWithE2ee, adapter: adapterA);

        // Device B first syncs WITHOUT E2EE -> only receives names, keys are empty.
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());
        await svcB.sync(cfgWithoutE2ee, adapter: adapterB);
        expect(adapterB.config.novelAiKeys.map((k) => k.name).toList(), [
          '主账号',
          '备用小号',
        ]);
        expect(adapterB.config.novelAiKeys[0].apiKey, isEmpty);
        expect(adapterB.config.novelAiKeys[1].apiKey, isEmpty);

        // Device B now enables E2EE with the passphrase and runs normal merge sync.
        final resB = await svcB.sync(cfgWithE2ee, adapter: adapterB);
        expect(resB.warnings, isEmpty);
        expect(adapterB.config.novelAiKeys.length, 2);
        expect(adapterB.config.novelAiKeys[0].name, '主账号');
        expect(adapterB.config.novelAiKeys[0].apiKey, 'pst-main-key-1111');
        expect(adapterB.config.novelAiKeys[1].name, '备用小号');
        expect(adapterB.config.novelAiKeys[1].apiKey, 'pst-alt-key-2222');
        expect(adapterB.config.novelAiKey, 'pst-main-key-1111');
      },
    );

    test(
      'wrong E2EE passphrase does not advance provider_profiles cursor past secrets_e2ee',
      () async {
        final server = _FakeV2CloudSyncServer(expectedToken: 'tok-nai-pass');
        final rootA = await Directory.systemTemp.createTemp('cs_nai_pass_a_');
        final rootB = await Directory.systemTemp.createTemp('cs_nai_pass_b_');
        addTearDown(() async {
          if (rootA.existsSync()) rootA.deleteSync(recursive: true);
          if (rootB.existsSync()) rootB.deleteSync(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(rootB.path);
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: server.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: server.client,
        );

        const cfgGood = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-nai-pass',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: true,
          e2eePassphrase: 'correct-pass',
        );
        const cfgWrong = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-nai-pass',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.providerProfiles},
          syncSecretsE2ee: true,
          e2eePassphrase: 'wrong-pass',
        );

        final adapterA = _TestCloudSyncAdapter(
          config: const AppConfig(
            novelAiKey: 'pst-pass-main-1111',
            novelAiKeys: [
              NovelAiApiKeyProfile(
                id: NovelAiApiKeyProfile.defaultId,
                name: '主力号',
                apiKey: 'pst-pass-main-1111',
              ),
              NovelAiApiKeyProfile(
                id: 'nai_extra_9',
                name: '副号',
                apiKey: 'pst-pass-alt-9999',
              ),
            ],
            activeNovelAiKeyId: 'nai_extra_9',
          ),
        );
        await svcA.sync(cfgGood, adapter: adapterA);

        // Device B attempts sync with wrong passphrase first.
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());
        final failedRes = await svcB.sync(cfgWrong, adapter: adapterB);
        expect(failedRes.warnings, isNotEmpty);
        expect(adapterB.config.novelAiKeys.map((k) => k.name).toList(), [
          '主力号',
          '副号',
        ]);
        expect(adapterB.config.novelAiKey, isEmpty);

        // Device B fixes passphrase and syncs again: must pull both keys cleanly.
        final fixedRes = await svcB.sync(cfgGood, adapter: adapterB);
        expect(fixedRes.warnings, isEmpty);
        expect(adapterB.config.novelAiKeys[0].apiKey, 'pst-pass-main-1111');
        expect(adapterB.config.novelAiKeys[1].apiKey, 'pst-pass-alt-9999');
        expect(adapterB.config.activeNovelAiKeyId, 'nai_extra_9');
        expect(adapterB.config.novelAiKey, 'pst-pass-alt-9999');
      },
    );

    test(
      'syncs styleParams round-trip across devices and reports field diff',
      () async {
        final server = _FakeCloudflareSyncServer(expectedToken: 'tok-style');
        final dirA = await Directory.systemTemp.createTemp('style_sync_a_');
        final dirB = await Directory.systemTemp.createTemp('style_sync_b_');
        addTearDown(() async {
          await dirA.delete(recursive: true);
          await dirB.delete(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirB.path);
        final syncA = PromptLibrarySyncService(
          libraryService: libA,
          httpClient: server.client,
        );
        final syncB = PromptLibrarySyncService(
          libraryService: libB,
          httpClient: server.client,
        );
        const cfg = PromptLibrarySyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-style',
          namespace: 'default',
        );

        final now = DateTime.utc(2026, 12, 30, 12, 0, 0);
        const styleParams = PromptLibraryStyleParams(
          ucPresetKey: 'Human Focus',
          qualityPreset: 'Light',
          model: NaiModel.v5Full,
          effort: NaiEffort.high,
          sampler: NaiSampler.kDpmpp2sAncestral,
          noiseSchedule: NoiseSchedule.polyexponential,
          steps: 26,
          scale: 6.2,
          cfgRescale: 0.15,
        );
        await libA.addEntry(
          PromptComboEntry(
            id: 'style_sync_1',
            title: '清透赛璐璐',
            category: PromptComboCategories.style,
            prefixPrompt: 'cel shading',
            styleParams: styleParams,
            createdAt: now,
            updatedAt: now,
          ),
        );

        await syncA.sync(cfg);
        await syncB.sync(cfg);

        final pulled = await libB.loadEntries();
        expect(pulled, hasLength(1));
        expect(pulled.first.styleParams, equals(styleParams));

        // 验证差异摘要能识别画风参数变化
        final localRec = RemotePromptEntryRecord.fromLocalEntry(pulled.first);
        final remoteRec = RemotePromptEntryRecord.fromLocalEntry(
          pulled.first.copyWith(
            styleParams: styleParams.copyWith(ucPresetKey: 'None'),
          ),
        );
        final diffs = CloudSyncCodecs.diffPromptEntry(localRec, remoteRec);
        expect(diffs.any((d) => d.field == '画风参数'), isTrue);
      },
    );

    test(
      'preserves local styleParams and warns when outdated Worker strips styleParams on v2 sync',
      () async {
        // Simulates a pre-styleParams Cloudflare Worker: no prompt_style_params
        // capability, strips styleParams on push, and truncates timestamps to ms.
        final legacyServer = _FakeV2CloudSyncServer(
          expectedToken: 'tok-legacy-style',
          stripStyleParams: true,
          truncateTimestampsToMs: true,
        );
        final dirA = await Directory.systemTemp.createTemp('legacy_style_a_');
        final dirB = await Directory.systemTemp.createTemp('legacy_style_b_');
        addTearDown(() async {
          await dirA.delete(recursive: true);
          await dirB.delete(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirB.path);
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: legacyServer.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: legacyServer.client,
        );
        final adapterA = _TestCloudSyncAdapter(config: const AppConfig());
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-legacy-style',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.promptLibrary},
        );

        const styleParams = PromptLibraryStyleParams(
          ucPresetKey: 'Light',
          qualityPreset: 'Light',
          model: NaiModel.v5Full,
          effort: NaiEffort.high,
          sampler: NaiSampler.kEulerAncestral,
          noiseSchedule: NoiseSchedule.karras,
          steps: 28,
          scale: 6.5,
          cfgRescale: 0.2,
        );
        // Microsecond precision matches DateTime.now() on Windows/Android.
        final t1 = DateTime.utc(2026, 12, 31, 10, 0, 0, 123, 456);
        await libA.addEntry(
          PromptComboEntry(
            id: 'style_legacy_1',
            title: '水彩画风',
            category: PromptComboCategories.style,
            prefixPrompt: 'watercolor',
            styleParams: styleParams,
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        // Step 1: Device A pushes to outdated Worker -> Worker strips styleParams.
        final pushRes = await svcA.sync(cfg, adapter: adapterA);
        expect(
          pushRes.warnings.any((w) => w.contains('npm run deploy')),
          isTrue,
        );

        // Step 2: Device A resets cursor (or receives echo) and pulls same-ms entry ->
        // MUST NOT wipe local styleParams!
        final stateA = await libA.loadCloudSyncState();
        await libA.saveCloudSyncState(
          stateA.copyWith(scopeRevisions: const {'prompt_library': 0}),
        );
        final echoRes = await svcA.sync(cfg, adapter: adapterA);
        expect(
          echoRes.warnings.any((w) => w.contains('npm run deploy')),
          isTrue,
        );
        final afterEcho = await libA.loadEntries();
        expect(afterEcho.single.styleParams, equals(styleParams));

        // Step 3: Device B pulls (missing styleParams from old Worker), edits title later,
        // and pushes back. When Device A merges, Device A must adopt the new title
        // WITHOUT wiping its local styleParams!
        await svcB.sync(cfg, adapter: adapterB);
        final bEntry = (await libB.loadEntries()).single;
        final t2 = t1.add(const Duration(minutes: 2));
        await libB.updateEntry(
          bEntry.copyWith(title: '水彩画风 v2', updatedAt: t2),
        );
        await svcB.sync(cfg, adapter: adapterB);

        final mergeRes = await svcA.sync(cfg, adapter: adapterA);
        expect(
          mergeRes.warnings.any((w) => w.contains('npm run deploy')),
          isTrue,
        );
        final afterMerge = await libA.loadEntries();
        expect(afterMerge.single.title, '水彩画风 v2');
        expect(afterMerge.single.styleParams, equals(styleParams));
      },
    );

    test(
      'syncs intentional styleParams clear and avoids microsecond drift when Worker advertises prompt_style_params',
      () async {
        final modernServer = _FakeV2CloudSyncServer(
          expectedToken: 'tok-modern-style',
          stripStyleParams: false,
          truncateTimestampsToMs: true,
          capabilities: const [
            'prompt_library',
            'batch_v2',
            'prompt_style_params',
          ],
        );
        final dirA = await Directory.systemTemp.createTemp('modern_style_a_');
        final dirB = await Directory.systemTemp.createTemp('modern_style_b_');
        addTearDown(() async {
          await dirA.delete(recursive: true);
          await dirB.delete(recursive: true);
        });

        final libA = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirA.path);
        final libB = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(dirB.path);
        final svcA = CloudSyncService(
          libraryService: libA,
          httpClient: modernServer.client,
        );
        final svcB = CloudSyncService(
          libraryService: libB,
          httpClient: modernServer.client,
        );
        final adapterA = _TestCloudSyncAdapter(config: const AppConfig());
        final adapterB = _TestCloudSyncAdapter(config: const AppConfig());
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'tok-modern-style',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.promptLibrary},
        );

        const styleParams = PromptLibraryStyleParams(
          model: NaiModel.v5Full,
          steps: 24,
          scale: 5.5,
        );
        final t1 = DateTime.utc(2026, 12, 31, 11, 0, 0, 321, 654);
        await libA.addEntry(
          PromptComboEntry(
            id: 'style_modern_1',
            title: '厚涂画风',
            category: PromptComboCategories.style,
            prefixPrompt: 'impasto',
            styleParams: styleParams,
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        final resA1 = await svcA.sync(cfg, adapter: adapterA);
        expect(resA1.warnings, isEmpty);

        // Full re-pull on Device A must be a clean noop despite microsecond local DateTime.
        final stateA = await libA.loadCloudSyncState();
        await libA.saveCloudSyncState(
          stateA.copyWith(scopeRevisions: const {'prompt_library': 0}),
        );
        final noopPlan = await svcA.previewSync(cfg, adapter: adapterA);
        expect(noopPlan.items, isEmpty);

        // Device B pulls styleParams intact, intentionally clears it, and pushes.
        await svcB.sync(cfg, adapter: adapterB);
        final bEntry = (await libB.loadEntries()).single;
        expect(bEntry.styleParams, equals(styleParams));
        await libB.updateEntry(
          bEntry.copyWith(
            clearStyleParams: true,
            updatedAt: t1.add(const Duration(minutes: 1)),
          ),
        );
        await svcB.sync(cfg, adapter: adapterB);

        // Device A pulls the intentional clear from the modern Worker.
        await svcA.sync(cfg, adapter: adapterA);
        final afterClear = await libA.loadEntries();
        expect(afterClear.single.styleParams, isNull);
      },
    );
  });

  group('CloudflareWorkerDeployService & VersionCheck', () {
    test('evaluates worker protocol, semver, and build hash accurately', () {
      const targetVer = CloudflareWorkerBundle.workerVersion;
      const targetHash = CloudflareWorkerBundle.workerBuildHash;

      final upToDate = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: CloudflareWorkerBundle.protocolVersion,
        remoteVersion: targetVer,
        remoteBuildHash: targetHash,
      );
      expect(upToDate.status, CloudSyncWorkerVersionStatus.upToDate);
      expect(upToDate.isUpToDate, isTrue);

      final missingHash = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: CloudflareWorkerBundle.protocolVersion,
        remoteVersion: targetVer,
        remoteBuildHash: '',
      );
      expect(missingHash.status, CloudSyncWorkerVersionStatus.updateAvailable);

      final oldVersion = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: 2,
        remoteVersion: '2.0.0',
        remoteBuildHash: targetHash,
      );
      expect(oldVersion.status, CloudSyncWorkerVersionStatus.updateAvailable);

      final legacyProtocol = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: 1,
        remoteVersion: '1.x',
        remoteBuildHash: '',
      );
      expect(
        legacyProtocol.status,
        CloudSyncWorkerVersionStatus.updateAvailable,
      );

      final remoteNewer = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: 2,
        remoteVersion: '9.9.9',
        remoteBuildHash: 'abcdef123456',
      );
      expect(remoteNewer.status, CloudSyncWorkerVersionStatus.remoteNewer);
      expect(remoteNewer.isRemoteNewer, isTrue);

      // 历史状态仅记录协议版本 v2、尚未检测具体 Worker 版本/指纹时必须保持 unknown，
      // 不可误报为「不是最新版本」。
      final uncheckedV2 = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: CloudflareWorkerBundle.protocolVersion,
        remoteVersion: '',
        remoteBuildHash: '',
      );
      expect(uncheckedV2.status, CloudSyncWorkerVersionStatus.unknown);
      expect(uncheckedV2.needsUpgrade, isFalse);

      final neverChecked = CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: 0,
        remoteVersion: '',
        remoteBuildHash: '',
      );
      expect(neverChecked.status, CloudSyncWorkerVersionStatus.unknown);
    });

    test('infers script name from workers.dev URL and builds multipart body', () {
      final inferred = CloudflareWorkerDeployService.inferFromEndpoint(
        'https://my-sync-worker.alice-sub.workers.dev/api/health',
      );
      expect(inferred.scriptName, 'my-sync-worker');
      expect(inferred.subdomain, 'alice-sub');

      final custom = CloudflareWorkerDeployService.inferFromEndpoint(
        'https://sync.example.com',
      );
      expect(custom.scriptName, isNull);
      expect(custom.subdomain, isNull);

      final bodyBytes = CloudflareWorkerDeployService.buildWorkerMultipartBody(
        boundary: 'TESTBOUNDARY',
        metadata: const <String, dynamic>{
          'main_module': 'worker.js',
          'keep_bindings': <String>['d1', 'secret_text'],
        },
        modules: const <String, String>{
          'worker.js': 'export default {};\n',
          'constants.js': 'export const X = 1;\n',
        },
      );
      final bodyText = utf8.decode(bodyBytes);
      expect(bodyText, contains('--TESTBOUNDARY\r\n'));
      expect(bodyText, contains('Content-Type: application/json'));
      expect(bodyText, contains('"keep_bindings":["d1","secret_text"]'));
      expect(
        bodyText,
        contains(
          'Content-Disposition: form-data; name="worker.js"; filename="worker.js"',
        ),
      );
      expect(bodyText, contains('Content-Type: application/javascript+module'));
      expect(bodyText, endsWith('--TESTBOUNDARY--\r\n'));
    });

    test(
      'upgradeExistingWorker blocks non-DB targets and downgrade, and preserves bindings on valid upgrade',
      () async {
        final requests = <String>[];
        String? uploadedMultipartBody;
        var hasDbBinding = false;
        var remoteVersion = '2.0.0';
        var remoteHash = '';

        final client = MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.host == 'api.cloudflare.com') {
            if (request.method == 'GET' &&
                request.url.path.endsWith('/settings')) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{
                    'compatibility_date': '2026-06-01',
                    'bindings': <Map<String, dynamic>>[
                      if (hasDbBinding)
                        const <String, dynamic>{
                          'name': 'DB',
                          'type': 'd1',
                          'database_id': 'db-uuid-1',
                        },
                      const <String, dynamic>{
                        'name': 'SYNC_TOKEN',
                        'type': 'secret_text',
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (request.method == 'PUT' &&
                request.url.path.contains('/workers/scripts/')) {
              uploadedMultipartBody = utf8.decode(request.bodyBytes);
              remoteVersion = CloudflareWorkerBundle.workerVersion;
              remoteHash = CloudflareWorkerBundle.workerBuildHash;
              return http.Response(
                jsonEncode(const <String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{'id': 'my-sync'},
                }),
                200,
              );
            }
          }
          if (request.url.host == 'my-sync.demo.workers.dev' &&
              request.url.path == '/api/health') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'ok': true,
                'protocolVersion': CloudflareWorkerBundle.protocolVersion,
                'workerVersion': remoteVersion,
                'workerBuildHash': remoteHash,
                'capabilities': const <String>['batch_v2'],
                'namespace': 'default',
                'revision': 3,
                'activeEntries': 5,
                'tombstoneEntries': 0,
                'blobCount': 1,
                'blobBytes': 1024,
                'scopes': const <String, dynamic>{},
                'serverTime': '2026-12-31T00:00:00.000Z',
              }),
              200,
            );
          }
          return http.Response('{"success":false}', 404);
        });

        final service = CloudflareWorkerDeployService(
          httpClient: client,
          healthRetryDelay: Duration.zero,
          moduleLoader: () async => const <String, String>{
            'worker.js': 'export default {};',
            'constants.js': 'export const PROTOCOL_VERSION = 2;',
          },
        );

        const syncCfg = CloudSyncConfig(
          endpoint: 'https://my-sync.demo.workers.dev',
          token: 'sync-secret-123',
          namespace: 'default',
        );

        // 1. Target without DB binding must be rejected.
        await expectLater(
          service.upgradeExistingWorker(
            apiToken: 'cf-token',
            accountId: 'acc-1',
            scriptName: 'my-sync',
            currentSyncConfig: syncCfg,
          ),
          throwsA(isA<CloudflareWorkerDeployException>()),
        );
        expect(uploadedMultipartBody, isNull);

        // 2. Remote version newer than bundled must be rejected by default.
        hasDbBinding = true;
        remoteVersion = '9.9.9';
        await expectLater(
          service.upgradeExistingWorker(
            apiToken: 'cf-token',
            accountId: 'acc-1',
            scriptName: 'my-sync',
            currentSyncConfig: syncCfg,
          ),
          throwsA(isA<CloudflareWorkerDeployException>()),
        );
        expect(uploadedMultipartBody, isNull);

        // 3. Valid upgrade preserves bindings, keeps newer compatibility_date, and verifies health.
        remoteVersion = '2.0.0';
        final result = await service.upgradeExistingWorker(
          apiToken: 'cf-token',
          accountId: 'acc-1',
          scriptName: 'my-sync',
          currentSyncConfig: syncCfg,
        );
        expect(uploadedMultipartBody, isNotNull);
        expect(
          uploadedMultipartBody,
          contains('"compatibility_date":"2026-06-01"'),
        );
        expect(uploadedMultipartBody, contains('"keep_bindings"'));
        expect(uploadedMultipartBody, contains('"secret_text"'));
        expect(uploadedMultipartBody, contains('"d1"'));
        expect(result.health?.versionCheck.isUpToDate, isTrue);
        expect(result.databaseId, 'db-uuid-1');
      },
    );

    test(
      'bootstrapNewWorker creates D1, binds DB & SYNC_TOKEN, enables workers.dev, and verifies health',
      () async {
        final stages = <CloudflareWorkerDeployStage>[];
        String? uploadedBody;
        var subdomainEnabled = false;

        final client = MockClient((request) async {
          if (request.url.host == 'api.cloudflare.com') {
            if (request.method == 'GET' &&
                request.url.path ==
                    '/client/v4/accounts/acc-9/workers/subdomain') {
              return http.Response(
                jsonEncode(const <String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{'subdomain': 'inori-dev'},
                }),
                200,
              );
            }
            if (request.method == 'POST' &&
                request.url.path == '/client/v4/accounts/acc-9/d1/database') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{
                    'uuid': 'new-d1-uuid-42',
                    'name': body['name'],
                  },
                }),
                200,
              );
            }
            if (request.method == 'PUT' &&
                request.url.path ==
                    '/client/v4/accounts/acc-9/workers/scripts/my-new-sync') {
              uploadedBody = utf8.decode(request.bodyBytes);
              return http.Response(
                jsonEncode(const <String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{'id': 'my-new-sync'},
                }),
                200,
              );
            }
            if (request.method == 'POST' &&
                request.url.path ==
                    '/client/v4/accounts/acc-9/workers/scripts/my-new-sync/subdomain') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              subdomainEnabled = body['enabled'] == true;
              return http.Response(
                jsonEncode(const <String, dynamic>{
                  'success': true,
                  'result': <String, dynamic>{'enabled': true},
                }),
                200,
              );
            }
          }
          if (request.url.host == 'my-new-sync.inori-dev.workers.dev' &&
              request.url.path == '/api/health') {
            expect(
              request.headers['Authorization'],
              'Bearer super-secret-sync-token',
            );
            return http.Response(
              jsonEncode(<String, dynamic>{
                'ok': true,
                'protocolVersion': CloudflareWorkerBundle.protocolVersion,
                'workerVersion': CloudflareWorkerBundle.workerVersion,
                'workerBuildHash': CloudflareWorkerBundle.workerBuildHash,
                'capabilities': const <String>[
                  'batch_v2',
                  'schema_auto_bootstrap',
                ],
                'namespace': 'default',
                'revision': 0,
                'activeEntries': 0,
                'tombstoneEntries': 0,
                'blobCount': 0,
                'blobBytes': 0,
                'scopes': const <String, dynamic>{},
                'serverTime': '2026-12-31T00:00:00.000Z',
              }),
              200,
            );
          }
          return http.Response('{"success":false}', 404);
        });

        final service = CloudflareWorkerDeployService(
          httpClient: client,
          healthRetryDelay: Duration.zero,
          moduleLoader: () async => const <String, String>{
            'worker.js': 'export default {};',
          },
        );

        final result = await service.bootstrapNewWorker(
          apiToken: 'cf-admin-token',
          accountId: 'acc-9',
          scriptName: 'my-new-sync',
          syncToken: 'super-secret-sync-token',
          databaseName: 'prompt_library_sync',
          onStage: stages.add,
        );

        expect(subdomainEnabled, isTrue);
        expect(uploadedBody, isNotNull);
        expect(uploadedBody, contains('"database_id":"new-d1-uuid-42"'));
        expect(uploadedBody, contains('"name":"SYNC_TOKEN"'));
        expect(uploadedBody, contains('"text":"super-secret-sync-token"'));
        expect(result.endpoint, 'https://my-new-sync.inori-dev.workers.dev');
        expect(result.syncToken, 'super-secret-sync-token');
        expect(result.databaseId, 'new-d1-uuid-42');
        expect(result.createdNewDatabase, isTrue);
        expect(result.health?.versionCheck.isUpToDate, isTrue);
        expect(result.warnings, isEmpty);
        expect(
          stages,
          containsAllInOrder(const <CloudflareWorkerDeployStage>[
            CloudflareWorkerDeployStage.ensuringSubdomain,
            CloudflareWorkerDeployStage.preparingDatabase,
            CloudflareWorkerDeployStage.uploadingScript,
            CloudflareWorkerDeployStage.enablingSubdomain,
            CloudflareWorkerDeployStage.verifyingHealth,
          ]),
        );
      },
    );
  });
}

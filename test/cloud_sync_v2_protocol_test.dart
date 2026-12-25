import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_preview_planner.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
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

import 'helpers/prompt_library_sync_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
        final samplePng = sampleSyncPngBytes(0x77);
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

    test(
      'CloudSyncService v2 batch syncs all 7 new scopes across devices, short-circuits unchanged sync to 1 HTTP request, honors scope selection and daily budget guard',
      () async {
        final server = FakeV2CloudSyncServer(expectedToken: 'v2-token');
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
          sampleSyncPngBytes(0x41),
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

        final adapterA = TestCloudSyncAdapter(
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
        final adapterB = TestCloudSyncAdapter(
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
        final server = FakeV2CloudSyncServer(expectedToken: 'big-ledger-tok');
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
          adapter: TestCloudSyncAdapter(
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
          adapter: TestCloudSyncAdapter(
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
        final server = FakeV2CloudSyncServer(expectedToken: 'tok-bidi');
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

        final pcAdapter = TestCloudSyncAdapter(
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

        final phoneAdapter = TestCloudSyncAdapter(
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
        final server = FakeV2CloudSyncServer(expectedToken: 'tok-e2ee');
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

        final pcAdapter = TestCloudSyncAdapter(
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
        final phoneAdapter = TestCloudSyncAdapter(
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
        final server = FakeV2CloudSyncServer(expectedToken: 'tok-conflict');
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
        final pcAdapter = TestCloudSyncAdapter(
          config: AppConfig(presets: [...BuiltinPresets.all, basePreset]),
        );
        final phoneAdapter = TestCloudSyncAdapter(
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
        final server = FakeV2CloudSyncServer(expectedToken: 'tok-legacy');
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
        final phoneAdapter = TestCloudSyncAdapter(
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

        final server = FakeV2CloudSyncServer(expectedToken: 'inc-token');
        final adapter = TestCloudSyncAdapter(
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

        final server = FakeV2CloudSyncServer(expectedToken: 'att-token');
        final adapter = TestCloudSyncAdapter(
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

        final innerServer = FakeV2CloudSyncServer(expectedToken: 'conc-tok');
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
            return await innerServer.handleRequest(req);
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
          adapter: TestCloudSyncAdapter(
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
          adapter: TestCloudSyncAdapter(config: const AppConfig()),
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

        final innerServer = FakeCloudflareSyncServer(expectedToken: 'v1-tok');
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
            return await innerServer.handleRequest(req);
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

        final server = FakeV2CloudSyncServer(expectedToken: 'scope-tok');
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
          adapter: TestCloudSyncAdapter(config: configA),
        );

        // Device B previews and applies all 4 scopes concurrently
        lib.setCustomStorageDirectory(rootB.path);
        final adapterB = TestCloudSyncAdapter(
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
          adapter: TestCloudSyncAdapter(config: configAWithStale),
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
          adapter: TestCloudSyncAdapter(config: configADeleted),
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

        final server = FakeV2CloudSyncServer(expectedToken: 'img-race-tok');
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
          sampleSyncPngBytes(0x11),
          prefix: 'preview',
        );
        final libImg2 = await lib.savePreviewImageBytes(
          sampleSyncPngBytes(0x22),
          prefix: 'preview',
        );
        final inboxImg1 = await lib.savePreviewImageBytes(
          sampleSyncPngBytes(0x33),
          prefix: 'inbox',
        );
        final inboxImg2 = await lib.savePreviewImageBytes(
          sampleSyncPngBytes(0x44),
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
          adapter: TestCloudSyncAdapter(config: const AppConfig()),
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
          adapter: TestCloudSyncAdapter(config: const AppConfig()),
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
          adapter: TestCloudSyncAdapter(config: const AppConfig()),
        );
        expect(nextRes.httpRequests, 1);
        expect(nextRes.scopes[CloudSyncScope.promptLibrary]?.pushed, 0);
        expect(nextRes.scopes[CloudSyncScope.promptInbox]?.pushed, 0);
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

        final server = FakeV2CloudSyncServer(expectedToken: 'memo-tok');
        const cfg = CloudSyncConfig(
          endpoint: 'https://sync.example.com',
          token: 'memo-tok',
          namespace: 'default',
          enabledScopes: {CloudSyncScope.promptLibrary},
        );
        final adapter = TestCloudSyncAdapter(config: const AppConfig());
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/app_diagnostics_service.dart';
import 'package:novelai_harness/data/services/config/config_secret_coordinator.dart';
import 'package:novelai_harness/data/services/config/config_storage_keys.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:novelai_harness/ui/features/settings/widgets/models_settings_tab.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_config_service.dart';
import 'helpers/in_memory_secret_store.dart';

typedef _InMemorySecretStore = InMemorySecretStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  late Map<String, Object> stored;
  late List<String> writes;
  late ConfigService service;
  Completer<void>? blocker;
  var failNextWrite = false;

  setUp(() {
    SharedPreferences.resetStatic();
    stored = {};
    writes = [];
    service = ConfigService.forTesting();
    blocker = null;
    failNextWrite = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method.startsWith('getAll')) return stored;
          final args = call.arguments as Map<Object?, Object?>;
          final key = args['key']! as String;
          writes.add(key);
          await blocker?.future;
          if (failNextWrite) {
            failNextWrite = false;
            return false;
          }
          if (call.method == 'remove') {
            stored.remove(key);
          } else {
            stored[key] = args['value']!;
          }
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test('重复保存相同配置零写入，只改一步数仅写一个字段', () async {
    const config = AppConfig();
    await service.saveConfig(config);
    expect(writes.length, greaterThan(50));
    writes.clear();
    await service.saveConfig(config);
    expect(writes, isEmpty);

    await service.saveConfig(config.copyWith(defaultSteps: 19));
    expect(writes, ['flutter.novelai_steps']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('novelai_steps'), 19);
  });

  test('onboardingCompleted 默认 false，置 true 仅写入单键并可持久化往返', () async {
    final initial = await service.loadConfigTolerant();
    expect(initial.onboardingCompleted, isFalse);

    await service.saveConfig(initial);
    writes.clear();

    final completed = initial.copyWith(onboardingCompleted: true);
    await service.saveConfig(completed);
    expect(writes, ['flutter.${ConfigStorageKeys.onboardingCompleted}']);

    final reloaded = await service.loadConfigTolerant();
    expect(reloaded.onboardingCompleted, isTrue);
  });

  test('studioTourCompleted 默认 false，置 true 仅写入单键并可持久化往返', () async {
    final initial = await service.loadConfigTolerant();
    expect(initial.studioTourCompleted, isFalse);

    await service.saveConfig(initial);
    writes.clear();

    final completed = initial.copyWith(studioTourCompleted: true);
    await service.saveConfig(completed);
    expect(writes, ['flutter.${ConfigStorageKeys.studioTourCompleted}']);

    final reloaded = await service.loadConfigTolerant();
    expect(reloaded.studioTourCompleted, isTrue);
  });

  test('空强调色删除旧值，已为空时不重复删除', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('novelai_accent_seed_color', '#123456');
    await service.saveConfig(const AppConfig());
    expect(prefs.containsKey('novelai_accent_seed_color'), isFalse);
    writes.clear();
    await service.saveConfig(const AppConfig());
    expect(writes, isEmpty);
  });

  test('自定义背景色模式持久化往返与清空删除零冗余写入', () async {
    final custom = const AppConfig().copyWith(
      backgroundMode: AppBackgroundMode.custom,
      customLightBackgroundColor: '#F6F0E4',
      customDarkBackgroundColor: '#131822',
    );
    await service.saveConfig(custom);
    final loaded = await service.loadConfigTolerant();
    expect(loaded.backgroundMode, AppBackgroundMode.custom);
    expect(loaded.customLightBackgroundColor, '#F6F0E4');
    expect(loaded.customDarkBackgroundColor, '#131822');

    writes.clear();
    await service.saveConfig(custom);
    expect(writes, isEmpty);

    final cleared = custom.copyWith(
      backgroundMode: AppBackgroundMode.defaultNotion,
      clearCustomLightBackgroundColor: true,
      clearCustomDarkBackgroundColor: true,
    );
    await service.saveConfig(cleared);
    final reloaded = await service.loadConfigTolerant();
    expect(reloaded.backgroundMode, AppBackgroundMode.defaultNotion);
    expect(reloaded.customLightBackgroundColor, isNull);
    expect(reloaded.customDarkBackgroundColor, isNull);
  });

  test('并行提交配置按调用顺序完成，旧快照不会覆盖新值', () async {
    await service.saveConfig(const AppConfig());
    writes.clear();
    blocker = Completer<void>();
    final first = service.saveConfig(
      const AppConfig().copyWith(defaultSteps: 17, defaultScale: 4),
    );
    final second = service.saveConfig(
      const AppConfig().copyWith(defaultSteps: 21, defaultScale: 6),
    );
    await Future<void>.delayed(Duration.zero);
    expect(writes, hasLength(1));
    blocker!.complete();
    await Future.wait([first, second]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('novelai_steps'), 21);
    expect(prefs.getDouble('novelai_scale'), 6);
  });

  test('写入失败不会被乐观缓存跳过，再次提交可重试', () async {
    const config = AppConfig();
    await service.saveConfig(config);
    writes.clear();
    failNextWrite = true;
    final changed = config.copyWith(defaultSteps: 19);
    await expectLater(service.saveConfig(changed), throwsStateError);
    // setter 已更新内存缓存，但磁盘模拟仍为旧值。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('novelai_steps'), 19);
    expect(stored['flutter.novelai_steps'], config.defaultSteps);
    await service.saveConfig(changed);
    expect(stored['flutter.novelai_steps'], 19);
    expect(writes, ['flutter.novelai_steps', 'flutter.novelai_steps']);
  });

  test('重复保存 UI 缩放与窗口状态不重写偏好文件', () async {
    await service.saveUiZoom(1.2);
    await service.saveWindowState(
      width: 1280,
      height: 800,
      posX: 100,
      posY: 200,
    );
    writes.clear();
    await service.saveUiZoom(1.2);
    await service.saveWindowState(
      width: 1280,
      height: 800,
      posX: 100,
      posY: 200,
    );
    await service.saveWindowMaximized(false);
    expect(writes, isEmpty);
  });

  test('重复保存相同工作台参数快照零写入', () async {
    const generation = NaiGenerationParams(prompt: '1girl, white stockings');
    const inpaint = InpaintParams(strength: 0.72);
    await service.saveStudioParameters(generation, inpaint);
    expect(writes, ['flutter.novelai_studio_parameters']);
    writes.clear();
    await service.saveStudioParameters(generation, inpaint);
    expect(writes, isEmpty);
  });

  test('MobileDockConfig 支持模式原地切换、排序/显隐与 ConfigService 持久化往返', () async {
    const initial = MobileDockConfig();
    expect(initial.isDefault, isTrue);
    expect(initial.hiddenItems, isEmpty);

    // 1. 切换为平铺展开模式：原地将 composer 展开为 prompts / parameters / reference
    final expanded = initial.withComposerMode(MobileDockComposerMode.expanded);
    expect(expanded.composerMode, MobileDockComposerMode.expanded);
    expect(expanded.items.take(3).toList(), [
      MobileDockItem.prompts,
      MobileDockItem.parameters,
      MobileDockItem.reference,
    ]);

    // 2. 隐藏导入图片并将参考移到最前
    final customized = expanded
        .removeItem(MobileDockItem.importImage)
        .moveItem(2, 0);
    expect(customized.items.first, MobileDockItem.reference);
    expect(customized.hiddenItems, [MobileDockItem.importImage]);

    // 3. 切回合并长按模式：原地将首个创作项折叠为 composer，保留导入图片隐藏状态
    final backToMerged = customized.withComposerMode(
      MobileDockComposerMode.merged,
    );
    expect(backToMerged.items.first, MobileDockItem.composer);
    expect(backToMerged.hiddenItems, [MobileDockItem.importImage]);

    // 4. 持久化往返
    final base = await service.loadConfig();
    await service.saveConfig(base.copyWith(mobileDockConfig: customized));
    final reloaded = await service.loadConfig();
    expect(reloaded.mobileDockConfig, customized);
  });

  group('SecretStore 安全存储与旧明文迁移', () {
    test('损坏的 MCP 密钥映射不能通过异常原文进入日志和诊断导出', () {
      DiagnosticLogger.clearEntries();
      addTearDown(DiagnosticLogger.clearEntries);
      const marker = 'PRIVATE_CANARY_VALUE';
      ConfigSecretCoordinator.parseSecretStringMap(
        '{"CUSTOM_HEADER":"$marker"',
      );
      final entries = DiagnosticLogger.entries;
      expect(entries.single.operation, 'parseSecretStringMap');
      final service = AppDiagnosticsService.instance;
      for (final output in [
        entries.single.formattedLine,
        service.formatPlainText(
          runtimeMetadata: const {},
          snapshot: null,
          logs: entries,
        ),
        service.formatJson(
          runtimeMetadata: const {},
          snapshot: null,
          logs: entries,
        ),
      ]) {
        expect(output, isNot(contains(marker)));
      }
    });

    test('配置文件访问异常的日志和堆栈不含带空格的用户目录名', () {
      DiagnosticLogger.clearEntries();
      addTearDown(DiagnosticLogger.clearEntries);
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'loadLocalPiNovelAiJson',
        error: const FileSystemException(
          'denied',
          r'C:\Users\Demo Person\.pi\agent\novelai.json',
        ),
        stackTrace: StackTrace.fromString(
          'at file:///Users/Demo Person/src/app.dart',
        ),
      );
      final entry = DiagnosticLogger.entries.single;
      expect(entry.formattedLine, contains(r'~\.pi\agent\novelai.json'));
      expect(entry.stackTracePreview, isNot(contains('Person')));
    });

    test('DiagnosticLogger.sanitize 脱敏扩展凭据头、URL 凭据、查询密钥并保留路径定界符', () {
      const sample =
          'x-goog-api-key: SECRET_GOOG_123\n'
          'proxy-authorization: Basic PROXY_SECRET_456\n'
          'cookie: session=COOKIE_SECRET_789\n'
          'set-cookie: sid=SET_COOKIE_000\n'
          'x-auth-token: AUTH_TOK_999\n'
          'https://alice:SUPER_PASS@proxy.example.com/v1?key=CUSTOM_QKEY_1&foo=bar\n'
          'normal text key: keep_this_value\n'
          "PathNotFoundException: 'C:\\Users\\Demo Person\\.pi\\agent\\novelai.json', (file:///Users/Demo Person/cfg.json)";

      final sanitized = DiagnosticLogger.sanitize(sample);
      expect(sanitized, isNot(contains('SECRET_GOOG_123')));
      expect(sanitized, isNot(contains('PROXY_SECRET_456')));
      expect(sanitized, isNot(contains('COOKIE_SECRET_789')));
      expect(sanitized, isNot(contains('SET_COOKIE_000')));
      expect(sanitized, isNot(contains('AUTH_TOK_999')));
      expect(sanitized, isNot(contains('SUPER_PASS')));
      expect(sanitized, isNot(contains('CUSTOM_QKEY_1')));
      expect(sanitized, contains('https://[REDACTED]@proxy.example.com/v1'));
      expect(sanitized, contains('?key=[REDACTED]&foo=bar'));
      expect(sanitized, contains('normal text key: keep_this_value'));
      expect(sanitized, contains(r"'~\.pi\agent\novelai.json',"));
      expect(sanitized, contains('(file://~/cfg.json)'));
      expect(sanitized, isNot(contains('Demo Person')));

      final jsonSanitized = DiagnosticLogger.sanitize(
        '{"x-goog-api-key":"G1","proxy-authorization":"P1","cookie":"C1","set-cookie":"S1","x-auth-token":"A1"}',
      );
      for (final secret in ['G1', 'P1', 'C1', 'S1', 'A1']) {
        expect(jsonSanitized, isNot(contains('"$secret"')));
      }

      final formatErr = DiagnosticLogger.sanitizeError(
        const FormatException('bad json', '{"x-goog-api-key":"LEAK"}', 12),
      );
      expect(formatErr, 'FormatException (offset 12)');
      expect(formatErr, isNot(contains('LEAK')));
    });

    test('DiagnosticLogger.sanitize 完整脱敏多字段 Cookie、含单引号用户名且重复脱敏不产生多余方括号', () {
      const sample =
          'Cookie: mode="day"; sid=QUOTED_TAIL_1\n'
          'Set-Cookie: sid="QUOTED_VALUE_2"; Path=/\n'
          'Cookie: session=COOKIE_A_111; csrf=COOKIE_B_222; pref=COOKIE_C_333\n'
          'Set-Cookie: sid=SET_A_444; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; HttpOnly\n'
          'x-goog-api-key: SECRET_GOOG_555\n'
          'proxy-authorization: Basic PROXY_SECRET_666\n'
          'x-auth-token: AUTH_TOK_777\n'
          'token=KV_SECRET_888&ok=1\n'
          r"C:\Users\O'Connor\.pi\agent\novelai.json"
          '\n'
          r"PathNotFoundException: 'C:\Users\O'Connor\.pi\agent\novelai.json', 'C:\Users\D'Angelo'"
          '\n'
          "file:///Users/D'Angelo/Documents/app.log\n"
          "/home/jane's-laptop/workspace";

      final once = DiagnosticLogger.sanitize(sample);
      for (final secret in [
        'QUOTED_TAIL_1',
        'QUOTED_VALUE_2',
        'COOKIE_A_111',
        'COOKIE_B_222',
        'COOKIE_C_333',
        'SET_A_444',
        'SECRET_GOOG_555',
        'PROXY_SECRET_666',
        'AUTH_TOK_777',
        'KV_SECRET_888',
        "O'Connor",
        'Connor',
        "D'Angelo",
        'Angelo',
        "jane's-laptop",
      ]) {
        expect(once, isNot(contains(secret)));
      }
      expect(once, contains('Cookie: [REDACTED]'));
      expect(once, contains('Set-Cookie: [REDACTED]'));
      expect(once, contains('x-goog-api-key: [REDACTED]'));
      expect(once, contains('proxy-authorization: [REDACTED]'));
      expect(once, contains('x-auth-token: [REDACTED]'));
      expect(once, contains('token=[REDACTED]&ok=1'));
      expect(once, isNot(contains('[REDACTED]]')));
      expect(once, contains(r'~\.pi\agent\novelai.json'));
      expect(once, contains(r"'~\.pi\agent\novelai.json', '~'"));
      expect(once, contains('file://~/Documents/app.log'));
      expect(once, contains('~/workspace'));

      // 重复脱敏必须幂等，不能产生多余的 `]`
      final twice = DiagnosticLogger.sanitize(once);
      final thrice = DiagnosticLogger.sanitize(twice);
      expect(twice, once);
      expect(thrice, once);
      expect(thrice, isNot(contains('[REDACTED]]')));

      // JSON 转义双反斜杠 Windows 路径脱敏并保持合法 JSON 引号与幂等性
      const jsonPathSample =
          r'{"path":"C:\\Users\\Alice\\cfg.json","alt":"C:\\Users\\O'
          "'"
          r'Connor\\workspace","leaf":"C:\\Users\\Bob"}';
      final sanitizedJsonPath = DiagnosticLogger.sanitize(jsonPathSample);
      expect(sanitizedJsonPath, isNot(contains('Alice')));
      expect(sanitizedJsonPath, isNot(contains("O'Connor")));
      expect(sanitizedJsonPath, isNot(contains('Bob')));
      expect(sanitizedJsonPath, contains(r'"path":"~\\cfg.json"'));
      expect(sanitizedJsonPath, contains(r'"alt":"~\\workspace"'));
      expect(sanitizedJsonPath, contains('"leaf":"~"'));
      expect(() => jsonDecode(sanitizedJsonPath), returnsNormally);
      expect(DiagnosticLogger.sanitize(sanitizedJsonPath), sanitizedJsonPath);

      // 覆盖日志入队 -> 文本复制 (formatPlainText) -> JSON 导出 (formatJson) 全链路
      DiagnosticLogger.clearEntries();
      addTearDown(DiagnosticLogger.clearEntries);
      DiagnosticLogger.logError(
        scope: 'NetworkClient',
        operation: 'fetch',
        error: Exception(
          "Cookie: s=MULTI_1; extra=MULTI_2 | C:\\Users\\O'Connor\\cfg.json",
        ),
        stackTrace: StackTrace.fromString(
          "at file:///Users/D'Angelo/src/net.dart",
        ),
      );
      final entries = DiagnosticLogger.entries;
      final diagnosticsService = AppDiagnosticsService.instance;
      final metadata = <String, String>{
        'cookieHeader': 'Cookie: metaA=META_1; metaB=META_2',
        'configPath': r"C:\Users\O'Connor\.pi\agent\novelai.json",
      };
      final plainText = diagnosticsService.formatPlainText(
        runtimeMetadata: metadata,
        snapshot: null,
        logs: entries,
      );
      final jsonText = diagnosticsService.formatJson(
        runtimeMetadata: metadata,
        snapshot: null,
        logs: entries,
      );
      for (final output in [
        entries.single.formattedLine,
        plainText,
        jsonText,
      ]) {
        for (final secret in [
          'MULTI_1',
          'MULTI_2',
          'META_1',
          'META_2',
          'Connor',
          'Angelo',
        ]) {
          expect(output, isNot(contains(secret)));
        }
        expect(output, isNot(contains('[REDACTED]]')));
      }
    });

    test(
      'DiagnosticLogger.sanitize 脱敏单段代理凭据 (:secret@ / token@ / user:@) 且保留路径 @',
      () {
        const sample =
            'http://user:PASS_123@proxy.local:8080\n'
            'http://:SECRET_ONLY_456@proxy.local:8080\n'
            'https://TOKEN_ONLY_789@proxy.local:8443\n'
            'http://USER_ONLY:@proxy.local:8080\n'
            'https://example.com/members/a@b.com/profile';

        final sanitized = DiagnosticLogger.sanitize(sample);
        for (final secret in [
          'PASS_123',
          'SECRET_ONLY_456',
          'TOKEN_ONLY_789',
          'USER_ONLY',
        ]) {
          expect(sanitized, isNot(contains(secret)));
        }
        expect(sanitized, contains('http://[REDACTED]@proxy.local:8080'));
        expect(sanitized, contains('https://[REDACTED]@proxy.local:8443'));
        expect(
          sanitized,
          contains('https://example.com/members/a@b.com/profile'),
        );
      },
    );

    test(
      'DiagnosticLogger.sanitize 脱敏 st_mcp_ 令牌与带前缀敏感键，保留良性 token 计数键且二次脱敏幂等',
      () {
        const jsonSample =
            'mcp_header=st_mcp_AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-\n'
            '{"local_mcp_server_auth_token":"MCP_SECRET_1",'
            '"novelai_cloud_sync_e2ee_passphrase":"E2EE_SECRET_2",'
            '"novelai_prompt_sync_token":"SYNC_SECRET_3",'
            '"llm_api_key":"LLM_SECRET_4",'
            '"anysearch_api_key":"SEARCH_SECRET_5",'
            '"tokenCount":"128","maxTokens":"4096","promptTokens":"64","token_count":"32"}';

        const kvSample =
            'local_mcp_server_auth_token=KV_MCP_6\n'
            'novelai_cloud_sync_e2ee_passphrase: KV_E2EE_7\n'
            'novelai_prompt_sync_token=KV_SYNC_8\n'
            'llm_api_key=KV_LLM_9\n'
            'anysearch_api_key: KV_SEARCH_10\n'
            'tokenCount=128 maxTokens=4096 promptTokens=64 token_count=32\n'
            'normal text key: keep_this_value';

        final jsonOnce = DiagnosticLogger.sanitize(jsonSample);
        final jsonTwice = DiagnosticLogger.sanitize(jsonOnce);
        expect(jsonTwice, equals(jsonOnce));
        expect(jsonOnce, isNot(contains('[REDACTED]]')));

        final kvOnce = DiagnosticLogger.sanitize(kvSample);
        final kvTwice = DiagnosticLogger.sanitize(kvOnce);
        expect(kvTwice, equals(kvOnce));
        expect(kvOnce, isNot(contains('[REDACTED]]')));

        for (final secret in [
          'st_mcp_AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-',
          'MCP_SECRET_1',
          'E2EE_SECRET_2',
          'SYNC_SECRET_3',
          'LLM_SECRET_4',
          'SEARCH_SECRET_5',
        ]) {
          expect(jsonOnce, isNot(contains(secret)));
        }

        for (final secret in [
          'KV_MCP_6',
          'KV_E2EE_7',
          'KV_SYNC_8',
          'KV_LLM_9',
          'KV_SEARCH_10',
        ]) {
          expect(kvOnce, isNot(contains(secret)));
        }

        for (final benign in [
          '"tokenCount":"128"',
          '"maxTokens":"4096"',
          '"promptTokens":"64"',
          '"token_count":"32"',
        ]) {
          expect(jsonOnce, contains(benign));
        }

        for (final benign in [
          'tokenCount=128',
          'maxTokens=4096',
          'promptTokens=64',
          'token_count=32',
          'normal text key: keep_this_value',
        ]) {
          expect(kvOnce, contains(benign));
        }
      },
    );

    test('AppDiagnosticsService.formatPlainText 不对长日志二次截断并脱敏代理元数据', () {
      final longMessage = List<String>.filled(500, 'a').join();
      final entry = DiagnosticLogEntry(
        timestamp: DateTime.utc(2026, 5, 1, 12, 0, 0),
        level: DiagnosticLogLevel.info,
        scope: 'NetworkClient',
        operation: 'proxyCheck',
        message: longMessage,
      );
      final snapshot = AppDiagnosticsSnapshot(
        capturedAt: DateTime.utc(2026, 5, 1, 12, 0, 0),
        directories: const [
          DiagnosticDirectoryEntry(
            key: 'support',
            path: '~/support',
            available: true,
          ),
        ],
        secretStoreWarning: null,
        proxySummary: const DiagnosticProxySummary(
          mode: 'custom',
          displayAddress: 'http://:LEAK_SECRET@127.0.0.1:7890',
          hasOnlySocksProxy: false,
        ),
      );
      final service = AppDiagnosticsService.instance;
      final plainText = service.formatPlainText(
        runtimeMetadata: const {
          'Proxy': 'custom · http://token@127.0.0.1:7890',
        },
        snapshot: snapshot,
        logs: [entry],
      );
      expect(plainText, contains('[NetworkClient] proxyCheck: $longMessage'));
      expect(plainText, isNot(contains('...[truncated]')));
      expect(plainText, isNot(contains('LEAK_SECRET')));
      expect(plainText, isNot(contains('token@')));
      expect(plainText, contains('=== Network Proxy (Redacted) ==='));
      expect(plainText, contains('http://[REDACTED]@127.0.0.1:7890'));

      final jsonText = service.formatJson(
        runtimeMetadata: const {
          'Proxy': 'custom · http://token@127.0.0.1:7890',
        },
        snapshot: snapshot,
        logs: [entry],
      );
      expect(jsonText, isNot(contains('LEAK_SECRET')));
      expect(jsonText, isNot(contains('token@')));
      expect(jsonText, contains('http://[REDACTED]@127.0.0.1:7890'));
    });

    AppConfig buildCanaryConfig() {
      return AppConfig(
        novelAiKey: 'CANARY_NAI_KEY',
        anySearchApiKey: 'CANARY_ANYSEARCH_KEY_312',
        promptSyncToken: 'CANARY_SYNC_TOKEN_312',
        cloudSyncE2eePassphrase: 'CANARY_E2EE_PASSPHRASE_312',
        semanticSearch: const SemanticSearchConfig(
          embeddingApiKey: 'CANARY_EMBEDDING_KEY_312',
          rerankApiKey: 'CANARY_RERANK_KEY_312',
        ),
        llmProviders: const [
          LlmProviderConfig(
            id: 'deepseek',
            name: 'DeepSeek',
            baseUrl: 'https://api.deepseek.com/v1',
            apiKey: 'CANARY_LLM_KEY',
            activeModelId: 'deepseek-flash',
            models: [LlmModelConfig(id: 'deepseek-flash', name: 'DeepSeek')],
          ),
        ],
        activeLlmProviderId: 'deepseek',
        mcpServers: const [
          McpServerConfig(
            id: 'mcp-http',
            name: 'Remote MCP',
            transport: McpTransportType.http,
            url: 'https://mcp.example.com/sse',
            headers: {'Authorization': 'Bearer CANARY_MCP_HEADER_312'},
          ),
          McpServerConfig(
            id: 'mcp-stdio',
            name: 'Local MCP',
            transport: McpTransportType.stdio,
            command: 'npx',
            args: ['-y', 'demo-mcp'],
            env: {'API_TOKEN': 'CANARY_MCP_ENV_312'},
          ),
        ],
      );
    }

    test('默认 ConfigService 保存凭证时不向 SharedPreferences 写入任何明文密钥', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final defaultService = ConfigService.forTesting();
      await defaultService.saveConfig(buildCanaryConfig());

      final prefs = await SharedPreferences.getInstance();
      final allPrefsValues = stored.values.map((v) => v.toString()).join('\n');
      expect(
        prefs.getString('novelai_key') ?? '',
        isNot(contains('CANARY_NAI_KEY')),
      );
      expect(
        prefs.getString('anysearch_api_key') ?? '',
        isNot(contains('CANARY_ANYSEARCH_KEY_312')),
      );
      expect(
        prefs.getString('novelai_prompt_sync_token') ?? '',
        isNot(contains('CANARY_SYNC_TOKEN_312')),
      );
      expect(
        prefs.getString('novelai_cloud_sync_e2ee_passphrase') ?? '',
        isNot(contains('CANARY_E2EE_PASSPHRASE_312')),
      );
      expect(
        prefs.getString('novelai_semantic_embedding_api_key') ?? '',
        isNot(contains('CANARY_EMBEDDING_KEY_312')),
      );
      expect(
        prefs.getString('novelai_semantic_rerank_api_key') ?? '',
        isNot(contains('CANARY_RERANK_KEY_312')),
      );
      expect(
        prefs.getString('llm_providers_json') ?? '',
        isNot(contains('CANARY_LLM_KEY')),
      );
      expect(
        prefs.getString('llm_api_key') ?? '',
        isNot(contains('CANARY_LLM_KEY')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('CANARY_MCP_HEADER_312')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('CANARY_MCP_ENV_312')),
      );
      expect(allPrefsValues, isNot(contains('CANARY_')));

      final reloaded = await ConfigService.forTesting().loadConfigTolerant();
      expect(reloaded.novelAiKey, 'CANARY_NAI_KEY');
      expect(reloaded.cloudSyncE2eePassphrase, 'CANARY_E2EE_PASSPHRASE_312');
      expect(reloaded.llmProviders.single.apiKey, 'CANARY_LLM_KEY');
      expect(
        reloaded.mcpServers
            .firstWhere((s) => s.id == 'mcp-http')
            .headers['Authorization'],
        'Bearer CANARY_MCP_HEADER_312',
      );
      expect(
        reloaded.mcpServers
            .firstWhere((s) => s.id == 'mcp-stdio')
            .env['API_TOKEN'],
        'CANARY_MCP_ENV_312',
      );
    });

    test('注入隔离 SecretStore 时所有 LLM 与 MCP 凭证仅落入 SecretStore 且可删除清理', () async {
      final isolatedMap = <String, String>{};
      final isolatedStore = _InMemorySecretStore(isolatedMap);
      final isolatedService = ConfigService.forTesting(
        secretStore: isolatedStore,
      );

      final config = buildCanaryConfig();
      await isolatedService.saveConfig(config);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('llm_providers_json') ?? '',
        isNot(contains('CANARY_LLM_KEY')),
      );
      expect(
        prefs.getString('llm_api_key') ?? '',
        isNot(contains('CANARY_LLM_KEY')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('CANARY_MCP_HEADER_312')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('CANARY_MCP_ENV_312')),
      );

      final secretDump = isolatedMap.values.join('\n');
      expect(secretDump, contains('CANARY_LLM_KEY'));
      expect(secretDump, contains('CANARY_MCP_HEADER_312'));
      expect(secretDump, contains('CANARY_MCP_ENV_312'));

      final loaded = await isolatedService.loadConfigTolerant();
      expect(loaded.llmProviders.single.apiKey, 'CANARY_LLM_KEY');
      expect(
        loaded.mcpServers
            .firstWhere((s) => s.id == 'mcp-http')
            .headers['Authorization'],
        'Bearer CANARY_MCP_HEADER_312',
      );
      expect(
        loaded.mcpServers
            .firstWhere((s) => s.id == 'mcp-stdio')
            .env['API_TOKEN'],
        'CANARY_MCP_ENV_312',
      );

      // 移除 MCP 服务后应同步清理孤立的 SecretStore 键
      await isolatedService.saveConfig(config.copyWith(mcpServers: const []));
      expect(
        isolatedMap.values.join('\n'),
        isNot(contains('CANARY_MCP_HEADER_312')),
      );
      expect(
        isolatedMap.values.join('\n'),
        isNot(contains('CANARY_MCP_ENV_312')),
      );
    });

    test('首次加载时懒迁移旧版 SharedPreferences 明文密钥并彻底清除明文键', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('novelai_key', 'LEGACY_NAI_KEY');
      await prefs.setString('anysearch_api_key', 'LEGACY_ANYSEARCH_KEY');
      await prefs.setString('novelai_prompt_sync_token', 'LEGACY_SYNC_TOKEN');
      await prefs.setString(
        'novelai_cloud_sync_e2ee_passphrase',
        'LEGACY_E2EE_PASSPHRASE',
      );
      await prefs.setString(
        'novelai_semantic_embedding_api_key',
        'LEGACY_EMB_KEY',
      );
      await prefs.setString(
        'novelai_semantic_rerank_api_key',
        'LEGACY_RERANK_KEY',
      );
      await prefs.setString('llm_api_key', 'LEGACY_LLM_SINGLE_KEY');
      await prefs.setString(
        'llm_providers_json',
        jsonEncode([
          {
            'id': 'deepseek',
            'name': 'DeepSeek',
            'baseUrl': 'https://api.deepseek.com/v1',
            'protocol': 'openai',
            'apiKey': 'LEGACY_PROVIDER_KEY',
            'activeModelId': 'deepseek-flash',
            'models': [
              {'id': 'deepseek-flash', 'name': 'DeepSeek'},
            ],
          },
        ]),
      );
      await prefs.setString(
        'agent_mcp_servers_json',
        jsonEncode([
          {
            'id': 'legacy-mcp',
            'name': 'Legacy MCP',
            'transport': 'http',
            'url': 'https://mcp.example.com',
            'headers': {'Authorization': 'Bearer LEGACY_MCP_TOKEN'},
            'env': {'SECRET_ENV': 'LEGACY_MCP_ENV'},
          },
        ]),
      );

      final isolatedMap = <String, String>{};
      final migrationService = ConfigService.forTesting(
        secretStore: _InMemorySecretStore(isolatedMap),
      );
      final loaded = await migrationService.loadConfigTolerant();

      expect(loaded.novelAiKey, 'LEGACY_NAI_KEY');
      expect(loaded.anySearchApiKey, 'LEGACY_ANYSEARCH_KEY');
      expect(loaded.promptSyncToken, 'LEGACY_SYNC_TOKEN');
      expect(loaded.cloudSyncE2eePassphrase, 'LEGACY_E2EE_PASSPHRASE');
      expect(loaded.semanticSearch.embeddingApiKey, 'LEGACY_EMB_KEY');
      expect(loaded.semanticSearch.rerankApiKey, 'LEGACY_RERANK_KEY');
      expect(loaded.llmProviders.single.apiKey, 'LEGACY_PROVIDER_KEY');
      expect(
        loaded.mcpServers.single.headers['Authorization'],
        'Bearer LEGACY_MCP_TOKEN',
      );
      expect(loaded.mcpServers.single.env['SECRET_ENV'], 'LEGACY_MCP_ENV');

      // 迁移后 SharedPreferences 中不得残留任何旧明文键或明文值
      expect(prefs.containsKey('novelai_key'), isFalse);
      expect(prefs.containsKey('anysearch_api_key'), isFalse);
      expect(prefs.containsKey('novelai_prompt_sync_token'), isFalse);
      expect(prefs.containsKey('novelai_cloud_sync_e2ee_passphrase'), isFalse);
      expect(prefs.containsKey('novelai_semantic_embedding_api_key'), isFalse);
      expect(prefs.containsKey('novelai_semantic_rerank_api_key'), isFalse);
      expect(prefs.containsKey('llm_api_key'), isFalse);
      expect(
        prefs.getString('llm_providers_json') ?? '',
        isNot(contains('LEGACY_PROVIDER_KEY')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('LEGACY_MCP_TOKEN')),
      );
      expect(
        prefs.getString('agent_mcp_servers_json') ?? '',
        isNot(contains('LEGACY_MCP_ENV')),
      );
      expect(isolatedMap['novelai_key'], 'LEGACY_NAI_KEY');
    });

    test('系统密钥库不可用时抛出 SecretStoreException 且不降级写入明文也不泄露密钥值', () async {
      final failingStore = FlutterSecureStorageSecretStore(
        storage: _FailingFlutterSecureStorage(),
      );
      const secretValue = 'TOP_SECRET_CANARY_VALUE_999';

      await expectLater(
        failingStore.write('novelai_key', secretValue),
        throwsA(
          isA<SecretStoreException>().having(
            (e) => e.toString(),
            'toString',
            isNot(contains(secretValue)),
          ),
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('novelai_key'), isNull);
    });

    test('AndroidManifest.xml 禁用自动备份并配置排除 sharedpref 的备份规则', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );

      final backupRules = File(
        'android/app/src/main/res/xml/backup_rules.xml',
      ).readAsStringSync();
      expect(backupRules, contains('domain="sharedpref"'));

      final dataExtractionRules = File(
        'android/app/src/main/res/xml/data_extraction_rules.xml',
      ).readAsStringSync();
      expect(dataExtractionRules, contains('domain="sharedpref"'));
      expect(dataExtractionRules, contains('<cloud-backup>'));
      expect(dataExtractionRules, contains('<device-transfer>'));
    });

    test('StudioViewModel 热更新检测能感知 LLM apiKey 与 MCP headers/env 变更', () {
      const baseProvider = LlmProviderConfig(
        id: 'deepseek',
        name: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'key_one',
        activeModelId: 'deepseek-flash',
        models: [LlmModelConfig(id: 'deepseek-flash', name: 'DeepSeek')],
      );
      const baseMcp = McpServerConfig(
        id: 'mcp-1',
        name: 'Demo MCP',
        transport: McpTransportType.http,
        url: 'https://mcp.example.com',
        headers: {'Authorization': 'Bearer tok_one', 'X-Mode': 'fast'},
        env: {'TOKEN': 'env_one', 'MODE': 'prod'},
      );
      const oldConfig = AppConfig(
        llmProviders: [baseProvider],
        activeLlmProviderId: 'deepseek',
        mcpServers: [baseMcp],
      );

      // 1. 仅修改 LLM apiKey 应触发 _harnessConfigChanged
      final updatedKeyConfig = oldConfig.copyWith(
        llmProviders: [baseProvider.copyWith(apiKey: 'key_two')],
      );
      expect(
        StudioViewModel.harnessConfigChanged(oldConfig, updatedKeyConfig),
        isTrue,
      );
      expect(
        StudioViewModel.harnessConfigChanged(
          oldConfig,
          oldConfig.copyWith(llmProviders: [baseProvider.copyWith()]),
        ),
        isFalse,
      );

      // 2. 仅修改 MCP headers 或 env 应触发 _mcpServersChanged
      final updatedHeadersConfig = oldConfig.copyWith(
        mcpServers: [
          baseMcp.copyWith(
            headers: const {
              'Authorization': 'Bearer tok_two',
              'X-Mode': 'fast',
            },
          ),
        ],
      );
      final updatedEnvConfig = oldConfig.copyWith(
        mcpServers: [
          baseMcp.copyWith(env: const {'TOKEN': 'env_two', 'MODE': 'prod'}),
        ],
      );
      final reorderedHeadersConfig = oldConfig.copyWith(
        mcpServers: [
          baseMcp.copyWith(
            headers: const {
              'X-Mode': 'fast',
              'Authorization': 'Bearer tok_one',
            },
          ),
        ],
      );
      expect(
        StudioViewModel.mcpServersChanged(oldConfig, updatedHeadersConfig),
        isTrue,
      );
      expect(
        StudioViewModel.mcpServersChanged(oldConfig, updatedEnvConfig),
        isTrue,
      );
      expect(
        StudioViewModel.mcpServersChanged(oldConfig, reorderedHeadersConfig),
        isFalse,
      );
    });

    test('设置页在线拉取模型后切换到新模型并保存，Harness 主模型同步重建且草稿修改不污染已保存配置', () async {
      const model1 = LlmModelConfig(id: 'model-1', name: 'Model 1');
      const model2 = LlmModelConfig(id: 'model-2', name: 'Model 2');
      const initialProvider = LlmProviderConfig(
        id: 'relay',
        name: 'Relay',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-api-key',
        activeModelId: 'model-1',
        models: [model1],
      );
      const initialConfig = AppConfig(
        enableImagePersistence: false,
        enableTagDictionaryAutoUpdate: false,
        llmProviders: [initialProvider],
        activeLlmProviderId: 'relay',
      );

      final tempDir = await Directory.systemTemp.createTemp(
        'novelai_harness_model_switch_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final fakeConfig = FakeConfigService(initialConfig: initialConfig);
      final vm = StudioViewModel(
        configService: fakeConfig,
        initialConfig: initialConfig,
        sessionLogBaseDir: tempDir.path,
      );
      addTearDown(vm.dispose);

      // 初始化组装后 Harness 指向模型 1
      await vm.updateConfig(initialConfig.copyWith(agentMaxRetries: 8));
      expect(vm.config.activeLlmProvider.activeModelId, 'model-1');
      expect(vm.providerForTesting?.modelId, 'model-1');

      // 模拟设置页打开 -> 在线拉取发现模型 2 -> 立即持久化供应商列表
      final draft = ModelsSettingsDraft(vm.config);
      addTearDown(draft.dispose);
      draft.applyFetchResult(
        const RemoteModelFetchResult(
          models: [model1, model2],
          enrichedCount: 0,
        ),
      );
      await vm.persistLlmProviders(draft.providers, draft.selectedProviderId);
      expect(vm.config.activeLlmProvider.activeModelId, 'model-1');
      expect(vm.providerForTesting?.modelId, 'model-1');

      // 模拟在设置页切换到模型 2（尚未点击保存）
      draft.setActiveModel('model-2');
      // 未保存前草稿修改绝不能原地篡改 viewModel.config
      expect(vm.config.activeLlmProvider.activeModelId, 'model-1');

      // 模拟点击保存：SettingsDialog 通过 updateConfig 提交草稿
      final savedConfig = vm.config.copyWith(
        llmProviders: draft.providers,
        activeLlmProviderId: draft.selectedProviderId,
      );
      expect(
        StudioViewModel.harnessConfigChanged(vm.config, savedConfig),
        isTrue,
      );
      await vm.updateConfig(savedConfig);

      // 保存后展示模型与底层 Harness 实际调用的模型必须同为 model-2
      expect(vm.config.activeLlmProvider.activeModelId, 'model-2');
      expect(vm.providerForTesting?.modelId, 'model-2');
    });

    test('macOS 默认禁用 Data Protection Keychain 以兼容 ad-hoc 签名沙盒构建', () {
      final store = FlutterSecureStorageSecretStore();
      final mOptions = store.debugStorage.mOptions;
      expect(mOptions, isA<MacOsOptions>());
      expect((mOptions as MacOsOptions).usesDataProtectionKeychain, isFalse);
    });

    test('OS 密钥库不可用时 loadConfig 优雅降级不阻断启动，saveConfig 不写明文密钥', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('novelai_prefix', 'masterpiece');
      await prefs.setString('novelai_key', 'legacy_key');

      final unavailableService = ConfigService.forTesting(
        secretStore: FlutterSecureStorageSecretStore(
          storage: _FailingFlutterSecureStorage(),
        ),
      );

      // 1. loadConfig 不抛错阻断启动，保留非敏感配置并记录可恢复告警
      final loaded = await unavailableService.loadConfigTolerant();
      expect(loaded.prefixPrompt, 'masterpiece');
      expect(loaded.novelAiKey, 'legacy_key');
      expect(unavailableService.secretStoreWarning, isNotNull);
      // 迁移失败时不得擦除旧明文键
      expect(prefs.getString('novelai_key'), 'legacy_key');

      // 2. 无密钥配置保存非敏感设置时应成功且不阻断
      await unavailableService.saveConfig(
        const AppConfig(prefixPrompt: 'best quality'),
      );
      expect(prefs.getString('novelai_prefix'), 'best quality');
      expect(unavailableService.secretStoreWarning, isNotNull);

      // 3. 保存含非空密钥的配置时：非敏感设置仍落盘，绝不向 SharedPreferences 写入新明文密钥，并抛出 SecretStoreException
      await expectLater(
        unavailableService.saveConfig(
          const AppConfig(
            prefixPrompt: 'highres',
            novelAiKey: 'new_unsaved_key',
          ),
        ),
        throwsA(
          isA<SecretStoreException>().having(
            (e) => e.toString(),
            'toString',
            isNot(contains('new_unsaved_key')),
          ),
        ),
      );
      expect(prefs.getString('novelai_prefix'), 'highres');
      expect(
        stored.values.map((v) => v.toString()).join('\n'),
        isNot(contains('new_unsaved_key')),
      );
    });

    test(
      'ConfigSecretCoordinator migrates legacy secret, diffs writes, and handles secret maps',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(ConfigStorageKeys.novelAiKey, 'legacy-nai-token');
        final secretMap = <String, String>{};
        final unconfirmed = <String>{};
        final coordinator = ConfigSecretCoordinator(
          secretStore: _InMemorySecretStore(secretMap),
          unconfirmedPreferenceKeys: unconfirmed,
          enqueueWrite: <T>(Future<T> Function() action) => action(),
        );

        final migrated = await coordinator.readOrMigrateSecret(
          prefs,
          ConfigStorageKeys.novelAiKey,
        );
        expect(migrated, 'legacy-nai-token');
        expect(secretMap[ConfigStorageKeys.novelAiKey], 'legacy-nai-token');
        expect(prefs.containsKey(ConfigStorageKeys.novelAiKey), isFalse);

        final headers = await coordinator.readOrMigrateSecretMap(
          ConfigStorageKeys.mcpServerHeadersSecretKey('srv1'),
          const {'Authorization': 'Bearer test'},
        );
        expect(headers, const {'Authorization': 'Bearer test'});
        expect(
          secretMap[ConfigStorageKeys.mcpServerHeadersSecretKey('srv1')],
          isNotNull,
        );

        await coordinator.saveChangedSecret(
          ConfigStorageKeys.novelAiKey,
          'legacy-nai-token',
        );
        expect(unconfirmed, isEmpty);

        await coordinator.saveChangedSecret(ConfigStorageKeys.novelAiKey, '');
        expect(secretMap.containsKey(ConfigStorageKeys.novelAiKey), isFalse);
      },
    );

    test(
      'batches boot keystore reads into 1 readAll() and skips keystore IPC on non-secret saves',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'agent_mcp_servers_json': jsonEncode([
            const McpServerConfig(
              id: 'mcp_1',
              name: 'MCP One',
              transport: McpTransportType.http,
              url: 'https://mcp1.example.com',
            ).toJson(),
            const McpServerConfig(
              id: 'mcp_2',
              name: 'MCP Two',
              transport: McpTransportType.stdio,
              command: 'npx',
            ).toJson(),
          ]),
        });
        const deepseekKey = 'novelai_llm_provider_api_key_deepseek';
        const mcp1HeadersKey = 'novelai_mcp_server_headers_mcp_1';
        const mcp1EnvKey = 'novelai_mcp_server_env_mcp_1';
        const mcp2EnvKey = 'novelai_mcp_server_env_mcp_2';
        final rawSecrets = <String, String>{
          'novelai_key': 'TEST_NAI_KEY_1',
          deepseekKey: 'TEST_DEEPSEEK_KEY',
          mcp1HeadersKey: jsonEncode({'Authorization': 'Bearer TEST_HEADER_1'}),
          mcp1EnvKey: jsonEncode({'TOKEN_A': 'TEST_ENV_1'}),
          mcp2EnvKey: jsonEncode({'TOKEN_B': 'TEST_ENV_2'}),
        };
        final secretStore = _InMemorySecretStore(rawSecrets);
        final service = ConfigService.forTesting(secretStore: secretStore);

        final loaded = await service.loadConfig();
        expect(loaded.novelAiKey, 'TEST_NAI_KEY_1');
        expect(loaded.llmProviders.length, greaterThanOrEqualTo(7));
        expect(loaded.mcpServers.length, 2);
        expect(secretStore.readAllCount, 1);
        expect(secretStore.readCount, 0);
        expect(secretStore.writeCount, 0);
        expect(secretStore.deleteCount, 0);

        // Saving a non-secret change must perform zero keystore IPC
        secretStore.resetCounts();
        final nonSecretUpdated = loaded.copyWith(
          defaultSteps: loaded.defaultSteps + 1,
        );
        await service.saveConfig(nonSecretUpdated);
        expect(secretStore.readAllCount, 0);
        expect(secretStore.readCount, 0);
        expect(secretStore.writeCount, 0);
        expect(secretStore.deleteCount, 0);

        // Updating 1 LLM provider key must issue only 1 write() and 0 reads
        secretStore.resetCounts();
        final updatedProviders = [
          for (final p in nonSecretUpdated.llmProviders)
            p.id == 'deepseek' ? p.copyWith(apiKey: 'TEST_DEEPSEEK_KEY_2') : p,
        ];
        final keyUpdated = nonSecretUpdated.copyWith(
          llmProviders: updatedProviders,
        );
        await service.saveConfig(keyUpdated);
        expect(secretStore.readAllCount, 0);
        expect(secretStore.readCount, 0);
        expect(secretStore.writeCount, 1);
        expect(secretStore.deleteCount, 0);
        expect(rawSecrets[deepseekKey], 'TEST_DEEPSEEK_KEY_2');

        // Removing 1 MCP server must delete only that server's 2 keys
        secretStore.resetCounts();
        final removedMcp = keyUpdated.copyWith(
          mcpServers: [
            for (final s in keyUpdated.mcpServers)
              if (s.id != 'mcp_1') s,
          ],
        );
        await service.saveConfig(removedMcp);
        expect(secretStore.readAllCount, 0);
        expect(secretStore.readCount, 0);
        expect(secretStore.writeCount, 0);
        expect(secretStore.deleteCount, 2);
        expect(rawSecrets.containsKey(mcp1HeadersKey), isFalse);
        expect(rawSecrets.containsKey(mcp1EnvKey), isFalse);
        expect(rawSecrets.containsKey(mcp2EnvKey), isTrue);
      },
    );

    test(
      'retries failed secret write on next save without poisoning confirmed secrets cache',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final rawSecrets = <String, String>{'novelai_key': 'TEST_KEY_OLD'};
        final secretStore = _InMemorySecretStore(rawSecrets);
        final service = ConfigService.forTesting(secretStore: secretStore);

        final loaded = await service.loadConfig();
        expect(loaded.novelAiKey, 'TEST_KEY_OLD');

        // Inject a one-shot write failure
        secretStore.failNextWrite = true;
        final updated = loaded.copyWith(novelAiKey: 'TEST_KEY_NEW');
        await expectLater(
          service.saveConfig(updated),
          throwsA(isA<SecretStoreException>()),
        );
        expect(rawSecrets['novelai_key'], 'TEST_KEY_OLD');

        // Next save with the same config must retry and succeed
        secretStore.resetCounts();
        await service.saveConfig(updated);
        expect(secretStore.writeCount, 1);
        expect(rawSecrets['novelai_key'], 'TEST_KEY_NEW');
      },
    );

    test('readAll() 抛异常时降级逐 key 读取，单条损坏不波及其他凭证且保留告警', () async {
      final rawSecrets = <String, String>{
        'novelai_key': 'TEST_NAI_KEY_INTACT',
        'novelai_cloud_sync_e2ee_passphrase': 'TEST_E2EE_INTACT',
        'novelai_anysearch_api_key': 'CORRUPTED',
      };
      final secretStore = _InMemorySecretStore(rawSecrets)
        ..failReadAll = true
        ..failingReadKeys.add('novelai_anysearch_api_key');
      final service = ConfigService.forTesting(secretStore: secretStore);

      final loaded = await service.loadConfig();
      expect(secretStore.readAllCount, 1);
      expect(secretStore.readCount, greaterThan(0));
      expect(service.secretStoreWarning, isNotNull);
      expect(loaded.novelAiKey, 'TEST_NAI_KEY_INTACT');
      expect(loaded.cloudSyncE2eePassphrase, 'TEST_E2EE_INTACT');
      expect(loaded.anySearchApiKey, isEmpty);
    });

    test(
      'persists multiple NovelAI API keys securely, switches without secret IPC, and cleans deleted slots',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final rawSecrets = <String, String>{};
        final secretStore = _InMemorySecretStore(rawSecrets);
        final service = ConfigService.forTesting(secretStore: secretStore);

        final multiConfig = const AppConfig().copyWith(
          novelAiKeys: const [
            NovelAiApiKeyProfile(
              id: NovelAiApiKeyProfile.defaultId,
              name: '主力号',
              apiKey: 'pst-main-11111111',
            ),
            NovelAiApiKeyProfile(
              id: 'nai_alt_1',
              name: '小号',
              apiKey: 'pst-alt-22222222',
            ),
          ],
          activeNovelAiKeyId: 'nai_alt_1',
        );
        expect(multiConfig.novelAiKey, 'pst-alt-22222222');

        await service.saveConfig(multiConfig);

        // 明文密钥绝不可落入 SharedPreferences
        final prefs = await SharedPreferences.getInstance();
        final storedMeta = prefs.getString(ConfigStorageKeys.novelAiKeys) ?? '';
        expect(storedMeta, isNot(contains('pst-main-11111111')));
        expect(storedMeta, isNot(contains('pst-alt-22222222')));
        expect(
          prefs.getString(ConfigStorageKeys.activeNovelAiKeyId),
          'nai_alt_1',
        );
        expect(rawSecrets[ConfigStorageKeys.novelAiKey], 'pst-main-11111111');
        expect(
          rawSecrets[ConfigStorageKeys.novelAiKeySecretKey('nai_alt_1')],
          'pst-alt-22222222',
        );

        // 重新加载可完整还原列表与激活 Key
        final reloaded = await service.loadConfig();
        expect(reloaded.novelAiKeys.length, 2);
        expect(reloaded.activeNovelAiKeyId, 'nai_alt_1');
        expect(reloaded.novelAiKey, 'pst-alt-22222222');

        // 仅切换激活 Key 必须产生 0 次 SecretStore 写/删 IPC
        secretStore.resetCounts();
        final switched = reloaded.copyWith(
          activeNovelAiKeyId: NovelAiApiKeyProfile.defaultId,
        );
        expect(switched.novelAiKey, 'pst-main-11111111');
        await service.saveConfig(switched);
        expect(secretStore.writeCount, 0);
        expect(secretStore.deleteCount, 0);

        // 删除小号必须精确清理对应密钥槽位，保留主力号
        secretStore.resetCounts();
        final removed = switched.copyWith(
          novelAiKeys: [switched.novelAiKeys.first],
        );
        await service.saveConfig(removed);
        expect(secretStore.deleteCount, 1);
        expect(
          rawSecrets.containsKey(
            ConfigStorageKeys.novelAiKeySecretKey('nai_alt_1'),
          ),
          isFalse,
        );
        expect(rawSecrets[ConfigStorageKeys.novelAiKey], 'pst-main-11111111');
      },
    );

    test('网络代理模式默认跟随系统并支持持久化往返', () async {
      final initial = await service.loadConfigTolerant();
      expect(initial.proxyMode, AppProxyMode.system);
      expect(initial.customProxyUrl, isEmpty);

      final custom = initial.copyWith(
        proxyMode: AppProxyMode.custom,
        customProxyUrl: ' http://127.0.0.1:7897 ',
      );
      await service.saveConfig(custom);
      final reloaded = await service.loadConfigTolerant();
      expect(reloaded.proxyMode, AppProxyMode.custom);
      expect(reloaded.customProxyUrl, 'http://127.0.0.1:7897');

      final direct = reloaded.copyWith(proxyMode: AppProxyMode.direct);
      await service.saveConfig(direct);
      final reloadedDirect = await service.loadConfigTolerant();
      expect(reloadedDirect.proxyMode, AppProxyMode.direct);
    });
  });

  group('http_proxy_resolver', () {
    test('解析常见代理格式并显式拦截 SOCKS 与非法端口', () {
      final bare = parseHttpProxyEndpoint('127.0.0.1:7897');
      expect(bare.isValid, isTrue);
      expect(bare.endpoint!.pacDirective, 'PROXY 127.0.0.1:7897');

      final withAuth = parseHttpProxyEndpoint(
        'http://alice:p%40ss@127.0.0.1:8080',
      );
      expect(withAuth.isValid, isTrue);
      expect(withAuth.endpoint!.username, 'alice');
      expect(withAuth.endpoint!.password, 'p@ss');
      expect(withAuth.endpoint!.displayAddress, '127.0.0.1:8080');

      final ipv6 = parseHttpProxyEndpoint('http://[::1]:7897');
      expect(ipv6.isValid, isTrue);
      expect(ipv6.endpoint!.pacDirective, 'PROXY [::1]:7897');

      expect(
        parseHttpProxyEndpoint('socks5://127.0.0.1:7898').error,
        ProxyEndpointError.unsupportedScheme,
      );
      expect(
        parseHttpProxyEndpoint('http://127.0.0.1').error,
        ProxyEndpointError.invalidPort,
      );
      expect(parseHttpProxyEndpoint('').error, ProxyEndpointError.empty);
    });

    test('解析 Windows Clash 裸端口、v2rayN 分协议与 ProxyOverride 绕过规则', () {
      final clashSnap = SystemProxySnapshot.fromPlatformMap(<Object?, Object?>{
        'enabled': true,
        'proxyServer': '127.0.0.1:7897',
        'bypass': 'localhost;127.*;10.*;192.168.*;*.local;<local>',
      });
      expect(clashSnap.hasUsableHttpProxy, isTrue);
      expect(clashSnap.displayAddress, '127.0.0.1:7897');
      expect(
        resolveHttpProxy(
          uri: Uri.parse('https://image.novelai.net/ai/generate-image'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: clashSnap,
          envSnapshot: SystemProxySnapshot.none,
        ).directive,
        'PROXY 127.0.0.1:7897',
      );
      // 本地 ComfyUI 与局域网地址必须绕过代理直连
      expect(
        resolveHttpProxy(
          uri: Uri.parse('http://127.0.0.1:8188/pt/ai/prompt'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: clashSnap,
          envSnapshot: SystemProxySnapshot.none,
        ).directive,
        'DIRECT',
      );
      expect(
        resolveHttpProxy(
          uri: Uri.parse('http://192.168.1.20:8188/pt/ai/prompt'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: clashSnap,
          envSnapshot: SystemProxySnapshot.none,
        ).directive,
        'DIRECT',
      );
      expect(
        resolveHttpProxy(
          uri: Uri.parse('http://intranet:8080/api'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: clashSnap,
          envSnapshot: SystemProxySnapshot.none,
        ).directive,
        'DIRECT',
      );

      final v2raySnap = SystemProxySnapshot.fromPlatformMap(<Object?, Object?>{
        'enabled': true,
        'proxyServer':
            'http=127.0.0.1:10809;https=127.0.0.1:10810;socks=127.0.0.1:10808',
      });
      expect(
        v2raySnap.selectForUri(Uri.parse('http://example.com'))?.pacDirective,
        'PROXY 127.0.0.1:10809',
      );
      expect(
        v2raySnap.selectForUri(Uri.parse('https://example.com'))?.pacDirective,
        'PROXY 127.0.0.1:10810',
      );
      expect(v2raySnap.socksProxy, '127.0.0.1:10808');
    });

    test('支持 macOS CIDR 排除、环境变量兜底与 PAC 脚本提取', () {
      final macSnap = SystemProxySnapshot.fromPlatformMap(<Object?, Object?>{
        'enabled': true,
        'httpProxy': '127.0.0.1:7890',
        'httpsProxy': '127.0.0.1:7890',
        'bypassList': <String>['192.168.0.0/16', '172.16.0.0/12', '*.lan'],
        'excludeSimpleHostnames': true,
      });
      expect(macSnap.selectForUri(Uri.parse('http://172.20.1.5:8188')), isNull);
      expect(macSnap.selectForUri(Uri.parse('http://nas.lan:8188')), isNull);
      expect(
        macSnap
            .selectForUri(Uri.parse('https://api.openai.com/v1/models'))
            ?.pacDirective,
        'PROXY 127.0.0.1:7890',
      );

      final pacExtracted = extractProxyFromPacScript('''
        function FindProxyForURL(url, host) {
          if (isPlainHostName(host)) return "DIRECT";
          return "PROXY 127.0.0.1:7897; DIRECT";
        }
      ''');
      expect(pacExtracted.httpProxy?.pacDirective, 'PROXY 127.0.0.1:7897');

      final envSnap = SystemProxySnapshot.fromEnvironment(<String, String>{
        'HTTPS_PROXY': 'http://127.0.0.1:8888',
        'NO_PROXY': 'example.internal,10.0.0.0/8',
      });
      expect(
        resolveHttpProxy(
          uri: Uri.parse('https://image.novelai.net'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: SystemProxySnapshot.none,
          envSnapshot: envSnap,
        ).directive,
        'PROXY 127.0.0.1:8888',
      );
      expect(
        resolveHttpProxy(
          uri: Uri.parse('https://sub.example.internal/v1'),
          modeName: 'system',
          customProxyUrl: '',
          systemSnapshot: SystemProxySnapshot.none,
          envSnapshot: envSnap,
        ).directive,
        'DIRECT',
      );
      expect(
        resolveHttpProxy(
          uri: Uri.parse('https://image.novelai.net'),
          modeName: 'direct',
          customProxyUrl: '127.0.0.1:7897',
          systemSnapshot: macSnap,
          envSnapshot: envSnap,
        ).directive,
        'DIRECT',
      );
      expect(
        resolveHttpProxy(
          uri: Uri.parse('https://image.novelai.net'),
          modeName: 'custom',
          customProxyUrl: '127.0.0.1:9999',
          systemSnapshot: SystemProxySnapshot.none,
          envSnapshot: SystemProxySnapshot.none,
        ).directive,
        'PROXY 127.0.0.1:9999',
      );
    });
  });
}

class _FailingFlutterSecureStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'SECRET_SERVICE_UNAVAILABLE',
      message: 'org.freedesktop.secrets daemon is not running',
    );
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'SECRET_SERVICE_UNAVAILABLE',
      message: 'org.freedesktop.secrets daemon is not running',
    );
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'SECRET_SERVICE_UNAVAILABLE',
      message: 'org.freedesktop.secrets daemon is not running',
    );
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'SECRET_SERVICE_UNAVAILABLE',
      message: 'org.freedesktop.secrets daemon is not running',
    );
  }
}

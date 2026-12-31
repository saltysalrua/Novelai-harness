import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef WorkerModuleLoader = Future<Map<String, String>> Function();
typedef WorkerHealthChecker =
    Future<CloudSyncHealth> Function(CloudSyncConfig config);

/// Cloudflare Workers + D1 远程部署与版本升级服务。
///
/// 全平台免 Node.js / Wrangler，直接通过 Cloudflare REST API v4：
/// - 查询账号、workers.dev 子域、已有 Worker 脚本与 D1 数据库；
/// - 校验目标 Worker 绑定与版本防降级后，以 `multipart/form-data` 上传客户端内置的
///   ES Module 源码并保留既有 `d1` / `secret_text` 绑定；
/// - 支持从零首次部署（创建 D1 -> 绑定 DB 与 SYNC_TOKEN -> 上传代码 -> 启用 workers.dev
///   -> 健康检查触发 `ensureSchema` 自动建表）。
class CloudflareWorkerDeployService {
  CloudflareWorkerDeployService({
    http.Client? httpClient,
    SecretStore? secretStore,
    this._moduleLoader,
    this._healthRetryDelay = const Duration(milliseconds: 1200),
  }) : _injectedClient = httpClient,
       _secretStore = secretStore ?? FlutterSecureStorageSecretStore();

  static final CloudflareWorkerDeployService instance =
      CloudflareWorkerDeployService();

  static const String _apiBaseUrl = 'https://api.cloudflare.com/client/v4';
  static const String defaultScriptName = 'novelai-prompt-library-sync';
  static const String defaultDatabaseName = 'prompt_library_sync';

  // 仅存于本机（SharedPreferences + SecretStore），绝不进入 AppConfig 云同步作用域。
  static const String _prefAccountId = 'cloudflare_deploy_account_id';
  static const String _prefScriptName = 'cloudflare_deploy_script_name';
  static const String _prefDatabaseName = 'cloudflare_deploy_database_name';
  static const String _prefSaveToken = 'cloudflare_deploy_save_token';
  static const String _secretApiToken = 'cloudflare_deploy_api_token';

  static const List<String> _keepBindingsOnUpgrade = <String>[
    'd1',
    'secret_text',
    'plain_text',
    'kv_namespace',
    'r2_bucket',
    'durable_object_namespace',
    'service',
    'ai',
  ];

  static final RegExp _scriptNamePattern = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
  );
  static final RegExp _d1NamePattern = RegExp(
    r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$',
  );
  static final RegExp _compatDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _workersDevHostPattern = RegExp(
    r'^([a-z0-9-]+)\.([a-z0-9-]+)\.workers\.dev$',
    caseSensitive: false,
  );

  final http.Client? _injectedClient;
  final SecretStore _secretStore;
  final WorkerModuleLoader? _moduleLoader;
  final Duration _healthRetryDelay;

  /// 从 `https://<script>.<subdomain>.workers.dev` 自动推断脚本名与子域名。
  static ({String? scriptName, String? subdomain}) inferFromEndpoint(
    String endpoint,
  ) {
    final trimmed = endpoint.trim();
    if (trimmed.isEmpty) return (scriptName: null, subdomain: null);
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) {
      return (scriptName: null, subdomain: null);
    }
    final match = _workersDevHostPattern.firstMatch(uri.host.toLowerCase());
    if (match == null) return (scriptName: null, subdomain: null);
    return (scriptName: match.group(1), subdomain: match.group(2));
  }

  static bool isValidScriptName(String value) =>
      _scriptNamePattern.hasMatch(value.trim());

  static bool isValidDatabaseName(String value) =>
      _d1NamePattern.hasMatch(value.trim());

  static bool isValidSubdomain(String value) =>
      _scriptNamePattern.hasMatch(value.trim());

  /// 生成 256-bit 高熵 Base64URL 访问密钥（无填充，43 字符）。
  static String generateSyncToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// 计算升级时的目标兼容日期：保留线上更新的日期，绝不倒退。
  static String resolveEffectiveCompatibilityDate(String? existingDate) {
    const bundled = CloudflareWorkerBundle.compatibilityDate;
    final trimmed = existingDate?.trim() ?? '';
    if (!_compatDatePattern.hasMatch(trimmed)) return bundled;
    return trimmed.compareTo(bundled) > 0 ? trimmed : bundled;
  }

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

  /// 读取本机保存的 Cloudflare 部署辅助配置（不包含任何云同步路径）。
  Future<CloudflareDeployProfile> loadLocalProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final accountId = (prefs.getString(_prefAccountId) ?? '').trim();
    final scriptName = (prefs.getString(_prefScriptName) ?? '').trim();
    final databaseName = (prefs.getString(_prefDatabaseName) ?? '').trim();
    final saveToken = prefs.getBool(_prefSaveToken) ?? false;
    var apiToken = '';
    if (saveToken) {
      try {
        apiToken = (await _secretStore.read(_secretApiToken))?.trim() ?? '';
      } on SecretStoreException catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudflareWorkerDeployService',
          operation: 'loadLocalProfile.readToken',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return CloudflareDeployProfile(
      apiToken: apiToken,
      accountId: accountId,
      scriptName: scriptName,
      databaseName: databaseName.isEmpty ? defaultDatabaseName : databaseName,
      saveTokenLocally: saveToken && apiToken.isNotEmpty,
    );
  }

  /// 保存本机部署辅助配置；仅当 `saveTokenLocally == true` 时才写入系统安全存储。
  Future<void> saveLocalProfile(CloudflareDeployProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefAccountId, profile.accountId.trim());
    await prefs.setString(_prefScriptName, profile.scriptName.trim());
    await prefs.setString(
      _prefDatabaseName,
      profile.databaseName.trim().isEmpty
          ? defaultDatabaseName
          : profile.databaseName.trim(),
    );
    final shouldPersistToken =
        profile.saveTokenLocally && profile.apiToken.trim().isNotEmpty;
    await prefs.setBool(_prefSaveToken, shouldPersistToken);
    if (shouldPersistToken) {
      await _secretStore.write(_secretApiToken, profile.apiToken.trim());
    } else {
      try {
        await _secretStore.delete(_secretApiToken);
      } on SecretStoreException catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudflareWorkerDeployService',
          operation: 'saveLocalProfile.deleteToken',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// 立即从系统安全存储清除已保存的 Cloudflare API Token。
  Future<void> clearSavedApiToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefSaveToken, false);
    await _secretStore.delete(_secretApiToken);
  }

  /// 加载客户端内置的 10 个 Cloudflare Worker ES Module 源码。
  Future<Map<String, String>> loadBundledModules() async {
    if (_moduleLoader != null) {
      return _moduleLoader();
    }
    final modules = <String, String>{};
    for (final fileName in CloudflareWorkerBundle.moduleFiles) {
      final content = await rootBundle.loadString(
        CloudflareWorkerBundle.assetPathFor(fileName),
      );
      modules[fileName] = content;
    }
    return modules;
  }

  /// 列出 API Token 可访问的 Cloudflare 账号列表。
  Future<List<CloudflareAccountInfo>> listAccounts(String apiToken) async {
    final token = _requireApiToken(apiToken);
    return CloudSyncTransport.withHttpClient(_injectedClient, (client) async {
      final data = await _sendCfJson(
        client,
        method: 'GET',
        path: '/accounts?per_page=50',
        apiToken: token,
      );
      final rawList = data['result'];
      final accounts = <CloudflareAccountInfo>[];
      if (rawList is List) {
        for (final item in rawList) {
          final map = _asStringMap(item);
          if (map != null) {
            final info = CloudflareAccountInfo.fromJson(map);
            if (info.id.isNotEmpty) accounts.add(info);
          }
        }
      }
      return accounts;
    });
  }

  /// 一次性探测指定账号的 `workers.dev` 子域、已有 Worker 脚本与 D1 数据库列表。
  Future<CloudflareAccountOverview> inspectAccount({
    required String apiToken,
    required String accountId,
  }) async {
    final token = _requireApiToken(apiToken);
    final accId = _requireAccountId(accountId);
    return CloudSyncTransport.withHttpClient(_injectedClient, (client) async {
      final subdomainFuture = _fetchSubdomainOrNull(client, token, accId);
      final scriptsFuture = _listWorkerScripts(client, token, accId);

      List<CloudflareD1DatabaseInfo> databases =
          const <CloudflareD1DatabaseInfo>[];
      var canListDatabases = true;
      try {
        databases = await _listD1Databases(client, token, accId);
      } on CloudflareWorkerDeployException catch (e) {
        if (e.statusCode == 403 || e.statusCode == 401) {
          canListDatabases = false;
        } else {
          rethrow;
        }
      }

      final subdomain = await subdomainFuture;
      final scripts = await scriptsFuture;
      return CloudflareAccountOverview(
        accountId: accId,
        workersSubdomain: subdomain,
        scripts: scripts,
        databases: databases,
        canListDatabases: canListDatabases,
      );
    });
  }

  /// 读取线上已有 Worker 的配置与绑定信息；未找到时返回 `null`。
  Future<CloudflareWorkerSettingsInfo?> getWorkerSettings({
    required String apiToken,
    required String accountId,
    required String scriptName,
  }) async {
    final token = _requireApiToken(apiToken);
    final accId = _requireAccountId(accountId);
    final name = _requireScriptName(scriptName);
    return CloudSyncTransport.withHttpClient(
      _injectedClient,
      (client) => _getWorkerSettings(client, token, accId, name),
    );
  }

  /// 升级已有 Cloudflare Worker（保留现有 `DB` 绑定与 `SYNC_TOKEN` 密钥）。
  Future<CloudflareWorkerDeployResult> upgradeExistingWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    CloudSyncConfig? currentSyncConfig,
    WorkerHealthChecker? healthChecker,
    bool allowDowngrade = false,
    bool allowUnverifiedTarget = false,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) async {
    final token = _requireApiToken(apiToken);
    final accId = _requireAccountId(accountId);
    final name = _requireScriptName(scriptName);

    return CloudSyncTransport.withHttpClient(_injectedClient, (client) async {
      onStage?.call(CloudflareWorkerDeployStage.inspectingWorker);
      final settings = await _getWorkerSettings(client, token, accId, name);
      if (settings == null) {
        throw CloudflareWorkerDeployException(
          '未在账号中找到名为 "$name" 的 Worker，请核对脚本名称或改用「首次一键部署」。',
          statusCode: 404,
        );
      }

      if (!allowUnverifiedTarget && !settings.hasSyncDbBinding) {
        throw CloudflareWorkerDeployException(
          '目标 Worker "$name" 未绑定名为 DB 的 D1 数据库，已阻止覆写以防误覆盖其他业务 Worker。',
        );
      }

      final canCheckHealth =
          currentSyncConfig != null &&
          currentSyncConfig.isConfigured &&
          currentSyncConfig.resolveApiUri('/api/health') != null;

      if (canCheckHealth && !allowDowngrade) {
        onStage?.call(CloudflareWorkerDeployStage.checkingRemoteVersion);
        try {
          final currentHealth = await _probeHealth(
            client,
            currentSyncConfig,
            healthChecker: healthChecker,
          );
          if (currentHealth.versionCheck.isRemoteNewer) {
            throw CloudflareWorkerDeployException(
              '线上 Worker 版本 (${currentHealth.workerVersion}) 高于当前客户端内置版本 '
              '(${CloudflareWorkerBundle.workerVersion})，已阻止降级。请先升级客户端。',
            );
          }
        } on CloudflareWorkerDeployException {
          rethrow;
        } catch (error, stackTrace) {
          // 若旧版 Worker 异常或首次修复前暂不可达，记录日志并继续升级，避免把损坏的线上脚本锁死。
          DiagnosticLogger.logError(
            scope: 'CloudflareWorkerDeployService',
            operation: 'upgradeExistingWorker.precheckHealth',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }

      onStage?.call(CloudflareWorkerDeployStage.uploadingScript);
      final modules = await loadBundledModules();
      final compatDate = resolveEffectiveCompatibilityDate(
        settings.compatibilityDate,
      );
      await _uploadWorkerModules(
        client,
        apiToken: token,
        accountId: accId,
        scriptName: name,
        metadata: <String, dynamic>{
          'main_module': CloudflareWorkerBundle.mainModule,
          'compatibility_date': compatDate,
          'keep_bindings': _keepBindingsOnUpgrade,
        },
        modules: modules,
      );

      final warnings = <String>[];
      CloudSyncHealth? verifiedHealth;
      if (canCheckHealth) {
        onStage?.call(CloudflareWorkerDeployStage.verifyingHealth);
        verifiedHealth = await _verifyHealthWithRetry(
          client,
          currentSyncConfig,
          healthChecker: healthChecker,
          maxAttempts: 3,
          expectBundledHash: true,
        );
        if (verifiedHealth == null) {
          warnings.add('Worker 代码已上传，但即时健康复检超时，请稍后手动点击「测试连接」确认。');
        }
      }

      return CloudflareWorkerDeployResult(
        accountId: accId,
        scriptName: name,
        endpoint: currentSyncConfig?.endpoint.trim(),
        databaseId: settings.syncDbBinding?.databaseId,
        health: verifiedHealth,
        warnings: warnings,
      );
    });
  }

  /// 从零首次一键部署全新云同步 Worker + D1（零命令行、自动绑定 DB 与 SYNC_TOKEN 并自建全表）。
  Future<CloudflareWorkerDeployResult> bootstrapNewWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    String databaseName = defaultDatabaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    String namespace = 'default',
    WorkerHealthChecker? healthChecker,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) async {
    final token = _requireApiToken(apiToken);
    final accId = _requireAccountId(accountId);
    final name = _requireScriptName(scriptName);
    final cleanSyncToken = syncToken.trim();
    if (cleanSyncToken.isEmpty ||
        cleanSyncToken.contains('\n') ||
        cleanSyncToken.contains('\r')) {
      throw const CloudflareWorkerDeployException('请填写有效的同步访问密钥 (SYNC_TOKEN)');
    }

    return CloudSyncTransport.withHttpClient(_injectedClient, (client) async {
      // 1. 确保账号 workers.dev 子域存在
      onStage?.call(CloudflareWorkerDeployStage.ensuringSubdomain);
      var subdomain = await _fetchSubdomainOrNull(client, token, accId);
      if (subdomain == null || subdomain.isEmpty) {
        final desiredSub = registerSubdomain?.trim().toLowerCase() ?? '';
        if (desiredSub.isEmpty) {
          throw const CloudflareWorkerDeployException(
            '当前 Cloudflare 账号尚未激活 workers.dev 子域名。请在下方填写期望的子域前缀，'
            '或先在 Cloudflare 控制台 Workers & Pages 中激活一次子域名。',
          );
        }
        if (!isValidSubdomain(desiredSub)) {
          throw const CloudflareWorkerDeployException(
            'workers.dev 子域名仅支持小写字母、数字和短横线，且不能以短横线开头或结尾。',
          );
        }
        subdomain = await _registerAccountSubdomain(
          client,
          token,
          accId,
          desiredSub,
        );
      }

      // 2. 准备或创建 D1 数据库
      onStage?.call(CloudflareWorkerDeployStage.preparingDatabase);
      String dbId;
      String dbName;
      var createdNewDb = false;
      final reuseId = existingDatabaseId?.trim() ?? '';
      if (reuseId.isNotEmpty) {
        dbId = reuseId;
        dbName = databaseName.trim().isEmpty
            ? defaultDatabaseName
            : databaseName.trim();
      } else {
        final desiredDbName = databaseName.trim().isEmpty
            ? defaultDatabaseName
            : databaseName.trim();
        if (!isValidDatabaseName(desiredDbName)) {
          throw const CloudflareWorkerDeployException(
            'D1 数据库名称仅支持字母、数字、下划线和短横线 (1-63 字符)。',
          );
        }
        final created = await _createD1Database(
          client,
          token,
          accId,
          desiredDbName,
        );
        dbId = created.uuid;
        dbName = created.name.isEmpty ? desiredDbName : created.name;
        createdNewDb = true;
      }

      // 3. 上传 Worker 模块源码 + D1 绑定 + SYNC_TOKEN Secret
      onStage?.call(CloudflareWorkerDeployStage.uploadingScript);
      final modules = await loadBundledModules();
      await _uploadWorkerModules(
        client,
        apiToken: token,
        accountId: accId,
        scriptName: name,
        metadata: <String, dynamic>{
          'main_module': CloudflareWorkerBundle.mainModule,
          'compatibility_date': CloudflareWorkerBundle.compatibilityDate,
          'bindings': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'd1', 'name': 'DB', 'database_id': dbId},
            <String, dynamic>{
              'type': 'secret_text',
              'name': 'SYNC_TOKEN',
              'text': cleanSyncToken,
            },
          ],
        },
        modules: modules,
      );

      // 4. 开启脚本的 workers.dev 路由
      onStage?.call(CloudflareWorkerDeployStage.enablingSubdomain);
      await _enableScriptSubdomain(client, token, accId, name);
      final endpoint = 'https://$name.$subdomain.workers.dev';

      // 5. 健康检查并触发 ensureSchema 冷启动建全表
      onStage?.call(CloudflareWorkerDeployStage.verifyingHealth);
      final warnings = <String>[];
      final verifyCfg = CloudSyncConfig(
        endpoint: endpoint,
        token: cleanSyncToken,
        namespace: namespace.trim().isEmpty ? 'default' : namespace.trim(),
      );
      final health = await _verifyHealthWithRetry(
        client,
        verifyCfg,
        healthChecker: healthChecker,
        maxAttempts: 4,
        expectBundledHash: true,
      );
      if (health == null) {
        warnings.add(
          'Worker 与 D1 已创建成功，但新域名路由生效稍有延迟；配置已自动填入，请几秒后点击「测试连接」完成初始化。',
        );
      }

      return CloudflareWorkerDeployResult(
        accountId: accId,
        scriptName: name,
        endpoint: endpoint,
        syncToken: cleanSyncToken,
        databaseId: dbId,
        databaseName: dbName,
        createdNewDatabase: createdNewDb,
        health: health,
        warnings: warnings,
      );
    });
  }

  Future<CloudSyncHealth?> _verifyHealthWithRetry(
    http.Client client,
    CloudSyncConfig config, {
    WorkerHealthChecker? healthChecker,
    required int maxAttempts,
    required bool expectBundledHash,
  }) async {
    CloudSyncHealth? lastHealth;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0 && _healthRetryDelay > Duration.zero) {
        await Future<void>.delayed(_healthRetryDelay);
      }
      try {
        final health = await _probeHealth(
          client,
          config,
          healthChecker: healthChecker,
        );
        lastHealth = health;
        if (!expectBundledHash || health.versionCheck.isUpToDate) {
          return health;
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudflareWorkerDeployService',
          operation: 'verifyHealthAttempt_${attempt + 1}',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return lastHealth;
  }

  Future<CloudSyncHealth> _probeHealth(
    http.Client client,
    CloudSyncConfig config, {
    WorkerHealthChecker? healthChecker,
  }) async {
    if (healthChecker != null) {
      return healthChecker(config);
    }
    final uri = config.resolveApiUri('/api/health', {
      'namespace': config.normalizedNamespace,
    });
    if (uri == null) {
      throw const CloudflareWorkerDeployException('同步服务地址格式无效');
    }
    final resp = await client
        .get(uri, headers: CloudSyncTransport.authHeaders(config.token))
        .timeout(const Duration(seconds: 20));
    final data = CloudSyncTransport.decodeJsonResponse(resp);
    return CloudSyncHealth.fromJson(data);
  }

  Future<String?> _fetchSubdomainOrNull(
    http.Client client,
    String apiToken,
    String accountId,
  ) async {
    try {
      final data = await _sendCfJson(
        client,
        method: 'GET',
        path: '/accounts/$accountId/workers/subdomain',
        apiToken: apiToken,
      );
      final result = _asStringMap(data['result']);
      final sub = (result?['subdomain'] as String?)?.trim();
      return (sub != null && sub.isNotEmpty) ? sub : null;
    } on CloudflareWorkerDeployException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<String> _registerAccountSubdomain(
    http.Client client,
    String apiToken,
    String accountId,
    String subdomain,
  ) async {
    final data = await _sendCfJson(
      client,
      method: 'PUT',
      path: '/accounts/$accountId/workers/subdomain',
      apiToken: apiToken,
      body: <String, dynamic>{'subdomain': subdomain},
    );
    final result = _asStringMap(data['result']);
    final registered = (result?['subdomain'] as String?)?.trim();
    return (registered != null && registered.isNotEmpty)
        ? registered
        : subdomain;
  }

  Future<List<CloudflareWorkerScriptInfo>> _listWorkerScripts(
    http.Client client,
    String apiToken,
    String accountId,
  ) async {
    final data = await _sendCfJson(
      client,
      method: 'GET',
      path: '/accounts/$accountId/workers/scripts',
      apiToken: apiToken,
    );
    final raw = data['result'];
    final out = <CloudflareWorkerScriptInfo>[];
    if (raw is List) {
      for (final item in raw) {
        final map = _asStringMap(item);
        if (map != null) {
          final info = CloudflareWorkerScriptInfo.fromJson(map);
          if (info.id.isNotEmpty) out.add(info);
        }
      }
    }
    return out;
  }

  Future<List<CloudflareD1DatabaseInfo>> _listD1Databases(
    http.Client client,
    String apiToken,
    String accountId,
  ) async {
    final data = await _sendCfJson(
      client,
      method: 'GET',
      path: '/accounts/$accountId/d1/database?per_page=100',
      apiToken: apiToken,
    );
    final raw = data['result'];
    final out = <CloudflareD1DatabaseInfo>[];
    if (raw is List) {
      for (final item in raw) {
        final map = _asStringMap(item);
        if (map != null) {
          final info = CloudflareD1DatabaseInfo.fromJson(map);
          if (info.uuid.isNotEmpty) out.add(info);
        }
      }
    }
    return out;
  }

  Future<CloudflareD1DatabaseInfo> _createD1Database(
    http.Client client,
    String apiToken,
    String accountId,
    String name,
  ) async {
    final data = await _sendCfJson(
      client,
      method: 'POST',
      path: '/accounts/$accountId/d1/database',
      apiToken: apiToken,
      body: <String, dynamic>{'name': name},
    );
    final result = _asStringMap(data['result']);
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

  Future<CloudflareWorkerSettingsInfo?> _getWorkerSettings(
    http.Client client,
    String apiToken,
    String accountId,
    String scriptName,
  ) async {
    final encodedName = Uri.encodeComponent(scriptName);
    try {
      final data = await _sendCfJson(
        client,
        method: 'GET',
        path: '/accounts/$accountId/workers/scripts/$encodedName/settings',
        apiToken: apiToken,
      );
      final result = _asStringMap(data['result']);
      if (result == null) return null;
      return CloudflareWorkerSettingsInfo.fromJson(scriptName, result);
    } on CloudflareWorkerDeployException catch (e) {
      if (e.statusCode == 404 || e.apiErrorCode == 10007) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> _uploadWorkerModules(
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

  Future<void> _enableScriptSubdomain(
    http.Client client,
    String apiToken,
    String accountId,
    String scriptName,
  ) async {
    final encodedName = Uri.encodeComponent(scriptName);
    await _sendCfJson(
      client,
      method: 'POST',
      path: '/accounts/$accountId/workers/scripts/$encodedName/subdomain',
      apiToken: apiToken,
      body: const <String, dynamic>{'enabled': true},
    );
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
        decoded = _asStringMap(raw);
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
        final first = _asStringMap(errors.first);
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

  String _requireApiToken(String raw) {
    final token = raw.trim();
    if (token.isEmpty) {
      throw const CloudflareWorkerDeployException('请先填写 Cloudflare API Token');
    }
    return token;
  }

  String _requireAccountId(String raw) {
    final accId = raw.trim();
    if (accId.isEmpty) {
      throw const CloudflareWorkerDeployException(
        '请先选择或填写 Cloudflare Account ID',
      );
    }
    return accId;
  }

  String _requireScriptName(String raw) {
    final name = raw.trim();
    if (!isValidScriptName(name)) {
      throw const CloudflareWorkerDeployException(
        'Worker 脚本名仅支持小写字母、数字和短横线 (1-63 字符，不能以短横线开头或结尾)',
      );
    }
    return name;
  }

  static Map<String, dynamic>? _asStringMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map<Object?, Object?>) return Map<String, dynamic>.from(raw);
    return null;
  }
}

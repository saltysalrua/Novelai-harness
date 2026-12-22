import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config/config_storage_keys.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef EnqueueWriteCallback = Future<T> Function<T>(Future<T> Function());

/// 负责配置密钥的读取、旧明文迁移、差分写入与移除清理。
class ConfigSecretCoordinator {
  ConfigSecretCoordinator({
    required this._secretStore,
    required this._unconfirmedPreferenceKeys,
    required this._enqueueWrite,
  });

  final SecretStore _secretStore;
  final Set<String> _unconfirmedPreferenceKeys;
  final EnqueueWriteCallback _enqueueWrite;

  SecretStoreException? warning;
  Map<String, String>? _confirmedSecrets;

  // ignore: deprecated_member_use_from_same_package
  bool get usesSeparateSecretStore =>
      _secretStore is! SharedPreferencesSecretStore;

  void clearWarning() {
    warning = null;
  }

  /// 尝试一次性 `readAll()` 拉取密钥快照并缓存，失败时记录告警并回退为按 key 单读。
  Future<Map<String, String>?> preloadSecretsSnapshot() async {
    try {
      final snapshot = await _secretStore.readAll();
      final copy = Map<String, String>.of(snapshot);
      _confirmedSecrets = copy;
      return copy;
    } on SecretStoreException catch (error) {
      warning ??= error;
      _confirmedSecrets = null;
      return null;
    }
  }

  Future<({String? value, bool readable})> _readSecretValue(
    String key, {
    required Map<String, String>? storedSecrets,
  }) async {
    if (storedSecrets != null) {
      return (value: storedSecrets[key], readable: true);
    }
    try {
      final value = await _secretStore.read(key);
      return (value: value, readable: true);
    } on SecretStoreException catch (error) {
      warning ??= error;
      return (value: null, readable: false);
    }
  }

  /// 读取单个密钥；若存在独立安全存储且旧 SharedPreferences 中有明文，则懒迁移并清洗。
  Future<String> readOrMigrateSecret(
    SharedPreferences prefs,
    String key, {
    Map<String, String>? storedSecrets,
  }) async {
    final legacy = prefs.getString(key);
    final secretRead = await _readSecretValue(
      key,
      storedSecrets: storedSecrets,
    );
    if (!secretRead.readable) {
      return legacy ?? '';
    }
    final stored = secretRead.value;
    if (!usesSeparateSecretStore) {
      return stored ?? '';
    }
    if (stored != null && stored.isNotEmpty) {
      if (legacy != null) {
        await _enqueueWrite(() => prefs.remove(key));
      }
      return stored;
    }
    if (legacy != null && legacy.isNotEmpty) {
      try {
        await _secretStore.write(key, legacy);
        storedSecrets?[key] = legacy;
        await _enqueueWrite(() => prefs.remove(key));
      } on SecretStoreException catch (error) {
        warning ??= error;
      }
      return legacy;
    }
    if (legacy != null) {
      await _enqueueWrite(() => prefs.remove(key));
    }
    return stored ?? '';
  }

  /// 读取或迁移键值映射型密钥（如 MCP Server 的 headers / env）。
  Future<Map<String, String>> readOrMigrateSecretMap(
    String key,
    Map<String, String> legacyMap, {
    Map<String, String>? storedSecrets,
  }) async {
    final secretRead = await _readSecretValue(
      key,
      storedSecrets: storedSecrets,
    );
    if (!secretRead.readable) {
      return legacyMap.isEmpty ? const {} : Map<String, String>.from(legacyMap);
    }
    final storedRaw = secretRead.value;
    final storedMap = parseSecretStringMap(storedRaw);
    if (storedMap.isNotEmpty) {
      return storedMap;
    }
    if (legacyMap.isNotEmpty) {
      final encoded = jsonEncode(legacyMap);
      try {
        await _secretStore.write(key, encoded);
        storedSecrets?[key] = encoded;
      } on SecretStoreException catch (error) {
        warning ??= error;
      }
      return Map<String, String>.from(legacyMap);
    }
    return const {};
  }

  /// 差分保存单个密钥；失败项保留在 `_unconfirmedPreferenceKeys` 以防下次跳过。
  Future<void> saveChangedSecret(String key, String value) async {
    final String current;
    if (_confirmedSecrets != null) {
      current = _confirmedSecrets![key] ?? '';
    } else {
      current = (await _secretStore.read(key)) ?? '';
    }
    if (current == value && !_unconfirmedPreferenceKeys.contains(key)) {
      return;
    }
    _unconfirmedPreferenceKeys.add(key);
    if (value.isEmpty) {
      await _secretStore.delete(key);
      _confirmedSecrets?.remove(key);
    } else {
      await _secretStore.write(key, value);
      _confirmedSecrets?[key] = value;
    }
    _unconfirmedPreferenceKeys.remove(key);
  }

  /// 批量持久化配置中的所有密钥并清理已删除的供应商/MCP 密钥与旧明文项。
  /// 返回 `(error, hasAnyNonEmptySecret)`，由调用方在偏好落盘后决定是否抛出异常。
  Future<({SecretStoreException? error, bool hasAnyNonEmptySecret})>
  saveAllConfigSecrets(SharedPreferences prefs, AppConfig config) async {
    final previousProviderIds = extractIdsFromJsonList(
      prefs.getString(ConfigStorageKeys.llmProviders),
    );
    final previousMcpServerIds = extractIdsFromJsonList(
      prefs.getString(ConfigStorageKeys.mcpServers),
    );
    final currentProviderIds = {for (final p in config.llmProviders) p.id};
    final currentMcpServerIds = {for (final s in config.mcpServers) s.id};

    final topLevelSecrets = <String, String>{
      ConfigStorageKeys.novelAiKey: config.novelAiKey,
      ConfigStorageKeys.anySearchApiKey: config.anySearchApiKey,
      ConfigStorageKeys.promptSyncToken: config.promptSyncToken,
      ConfigStorageKeys.cloudSyncE2eePassphrase: config.cloudSyncE2eePassphrase,
      ConfigStorageKeys.semanticEmbeddingApiKey:
          config.semanticSearch.embeddingApiKey,
      ConfigStorageKeys.semanticRerankApiKey:
          config.semanticSearch.rerankApiKey,
    };
    final secrets = <String, String>{
      ...topLevelSecrets,
      for (final provider in config.llmProviders)
        ConfigStorageKeys.llmProviderApiKeySecretKey(provider.id):
            provider.apiKey,
      for (final removedId in previousProviderIds.difference(
        currentProviderIds,
      ))
        ConfigStorageKeys.llmProviderApiKeySecretKey(removedId): '',
      for (final server in config.mcpServers) ...{
        ConfigStorageKeys.mcpServerHeadersSecretKey(server.id):
            server.headers.isEmpty ? '' : jsonEncode(server.headers),
        ConfigStorageKeys.mcpServerEnvSecretKey(server.id): server.env.isEmpty
            ? ''
            : jsonEncode(server.env),
      },
      for (final removedId in previousMcpServerIds.difference(
        currentMcpServerIds,
      )) ...{
        ConfigStorageKeys.mcpServerHeadersSecretKey(removedId): '',
        ConfigStorageKeys.mcpServerEnvSecretKey(removedId): '',
      },
    };

    SecretStoreException? secretSaveError;
    final hasAnyNonEmptySecret = secrets.values.any((v) => v.isNotEmpty);
    var readAllFailed = false;
    try {
      if (_confirmedSecrets == null) {
        try {
          final snapshot = await _secretStore.readAll();
          _confirmedSecrets = Map<String, String>.of(snapshot);
        } on SecretStoreException catch (error) {
          warning ??= error;
          readAllFailed = true;
        }
      }
      for (final entry in secrets.entries) {
        await saveChangedSecret(entry.key, entry.value);
      }
      if (!readAllFailed) {
        warning = null;
      }
      if (usesSeparateSecretStore) {
        for (final legacyKey in topLevelSecrets.keys) {
          if (prefs.containsKey(legacyKey)) {
            await prefs.remove(legacyKey);
          }
        }
        if (prefs.containsKey(ConfigStorageKeys.llmApiKey)) {
          await prefs.remove(ConfigStorageKeys.llmApiKey);
        }
      }
    } on SecretStoreException catch (error) {
      warning = error;
      secretSaveError = error;
    }
    return (error: secretSaveError, hasAnyNonEmptySecret: hasAnyNonEmptySecret);
  }

  /// 加载多供应商列表并从 SecretStore 恢复/迁移 API Key；为空时迁移旧单配置。
  Future<List<LlmProviderConfig>> loadLlmProviders(
    SharedPreferences prefs, {
    required bool autoImportCredentials,
    Map<String, String>? storedSecrets,
  }) async {
    final providers = <LlmProviderConfig>[];
    final providersJson = prefs.getString(ConfigStorageKeys.llmProviders);
    if (providersJson != null && providersJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(providersJson) as List<dynamic>;
        var needsProvidersJsonRewrite = false;
        for (final item in decoded) {
          if (item is! Map) continue;
          final rawMap = Map<String, dynamic>.from(item);
          if (rawMap.containsKey('apiKey')) {
            needsProvidersJsonRewrite = true;
          }
          final parsed = LlmProviderConfig.fromJson(rawMap);
          final resolved = await _resolveProviderApiKey(
            parsed,
            storedSecrets: storedSecrets,
            onWriteFailure: () => needsProvidersJsonRewrite = false,
          );
          providers.add(parsed.copyWith(apiKey: resolved));
        }
        if (needsProvidersJsonRewrite &&
            usesSeparateSecretStore &&
            warning == null) {
          await _enqueueWrite(
            () => prefs.setString(
              ConfigStorageKeys.llmProviders,
              jsonEncode(providers.map((p) => p.toJson()).toList()),
            ),
          );
        }
        if (usesSeparateSecretStore &&
            warning == null &&
            prefs.containsKey(ConfigStorageKeys.llmApiKey)) {
          await _enqueueWrite(() => prefs.remove(ConfigStorageKeys.llmApiKey));
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadLlmProviders',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    if (providers.isNotEmpty) return providers;
    return _buildLegacyProviders(
      prefs,
      autoImportCredentials: autoImportCredentials,
      storedSecrets: storedSecrets,
    );
  }

  Future<String> _resolveProviderApiKey(
    LlmProviderConfig parsed, {
    required Map<String, String>? storedSecrets,
    required void Function() onWriteFailure,
  }) async {
    final secretKey = ConfigStorageKeys.llmProviderApiKeySecretKey(parsed.id);
    final secretRead = await _readSecretValue(
      secretKey,
      storedSecrets: storedSecrets,
    );
    final storedKey = secretRead.value;
    if (storedKey != null && storedKey.isNotEmpty) {
      return storedKey;
    }
    if (parsed.apiKey.isNotEmpty) {
      if (secretRead.readable) {
        try {
          await _secretStore.write(secretKey, parsed.apiKey);
          storedSecrets?[secretKey] = parsed.apiKey;
        } on SecretStoreException catch (error) {
          warning ??= error;
          onWriteFailure();
        }
      } else {
        onWriteFailure();
      }
      return parsed.apiKey;
    }
    return '';
  }

  Future<List<LlmProviderConfig>> _buildLegacyProviders(
    SharedPreferences prefs, {
    required bool autoImportCredentials,
    required Map<String, String>? storedSecrets,
  }) async {
    final legacyBase =
        prefs.getString(ConfigStorageKeys.llmBaseUrl) ??
        LlmProviderConfig.defaultDeepSeekProvider.baseUrl;
    final deepSeekSecretKey = ConfigStorageKeys.llmProviderApiKeySecretKey(
      'deepseek',
    );
    final deepSeekRead = await _readSecretValue(
      deepSeekSecretKey,
      storedSecrets: storedSecrets,
    );
    final storedDeepSeekKey = deepSeekRead.value;
    final legacyPrefsKey = prefs.getString(ConfigStorageKeys.llmApiKey);
    final String legacyKey;
    if (storedDeepSeekKey != null && storedDeepSeekKey.isNotEmpty) {
      legacyKey = storedDeepSeekKey;
      if (usesSeparateSecretStore && legacyPrefsKey != null) {
        await _enqueueWrite(() => prefs.remove(ConfigStorageKeys.llmApiKey));
      }
    } else if (legacyPrefsKey != null && legacyPrefsKey.isNotEmpty) {
      var migrated = false;
      if (deepSeekRead.readable) {
        try {
          await _secretStore.write(deepSeekSecretKey, legacyPrefsKey);
          storedSecrets?[deepSeekSecretKey] = legacyPrefsKey;
          migrated = true;
        } on SecretStoreException catch (error) {
          warning ??= error;
        }
      }
      if (migrated && usesSeparateSecretStore) {
        await _enqueueWrite(() => prefs.remove(ConfigStorageKeys.llmApiKey));
      }
      legacyKey = legacyPrefsKey;
    } else {
      if (usesSeparateSecretStore &&
          warning == null &&
          legacyPrefsKey != null) {
        await _enqueueWrite(() => prefs.remove(ConfigStorageKeys.llmApiKey));
      }
      legacyKey =
          (autoImportCredentials
              ? Platform.environment['DEEPSEEK_API_KEY'] ??
                    Platform.environment['OPENAI_API_KEY']
              : null) ??
          '';
    }
    final legacyModel = prefs.getString(ConfigStorageKeys.llmModel);
    final legacyTemp = prefs.getDouble(ConfigStorageKeys.llmTemperature) ?? 1.0;
    final legacyProviderJson = <String, dynamic>{
      'id': 'deepseek',
      'name': 'DeepSeek',
      'baseUrl': legacyBase,
      'protocol': LlmProtocol.openAiChat.id,
      'apiKey': legacyKey,
      'temperature': legacyTemp,
      'model': ?legacyModel,
    };
    return [
      LlmProviderConfig.fromJson(legacyProviderJson),
      ...LlmProviderConfig.defaultProviders.where((p) => p.id != 'deepseek'),
    ];
  }

  /// 加载 MCP 服务列表并从 SecretStore 恢复/迁移 headers 与 env。
  Future<List<McpServerConfig>> loadMcpServers(
    SharedPreferences prefs, {
    Map<String, String>? storedSecrets,
  }) async {
    final mcpServers = <McpServerConfig>[];
    final mcpServersJson = prefs.getString(ConfigStorageKeys.mcpServers);
    if (mcpServersJson == null || mcpServersJson.isEmpty) return mcpServers;
    try {
      final decoded = jsonDecode(mcpServersJson) as List<dynamic>;
      var needsMcpJsonRewrite = false;
      for (final item in decoded) {
        if (item is! Map) continue;
        final rawMap = Map<String, dynamic>.from(item);
        if (rawMap.containsKey('headers') || rawMap.containsKey('env')) {
          needsMcpJsonRewrite = true;
        }
        final parsed = McpServerConfig.fromJson(rawMap);
        final resolvedHeaders = await readOrMigrateSecretMap(
          ConfigStorageKeys.mcpServerHeadersSecretKey(parsed.id),
          parsed.headers,
          storedSecrets: storedSecrets,
        );
        final resolvedEnv = await readOrMigrateSecretMap(
          ConfigStorageKeys.mcpServerEnvSecretKey(parsed.id),
          parsed.env,
          storedSecrets: storedSecrets,
        );
        mcpServers.add(
          parsed.copyWith(headers: resolvedHeaders, env: resolvedEnv),
        );
      }
      if (needsMcpJsonRewrite && usesSeparateSecretStore && warning == null) {
        await _enqueueWrite(
          () => prefs.setString(
            ConfigStorageKeys.mcpServers,
            jsonEncode(mcpServers.map((s) => s.toJson()).toList()),
          ),
        );
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'loadMcpServers',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return mcpServers;
  }

  static Set<String> extractIdsFromJsonList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return {
          for (final item in decoded)
            if (item is Map && item['id'] is String)
              (item['id'] as String).trim(),
        }..removeWhere((id) => id.isEmpty);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'extractIdsFromJsonList',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const {};
  }

  static Map<String, String> parseSecretStringMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key.toString().trim().isNotEmpty)
              entry.key.toString().trim(): entry.value?.toString() ?? '',
        };
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'parseSecretStringMap',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const {};
  }
}

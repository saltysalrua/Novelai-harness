import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本机 Cloudflare Worker 部署辅助配置存储（仅存于本机 SharedPreferences + SecretStore，绝不进入云同步）。
class CloudflareDeployProfileStore {
  CloudflareDeployProfileStore({
    SecretStore? secretStore,
    this.defaultDatabaseName = 'prompt_library_sync',
  }) : _secretStore = secretStore ?? FlutterSecureStorageSecretStore();

  static const String _prefAccountId = 'cloudflare_deploy_account_id';
  static const String _prefScriptName = 'cloudflare_deploy_script_name';
  static const String _prefDatabaseName = 'cloudflare_deploy_database_name';
  static const String _prefSaveToken = 'cloudflare_deploy_save_token';
  static const String _secretApiToken = 'cloudflare_deploy_api_token';

  final SecretStore _secretStore;
  final String defaultDatabaseName;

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
}

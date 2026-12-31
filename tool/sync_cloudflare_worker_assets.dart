import 'dart:io';

import 'gates/static_gates.dart';

/// 将 `cloudflare/prompt-library-sync/src/*.js` 的源码、版本与确定性构建指纹
/// 同步到 `constants.js`、`assets/cloudflare_worker/` 与
/// `lib/data/models/cloud_sync/cloudflare_worker_bundle.dart`。
void main() {
  final srcDir = Directory('cloudflare/prompt-library-sync/src');
  final assetDir = Directory('assets/cloudflare_worker');
  final wranglerFile = File('cloudflare/prompt-library-sync/wrangler.toml');
  final bundleFile = File(
    'lib/data/models/cloud_sync/cloudflare_worker_bundle.dart',
  );

  if (!srcDir.existsSync() || !wranglerFile.existsSync()) {
    stderr.writeln(
      '[sync-worker] 缺少 cloudflare/prompt-library-sync/src 或 wrangler.toml。',
    );
    exitCode = 1;
    return;
  }

  final srcFiles = <String, String>{};
  for (final entity in srcDir.listSync()) {
    if (entity is! File) continue;
    final name = entity.path.replaceAll('\\', '/').split('/').last;
    if (!name.endsWith('.js')) continue;
    srcFiles[name] = entity.readAsStringSync().replaceAll('\r\n', '\n');
  }
  final fileNames = srcFiles.keys.toList()..sort();
  if (!srcFiles.containsKey('constants.js')) {
    stderr.writeln('[sync-worker] 未找到 constants.js。');
    exitCode = 1;
    return;
  }

  final buildHash = computeCloudflareWorkerBuildHash(srcFiles);
  final constantsFile = File('${srcDir.path}/constants.js');
  final updatedConstants = srcFiles['constants.js']!.replaceFirst(
    RegExp(
      r'''^export const WORKER_BUILD_HASH = ['"][^'"]*['"];$''',
      multiLine: true,
    ),
    "export const WORKER_BUILD_HASH = '$buildHash';",
  );
  if (updatedConstants != srcFiles['constants.js']) {
    constantsFile.writeAsStringSync(updatedConstants);
    srcFiles['constants.js'] = updatedConstants;
  }

  final protoMatch = RegExp(
    r'export const PROTOCOL_VERSION = (\d+);',
  ).firstMatch(updatedConstants);
  final versionMatch = RegExp(
    r'''export const WORKER_VERSION = ['"]([^'"]+)['"];''',
  ).firstMatch(updatedConstants);
  final wranglerSource = wranglerFile.readAsStringSync();
  final compatMatch = RegExp(
    r'''^compatibility_date\s*=\s*['"]([^'"]+)['"]''',
    multiLine: true,
  ).firstMatch(wranglerSource);
  final mainMatch = RegExp(
    r'''^main\s*=\s*['"]([^'"]+)['"]''',
    multiLine: true,
  ).firstMatch(wranglerSource);

  if (protoMatch == null ||
      versionMatch == null ||
      compatMatch == null ||
      mainMatch == null) {
    stderr.writeln('[sync-worker] 无法从 constants.js 或 wrangler.toml 解析元数据。');
    exitCode = 1;
    return;
  }

  final protocolVersion = int.parse(protoMatch.group(1)!);
  final workerVersion = versionMatch.group(1)!;
  final compatibilityDate = compatMatch.group(1)!;
  final mainModule = mainMatch.group(1)!.replaceFirst(RegExp(r'^src/'), '');

  assetDir.createSync(recursive: true);
  for (final entity in assetDir.listSync()) {
    if (entity is! File) continue;
    final name = entity.path.replaceAll('\\', '/').split('/').last;
    if (!srcFiles.containsKey(name)) {
      entity.deleteSync();
    }
  }
  for (final name in fileNames) {
    File('${assetDir.path}/$name').writeAsStringSync(srcFiles[name]!);
  }

  final moduleLines = fileNames.map((name) => "    '$name',").join('\n');
  bundleFile.writeAsStringSync('''/// 客户端内置配套 Cloudflare Worker 源码元数据清单。
///
/// 由 `dart run tool/sync_cloudflare_worker_assets.dart` 维护，并由
/// `tool/gates.dart` 的 Worker 资产同步门禁强制校验与
/// `cloudflare/prompt-library-sync/src/` 及 `assets/cloudflare_worker/` 零漂移。
abstract final class CloudflareWorkerBundle {
  static const int protocolVersion = $protocolVersion;
  static const String workerVersion = '$workerVersion';
  static const String workerBuildHash = '$buildHash';
  static const String compatibilityDate = '$compatibilityDate';
  static const String mainModule = '$mainModule';
  static const String assetDirectory = 'assets/cloudflare_worker';

  static const List<String> moduleFiles = <String>[
$moduleLines
  ];

  static String assetPathFor(String fileName) => '\$assetDirectory/\$fileName';
}
''');

  stdout.writeln(
    '[sync-worker] 已同步 ${fileNames.length} 个 Worker 模块 (v$workerVersion · $buildHash · compat=$compatibilityDate)。',
  );
}

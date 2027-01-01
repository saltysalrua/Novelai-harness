import 'dart:convert';
import 'dart:io';

import 'gates/dev_story_codegen.dart';

/// 扫描 `lib/ui/developer/stories/` 下的 `@DevStory` 注解并自动生成
/// `lib/ui/developer/generated_story_registry.g.dart`。
///
/// 传 `--check` 时仅校验现有注册表是否与源码一致（不写文件）。
Future<void> main(List<String> args) async {
  final checkOnly = args.contains('--check');
  final result = generateDevStoryRegistry();
  if (!result.ok) {
    for (final error in result.errors) {
      stderr.writeln('[gen-dev-stories] $error');
    }
    exitCode = 1;
    return;
  }

  final targetFile = File(kDevStoryRegistryRelPath);
  if (checkOnly) {
    if (!targetFile.existsSync()) {
      stderr.writeln('[gen-dev-stories] 缺少 $kDevStoryRegistryRelPath。');
      exitCode = 1;
      return;
    }
    final existing = targetFile.readAsStringSync().replaceAll('\r\n', '\n');
    if (normalizeGeneratedRegistryForComparison(existing) !=
        normalizeGeneratedRegistryForComparison(result.generatedSource)) {
      stderr.writeln(
        '[gen-dev-stories] $kDevStoryRegistryRelPath 已过期，请执行：dart run tool/gen_dev_stories.dart',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln(
      '[gen-dev-stories] 校验通过：已注册 ${result.stories.length} 个开发者故事。',
    );
    return;
  }

  targetFile.parent.createSync(recursive: true);
  final formatted = await _formatDartSource(result.generatedSource);
  targetFile.writeAsStringSync(formatted);
  stdout.writeln(
    '[gen-dev-stories] 已生成 $kDevStoryRegistryRelPath（共 ${result.stories.length} 个故事）。',
  );
}

Future<String> _formatDartSource(String source) async {
  final process = await Process.start('dart', const [
    'format',
    '--output=show',
    '--summary=none',
  ], runInShell: true);
  process.stdin.add(utf8.encode(source));
  await process.stdin.close();
  final formatted = await process.stdout.transform(utf8.decoder).join();
  final code = await process.exitCode;
  if (code != 0 || formatted.trim().isEmpty) {
    return source;
  }
  return formatted.replaceAll('\r\n', '\n');
}

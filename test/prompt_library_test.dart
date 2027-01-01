import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_inbox_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_sync_metadata_store.dart';
import 'package:novelai_harness/data/services/prompt_library_search.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_sqlite_store.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';
import 'package:path/path.dart' as p;

import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/in_memory_secret_store.dart';
import 'helpers/symlink_test_helper.dart';
import 'helpers/test_png_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PromptLibraryService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('prompt_lib_test_');
    service = PromptLibraryService();
    service.setCustomStorageDirectory(tempDir.path);
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('PromptComboEntry Model Tests', () {
    test('isCharacter should be true for 角色 or character', () {
      final e1 = PromptComboEntry(
        id: '1',
        title: 'Miku',
        category: '角色',
        prompt: '1girl, hatsune miku',
        negativePrompt: 'low quality',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(e1.isCharacter, isTrue);

      final e2 = PromptComboEntry(
        id: '2',
        title: 'Miku',
        category: 'Character',
        prompt: '1girl, hatsune miku',
        negativePrompt: 'low quality',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(e2.isCharacter, isTrue);

      final e3 = PromptComboEntry(
        id: '3',
        title: 'Watercolor',
        category: '风格',
        prompt: 'watercolor style',
        negativePrompt: 'bad',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(e3.isCharacter, isFalse);
    });

    test(
      'copyWith preserves negativePrompt for style and cleans style/negative fields on other categories',
      () {
        final charEntry = PromptComboEntry(
          id: '1',
          title: 'Miku',
          category: '角色',
          prompt: '1girl, hatsune miku',
          negativePrompt: 'bad hands, lowres',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final styleEntry = charEntry.copyWith(
          category: '风格',
          prefixPrompt: 'artist:foo',
          suffixPrompt: 'very aesthetic',
        );
        expect(styleEntry.category, '风格');
        expect(styleEntry.isStyle, isTrue);
        expect(styleEntry.negativePrompt, 'bad hands, lowres');
        expect(styleEntry.prefixPrompt, 'artist:foo');
        expect(styleEntry.suffixPrompt, 'very aesthetic');

        final attireEntry = styleEntry.copyWith(category: '服装');
        expect(attireEntry.category, '服装');
        expect(attireEntry.isCharacter, isFalse);
        expect(attireEntry.isStyle, isFalse);
        expect(attireEntry.negativePrompt, '');
        expect(attireEntry.prefixPrompt, '');
        expect(attireEntry.suffixPrompt, '');
      },
    );

    test(
      'style entry toJson and fromJson round-trip keeps affixes and negativePrompt',
      () {
        final original = PromptComboEntry(
          id: 'style_100',
          title: '水彩厚涂',
          category: '风格',
          prefixPrompt: 'artist:foo, watercolor style',
          suffixPrompt: 'very aesthetic, soft lighting',
          negativePrompt: '3d, photorealistic',
          createdAt: DateTime(2026, 8, 1),
          updatedAt: DateTime(2026, 8, 2),
          tags: ['watercolor'],
        );

        final json = original.toJson();
        expect(json['prefixPrompt'], 'artist:foo, watercolor style');
        expect(json['suffixPrompt'], 'very aesthetic, soft lighting');
        expect(json['negativePrompt'], '3d, photorealistic');

        final reconstructed = PromptComboEntry.fromJson(json);
        expect(reconstructed.prefixPrompt, original.prefixPrompt);
        expect(reconstructed.suffixPrompt, original.suffixPrompt);
        expect(reconstructed.negativePrompt, original.negativePrompt);
        expect(reconstructed.hasEffectiveContent, isTrue);
      },
    );

    test('toJson and fromJson round-trip keeps values intact', () {
      final original = PromptComboEntry(
        id: 'c100',
        title: '赛博朋克少女',
        category: '角色',
        prompt: '1girl, cybernetic, neon',
        negativePrompt: 'worst quality, bad anatomy',
        previewImagePath: '/path/to/img.png',
        createdAt: DateTime(2026, 8, 1),
        updatedAt: DateTime(2026, 8, 2),
        isFavorite: true,
        isBuiltin: false,
        tags: ['cyberpunk', 'girl'],
      );

      final json = original.toJson();
      expect(json['negativePrompt'], 'worst quality, bad anatomy');

      final reconstructed = PromptComboEntry.fromJson(json);
      expect(reconstructed.id, original.id);
      expect(reconstructed.title, original.title);
      expect(reconstructed.category, original.category);
      expect(reconstructed.prompt, original.prompt);
      expect(reconstructed.negativePrompt, original.negativePrompt);
      expect(reconstructed.previewImagePath, original.previewImagePath);
      expect(reconstructed.isFavorite, isTrue);
      expect(reconstructed.tags, ['cyberpunk', 'girl']);
    });
  });

  group('PromptLibraryService Persistence Tests', () {
    test(
      'loadEntries returns empty on first launch (no builtin seeding)',
      () async {
        final entries = await service.loadEntries();
        expect(entries, isEmpty);
        expect(service.cachedEntries, isEmpty);
      },
    );

    test('deleteAll then reload stays empty (entries never respawn)', () async {
      // 先新增两条自定义条目
      for (var i = 0; i < 2; i++) {
        await service.addEntry(
          PromptComboEntry(
            id: 'e$i',
            title: '预设$i',
            category: '风格',
            prompt: 'prompt $i',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
      }
      expect((await service.loadEntries()).length, 2);

      // 删空全部条目 (磁盘上保存空数组)
      final all = await service.loadEntries();
      for (final e in all) {
        await service.deleteEntry(e.id);
      }
      expect(await service.loadEntries(), isEmpty);

      // 重启语义：重新加载不得有任何条目复活
      final reloaded = await service.loadEntries();
      expect(reloaded, isEmpty);
      expect(service.cachedEntries, isEmpty);

      // 空词库下新增后重启，仅保留新增条目
      await service.addEntry(
        PromptComboEntry(
          id: 'solo_1',
          title: '唯一预设',
          category: '风格',
          prompt: 'solo',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      final finalList = await service.loadEntries();
      expect(finalList.length, 1);
      expect(finalList.first.id, 'solo_1');
    });

    test('addEntry, updateEntry, deleteEntry CRUD workflow', () async {
      await service.loadEntries();

      final newEntry = PromptComboEntry(
        id: 'custom_001',
        title: '测试自定义角色',
        category: '角色',
        prompt: '1girl, test prompt',
        negativePrompt: 'test negative',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await service.addEntry(newEntry);
      var current = await service.loadEntries();
      expect(current.first.id, 'custom_001');

      final updated = newEntry.copyWith(title: '修改后的名称');
      await service.updateEntry(updated);
      current = await service.loadEntries();
      expect(current.firstWhere((e) => e.id == 'custom_001').title, '修改后的名称');

      await service.deleteEntry('custom_001');
      current = await service.loadEntries();
      expect(current.any((e) => e.id == 'custom_001'), isFalse);
    });

    test(
      'savePreviewImageBytes saves file to prompt_previews folder',
      () async {
        final dummyBytes = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
        final savedPath = await service.savePreviewImageBytes(dummyBytes);
        expect(savedPath, isNotNull);
        final file = File(savedPath!);
        expect(file.existsSync(), isTrue);
        expect(await file.readAsBytes(), dummyBytes);
      },
    );

    test(
      'updateEntry removes old managed preview file when image changes',
      () async {
        final bytes1 = Uint8List.fromList([1, 1, 1]);
        final bytes2 = Uint8List.fromList([2, 2, 2]);
        final path1 = await service.savePreviewImageBytes(bytes1);
        final path2 = await service.savePreviewImageBytes(bytes2);
        expect(File(path1!).existsSync(), isTrue);

        final entry = PromptComboEntry(
          id: 'preview_swap',
          title: '预览图更换测试',
          category: '风格',
          prompt: 'test prompt',
          previewImagePath: path1,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        await service.addEntry(entry);

        // 更换为另一张预览图后，旧托管文件应被清理
        await service.updateEntry(entry.copyWith(previewImagePath: path2));
        final reloaded = await service.loadEntries();
        final updated = reloaded.firstWhere((e) => e.id == 'preview_swap');
        expect(updated.previewImagePath, path2);
        expect(File(path1).existsSync(), isFalse);
        expect(File(path2!).existsSync(), isTrue);
      },
    );

    test(
      'deleteEntry only deletes preview files inside managed directory',
      () async {
        // 外部路径的预览图 (例如导入 JSON 携带的任意路径) 不应被删除
        final outsideFile = File('${tempDir.path}/outside_image.png');
        outsideFile.writeAsBytesSync([9, 9, 9]);

        final entry = PromptComboEntry(
          id: 'outside_preview',
          title: '外部预览图',
          category: '风格',
          prompt: 'test prompt',
          previewImagePath: outsideFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        await service.addEntry(entry);

        await service.deleteEntry('outside_preview');
        expect(File(outsideFile.path).existsSync(), isTrue);
      },
    );

    test('export and import json', () async {
      // 先准备两条自定义条目再导出
      await service.saveEntries([
        PromptComboEntry(
          id: 'exp_1',
          title: '导出预设',
          category: '风格',
          prompt: 'export prompt',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ]);

      final jsonString = await service.exportToJson();
      expect(jsonString.contains('导出预设'), isTrue);

      final count = await service.importFromJson(jsonString, replaceAll: true);
      expect(count, 1);
    });

    test(
      'importFromJson strips out-of-bounds, traversal, and escaping symlink paths while preserving Vibe encodings',
      () async {
        final outsideDir = await Directory.systemTemp.createTemp(
          'prompt_lib_outside_',
        );
        addTearDown(() async {
          if (outsideDir.existsSync()) {
            outsideDir.deleteSync(recursive: true);
          }
        });

        final canaryFile = File(
          '${outsideDir.path}${Platform.pathSeparator}canary.txt',
        );
        await canaryFile.writeAsString('SECRET_CANARY_OUTSIDE_PREVIEW_DIR');

        final previewDir = await service.getPreviewDirectory();
        final validManaged = File(
          '${previewDir.path}${Platform.pathSeparator}valid_managed.png',
        );
        await validManaged.writeAsBytes(const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);

        final escapeLink = await tryCreateTestSymlink(
          '${previewDir.path}${Platform.pathSeparator}escape_link.png',
          canaryFile.path,
        );

        final traversalPath =
            '${previewDir.path}${Platform.pathSeparator}..${Platform.pathSeparator}..${Platform.pathSeparator}${outsideDir.path.split(Platform.pathSeparator).last}${Platform.pathSeparator}canary.txt';

        final craftedJson = jsonEncode([
          {
            'id': 'crafted_1',
            'title': 'Crafted Import',
            'prompt': '1girl, solo',
            'category': '角色',
            'previewImagePath': canaryFile.path,
            'preciseReferences': [
              {'id': 'p_outside', 'imagePath': canaryFile.path},
              {'id': 'p_traversal', 'imagePath': traversalPath},
              if (escapeLink != null)
                {'id': 'p_symlink', 'imagePath': escapeLink.path},
              {'id': 'p_valid', 'imagePath': validManaged.path},
            ],
            'vibeReferences': [
              {
                'id': 'v_with_encoding',
                'displayName': 'Encoded Vibe',
                'rawImagePath': canaryFile.path,
                'thumbnailPath': escapeLink?.path ?? canaryFile.path,
                'encodingsByModel': {'nai-diffusion-4-5-full': 'ENCODED_VEC'},
              },
              {
                'id': 'v_no_encoding',
                'displayName': 'Raw Only Outside',
                'rawImagePath': canaryFile.path,
              },
            ],
          },
        ]);

        final importedCount = await service.importFromJson(
          craftedJson,
          replaceAll: true,
        );
        expect(importedCount, 1);

        final entries = await service.loadEntries();
        final entry = entries.singleWhere((e) => e.id == 'crafted_1');
        expect(entry.previewImagePath, isNull);
        expect(entry.preciseReferences.map((r) => r.id).toList(), ['p_valid']);
        expect(entry.vibeReferences.map((v) => v.id).toList(), [
          'v_with_encoding',
        ]);
        expect(entry.vibeReferences.single.rawImagePath, isNull);
        expect(entry.vibeReferences.single.thumbnailPath, isNull);
        expect(
          entry
              .vibeReferences
              .single
              .encodingsByModel['nai-diffusion-4-5-full'],
          'ENCODED_VEC',
        );

        // exportToJson must omit machine-specific local filesystem paths
        final exportedJson = await service.exportToJson();
        expect(exportedJson, isNot(contains(previewDir.path)));
        expect(exportedJson, isNot(contains('valid_managed.png')));
        expect(exportedJson, contains('ENCODED_VEC'));
      },
    );
  });

  group('StudioViewModel Library Mixin Tests', () {
    test(
      'applyPromptCombo appends or replaces main and negative prompts',
      () async {
        final vm = StudioViewModel(
          configService: ConfigService.forTesting(),
          promptLibraryService: service,
        );
        await vm.init();

        vm.updatePrompt('1girl');
        vm.updateNegativePrompt('lowres');

        final charCombo = PromptComboEntry(
          id: 'char_1',
          title: '初音',
          category: '角色',
          prompt: 'hatsune miku, aqua hair',
          negativePrompt: 'bad hands',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        // 追加模式 (replace = false)
        vm.library.applyCombo(charCombo, replace: false);
        expect(vm.params.prompt, '1girl, hatsune miku, aqua hair');
        expect(vm.params.negativePrompt, 'lowres, bad hands');

        // 替换模式 (replace = true)
        vm.library.applyCombo(charCombo, replace: true);
        expect(vm.params.prompt, 'hatsune miku, aqua hair');
        expect(vm.params.negativePrompt, 'bad hands');
      },
    );

    test(
      'applyPromptCombo for style does not affect negative prompt',
      () async {
        final vm = StudioViewModel(
          configService: ConfigService.forTesting(),
          promptLibraryService: service,
        );
        await vm.init();

        vm.updatePrompt('1girl');
        vm.updateNegativePrompt('lowres, bad hands');

        final styleCombo = PromptComboEntry(
          id: 'style_1',
          title: '水彩',
          category: '风格',
          prompt: 'watercolor style',
          negativePrompt: '',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        vm.library.applyCombo(styleCombo, replace: false);
        expect(vm.params.prompt, '1girl, watercolor style');
        // 负向词保持不变
        expect(vm.params.negativePrompt, 'lowres, bad hands');
      },
    );

    test('applyPromptCombo asCharacter adds a character prompt', () async {
      final vm = StudioViewModel(
        configService: ConfigService.forTesting(),
        promptLibraryService: service,
      );
      await vm.init();

      final charCombo = PromptComboEntry(
        id: 'char_1',
        title: '初音',
        category: '角色',
        prompt: 'hatsune miku, aqua hair',
        negativePrompt: 'bad hands',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      vm.library.applyCombo(charCombo, asCharacter: true);
      expect(vm.params.characterPrompts.isNotEmpty, isTrue);
      expect(vm.params.characterPrompts.last.prompt, 'hatsune miku, aqua hair');
      expect(vm.params.characterPrompts.last.negativePrompt, 'bad hands');
      expect(vm.params.characterPrompts.last.enabled, isTrue);
    });

    test(
      'searchAsSuggestions suggests all combos with prompt as insertText and isPromptCombo true',
      () async {
        // 准备自定义词库条目 (不再有内置预设)
        final now = DateTime.now();
        await service.saveEntries([
          PromptComboEntry(
            id: 's_watercolor',
            title: '日系二次元水彩风',
            category: '风格',
            prompt: 'watercolor style, pastel',
            createdAt: now,
            updatedAt: now,
            tags: ['watercolor'],
          ),
          PromptComboEntry(
            id: 's_miku',
            title: '初音未来 (Hatsune Miku)',
            category: '角色',
            prompt: '1girl, hatsune miku',
            negativePrompt: 'lowres',
            createdAt: now,
            updatedAt: now,
            tags: ['miku'],
          ),
        ]);

        // 查询水彩 (风格条目)
        final styleMatches = service.searchAsSuggestions('水彩');
        expect(styleMatches.isNotEmpty, isTrue);
        final match = styleMatches.first;
        expect(match.tag, '日系二次元水彩风');
        expect(match.customCategoryLabel, '风格');
        expect(match.insertText, contains('watercolor style'));
        expect(match.isPromptCombo, isTrue);

        // 角色分类条目 (如 初音未来) 同样支持补全，且 insertText 仅为主提示词
        final charMatches = service.searchAsSuggestions('初音');
        expect(charMatches.isNotEmpty, isTrue);
        final charMatch = charMatches.first;
        expect(charMatch.tag, '初音未来 (Hatsune Miku)');
        expect(charMatch.customCategoryLabel, '角色');
        expect(charMatch.insertText, contains('hatsune miku'));
        expect(charMatch.isPromptCombo, isTrue);
      },
    );

    test(
      'applyPromptCombo asStyle populates affixes and negative prompt with replace/append and legacy fallback',
      () async {
        final vm = StudioViewModel(
          configService: ConfigService.forTesting(),
          promptLibraryService: service,
        );
        await vm.init();

        vm.updateParams(
          vm.params.copyWith(
            prefixPrompt: 'old_prefix',
            suffixPrompt: 'old_suffix',
            negativePrompt: 'existing_uc',
            applyFixedPrompts: false,
          ),
        );

        final styleWithNegative = PromptComboEntry(
          id: 'st_1',
          title: '赛博水彩',
          category: '风格',
          prefixPrompt: 'watercolor, neon',
          suffixPrompt: 'very aesthetic',
          negativePrompt: '3d, photo',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        // 追加模式
        vm.library.applyCombo(styleWithNegative, asStyle: true, replace: false);
        expect(vm.params.applyFixedPrompts, isTrue);
        expect(vm.params.prefixPrompt, 'old_prefix, watercolor, neon');
        expect(vm.params.suffixPrompt, 'old_suffix, very aesthetic');
        expect(vm.params.negativePrompt, 'existing_uc, 3d, photo');

        // 覆盖模式 (且风格负面词为空时不得清空工作台现有负面词)
        final styleNoNegative = PromptComboEntry(
          id: 'st_2',
          title: '油画',
          category: '风格',
          prefixPrompt: 'oil painting',
          suffixPrompt: '',
          negativePrompt: '',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        vm.library.applyCombo(styleNoNegative, asStyle: true, replace: true);
        expect(vm.params.prefixPrompt, 'oil painting');
        expect(vm.params.suffixPrompt, '');
        expect(vm.params.negativePrompt, 'existing_uc, 3d, photo');

        // 旧版仅填 prompt 的风格条目作为 prefix 回退
        final legacyStyle = PromptComboEntry(
          id: 'st_legacy',
          title: '旧水彩',
          category: '风格',
          prompt: 'legacy watercolor',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        vm.library.applyCombo(legacyStyle, asStyle: true, replace: true);
        expect(vm.params.prefixPrompt, 'legacy watercolor');
      },
    );
  });

  group('PromptLibraryMention Tests', () {
    final now = DateTime(2026, 1, 1);
    final entries = [
      PromptComboEntry(
        id: 'c_miku',
        title: '初音未来 (Hatsune Miku)',
        category: '角色',
        prompt: '1girl, hatsune miku, aqua hair',
        negativePrompt: 'bad hands, secret_uc',
        isFavorite: true,
        tags: ['vocaloid', 'miku'],
        createdAt: now,
        updatedAt: now,
      ),
      PromptComboEntry(
        id: 'c_rin',
        title: '镜音铃',
        category: '角色',
        prompt: '1girl, kagamine rin, blonde hair, secret_tag',
        createdAt: now,
        updatedAt: now,
      ),
      PromptComboEntry(
        id: 'c_k',
        title: 'K',
        category: '角色',
        prompt: '1girl, short name',
        createdAt: now,
        updatedAt: now,
      ),
      PromptComboEntry(
        id: 's_wc',
        title: '水彩风',
        category: '风格',
        prefixPrompt: 'watercolor',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    test(
      'extractActiveCharacterMention detects @ query and skips emails/spaces',
      () {
        final m1 = extractActiveCharacterMention('画一下 @初音', 7);
        expect(m1, isNotNull);
        expect(m1!.atIndex, 4);
        expect(m1.query, '初音');

        final mEmpty = extractActiveCharacterMention('@', 1);
        expect(mEmpty, isNotNull);
        expect(mEmpty!.query, '');

        expect(extractActiveCharacterMention('user@example.com', 16), isNull);
        expect(extractActiveCharacterMention('画 @[初音未来] 在海边', 15), isNull);
      },
    );

    test(
      'matchCharacterMentionSuggestions filters characters only and ranks favorites',
      () {
        final all = matchCharacterMentionSuggestions('', entries);
        expect(all.any((e) => e.id == 's_wc'), isFalse);
        expect(all.first.id, 'c_miku');

        final byTag = matchCharacterMentionSuggestions('vocaloid', entries);
        expect(byTag.single.id, 'c_miku');
      },
    );

    test(
      'extractLinkedCharacters and removeCharacterMention handle @[title]',
      () {
        final text =
            '帮我画 ${formatCharacterMention('初音未来 (Hatsune Miku)')} 和镜音铃';
        final linked = extractLinkedCharacters(text, entries);
        expect(linked.map((e) => e.id), ['c_miku']);

        final cleaned = removeCharacterMention(text, entries.first);
        expect(cleaned, '帮我画 和镜音铃');
      },
    );

    test(
      'resolveLibraryCharactersForMessage resolves explicit, implicit alias, and sanitizes banned words',
      () {
        final ctx1 = resolveLibraryCharactersForMessage(
          '让 Hatsune Miku 和 @[镜音铃] 一起喝奶茶',
          entries,
          sanitizeText: (s) =>
              s.replaceAll('secret_tag', '').replaceAll('secret_uc', ''),
        );
        expect(ctx1, isNotNull);
        expect(ctx1, contains('<library_characters>'));
        expect(ctx1, contains('hatsune miku, aqua hair'));
        expect(ctx1, contains('kagamine rin, blonde hair'));
        expect(ctx1, isNot(contains('secret_tag')));
        expect(ctx1, isNot(contains('secret_uc')));

        // 单字符名称 'K' 不得误触发隐式关联
        final ctxNoShort = resolveLibraryCharactersForMessage(
          'ok let us draw a cat',
          entries,
        );
        expect(ctxNoShort, isNull);
      },
    );

    test('角色隐式关联：形态括注单独出现不触发，与主名共现时用于同主名形态消歧', () {
      final now = DateTime(2026, 1, 1);
      PromptComboEntry character(
        String id,
        String title, {
        String series = '',
      }) => PromptComboEntry(
        id: id,
        title: title,
        category: '角色',
        series: series,
        prompt: '$id, 1girl',
        createdAt: now,
        updatedAt: now,
      );
      final entries = [
        character('a_default', '爱丽丝 (普通)'),
        character('a_swimsuit', '爱丽丝 (泳装)'),
        character('miku', 'Hatsune Miku (初音未来)'),
        character('rin', '镜音铃'),
        character('miku2', '未来'),
        character('girl', '少女'),
      ];
      final index = PromptLibraryMentionIndex(entries);

      List<String> implicitKeys(String text) {
        final indexed = previewImplicitLibraryMatches(
          text,
          entries,
          index: index,
        );
        final unindexed = previewImplicitLibraryMatches(text, entries);
        expect(
          indexed.map((m) => m.key).toList(),
          unindexed.map((m) => m.key).toList(),
          reason: 'indexed 与无索引路径必须一致: $text',
        );
        return indexed.map((m) => m.key).toList();
      }

      // 单独出现的通用形态词不得误关联
      expect(implicitKeys('画一个普通的女孩子'), isEmpty);
      expect(implicitKeys('帮我换成泳装'), isEmpty);
      expect(resolveLibraryCharactersForMessage('画一个普通的女孩子', entries), isNull);

      // 只写主名时关联该主名的全部形态
      expect(implicitKeys('帮我画爱丽丝'), ['entry:a_default', 'entry:a_swimsuit']);

      // 主名 + 形态词共现时只在同主名形态间消歧
      expect(implicitKeys('帮我画爱丽丝，要泳装'), ['entry:a_swimsuit']);
      expect(implicitKeys('爱丽丝 普通版本'), ['entry:a_default']);

      // 主名为外文、括注为中文译名时括注仍是独立别名
      expect(implicitKeys('画初音未来'), ['entry:miku']);
      expect(implicitKeys('画 hatsune miku'), ['entry:miku']);

      // 不相关的其他角色不受形态词干扰
      expect(implicitKeys('镜音铃穿泳装'), ['entry:rin']);

      // 两字中文名嵌在普通词组里不触发，独立出现或重复出现才触发
      expect(implicitKeys('谈谈未来的计划'), isEmpty);
      expect(implicitKeys('帮我画未来'), ['entry:miku2']);
      expect(implicitKeys('未来，就画未来吧'), ['entry:miku2']);

      // 通用描述词：只有正文几乎只有它时才触发
      expect(implicitKeys('画一个少女'), isEmpty);
      expect(implicitKeys('少女'), ['entry:girl']);
    });

    test(
      'ChatMentionTextController encodes/decodes inline atomic tokens without drift',
      () {
        var loaded = <PromptComboEntry>[];
        final controller = ChatMentionTextController(
          entriesProvider: () => loaded,
        );
        addTearDown(controller.dispose);

        // 词库未加载前保留纯文本，加载后 upgradeRawMentions 原地升级并保持光标正确
        controller.setSerializedText('画 @[镜音铃] 在海边');
        expect(controller.text, '画 @[镜音铃] 在海边');

        loaded = entries;
        controller.upgradeRawMentions();
        expect(controller.text.length, 7); // '画 ' + 1 占位符 + ' 在海边'
        expect(controller.toSerializedText(), '画 @[镜音铃] 在海边');
        expect(controller.selection.baseOffset, 7);

        // 插入第二个角色并校验范围序列化与原子移除
        controller.insertMention(
          '初音未来 (Hatsune Miku)',
          replaceStart: 7,
          replaceEnd: 7,
        );
        expect(
          controller.toSerializedText(),
          '画 @[镜音铃] 在海边@[初音未来 (Hatsune Miku)] ',
        );
        expect(
          controller.containsMentionInRange(0, controller.text.length),
          isTrue,
        );
        expect(controller.serializeRange(2, 3), '@[镜音铃]');

        // 在占位符后直接输入 @ 不会把占位符误并入查询，也不会阻断新提及
        final withAt = '${controller.text}@初';
        final active = extractActiveCharacterMention(withAt, withAt.length);
        expect(active, isNotNull);
        expect(active!.query, '初');

        // 点击卡片删除后，顺带清理多余空格且保留后续文本
        controller.removeTokenAt(2);
        expect(controller.toSerializedText(), '画 在海边@[初音未来 (Hatsune Miku)] ');

        // clearAll 后状态重置
        controller.clearAll();
        expect(controller.text, isEmpty);
        expect(controller.toSerializedText(), isEmpty);
      },
    );
  });

  group('Prompt Library Inbox Tests', () {
    test(
      'fromGenerationParams extracts main prompt & enabled characters while excluding fixed affixes',
      () {
        final params = NaiGenerationParams(
          prompt: '1girl, solo, white stockings, sunlit classroom',
          negativePrompt: 'lowres, bad hands',
          prefixPrompt: 'artist:secret_prefix, masterpiece',
          suffixPrompt: 'very aesthetic, absurdres',
          applyFixedPrompts: true,
          characterPrompts: [
            NaiCharacterPrompt(
              id: 'c1',
              name: '祈酱',
              prompt: 'black hair, golden eyes, white thighhighs',
              negativePrompt: 'extra fingers',
              enabled: true,
            ),
            NaiCharacterPrompt(
              id: 'c2',
              name: '已禁用角色',
              prompt: 'should_not_appear',
              enabled: false,
            ),
            NaiCharacterPrompt(
              id: 'c3',
              name: '空白角色',
              prompt: '   ',
              enabled: true,
            ),
          ],
        );

        final inbox = PromptInboxItem.fromGenerationParams(
          params,
          id: 'inbox_test_1',
        );

        expect(inbox.prompt, '1girl, solo, white stockings, sunlit classroom');
        expect(inbox.prompt, isNot(contains('secret_prefix')));
        expect(inbox.prompt, isNot(contains('very aesthetic')));
        expect(inbox.negativePrompt, 'lowres, bad hands');
        expect(inbox.characterPrompts.length, 1);
        expect(inbox.characterPrompts.first.name, '祈酱');
        expect(
          inbox.characterPrompts.first.prompt,
          'black hair, golden eyes, white thighhighs',
        );
        expect(inbox.characterPrompts.first.negativePrompt, 'extra fingers');

        // JSON round-trip
        final restored = PromptInboxItem.fromJson(inbox.toJson());
        expect(restored.id, 'inbox_test_1');
        expect(restored.prompt, inbox.prompt);
        expect(restored.negativePrompt, inbox.negativePrompt);
        expect(restored.characterPrompts.length, 1);
        expect(restored.characterPrompts.first.name, '祈酱');
      },
    );

    test(
      'inbox persistence, image reference safety across combo promotion and sync cleanup',
      () async {
        final imgBytes = kTestPngBytes;

        final sharedImgPath = await service.savePreviewImageBytes(
          imgBytes,
          prefix: 'inbox',
        );
        final unsharedImgPath = await service.savePreviewImageBytes(
          Uint8List.fromList([...imgBytes, 0x00]),
          prefix: 'inbox',
        );
        expect(sharedImgPath, isNotNull);
        expect(unsharedImgPath, isNotNull);

        final now = DateTime.now();
        await service.addInboxItem(
          PromptInboxItem(
            id: 'in_1',
            prompt: 'shared image prompt',
            imagePath: sharedImgPath,
            createdAt: now,
            updatedAt: now,
          ),
        );
        await service.addInboxItem(
          PromptInboxItem(
            id: 'in_2',
            prompt: 'unshared image prompt',
            imagePath: unsharedImgPath,
            createdAt: now,
            updatedAt: now,
          ),
        );

        // applySyncOutcome with empty formal entries must NOT delete inbox images
        await service.applySyncOutcome(
          entries: const [],
          syncState: const PromptLibrarySyncState(),
        );
        expect(File(sharedImgPath!).existsSync(), isTrue);
        expect(File(unsharedImgPath!).existsSync(), isTrue);

        // Promote in_1's image to a formal PromptComboEntry
        await service.addEntry(
          PromptComboEntry(
            id: 'formal_1',
            title: '正式条目',
            category: PromptComboCategories.character,
            prompt: 'shared image prompt',
            previewImagePath: sharedImgPath,
            createdAt: now,
            updatedAt: now,
          ),
        );

        // Delete both inbox items: sharedImgPath stays (referenced by formal_1),
        // unsharedImgPath is cleaned up!
        final removed = await service.deleteInboxItems(['in_1', 'in_2']);
        expect(removed, 2);
        expect(await service.loadInboxItems(), isEmpty);
        expect(File(sharedImgPath).existsSync(), isTrue);
        expect(File(unsharedImgPath).existsSync(), isFalse);
      },
    );

    test(
      'StudioViewModel.saveImageToPromptInbox saves image and excludes fixed affixes',
      () async {
        final vm = StudioViewModel(
          configService: ConfigService.forTesting(),
          promptLibraryService: service,
        );
        await vm.init();
        addTearDown(vm.dispose);

        final pngBytes = kTestPngBytes;

        final generated = NaiGeneratedImage(
          id: 'gen_inbox_1',
          bytes: pngBytes,
          params: NaiGenerationParams(
            prompt: '2girls, cherry blossoms, spring park',
            negativePrompt: 'blurry',
            prefixPrompt: 'artist:fixed_prefix',
            suffixPrompt: 'fixed_suffix_tag',
            applyFixedPrompts: true,
            characterPrompts: [
              NaiCharacterPrompt(
                id: 'c_a',
                name: '妹妹',
                prompt: 'girl, black hair, white stockings',
                negativePrompt: 'bad feet',
                enabled: true,
              ),
            ],
          ),
          createdAt: DateTime.now(),
          seed: 42,
          isOpusFree: true,
        );

        final saved = await vm.library.saveImageToInbox(generated);
        expect(saved, isNotNull);
        expect(vm.library.inboxItems.length, 1);
        expect(saved!.prompt, '2girls, cherry blossoms, spring park');
        expect(saved.prompt, isNot(contains('fixed_prefix')));
        expect(saved.prompt, isNot(contains('fixed_suffix_tag')));
        expect(saved.characterPrompts.length, 1);
        expect(saved.characterPrompts.first.name, '妹妹');
        expect(saved.imagePath, isNotNull);
        expect(File(saved.imagePath!).existsSync(), isTrue);
      },
    );

    test(
      'combo with characterPrompts & linkedEntryIds round-trips, applies to workbench, and resolves all-category @ mentions with links',
      () async {
        final now = DateTime(2026, 11, 26, 18, 0);
        final charEntry = PromptComboEntry(
          id: 'char_inori',
          title: '祈酱',
          category: PromptComboCategories.character,
          prompt: 'black hair, golden eyes, ahoge',
          negativePrompt: 'bad hands',
          createdAt: now,
          updatedAt: now,
        );
        final outfitEntry = PromptComboEntry(
          id: 'attire_maid',
          title: '祈酱女仆装',
          category: PromptComboCategories.attire,
          prompt: 'maid headdress, black frilled dress, white thighhighs',
          linkedEntryIds: const ['char_inori'],
          createdAt: now,
          updatedAt: now,
        );
        final sceneEntry = PromptComboEntry(
          id: 'comp_duet',
          title: '窗边双人构图',
          category: PromptComboCategories.composition,
          prompt: '2girls, sunlit classroom, window light',
          characterPrompts: const [
            PromptInboxCharacter(
              name: '祈酱',
              prompt: 'black hair, golden eyes, sitting on desk',
              negativePrompt: 'extra limbs',
            ),
          ],
          linkedEntryIds: const ['char_inori', 'attire_maid'],
          createdAt: now,
          updatedAt: now,
        );

        // JSON round-trip preserves characterPrompts & linkedEntryIds
        final restored = PromptComboEntry.fromJson(sceneEntry.toJson());
        expect(restored.characterPrompts.length, 1);
        expect(restored.characterPrompts.first.name, '祈酱');
        expect(restored.linkedEntryIds, ['char_inori', 'attire_maid']);

        // One-way link resolution by default (character card is NOT bloated by reverse outfit links)
        final all = [charEntry, outfitEntry, sceneEntry];
        final outfitLinks = resolveLinkedLibraryEntries(outfitEntry, all);
        expect(outfitLinks.map((e) => e.id), ['char_inori']);
        final charLinksDefault = resolveLinkedLibraryEntries(charEntry, all);
        expect(charLinksDefault, isEmpty);
        // Optional incoming backlinks remain available when explicitly requested
        final charLinksWithIncoming = resolveLinkedLibraryEntries(
          charEntry,
          all,
          includeIncoming: true,
        );
        expect(
          charLinksWithIncoming.map((e) => e.id),
          containsAll(['attire_maid', 'comp_duet']),
        );

        // All-category @ mention suggestions & explicit resolution include outfit & linked character info
        final suggestions = matchCharacterMentionSuggestions(
          '女仆',
          all,
          charactersOnly: false,
        );
        expect(suggestions.map((e) => e.id), contains('attire_maid'));

        final mentionCtx = resolveLibraryCharactersForMessage(
          '帮我重跑 @[祈酱女仆装] 的预览图',
          all,
        );
        expect(mentionCtx, isNotNull);
        expect(mentionCtx!, contains('祈酱女仆装'));
        expect(mentionCtx, contains('关联词库条目'));
        expect(mentionCtx, contains('祈酱'));

        // Applying a combo with characterPrompts writes both main prompt and character cards
        final vm = StudioViewModel(
          configService: ConfigService.forTesting(),
          promptLibraryService: service,
        );
        await vm.init();
        addTearDown(vm.dispose);

        vm.library.applyCombo(sceneEntry, replace: true);
        expect(vm.params.prompt, '2girls, sunlit classroom, window light');
        expect(vm.params.characterPrompts.length, 1);
        expect(vm.params.characterPrompts.first.name, '祈酱');
        expect(
          vm.params.characterPrompts.first.prompt,
          'black hair, golden eyes, sitting on desk',
        );
      },
    );

    test(
      'series grouping, batch assignment/rename, @[系列:名称] mention resolution, controller swap, and implicit suppression',
      () async {
        final now = DateTime(2026, 12, 1, 21, 0);
        final formA = PromptComboEntry(
          id: 'inori_daily',
          title: '小祈 - 白丝常服',
          category: PromptComboCategories.character,
          series: '小祈',
          prompt: 'black hair, side ponytail, white cardigan, white thighhighs',
          createdAt: now,
          updatedAt: now,
        );
        final formB = PromptComboEntry(
          id: 'inori_twintail',
          title: '小祈 - 双马尾女仆',
          category: PromptComboCategories.character,
          series: '小祈',
          prompt: 'black hair, twintails, maid dress, white thighhighs',
          createdAt: now,
          updatedAt: now,
        );
        final outfit = PromptComboEntry(
          id: 'inori_swim',
          title: '白色荷叶边泳装',
          category: PromptComboCategories.attire,
          series: '小祈',
          prompt: 'white frilled swimsuit',
          createdAt: now,
          updatedAt: now,
        );
        final all = [formA, formB, outfit];

        // 1. Series grouping & sibling resolution (cross-category)
        final groups = groupEntriesBySeries(all);
        expect(groups.length, 1);
        expect(groups.single.name, '小祈');
        expect(groups.single.count, 3);
        expect(resolveSeriesSiblings(formA, all).map((e) => e.id), [
          'inori_twintail',
          'inori_swim',
        ]);

        // 2. Explicit @[系列:小祈] injects all forms in the series
        final seriesCtx = resolveLibraryCharactersForMessage(
          '帮我画 ${formatSeriesMention('小祈')} 在海边',
          all,
        );
        expect(seriesCtx, isNotNull);
        expect(seriesCtx!, contains('小祈 - 白丝常服'));
        expect(seriesCtx, contains('小祈 - 双马尾女仆'));
        expect(seriesCtx, contains('白色荷叶边泳装'));

        // 3. Explicit single form mentions siblings in same series
        final singleCtx = resolveLibraryCharactersForMessage(
          '帮我画 ${formatCharacterMention(formA.title)}',
          all,
        );
        expect(singleCtx, isNotNull);
        expect(singleCtx!, contains('[系列: 小祈]'));
        expect(singleCtx, contains('同系列其他形态/条目'));
        expect(singleCtx, contains('小祈 - 双马尾女仆'));

        // 4. Implicit preview matches series name & respects suppressedKeys
        final implicit = previewImplicitLibraryMatches('帮我画小祈在教室', all);
        expect(implicit.length, 1);
        expect(implicit.single.isSeries, isTrue);
        expect(implicit.single.series!.name, '小祈');

        final suppressedCtx = resolveLibraryCharactersForMessage(
          '帮我画小祈在教室',
          all,
          suppressedImplicitKeys: {implicit.single.key},
        );
        expect(suppressedCtx, isNull);

        // 5. ChatMentionTextController encodes @[系列:小祈] and swaps token in-place
        final controller = ChatMentionTextController(
          entriesProvider: () => all,
        );
        addTearDown(controller.dispose);
        controller.setSerializedText('画 ${formatSeriesMention('小祈')} 喝茶');
        expect(controller.toSerializedText(), '画 @[系列:小祈] 喝茶');
        controller.replaceTokenAt(2, formB.title);
        expect(controller.toSerializedText(), '画 @[小祈 - 双马尾女仆] 喝茶');

        // 6. Service batch assignEntriesToSeries & renameSeries
        await service.saveEntries(all);
        final renamed = await service.renameSeries('小祈', '祈酱');
        expect(renamed, 3);
        final afterRename = await service.loadEntries();
        expect(afterRename.every((e) => e.series == '祈酱'), isTrue);

        final removed = await service.assignEntriesToSeries(['inori_swim'], '');
        expect(removed, 1);
        final afterRemove = await service.loadEntries();
        expect(
          afterRemove.firstWhere((e) => e.id == 'inori_swim').series,
          isEmpty,
        );
      },
    );
  });

  group('PromptLibraryVectorService 增量向量化与混合重排', () {
    test('按 content_hash 增量同步、清理已删条目、并支持向量+Rerank 及故障降级', () async {
      var embedBatches = 0;
      var rerankShouldFail = false;

      // 简单的确定性词袋向量：维度0=白丝/水手服，维度1=雨夜/赛博，维度2=夜晚氛围
      List<double> fakeEmbed(String text) {
        final t = text.toLowerCase();
        final v0 =
            (t.contains('white') || t.contains('白丝') || t.contains('水手服'))
            ? 1.0
            : 0.05;
        final v1 = (t.contains('cyber') || t.contains('雨夜') || t.contains('霓虹'))
            ? 1.0
            : 0.35;
        final v2 = (t.contains('night') || t.contains('雨夜')) ? 0.6 : 0.05;
        return [v0, v1, v2];
      }

      final embedSvc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          embedBatches++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final inputs = (body['input'] as List<dynamic>).cast<String>();
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  for (var i = 0; i < inputs.length; i++)
                    {'index': i, 'embedding': fakeEmbed(inputs[i])},
                ],
              }),
            ),
            200,
          );
        }),
      );

      final rerankSvc = RerankService.forTesting(
        httpClient: MockClient((req) async {
          if (rerankShouldFail) {
            return http.Response.bytes(utf8.encode('rate limited'), 429);
          }
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final docs = (body['documents'] as List<dynamic>).cast<String>();
          // 让含“霓虹”的条目得最高分
          final results = [
            for (var i = 0; i < docs.length; i++)
              {
                'index': i,
                'relevance_score': docs[i].contains('霓虹') ? 0.99 : 0.25,
              },
          ];
          return http.Response.bytes(
            utf8.encode(jsonEncode({'results': results})),
            200,
          );
        }),
      );

      final vectorSvc = PromptLibraryVectorService.forTesting(
        embeddingService: embedSvc,
        rerankService: rerankSvc,
        inMemory: true,
      );
      addTearDown(vectorSvc.dispose);

      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.openaiCompatible,
        embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
        embeddingApiKey: 'test-key',
        embeddingModel: 'BAAI/bge-m3',
        rerankEnabled: true,
        rerankBaseUrl: 'https://api.siliconflow.cn/v1/rerank',
        rerankModel: 'BAAI/bge-reranker-v2-m3',
      );

      final now = DateTime(2026, 12, 6);
      final e1 = PromptComboEntry(
        id: 'e1',
        title: '清纯校园装',
        category: '服装',
        prompt: 'white thighhighs, serafuku',
        createdAt: now,
        updatedAt: now,
      );
      final e2 = PromptComboEntry(
        id: 'e2',
        title: '霓虹街道氛围',
        category: '环境',
        prompt: 'cyberpunk street, rain, neon lights',
        createdAt: now,
        updatedAt: now,
      );

      // 1. 首次同步：全量嵌入 2 条
      final sync1 = await vectorSvc.syncEntries(
        [e1, e2],
        cfg,
        translateTag: (_) => null,
      );
      expect(sync1.updatedCount, 2);
      expect(sync1.removedCount, 0);
      expect(embedBatches, 1);

      // 2. 无变更二次同步：0 次 API 调用
      final sync2 = await vectorSvc.syncEntries(
        [e1, e2],
        cfg,
        translateTag: (_) => null,
      );
      expect(sync2.updatedCount, 0);
      expect(embedBatches, 1);

      // 3. 纯语义查询 "雨夜"（词条中不含“雨夜”字面词，纯靠向量 + Rerank 命中 e2）
      final res = await vectorSvc.searchHybrid(
        [e1, e2],
        query: '雨夜',
        config: cfg,
        translateTag: (_) => null,
      );
      expect(res.usedVector, isTrue);
      expect(res.usedRerank, isTrue);
      expect(res.hits.first.entry.id, 'e2');

      // 4. Rerank 429 限流时优雅降级回 RRF 融合，不抛异常
      rerankShouldFail = true;
      final fallbackRes = await vectorSvc.searchHybrid(
        [e1, e2],
        query: '雨夜 霓虹',
        config: cfg,
        translateTag: (_) => null,
      );
      expect(fallbackRes.usedVector, isTrue);
      expect(fallbackRes.usedRerank, isFalse);
      expect(fallbackRes.hits.first.entry.id, 'e2');

      // 5. 删除条目 e1 后同步自动清理
      final sync3 = await vectorSvc.syncEntries(
        [e2],
        cfg,
        translateTag: (_) => null,
      );
      expect(sync3.removedCount, 1);
      final stats = await vectorSvc.getIndexStats(
        [e2],
        cfg,
        translateTag: (_) => null,
      );
      expect(stats.indexedEntries, 1);
      expect(stats.pendingEntries, 0);
    });

    test('文档哈希缓存仅重算变更条目，且词典 revision 变更时自动失效', () async {
      await TagDictionaryService.instance.replaceWithContent(
        'long_hair\t4350743\t长发\t\t0\n',
      );
      final embedSvc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final inputs = (body['input'] as List<dynamic>).cast<String>();
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  for (var i = 0; i < inputs.length; i++)
                    {
                      'index': i,
                      'embedding': [1.0, 0.2, 0.1],
                    },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final rerankSvc = RerankService.forTesting(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final vectorSvc = PromptLibraryVectorService.forTesting(
        embeddingService: embedSvc,
        rerankService: rerankSvc,
        inMemory: true,
      );
      addTearDown(vectorSvc.dispose);

      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.openaiCompatible,
        embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
        embeddingApiKey: 'TEST_EMBED_KEY',
        embeddingModel: 'BAAI/bge-m3',
      );

      final now = DateTime(2026, 12, 6);
      final entries = <PromptComboEntry>[
        for (var i = 0; i < 5; i++)
          PromptComboEntry(
            id: 'cache_$i',
            title: '条目 $i',
            category: '测试',
            prompt: i == 0 ? 'long_hair, solo' : 'solo, tag_$i',
            createdAt: now,
            updatedAt: now,
          ),
      ];

      PromptLibraryVectorService.debugHashComputeCount = 0;
      await vectorSvc.getIndexStats(entries, cfg);
      expect(PromptLibraryVectorService.debugHashComputeCount, 5);

      // 无变更重复查询：零哈希重算
      await vectorSvc.getIndexStats(entries, cfg);
      expect(PromptLibraryVectorService.debugHashComputeCount, 5);

      // 仅修改 1 条词条：只重算该 1 条
      final edited = List<PromptComboEntry>.of(entries);
      edited[2] = edited[2].copyWith(prompt: 'solo, tag_2_edited');
      await vectorSvc.getIndexStats(edited, cfg);
      expect(PromptLibraryVectorService.debugHashComputeCount, 6);

      // 先同步全量，然后热更新词典改变 long_hair 释义
      await vectorSvc.syncEntries(edited, cfg);
      await TagDictionaryService.instance.replaceWithContent(
        'long_hair\t4350743\t飘逸长发\t\t0\n',
      );

      final beforeCount = PromptLibraryVectorService.debugHashComputeCount;
      final statsAfterDictUpdate = await vectorSvc.getIndexStats(edited, cfg);
      // revision 变更后全部 5 条重新计算，且含 long_hair 的条目 0 的 content_hash 失效为 pending
      expect(PromptLibraryVectorService.debugHashComputeCount - beforeCount, 5);
      expect(statsAfterDictUpdate.pendingEntries, 1);
      expect(statsAfterDictUpdate.indexedEntries, 4);

      // 验证重新同步后导出的 contentHash 与主线程计算结果完全一致
      await vectorSvc.syncEntries(edited, cfg);
      final exported = await vectorSvc.exportModelVectors(
        cfg.embeddingModelKey,
      );
      final rec0 = exported.firstWhere((r) => r['entryId'] == 'cache_0');
      final expectedHash = PromptLibraryVectorService.computeContentHash(
        PromptLibraryVectorService.buildSemanticDocument(edited[0]),
      );
      expect(rec0['contentHash'], expectedHash);
    });

    test('磁盘常驻 Worker Isolate 完整覆盖同步、混合检索、导出导入与生命周期释放', () async {
      final dir = await Directory.systemTemp.createTemp('pl_vec_worker_');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });

      List<double> fakeEmbed(String text) {
        final t = text.toLowerCase();
        return [
          (t.contains('white') || t.contains('白丝')) ? 1.0 : 0.05,
          (t.contains('cyber') || t.contains('雨夜')) ? 1.0 : 0.1,
          0.2,
        ];
      }

      final embedSvc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final inputs = (body['input'] as List<dynamic>).cast<String>();
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  for (var i = 0; i < inputs.length; i++)
                    {'index': i, 'embedding': fakeEmbed(inputs[i])},
                ],
              }),
            ),
            200,
          );
        }),
      );
      final rerankSvc = RerankService.forTesting(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );

      final dbPathA = '${dir.path}/vectors_a.sqlite';
      final dbPathB = '${dir.path}/vectors_b.sqlite';
      final svcA = PromptLibraryVectorService.forTesting(
        embeddingService: embedSvc,
        rerankService: rerankSvc,
        dbPath: dbPathA,
        inMemory: false,
        idleEvictDelay: const Duration(milliseconds: 60),
      );
      final svcB = PromptLibraryVectorService.forTesting(
        embeddingService: embedSvc,
        rerankService: rerankSvc,
        dbPath: dbPathB,
        inMemory: false,
      );
      addTearDown(() async {
        await svcA.shutdownWorkerForTesting();
        svcA.dispose();
        await svcB.shutdownWorkerForTesting();
        svcB.dispose();
      });

      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.openaiCompatible,
        embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
        embeddingApiKey: 'TEST_EMBED_KEY',
        embeddingModel: 'BAAI/bge-m3',
      );

      final now = DateTime(2026, 12, 6);
      final e1 = PromptComboEntry(
        id: 'w1',
        title: '白丝学院',
        category: '服装',
        prompt: 'white thighhighs',
        createdAt: now,
        updatedAt: now,
      );
      final e2 = PromptComboEntry(
        id: 'w2',
        title: '赛博雨夜',
        category: '场景',
        prompt: 'cyberpunk street, rain',
        createdAt: now,
        updatedAt: now,
      );

      // 惰性启动：尚未操作前 worker 未启动
      expect(svcA.debugIsWorkerRunning, isFalse);

      // 1. 同步并验证 worker 启动
      final sync1 = await svcA.syncEntries([e1, e2], cfg);
      expect(svcA.debugIsWorkerRunning, isTrue);
      expect(sync1.updatedCount, 2);
      expect(sync1.indexedEntries, 2);

      // 2. 统计与混合检索
      final stats = await svcA.getIndexStats([e1, e2], cfg);
      expect(stats.indexedEntries, 2);
      expect(stats.pendingEntries, 0);

      final search = await svcA.searchHybrid(
        [e1, e2],
        query: '雨夜',
        config: cfg,
        allowRerank: false,
      );
      expect(search.usedVector, isTrue);
      expect(search.hits.first.entry.id, 'w2');

      // 3. 摘要、单模型导出、全量导出与跨实例导入
      final summaries = await svcA.listModelVectorSummaries();
      expect(summaries[cfg.embeddingModelKey]?.count, 2);

      PromptLibraryVectorService.debugExportModelVectorsCallCount = 0;
      final exported = await svcA.exportModelVectors(cfg.embeddingModelKey);
      expect(exported.length, 2);
      expect(PromptLibraryVectorService.debugExportModelVectorsCallCount, 1);

      final exportedAll = await svcA.exportAllModelVectors();
      expect(exportedAll[cfg.embeddingModelKey]?.length, 2);
      expect(PromptLibraryVectorService.debugExportModelVectorsCallCount, 2);

      final imported = await svcB.importModelVectors(
        cfg.embeddingModelKey,
        exported,
      );
      expect(imported, 2);
      final searchB = await svcB.searchHybrid(
        [e1, e2],
        query: '白丝',
        config: cfg,
        allowRerank: false,
      );
      expect(searchB.usedVector, isTrue);
      expect(searchB.hits.first.entry.id, 'w1');

      // 4. 空闲释放与手动释放后自动重载
      await Future<void>.delayed(const Duration(milliseconds: 100));
      svcA.releaseMemoryCache();
      final searchAfterEvict = await svcA.searchHybrid(
        [e1, e2],
        query: '雨夜',
        config: cfg,
        allowRerank: false,
      );
      expect(searchAfterEvict.usedVector, isTrue);
      expect(searchAfterEvict.hits.first.entry.id, 'w2');

      await svcA.shutdownWorkerForTesting();
      expect(svcA.debugIsWorkerRunning, isFalse);
    });

    test(
      'syncEntries 在 Embedding 401 鉴权失败被调用方捕获时不产生未处理 Zone 异常且释放单飞锁',
      () async {
        var requestCount = 0;
        final mockClient = MockClient((_) async {
          requestCount++;
          return http.Response(
            jsonEncode({
              'error': {'message': 'Token is invalid.'},
            }),
            401,
          );
        });
        final svc = PromptLibraryVectorService.forTesting(
          embeddingService: EmbeddingService.forTesting(httpClient: mockClient),
          rerankService: RerankService.forTesting(
            httpClient: MockClient((_) async => http.Response('{}', 200)),
          ),
          inMemory: true,
        );
        addTearDown(svc.dispose);
        const cfg = SemanticSearchConfig(
          embeddingEnabled: true,
          embeddingProvider: EmbeddingProviderType.openaiCompatible,
          embeddingBaseUrl: 'https://api.example.com/v1',
          embeddingApiKey: 'bad-token',
          embeddingModel: 'text-embedding-3-small',
        );
        final now = DateTime(2026, 4, 1);
        final entry = PromptComboEntry(
          id: 'e-401',
          title: '测试词条',
          category: '画风',
          prompt: 'watercolor',
          createdAt: now,
          updatedAt: now,
        );

        final unhandled = <Object>[];
        Object? caught;
        await runZonedGuarded(
          () async {
            try {
              await svc.syncEntries([entry], cfg);
            } catch (e) {
              caught = e;
            }
            await Future<void>.delayed(Duration.zero);
          },
          (error, stack) {
            unhandled.add(error);
          },
        );

        expect(caught, isA<SemanticSearchException>());
        expect(caught.toString(), contains('401'));
        expect(unhandled, isEmpty);
        expect(requestCount, 1);

        // 验证失败后 _activeSync 单飞锁已释放，再次调用会发起新的请求而非复用旧错误 Future
        await expectLater(
          svc.syncEntries([entry], cfg),
          throwsA(isA<SemanticSearchException>()),
        );
        expect(requestCount, 2);
      },
    );

    test('SemanticSearchConfig 密钥仅通过 SecretStore 持久化，不落入公开偏好 JSON', () async {
      final secrets = <String, String>{};
      final memSecretStore = InMemorySecretStore(secrets);
      final cfgSvc = ConfigService.forTesting(secretStore: memSecretStore);

      const semantic = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.gemini,
        embeddingBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        embeddingApiKey: 'secret-emb-key',
        embeddingModel: 'gemini-embedding-001',
        embeddingDimensions: 768,
        rerankEnabled: true,
        rerankBaseUrl: 'https://api.cohere.com/v2/rerank',
        rerankApiKey: 'secret-rerank-key',
        rerankModel: 'rerank-v3.5',
        danbooruRemoteUrl: 'https://custom.danbooru/api',
        enableAutocompleteOnlineSemantic: false,
      );
      await cfgSvc.saveConfig(const AppConfig(semanticSearch: semantic));

      expect(
        secrets.values,
        containsAll(['secret-emb-key', 'secret-rerank-key']),
      );
      final prefs = await SharedPreferences.getInstance();
      final rawJson =
          prefs.getString('novelai_semantic_search_config_json') ?? '';
      expect(rawJson, isNot(contains('secret-emb-key')));
      expect(rawJson, isNot(contains('secret-rerank-key')));

      final loaded = await cfgSvc.loadConfig();
      expect(loaded.semanticSearch, semantic);
    });

    test(
      'cleanupStaleFiles removes stale .tmp and orphaned previews safely, skipping when JSON is corrupt',
      () async {
        final dir = Directory.systemTemp.createTempSync('pl_cleanup_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final svc = PromptLibraryService.instance;
        svc.setCustomStorageDirectory(dir.path);
        addTearDown(() => svc.setCustomStorageDirectory(null));

        final keepPreview = await svc.savePreviewImageBytes(
          Uint8List.fromList([1, 2, 3, 4]),
        );
        final orphanPreview = await svc.savePreviewImageBytes(
          Uint8List.fromList([5, 6, 7, 8]),
        );
        final now = DateTime.now();
        await svc.saveEntries([
          PromptComboEntry(
            id: 'e1',
            title: 'Keep',
            category: '风格',
            prompt: '1girl',
            previewImagePath: keepPreview,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        final staleTmp = File('${dir.path}/prompt_library.json.999.1.tmp')
          ..writeAsStringSync('partial');

        final removed = await svc.cleanupStaleFiles(minAge: Duration.zero);
        expect(removed, 2);
        expect(staleTmp.existsSync(), isFalse);
        expect(File(keepPreview!).existsSync(), isTrue);
        expect(File(orphanPreview!).existsSync(), isFalse);

        // 损坏的 JSON 文件不得触发误删预览图
        File('${dir.path}/prompt_library.json').writeAsStringSync('{corrupt');
        final removedWhenCorrupt = await svc.cleanupStaleFiles(
          minAge: Duration.zero,
        );
        expect(removedWhenCorrupt, 0);
        expect(File(keepPreview).existsSync(), isTrue);
      },
    );
  });

  group('PromptLibrarySearchService 缓存索引与惰性中文翻译', () {
    setUp(PromptLibrarySearchService.clearIndexCache);

    test('ASCII 重复查询复用基础索引且不对条目触发翻译查找', () {
      final now = DateTime(2026, 1, 1);
      final entries = [
        PromptComboEntry(
          id: 'c1',
          title: 'Starlight Mage',
          category: '角色',
          prompt: '1girl, starry sky, wand, ornate robe, glowing staff',
          tags: const ['mage', 'fantasy'],
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 'c2',
          title: 'Cyber Runner',
          category: '角色',
          prompt: '1girl, neon visor, futuristic jacket, rain street',
          tags: const ['runner', 'scifi'],
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final translatedCalls = <String>[];
      String? trackingTranslator(String tag) {
        translatedCalls.add(tag);
        return null;
      }

      final hits1 = PromptLibrarySearchService.searchEntries(
        entries,
        query: 'starry',
        translateTag: trackingTranslator,
      );
      expect(hits1.map((h) => h.entry.id), ['c1']);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 0);
      // 仅对查询词本身做展开检查，不触发任何条目内标签翻译
      expect(translatedCalls.every((t) => t == 'starry'), isTrue);

      translatedCalls.clear();
      final hits2 = PromptLibrarySearchService.searchEntries(
        entries,
        query: 'visor',
        translateTag: trackingTranslator,
      );
      expect(hits2.map((h) => h.entry.id), ['c2']);
      // 复用已缓存的基础索引，无新增构建
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 0);
      expect(translatedCalls.every((t) => t == 'visor'), isTrue);
    });

    test('中文查询惰性构建并缓存 translatedZh，且在词典 revision 变更后失效', () async {
      await TagDictionaryService.instance.replaceWithContent(
        'serafuku\t500000\t水手服\t\t0\n'
        'katana\t300000\t武士刀\t\t0\n',
      );
      PromptLibrarySearchService.clearIndexCache();

      final now = DateTime(2026, 1, 1);
      final entries = [
        PromptComboEntry(
          id: 'z1',
          title: 'Entry One',
          category: '服装',
          prompt: '1girl, serafuku, pleated skirt',
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 'z2',
          title: 'Entry Two',
          category: '场景',
          prompt: '1girl, katana, bamboo forest',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      // 首次中文查询触发惰性翻译构建
      final hits1 = PromptLibrarySearchService.searchEntries(
        entries,
        query: '水手服',
      );
      expect(hits1.map((h) => h.entry.id), ['z1']);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 2);

      // 第二次中文查询完全复用缓存的 translatedZh
      final hits2 = PromptLibrarySearchService.searchEntries(
        entries,
        query: '武士刀',
      );
      expect(hits2.map((h) => h.entry.id), ['z2']);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 2);

      // 词典热更新导致 revision 递增后，translatedZh 自动失效重建
      await TagDictionaryService.instance.replaceWithContent(
        'serafuku\t500000\t海军制服\t\t0\n'
        'katana\t300000\t武士刀\t\t0\n',
      );
      final hits3 = PromptLibrarySearchService.searchEntries(
        entries,
        query: '海军制服',
      );
      expect(hits3.map((h) => h.entry.id), ['z1']);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 4);
    });

    test('条目字段变更仅重建单条索引，删除条目后自动修剪缓存', () {
      final t1 = DateTime(2026, 1, 1);
      final t2 = DateTime(2026, 1, 2);
      final e1 = PromptComboEntry(
        id: 'm1',
        title: 'Alpha',
        prompt: 'alpha_tag',
        createdAt: t1,
        updatedAt: t1,
      );
      final e2 = PromptComboEntry(
        id: 'm2',
        title: 'Beta',
        prompt: 'beta_tag',
        createdAt: t1,
        updatedAt: t1,
      );

      PromptLibrarySearchService.searchEntries([e1, e2], query: 'alpha');
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 2);
      expect(PromptLibrarySearchService.debugCachedEntryCount, 2);

      // 修改 m1 的 prompt 和 updatedAt，仅重建 m1，复用 m2
      final e1Edited = e1.copyWith(prompt: 'gamma_tag', updatedAt: t2);
      final editedHits = PromptLibrarySearchService.searchEntries([
        e1Edited,
        e2,
      ], query: 'gamma');
      expect(editedHits.map((h) => h.entry.id), ['m1']);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 3);

      // 删除 m2 后缓存自动裁剪
      PromptLibrarySearchService.searchEntries([e1Edited], query: 'gamma');
      expect(PromptLibrarySearchService.debugCachedEntryCount, 1);
    });

    test('500 条词库重复查询基准：命中缓存后延迟显著低于冷启动全量构建', () {
      final now = DateTime(2026, 1, 1);
      final entries = List<PromptComboEntry>.generate(
        500,
        (i) => PromptComboEntry(
          id: 'bench_$i',
          title: 'Preset Item $i',
          category: i.isEven ? '角色' : '风格',
          prompt:
              '1girl, solo, 1.2::ornate_dress_$i::, {detailed_eyes}, '
              'tag_alpha_$i, tag_beta_${i % 25}, soft_lighting',
          tags: ['custom_tag_$i', 'group_${i % 10}'],
          createdAt: now,
          updatedAt: now,
        ),
        growable: false,
      );

      final coldSw = Stopwatch()..start();
      final coldHits = PromptLibrarySearchService.searchEntries(
        entries,
        query: 'ornate dress 42',
        translateTag: (_) => null,
      );
      coldSw.stop();
      expect(coldHits, isNotEmpty);
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 500);

      final warmSw = Stopwatch()..start();
      for (var r = 0; r < 5; r++) {
        final warmHits = PromptLibrarySearchService.searchEntries(
          entries,
          query: 'ornate dress ${40 + r}',
          translateTag: (_) => null,
        );
        expect(warmHits, isNotEmpty);
      }
      warmSw.stop();
      expect(PromptLibrarySearchService.debugBaseIndexBuildCount, 500);
      expect(PromptLibrarySearchService.debugTranslationBuildCount, 0);
      final avgWarmUs = warmSw.elapsedMicroseconds / 5.0;
      expect(avgWarmUs, lessThan(coldSw.elapsedMicroseconds.toDouble()));
    });

    test('PromptLibraryMentionIndex 与无索引路径在查找、系列兄弟、建议与隐式匹配上结果完全一致', () {
      final now = DateTime(2026, 1, 1);
      final entries = [
        PromptComboEntry(
          id: 'c_miku',
          title: '初音未来 (Hatsune Miku)',
          category: '角色',
          series: 'Vocaloid',
          prompt: 'hatsune miku, aqua hair',
          tags: const ['vocaloid', 'singer'],
          isFavorite: true,
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 'c_rin',
          title: '镜音铃',
          category: '角色',
          series: 'Vocaloid',
          prompt: 'kagamine rin, blonde hair',
          tags: const ['vocaloid'],
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 's_wc',
          title: '水彩画风',
          category: '画风',
          series: 'Watercolor',
          prompt: 'watercolor, soft',
          tags: const ['style'],
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 's_wc2',
          title: '水彩画风 · 夜景',
          category: '画风',
          series: 'Watercolor',
          prompt: 'watercolor, night',
          tags: const ['style', 'night'],
          createdAt: now,
          updatedAt: now,
        ),
        PromptComboEntry(
          id: 'c_dup',
          title: '水彩画风',
          category: '角色',
          prompt: 'character named watercolor',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final index = PromptLibraryMentionIndex(entries);

      // 角色优先于非角色精确匹配
      expect(
        findCharacterByMentionToken('水彩画风', entries, index: index)?.id,
        findCharacterByMentionToken('水彩画风', entries)?.id,
      );
      expect(
        findCharacterByMentionToken(
          '初音未来 (Hatsune Miku)',
          entries,
          index: index,
        )?.id,
        findCharacterByMentionToken('初音未来 (Hatsune Miku)', entries)?.id,
      );
      expect(
        findCharacterByMentionToken('hatsune miku', entries, index: index)?.id,
        findCharacterByMentionToken('hatsune miku', entries)?.id,
      );

      // 系列分组与兄弟查询
      expect(
        findSeriesGroupByMentionToken(
          'series:Vocaloid',
          entries,
          index: index,
        )?.name,
        findSeriesGroupByMentionToken('series:Vocaloid', entries)?.name,
      );
      expect(
        resolveSeriesSiblings(
          entries.first,
          entries,
          index: index,
        ).map((e) => e.id).toList(),
        resolveSeriesSiblings(entries.first, entries).map((e) => e.id).toList(),
      );

      // 提及建议筛选（全量 / 分类 / 系列 / 关键词）
      for (final query in ['', 'miku', 'vocaloid', '水彩']) {
        for (final filter in [null, '角色', '画风', kMentionFilterSeries]) {
          final indexed = matchMentionSuggestions(
            query,
            entries,
            categoryFilter: filter,
            index: index,
          );
          final unindexed = matchMentionSuggestions(
            query,
            entries,
            categoryFilter: filter,
          );
          expect(
            indexed.map((s) => '${s.isSeries}:${s.mentionToken}').toList(),
            unindexed.map((s) => '${s.isSeries}:${s.mentionToken}').toList(),
          );
        }
      }

      // 隐式匹配结果一致
      const message = '让 Hatsune Miku 在 Vocaloid 舞台上用水彩画风绘制';
      final indexedImplicit = previewImplicitLibraryMatches(
        message,
        entries,
        index: index,
      );
      final unindexedImplicit = previewImplicitLibraryMatches(message, entries);
      expect(
        indexedImplicit.map((m) => m.key).toList(),
        unindexedImplicit.map((m) => m.key).toList(),
      );
    });

    test('500 条词库 PromptLibraryMentionIndex 基准：索引查询显著快于线性扫描', () {
      final now = DateTime(2026, 1, 1);
      final entries = List<PromptComboEntry>.generate(
        500,
        (i) => PromptComboEntry(
          id: 'idx_$i',
          title: 'Character Entry $i (Alias$i)',
          category: i % 3 == 0 ? '角色' : (i % 3 == 1 ? '画风' : '场景'),
          series: 'Series_${i % 25}',
          prompt: 'tag_$i, style_${i % 10}',
          tags: ['t_$i', 'cat_${i % 5}'],
          isFavorite: i % 17 == 0,
          createdAt: now,
          updatedAt: now,
        ),
        growable: false,
      );

      final index = PromptLibraryMentionIndex(entries);
      const draft = '请帮我画 Character Entry 420 和 Series_12 风格的插画，附带 Alias150';

      final unindexedSw = Stopwatch()..start();
      for (var r = 0; r < 10; r++) {
        final hit = findCharacterByMentionToken(
          'Character Entry ${100 + r} (Alias${100 + r})',
          entries,
        );
        expect(hit, isNotNull);
        final implicit = previewImplicitLibraryMatches(draft, entries);
        expect(implicit, isNotEmpty);
      }
      unindexedSw.stop();

      final indexedSw = Stopwatch()..start();
      for (var r = 0; r < 10; r++) {
        final hit = findCharacterByMentionToken(
          'Character Entry ${100 + r} (Alias${100 + r})',
          entries,
          index: index,
        );
        expect(hit, isNotNull);
        final implicit = previewImplicitLibraryMatches(
          draft,
          entries,
          index: index,
        );
        expect(implicit, isNotEmpty);
      }
      indexedSw.stop();

      expect(
        indexedSw.elapsedMicroseconds,
        lessThan(unindexedSw.elapsedMicroseconds),
      );
    });
  });

  group('PromptLibraryVectorSqliteStore', () {
    test('round-trips import, load, summaries, and single/full export', () {
      final db = PromptLibraryVectorSqliteStore.openInMemoryDatabase();
      try {
        final vecA = Int8List.fromList([-127, 0, 64, 127]);
        final vecB = Int8List.fromList([10, -20, 30, -40]);
        final imported = PromptLibraryVectorSqliteStore.importModelVectors(
          db,
          'model-a',
          [
            {
              'entryId': 'e1',
              'contentHash': 'h1',
              'dim': 4,
              'scale': 0.25,
              'vecB64': base64Encode(
                Uint8List.view(vecA.buffer, vecA.offsetInBytes, vecA.length),
              ),
              'updatedAt': 1000,
            },
            {
              'entryId': 'e2',
              'contentHash': 'h2',
              'dim': 4,
              'scale': 0.5,
              'vecB64': base64Encode(
                Uint8List.view(vecB.buffer, vecB.offsetInBytes, vecB.length),
              ),
              'updatedAt': 2000,
            },
          ],
          replaceModel: false,
        );
        expect(imported, 2);

        final loaded = PromptLibraryVectorSqliteStore.loadModelVectors(
          db,
          'model-a',
        );
        expect(loaded.keys, unorderedEquals(['e1', 'e2']));
        expect(loaded['e1']!.data, orderedEquals([-127, 0, 64, 127]));
        expect(loaded['e2']!.scale, 0.5);

        final summaries =
            PromptLibraryVectorSqliteStore.listModelVectorSummaries(db);
        expect(summaries.keys, ['model-a']);
        expect(summaries['model-a']!.count, 2);
        expect(summaries['model-a']!.latestUpdatedAtMs, 2000);
        expect(summaries['model-a']!.summaryDigest, isNotEmpty);

        final exportedSingle =
            PromptLibraryVectorSqliteStore.exportModelVectors(db, 'model-a');
        expect(exportedSingle.length, 2);
        expect(exportedSingle.first['entryId'], 'e1');

        final exportedAll =
            PromptLibraryVectorSqliteStore.exportAllModelVectors(db);
        expect(exportedAll.keys, ['model-a']);
        expect(exportedAll['model-a']!.length, 2);

        // Older or identical hash should be skipped when replaceModel is false
        final skipped = PromptLibraryVectorSqliteStore.importModelVectors(
          db,
          'model-a',
          [
            {...exportedSingle.first, 'updatedAt': 500},
          ],
          replaceModel: false,
        );
        expect(skipped, 0);

        // Replace model clears previous entries
        final replaced = PromptLibraryVectorSqliteStore.importModelVectors(
          db,
          'model-a',
          [exportedSingle.first],
          replaceModel: true,
        );
        expect(replaced, 1);
        expect(
          PromptLibraryVectorSqliteStore.loadModelVectors(db, 'model-a').keys,
          ['e1'],
        );
      } finally {
        db.close();
      }
    });
  });

  group('PromptLibraryService Cache, Batch & Suggestion Index', () {
    test(
      'batch addEntries/updateEntries/deleteEntries perform single disk write and zero redundant reads',
      () async {
        final dir = await Directory.systemTemp.createTemp('pl_batch_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final svc = PromptLibraryService.forTesting();
        svc.setCustomStorageDirectory(dir.path);

        await svc.loadEntries();
        final readsAfterInit = svc.debugEntriesReadCount;
        final writesAfterInit = svc.debugEntriesWriteCount;

        final now = DateTime.now();
        final items = List.generate(
          5,
          (i) => PromptComboEntry(
            id: 'batch_$i',
            title: 'Title $i',
            category: '风格',
            prompt: 'tag_$i, masterpiece',
            createdAt: now,
            updatedAt: now,
          ),
        );

        await svc.addEntries(items);
        expect(svc.debugEntriesWriteCount - writesAfterInit, equals(1));
        expect(svc.debugEntriesReadCount, equals(readsAfterInit));

        await svc.updateEntries(
          items
              .map((e) => e.copyWith(title: '${e.title} updated'))
              .toList(growable: false),
        );
        expect(svc.debugEntriesWriteCount - writesAfterInit, equals(2));
        expect(svc.debugEntriesReadCount, equals(readsAfterInit));

        final deleted = await svc.deleteEntries(
          items.take(3).map((e) => e.id).toList(growable: false),
        );
        expect(deleted, equals(3));
        expect(svc.debugEntriesWriteCount - writesAfterInit, equals(3));
        expect(svc.debugEntriesReadCount, equals(readsAfterInit));

        final remaining = await svc.loadEntries();
        expect(
          remaining.map((e) => e.id),
          unorderedEquals(['batch_3', 'batch_4']),
        );
      },
    );

    test(
      'searchAsSuggestions reuses cached normalized entry index across repeated queries',
      () async {
        final dir = await Directory.systemTemp.createTemp('pl_suggest_idx_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final svc = PromptLibraryService.forTesting();
        svc.setCustomStorageDirectory(dir.path);

        final now = DateTime.now();
        await svc.addEntries([
          PromptComboEntry(
            id: 's1',
            title: 'Starlight Girl',
            category: '角色',
            prompt: 'starry sky, glowing eyes',
            tags: const ['fantasy', 'night'],
            createdAt: now,
            updatedAt: now,
          ),
          PromptComboEntry(
            id: 's2',
            title: 'Watercolor Forest',
            category: '风格',
            prompt: 'watercolor, sunlit trees',
            tags: const ['nature'],
            createdAt: now,
            updatedAt: now,
          ),
        ]);

        final r1 = svc.searchAsSuggestions('star');
        expect(r1, hasLength(1));
        final buildsAfterFirst = svc.debugSuggestionIndexBuildCount;
        expect(buildsAfterFirst, greaterThan(0));

        final r2 = svc.searchAsSuggestions('water');
        expect(r2, hasLength(1));
        final r3 = svc.searchAsSuggestions('fantasy');
        expect(r3, hasLength(1));
        expect(svc.debugSuggestionIndexBuildCount, equals(buildsAfterFirst));
      },
    );

    test(
      'PromptLibraryInboxStore serializes concurrent load/add and preserves last good cache on write failure',
      () async {
        final dir = await Directory.systemTemp.createTemp('pl_inbox_race_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final writeStarted = Completer<void>();
        final releaseFirstWrite = Completer<void>();
        var pauseNextWrite = true;
        var failNextWrite = false;

        Future<File> resolveFile(String name) async =>
            File(p.join(dir.path, name));

        Future<void> controlledAtomicWrite(File file, String content) async {
          if (failNextWrite) {
            throw const FileSystemException('injected write failure');
          }
          if (pauseNextWrite) {
            pauseNextWrite = false;
            writeStarted.complete();
            await releaseFirstWrite.future;
          }
          await AtomicFileWriter.writeString(file, content);
        }

        final syncMeta = PromptLibrarySyncMetadataStore(
          resolveDataFile: resolveFile,
          atomicWriteString: AtomicFileWriter.writeString,
        );
        final previewAssets = PromptLibraryPreviewAssetStore(
          resolveBaseDirectoryPath: () async => dir.path,
          resolvePreviewDirectory: () async {
            final d = Directory(p.join(dir.path, 'prompt_previews'));
            if (!d.existsSync()) d.createSync(recursive: true);
            return d;
          },
        );
        final store = PromptLibraryInboxStore(
          resolveDataFile: resolveFile,
          atomicWriteString: controlledAtomicWrite,
          loadEntries: () async => const [],
          syncMetadata: syncMeta,
          previewAssets: previewAssets,
        );

        final now = DateTime.now().toUtc();
        final itemA = PromptInboxItem(
          id: 'inbox_a',
          prompt: 'prompt_a',
          createdAt: now,
          updatedAt: now,
        );
        final itemB = PromptInboxItem(
          id: 'inbox_b',
          prompt: 'prompt_b',
          createdAt: now.add(const Duration(seconds: 1)),
          updatedAt: now.add(const Duration(seconds: 1)),
        );
        final itemC = PromptInboxItem(
          id: 'inbox_c',
          prompt: 'prompt_c',
          createdAt: now.add(const Duration(seconds: 2)),
          updatedAt: now.add(const Duration(seconds: 2)),
        );

        // Start adding A and pause before the atomic write hits disk.
        final addAFuture = store.addInboxItem(itemA);
        await writeStarted.future;

        // Cache must not publish A before the write succeeds.
        expect(store.cachedInboxItems, isEmpty);

        // Concurrent loadInboxItems() must wait behind the mutex, not read empty disk.
        var loadCompleted = false;
        final concurrentLoad = store.loadInboxItems().then((items) {
          loadCompleted = true;
          return items;
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(loadCompleted, isFalse);

        // Release A's write; both addA and concurrentLoad complete consistently.
        releaseFirstWrite.complete();
        await addAFuture;
        final loadedAfterA = await concurrentLoad;
        expect(loadedAfterA.map((e) => e.id), equals(['inbox_a']));
        expect(store.cachedInboxItems.map((e) => e.id), equals(['inbox_a']));

        // Adding B must keep A on both cache and disk.
        await store.addInboxItem(itemB);
        expect(
          store.cachedInboxItems.map((e) => e.id),
          equals(['inbox_b', 'inbox_a']),
        );
        final reloaded = await store.loadInboxItems();
        expect(reloaded.map((e) => e.id), equals(['inbox_b', 'inbox_a']));

        // Failed write must preserve the last successful cache and disk state.
        failNextWrite = true;
        await expectLater(
          store.addInboxItem(itemC),
          throwsA(isA<FileSystemException>()),
        );
        failNextWrite = false;
        expect(
          store.cachedInboxItems.map((e) => e.id),
          equals(['inbox_b', 'inbox_a']),
        );
        final reloadedAfterFailure = await store.loadInboxItems();
        expect(
          reloadedAfterFailure.map((e) => e.id),
          equals(['inbox_b', 'inbox_a']),
        );
      },
    );
  });

  group('PromptLibraryStyleParams Codec & Application Tests', () {
    test(
      'round-trips JSON, sanitizes invalid values, and strips on non-style',
      () {
        const styleParams = PromptLibraryStyleParams(
          ucPresetKey: 'Light',
          qualityPreset: 'Light',
          model: NaiModel.v5Full,
          effort: NaiEffort.medium,
          sampler: NaiSampler.kEulerAncestral,
          noiseSchedule: NoiseSchedule.karras,
          steps: 28,
          scale: 6.5,
          cfgRescale: 0.25,
        );
        final now = DateTime(2026, 12, 30, 12);
        final styleEntry = PromptComboEntry(
          id: 'style_1',
          title: '透明感水彩',
          category: PromptComboCategories.style,
          prefixPrompt: 'watercolor (medium)',
          styleParams: styleParams,
          createdAt: now,
          updatedAt: now,
        );

        final decoded = PromptComboEntry.fromJson(styleEntry.toJson());
        expect(decoded.hasStyleParams, isTrue);
        expect(decoded.styleParams, equals(styleParams));

        // 切换为非风格分类自动清空 styleParams
        final converted = decoded.copyWith(
          category: PromptComboCategories.other,
        );
        expect(converted.styleParams, isNull);
        expect(converted.hasStyleParams, isFalse);

        // 非 V5 模型自动将 Light 质量预设回退为 Standard 并清除 effort
        final parsedV45 = PromptLibraryStyleParams.fromJson({
          'uc_preset': 'human_focus',
          'quality_preset': 'Light',
          'model': 'nai-diffusion-4-5-full',
          'effort': 'medium',
          'sampler': 'k_dpmpp_2m',
          'noise_schedule': 'exponential',
          'steps': 99,
          'scale': 20.0,
          'cfg_rescale': -0.5,
        });
        expect(parsedV45, isNotNull);
        expect(parsedV45!.ucPresetKey, 'Human Focus');
        expect(parsedV45.qualityPreset, 'Standard');
        expect(parsedV45.model, NaiModel.v45Full);
        expect(parsedV45.effort, isNull);
        expect(parsedV45.sampler, NaiSampler.kDpmpp2m);
        expect(parsedV45.noiseSchedule, NoiseSchedule.exponential);
        expect(parsedV45.steps, 50);
        expect(parsedV45.scale, 15.0);
        expect(parsedV45.cfgRescale, 0.0);
      },
    );

    test(
      'applyTo overrides only specified fields and keeps untouched workbench values',
      () {
        const base = NaiGenerationParams(
          prompt: '1girl',
          negativePrompt: 'bad hands',
          model: NaiModel.v5Full,
          effort: NaiEffort.high,
          steps: 28,
          scale: 7.0,
          cfgRescale: 0.1,
          sampler: NaiSampler.kEuler,
          noiseSchedule: NoiseSchedule.karras,
          qualityToggle: true,
          qualityPreset: 'Standard',
          ucPresetKey: 'Heavy',
        );
        const partial = PromptLibraryStyleParams(
          ucPresetKey: 'Light',
          qualityPreset: 'None',
          scale: 5.5,
        );

        final applied = partial.applyTo(base);
        expect(applied.ucPresetKey, 'Light');
        expect(applied.qualityPreset, 'None');
        expect(applied.qualityToggle, isFalse);
        expect(applied.scale, 5.5);
        // 未配置项严格保持原值
        expect(applied.model, NaiModel.v5Full);
        expect(applied.effort, NaiEffort.high);
        expect(applied.steps, 28);
        expect(applied.cfgRescale, 0.1);
        expect(applied.sampler, NaiSampler.kEuler);
        expect(applied.noiseSchedule, NoiseSchedule.karras);
      },
    );
  });

  group('Managed Preview Migration & Orphan Cleanup Safety', () {
    test(
      'cleanupStaleFiles preserves migrated legacy prompt_previews files and deletes only real orphans',
      () async {
        final companyRoot = await Directory.systemTemp.createTemp(
          'pl_mig_company_',
        );
        addTearDown(() async {
          await companyRoot.delete(recursive: true);
        });
        final legacyDir = Directory(p.join(companyRoot.path, 'novelai_harness'))
          ..createSync(recursive: true);
        final migratedDir = Directory(p.join(companyRoot.path, 'SaltToast'))
          ..createSync(recursive: true);
        final migratedPreviewDir = Directory(
          p.join(migratedDir.path, 'prompt_previews'),
        )..createSync(recursive: true);

        final activePreview = File(
          p.join(migratedPreviewDir.path, 'preview_keep123.png'),
        )..writeAsBytesSync(kTestPngBytes);
        final activeInbox = File(
          p.join(migratedPreviewDir.path, 'inbox_keep456.png'),
        )..writeAsBytesSync(kTestPngBytes);
        final orphanFile = File(
          p.join(migratedPreviewDir.path, 'preview_orphan999.png'),
        )..writeAsBytesSync(kTestPngBytes);

        final oldTime = DateTime.now().subtract(const Duration(hours: 2));
        activePreview.setLastModifiedSync(oldTime);
        activeInbox.setLastModifiedSync(oldTime);
        orphanFile.setLastModifiedSync(oldTime);

        // JSON files still contain pre-migration absolute paths pointing to novelai_harness
        final legacyPreviewPath = p.join(
          legacyDir.path,
          'prompt_previews',
          'preview_keep123.png',
        );
        final legacyInboxPath = p.join(
          legacyDir.path,
          'prompt_previews',
          'inbox_keep456.png',
        );
        final now = DateTime.utc(2027, 1, 1, 8);
        File(p.join(migratedDir.path, 'prompt_library.json')).writeAsStringSync(
          jsonEncode([
            PromptComboEntry(
              id: 'mig_1',
              title: 'Migrated Entry',
              prompt: '1girl, solo',
              previewImagePath: legacyPreviewPath,
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ]),
        );
        File(
          p.join(migratedDir.path, 'prompt_library_inbox.json'),
        ).writeAsStringSync(
          jsonEncode([
            PromptInboxItem(
              id: 'mig_inbox_1',
              prompt: '1girl, close-up',
              imagePath: legacyInboxPath,
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ]),
        );

        final isolated = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(migratedDir.path);
        final removed = await isolated.cleanupStaleFiles();

        expect(removed, 1);
        expect(activePreview.existsSync(), isTrue);
        expect(activeInbox.existsSync(), isTrue);
        expect(orphanFile.existsSync(), isFalse);
      },
    );

    test(
      'loadEntries, loadInboxItems and loadSyncState rebind migrated legacy preview paths and persist rewrite',
      () async {
        final companyRoot = await Directory.systemTemp.createTemp(
          'pl_rebind_company_',
        );
        addTearDown(() async {
          await companyRoot.delete(recursive: true);
        });
        final legacyDir = Directory(p.join(companyRoot.path, 'novelai_harness'))
          ..createSync(recursive: true);
        final migratedDir = Directory(p.join(companyRoot.path, 'SaltToast'))
          ..createSync(recursive: true);
        final migratedPreviewDir = Directory(
          p.join(migratedDir.path, 'prompt_previews'),
        )..createSync(recursive: true);

        final expectedPreview = p.join(
          migratedPreviewDir.path,
          'preview_aaa111.png',
        );
        final expectedRef = p.join(migratedPreviewDir.path, 'ref_bbb222.png');
        final expectedInbox = p.join(
          migratedPreviewDir.path,
          'inbox_ccc333.png',
        );
        File(expectedPreview).writeAsBytesSync(kTestPngBytes);
        File(expectedRef).writeAsBytesSync(kTestPngBytes);
        File(expectedInbox).writeAsBytesSync(kTestPngBytes);

        final legacyPreview = p.join(
          legacyDir.path,
          'prompt_previews',
          'preview_aaa111.png',
        );
        final legacyRef = p.join(
          legacyDir.path,
          'prompt_previews',
          'ref_bbb222.png',
        );
        final legacyInbox = p.join(
          legacyDir.path,
          'prompt_previews',
          'inbox_ccc333.png',
        );
        final now = DateTime.utc(2027, 1, 1, 8);

        File(p.join(migratedDir.path, 'prompt_library.json')).writeAsStringSync(
          jsonEncode([
            PromptComboEntry(
              id: 'rebind_1',
              title: 'Rebind Entry',
              prompt: '1girl',
              previewImagePath: legacyPreview,
              preciseReferences: [
                PromptLibraryPreciseRef(id: 'ref_1', imagePath: legacyRef),
              ],
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ]),
        );
        File(
          p.join(migratedDir.path, 'prompt_library_inbox.json'),
        ).writeAsStringSync(
          jsonEncode([
            PromptInboxItem(
              id: 'rebind_inbox_1',
              prompt: '1girl',
              imagePath: legacyInbox,
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ]),
        );
        File(
          p.join(migratedDir.path, 'prompt_library_sync_state.json'),
        ).writeAsStringSync(
          jsonEncode(
            PromptLibrarySyncState(
              lastRevision: 10,
              previewHashCache: {
                legacyPreview: const PromptPreviewHashCacheEntry(
                  sha256:
                      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                  ext: 'png',
                  sizeBytes: 64,
                  modifiedMs: 1000,
                ),
              },
            ).toJson(),
          ),
        );

        final isolated = PromptLibraryService.forTesting()
          ..setCustomStorageDirectory(migratedDir.path);
        final entries = await isolated.loadEntries();
        final inbox = await isolated.loadInboxItems();
        final syncState = await isolated.loadSyncState();

        expect(entries.single.previewImagePath, expectedPreview);
        expect(entries.single.preciseReferences.single.imagePath, expectedRef);
        expect(inbox.single.imagePath, expectedInbox);
        expect(syncState.previewHashCache.containsKey(expectedPreview), isTrue);
        expect(syncState.previewHashCache.containsKey(legacyPreview), isFalse);

        // Persisted JSON must also have been rewritten to SaltToast paths
        final persistedLibRaw = File(
          p.join(migratedDir.path, 'prompt_library.json'),
        ).readAsStringSync();
        expect(persistedLibRaw, isNot(contains('novelai_harness')));
        final persistedInboxRaw = File(
          p.join(migratedDir.path, 'prompt_library_inbox.json'),
        ).readAsStringSync();
        expect(persistedInboxRaw, isNot(contains('novelai_harness')));
        final persistedSyncRaw = File(
          p.join(migratedDir.path, 'prompt_library_sync_state.json'),
        ).readAsStringSync();
        expect(persistedSyncRaw, isNot(contains('novelai_harness')));
      },
    );
  });
}

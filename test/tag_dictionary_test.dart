import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TagDictionaryService tests', () {
    const sampleTsv = '''
1girl\t6008644\t1个女孩\t1girls,sole_female
solo\t5000954\t单人\tfemale_solo,solo_female
long_hair\t4350743\t长发\t/lh,longhair
blue_eyes\t1762765\t蓝眼\tblueeyes,light_blue_eyes
shirt\t1816895\t衬衫\tshirt_only,shirts
hatsune_miku_(vocaloid)\t540210\t初音未来\tmiku
artist:wlop\t120500\tWLOP\t
highres\t5256195\t高分辨率\thires
''';

    setUp(() async {
      await TagDictionaryService.instance.replaceWithContent(sampleTsv);
      TagDictionaryService.instance.clearQueryCache();
    });

    test('loads TSV entries and builds lookup maps', () {
      expect(TagDictionaryService.instance.isLoaded, isTrue);
      expect(TagDictionaryService.instance.count, 8);

      expect(TagDictionaryService.instance.translationOf('1girl'), '1个女孩');
      expect(TagDictionaryService.instance.translationOf('long hair'), '长发');
      expect(
        TagDictionaryService.instance.translationOf('hatsune miku (vocaloid)'),
        '初音未来',
      );

      expect(
        TagDictionaryService.instance.categoryOf('hatsune miku (vocaloid)'),
        DanbooruTagCategory.character,
      );
      expect(
        TagDictionaryService.instance.categoryOf('artist:wlop'),
        DanbooruTagCategory.artist,
      );
      expect(
        TagDictionaryService.instance.categoryOf('highres'),
        DanbooruTagCategory.meta,
      );
    });

    test('searches tags by English prefix and popularity ranking', () async {
      final results = await TagDictionaryService.instance.search(
        'lo',
        limit: 5,
      );

      expect(results.isNotEmpty, isTrue);
      expect(results.first.tag, 'long hair');
      expect(results.first.translation, '长发');
      expect(results.first.postCount, 4350743);
    });

    test('searches tags by Chinese translation', () async {
      final results = await TagDictionaryService.instance.search(
        '长发',
        limit: 5,
      );

      expect(results.isNotEmpty, isTrue);
      expect(results.first.tag, 'long hair');
      expect(results.first.translation, '长发');
    });

    test('searches tags by alias', () async {
      final results = await TagDictionaryService.instance.search(
        '/lh',
        limit: 5,
      );

      expect(results.isNotEmpty, isTrue);
      expect(results.first.tag, 'long hair');
      expect(results.first.matchedAlias, '/lh');
    });

    test('formats tag counts correctly', () {
      expect(formatTagCount(6008644), '6.0M');
      expect(formatTagCount(540210), '540K');
      expect(formatTagCount(1520), '1.5K');
      expect(formatTagCount(980), '980');
      expect(formatTagCount(0), '');
    });
  });

  group('后台检索 isolate 与主线程兑底', () {
    // 本组使用真实 isolate 回投 (普通 test 环境真实事件循环可交付)
    const workerTsv =
        'long_hair\t4350743\t长发\t/lh,longhair\n'
        'blue_eyes\t1762765\t蓝眼\tblueeyes,light_blue_eyes\n';

    setUp(() async {
      TagDictionaryService.backgroundSearchEnabled = true;
      await TagDictionaryService.instance.ensureLoaded(
        rawTsvContent: workerTsv,
      );
    });

    test('后台 worker 检索与主线程同步扫描结果一致', () async {
      // 默认开启：查询经后台 worker isolate 扫描后回投
      final viaWorker = await TagDictionaryService.instance.search(
        'lo',
        limit: 5,
      );
      expect(viaWorker, isNotEmpty);
      expect(viaWorker.first.tag, 'long hair');

      // 关闭后台检索：主线程同步兑底，结果一致
      TagDictionaryService.instance.clearQueryCache();
      TagDictionaryService.backgroundSearchEnabled = false;
      final viaMain = await TagDictionaryService.instance.search(
        'lo',
        limit: 5,
      );
      expect(viaMain.first.tag, 'long hair');
      TagDictionaryService.backgroundSearchEnabled = true;
    });

    test('词库热替换后 worker 同步新词条并可检索', () async {
      await TagDictionaryService.instance.replaceWithContent(
        'murasaki_shion\t12000\t紫\tshion\n',
      );
      TagDictionaryService.instance.clearQueryCache();

      // 检索走已热替换的 worker 词条 (中文释义前缀命中)
      final results = await TagDictionaryService.instance.search('紫', limit: 5);
      expect(results, isNotEmpty);
      expect(results.first.tag, 'murasaki shion');
      expect(results.first.translation, '紫');
    });
  });

  group('TagDictionaryService v2 五列词库格式', () {
    const sampleTsv = '''
hatsune_miku\t144505\t初音未来\tmiku_hatsune\t4
as109\t1535\tAS109\t\t1
touhou\t1091543\t东方Project\t\t3
highres\t8077196\t高分辨率\thires\t5
blue_eyes\t1762765\t蓝眼\tblueeyes\t0
weird_tag_name\t500\t怪东西\t\t
''';

    setUp(() async {
      await TagDictionaryService.instance.replaceWithContent(sampleTsv);
      TagDictionaryService.instance.clearQueryCache();
    });

    test('第 5 列官方分类优先于启发式推断', () {
      expect(
        TagDictionaryService.instance.categoryOf('hatsune miku'),
        DanbooruTagCategory.character,
      );
      expect(
        TagDictionaryService.instance.categoryOf('as109'),
        DanbooruTagCategory.artist,
      );
      expect(
        TagDictionaryService.instance.categoryOf('touhou'),
        DanbooruTagCategory.copyright,
      );
      expect(
        TagDictionaryService.instance.categoryOf('highres'),
        DanbooruTagCategory.meta,
      );
      expect(
        TagDictionaryService.instance.categoryOf('blue eyes'),
        DanbooruTagCategory.general,
      );
      expect(
        TagDictionaryService.instance.categoryOf('weird tag name'),
        DanbooruTagCategory.general,
      );
    });

    test('官方别名列参与联想搜索', () async {
      final results = await TagDictionaryService.instance.search(
        'miku_hatsune',
        limit: 3,
      );
      expect(results.isNotEmpty, isTrue);
      expect(results.first.tag, 'hatsune miku');
      expect(results.first.category, DanbooruTagCategory.character);
    });

    test('搜索结果携带官方分类胶囊', () async {
      final results = await TagDictionaryService.instance.search(
        'touhou',
        limit: 3,
      );
      expect(results.isNotEmpty, isTrue);
      expect(results.first.category, DanbooruTagCategory.copyright);
    });

    test('保留斜杠与逗号多释义参与检索，且支持别名空格兼容与多词乱序/中英混合', () async {
      const richTsv = '''
fate/grand_order\t304726\tFate/Grand Order\tfgo\t3
fate/kaleid_liner_prisma_illya\t12135\tFate/kaleid liner 魔法少女伊莉雅\t\t3
harness\t25202\t束缚带/背带\t\t0
fox_girl\t146313\t狐狸女孩,狐娘,妖狐\tkitsune_girl\t0
blue_eyes\t1762765\t蓝瞳\tlight_blue_eyes\t0
hatsune_miku\t144505\t初音未来\tmiku_hatsune\t4
''';
      await TagDictionaryService.instance.replaceWithContent(richTsv);
      TagDictionaryService.instance.clearQueryCache();

      // 1. 斜杠不再截断专有名词与双释义
      expect(
        TagDictionaryService.instance.translationOf('fate/grand order'),
        'Fate/Grand Order',
      );
      final illya = await TagDictionaryService.instance.search('伊莉雅', limit: 3);
      expect(illya.any((r) => r.tag == 'fate/kaleid liner prisma illya'), isTrue);

      final suspender = await TagDictionaryService.instance.search('背带', limit: 3);
      expect(suspender.any((r) => r.tag == 'harness'), isTrue);

      // 2. 逗号次要释义“狐娘”仍可命中，且展示保持简洁首段
      final fox = await TagDictionaryService.instance.search('狐娘', limit: 3);
      expect(fox, isNotEmpty);
      expect(fox.first.tag, 'fox girl');
      expect(fox.first.translation, '狐狸女孩');

      // 3. 别名空格/下划线双向兼容
      final aliasSpace = await TagDictionaryService.instance.search(
        'miku hatsune',
        limit: 3,
      );
      expect(aliasSpace, isNotEmpty);
      expect(aliasSpace.first.tag, 'hatsune miku');

      final aliasContains = await TagDictionaryService.instance.search(
        'light blue',
        limit: 3,
      );
      expect(aliasContains.any((r) => r.tag == 'blue eyes'), isTrue);

      // 4. 英文多词乱序 & 中英混合检索
      final reordered = await TagDictionaryService.instance.search(
        'eyes blue',
        limit: 3,
      );
      expect(reordered.any((r) => r.tag == 'blue eyes'), isTrue);

      final mixed = await TagDictionaryService.instance.search(
        '初音 miku',
        limit: 3,
      );
      expect(mixed.any((r) => r.tag == 'hatsune miku'), isTrue);
    });

    test('replaceDbFileSafely 正常替换并在目标被占用时降级到独立版本化 DB 文件', () async {
      final dir = await Directory.systemTemp.createTemp('nai_tagdict_lock_');
      try {
        final targetPath = p.join(dir.path, 'danbooru_dict.db');
        final tmp1 = p.join(dir.path, 'danbooru_dict.db.1.tmp');

        // 1. 无占用时直接原子替换到目标路径
        final db1 = sqlite3.open(tmp1);
        db1.execute('CREATE TABLE t (v INT); INSERT INTO t VALUES (1);');
        db1.dispose();

        final active1 = await TagDictionaryService.replaceDbFileSafely(
          tmp1,
          targetPath,
          retryDelays: const [Duration(milliseconds: 5)],
        );
        expect(active1, equals(targetPath));
        expect(File(targetPath).existsSync(), isTrue);
        expect(File(tmp1).existsSync(), isFalse);

        // 2. 模拟外部进程/杀毒持续占用 targetPath (Windows 下会触发 rename errno=5)
        final lockedHandle = sqlite3.open(targetPath, mode: OpenMode.readOnly);
        final tmp2 = p.join(dir.path, 'danbooru_dict.db.2.tmp');
        try {
          final db2 = sqlite3.open(tmp2);
          db2.execute('CREATE TABLE t (v INT); INSERT INTO t VALUES (2);');
          db2.dispose();

          final active2 = await TagDictionaryService.replaceDbFileSafely(
            tmp2,
            targetPath,
            retryDelays: const [Duration(milliseconds: 5)],
          );
          expect(File(active2).existsSync(), isTrue);
          expect(File(tmp2).existsSync(), isFalse);
          if (Platform.isWindows) {
            expect(active2, isNot(equals(targetPath)));
          }
          final verifyDb = sqlite3.open(active2, mode: OpenMode.readOnly);
          try {
            expect(verifyDb.select('SELECT v FROM t').first['v'], equals(2));
          } finally {
            verifyDb.dispose();
          }
        } finally {
          lockedHandle.dispose();
        }
      } finally {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    });
  });
}

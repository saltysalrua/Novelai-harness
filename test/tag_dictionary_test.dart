import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/data/services/top_k_min_heap.dart';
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
      expect(
        illya.any((r) => r.tag == 'fate/kaleid liner prisma illya'),
        isTrue,
      );

      final suspender = await TagDictionaryService.instance.search(
        '背带',
        limit: 3,
      );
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

  group('SQLite B-tree 范围扫描与 FTS5 预过滤验证', () {
    test('computePrefixUpperBound 处理常规前缀、空串与 0xFFFF 进位', () {
      expect(computePrefixUpperBound(''), isNull);
      expect(computePrefixUpperBound('lo'), 'lp');
      expect(computePrefixUpperBound('long hair'), 'long hais');
      expect(computePrefixUpperBound('a\uFFFF'), 'b');
      expect(computePrefixUpperBound('\uFFFF'), isNull);
      expect(computePrefixUpperBound('\uFFFF\uFFFF'), isNull);
      expect(computePrefixUpperBound('a\uD7FF'), 'a\uE000');
    });

    test('EXPLAIN QUERY PLAN 使用 idx_tags_spaced 与 tags_fts，不回退全表扫描', () {
      const sampleTsv = '''
1girl\t6008644\t1个女孩\t1girls,sole_female\t0
long_hair\t4350743\t长发\t/lh,longhair\t0
blue_eyes\t1762765\t蓝瞳\tlight_blue_eyes\t0
hatsune_miku\t144505\t初音未来\tmiku_hatsune\t4
fox_girl\t146313\t狐狸女孩,狐娘\tkitsune_girl\t0
''';
      final db = sqlite3.openInMemory();
      try {
        buildTagDatabaseFromTsvForTest(db, sampleTsv);

        String explainPlan(String sql, List<Object?> args) {
          final rows = db.select('EXPLAIN QUERY PLAN $sql', args);
          return rows.map((r) => r['detail'] as String).join(' | ');
        }

        final q1 = buildTagPrefixQuery('long', candidateLimit: 60);
        final plan1 = explainPlan(q1.sql, q1.args);
        expect(plan1, contains('SEARCH t USING INDEX idx_tags_spaced'));
        expect(plan1, isNot(contains('SCAN t')));

        final q2 = buildTagFtsQuery(
          'miku_hatsune',
          'miku hatsune',
          'miku_hatsune',
          candidateLimit: 60,
        );
        final plan2 = explainPlan(q2.sql, q2.args);
        expect(plan2, contains('VIRTUAL TABLE INDEX'));
        expect(plan2, isNot(contains('SCAN t')));

        final q3 = buildTagMultiTokenFtsQuery(const [
          '初音',
          'miku',
        ], candidateLimit: 60);
        expect(q3, isNotNull);
        final plan3 = explainPlan(q3!.sql, q3.args);
        expect(plan3, contains('VIRTUAL TABLE INDEX'));
        expect(plan3, isNot(contains('SCAN t')));
      } finally {
        db.dispose();
      }
    });

    test('覆盖英文前缀、下划线别名、多词乱序、中英混合、生僻词、拼写错误与特殊字符', () {
      const sampleTsv = '''
1girl\t6008644\t1个女孩\t1girls,sole_female\t0
long_hair\t4350743\t长发\t/lh,longhair\t0
blue_eyes\t1762765\t蓝瞳\tlight_blue_eyes\t0
hatsune_miku\t144505\t初音未来\tmiku_hatsune\t4
rare_tag_xyz\t15\t罕见词条\trare_alias_xyz\t0
quote_test\t100\t引号测试\t"quoted"\t0
''';
      final db = sqlite3.openInMemory();
      try {
        buildTagDatabaseFromTsvForTest(db, sampleTsv);

        // 空查询与纯空白直接返回空
        expect(queryTagDatabaseForTest(db, ''), isEmpty);
        expect(queryTagDatabaseForTest(db, '   '), isEmpty);

        // 大写英文前缀直接调用 _queryDatabase 也能命中 lowercased idx_tags_spaced
        final upperPrefix = queryTagDatabaseForTest(db, 'LONG_HA', limit: 5);
        expect(upperPrefix, isNotEmpty);
        expect(upperPrefix.first.tag, 'long hair');

        // 下划线别名双向命中
        final aliasHit = queryTagDatabaseForTest(db, 'miku_hatsune', limit: 5);
        expect(aliasHit, isNotEmpty);
        expect(aliasHit.first.tag, 'hatsune miku');

        final aliasSpacedHit = queryTagDatabaseForTest(
          db,
          'miku hatsune',
          limit: 5,
        );
        expect(aliasSpacedHit, isNotEmpty);
        expect(aliasSpacedHit.first.tag, 'hatsune miku');

        // 多词乱序 & 中英混合
        final reordered = queryTagDatabaseForTest(db, 'eyes blue', limit: 5);
        expect(reordered.any((r) => r.tag == 'blue eyes'), isTrue);

        final mixed = queryTagDatabaseForTest(db, '初音 miku', limit: 5);
        expect(mixed.any((r) => r.tag == 'hatsune miku'), isTrue);

        // 生僻词与拼写错误 (不崩溃且无多余全表扫描)
        final rare = queryTagDatabaseForTest(db, 'rare_alias_xyz', limit: 5);
        expect(rare, isNotEmpty);
        expect(rare.first.tag, 'rare tag xyz');

        final typo = queryTagDatabaseForTest(db, 'zzzzzz_typo_none', limit: 5);
        expect(typo, isEmpty);

        // 双引号转义不触发 FTS5 语法异常
        final quoted = queryTagDatabaseForTest(db, '"quoted"', limit: 5);
        expect(quoted.any((r) => r.tag == 'quote test'), isTrue);
      } finally {
        db.dispose();
      }
    });

    test('Danbooru 全量词库前缀查询使用索引且延迟处于毫秒级', () {
      final gzFile = File('assets/danbooru.tsv.gz');
      if (!gzFile.existsSync()) return;

      final raw = utf8.decode(gzip.decode(gzFile.readAsBytesSync()));
      final db = sqlite3.openInMemory();
      try {
        final inserted = buildTagDatabaseFromTsvForTest(db, raw);
        expect(inserted, greaterThan(100000));

        // 验证全量 32 万行上 Query 1 走 idx_tags_spaced，无 SCAN 回归
        final q1 = buildTagPrefixQuery('long hair', candidateLimit: 60);
        final planRows = db.select('EXPLAIN QUERY PLAN ${q1.sql}', q1.args);
        final plan = planRows.map((r) => r['detail'] as String).join(' | ');
        expect(plan, contains('SEARCH t USING INDEX idx_tags_spaced'));
        expect(plan, isNot(contains('SCAN t')));

        // 基准测量：常见前缀、生僻词与拼写错误的中位延迟
        final queries = ['long', 'blue eyes', 'hatsune', 'zzzz_nonexistent'];
        final timingsUs = <int>[];
        for (var round = 0; round < 3; round++) {
          for (final q in queries) {
            final sw = Stopwatch()..start();
            final res = queryTagDatabaseForTest(db, q, limit: 8);
            sw.stop();
            timingsUs.add(sw.elapsedMicroseconds);
            if (q == 'long') {
              expect(res.any((r) => r.tag == 'long hair'), isTrue);
            }
          }
        }
        timingsUs.sort();
        final medianMs = timingsUs[timingsUs.length ~/ 2] / 1000.0;
        // 索引化查询应远快于 86ms+ 的全表扫描基线
        expect(medianMs, lessThan(25.0));
      } finally {
        db.dispose();
      }
    });

    test(
      'tryOpenExistingDiskDbForTest logs read schema_version and rejects legacy db when meta table is missing',
      () async {
        final logged = <({String scope, String operation})>[];
        DiagnosticLogger.setSink((
          message, {
          required scope,
          required operation,
          required sanitizedError,
          stackTrace,
        }) {
          logged.add((scope: scope, operation: operation));
        });
        addTearDown(() => DiagnosticLogger.setSink(null));

        final tempDir = await Directory.systemTemp.createTemp('tagdict_meta_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final dbPath = p.join(tempDir.path, 'legacy_no_meta.db');
        final db = sqlite3.open(dbPath);
        try {
          buildTagDatabaseFromTsvForTest(db, '1girl\t100\t1个女孩\t\t0\n');
          db.execute('DROP TABLE IF EXISTS meta');
        } finally {
          db.dispose();
        }

        final opened = TagDictionaryService.instance
            .tryOpenExistingDiskDbForTest(dbPath);
        expect(opened, isFalse);
        expect(
          logged,
          contains((
            scope: 'TagDictionaryService',
            operation: 'read schema_version',
          )),
        );
      },
    );

    test('short-gram EXPLAIN QUERY PLAN 使用 tag_short_grams 主键且不回退全表扫描', () {
      const sampleTsv = '''
white_hair\t1500000\t白发\t\t0
long_hair\t4350743\t长发\t/lh,longhair\t0
blue_eyes\t1762765\t蓝瞳\tlight_blue_eyes\t0
white_dress\t420000\t白裙\t\t0
''';
      final db = sqlite3.openInMemory();
      try {
        buildTagDatabaseFromTsvForTest(db, sampleTsv);

        // 验证 schema_version 元数据已写入
        final verRows = db.select(
          "SELECT value FROM meta WHERE key = 'schema_version'",
        );
        expect(verRows, isNotEmpty);
        expect(verRows.first['value'], '2');

        String explainPlan(String sql, List<Object?> args) {
          final rows = db.select('EXPLAIN QUERY PLAN $sql', args);
          return rows.map((r) => r['detail'] as String).join(' | ');
        }

        final qSingle1 = buildTagShortGramQuery('白', candidateLimit: 60);
        final planSingle1 = explainPlan(qSingle1.sql, qSingle1.args);
        expect(planSingle1, contains('SEARCH g USING PRIMARY KEY'));
        expect(planSingle1, contains('SEARCH t USING INTEGER PRIMARY KEY'));
        expect(planSingle1, isNot(contains('SCAN t')));

        final qSingle2 = buildTagShortGramQuery('白发', candidateLimit: 60);
        final planSingle2 = explainPlan(qSingle2.sql, qSingle2.args);
        expect(planSingle2, contains('SEARCH g USING PRIMARY KEY'));
        expect(planSingle2, contains('SEARCH t USING INTEGER PRIMARY KEY'));
        expect(planSingle2, isNot(contains('SCAN t')));

        final qMulti = buildTagMultiTokenShortGramQuery(const [
          '白',
          '发',
        ], candidateLimit: 60);
        expect(qMulti, isNotNull);
        final planMulti = explainPlan(qMulti!.sql, qMulti.args);
        expect(planMulti, contains('SEARCH g USING PRIMARY KEY'));
        expect(planMulti, contains('SEARCH t USING INTEGER PRIMARY KEY'));
        expect(planMulti, isNot(contains('SCAN t')));

        // 召回正确性：单字、双字、多短词均命中预期词条
        final hit1 = queryTagDatabaseForTest(db, '白', limit: 5);
        expect(hit1.any((r) => r.tag == 'white hair'), isTrue);
        expect(hit1.any((r) => r.tag == 'white dress'), isTrue);

        final hit2 = queryTagDatabaseForTest(db, '白发', limit: 5);
        expect(hit2, isNotEmpty);
        expect(hit2.first.tag, 'white hair');

        final hitMulti = queryTagDatabaseForTest(db, '白 发', limit: 5);
        expect(hitMulti, isNotEmpty);
        expect(hitMulti.first.tag, 'white hair');
      } finally {
        db.dispose();
      }
    });

    test('Danbooru 全量词库 1–2 字 CJK 短词查询走 short-gram 索引且中位延迟 < 10ms', () {
      final gzFile = File('assets/danbooru.tsv.gz');
      if (!gzFile.existsSync()) return;

      final raw = utf8.decode(gzip.decode(gzFile.readAsBytesSync()));
      final db = sqlite3.openInMemory();
      try {
        final inserted = buildTagDatabaseFromTsvForTest(db, raw);
        expect(inserted, greaterThan(100000));

        final queries = ['白发', '白', '长发', '蓝瞳'];
        final timingsUs = <int>[];
        for (var round = 0; round < 3; round++) {
          for (final q in queries) {
            final sw = Stopwatch()..start();
            final res = queryTagDatabaseForTest(db, q, limit: 8);
            sw.stop();
            timingsUs.add(sw.elapsedMicroseconds);
            expect(res, isNotEmpty, reason: 'Query "$q" should return results');
            if (q == '白发') {
              expect(res.any((r) => r.tag == 'white hair'), isTrue);
            } else if (q == '长发') {
              expect(res.any((r) => r.tag == 'long hair'), isTrue);
            } else if (q == '蓝瞳') {
              expect(res.any((r) => r.tag == 'blue eyes'), isTrue);
            }
          }
        }
        timingsUs.sort();
        final medianMs = timingsUs[timingsUs.length ~/ 2] / 1000.0;
        expect(medianMs, lessThan(10.0));
      } finally {
        db.dispose();
      }
    });

    test(
      'queryTagDatabaseForTest logs FTS5 errors via DiagnosticLogger and falls back cleanly',
      () {
        final logged = <({String scope, String operation})>[];
        DiagnosticLogger.setSink((
          message, {
          required scope,
          required operation,
          required sanitizedError,
          stackTrace,
        }) {
          logged.add((scope: scope, operation: operation));
        });
        addTearDown(() => DiagnosticLogger.setSink(null));

        final db = sqlite3.openInMemory();
        try {
          buildTagDatabaseFromTsvForTest(
            db,
            'white_hair\t500\t白发\t\t0\nlong_white_hair\t300\t长白发\t\t0\n',
          );
          db.execute('DROP TABLE IF EXISTS tags_fts');

          final results = queryTagDatabaseForTest(db, 'white hair', limit: 8);
          expect(results, isNotEmpty);
          expect(
            logged,
            containsAll([
              (scope: 'TagDictionaryWorker', operation: 'fts5 trigram query'),
              (
                scope: 'TagDictionaryWorker',
                operation: 'multi-token fts5 query',
              ),
            ]),
          );
        } finally {
          db.dispose();
        }
      },
    );
  });

  group('TopKMinHeap', () {
    test('retains top-K highest scores in descending order', () {
      final heap = TopKMinHeap<({String id, double score})>(
        capacity: 3,
        scoreOf: (e) => e.score,
      );
      final inputs = [
        (id: 'a', score: 1.5),
        (id: 'b', score: 9.0),
        (id: 'c', score: 3.2),
        (id: 'd', score: 7.4),
        (id: 'e', score: 0.5),
        (id: 'f', score: 9.8),
      ];
      for (final item in inputs) {
        if (heap.accepts(item.score)) {
          heap.add(item);
        }
      }
      final ranked = heap.toSortedDescending();
      expect(ranked.map((e) => e.id).toList(), ['f', 'b', 'd']);
      expect(heap.accepts(7.4), isFalse);
      expect(heap.accepts(7.5), isTrue);
    });

    test('handles zero capacity and fewer items than capacity', () {
      final zeroHeap = TopKMinHeap<double>(capacity: 0, scoreOf: (v) => v);
      expect(zeroHeap.accepts(10.0), isFalse);
      zeroHeap.add(10.0);
      expect(zeroHeap.isEmpty, isTrue);

      final smallHeap = TopKMinHeap<double>(capacity: 5, scoreOf: (v) => v);
      smallHeap.add(2.0);
      smallHeap.add(5.0);
      expect(smallHeap.toSortedDescending(), [5.0, 2.0]);
      expect(() => smallHeap.items.add(9.0), throwsUnsupportedError);
    });
  });

  group('IsolateRpcWorker', () {
    test(
      'supports typed startup args, request-response, and shutdown',
      () async {
        var unexpectedExitCount = 0;
        final worker = await IsolateRpcWorker.spawn<int>(
          entryPoint: _testEchoRpcWorkerMain,
          args: 100,
          debugName: 'TestEchoRpcWorker',
          onUnexpectedExit: () => unexpectedExitCount++,
        );
        expect(worker.isClosed, isFalse);

        final sum = await worker.call<int>(const {'op': 'add', 'value': 23});
        expect(sum, 123);

        await expectLater(
          worker.call<Object?>(const {'op': 'fail'}),
          throwsA(isA<StateError>()),
        );

        final shutdownFuture1 = worker.shutdown(
          gracefulTimeout: const Duration(seconds: 2),
        );
        expect(worker.isClosed, isTrue);
        final shutdownFuture2 = worker.shutdown(
          gracefulTimeout: const Duration(seconds: 2),
        );
        expect(identical(shutdownFuture1, shutdownFuture2), isTrue);

        await expectLater(
          worker.call<int>(const {'op': 'add', 'value': 1}),
          throwsA(isA<StateError>()),
        );
        await shutdownFuture1;
        expect(unexpectedExitCount, 0);
      },
    );

    test(
      'treats isolate exit during graceful shutdown as expected without onUnexpectedExit',
      () async {
        var unexpectedExitCount = 0;
        final worker = await IsolateRpcWorker.spawn<int>(
          entryPoint: _testEchoRpcWorkerMain,
          args: 0,
          debugName: 'TestExitOnShutdownWorker',
          onUnexpectedExit: () => unexpectedExitCount++,
        );

        await worker.shutdown(
          shutdownRequest: const {'op': 'exitWithoutReply'},
          gracefulTimeout: const Duration(seconds: 2),
        );
        expect(worker.isClosed, isTrue);
        expect(unexpectedExitCount, 0);
      },
    );

    test(
      'propagates startup failure as StateError when worker crashes before handshake',
      () async {
        await expectLater(
          IsolateRpcWorker.spawn<void>(
            entryPoint: _testCrashingStartupWorkerMain,
            args: null,
            debugName: 'TestCrashingStartupWorker',
          ),
          throwsA(isA<StateError>()),
        );
      },
    );

    test(
      'normalizes uncaught isolate errors to StateError and notifies onUnexpectedExit',
      () async {
        final exited = Completer<void>();
        final worker = await IsolateRpcWorker.spawn<int>(
          entryPoint: _testEchoRpcWorkerMain,
          args: 0,
          debugName: 'TestUncaughtErrorWorker',
          onUnexpectedExit: () {
            if (!exited.isCompleted) exited.complete();
          },
        );

        final pending = worker.call<int>(const {'op': 'throwUncaught'});
        await expectLater(
          pending,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('uncaught worker boom'),
            ),
          ),
        );
        await exited.future.timeout(const Duration(seconds: 5));
        expect(worker.isClosed, isTrue);
      },
    );

    test(
      'notifies onUnexpectedExit and fails pending calls on crash',
      () async {
        final exited = Completer<void>();
        final worker = await IsolateRpcWorker.spawn<int>(
          entryPoint: _testEchoRpcWorkerMain,
          args: 0,
          debugName: 'TestUnexpectedExitWorker',
          onUnexpectedExit: () {
            if (!exited.isCompleted) exited.complete();
          },
        );

        final pending = worker.call<int>(const {'op': 'crash'});
        await expectLater(pending, throwsA(isA<StateError>()));
        await exited.future.timeout(const Duration(seconds: 5));
        expect(worker.isClosed, isTrue);
      },
    );
  });
}

void _testEchoRpcWorkerMain(IsolateRpcInit<int> init) {
  final receivePort = ReceivePort();
  init.mainSendPort.send(receivePort.sendPort);
  final base = init.args;
  receivePort.listen((Object? message) {
    if (message is! List || message.length != 2) return;
    final id = message[0] as int;
    final req = message[1] as Map<Object?, Object?>;
    final op = req['op'] as String?;
    switch (op) {
      case 'add':
        IsolateRpcWorker.replyOk(
          init.mainSendPort,
          id,
          base + (req['value'] as int),
        );
      case 'fail':
        IsolateRpcWorker.replyError(
          init.mainSendPort,
          id,
          StateError('expected failure'),
        );
      case 'crash':
        receivePort.close();
        Isolate.current.kill(priority: Isolate.immediate);
      case 'throwUncaught':
        unawaited(
          Future<void>.microtask(
            () => throw StateError('uncaught worker boom'),
          ),
        );
      case 'exitWithoutReply':
        receivePort.close();
      case 'shutdown':
        IsolateRpcWorker.replyOk(init.mainSendPort, id, true);
        receivePort.close();
    }
  });
}

void _testCrashingStartupWorkerMain(IsolateRpcInit<void> init) {
  throw StateError('startup crash');
}

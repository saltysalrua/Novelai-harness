import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/llm_model_pricing.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';

void main() {
  late Directory tempDir;
  late UsageLedgerService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('nai_ledger_test');
    service = UsageLedgerService();
    await service.init(baseDir: tempDir.path);
  });

  tearDown(() async {
    await service.flush();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('record writes ledger file and aggregates by model', () async {
    final ok1 = service.record(
      key: 'usage_1',
      provider: 'deepseek',
      model: 'deepseek-chat',
      usage: const TokenUsage(input: 1000, output: 500, cacheRead: 200),
    );
    final ok2 = service.record(
      key: 'usage_2',
      provider: 'deepseek',
      model: 'deepseek-reasoner',
      usage: const TokenUsage(input: 3000, output: 800),
    );

    expect(ok1, isTrue);
    expect(ok2, isTrue);
    await service.flush();
    expect(File('${tempDir.path}/usage-ledger.json').existsSync(), isTrue);

    final summary = service.aggregate(BillPeriod.all);
    expect(summary.requests, equals(2));
    expect(summary.usage.total, equals(5500));
    expect(summary.models.length, equals(2));
    // 按总用量降序: reasoner (3800) 在前
    expect(summary.models.first.name, equals('deepseek/deepseek-reasoner'));
    expect(summary.models.first.usage.input, equals(3000));
  });

  test('duplicate keys are deduplicated', () {
    service.record(
      key: 'usage_x',
      provider: 'p',
      model: 'm',
      usage: const TokenUsage(input: 100),
    );
    final dup = service.record(
      key: 'usage_x',
      provider: 'p',
      model: 'm',
      usage: const TokenUsage(input: 100),
    );

    expect(dup, isFalse);
    final summary = service.aggregate(BillPeriod.all);
    expect(summary.requests, equals(1));
    expect(summary.usage.input, equals(100));
  });

  test('zero usage records are skipped', () {
    final ok = service.record(
      key: 'usage_zero',
      provider: 'p',
      model: 'm',
      usage: const TokenUsage(),
    );
    expect(ok, isFalse);
    expect(service.aggregate(BillPeriod.all).requests, equals(0));
  });

  test('period filtering by day', () {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);

    service.record(
      key: 'today_1',
      provider: 'p',
      model: 'm',
      usage: const TokenUsage(input: 10),
    );
    service.record(
      key: 'yesterday_1',
      provider: 'p',
      model: 'm',
      usage: const TokenUsage(input: 20),
      timestamp: yesterday,
    );

    final today = service.aggregate(BillPeriod.today, now: now);
    expect(today.requests, equals(1));
    expect(today.usage.input, equals(10));

    final last7 = service.aggregate(BillPeriod.last7d, now: now);
    expect(last7.requests, equals(2));

    final all = service.aggregate(BillPeriod.all, now: now);
    expect(all.requests, equals(2));
  });

  test('ledger persists across service instances', () async {
    service.record(
      key: 'usage_persist',
      provider: 'kimi',
      model: 'kimi-k3',
      usage: const TokenUsage(input: 1234, output: 567),
    );

    await service.flush();
    final reloaded = UsageLedgerService();
    await reloaded.init(baseDir: tempDir.path);
    final summary = reloaded.aggregate(BillPeriod.all);
    expect(summary.requests, equals(1));
    expect(summary.models.single.name, equals('kimi/kimi-k3'));
    expect(summary.models.single.usage.output, equals(567));
  });

  test('ledger file follows pi-bill structure', () async {
    service.record(
      key: 'usage_struct',
      provider: 'deepseek',
      model: 'deepseek-chat',
      usage: const TokenUsage(input: 100, output: 50, cacheRead: 10),
    );

    await service.flush();
    final file = File('${tempDir.path}/usage-ledger.json');
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(data['version'], equals(2));

    final days = data['days'] as Map<String, dynamic>;
    expect(days.length, equals(1));
    final dayUsage = days.values.single as Map<String, dynamic>;
    final providerUsage = dayUsage['deepseek'] as Map<String, dynamic>;
    final modelUsage = providerUsage['deepseek-chat'] as Map<String, dynamic>;
    expect(modelUsage['input'], equals(100));
    expect(modelUsage['output'], equals(50));

    final keys = data['keys'] as Map<String, dynamic>;
    expect(keys.containsKey('usage_struct'), isTrue);
  });

  test(
    'v1 ledger migrates cached input once and retains missing reporting state',
    () async {
      final file = File('${tempDir.path}/usage-ledger.json');
      final legacy = {
        'version': 1,
        'days': <String, dynamic>{},
        'keys': {
          'old': {
            'day': '2026-09-06',
            'provider': 'p',
            'model': 'm',
            'usage': {
              'input': 1000,
              'output': 50,
              'cacheRead': 600,
              'cacheWrite': 0,
            },
          },
        },
      };
      file.writeAsStringSync(jsonEncode(legacy));
      final migrated = UsageLedgerService();
      await migrated.init(baseDir: tempDir.path);
      expect(migrated.aggregate(BillPeriod.all).usage.total, 1050);
      expect(jsonDecode(file.readAsStringSync())['version'], 1);
      migrated.record(
        key: 'new',
        provider: 'p',
        model: 'm',
        usage: const TokenUsage(input: 100),
      );
      await migrated.flush();
      final reloaded = UsageLedgerService();
      await reloaded.init(baseDir: tempDir.path);
      final usage = reloaded.aggregate(BillPeriod.all).usage;
      expect(usage.total, 1150);
      expect(usage.input, 500);
      expect(usage.cacheRead, 600);
      expect(usage.cacheReadReported, isFalse);
      expect(jsonDecode(file.readAsStringSync())['version'], 2);
    },
  );

  test('异步记账期间追加记录，flush 保存最新完整快照', () async {
    for (var i = 0; i < 40; i++) {
      service.record(
        key: 'batch_$i',
        provider: 'p',
        model: 'm',
        usage: const TokenUsage(input: 3, output: 2),
      );
      // 内存用量立即可读，不必等磁盘。
      expect(service.aggregate(BillPeriod.all).requests, i + 1);
      if (i % 5 == 0) await Future<void>.delayed(Duration.zero);
    }
    await service.flush();
    final reloaded = UsageLedgerService();
    await reloaded.init(baseDir: tempDir.path);
    expect(reloaded.aggregate(BillPeriod.all).requests, 40);
    expect(reloaded.aggregate(BillPeriod.all).usage.total, 200);
    expect(File('${tempDir.path}/usage-ledger.json.tmp').existsSync(), isFalse);
  });

  test('formatTokens renders K/M/B units', () {
    expect(UsageLedgerService.formatTokens(999), equals('999'));
    expect(UsageLedgerService.formatTokens(1234), equals('1.2K'));
    expect(UsageLedgerService.formatTokens(1234567), equals('1.2M'));
    expect(UsageLedgerService.formatTokens(1234567890), equals('1.2B'));
  });

  test('uninitialized service is a no-op', () {
    final idle = UsageLedgerService();
    expect(
      idle.record(
        key: 'k',
        provider: 'p',
        model: 'm',
        usage: const TokenUsage(input: 1),
      ),
      isFalse,
    );
    expect(idle.aggregate(BillPeriod.all).requests, equals(0));
  });

  test(
    'caps retained keys and preserves evicted usage totals across reload',
    () async {
      final capped = UsageLedgerService(maxRetainedKeys: 3);
      await capped.init(baseDir: tempDir.path);

      for (var i = 1; i <= 5; i++) {
        final ok = capped.record(
          key: 'k_$i',
          provider: i.isOdd ? 'deepseek' : 'openai',
          model: i.isOdd ? 'chat' : 'gpt',
          usage: TokenUsage(input: i * 10, output: i * 5),
        );
        expect(ok, isTrue);
      }
      await capped.flush();

      final file = File('${tempDir.path}/usage-ledger.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final keysMap = raw['keys'] as Map<String, dynamic>;
      expect(keysMap.keys.toList(), equals(['k_3', 'k_4', 'k_5']));

      // 总量 = (1+2+3+4+5) * 15 = 15 * 15 = 225, requests = 5
      final memSummary = capped.aggregate(BillPeriod.all);
      expect(memSummary.requests, equals(5));
      expect(memSummary.usage.input, equals(150));
      expect(memSummary.usage.output, equals(75));
      expect(memSummary.usage.total, equals(225));

      final reloaded = UsageLedgerService(maxRetainedKeys: 3);
      await reloaded.init(baseDir: tempDir.path);
      final diskSummary = reloaded.aggregate(BillPeriod.all);
      expect(diskSummary.requests, equals(5));
      expect(diskSummary.usage.total, equals(225));
      expect(diskSummary.models.length, equals(2));
    },
  );

  test(
    'LlmModelPricing calculates USD cost with cache rates and fallbacks',
    () {
      const pricing = LlmModelPricing(
        inputPerMillion: 2.0,
        outputPerMillion: 10.0,
        cacheReadPerMillion: 0.5,
        cacheWritePerMillion: 2.5,
      );
      final cost = pricing.estimateCostUsd(
        const TokenUsage(
          input: 500000,
          output: 100000,
          cacheRead: 200000,
          cacheWrite: 100000,
        ),
      );
      // 0.5*2 + 0.1*10 + 0.2*0.5 + 0.1*2.5 = 1.0 + 1.0 + 0.1 + 0.25 = 2.35
      expect(cost, closeTo(2.35, 1e-9));

      const fallbackPricing = LlmModelPricing(
        inputPerMillion: 4.0,
        outputPerMillion: 8.0,
      );
      final fallbackCost = fallbackPricing.estimateCostUsd(
        const TokenUsage(input: 250000, cacheRead: 250000, output: 125000),
      );
      // cacheRead 回退 inputPerMillion: (0.25 + 0.25)*4 + 0.125*8 = 3.0
      expect(fallbackCost, closeTo(3.0, 1e-9));

      const freeModel = LlmModelPricing(
        inputPerMillion: 0,
        outputPerMillion: 0,
      );
      expect(freeModel.estimateCostUsd(const TokenUsage(input: 1000)), 0.0);

      const empty = LlmModelPricing();
      expect(empty.estimateCostUsd(const TokenUsage(input: 1000)), isNull);

      expect(UsageLedgerService.formatUsd(0), '\$0.00');
      expect(UsageLedgerService.formatUsd(0.00005), '<\$0.0001');
      expect(UsageLedgerService.formatUsd(0.0045), '\$0.0045');
      expect(UsageLedgerService.formatUsd(0.256), '\$0.256');
      expect(UsageLedgerService.formatUsd(12.345), '\$12.35');
    },
  );

  test(
    'image generation stats deduplicate, archive, and sync via monthly buckets',
    () async {
      final capped = UsageLedgerService(maxRetainedKeys: 2);
      await capped.init(baseDir: tempDir.path);
      final now = DateTime(2026, 12, 18, 12);
      final yesterday = DateTime(2026, 12, 17, 12);

      expect(
        capped.recordImageGeneration(
          key: 'img_1',
          source: ImageGenSource.novelai,
          model: 'NAI-Diffusion-v5-Full',
          opusFree: true,
          timestamp: yesterday,
        ),
        isTrue,
      );
      // 同 key 去重
      expect(
        capped.recordImageGeneration(
          key: 'img_1',
          source: ImageGenSource.novelai,
          model: 'NAI-Diffusion-v5-Full',
          opusFree: true,
          timestamp: yesterday,
        ),
        isFalse,
      );
      expect(
        capped.recordImageGeneration(
          key: 'img_2',
          source: ImageGenSource.inpaint,
          model: 'NAI-Diffusion-v5-Full',
          opusFree: false,
          timestamp: now,
        ),
        isTrue,
      );
      expect(
        capped.recordImageGeneration(
          key: 'img_3',
          source: ImageGenSource.comfyui,
          model: 'comfyui',
          opusFree: false,
          timestamp: now,
        ),
        isTrue,
      );
      await capped.flush();

      final todayImg = capped.aggregateImages(BillPeriod.today, now: now);
      expect(todayImg.totalCount, 2);
      expect(todayImg.opusFreeCount, 0);
      expect(todayImg.paidCount, 2);

      final allImg = capped.aggregateImages(BillPeriod.all, now: now);
      expect(allImg.totalCount, 3);
      expect(allImg.opusFreeCount, 1);
      expect(allImg.paidCount, 2);
      expect(allImg.bySource[ImageGenSource.novelai], 1);
      expect(allImg.bySource[ImageGenSource.inpaint], 1);
      expect(allImg.bySource[ImageGenSource.comfyui], 1);

      // 月桶导出 + 合并到全新账本应完整还原 (包含已归档的 img_1 与活跃的 img_2/img_3)
      final buckets = capped.exportMonthlyBuckets();
      final peerDir = await Directory.systemTemp.createTemp('nai_ledger_peer_');
      try {
        final peer = UsageLedgerService();
        await peer.init(baseDir: peerDir.path);
        final changes = await peer.mergeMonthlyBuckets(buckets);
        expect(changes, greaterThan(0));
        final merged = peer.aggregateImages(BillPeriod.all, now: now);
        expect(merged.totalCount, 3);
        expect(merged.opusFreeCount, 1);
        expect(merged.paidCount, 2);
        await peer.flush();
      } finally {
        try {
          await peerDir.delete(recursive: true);
        } catch (_) {}
      }
    },
  );
}

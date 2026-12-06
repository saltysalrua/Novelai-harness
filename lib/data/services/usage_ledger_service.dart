import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/harness/types.dart';
import 'atomic_file_writer.dart';

/// 账单统计周期
/// 账单统计周期 (纯结构化枚举，UI 文案由 l10n billPeriod* 词条接管)
enum BillPeriod { today, last7d, last30d, all }

/// 单个模型的用量汇总行
class BillModelUsage {
  final String name; // "provider/model"
  final int requests;
  final TokenUsage usage;

  const BillModelUsage({
    required this.name,
    required this.requests,
    required this.usage,
  });
}

/// 一个周期内的账单汇总
class BillSummary {
  final BillPeriod period;
  final int requests;
  final TokenUsage usage;
  final List<BillModelUsage> models;

  const BillSummary({
    required this.period,
    required this.requests,
    required this.usage,
    required this.models,
  });
}

/// Token 用量增量账本 (参考 pi-bill 的 usage-ledger.json 设计)。
///
/// 每次 assistant 响应完成时记录一条，按 key 去重；按 天 -> 供应商 -> 模型
/// 三层聚合存储，支持今天 / 近 7 天 / 近 30 天 / 全部四种周期汇总。
class UsageLedgerService {
  static const int _version = 2;
  static const int defaultMaxRetainedKeys = 10000;

  UsageLedgerService({this.maxRetainedKeys = defaultMaxRetainedKeys});

  /// 内存与磁盘保留的明细去重键上限；超出后最旧条目折叠进 archivedDays，总量与账期汇总不丢。
  final int maxRetainedKeys;

  File? _ledgerFile;
  Future<void>? _pendingWrite;
  Timer? _debounceTimer;
  bool _dirty = false;

  static const Duration _persistDebounce = Duration(seconds: 2);

  /// 退出和测试时等待最新账本落盘；记账本身只更新内存，不阻塞 UI。
  Future<void> flush() async {
    if (_debounceTimer != null) {
      _debounceTimer!.cancel();
      _debounceTimer = null;
      if (_dirty) {
        _startPersistNow();
      }
    }
    while (_pendingWrite != null) {
      await _pendingWrite;
    }
  }

  /// 内存中的账本数据: {version, days, keys}
  /// 注意: 内层容器必须显式声明为 `Map<String, dynamic>`，否则字面量会被
  /// 推断为 `Map<dynamic, dynamic>`，导致 `_mapOf` 拿到拷贝孤儿、写入丢失。
  Map<String, dynamic> _data = {
    'version': _version,
    'days': <String, dynamic>{},
    'keys': <String, dynamic>{},
    'archivedDays': <String, dynamic>{},
  };

  bool get isInitialized => _ledgerFile != null;

  /// 初始化账本文件。[baseDir] 通常与会话日志目录一致。
  Future<void> init({String? baseDir}) async {
    String dirPath;
    if (baseDir != null) {
      dirPath = baseDir;
    } else {
      try {
        final docs = await getApplicationDocumentsDirectory();
        dirPath = p.join(docs.path, 'NovelAI_Sessions');
      } catch (_) {
        return;
      }
    }
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    final ledgerFile = File(p.join(dir.path, 'usage-ledger.json'));
    _ledgerFile = ledgerFile;
    _data = await Isolate.run(() => _readLedgerFromPath(ledgerFile.path));
  }

  /// 记录一次模型用量。key 重复时跳过 (去重)，返回是否真正写入。
  bool record({
    required String key,
    required String provider,
    required String model,
    required TokenUsage usage,
    DateTime? timestamp,
  }) {
    if (_ledgerFile == null) return false;
    if (usage.total <= 0) return false;

    final now = timestamp ?? DateTime.now();
    final day = _localDay(now);
    final keys = _mapOf(_data['keys']);
    if (keys.containsKey(key)) return false;

    keys[key] = {
      'key': key,
      'day': day,
      'provider': provider,
      'model': model,
      'usage': usage.toJson(),
    };

    final days = _mapOf(_data['days']);
    final dayUsage = _mapOf(days.putIfAbsent(day, () => <String, dynamic>{}));
    final providerUsage = _mapOf(
      dayUsage.putIfAbsent(provider, () => <String, dynamic>{}),
    );
    final modelUsage = _mapOf(
      providerUsage.putIfAbsent(model, () => <String, dynamic>{}),
    );
    final existing = TokenUsage.fromJson(modelUsage);
    final merged = existing.add(usage);
    providerUsage[model] = merged.toJson();

    final cap = maxRetainedKeys < 0 ? 0 : maxRetainedKeys;
    if (keys.length > cap) {
      final archivedDays = _mapOf(
        _data.putIfAbsent('archivedDays', () => <String, dynamic>{}),
      );
      while (keys.length > cap) {
        final oldestKey = keys.keys.first;
        final evicted = keys.remove(oldestKey);
        if (evicted is! Map) continue;
        final evDay = evicted['day'] as String? ?? '';
        final evProvider = evicted['provider'] as String? ?? 'unknown';
        final evModel = evicted['model'] as String? ?? 'unknown';
        final evUsage = TokenUsage.fromJson(evicted['usage']);

        final archDay = _mapOf(
          archivedDays.putIfAbsent(evDay, () => <String, dynamic>{}),
        );
        final archProvider = _mapOf(
          archDay.putIfAbsent(evProvider, () => <String, dynamic>{}),
        );
        final archModel = _mapOf(
          archProvider.putIfAbsent(evModel, () => <String, dynamic>{}),
        );
        final prevRequests = (archModel['requests'] as num?)?.toInt() ?? 0;
        final prevUsage = TokenUsage.fromJson(archModel);
        archProvider[evModel] = {
          ...prevUsage.add(evUsage).toJson(),
          'requests': prevRequests + 1,
        };
      }
    }

    _dirty = true;
    _schedulePersist();
    return true;
  }

  /// 按周期聚合账单
  BillSummary aggregate(BillPeriod period, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    final startDay = _periodStartDay(period, currentTime);

    var total = const TokenUsage();
    var requests = 0;
    final modelMap = <String, BillModelUsage>{};

    final archivedDays = _mapOf(_data['archivedDays']);
    for (final dayEntry in archivedDays.entries) {
      final day = dayEntry.key;
      if (startDay != null && day.compareTo(startDay) < 0) continue;
      final providers = _mapOf(dayEntry.value);
      for (final provEntry in providers.entries) {
        final provider = provEntry.key;
        final modelsMap = _mapOf(provEntry.value);
        for (final modelEntry in modelsMap.entries) {
          final leaf = _mapOf(modelEntry.value);
          final reqs = (leaf['requests'] as num?)?.toInt() ?? 0;
          if (reqs <= 0) continue;
          final usage = TokenUsage.fromJson(leaf);

          requests += reqs;
          total = total.add(usage);

          final name = '$provider/${modelEntry.key}';
          final existing = modelMap[name];
          modelMap[name] = BillModelUsage(
            name: name,
            requests: (existing?.requests ?? 0) + reqs,
            usage: (existing?.usage ?? const TokenUsage()).add(usage),
          );
        }
      }
    }

    final keys = _mapOf(_data['keys']);
    for (final record in keys.values) {
      if (record is! Map) continue;
      final day = record['day'] as String? ?? '';
      if (startDay != null && day.compareTo(startDay) < 0) continue;

      final provider = record['provider'] as String? ?? 'unknown';
      final model = record['model'] as String? ?? 'unknown';
      final usage = TokenUsage.fromJson(record['usage']);

      requests++;
      total = total.add(usage);

      final name = '$provider/$model';
      final existing = modelMap[name];
      modelMap[name] = BillModelUsage(
        name: name,
        requests: (existing?.requests ?? 0) + 1,
        usage: (existing?.usage ?? const TokenUsage()).add(usage),
      );
    }

    final models = modelMap.values.toList()
      ..sort((a, b) => b.usage.total.compareTo(a.usage.total));

    return BillSummary(
      period: period,
      requests: requests,
      usage: total,
      models: models,
    );
  }

  /// 按 `YYYY-MM` 月份分桶导出账本数据（供云同步极省行写分桶传输）
  Map<String, Map<String, dynamic>> exportMonthlyBuckets() {
    final buckets = <String, Map<String, dynamic>>{};
    Map<String, dynamic> bucketFor(String day) {
      final month = day.length >= 7 ? day.substring(0, 7) : 'unknown';
      return buckets.putIfAbsent(
        month,
        () => <String, dynamic>{
          'month': month,
          'keys': <String, dynamic>{},
          'archivedDays': <String, dynamic>{},
        },
      );
    }

    final keys = _mapOf(_data['keys']);
    for (final entry in keys.entries) {
      if (entry.value is! Map) continue;
      final rec = Map<String, dynamic>.from(entry.value as Map);
      final day = rec['day'] as String? ?? '';
      final bucket = bucketFor(day);
      (bucket['keys'] as Map<String, dynamic>)[entry.key] = rec;
    }

    final archivedDays = _mapOf(_data['archivedDays']);
    for (final dayEntry in archivedDays.entries) {
      if (dayEntry.value is! Map) continue;
      final bucket = bucketFor(dayEntry.key);
      (bucket['archivedDays'] as Map<String, dynamic>)[dayEntry.key] =
          jsonDecode(jsonEncode(dayEntry.value));
    }

    return buckets;
  }

  /// 将远端月度账单桶幂等合并进本地账本，并重算 days 聚合表；返回新增/变更条数
  Future<int> mergeMonthlyBuckets(
    Map<String, Map<String, dynamic>> remoteBuckets, {
    bool replaceAll = false,
  }) async {
    var changes = 0;
    if (replaceAll) {
      _data = {
        'version': _version,
        'days': <String, dynamic>{},
        'keys': <String, dynamic>{},
        'archivedDays': <String, dynamic>{},
      };
      changes++;
    }

    final localKeys = _mapOf(
      _data.putIfAbsent('keys', () => <String, dynamic>{}),
    );
    final localArchived = _mapOf(
      _data.putIfAbsent('archivedDays', () => <String, dynamic>{}),
    );

    for (final bucket in remoteBuckets.values) {
      final rKeys = _mapOf(bucket['keys']);
      for (final entry in rKeys.entries) {
        if (localKeys.containsKey(entry.key)) continue;
        if (entry.value is! Map) continue;
        localKeys[entry.key] = Map<String, dynamic>.from(entry.value as Map);
        changes++;
      }

      final rArch = _mapOf(bucket['archivedDays']);
      for (final dayEntry in rArch.entries) {
        final day = dayEntry.key;
        final rProviders = _mapOf(dayEntry.value);
        final lDay = _mapOf(
          localArchived.putIfAbsent(day, () => <String, dynamic>{}),
        );
        for (final provEntry in rProviders.entries) {
          final prov = provEntry.key;
          final rModels = _mapOf(provEntry.value);
          final lProv = _mapOf(
            lDay.putIfAbsent(prov, () => <String, dynamic>{}),
          );
          for (final modEntry in rModels.entries) {
            final mod = modEntry.key;
            final rLeaf = _mapOf(modEntry.value);
            final rReqs = (rLeaf['requests'] as num?)?.toInt() ?? 0;
            final rUsage = TokenUsage.fromJson(rLeaf);
            final lLeaf = lProv[mod];
            if (lLeaf is! Map) {
              lProv[mod] = {...rUsage.toJson(), 'requests': rReqs};
              changes++;
            } else {
              final lMap = Map<String, dynamic>.from(lLeaf);
              final lReqs = (lMap['requests'] as num?)?.toInt() ?? 0;
              final lUsage = TokenUsage.fromJson(lMap);
              // 归档数据无单条去重键，取较大值避免重复累加放大账单
              if (rReqs > lReqs || rUsage.total > lUsage.total) {
                lProv[mod] = {
                  ...rUsage.toJson(),
                  'requests': rReqs > lReqs ? rReqs : lReqs,
                };
                changes++;
              }
            }
          }
        }
      }
    }

    if (changes > 0) {
      _rebuildDaysSummary();
      _dirty = true;
      _schedulePersist();
      await flush();
    }
    return changes;
  }

  void _rebuildDaysSummary() {
    final days = <String, dynamic>{};
    final keys = _mapOf(_data['keys']);
    for (final record in keys.values) {
      if (record is! Map) continue;
      final day = record['day'] as String? ?? '';
      if (day.isEmpty) continue;
      final provider = record['provider'] as String? ?? 'unknown';
      final model = record['model'] as String? ?? 'unknown';
      final usage = TokenUsage.fromJson(record['usage']);
      final dayMap = _mapOf(days.putIfAbsent(day, () => <String, dynamic>{}));
      final provMap = _mapOf(
        dayMap.putIfAbsent(provider, () => <String, dynamic>{}),
      );
      final existing = TokenUsage.fromJson(_mapOf(provMap[model]));
      provMap[model] = existing.add(usage).toJson();
    }
    _data['days'] = days;
  }

  /// 格式化 token 数: 1.2K / 3.4M / 1.2B
  static String formatTokens(int value) {
    final absolute = value.abs();
    if (absolute >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(1)}B';
    }
    if (absolute >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (absolute >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  // ---------------------------------------------------------------------------
  // 内部实现
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _readLedgerFromPath(String filePath) {
    final file = File(filePath);
    if (!file.existsSync()) {
      return {
        'version': _version,
        'days': <String, dynamic>{},
        'keys': <String, dynamic>{},
        'archivedDays': <String, dynamic>{},
      };
    }
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        if ((decoded['version'] as num? ?? 1) < 2) {
          _migrateLegacyUsage(decoded);
        }
        return {
          'version': _version,
          'days': decoded['days'] ?? <String, dynamic>{},
          'keys': decoded['keys'] ?? <String, dynamic>{},
          'archivedDays': decoded['archivedDays'] ?? <String, dynamic>{},
        };
      }
    } catch (_) {}
    return {
      'version': _version,
      'days': <String, dynamic>{},
      'keys': <String, dynamic>{},
      'archivedDays': <String, dynamic>{},
    };
  }

  /// 本应用 v1 账本的 input 含缓存。只迁移内存，下一次正常记账才原子落盘。
  static void _migrateLegacyUsage(Map<String, dynamic> node) {
    for (final entry in node.entries.toList()) {
      final value = entry.value;
      if (value is! Map<String, dynamic>) continue;
      if (value.containsKey('input') && value.containsKey('cacheRead')) {
        node[entry.key] = TokenUsage.fromLegacyAppJson(value).toJson();
      } else {
        _migrateLegacyUsage(value);
      }
    }
  }

  void _schedulePersist() {
    if (_pendingWrite != null) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_persistDebounce, () {
      _debounceTimer = null;
      if (_dirty) _startPersistNow();
    });
  }

  void _startPersistNow() {
    _pendingWrite ??= _persist().whenComplete(() {
      _pendingWrite = null;
      if (_dirty) _schedulePersist();
    });
  }

  Future<void> _persist() async {
    final file = _ledgerFile;
    if (file == null) return;
    while (_dirty) {
      _dirty = false;
      try {
        // isolate 消息复制得到此时的快照，编码期间的新记录由下一次循环保存。
        final data = _data;
        final encoded = await Isolate.run(() => jsonEncode(data));
        await AtomicFileWriter.writeString(file, '$encoded\n');
      } catch (_) {
        // 落盘失败不影响主流程，内存数据仍可用于本会话统计。
      }
    }
  }

  Map<String, dynamic> _mapOf(dynamic value) =>
      value is Map<String, dynamic> ? value : <String, dynamic>{};

  String _localDay(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)}';
  }

  String? _periodStartDay(BillPeriod period, DateTime now) {
    switch (period) {
      case BillPeriod.all:
        return null;
      case BillPeriod.today:
        return _localDay(now);
      case BillPeriod.last7d:
        return _localDay(DateTime(now.year, now.month, now.day - 6));
      case BillPeriod.last30d:
        return _localDay(DateTime(now.year, now.month, now.day - 29));
    }
  }
}

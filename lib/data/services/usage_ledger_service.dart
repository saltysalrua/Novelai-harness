import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:novelai_harness/data/models/usage_ledger_models.dart';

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
    'imageKeys': <String, dynamic>{},
    'archivedImageDays': <String, dynamic>{},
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

  /// 记录一次生图次数 (与 LLM Token 账单独立统计)。key 重复时跳过 (去重)。
  bool recordImageGeneration({
    required String key,
    required String source,
    required String model,
    bool opusFree = false,
    int count = 1,
    DateTime? timestamp,
  }) {
    if (_ledgerFile == null) return false;
    if (count <= 0) return false;
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return false;

    final imageKeys = _mapOf(
      _data.putIfAbsent('imageKeys', () => <String, dynamic>{}),
    );
    if (imageKeys.containsKey(cleanKey)) return false;

    final now = timestamp ?? DateTime.now();
    final day = _localDay(now);
    final normalizedSource = source.trim().isEmpty
        ? ImageGenSource.novelai
        : source.trim();
    final normalizedModel = model.trim().isEmpty ? 'unknown' : model.trim();

    imageKeys[cleanKey] = {
      'key': cleanKey,
      'day': day,
      'source': normalizedSource,
      'model': normalizedModel,
      'count': count,
      'opusFree': opusFree,
    };

    final cap = maxRetainedKeys < 0 ? 0 : maxRetainedKeys;
    if (imageKeys.length > cap) {
      final archivedImageDays = _mapOf(
        _data.putIfAbsent('archivedImageDays', () => <String, dynamic>{}),
      );
      while (imageKeys.length > cap) {
        final oldestKey = imageKeys.keys.first;
        final evicted = imageKeys.remove(oldestKey);
        if (evicted is! Map) continue;
        final evDay = evicted['day'] as String? ?? '';
        final evSource = evicted['source'] as String? ?? ImageGenSource.novelai;
        final evModel = evicted['model'] as String? ?? 'unknown';
        final evCount = (evicted['count'] as num?)?.toInt() ?? 1;
        if (evCount <= 0) continue;
        final evOpusFree = evicted['opusFree'] as bool? ?? false;

        final archDay = _mapOf(
          archivedImageDays.putIfAbsent(evDay, () => <String, dynamic>{}),
        );
        final archSource = _mapOf(
          archDay.putIfAbsent(evSource, () => <String, dynamic>{}),
        );
        final archModel = _mapOf(
          archSource.putIfAbsent(evModel, () => <String, dynamic>{}),
        );
        final prevCount = (archModel['count'] as num?)?.toInt() ?? 0;
        final prevFree = (archModel['opusFree'] as num?)?.toInt() ?? 0;
        final prevPaid = (archModel['paid'] as num?)?.toInt() ?? 0;
        archSource[evModel] = {
          'count': prevCount + evCount,
          'opusFree': prevFree + (evOpusFree ? evCount : 0),
          'paid': prevPaid + (evOpusFree ? 0 : evCount),
        };
      }
    }

    _dirty = true;
    _schedulePersist();
    return true;
  }

  /// 按周期聚合生图次数统计
  BillImageSummary aggregateImages(BillPeriod period, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    final startDay = _periodStartDay(period, currentTime);

    var totalCount = 0;
    var opusFreeCount = 0;
    var paidCount = 0;
    final bySource = <String, int>{};
    final rowMap = <String, BillImageUsageRow>{};

    void accumulate(
      String source,
      String model,
      int count,
      int free,
      int paid,
    ) {
      if (count <= 0) return;
      totalCount += count;
      opusFreeCount += free;
      paidCount += paid;
      bySource[source] = (bySource[source] ?? 0) + count;
      final rowKey = '$source\u0000$model';
      final existing = rowMap[rowKey];
      rowMap[rowKey] = BillImageUsageRow(
        source: source,
        model: model,
        count: (existing?.count ?? 0) + count,
        opusFreeCount: (existing?.opusFreeCount ?? 0) + free,
        paidCount: (existing?.paidCount ?? 0) + paid,
      );
    }

    final archivedImageDays = _mapOf(_data['archivedImageDays']);
    for (final dayEntry in archivedImageDays.entries) {
      final day = dayEntry.key;
      if (startDay != null && day.compareTo(startDay) < 0) continue;
      final sources = _mapOf(dayEntry.value);
      for (final srcEntry in sources.entries) {
        final source = srcEntry.key;
        final modelsMap = _mapOf(srcEntry.value);
        for (final modelEntry in modelsMap.entries) {
          final leaf = _mapOf(modelEntry.value);
          final count = (leaf['count'] as num?)?.toInt() ?? 0;
          if (count <= 0) continue;
          final free = (leaf['opusFree'] as num?)?.toInt() ?? 0;
          final paid =
              (leaf['paid'] as num?)?.toInt() ?? (count - free).clamp(0, count);
          accumulate(source, modelEntry.key, count, free, paid);
        }
      }
    }

    final imageKeys = _mapOf(_data['imageKeys']);
    for (final record in imageKeys.values) {
      if (record is! Map) continue;
      final day = record['day'] as String? ?? '';
      if (startDay != null && day.compareTo(startDay) < 0) continue;
      final source = record['source'] as String? ?? ImageGenSource.novelai;
      final model = record['model'] as String? ?? 'unknown';
      final count = (record['count'] as num?)?.toInt() ?? 1;
      if (count <= 0) continue;
      final free = (record['opusFree'] as bool? ?? false) ? count : 0;
      final paid = count - free;
      accumulate(source, model, count, free, paid);
    }

    final rows = rowMap.values.toList()
      ..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        if (byCount != 0) return byCount;
        final bySrc = a.source.compareTo(b.source);
        if (bySrc != 0) return bySrc;
        return a.model.compareTo(b.model);
      });

    return BillImageSummary(
      period: period,
      totalCount: totalCount,
      opusFreeCount: opusFreeCount,
      paidCount: paidCount,
      bySource: bySource,
      rows: rows,
    );
  }

  /// 按 `YYYY-MM` 月份分桶导出账本数据（供云同步极省行写分桶传输）
  Map<String, Map<String, dynamic>> exportMonthlyBuckets() =>
      _exportMonthlyBucketsFromData(_data);

  static Object? _deepCopyJsonValue(Object? value) {
    if (value is Map<Object?, Object?>) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _deepCopyJsonValue(entry.value),
      };
    }
    if (value is List<Object?>) {
      return <Object?>[for (final item in value) _deepCopyJsonValue(item)];
    }
    return value;
  }

  static Map<String, dynamic> _deepCopyJsonMap(Map<Object?, Object?> map) =>
      <String, dynamic>{
        for (final entry in map.entries)
          entry.key.toString(): _deepCopyJsonValue(entry.value),
      };

  static Map<String, Map<String, dynamic>> _exportMonthlyBucketsFromData(
    Map<String, dynamic> sourceData,
  ) {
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

    final keys = _staticMapOf(sourceData['keys']);
    for (final entry in keys.entries) {
      if (entry.value is! Map<Object?, Object?>) continue;
      final rec = _deepCopyJsonMap(entry.value as Map<Object?, Object?>);
      final day = rec['day'] as String? ?? '';
      final bucket = bucketFor(day);
      (bucket['keys'] as Map<String, dynamic>)[entry.key] = rec;
    }

    final archivedDays = _staticMapOf(sourceData['archivedDays']);
    for (final dayEntry in archivedDays.entries) {
      if (dayEntry.value is! Map<Object?, Object?>) continue;
      final bucket = bucketFor(dayEntry.key);
      (bucket['archivedDays'] as Map<String, dynamic>)[dayEntry.key] =
          _deepCopyJsonMap(dayEntry.value as Map<Object?, Object?>);
    }

    final imageKeys = _staticMapOf(sourceData['imageKeys']);
    for (final entry in imageKeys.entries) {
      if (entry.value is! Map<Object?, Object?>) continue;
      final rec = _deepCopyJsonMap(entry.value as Map<Object?, Object?>);
      final day = rec['day'] as String? ?? '';
      final bucket = bucketFor(day);
      final target =
          bucket.putIfAbsent('imageKeys', () => <String, dynamic>{})
              as Map<String, dynamic>;
      target[entry.key] = rec;
    }

    final archivedImageDays = _staticMapOf(sourceData['archivedImageDays']);
    for (final dayEntry in archivedImageDays.entries) {
      if (dayEntry.value is! Map<Object?, Object?>) continue;
      final bucket = bucketFor(dayEntry.key);
      final target =
          bucket.putIfAbsent('archivedImageDays', () => <String, dynamic>{})
              as Map<String, dynamic>;
      target[dayEntry.key] = _deepCopyJsonMap(
        dayEntry.value as Map<Object?, Object?>,
      );
    }

    return buckets;
  }

  static ({Map<String, Map<String, dynamic>> buckets, int changes})
  _previewMergeMonthlyBucketsStatic(
    ({
      Map<String, dynamic> sourceData,
      Map<String, Map<String, dynamic>> remoteBuckets,
      bool replaceAll,
    })
    args,
  ) {
    final copy = args.replaceAll
        ? <String, dynamic>{}
        : _deepCopyJsonMap(args.sourceData);
    final changes = _mergeMonthlyBucketsIntoDataStatic(
      copy,
      args.remoteBuckets,
      replaceAll: args.replaceAll,
    );
    return (buckets: _exportMonthlyBucketsFromData(copy), changes: changes);
  }

  /// 在内存中预演远端月度账单桶合并结果（不修改本机账本状态且不写盘，供云同步阶段一安全构造推送载荷）
  ({Map<String, Map<String, dynamic>> buckets, int changes})
  previewMergeMonthlyBuckets(
    Map<String, Map<String, dynamic>> remoteBuckets, {
    bool replaceAll = false,
  }) => _previewMergeMonthlyBucketsStatic((
    sourceData: _data,
    remoteBuckets: remoteBuckets,
    replaceAll: replaceAll,
  ));

  /// 按阈值决定同步或在后台 Isolate 预演远端月度账单桶合并，避免大账本阻塞 UI 线程
  Future<({Map<String, Map<String, dynamic>> buckets, int changes})>
  previewMergeMonthlyBucketsAsync(
    Map<String, Map<String, dynamic>> remoteBuckets, {
    bool replaceAll = false,
    int thresholdBytes = kIsolateJsonThresholdBytes,
  }) {
    final shouldIsolate =
        thresholdBytes <= 0 ||
        (!replaceAll &&
            estimateJsonEncodedSize(_data, limit: thresholdBytes) >=
                thresholdBytes) ||
        estimateJsonEncodedSize(remoteBuckets, limit: thresholdBytes) >=
            thresholdBytes;
    if (!shouldIsolate) {
      return Future.value(
        previewMergeMonthlyBuckets(remoteBuckets, replaceAll: replaceAll),
      );
    }
    return runIsolated(_previewMergeMonthlyBucketsStatic, (
      sourceData: _data,
      remoteBuckets: remoteBuckets,
      replaceAll: replaceAll,
    ));
  }

  /// 将远端月度账单桶幂等合并进本地账本，并重算 days 聚合表；返回新增/变更条数
  Future<int> mergeMonthlyBuckets(
    Map<String, Map<String, dynamic>> remoteBuckets, {
    bool replaceAll = false,
  }) async {
    final changes = _mergeMonthlyBucketsIntoDataStatic(
      _data,
      remoteBuckets,
      replaceAll: replaceAll,
    );
    if (changes > 0) {
      _rebuildDaysSummary();
      _dirty = true;
      _schedulePersist();
      await flush();
    }
    return changes;
  }

  static Map<String, dynamic> _staticMapOf(Object? raw) =>
      raw is Map<String, dynamic>
      ? raw
      : (raw is Map<Object?, Object?>
            ? Map<String, dynamic>.from(raw)
            : <String, dynamic>{});

  static int _mergeMonthlyBucketsIntoDataStatic(
    Map<String, dynamic> targetData,
    Map<String, Map<String, dynamic>> remoteBuckets, {
    required bool replaceAll,
  }) {
    var changes = 0;
    if (replaceAll) {
      targetData
        ..clear()
        ..addAll({
          'version': _version,
          'days': <String, dynamic>{},
          'keys': <String, dynamic>{},
          'archivedDays': <String, dynamic>{},
          'imageKeys': <String, dynamic>{},
          'archivedImageDays': <String, dynamic>{},
        });
      changes++;
    }

    final localKeys = _staticMapOf(
      targetData.putIfAbsent('keys', () => <String, dynamic>{}),
    );
    final localArchived = _staticMapOf(
      targetData.putIfAbsent('archivedDays', () => <String, dynamic>{}),
    );
    final localImageKeys = _staticMapOf(
      targetData.putIfAbsent('imageKeys', () => <String, dynamic>{}),
    );
    final localArchivedImages = _staticMapOf(
      targetData.putIfAbsent('archivedImageDays', () => <String, dynamic>{}),
    );

    for (final bucket in remoteBuckets.values) {
      final rKeys = _staticMapOf(bucket['keys']);
      for (final entry in rKeys.entries) {
        if (localKeys.containsKey(entry.key)) continue;
        if (entry.value is! Map<Object?, Object?>) continue;
        localKeys[entry.key] = _deepCopyJsonMap(
          entry.value as Map<Object?, Object?>,
        );
        changes++;
      }

      final rArch = _staticMapOf(bucket['archivedDays']);
      for (final dayEntry in rArch.entries) {
        final day = dayEntry.key;
        final rProviders = _staticMapOf(dayEntry.value);
        final lDay = _staticMapOf(
          localArchived.putIfAbsent(day, () => <String, dynamic>{}),
        );
        for (final provEntry in rProviders.entries) {
          final prov = provEntry.key;
          final rModels = _staticMapOf(provEntry.value);
          final lProv = _staticMapOf(
            lDay.putIfAbsent(prov, () => <String, dynamic>{}),
          );
          for (final modEntry in rModels.entries) {
            final mod = modEntry.key;
            final rLeaf = _staticMapOf(modEntry.value);
            final rReqs = (rLeaf['requests'] as num?)?.toInt() ?? 0;
            final rUsage = TokenUsage.fromJson(rLeaf);
            final lLeaf = lProv[mod];
            if (lLeaf is! Map<Object?, Object?>) {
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

      final rImageKeys = _staticMapOf(bucket['imageKeys']);
      for (final entry in rImageKeys.entries) {
        if (localImageKeys.containsKey(entry.key)) continue;
        if (entry.value is! Map<Object?, Object?>) continue;
        localImageKeys[entry.key] = _deepCopyJsonMap(
          entry.value as Map<Object?, Object?>,
        );
        changes++;
      }

      final rArchImages = _staticMapOf(bucket['archivedImageDays']);
      for (final dayEntry in rArchImages.entries) {
        final day = dayEntry.key;
        final rSources = _staticMapOf(dayEntry.value);
        final lDay = _staticMapOf(
          localArchivedImages.putIfAbsent(day, () => <String, dynamic>{}),
        );
        for (final srcEntry in rSources.entries) {
          final src = srcEntry.key;
          final rModels = _staticMapOf(srcEntry.value);
          final lSrc = _staticMapOf(
            lDay.putIfAbsent(src, () => <String, dynamic>{}),
          );
          for (final modEntry in rModels.entries) {
            final mod = modEntry.key;
            final rLeaf = _staticMapOf(modEntry.value);
            final rCount = (rLeaf['count'] as num?)?.toInt() ?? 0;
            final rFree = (rLeaf['opusFree'] as num?)?.toInt() ?? 0;
            final rPaid =
                (rLeaf['paid'] as num?)?.toInt() ??
                (rCount - rFree).clamp(0, rCount);
            final lLeaf = lSrc[mod];
            if (lLeaf is! Map<Object?, Object?>) {
              lSrc[mod] = {'count': rCount, 'opusFree': rFree, 'paid': rPaid};
              changes++;
            } else {
              final lMap = Map<String, dynamic>.from(lLeaf);
              final lCount = (lMap['count'] as num?)?.toInt() ?? 0;
              final lFree = (lMap['opusFree'] as num?)?.toInt() ?? 0;
              final lPaid = (lMap['paid'] as num?)?.toInt() ?? 0;
              if (rCount > lCount) {
                lSrc[mod] = {
                  'count': rCount,
                  'opusFree': rFree > lFree ? rFree : lFree,
                  'paid': rPaid > lPaid ? rPaid : lPaid,
                };
                changes++;
              }
            }
          }
        }
      }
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
  static String formatTokens(int value) => formatTokenCount(value);

  /// 格式化美元金额 (极小金额保留 4 位，<$1 保留 3 位，>=$1 保留 2 位)
  static String formatUsd(double amount) => formatUsdAmount(amount);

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
        'imageKeys': <String, dynamic>{},
        'archivedImageDays': <String, dynamic>{},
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
          'imageKeys': decoded['imageKeys'] ?? <String, dynamic>{},
          'archivedImageDays':
              decoded['archivedImageDays'] ?? <String, dynamic>{},
        };
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'UsageLedgerService',
        operation: 'readLedgerFromDisk',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return {
      'version': _version,
      'days': <String, dynamic>{},
      'keys': <String, dynamic>{},
      'archivedDays': <String, dynamic>{},
      'imageKeys': <String, dynamic>{},
      'archivedImageDays': <String, dynamic>{},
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
      } catch (error, stackTrace) {
        // 落盘失败不影响主流程，内存数据仍可用于本会话统计。
        DiagnosticLogger.logError(
          scope: 'UsageLedgerService',
          operation: 'persist',
          error: error,
          stackTrace: stackTrace,
        );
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

import 'dart:async';
import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../models/nai_special_tags.dart';
import '../models/tag_models.dart';
import 'isolated_compute.dart';
import 'prompt_library_service.dart';
import 'tag_dictionary_update_service.dart';

part 'tag_dictionary_worker.dart';

/// Danbooru 本地离线标签词典服务 (单例模式)
class TagDictionaryService {
  static final TagDictionaryService instance = TagDictionaryService._();

  TagDictionaryService._() {
    // 官方专属词条先入反查表，词库加载/热替换后再覆盖一次
    _seedSpecialLookups();
  }

  /// 后台检索 Isolate 开关：
  /// 生产环境默认开启 (32 万条扫描不占 UI 主线程)；
  /// widget 测试的 FakeAsync 环境无法处理真实 Isolate 回投，
  /// 相关测试在 setUp 中置 false 退回主线程同步扫描。
  static bool backgroundSearchEnabled = true;

  List<_DictEntry>? _entries;
  bool _loaded = false;
  bool _loadedFromInstalled = false;
  int _entryCount = 0;
  int _revision = 0;
  Future<void> _replaceQueue = Future.value();

  @visibleForTesting
  int get retainedMainEntryCount => _entries?.length ?? 0;

  /// 是否已直接加载磁盘中已安装的在线更新词库 (用于跳过启动阶段二次重复解析)
  bool get loadedFromInstalled => _loadedFromInstalled;

  Map<String, String> _tagToZh = {};
  Map<String, DanbooruTagCategory> _tagToCat = {};

  // ---- 后台检索 worker isolate 状态 ----
  ReceivePort? _workerPort;
  ReceivePort? _workerErrorPort;
  Completer<void>? _workerReady;
  SendPort? _workerCommandPort;
  Isolate? _workerIsolate;
  Future<void>? _workerBoot;
  bool _workerBroken = false;
  final Map<int, Completer<List<TagSuggestion>>> _pendingSearches = {};
  final Map<int, Completer<_DictLoadedReply>> _pendingLoads = {};
  final Map<int, Completer<List<_DictEntry>>> _pendingDumps = {};
  int _searchSeq = 0;

  Future<void>? _loadingFuture;
  bool get isLoaded => _loaded;
  int get count => _entryCount;
  int get revision => _revision;

  // 查询结果缓存 (超过容量上限整表清空，防止长会话无界增长)
  static const int _cacheCapacity = 500;
  final Map<String, List<TagSuggestion>> _queryCache = {};

  /// 预热并异步加载词库 (优先直接读取已安装在线词库，否则解压加载内置 gz 资产)
  Future<void> ensureLoaded({String? rawTsvContent}) async {
    if (_loaded) return;
    return _loadingFuture ??= _load(rawTsvContent);
  }

  /// 清空查询结果缓存 (词库内容变更后调用，防止陈旧建议残留)
  void clearQueryCache() => _queryCache.clear();

  /// 用外部下载的新词库内容整体热替换当前词库 (在线更新完成后调用)
  Future<void> replaceWithContent(
    String rawTsv, {
    bool fromInstalled = false,
  }) {
    final task = _replaceQueue.catchError((Object _) {}).then((_) async {
      await _loadingFuture;
      await _workerBoot;
      await _applyDictSource(
        _DictSource.tsv(rawTsv),
        fromInstalled: fromInstalled,
      );
    });
    _replaceQueue = task;
    return task;
  }

  Future<_DictSource?> _resolveDefaultSource() async {
    final installed =
        await TagDictionaryUpdateService.instance.readInstalledTsvIfPresent();
    if (installed != null) {
      _loadedFromInstalled = true;
      return _DictSource.tsv(installed);
    }
    _loadedFromInstalled = false;
    final data = await rootBundle.load('assets/danbooru.tsv.gz');
    final compressed = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    return _DictSource.gzip(IsolateBytes(compressed));
  }

  Future<void> _load(String? rawContent) async {
    try {
      late final _DictSource source;
      var fromInstalled = false;
      if (rawContent != null) {
        source = _DictSource.tsv(rawContent);
      } else {
        final resolved = await _resolveDefaultSource();
        if (resolved == null) {
          _entries = [];
          _loaded = true;
          return;
        }
        source = resolved;
        fromInstalled = _loadedFromInstalled;
      }
      await _applyDictSource(source, fromInstalled: fromInstalled);
    } catch (e) {
      debugPrint('[TagDictionaryService] 词库加载失败或资产未找到: $e');
      _entries = [];
      _loaded = true;
      _loadedFromInstalled = false;
    }
  }

  Future<void> _applyDictSource(
    _DictSource source, {
    required bool fromInstalled,
  }) async {
    if (await _ensureSearchWorker()) {
      final command = _workerCommandPort;
      if (command != null) {
        final loadId = ++_searchSeq;
        final completer = Completer<_DictLoadedReply>();
        _pendingLoads[loadId] = completer;
        command.send(_SearchLoadSource(loadId, source));
        try {
          final reply = await completer.future.timeout(
            const Duration(seconds: 30),
          );
          _applyLookupMaps(reply.tagToZh, reply.tagToCat);
          _entries = null;
          _entryCount = reply.entryCount;
          _loadedFromInstalled = fromInstalled;
          _loaded = true;
          _revision++;
          _queryCache.clear();
          return;
        } catch (e) {
          _pendingLoads.remove(loadId);
          debugPrint('[TagDictionaryService] worker 加载失败，回退主线程解析: $e');
          _failSearchWorker();
        }
      }
    }

    // worker 禁用 (FakeAsync 测试) 或不可用时的兼容路径
    final List<_DictEntry> parsed;
    if (!backgroundSearchEnabled &&
        source.tsv != null &&
        source.tsv!.length < 65536) {
      parsed = source.parse();
    } else {
      parsed = await runIsolated(_parseDictSourceTask, source);
    }
    _entries = parsed;
    _entryCount = parsed.length;
    _loadedFromInstalled = fromInstalled;
    _loaded = true;
    _revision++;
    _queryCache.clear();
    _rebuildLookupMaps(parsed);
  }

  void _applyLookupMaps(
    Map<String, String> tagToZh,
    Map<String, DanbooruTagCategory> tagToCat,
  ) {
    // 直接接管 worker 回传的反查表引用，避免在主线程把 32 万条键值对再逐项 rehash 拷贝一遍。
    _tagToZh = tagToZh;
    _tagToCat = tagToCat;
    // NovelAI 官方专属词条覆盖同名 Danbooru 释义 (携带官方语义与模型可用范围)
    _seedSpecialLookups();
  }

  void _rebuildLookupMaps(List<_DictEntry> parsed) {
    final maps = _buildLookupMaps(parsed);
    _applyLookupMaps(maps.tagToZh, maps.tagToCat);
  }

  /// 将官方专属标签写入反查表 (提示词高亮的中文释义与分类着色)
  void _seedSpecialLookups() {
    for (final t in kNaiSpecialTags) {
      final key = t.tag.toLowerCase();
      _tagToZh[key] = t.displayZh;
      _tagToCat[key] = t.category;
    }
  }

  /// 快速查询标签中文释义
  String? translationOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    // 年代标签 (year XXXX) 为动态词条，不入反查表
    return _tagToZh[key] ?? naiYearTagTranslation(key);
  }

  /// 快速查询标签分类
  DanbooruTagCategory? categoryOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    final hit = _tagToCat[key];
    if (hit != null) return hit;
    return parseNaiYearTag(key) == null ? null : DanbooruTagCategory.meta;
  }

  // ==================== 后台检索 worker 管理 ====================

  /// 确保后台检索 worker 已就绪 (幂等；不可用时返回 false)
  Future<bool> _ensureSearchWorker() async {
    if (!backgroundSearchEnabled || _workerBroken) return false;
    if (_workerCommandPort == null) {
      final boot = _workerBoot ??= _bootSearchWorker();
      await boot;
      _workerBoot = null;
    }
    final command = _workerCommandPort;
    if (command == null || _workerBroken) return false;

    // 若此前已在禁用后台检索状态下在主线程加载过词条，切换开启时同步迁移到 worker
    final mainEntries = _entries;
    if (mainEntries != null) {
      if (mainEntries.isNotEmpty) {
        command.send(_SearchSetEntries(mainEntries));
      }
      _entries = null;
    }
    return true;
  }

  /// 启动常驻检索 isolate 并等待指令端口就绪 (不拷贝全表，毫秒级就绪)
  Future<void> _bootSearchWorker() async {
    final port = ReceivePort();
    final errorPort = ReceivePort();
    final ready = Completer<void>();
    _workerReady = ready;
    _workerErrorPort = errorPort;

    Isolate? spawned;
    try {
      spawned = await Isolate.spawn(
        _searchIsolateMain,
        port.sendPort,
        onError: errorPort.sendPort,
      );
    } catch (e) {
      debugPrint('[TagDictionaryService] 检索 isolate 启动失败，回退主线程: $e');
      _workerBroken = true;
      port.close();
      errorPort.close();
      return;
    }

    _workerIsolate = spawned;
    _workerPort = port;
    port.listen(_onWorkerMessage);
    errorPort.listen((_) => _failSearchWorker());

    // 就绪等待保险丝：超时则永久回退主线程 (正常情况下毫秒级就绪)
    try {
      await ready.future.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      debugPrint('[TagDictionaryService] 检索 isolate 就绪超时，回退主线程');
      _failSearchWorker();
    }
  }

  void _onWorkerMessage(Object? message) {
    if (message is SendPort) {
      _workerCommandPort = message;
      final ready = _workerReady;
      if (ready != null && !ready.isCompleted) ready.complete();
    } else if (message is _SearchReply) {
      final completer = _pendingSearches.remove(message.id);
      if (completer != null && !completer.isCompleted) {
        completer.complete(message.results);
      }
    } else if (message is _DictLoadedReply) {
      final completer = _pendingLoads.remove(message.id);
      if (completer != null && !completer.isCompleted) {
        completer.complete(message);
      }
    } else if (message is _DictLoadError) {
      final completer = _pendingLoads.remove(message.id);
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError(message.error));
      }
    } else if (message is _SearchEntriesReply) {
      final completer = _pendingDumps.remove(message.id);
      if (completer != null && !completer.isCompleted) {
        completer.complete(message.entries);
      }
    }
  }

  /// 应用退出前主动销毁常驻检索 Isolate，避免 Dart VM 关闭时等待后台 Isolate 收尾。
  void disposeWorker() {
    _workerCommandPort = null;
    _workerPort?.close();
    _workerPort = null;
    _workerErrorPort?.close();
    _workerErrorPort = null;
    _workerIsolate?.kill(priority: Isolate.immediate);
    _workerIsolate = null;
    _workerBoot = null;
    _workerReady = null;
  }

  /// worker 损坏：后续按需走孤立解析兜底，唤醒所有挂起请求
  void _failSearchWorker() {
    if (_workerBroken) return;
    _workerBroken = true;
    _workerCommandPort = null;
    _workerPort?.close();
    _workerPort = null;
    _workerErrorPort?.close();
    _workerErrorPort = null;
    _workerIsolate?.kill(priority: Isolate.immediate);
    _workerIsolate = null;
    final pendingSearches = List.of(_pendingSearches.values);
    _pendingSearches.clear();
    for (final c in pendingSearches) {
      if (!c.isCompleted) c.completeError(StateError('检索 isolate 不可用'));
    }
    final pendingLoads = List.of(_pendingLoads.values);
    _pendingLoads.clear();
    for (final c in pendingLoads) {
      if (!c.isCompleted) c.completeError(StateError('检索 isolate 不可用'));
    }
    final pendingDumps = List.of(_pendingDumps.values);
    _pendingDumps.clear();
    for (final c in pendingDumps) {
      if (!c.isCompleted) c.completeError(StateError('检索 isolate 不可用'));
    }
  }

  /// 经后台 worker 检索：返回 null 表示不可用/超时，调用方走兜底路径
  Future<List<TagSuggestion>?> _searchViaWorker(
    String rawQ,
    DanbooruTagCategory? category,
    int limit,
  ) async {
    if (!backgroundSearchEnabled || _workerBroken) return null;
    try {
      if (!await _ensureSearchWorker()) return null;
      final command = _workerCommandPort;
      if (command == null) return null;

      final id = ++_searchSeq;
      final completer = Completer<List<TagSuggestion>>();
      _pendingSearches[id] = completer;
      command.send(_SearchQuery(id, rawQ, category, limit));
      try {
        return await completer.future.timeout(const Duration(seconds: 3));
      } finally {
        // 超时/异常路径的挂起请求清理 (正常回投路径已在端口监听里移除)
        _pendingSearches.remove(id);
      }
    } catch (_) {
      return null;
    }
  }

  Future<List<TagSuggestion>> _fallbackSearch(
    String rawQ,
    DanbooruTagCategory? category,
    int limit,
  ) async {
    final entries = _entries;
    if (entries != null) {
      return _scanEntries(entries, rawQ, category: category, limit: limit);
    }

    // 测试切关 backgroundSearchEnabled 时主线程无全表，从存活 worker 临时导出并主线程扫描
    final command = _workerCommandPort;
    if (!_workerBroken && command != null) {
      final dumpId = ++_searchSeq;
      final completer = Completer<List<_DictEntry>>();
      _pendingDumps[dumpId] = completer;
      command.send(_SearchDumpEntries(dumpId));
      try {
        final exported = await completer.future.timeout(
          const Duration(seconds: 5),
        );
        return _scanEntries(exported, rawQ, category: category, limit: limit);
      } catch (_) {
        _pendingDumps.remove(dumpId);
      }
    }

    // 生产 worker 崩溃兜底：按需在独立 isolate 重新读取压缩资产或已安装词库扫描，主线程不滞留原始文本
    final source = await _resolveDefaultSource();
    if (source == null) {
      return _scanEntries(const [], rawQ, category: category, limit: limit);
    }
    return runIsolated(_fallbackSearchSourceTask, (
      source: source,
      query: rawQ,
      category: category,
      limit: limit,
    ));
  }

  /// 智能多模态标签搜索
  Future<List<TagSuggestion>> search(
    String query, {
    int limit = 10,
    DanbooruTagCategory? category,
    bool includePromptCombos = true,
  }) async {
    final rawQ = query.trim().toLowerCase();
    if (rawQ.isEmpty) return const [];

    // 1. 若无特定 Danbooru 分类过滤，检索词库中的所有自定义词组合
    final comboMatches = (category == null && includePromptCombos)
        ? PromptLibraryService.instance.searchAsSuggestions(query, limit: 5)
        : const <TagSuggestion>[];

    // 2. 年代标签 (year XXXX) 动态合成：官方任意年份可用，词典无法穷举
    final yearMatches = _yearTagMatches(rawQ, limit, category: category);

    await ensureLoaded();
    final revision = _revision;
    if (_entryCount == 0) {
      // 词库缺失/为空时仍扫描官方专属清单 (传空词条表即可命中专属词)
      final specialMatches = _scanEntries(
        const [],
        rawQ,
        category: category,
        limit: limit,
      );
      final fallback = _dedupeSuggestions([
        ...comboMatches,
        ...yearMatches,
        ...specialMatches,
      ])..sort((a, b) => b.score.compareTo(a.score));
      return fallback.take(limit).toList();
    }

    final cacheKey =
        '$rawQ|${category?.code ?? -1}|$limit|$includePromptCombos';
    final hit = _queryCache[cacheKey];
    if (hit != null) return hit;

    // 3. 32 万词条线性扫描优先在后台 isolate 执行 (不占 UI 主线程)；
    //    worker 不可用时主线程同步兑底 (行为与旧实现完全一致)
    final workerMatches = await _searchViaWorker(rawQ, category, limit);
    final dictMatches =
        workerMatches ?? await _fallbackSearch(rawQ, category, limit);
    if (revision != _revision) {
      return search(
        query,
        limit: limit,
        category: category,
        includePromptCombos: includePromptCombos,
      );
    }

    // 所有条目 (词组合 + 年代合成 + Danbooru 词典 + 官方专属词) 参与公平打分排序
    final matches = _dedupeSuggestions([
      ...comboMatches,
      ...yearMatches,
      ...dictMatches,
    ]);
    matches.sort((a, b) => b.score.compareTo(a.score));
    final results = matches.take(limit).toList();

    // 存入 LRU 缓存
    if (_queryCache.length >= _cacheCapacity) {
      _queryCache.clear();
    }
    _queryCache[cacheKey] = results;

    return results;
  }
}

List<TagSuggestion> _fallbackSearchSourceTask(
  ({
    _DictSource source,
    String query,
    DanbooruTagCategory? category,
    int limit,
  })
  task,
) => _scanEntries(
  task.source.parse(),
  task.query,
  category: task.category,
  limit: task.limit,
);

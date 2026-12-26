import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/danbooru_vector/nhvec_codec.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/top_k_min_heap.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';
import 'package:path/path.dart' as p;

/// 常驻 Danbooru 量化向量扫描 Worker Isolate 封装
class DanbooruVectorWorker {
  DanbooruVectorWorker._(this._rpc);

  final IsolateRpcWorker _rpc;

  bool get isClosed => _rpc.isClosed;

  static Future<DanbooruVectorWorker> spawn({
    void Function()? onUnexpectedExit,
  }) async {
    final rpc = await IsolateRpcWorker.spawn<void>(
      entryPoint: danbooruVectorWorkerMain,
      args: null,
      debugName: 'DanbooruVectorWorker',
      onUnexpectedExit: onUnexpectedExit,
    );
    return DanbooruVectorWorker._(rpc);
  }

  Future<DanbooruVectorIndexInfo> loadFromFile(String path) {
    return _rpc.call<DanbooruVectorIndexInfo>(<String, Object?>{
      'op': 'loadFile',
      'path': path,
    });
  }

  Future<DanbooruVectorIndexInfo> loadFromBytes(Uint8List bytes) {
    return _rpc.call<DanbooruVectorIndexInfo>(<String, Object?>{
      'op': 'loadBytes',
      'bytes': TransferableTypedData.fromList([bytes]),
    });
  }

  Future<DanbooruVectorIndexInfo> installFromFile({
    required String sourcePath,
    required String targetPath,
  }) {
    return _rpc.call<DanbooruVectorIndexInfo>(<String, Object?>{
      'op': 'installFile',
      'sourcePath': sourcePath,
      'targetPath': targetPath,
    });
  }

  Future<List<List<DanbooruWorkerScanHit>>> scan({
    required List<Float32List> queryVecs,
    required int catBitmask,
    required List<int>? extraCatCodes,
    required int topK,
  }) async {
    final res = await _rpc.call<List<Object?>>(<String, Object?>{
      'op': 'scan',
      'queryVecs': queryVecs,
      'catBitmask': catBitmask,
      'extraCatCodes': extraCatCodes,
      'topK': topK,
    });
    return res
        .map((seg) => (seg as List<Object?>).cast<DanbooruWorkerScanHit>())
        .toList(growable: false);
  }

  Future<void> shutdown() => _rpc.shutdown();
}

void danbooruVectorWorkerMain(IsolateRpcInit<void> init) {
  LoadedDanbooruIndex? loaded;

  IsolateRpcWorker.runWorkerLoop<void>(
    init: init,
    onShutdown: () => loaded = null,
    onRequest: (op, req) {
      switch (op) {
        case 'loadFile':
          final path = req['path'] as String;
          final raw = File(path).readAsBytesSync();
          loaded = NhvecCodec.decode(raw, fileSizeBytes: raw.length);
          return loaded!.info;
        case 'loadBytes':
          final ttd = req['bytes'] as TransferableTypedData;
          final raw = ttd.materialize().asUint8List();
          loaded = NhvecCodec.decode(raw, fileSizeBytes: raw.length);
          return loaded!.info;
        case 'installFile':
          final decoded = _installIndexFileSync(
            sourcePath: req['sourcePath'] as String,
            targetPath: req['targetPath'] as String,
          );
          loaded = decoded;
          return decoded.info;
        case 'scan':
          final index = loaded;
          if (index == null) {
            throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
          }
          return _runWorkerScan(index, req);
        default:
          throw ArgumentError('Unknown op: $op');
      }
    },
  );
}

LoadedDanbooruIndex _installIndexFileSync({
  required String sourcePath,
  required String targetPath,
}) {
  final raw = File(sourcePath).readAsBytesSync();
  final plain = NhvecCodec.maybeGunzip(raw);
  final decoded = NhvecCodec.decode(plain, fileSizeBytes: plain.length);
  final targetDir = Directory(p.dirname(targetPath));
  if (!targetDir.existsSync()) {
    targetDir.createSync(recursive: true);
  }
  final tmpPath =
      '$targetPath.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp';
  final tmpFile = File(tmpPath);
  try {
    tmpFile.writeAsBytesSync(plain, flush: true);
    tmpFile.renameSync(targetPath);
  } catch (_) {
    try {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
    } catch (cleanupError, cleanupStack) {
      DiagnosticLogger.logError(
        scope: 'DanbooruVectorWorker',
        operation: 'cleanup temp index file',
        error: cleanupError,
        stackTrace: cleanupStack,
      );
    }
    rethrow;
  }
  return decoded;
}

List<List<DanbooruWorkerScanHit>> _runWorkerScan(
  LoadedDanbooruIndex index,
  Map<Object?, Object?> req,
) {
  final queryVecs = (req['queryVecs'] as List<Object?>).cast<Float32List>();
  final catBitmask = req['catBitmask'] as int;
  final extraRaw = req['extraCatCodes'] as List<Object?>?;
  final extraSet = extraRaw == null
      ? null
      : <int>{for (final v in extraRaw) v as int};
  final topK = req['topK'] as int;

  final results = <List<DanbooruWorkerScanHit>>[];
  for (final qVec in queryVecs) {
    final top = scanDanbooruIndexTopK(
      index,
      qVec,
      catBitmask: catBitmask,
      extraCatCodes: extraSet,
      topK: topK,
    );
    results.add([
      for (final c in top)
        DanbooruWorkerScanHit(
          index: c.index,
          rawSim: c.rawSim,
          finalScore: c.finalScore,
          tag: index.tags[c.index],
          zhName: index.zhNames[c.index],
          category: index.categories[c.index],
          count: index.counts[c.index],
        ),
    ]);
  }
  return results;
}

/// 高速本地向量扫描 + 最小堆 Top-K（支持 Int8 / Int4 / Binary 三格式）
List<DanbooruScanCandidate> scanDanbooruIndexTopK(
  LoadedDanbooruIndex index,
  Float32List queryVec, {
  required int catBitmask,
  Set<int>? extraCatCodes,
  required int topK,
}) {
  final n = index.info.count;
  final dim = index.info.dimensions;
  final quant = index.info.quantization;
  final rowBytes = index.rowBytes;
  final vecBytes = index.vectorBytes;
  final int8View = index.int8View;
  final scales = index.scales;
  final cats = index.categories;
  final popBoosts = index.popBoosts;

  final queryBinary = quant == VectorQuantizationType.binary
      ? VectorQuantizer.quantizeBinary(queryVec)
      : null;

  // 维护容量为 topK 的小顶堆
  final heap = TopKMinHeap<DanbooruScanCandidate>(
    capacity: topK,
    scoreOf: (c) => c.finalScore,
  );
  for (var i = 0; i < n; i++) {
    final cat = cats[i];
    if (cat < 31) {
      if ((catBitmask & (1 << cat)) == 0) continue;
    } else if (extraCatCodes == null || !extraCatCodes.contains(cat)) {
      continue;
    }

    final double rawSim;
    switch (quant) {
      case VectorQuantizationType.int8:
        final offset = i * rowBytes;
        rawSim = VectorQuantizer.dotFloat32Int8(
          queryVec,
          int8View!,
          scales![i],
          offset: offset,
        );
      case VectorQuantizationType.int4:
        final offset = i * rowBytes;
        rawSim = VectorQuantizer.dotFloat32Int4(
          queryVec,
          vecBytes,
          dim,
          scales![i],
          offset: offset,
        );
      case VectorQuantizationType.binary:
        final offset = i * rowBytes;
        rawSim = VectorQuantizer.hammingSimilarityBinary(
          queryBinary!,
          vecBytes,
          dim,
          bOffset: offset,
        );
    }

    // 轻微热度加权（已于解码阶段预计算 log 压缩），避免生僻低频词盖过常见标准标签
    final score = rawSim + popBoosts[i];

    if (heap.accepts(score)) {
      heap.add(DanbooruScanCandidate(i, rawSim, score));
    }
  }

  return heap.toSortedDescending();
}

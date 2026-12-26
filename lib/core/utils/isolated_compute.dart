import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Base64 后台 Isolate 编码字节阈值 (低于此值直接在当前线程同步编码，避免小消息 isolate 调度开销)
const int kIsolateBase64ThresholdBytes = 64 * 1024;

/// JSON 后台 Isolate 序列化/反序列化估算字节阈值 (纯文本短消息同步处理，含大图/多模态数据时切到后台线程)
const int kIsolateJsonThresholdBytes = 64 * 1024;

/// SHA-256 后台 Isolate 计算字节阈值 (小缓冲同步哈希，大文件/大 Blob 自动卸载到后台线程)
const int kIsolateSha256ThresholdBytes = 64 * 1024;

/// 统一的纯 Dart 后台 Isolate 编排入口 (零 package:flutter/ 依赖)
///
/// 作为全项目后台像素/编解码/解析计算的单一收敛点。
/// 约定：任务对象中的大字节块 (原始 RGBA / PNG 字节) 用 [IsolateBytes]
/// 包装，创建时复制一次、跨线程发送常数时间；小参数 (尺寸/枚举/配置)
/// 直接随消息拷贝。一次性 Isolate 返回的字节优先直接返回 Uint8List。
///
/// ```dart
/// final task = _Task(image: IsolateBytes(rgba), width: w, height: h);
/// final result = await runIsolated(_taskIsolate, task);
/// final out = result.materialize();
/// ```
///
/// 注意：常驻 worker isolate 暂缓——先统一入口，实测仍有卡顿再升级。
Future<R> runIsolated<Q, R>(R Function(Q) action, Q message) =>
    Isolate.run(() => action(message));

/// 跨 isolate 传输容器：fromList 会复制一次，发送/接收阶段为常数时间。
/// 输入原列表仍有效，不会 detached；切片视图也无需额外预复制。
/// compute 的返回值可直接用 Uint8List，利用 Isolate.exit 的所有权移交避免再次复制。
class IsolateBytes {
  final TransferableTypedData _data;

  IsolateBytes(Uint8List bytes)
    : _data = TransferableTypedData.fromList([bytes]);

  /// 取回字节 (所有权一次性，只能调用一次)
  Uint8List materialize() => _data.materialize().asUint8List();
}

String _base64EncodeWorker(IsolateBytes payload) =>
    base64Encode(payload.materialize());

Uint8List _base64DecodeWorker(String encoded) => base64Decode(encoded);

String _jsonEncodeWorker(Object? value) => jsonEncode(value);

Object? _jsonDecodeWorker(String source) => jsonDecode(source);

String _sha256BytesWorker(IsolateBytes payload) =>
    sha256.convert(payload.materialize()).toString();

/// 按阈值决定同步或后台 Isolate 执行 Base64 编码，避免大图片阻塞 UI 帧。
Future<String> base64EncodeIsolated(
  Uint8List bytes, {
  int thresholdBytes = kIsolateBase64ThresholdBytes,
}) {
  if (bytes.length < thresholdBytes) {
    return Future<String>.value(base64Encode(bytes));
  }
  return runIsolated(_base64EncodeWorker, IsolateBytes(bytes));
}

/// 按阈值决定同步或后台 Isolate 执行 Base64 解码，避免大图片阻塞 UI 帧。
Future<Uint8List> base64DecodeIsolated(
  String encoded, {
  int thresholdBytes = kIsolateBase64ThresholdBytes,
}) {
  if (encoded.length < thresholdBytes) {
    return Future<Uint8List>.sync(() => base64Decode(encoded));
  }
  return runIsolated(_base64DecodeWorker, encoded);
}

/// 快速估算待序列化 JSON 对象的字节量，达到 [limit] 立即短路返回。
int estimateJsonEncodedSize(Object? value, {required int limit}) {
  if (limit <= 0) return 0;
  var total = 0;

  void visit(Object? node) {
    if (total >= limit) return;
    if (node == null || node is bool) {
      total += 5;
    } else if (node is num) {
      total += 8;
    } else if (node is String) {
      total += node.length + 2;
    } else if (node is List) {
      total += 2;
      for (var i = 0; i < node.length; i++) {
        visit(node[i]);
        if (total >= limit) return;
      }
    } else if (node is Map) {
      total += 2;
      for (final entry in node.entries) {
        final key = entry.key;
        total += (key is String ? key.length : 8) + 4;
        if (total >= limit) return;
        visit(entry.value);
        if (total >= limit) return;
      }
    } else {
      total += 16;
    }
  }

  visit(value);
  return total;
}

/// 按阈值决定同步或后台 Isolate 执行 JSON 序列化：
/// 小型纯文本请求零 isolate 开销，含 Base64 图片等大载荷自动卸载到后台线程。
Future<String> jsonEncodeIsolated(
  Object? object, {
  int thresholdBytes = kIsolateJsonThresholdBytes,
}) async {
  if (thresholdBytes > 0 &&
      estimateJsonEncodedSize(object, limit: thresholdBytes) < thresholdBytes) {
    return jsonEncode(object);
  }
  return runIsolated(_jsonEncodeWorker, object);
}

/// 按阈值决定同步或后台 Isolate 执行 JSON 反序列化：
/// 小响应零 isolate 开销，大体积云同步 pull 响应自动卸载到后台线程。
Future<Object?> jsonDecodeIsolated(
  String source, {
  int thresholdBytes = kIsolateJsonThresholdBytes,
}) async {
  if (thresholdBytes > 0 && source.length < thresholdBytes) {
    return jsonDecode(source);
  }
  return runIsolated(_jsonDecodeWorker, source);
}

/// 按阈值决定同步或后台 Isolate 计算 SHA-256 十六进制摘要：
/// 大字节块通过 [IsolateBytes] 常数时间跨线程传递，避免阻塞 UI 帧。
Future<String> sha256BytesIsolated(
  Uint8List bytes, {
  int thresholdBytes = kIsolateSha256ThresholdBytes,
}) {
  if (thresholdBytes > 0 && bytes.length < thresholdBytes) {
    return Future<String>.value(sha256.convert(bytes).toString());
  }
  return runIsolated(_sha256BytesWorker, IsolateBytes(bytes));
}

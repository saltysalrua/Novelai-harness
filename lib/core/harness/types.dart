import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/providers/cache_stats.dart';
import 'package:novelai_harness/data/services/isolated_compute.dart';

Uint8List _decodeBase64Isolate(String b64) =>
    Uint8List.fromList(base64Decode(b64));

String _encodeBase64Isolate(IsolateBytes payload) =>
    base64Encode(payload.materialize());

/// 共享的按字节上限淘汰的对话图片解码字节 LRU 缓存。
///
/// 统一治理 [AgentMessageImage] 与 [AgentMessage]（工具结果图片）的已解码原始字节，
/// 避免长会话或历史恢复滚动时将所有大图永久钉死在 Dart 堆内存。
class _DecodedImageByteLruCache {
  static const int defaultMaxBytes = 32 * 1024 * 1024;

  int _maxBytes = defaultMaxBytes;
  int _totalBytes = 0;
  final LinkedHashMap<Object, Uint8List> _entries =
      LinkedHashMap<Object, Uint8List>();

  int get maxBytes => _maxBytes;
  int get totalBytes => _totalBytes;
  int get length => _entries.length;

  Uint8List? peek(Object key) => _entries[key];

  Uint8List? get(Object key) {
    final value = _entries.remove(key);
    if (value != null) {
      _entries[key] = value;
    }
    return value;
  }

  void put(Object key, Uint8List bytes) {
    if (bytes.isEmpty) return;
    final existing = _entries.remove(key);
    if (existing != null) {
      _totalBytes -= existing.lengthInBytes;
    }
    if (bytes.lengthInBytes > _maxBytes) {
      return;
    }
    _entries[key] = bytes;
    _totalBytes += bytes.lengthInBytes;
    _evictIfNeeded();
  }

  void remove(Object key) {
    final removed = _entries.remove(key);
    if (removed != null) {
      _totalBytes -= removed.lengthInBytes;
    }
  }

  void setMaxBytes(int maxBytes) {
    _maxBytes = maxBytes < 0 ? 0 : maxBytes;
    _evictIfNeeded();
  }

  void clear() {
    _entries.clear();
    _totalBytes = 0;
  }

  void _evictIfNeeded() {
    while (_totalBytes > _maxBytes && _entries.isNotEmpty) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed != null) {
        _totalBytes -= removed.lengthInBytes;
      }
    }
  }
}

final _DecodedImageByteLruCache _decodedImageByteCache =
    _DecodedImageByteLruCache();

@visibleForTesting
int get debugDecodedImageByteCacheTotalBytes =>
    _decodedImageByteCache.totalBytes;

@visibleForTesting
int get debugDecodedImageByteCacheLength => _decodedImageByteCache.length;

@visibleForTesting
int get debugDecodedImageByteCacheMaxBytes => _decodedImageByteCache.maxBytes;

@visibleForTesting
bool debugDecodedImageByteCacheContainsKey(Object key) =>
    _decodedImageByteCache.peek(key) != null;

@visibleForTesting
void setDecodedImageByteCacheMaxBytesForTesting(int maxBytes) =>
    _decodedImageByteCache.setMaxBytes(maxBytes);

@visibleForTesting
void resetDecodedImageByteCacheForTesting() {
  _decodedImageByteCache.clear();
  _decodedImageByteCache.setMaxBytes(_DecodedImageByteLruCache.defaultMaxBytes);
}

/// Pi 用量口径：input 仅含未缓存输入，缓存读写独立计数。
class TokenUsage {
  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;

  /// 所有有输入的请求是否都报告了缓存读数。混合/缺失统计不伪装成 0%。
  final bool cacheReadReported;

  const TokenUsage({
    this.input = 0,
    this.output = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
    bool? cacheReadReported,
  }) : cacheReadReported = cacheReadReported ?? (cacheRead > 0);

  int get totalInput => input + cacheRead + cacheWrite;
  int get total => totalInput + output;

  double? get cacheHitRate =>
      cacheReadReported && totalInput > 0 ? cacheRead / totalInput : null;

  TokenUsage add(TokenUsage other) => TokenUsage(
    input: input + other.input,
    output: output + other.output,
    cacheRead: cacheRead + other.cacheRead,
    cacheWrite: cacheWrite + other.cacheWrite,
    cacheReadReported:
        (totalInput == 0 || cacheReadReported) &&
        (other.totalInput == 0 || other.cacheReadReported),
  );

  Map<String, dynamic> toJson() => {
    'input': input,
    'output': output,
    'cacheRead': cacheRead,
    'cacheWrite': cacheWrite,
    'cacheReadReported': cacheReadReported,
    'inputAccounting': 'exclusive',
  };

  static int _count(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toInt() : 0;

  /// API 边界单独解析，不能与落盘 Pi 字段相加。别名按 pi 优先级短路，零也有效。
  factory TokenUsage.fromOpenAiJson(Map<String, dynamic> json) {
    final details = json['prompt_tokens_details'];
    final rawRead = [
      if (details is Map) details['cached_tokens'],
      json['prompt_cache_hit_tokens'],
      json['cached_tokens'],
    ].whereType<num>().firstOrNull;
    final read = _count(rawRead);
    final write = _count(details is Map ? details['cache_write_tokens'] : null);
    final prompt = _count(json['prompt_tokens']);
    return TokenUsage(
      input: (prompt - read - write).clamp(0, prompt),
      output: _count(json['completion_tokens']),
      cacheRead: read,
      cacheWrite: write,
      cacheReadReported: rawRead != null && rawRead.isFinite && rawRead >= 0,
    );
  }

  /// 已归一化的 Pi / 本地用量。旧外部 Pi 数据维持互斥口径，不盲目减缓存。
  factory TokenUsage.fromJson(dynamic json) {
    if (json is! Map) return const TokenUsage();
    if (json is Map<String, dynamic> && json.containsKey('prompt_tokens')) {
      return TokenUsage.fromOpenAiJson(json);
    }
    final read = _count(json['cacheRead']);
    return TokenUsage(
      input: _count(json['input']),
      output: _count(json['output']),
      cacheRead: read,
      cacheWrite: _count(json['cacheWrite']),
      cacheReadReported: json['cacheReadReported'] as bool? ?? (read > 0),
    );
  }

  /// 仅本应用旧账本 v1 / api=openai-chat 会话适用：旧 input 包含缓存。
  /// 惰性读取迁移，不覆盖原始会话；新记录自带口径标记，重复读取不再减一次。
  factory TokenUsage.fromLegacyAppJson(dynamic json) {
    final usage = TokenUsage.fromJson(json);
    if (json is! Map || json['inputAccounting'] == 'exclusive') return usage;
    return TokenUsage(
      input: (usage.input - usage.cacheRead - usage.cacheWrite).clamp(
        0,
        usage.input,
      ),
      output: usage.output,
      cacheRead: usage.cacheRead,
      cacheWrite: usage.cacheWrite,
      cacheReadReported: usage.cacheReadReported,
    );
  }
}

/// 单会话的提示词缓存健康诊断摘要。
///
/// 剔除首轮冷启动与超过 [idleThreshold] 的闲置过期轮次后，计算活跃连续轮次的
/// 真实缓存命中率，并统计短间隔内的意外归零次数（常由中转站多节点漂移引起）。
class SessionCacheHealth {
  final int activeTurns;
  final int activeTotalInput;
  final int activeCacheRead;
  final int midSessionResets;
  final int missedTokens;
  final int missCount;
  final CacheMissCause? lastMissCause;

  const SessionCacheHealth({
    this.activeTurns = 0,
    this.activeTotalInput = 0,
    this.activeCacheRead = 0,
    this.midSessionResets = 0,
    this.missedTokens = 0,
    this.missCount = 0,
    this.lastMissCause,
  });

  String? get lastMissReason => lastMissCause?.label;

  double? get activeHitRate =>
      activeTotalInput > 0 ? activeCacheRead / activeTotalInput : null;

  static SessionCacheHealth analyze(
    List<AgentMessage> messages, {
    Duration idleThreshold = const Duration(minutes: 5),
    Set<String> compactionBoundaryIds = const {},
  }) {
    var activeTurns = 0;
    var activeTotalInput = 0;
    var activeCacheRead = 0;
    var midSessionResets = 0;

    DateTime? prevTime;
    String? prevKey;

    for (final m in messages) {
      if (m.role != AgentRole.assistant) continue;
      final u = m.usage;
      if (u == null || u.totalInput <= 0 || !u.cacheReadReported) continue;

      final key = m.providerModelKey;
      if (prevTime != null) {
        final gap = m.createdAt.difference(prevTime);
        final sameModel = prevKey == null || key == null || prevKey == key;
        if (!gap.isNegative && gap <= idleThreshold && sameModel) {
          activeTurns++;
          activeTotalInput += u.totalInput;
          activeCacheRead += u.cacheRead;
          if (u.cacheRead == 0) {
            midSessionResets++;
          }
        }
      }
      prevTime = m.createdAt;
      prevKey = key;
    }

    final waste = analyzeSessionCacheMisses(
      messages,
      compactionBoundaryIds: compactionBoundaryIds,
      shortCacheTtlMs: idleThreshold.inMilliseconds,
    );

    return SessionCacheHealth(
      activeTurns: activeTurns,
      activeTotalInput: activeTotalInput,
      activeCacheRead: activeCacheRead,
      midSessionResets: midSessionResets,
      missedTokens: waste.totalMissedTokens,
      missCount: waste.missCount,
      lastMissCause: waste.lastMissCause,
    );
  }
}

/// 对话角色
enum AgentRole {
  system('system'),
  user('user'),
  assistant('assistant'),
  tool('tool');

  final String value;
  const AgentRole(this.value);
}

/// 工具调用定义
class ToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final String? thoughtSignature;

  const ToolCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.thoughtSignature,
  });

  Map<String, dynamic> toOpenAiJson() {
    return {
      'id': id,
      'type': 'function',
      'function': {'name': name, 'arguments': jsonEncode(arguments)},
      if (thoughtSignature != null && thoughtSignature!.isNotEmpty)
        'extra_content': {
          'google': {'thought_signature': thoughtSignature},
        },
    };
  }
}

/// 对话消息内嵌图片 (用户上传/粘贴的图片附件，base64 或外置文件路径 + MIME)
class AgentMessageImage {
  final String _base64;

  /// 图片 MIME 类型 (默认 image/png)
  final String mimeType;

  /// 外置内容寻址附件路径（由 SessionLogService 恢复时注入，UI 直接走 Image.file 零 RAM 驻留）
  final String? filePath;

  static final Uint8List _emptyBytes = Uint8List(0);
  static final Expando<Object> _inlineCacheTokens = Expando<Object>(
    'agent_message_image_inline_cache_token',
  );
  static final Expando<Future<Uint8List>> _inflightBytes =
      Expando<Future<Uint8List>>('agent_message_image_inflight_bytes');
  static final Expando<Future<String>> _inflightBase64 =
      Expando<Future<String>>('agent_message_image_inflight_base64');

  const AgentMessageImage({
    required this._base64,
    this.mimeType = 'image/png',
    this.filePath,
  });

  Object get _cacheKey {
    final path = filePath;
    if (path != null && path.isNotEmpty) return 'img_file:$path';
    return _inlineCacheTokens[this] ??= Object();
  }

  /// 是否已在内存持有内联 base64
  bool get hasInlineBase64 => _base64.isNotEmpty;

  /// 已缓存的解码字节（不触发磁盘读或解码）
  Uint8List? get cachedBytes {
    final path = filePath;
    if (path != null && path.isNotEmpty) {
      return _decodedImageByteCache.peek('img_file:$path');
    }
    final token = _inlineCacheTokens[this];
    return token == null ? null : _decodedImageByteCache.peek(token);
  }

  /// 从共享 LRU 缓存中移除本图片条目（外置替换或消息丢弃时立即释放内存）
  void evictCachedBytes() {
    final token = _inlineCacheTokens[this];
    if (token != null) {
      _decodedImageByteCache.remove(token);
      _inlineCacheTokens[this] = null;
    }
    final path = filePath;
    if (path != null && path.isNotEmpty) {
      _decodedImageByteCache.remove('img_file:$path');
    }
  }

  /// 异步读取并缓存二进制字节，合并并发调用，避免在 UI 线程同步读盘或解码
  Future<Uint8List> loadBytes() {
    final cached = _decodedImageByteCache.get(_cacheKey);
    if (cached != null) return Future<Uint8List>.value(cached);
    final inflight = _inflightBytes[this];
    if (inflight != null) return inflight;

    final future = _loadBytesInternal().whenComplete(() {
      _inflightBytes[this] = null;
    });
    _inflightBytes[this] = future;
    return future;
  }

  Future<Uint8List> _loadBytesInternal() async {
    if (_base64.isNotEmpty) {
      final decoded = await runIsolated(_decodeBase64Isolate, _base64);
      _decodedImageByteCache.put(_cacheKey, decoded);
      return decoded;
    }
    final path = filePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final raw = await file.readAsBytes();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_cacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessageImage',
          operation: 'loadBytes',
          error: error,
          stackTrace: stackTrace,
        );
      }
      // 外置文件缺失或读盘失败时不写入缓存，保持与 AgentMessage.loadImageBytes 一致且可恢复
      return _emptyBytes;
    }
    return _emptyBytes;
  }

  /// 异步获取 Base64（外置附件异步读盘并在后台 isolate 编码，不常驻 RAM，且合并并发请求）
  Future<String> loadBase64() {
    if (_base64.isNotEmpty) return Future<String>.value(_base64);
    final inflight = _inflightBase64[this];
    if (inflight != null) return inflight;

    final future = _loadBase64Internal().whenComplete(() {
      _inflightBase64[this] = null;
    });
    _inflightBase64[this] = future;
    return future;
  }

  Future<String> _loadBase64Internal() async {
    final cached = _decodedImageByteCache.get(_cacheKey);
    if (cached != null) {
      return cached.isEmpty
          ? ''
          : runIsolated(_encodeBase64Isolate, IsolateBytes(cached));
    }
    final path = filePath;
    if (path == null || path.isEmpty) return '';
    try {
      final file = File(path);
      if (await file.exists()) {
        final raw = await file.readAsBytes();
        if (raw.isEmpty) return '';
        return await runIsolated(_encodeBase64Isolate, IsolateBytes(raw));
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AgentMessageImage',
        operation: 'loadBase64',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return '';
  }

  /// 图片字节 base64 (不含 data: 前缀)；若为外置文件则按需临时编码，平时不驻留内存
  String get base64 {
    if (_base64.isNotEmpty) return _base64;
    final path = filePath;
    if (path == null || path.isEmpty) return '';
    final raw = bytes;
    return raw.isEmpty ? '' : base64Encode(raw);
  }

  /// 是否持有有效图片（内存 base64 或外置文件路径）
  bool get hasImage =>
      _base64.isNotEmpty || (filePath != null && filePath!.isNotEmpty);

  /// 解码后的二进制字节（共享字节预算 LRU 缓存；外置附件按需从磁盘读取）
  Uint8List get bytes {
    final cached = _decodedImageByteCache.get(_cacheKey);
    if (cached != null) return cached;
    if (_base64.isNotEmpty) {
      final decoded = Uint8List.fromList(base64Decode(_base64));
      _decodedImageByteCache.put(_cacheKey, decoded);
      return decoded;
    }
    final path = filePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          final raw = file.readAsBytesSync();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_cacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessageImage',
          operation: 'readBytesSync',
          error: error,
          stackTrace: stackTrace,
        );
      }
      return _emptyBytes;
    }
    return _emptyBytes;
  }

  /// 预注入解码缓存（写入共享字节预算 LRU 缓存）
  void attachBytes(Uint8List bytes) {
    _decodedImageByteCache.put(_cacheKey, bytes);
  }

  /// 从原始字节构建并将原始字节写入共享字节预算 LRU 缓存
  factory AgentMessageImage.fromBytes({
    required Uint8List bytes,
    String mimeType = 'image/png',
    String? filePath,
  }) {
    final image = AgentMessageImage(
      base64: base64Encode(bytes),
      mimeType: mimeType,
      filePath: filePath,
    );
    image.attachBytes(bytes);
    return image;
  }

  /// OpenAI 多模态 image_url 填充用 data URL
  String get dataUrl => 'data:$mimeType;base64,$base64';

  Map<String, dynamic> toJson() => {
    'mimeType': mimeType,
    'data': base64,
    if (filePath != null && filePath!.isNotEmpty) 'filePath': filePath,
  };

  factory AgentMessageImage.fromJson(dynamic json) {
    if (json is! Map) return const AgentMessageImage(base64: '');
    final data = json['data'] as String? ?? '';
    final path = json['filePath'] as String?;
    final mime = json['mimeType'] as String? ?? 'image/png';
    if (data.isEmpty ||
        data.startsWith('cloud_omitted_image://') ||
        data.startsWith('cloud_blob://') ||
        data.startsWith('cloud_blob_raw://')) {
      if (path != null && path.isNotEmpty) {
        return AgentMessageImage(base64: '', mimeType: mime, filePath: path);
      }
      return const AgentMessageImage(base64: '');
    }
    return AgentMessageImage(base64: data, mimeType: mime, filePath: path);
  }
}

/// 必须跨轮原样回放的一段推理。
///
/// Responses 使用 [id] / [encryptedContent] / [summary] / [content]。
/// 明文网关没有加密载荷时，[content] 为 `reasoning_text`。
/// Anthropic 使用 [signature] 或 [redactedData]。未知 id 保持为空，回放时不补造。
class ReasoningRecord {
  final String? id;
  final String? encryptedContent;
  final List<Map<String, String>> summary;
  final List<Map<String, String>> content;
  final String? signature;
  final String? redactedData;

  const ReasoningRecord({
    this.id,
    this.encryptedContent,
    this.summary = const [],
    this.content = const [],
    this.signature,
    this.redactedData,
  });

  bool get isRedacted => redactedData != null && redactedData!.isNotEmpty;

  bool get isEmpty =>
      (id == null || id!.isEmpty) &&
      (encryptedContent == null || encryptedContent!.isEmpty) &&
      summary.isEmpty &&
      content.isEmpty &&
      (signature == null || signature!.isEmpty) &&
      !isRedacted;

  /// 可见推理文本：优先明文 content，否则用 summary。
  String get plaintext {
    final fromContent = _joinText(content);
    if (fromContent.isNotEmpty) return fromContent;
    return _joinText(summary);
  }

  static String _joinText(List<Map<String, String>> parts) {
    final buffer = StringBuffer();
    for (final part in parts) {
      final text = part['text'];
      if (text != null) buffer.write(text);
    }
    return buffer.toString();
  }

  /// Responses `input` 中的 reasoning 项。没有可发送字段时返回 null。
  Map<String, dynamic>? toResponsesItem() {
    final item = <String, dynamic>{'type': 'reasoning'};
    if (id != null && id!.isNotEmpty) item['id'] = id;
    if (encryptedContent != null && encryptedContent!.isNotEmpty) {
      item['encrypted_content'] = encryptedContent;
    }
    if (summary.isNotEmpty) {
      item['summary'] = [
        for (final part in summary) Map<String, String>.from(part),
      ];
    }
    if (content.isNotEmpty) {
      item['content'] = [
        for (final part in content) Map<String, String>.from(part),
      ];
    }
    // 仅有 Anthropic 签名或 redacted 数据时，不能编造成 Responses 项。
    if (item.length == 1) return null;
    return item;
  }

  /// Anthropic Messages 的 thinking / redacted_thinking 块。
  Map<String, dynamic>? toAnthropicBlock() {
    if (isRedacted) {
      return {'type': 'redacted_thinking', 'data': redactedData};
    }
    final text = plaintext;
    final sig = signature;
    if (text.isEmpty && (sig == null || sig.isEmpty)) return null;
    return {
      'type': 'thinking',
      'thinking': text,
      if (sig != null && sig.isNotEmpty) 'signature': sig,
    };
  }

  factory ReasoningRecord.fromResponsesItem(Map<String, dynamic> item) {
    final rawId = item['id'];
    final encrypted = item['encrypted_content'];
    return ReasoningRecord(
      id: rawId is String && rawId.isNotEmpty ? rawId : null,
      encryptedContent: encrypted is String && encrypted.isNotEmpty
          ? encrypted
          : null,
      summary: textParts(item['summary'], 'summary_text', keepType: true),
      content: textParts(item['content'], 'reasoning_text', keepType: false),
    );
  }

  Map<String, dynamic> toSessionJson() => {
    'type': 'reasoning',
    if (id != null && id!.isNotEmpty) 'id': id,
    if (encryptedContent != null && encryptedContent!.isNotEmpty)
      'encrypted_content': encryptedContent,
    if (summary.isNotEmpty) 'summary': summary,
    if (content.isNotEmpty) 'content': content,
    if (signature != null && signature!.isNotEmpty) 'signature': signature,
    if (isRedacted) 'redacted_data': redactedData,
  };

  factory ReasoningRecord.fromSessionJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final encrypted = json['encrypted_content'];
    final sig = json['signature'];
    final redacted = json['redacted_data'];
    return ReasoningRecord(
      id: rawId is String && rawId.isNotEmpty ? rawId : null,
      encryptedContent: encrypted is String && encrypted.isNotEmpty
          ? encrypted
          : null,
      summary: textParts(json['summary'], 'summary_text', keepType: true),
      content: textParts(json['content'], 'reasoning_text', keepType: false),
      signature: sig is String && sig.isNotEmpty ? sig : null,
      redactedData: redacted is String && redacted.isNotEmpty ? redacted : null,
    );
  }

  /// 把摘要或 reasoning_text 内容收成稳定的字符串 map。
  /// [keepType] 为 false 时统一写成 [defaultType]，避免回放未知 part type。
  static List<Map<String, String>> textParts(
    Object? raw,
    String defaultType, {
    required bool keepType,
  }) {
    if (raw is String) {
      if (raw.isEmpty) return const [];
      return [
        {'type': defaultType, 'text': raw},
      ];
    }
    if (raw is! List) return const [];
    final parts = <Map<String, String>>[];
    for (final part in raw) {
      if (part is String) {
        if (part.isEmpty) continue;
        parts.add({'type': defaultType, 'text': part});
        continue;
      }
      if (part is! Map) continue;
      final text = part['text'];
      if (text is! String || text.isEmpty) continue;
      final rawType = part['type'];
      final type = keepType && rawType is String && rawType.isNotEmpty
          ? rawType
          : defaultType;
      parts.add({'type': type, 'text': text});
    }
    return parts;
  }
}

/// 工具执行结果
///
/// [imageBase64] / [imageMimeType] 为可选的多模态图片附件：
/// 携带时工具结果消息会以 OpenAI 多模态内容块 (text + image_url)
/// 回传给 LLM，供具备视觉能力的模型直接查看图片。
class ToolResult {
  final String toolCallId;
  final String toolName;
  final String content;
  final bool isError;

  /// 附带给 LLM 查看的图片 (PNG/JPEG 等的 base64 编码，不含 data: 前缀)
  final String? imageBase64;

  /// 图片 MIME 类型 (默认 image/png)
  final String imageMimeType;

  const ToolResult({
    required this.toolCallId,
    this.toolName = '',
    required this.content,
    this.isError = false,
    this.imageBase64,
    this.imageMimeType = 'image/png',
  });
}

/// 中段系统指令动态增补的函数工具定义（避免反向依赖 AgentTool）
class MidConversationToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const MidConversationToolSpec({
    required this.name,
    required this.description,
    required this.parameters,
  });

  Map<String, dynamic> toInteractionsJson() => {
    'type': 'function',
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}

/// 对话单条消息
class AgentMessage {
  final String id;
  final AgentRole role;
  final String content;
  final int? replyNumber;
  final String thoughts; // 思考过程 (Reasoning / Thinking)
  final String? thoughtSignature; // 思考加密签名 (Gemini 3/4 多轮工具与推理连续性必需)

  /// 按模型输出顺序保存的推理项，供下一轮原样回放。
  final List<ReasoningRecord> reasoningRecords;
  final List<ToolCall>? toolCalls;
  final String? toolCallId;
  final String? toolName; // 工具结果消息对应的工具名 (仅 role == tool)
  final bool isError; // 工具结果是否出错 (仅 role == tool)
  final TokenUsage? usage; // 本条 assistant 消息的 Token 用量
  final String? provider; // 产生本条消息的供应商标识 (仅 assistant)
  final String? model; // 产生本条消息的模型 ID (仅 assistant)

  /// 中段系统指令动态新增/更新的函数工具列表 (仅 role == system，Interactions API)
  final List<MidConversationToolSpec> addedTools;

  /// 中段系统指令动态移除的函数工具名列表 (仅 role == system，Interactions API)
  final List<String> removedToolNames;

  /// 工具结果附带的图片 (base64，仅 role == tool)
  final String? _imageBase64;

  /// 工具结果附带的外置图片文件路径（从历史恢复时避免 Base64 常驻内存）
  final String? imageFilePath;

  /// 工具结果附带图片的 MIME 类型 (默认 image/png)
  final String imageMimeType;

  /// 用户消息附带的图片 (粘贴/选择文件上传，仅 role == user)
  final List<AgentMessageImage> images;

  /// 仅注入到 LLM 请求上下文的附加说明（如自动关联的词库角色设定），
  /// 不直接显示在用户可见消息气泡中。
  final String? llmContext;

  /// 图片所属的发送轮次 (AgentHarness 每次自增)。
  /// 只有与当前轮次相等时图片数据才会真正发给模型 (一次性展示)，
  /// 更早轮次的图片在构建请求时折叠为固定占位文本，控制视觉 Token
  /// 并保持提示缓存前缀稳定。不落盘会话记录，恢复的历史消息恒为 0。
  final int imageEpoch;

  final bool isStreaming;
  final DateTime createdAt;

  Future<Uint8List?>? _inflightImageBytes;
  Future<String?>? _inflightImageBase64;
  final Object _inlineImageCacheToken;

  Object get _imageCacheKey {
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) return 'tool_file:$path';
    return _inlineImageCacheToken;
  }

  /// 是否已在内存持有内联工具图片 base64
  bool get hasInlineImageBase64 =>
      _imageBase64 != null && _imageBase64.isNotEmpty;

  /// 已缓存的工具图片字节（不触发磁盘读）
  Uint8List? get cachedImageBytes =>
      _decodedImageByteCache.peek(_imageCacheKey);

  /// 从共享 LRU 缓存中移除本消息的工具图片条目（外置替换时立即释放内存）
  void evictCachedImageBytes() {
    _decodedImageByteCache.remove(_inlineImageCacheToken);
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      _decodedImageByteCache.remove('tool_file:$path');
    }
  }

  /// 异步加载并缓存工具结果附带图片字节，合并并发请求
  Future<Uint8List?> loadImageBytes() {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) return Future<Uint8List?>.value(cached);
    final inflight = _inflightImageBytes;
    if (inflight != null) return inflight;

    final future = _loadImageBytesInternal().whenComplete(() {
      _inflightImageBytes = null;
    });
    _inflightImageBytes = future;
    return future;
  }

  Future<Uint8List?> _loadImageBytesInternal() async {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      final decoded = await runIsolated(_decodeBase64Isolate, _imageBase64);
      _decodedImageByteCache.put(_imageCacheKey, decoded);
      return decoded;
    }
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final raw = await file.readAsBytes();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_imageCacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessage',
          operation: 'loadImageBytes',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }

  /// 异步加载工具结果附带图片 Base64（外置附件后台编码且不常驻内存，合并并发请求）
  Future<String?> loadImageBase64() {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      return Future<String?>.value(_imageBase64);
    }
    final inflight = _inflightImageBase64;
    if (inflight != null) return inflight;

    final future = _loadImageBase64Internal().whenComplete(() {
      _inflightImageBase64 = null;
    });
    _inflightImageBase64 = future;
    return future;
  }

  Future<String?> _loadImageBase64Internal() async {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) {
      return cached.isEmpty
          ? null
          : runIsolated(_encodeBase64Isolate, IsolateBytes(cached));
    }
    final path = imageFilePath;
    if (path == null || path.isEmpty) return _imageBase64;
    try {
      final file = File(path);
      if (await file.exists()) {
        final raw = await file.readAsBytes();
        if (raw.isNotEmpty) {
          return await runIsolated(_encodeBase64Isolate, IsolateBytes(raw));
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AgentMessage',
        operation: 'loadImageBase64',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  /// 工具结果附带的图片 base64（外置附件按需临时编码，平时零 RAM 驻留）
  String? get imageBase64 {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) return _imageBase64;
    final path = imageFilePath;
    if (path == null || path.isEmpty) return _imageBase64;
    final raw = imageBytes;
    return (raw == null || raw.isEmpty) ? null : base64Encode(raw);
  }

  /// 是否携带工具结果附带图片（内存 base64 或外置文件路径）
  bool get hasToolImage =>
      (_imageBase64 != null && _imageBase64.isNotEmpty) ||
      (imageFilePath != null && imageFilePath!.isNotEmpty);

  /// 工具结果附带图片的解码二进制字节（共享字节预算 LRU 缓存；外置附件按需读取）
  Uint8List? get imageBytes {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) return cached;
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      final decoded = Uint8List.fromList(base64Decode(_imageBase64));
      _decodedImageByteCache.put(_imageCacheKey, decoded);
      return decoded;
    }
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          final raw = file.readAsBytesSync();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_imageCacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessage',
          operation: 'readImageBytesSync',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }

  /// "provider/model" 聚合键 (用量统计用)
  String? get providerModelKey =>
      (provider == null || provider!.isEmpty || model == null || model!.isEmpty)
      ? null
      : '$provider/$model';

  /// 是否携带中段动态工具变更 (added_tools / removed_tools)
  bool get hasMidConversationTools =>
      addedTools.isNotEmpty || removedToolNames.isNotEmpty;

  /// 是否为用户通过 `/sys` 主动注入的中段系统指令
  bool get isUserSystemInstruction =>
      role == AgentRole.system && id.startsWith('sys_user_');

  AgentMessage({
    required this.id,
    required this.role,
    this.content = '',
    this.thoughts = '',
    this.thoughtSignature,
    this.reasoningRecords = const [],
    this.replyNumber,
    this.toolCalls,
    this.toolCallId,
    this.toolName,
    this.isError = false,
    this.usage,
    this.provider,
    this.model,
    this.addedTools = const [],
    this.removedToolNames = const [],
    this._imageBase64,
    this.imageFilePath,
    this.imageMimeType = 'image/png',
    this.images = const [],
    this.llmContext,
    this.imageEpoch = 0,
    this.isStreaming = false,
    DateTime? createdAt,
    Object? inlineImageCacheToken,
  }) : createdAt = createdAt ?? DateTime.now(),
       _inlineImageCacheToken = inlineImageCacheToken ?? Object();

  AgentMessage copyWith({
    String? id,
    AgentRole? role,
    String? content,
    String? thoughts,
    String? thoughtSignature,
    List<ReasoningRecord>? reasoningRecords,
    int? replyNumber,
    List<ToolCall>? toolCalls,
    String? toolCallId,
    String? toolName,
    bool? isError,
    TokenUsage? usage,
    String? provider,
    String? model,
    List<MidConversationToolSpec>? addedTools,
    List<String>? removedToolNames,
    bool? isStreaming,
    DateTime? createdAt,
    String? imageBase64,
    bool clearImageBase64 = false,
    String? imageFilePath,
    String? imageMimeType,
    List<AgentMessageImage>? images,
    String? llmContext,
    int? imageEpoch,
  }) {
    final nextImageBase64 = clearImageBase64
        ? null
        : (imageBase64 ?? _imageBase64);
    final nextImageFilePath = imageFilePath ?? this.imageFilePath;
    final reuseInlineToken =
        !clearImageBase64 && imageBase64 == null && imageFilePath == null;
    return AgentMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      thoughts: thoughts ?? this.thoughts,
      thoughtSignature: thoughtSignature ?? this.thoughtSignature,
      reasoningRecords: reasoningRecords ?? this.reasoningRecords,
      replyNumber: replyNumber ?? this.replyNumber,
      toolCalls: toolCalls ?? this.toolCalls,
      toolCallId: toolCallId ?? this.toolCallId,
      toolName: toolName ?? this.toolName,
      isError: isError ?? this.isError,
      usage: usage ?? this.usage,
      provider: provider ?? this.provider,
      model: model ?? this.model,
      addedTools: addedTools ?? this.addedTools,
      removedToolNames: removedToolNames ?? this.removedToolNames,
      imageBase64: nextImageBase64,
      imageFilePath: nextImageFilePath,
      imageMimeType: imageMimeType ?? this.imageMimeType,
      images: images ?? this.images,
      llmContext: llmContext ?? this.llmContext,
      imageEpoch: imageEpoch ?? this.imageEpoch,
      isStreaming: isStreaming ?? this.isStreaming,
      createdAt: createdAt ?? this.createdAt,
      inlineImageCacheToken: reuseInlineToken ? _inlineImageCacheToken : null,
    );
  }

  /// 是否携带供视觉模型查看的图片数据 (用户附件或工具结果附带)
  bool get hasVisionImages =>
      (role == AgentRole.user && images.any((i) => i.hasImage)) ||
      (role == AgentRole.tool && hasToolImage);

  /// 生成"图片已折叠"的请求替身：清除全部图片数据，正文末尾附加固定占位符。
  /// 仅用于构建 LLM 请求 (UI 展示与会话落盘仍保留原消息)，占位文本必须
  /// 恒定不变，否则会击穿提示缓存前缀。
  AgentMessage withVisionImagesCollapsed(String placeholder) {
    return AgentMessage(
      id: id,
      role: role,
      content: content.isEmpty ? placeholder : '$content\n\n$placeholder',
      thoughts: thoughts,
      thoughtSignature: thoughtSignature,
      reasoningRecords: reasoningRecords,
      replyNumber: replyNumber,
      toolCalls: toolCalls,
      toolCallId: toolCallId,
      toolName: toolName,
      isError: isError,
      usage: usage,
      provider: provider,
      model: model,
      addedTools: addedTools,
      removedToolNames: removedToolNames,
      imageMimeType: imageMimeType,
      images: const [],
      llmContext: llmContext,
      imageEpoch: imageEpoch,
      isStreaming: isStreaming,
      createdAt: createdAt,
    );
  }

  /// 剥离跨模型/跨供应商的思维链推理与加密签名元数据，保留其余全部消息字段与图片状态。
  AgentMessage withoutReasoningMetadata() {
    final cleanedCalls = toolCalls
        ?.map(
          (tc) => ToolCall(id: tc.id, name: tc.name, arguments: tc.arguments),
        )
        .toList();
    return AgentMessage(
      id: id,
      role: role,
      content: content,
      thoughts: '',
      thoughtSignature: null,
      reasoningRecords: const [],
      replyNumber: replyNumber,
      toolCalls: cleanedCalls,
      toolCallId: toolCallId,
      toolName: toolName,
      isError: isError,
      usage: usage,
      provider: provider,
      model: model,
      addedTools: addedTools,
      removedToolNames: removedToolNames,
      imageBase64: _imageBase64,
      imageFilePath: imageFilePath,
      imageMimeType: imageMimeType,
      images: images,
      llmContext: llmContext,
      imageEpoch: imageEpoch,
      isStreaming: isStreaming,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toOpenAiJson({Map<Object, String>? preloadedBase64}) {
    final map = <String, dynamic>{'role': role.value, 'content': content};
    if (toolCalls != null && toolCalls!.isNotEmpty) {
      map['tool_calls'] = toolCalls!.map((t) => t.toOpenAiJson()).toList();
    }
    if (toolCallId != null) {
      map['tool_call_id'] = toolCallId;
    }
    // 工具结果携带图片时，content 升级为 OpenAI 多模态内容块数组
    // (text + image_url data URL)，供视觉模型直接查看。
    if (role == AgentRole.tool && hasToolImage) {
      final imgB64 = preloadedBase64?[this] ?? imageBase64;
      if (imgB64 != null && imgB64.isNotEmpty) {
        map['content'] = [
          {'type': 'text', 'text': content},
          {
            'type': 'image_url',
            'image_url': {'url': 'data:$imageMimeType;base64,$imgB64'},
          },
        ];
      }
    }
    // 用户消息携带图片时，content 同样升级为多模态内容块数组
    if (role == AgentRole.user && images.isNotEmpty) {
      map['content'] = [
        if (content.isNotEmpty) {'type': 'text', 'text': content},
        for (final img in images)
          {
            'type': 'image_url',
            'image_url': {
              'url':
                  'data:${img.mimeType};base64,${preloadedBase64?[img] ?? img.base64}',
            },
          },
      ];
    }
    return map;
  }
}

/// 异步预加载消息列表中所有外置图片的 Base64 编码，返回的 Map 仅在当次请求序列化期间存活，不常驻 RAM。
Future<Map<Object, String>> preloadMessageImagesBase64(
  List<AgentMessage> messages,
) async {
  final result = <Object, String>{};
  final tasks = <Future<void>>[];
  for (final msg in messages) {
    if (msg.role == AgentRole.user && msg.images.isNotEmpty) {
      for (final img in msg.images) {
        if (img.hasInlineBase64 || !img.hasImage) continue;
        tasks.add(
          img.loadBase64().then((b64) {
            if (b64.isNotEmpty) result[img] = b64;
          }),
        );
      }
    } else if (msg.role == AgentRole.tool &&
        msg.hasToolImage &&
        !msg.hasInlineImageBase64) {
      tasks.add(
        msg.loadImageBase64().then((b64) {
          if (b64 != null && b64.isNotEmpty) result[msg] = b64;
        }),
      );
    }
  }
  if (tasks.isNotEmpty) {
    await Future.wait(tasks);
  }
  return result;
}

/// Harness 事件抽象
sealed class HarnessEvent {
  const HarnessEvent();
}

class TurnStartEvent extends HarnessEvent {
  final String messageId;
  TurnStartEvent(this.messageId);
}

class ThoughtDeltaEvent extends HarnessEvent {
  final String delta;
  ThoughtDeltaEvent(this.delta);
}

class ThoughtSignatureEvent extends HarnessEvent {
  final String signature;
  const ThoughtSignatureEvent(this.signature);
}

/// 一轮助手响应里按输出顺序收集到的推理项。后到的快照覆盖先前的。
class ReasoningSnapshotEvent extends HarnessEvent {
  final List<ReasoningRecord> records;
  const ReasoningSnapshotEvent(this.records);
}

class ContentDeltaEvent extends HarnessEvent {
  final String delta;
  ContentDeltaEvent(this.delta);
}

class ToolCallEvent extends HarnessEvent {
  final ToolCall toolCall;
  ToolCallEvent(this.toolCall);
}

/// 模型输出因触及最大 Token 上限被截断（如 `finish_reason: "length"` / `stop_reason: "max_tokens"`）。
class ResponseTruncatedEvent extends HarnessEvent {
  final String reason;
  const ResponseTruncatedEvent(this.reason);
}

class ToolResultEvent extends HarnessEvent {
  final ToolResult result;
  ToolResultEvent(this.result);
}

class UsageEvent extends HarnessEvent {
  final TokenUsage usage;
  UsageEvent(this.usage);
}

class TurnEndEvent extends HarnessEvent {
  final AgentMessage finalMessage;
  TurnEndEvent(this.finalMessage);
}

/// 应用自身能稳定识别、由 UI 负责本地化的 Harness 错误。
///
/// 外部供应商错误不设 code，以保留其原始详情和协议原文。
enum HarnessErrorCode {
  providerNotConfigured,
  apiKeyMissing,
  contextWindowInsufficient,
  modelRequestFailed,
}

class ErrorEvent extends HarnessEvent {
  final String error;

  /// 可本地化的应用内置错误；null 表示 [error] 应原样展示。
  final HarnessErrorCode? code;

  /// 是否为瞬态错误 (网络抖动 / 409 / 429 / 5xx / 流中断 / 空响应)。
  /// true 时 Harness 会退避自动重试，false 则直接终止本轮对话。
  final bool transient;

  /// 服务端通过 `retry-after-ms` / `retry-after` 指定的退避等待时间。
  final Duration? retryAfter;

  /// 服务端通过 `x-should-retry` 显式指示的是否允许重试标志。
  final bool? serverShouldRetry;

  const ErrorEvent(
    this.error, {
    this.transient = false,
    this.code,
    this.retryAfter,
    this.serverShouldRetry,
  });
}

/// 一轮流式请求失败后的自动重试通知 (退避等待前发出)
class RetryEvent extends HarnessEvent {
  /// 即将进行的第几次尝试 (从 2 开始计数，首次失败后为 2)
  final int attempt;

  /// 含首次请求在内的总尝试上限
  final int maxAttempts;

  /// 上一次失败的简短原因
  final String reason;

  /// 本次退避等待时长
  final Duration delay;

  RetryEvent({
    required this.attempt,
    required this.maxAttempts,
    required this.reason,
    required this.delay,
  });
}

/// 上下文自动压缩完成通知：更早的消息已被摘要替换。
/// 原始消息仍保留在 UI 消息流与会话落盘中，仅从 LLM 请求上下文里移出。
class CompactionEvent extends HarnessEvent {
  /// 压缩生成的结构化摘要文本
  final String summary;

  /// 压缩前的上下文 Token 估算值
  final int tokensBefore;

  /// 压缩后的上下文 Token 估算值 (含保留的近期消息窗口)
  final int tokensAfter;

  const CompactionEvent({
    required this.summary,
    required this.tokensBefore,
    required this.tokensAfter,
  });
}

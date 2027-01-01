part of '../types.dart';

Uint8List _decodeBase64Isolate(String b64) =>
    Uint8List.fromList(base64Decode(b64));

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

/// 清空对话与工具结果图片的已解码字节 LRU 缓存（保留当前字节上限配置）。
void evictDecodedImageByteCache() => _decodedImageByteCache.clear();

/// 仅供测试读取当前已解码图片字节 LRU 缓存总字节数。
int get debugDecodedImageByteCacheTotalBytes =>
    _decodedImageByteCache.totalBytes;

/// 仅供测试读取当前已解码图片字节 LRU 缓存条目数。
int get debugDecodedImageByteCacheLength => _decodedImageByteCache.length;

/// 仅供测试读取当前已解码图片字节 LRU 缓存上限字节数。
int get debugDecodedImageByteCacheMaxBytes => _decodedImageByteCache.maxBytes;

/// 仅供测试检查指定键是否存在于已解码图片字节 LRU 缓存中。
bool debugDecodedImageByteCacheContainsKey(Object key) =>
    _decodedImageByteCache.peek(key) != null;

/// 仅供测试设置已解码图片字节 LRU 缓存上限字节数。
void setDecodedImageByteCacheMaxBytesForTesting(int maxBytes) =>
    _decodedImageByteCache.setMaxBytes(maxBytes);

/// 仅供测试重置已解码图片字节 LRU 缓存。
void resetDecodedImageByteCacheForTesting() {
  _decodedImageByteCache.clear();
  _decodedImageByteCache.setMaxBytes(_DecodedImageByteLruCache.defaultMaxBytes);
}

/// 对话消息内嵌图片 (用户上传/粘贴的图片附件，或工具结果携带的图片/动图/视频分帧)
class AgentMessageImage {
  final String _base64;

  /// 图片 MIME 类型 (默认 image/png)
  final String mimeType;

  /// 外置内容寻址附件路径（由 SessionLogService 恢复时注入，UI 直接走 Image.file 零 RAM 驻留）
  final String? filePath;

  /// 可选原始文件名（用于展示标签或工作区来源标识）
  final String? fileName;

  /// 可选展示说明（如视频分帧信息或发送给用户的附注）
  final String? caption;

  /// 可选媒体类型标签（`image` / `gif` / `video` / `video_storyboard`，用于 UI 角标与播放判断）
  final String? mediaKind;

  /// 可选原始媒体绝对路径（如工作区原视频 `.mp4` 或输入框暂存的无损原图/原视频，供播放、下载与导入工作区使用）
  final String? sourceFilePath;

  /// 可选单图路由覆盖：是否在聊天区正文直接展示；为 null 时回退到所属 AgentMessage.displayInChat
  final bool? displayInChat;

  /// 可选单图路由覆盖：是否发给多模态 LLM 视觉通道；为 null 时回退到所属 AgentMessage.sendImageToLlm
  final bool? sendImageToLlm;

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
    this.fileName,
    this.caption,
    this.mediaKind,
    this.sourceFilePath,
    this.displayInChat,
    this.sendImageToLlm,
  });

  AgentMessageImage copyWith({
    String? base64,
    String? mimeType,
    String? filePath,
    String? fileName,
    String? caption,
    String? mediaKind,
    String? sourceFilePath,
    bool? displayInChat,
    bool? sendImageToLlm,
  }) {
    return AgentMessageImage(
      base64: base64 ?? _base64,
      mimeType: mimeType ?? this.mimeType,
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      caption: caption ?? this.caption,
      mediaKind: mediaKind ?? this.mediaKind,
      sourceFilePath: sourceFilePath ?? this.sourceFilePath,
      displayInChat: displayInChat ?? this.displayInChat,
      sendImageToLlm: sendImageToLlm ?? this.sendImageToLlm,
    );
  }

  bool get isGif =>
      mediaKind == 'gif' ||
      mimeType.trim().toLowerCase() == 'image/gif' ||
      (filePath?.toLowerCase().endsWith('.gif') ?? false);

  bool get isVideo => mediaKind == 'video';

  bool get isVideoStoryboard => mediaKind == 'video_storyboard';

  bool get hasSourceFile =>
      sourceFilePath != null && sourceFilePath!.trim().isNotEmpty;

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
      return cached.isEmpty ? '' : base64EncodeIsolated(cached);
    }
    final path = filePath;
    if (path == null || path.isEmpty) return '';
    try {
      final file = File(path);
      if (await file.exists()) {
        final raw = await file.readAsBytes();
        if (raw.isEmpty) return '';
        return await base64EncodeIsolated(raw);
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
    String? fileName,
    String? caption,
    String? mediaKind,
    String? sourceFilePath,
  }) {
    final image = AgentMessageImage(
      base64: base64Encode(bytes),
      mimeType: mimeType,
      filePath: filePath,
      fileName: fileName,
      caption: caption,
      mediaKind: mediaKind,
      sourceFilePath: sourceFilePath,
    );
    image.attachBytes(bytes);
    return image;
  }

  /// 异步从原始字节构建：大字节块在后台 Isolate 编码 Base64 并写入共享字节预算 LRU 缓存
  static Future<AgentMessageImage> fromBytesAsync({
    required Uint8List bytes,
    String mimeType = 'image/png',
    String? filePath,
    String? fileName,
    String? caption,
    String? mediaKind,
    String? sourceFilePath,
  }) async {
    final encoded = await base64EncodeIsolated(bytes);
    final image = AgentMessageImage(
      base64: encoded,
      mimeType: mimeType,
      filePath: filePath,
      fileName: fileName,
      caption: caption,
      mediaKind: mediaKind,
      sourceFilePath: sourceFilePath,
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
    if (fileName != null && fileName!.isNotEmpty) 'fileName': fileName,
    if (caption != null && caption!.isNotEmpty) 'caption': caption,
    if (mediaKind != null && mediaKind!.isNotEmpty) 'mediaKind': mediaKind,
    if (sourceFilePath != null && sourceFilePath!.isNotEmpty)
      'sourceFilePath': sourceFilePath,
  };

  factory AgentMessageImage.fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) {
      return const AgentMessageImage(base64: '');
    }
    final data = json['data'] as String? ?? '';
    final path = json['filePath'] as String?;
    final mime = json['mimeType'] as String? ?? 'image/png';
    final fileName = json['fileName'] as String?;
    final caption = json['caption'] as String?;
    final mediaKind = json['mediaKind'] as String?;
    final sourceFilePath = json['sourceFilePath'] as String?;
    if (data.isEmpty ||
        data.startsWith('cloud_omitted_image://') ||
        data.startsWith('cloud_blob://') ||
        data.startsWith('cloud_blob_raw://')) {
      if (path != null && path.isNotEmpty) {
        return AgentMessageImage(
          base64: '',
          mimeType: mime,
          filePath: path,
          fileName: fileName,
          caption: caption,
          mediaKind: mediaKind,
          sourceFilePath: sourceFilePath,
        );
      }
      return const AgentMessageImage(base64: '');
    }
    return AgentMessageImage(
      base64: data,
      mimeType: mime,
      filePath: path,
      fileName: fileName,
      caption: caption,
      mediaKind: mediaKind,
      sourceFilePath: sourceFilePath,
    );
  }
}

/// 用户对话消息携带的文本/代码/配置类文件附件（纯 Dart，支持非视觉模型）
class AgentMessageFile {
  final String name;
  final String content;
  final int sizeBytes;
  final String mimeType;
  final bool truncated;

  const AgentMessageFile({
    required this.name,
    required this.content,
    required this.sizeBytes,
    this.mimeType = 'text/plain',
    this.truncated = false,
  });

  /// 构造注入 LLM 上下文的隔离文件块（清晰标注文件名、MIME 与截断状态）
  String toLlmBlock() {
    final truncNote = truncated ? ' truncated="true"' : '';
    return '<attached_file name="$name" mime="$mimeType" size="$sizeBytes"$truncNote>\n'
        '$content\n'
        '</attached_file>';
  }

  Map<String, dynamic> toJson() => {
    'type': 'file',
    'name': name,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
    if (truncated) 'truncated': true,
    'text': content,
  };

  factory AgentMessageFile.fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) {
      return const AgentMessageFile(name: '', content: '', sizeBytes: 0);
    }
    final name = json['name'] as String? ?? '';
    final content = json['text'] as String? ?? json['content'] as String? ?? '';
    final rawSize = json['sizeBytes'];
    final sizeBytes = rawSize is num ? rawSize.toInt() : content.length;
    final mimeType = json['mimeType'] as String? ?? 'text/plain';
    final truncated = json['truncated'] == true;
    return AgentMessageFile(
      name: name,
      content: content,
      sizeBytes: sizeBytes,
      mimeType: mimeType,
      truncated: truncated,
    );
  }
}

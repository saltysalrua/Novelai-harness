part of '../cloud_sync_codecs.dart';

/// Agent 预设/技能/工具、会话图片提取还原与 Gzip 编解码
abstract final class _CloudSyncSessionCodecs {
  // ------------------------- 4. Agent 预设 / 工具 / 技能包 -------------------------

  static List<AgentPreset> mergeCustomPresets({
    required List<AgentPreset> currentPresets,
    required List<AgentPreset> incomingCustomPresets,
  }) {
    final builtins = currentPresets.where((p) => p.isBuiltin).toList();
    final effectiveBuiltins = builtins.isNotEmpty
        ? builtins
        : List<AgentPreset>.of(BuiltinPresets.all);
    final builtinIds = {for (final b in effectiveBuiltins) b.id};
    final filteredCustom = incomingCustomPresets
        .where((p) => !p.isBuiltin && !builtinIds.contains(p.id))
        .toList();
    return [...effectiveBuiltins, ...filteredCustom];
  }

  static Map<String, dynamic> encodeCustomSkillDoc(
    Skill skill, {
    required Map<String, String> resourceBlobHashes,
  }) {
    final json = Map<String, dynamic>.from(skill.toJson());
    // 托管包 ID 为本机临时目录名，不跨端复用
    json.remove('packageId');
    json['resourceBlobHashes'] = resourceBlobHashes;
    return json;
  }

  static ({Skill skill, Map<String, String> resourceBlobHashes})
  decodeCustomSkillDoc(Map<String, dynamic> payload) {
    final map = Map<String, dynamic>.from(payload);
    final rawHashes = map.remove('resourceBlobHashes');
    final hashes = <String, String>{};
    if (rawHashes is Map) {
      for (final e in rawHashes.entries) {
        final rel = e.key.toString().trim();
        final h = e.value?.toString().trim().toLowerCase() ?? '';
        if (rel.isNotEmpty && h.length == 64) {
          hashes[rel] = h;
        }
      }
    }
    final skill = Skill.fromJson(map).copyWith(isBuiltin: false);
    return (skill: skill, resourceBlobHashes: hashes);
  }

  static CustomAgentTool decodeCustomToolDoc(Map<String, dynamic> payload) =>
      CustomAgentTool.fromJson(payload);

  // ------------------------- 5. 会话历史图片剥离与 gzip 打包 -------------------------

  static String _extractOrOmitBase64Image({
    required String mime,
    required String b64,
    required bool includeImages,
    required bool collectBlobs,
    required String blobPrefix,
    required Map<String, CloudPendingBlob> blobsByHash,
    required Map<String, SessionBlobMeta> metasByHash,
  }) {
    if (!includeImages || b64.isEmpty) {
      return '${CloudSyncCodecs.sessionOmittedImagePrefix}$mime';
    }
    try {
      final bytes = Uint8List.fromList(base64Decode(b64));
      if (bytes.isEmpty)
        return '${CloudSyncCodecs.sessionOmittedImagePrefix}$mime';
      final hash = CloudSyncCodecs.sha256Bytes(bytes);
      metasByHash.putIfAbsent(
        hash,
        () => (hash: hash, sizeBytes: bytes.length),
      );
      if (collectBlobs) {
        final ext = switch (mime.toLowerCase()) {
          'image/jpeg' => 'jpg',
          'image/webp' => 'webp',
          'image/gif' => 'gif',
          _ => 'png',
        };
        blobsByHash.putIfAbsent(
          hash,
          () => CloudPendingBlob(
            hash: hash,
            bytes: bytes,
            ext: ext,
            mimeType: mime,
          ),
        );
      }
      return '$blobPrefix$hash/$mime';
    } catch (_) {
      return '${CloudSyncCodecs.sessionOmittedImagePrefix}$mime';
    }
  }

  /// 剥离或提取 JSONL 中的内嵌图片（兼容 Pi JSONL 裸 Base64 `type == "image"` 块与 `data:image/...;base64,...` URI）
  static SessionImageExtractResult processSessionImages(
    String jsonl, {
    required bool includeImages,
    bool collectBlobs = true,
  }) {
    final blobsByHash = <String, CloudPendingBlob>{};
    final metasByHash = <String, SessionBlobMeta>{};
    String stage1 = jsonl;

    // 1) 处理 Pi JSONL 中的结构化裸 Base64 图片块: {"type":"image","mimeType":"image/png","data":"<raw b64>"}
    if (jsonl.contains('"image"')) {
      final lines = jsonl.split('\n');
      var changedAnyLine = false;
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.contains('"image"')) continue;
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('{')) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is! Map<String, dynamic>) continue;
          final msg = decoded['message'];
          if (msg is! Map<String, dynamic>) continue;
          final content = msg['content'];
          if (content is! List) continue;
          var lineModified = false;
          for (final part in content) {
            if (part is! Map<String, dynamic>) continue;
            if (part['type'] != 'image') continue;
            final data = part['data'];
            if (data is! String || data.isEmpty) continue;
            if (data.startsWith(CloudSyncCodecs.sessionBlobPrefix) ||
                data.startsWith(CloudSyncCodecs.sessionRawBlobPrefix) ||
                data.startsWith(CloudSyncCodecs.sessionOmittedImagePrefix) ||
                data.startsWith('data:')) {
              continue;
            }
            final mime = (part['mimeType'] as String?)?.trim();
            final effectiveMime = (mime != null && mime.isNotEmpty)
                ? mime
                : 'image/png';
            part['data'] = _extractOrOmitBase64Image(
              mime: effectiveMime,
              b64: data,
              includeImages: includeImages,
              collectBlobs: collectBlobs,
              blobPrefix: CloudSyncCodecs.sessionRawBlobPrefix,
              blobsByHash: blobsByHash,
              metasByHash: metasByHash,
            );
            lineModified = true;
          }
          if (lineModified) {
            lines[i] = jsonEncode(decoded);
            changedAnyLine = true;
          }
        } catch (error, stackTrace) {
          // 非法 JSON 行保持原样，继续后续处理
          DiagnosticLogger.logError(
            scope: 'CloudSyncSessionCodecs',
            operation: 'extractSessionImagesLine',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      if (changedAnyLine) {
        stage1 = lines.join('\n');
      }
    }

    // 2) 兼容处理文本/JSON 中可能出现的 data:image/...;base64,... URI
    final processed = stage1.replaceAllMapped(
      CloudSyncCodecs._dataImageUriPattern,
      (match) {
        final mime = match.group(1) ?? 'image/png';
        final b64 = match.group(2) ?? '';
        return _extractOrOmitBase64Image(
          mime: mime,
          b64: b64,
          includeImages: includeImages,
          collectBlobs: collectBlobs,
          blobPrefix: CloudSyncCodecs.sessionBlobPrefix,
          blobsByHash: blobsByHash,
          metasByHash: metasByHash,
        );
      },
    );
    return SessionImageExtractResult(
      jsonl: processed,
      blobs: blobsByHash.values.toList(growable: false),
      blobMetas: metasByHash.values.toList(growable: false),
    );
  }

  /// 提取处理后会话 JSONL 中引用的所有去重图片 Blob 哈希
  static List<String> extractSessionBlobHashes(String jsonl) {
    final hashes = <String>{};
    for (final m in CloudSyncCodecs._cloudBlobRefPattern.allMatches(jsonl)) {
      final h = m.group(2);
      if (h != null && h.length == 64) hashes.add(h);
    }
    return hashes.toList(growable: false);
  }

  /// 将会话 JSONL 中的 `cloud_blob://` / `cloud_blob_raw://` 还原为对应 data URI 或裸 Base64
  static String restoreSessionImages(
    String jsonl,
    Map<String, Uint8List> blobMap,
  ) {
    return jsonl.replaceAllMapped(CloudSyncCodecs._cloudBlobRefPattern, (
      match,
    ) {
      final isRaw = match.group(1) == '_raw';
      final hash = match.group(2) ?? '';
      final mime = match.group(3) ?? 'image/png';
      final bytes = blobMap[hash];
      if (bytes == null || bytes.isEmpty) {
        return '${CloudSyncCodecs.sessionOmittedImagePrefix}$mime';
      }
      final b64 = base64Encode(bytes);
      return isRaw ? b64 : 'data:$mime;base64,$b64';
    });
  }

  static Uint8List gzipJson(Map<String, dynamic> json) {
    assert(() {
      CloudSyncCodecs.debugGzipJsonCallCount++;
      return true;
    }());
    final raw = utf8.encode(jsonEncode(json));
    return Uint8List.fromList(gzip.encode(raw));
  }

  /// 云同步压缩 JSON 解压上限 (32 MiB)
  static const int maxGunzipJsonBytes = 32 * 1024 * 1024;

  static Map<String, dynamic>? gunzipJson(
    Uint8List bytes, {
    int maxBytes = maxGunzipJsonBytes,
  }) {
    try {
      final raw = BoundedDecompression.gunzip(bytes, maxBytes: maxBytes);
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncSessionCodecs',
        operation: 'gunzipJson',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }
}

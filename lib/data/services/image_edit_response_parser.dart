part of 'image_edit_service.dart';

extension _ImageEditMediaResolverExt on ImageEditService {
  /// 按位图优先规则分类已获取的原始字节：仅当元数据或 Content-Type 显式指向 SVG 时
  /// 先走 SVG 校验；否则先做常数时间位图魔数探测，避免大图误触发 UTF-8 全量解码。
  static ({Uint8List bytes, bool isSvg})? _classifyMediaBytes(
    Uint8List bytes, {
    required bool explicitSvg,
  }) {
    if (explicitSvg) {
      return ImageEditService.looksLikeSvg(bytes)
          ? (bytes: bytes, isSvg: true)
          : null;
    }
    if (ImageEditService.looksLikeImage(bytes)) {
      return (bytes: bytes, isSvg: false);
    }
    if (ImageEditService.looksLikeSvg(bytes)) {
      return (bytes: bytes, isSvg: true);
    }
    return null;
  }

  /// 解码内联 SVG 文本或 data URL 候选 (供后台 Isolate 批量解码与单候选兜底共用)
  static ({Uint8List bytes, bool isSvg})? _resolveInlineCandidate(
    _MediaCandidate candidate,
  ) {
    if (candidate.isInlineSvgText) {
      final bytes = Uint8List.fromList(utf8.encode(candidate.source.trim()));
      return ImageEditService.looksLikeSvg(bytes)
          ? (bytes: bytes, isSvg: true)
          : null;
    }

    final src = candidate.source;
    if (!src.startsWith('data:')) return null;
    final commaIdx = src.indexOf(',');
    if (commaIdx < 0) return null;
    final header = src.substring(5, commaIdx).toLowerCase();
    final payload = src.substring(commaIdx + 1);
    final Uint8List? bytes;
    if (header.contains(';base64')) {
      bytes = ImageEditService.base64TryDecode(payload);
    } else {
      bytes = Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
    }
    if (bytes == null) return null;
    return _classifyMediaBytes(
      bytes,
      explicitSvg: candidate.isSvg || header.contains('svg'),
    );
  }

  static const int _maxMediaRedirects = 3;

  static const Set<String> _sensitiveRedirectHeaders = {
    'x-goog-api-key',
    'authorization',
    'api-revision',
    'content-type',
    'accept',
  };

  static bool _isSameOrigin(Uri a, Uri b) {
    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        a.port == b.port;
  }

  static bool _isBlockedIpv4Bytes(List<int> raw) {
    if (raw.length != 4) return true;
    final b0 = raw[0];
    final b1 = raw[1];
    // 0.0.0.0/8 (unspecified / this network)
    if (b0 == 0) return true;
    // 10.0.0.0/8 (RFC 1918)
    if (b0 == 10) return true;
    // 100.64.0.0/10 (RFC 6598 CGNAT)
    if (b0 == 100 && (b1 & 0xC0) == 64) return true;
    // 127.0.0.0/8 (loopback)
    if (b0 == 127) return true;
    // 169.254.0.0/16 (link-local / cloud metadata)
    if (b0 == 169 && b1 == 254) return true;
    // 172.16.0.0/12 (RFC 1918)
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
    // 192.168.0.0/16 (RFC 1918)
    if (b0 == 192 && b1 == 168) return true;
    // 224.0.0.0/4 (multicast) & 240.0.0.0/4 (reserved / broadcast)
    if (b0 >= 224) return true;
    return false;
  }

  static bool _isBlockedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
      return true;
    }
    final raw = address.rawAddress;
    if (address.type == InternetAddressType.IPv4 || raw.length == 4) {
      return _isBlockedIpv4Bytes(raw);
    }
    if (raw.length == 16) {
      // Unspecified ::
      var allZero = true;
      for (final b in raw) {
        if (b != 0) {
          allZero = false;
          break;
        }
      }
      if (allZero) return true;
      // Loopback ::1
      var isV6Loopback = raw[15] == 1;
      for (var i = 0; i < 15 && isV6Loopback; i++) {
        if (raw[i] != 0) isV6Loopback = false;
      }
      if (isV6Loopback) return true;
      // Unique-local fc00::/7
      if ((raw[0] & 0xFE) == 0xFC) return true;
      // Link-local fe80::/10
      if (raw[0] == 0xFE && (raw[1] & 0xC0) == 0x80) return true;
      // Multicast ff00::/8
      if (raw[0] == 0xFF) return true;
      // IPv4-mapped IPv6 ::ffff:a.b.c.d
      var isIpv4Mapped = raw[10] == 0xFF && raw[11] == 0xFF;
      for (var i = 0; i < 10 && isIpv4Mapped; i++) {
        if (raw[i] != 0) isIpv4Mapped = false;
      }
      if (isIpv4Mapped) {
        return _isBlockedIpv4Bytes(raw.sublist(12, 16));
      }
      return false;
    }
    return true;
  }

  Future<bool> _isAllowedMediaUri(
    Uri uri,
    Uri sourceUri, {
    required Duration timeout,
  }) async {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (uri.host.isEmpty) return false;

    final sameOrigin = _isSameOrigin(uri, sourceUri);
    if (scheme != 'https' && !sameOrigin) {
      return false;
    }
    if (sameOrigin) {
      return true;
    }

    final literalIp = InternetAddress.tryParse(uri.host);
    final List<InternetAddress> resolved;
    if (literalIp != null) {
      resolved = <InternetAddress>[literalIp];
    } else {
      try {
        resolved = await _hostLookup(uri.host).timeout(timeout);
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'ImageEditService',
          operation: 'hostLookup(${uri.host})',
          error: e,
          stackTrace: st,
        );
        return false;
      }
    }
    if (resolved.isEmpty) return false;
    for (final addr in resolved) {
      if (_isBlockedAddress(addr)) return false;
    }
    return true;
  }

  static Future<void> _discardStream(http.ByteStream stream) async {
    final sub = stream.listen((_) {}, onError: (_, _) {});
    await sub.cancel();
  }

  static Map<String, String> _stripSensitiveHeaders(
    Map<String, String> headers,
  ) {
    final cleaned = <String, String>{};
    headers.forEach((key, value) {
      if (!_sensitiveRedirectHeaders.contains(key.toLowerCase())) {
        cleaned[key] = value;
      }
    });
    cleaned['Accept'] = 'image/*, image/svg+xml';
    return cleaned;
  }

  static bool _isRedirectStatus(int statusCode) =>
      statusCode == HttpStatus.movedPermanently ||
      statusCode == HttpStatus.found ||
      statusCode == HttpStatus.seeOther ||
      statusCode == HttpStatus.temporaryRedirect ||
      statusCode == HttpStatus.permanentRedirect;

  /// 下载或解码单个媒体候选 (data URL / http 链接 / 内联 SVG 文本)
  Future<({Uint8List bytes, bool isSvg})?> _resolveMediaCandidate(
    _MediaCandidate candidate, {
    required Uri sourceUri,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    if (candidate.isInlineSvgText || candidate.source.startsWith('data:')) {
      return runIsolated(_resolveInlineCandidate, candidate);
    }

    final src = candidate.source;
    if (src.startsWith('http://') || src.startsWith('https://')) {
      try {
        final initialUri = Uri.tryParse(src);
        if (initialUri == null) return null;
        var currentUri = initialUri;

        var currentHeaders = _isSameOrigin(currentUri, sourceUri)
            ? Map<String, String>.from(headers)
            : const <String, String>{'Accept': 'image/*, image/svg+xml'};

        for (var redirectCount = 0; ; redirectCount++) {
          if (!await _isAllowedMediaUri(
            currentUri,
            sourceUri,
            timeout: timeout,
          )) {
            return null;
          }

          final request = http.Request('GET', currentUri)
            ..followRedirects = false
            ..headers.addAll(currentHeaders);

          final streamedResp = await _client.send(request).timeout(timeout);
          final statusCode = streamedResp.statusCode;

          if (_isRedirectStatus(statusCode)) {
            await _discardStream(streamedResp.stream);
            if (redirectCount >= _maxMediaRedirects) {
              return null;
            }
            final location = streamedResp.headers['location']?.trim();
            if (location == null || location.isEmpty) {
              return null;
            }
            final nextUri = currentUri.resolve(location);
            if (!_isSameOrigin(nextUri, currentUri) ||
                !_isSameOrigin(nextUri, sourceUri)) {
              currentHeaders = _stripSensitiveHeaders(currentHeaders);
            }
            currentUri = nextUri;
            continue;
          }

          if (statusCode != HttpStatus.ok) {
            await _discardStream(streamedResp.stream);
            return null;
          }

          final declaredLength = streamedResp.contentLength;
          if (declaredLength != null &&
              declaredLength > maxMediaDownloadBytes) {
            await _discardStream(streamedResp.stream);
            return null;
          }

          final builder = BytesBuilder(copy: false);
          var receivedBytes = 0;
          await for (final chunk in streamedResp.stream.timeout(timeout)) {
            receivedBytes += chunk.length;
            if (receivedBytes > maxMediaDownloadBytes) {
              return null;
            }
            builder.add(chunk);
          }

          final bytes = builder.takeBytes();
          final respContentType =
              streamedResp.headers['content-type']?.toLowerCase() ?? '';
          return _classifyMediaBytes(
            bytes,
            explicitSvg: candidate.isSvg || respContentType.contains('svg'),
          );
        }
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  /// 从 Google Interactions API / Gemini 原生响应中提取全部位图、SVG 与文本
  static ({
    List<_MediaCandidate> candidates,
    String? textReply,
    String? interactionId,
  })
  _extractInteractionsAssets(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      return (candidates: const [], textReply: null, interactionId: null);
    }

    final interactionObj = decoded['interaction'] is Map<String, dynamic>
        ? decoded['interaction'] as Map<String, dynamic>
        : null;
    final interactionId =
        (decoded['id'] as String?) ?? (interactionObj?['id'] as String?);

    final candidates = <_MediaCandidate>[];
    final seenSources = <String>{};
    final texts = <String>[];

    void addCandidate(_MediaCandidate candidate) {
      if (candidate.source.isEmpty) return;
      if (seenSources.add(candidate.source)) {
        candidates.add(candidate);
      }
    }

    void collectText(String rawText) {
      for (final svg in _ImageEditResponseParser._extractInlineSvgs(rawText)) {
        addCandidate(
          _MediaCandidate(
            source: svg,
            mimeType: 'image/svg+xml',
            isInlineSvgText: true,
          ),
        );
      }
      final cleaned = _ImageEditResponseParser._stripInlineMediaFromText(
        rawText,
      );
      if (cleaned.isNotEmpty) texts.add(cleaned);
    }

    void inspectBlock(dynamic block) {
      if (block is! Map) return;
      if (block['thought'] == true) return;
      final type = (block['type'] as String? ?? '').toLowerCase();

      if (type == 'thought') return;
      if (type == 'text') {
        final text = block['text'];
        if (text is String && text.isNotEmpty) collectText(text);
        return;
      }

      // Interactions API: {type: 'image', mime_type: 'image/png'|'image/svg+xml', data: '...', uri/url: '...'}
      final mimeType =
          (block['mime_type'] as String?) ?? (block['mimeType'] as String?);
      final data = block['data'];
      if (data is String && data.isNotEmpty) {
        final effectiveMime = (mimeType != null && mimeType.isNotEmpty)
            ? mimeType
            : 'image/png';
        if (data.startsWith('data:')) {
          addCandidate(_MediaCandidate(source: data, mimeType: effectiveMime));
        } else {
          addCandidate(
            _MediaCandidate(
              source: 'data:$effectiveMime;base64,$data',
              mimeType: effectiveMime,
            ),
          );
        }
        return;
      }

      // 部分 SVG 响应直接通过 text 字段下发 XML
      if (mimeType != null &&
          mimeType.toLowerCase().contains('svg') &&
          block['text'] is String &&
          (block['text'] as String).trim().isNotEmpty) {
        addCandidate(
          _MediaCandidate(
            source: (block['text'] as String).trim(),
            mimeType: 'image/svg+xml',
            isInlineSvgText: true,
          ),
        );
        return;
      }

      // generateContent 兼容兜底: inlineData / inline_data / fileData / file_data
      final inlineData = block['inlineData'] ?? block['inline_data'];
      if (inlineData is Map) {
        final inlineMime =
            (inlineData['mimeType'] as String?) ??
            (inlineData['mime_type'] as String?) ??
            'image/png';
        final inlineB64 = inlineData['data'];
        if (inlineB64 is String && inlineB64.isNotEmpty) {
          addCandidate(
            _MediaCandidate(
              source: 'data:$inlineMime;base64,$inlineB64',
              mimeType: inlineMime,
            ),
          );
          return;
        }
      }

      final fileData = block['fileData'] ?? block['file_data'];
      if (fileData is Map) {
        final uri = (fileData['fileUri'] ?? fileData['file_uri']) as String?;
        final fMime =
            (fileData['mimeType'] ?? fileData['mime_type']) as String?;
        if (uri != null && uri.isNotEmpty) {
          addCandidate(_MediaCandidate(source: uri, mimeType: fMime));
          return;
        }
      }

      // uri / url / image_url / b64_json
      final directUrl =
          (block['uri'] as String?) ??
          _ImageEditResponseParser._urlOfImageEntry(block);
      if (directUrl != null && directUrl.isNotEmpty) {
        addCandidate(_MediaCandidate(source: directUrl, mimeType: mimeType));
        return;
      }

      // 无 type 字段但含 text (如 generateContent text part)
      if (type.isEmpty && block['text'] is String) {
        final t = block['text'] as String;
        if (t.isNotEmpty) collectText(t);
      }
    }

    // 1. steps[].content[] (Interactions API 标准结构)
    final steps = decoded['steps'] ?? interactionObj?['steps'];
    if (steps is List) {
      for (final step in steps) {
        if (step is! Map) continue;
        final stepType = (step['type'] as String? ?? '').toLowerCase();
        if (stepType == 'thought') continue;
        final content = step['content'];
        if (content is List) {
          for (final block in content) {
            inspectBlock(block);
          }
        } else if (content is String && content.isNotEmpty) {
          collectText(content);
        }
      }
    }

    // 2. outputs[] (Interactions API 另一种顶层扁平输出形态)
    final outputs = decoded['outputs'] ?? interactionObj?['outputs'];
    if (outputs is List) {
      for (final block in outputs) {
        inspectBlock(block);
      }
    }

    // 3. output_image 顶层便捷对象
    final outputImage =
        decoded['output_image'] ?? interactionObj?['output_image'];
    if (outputImage is Map) {
      inspectBlock(outputImage);
    }

    // 4. candidates[0].content.parts[] (Gemini generateContent 兜底)
    final cands = decoded['candidates'];
    if (cands is List && cands.isNotEmpty) {
      final first = cands[0];
      if (first is Map && first['content'] is Map) {
        final parts = (first['content'] as Map)['parts'];
        if (parts is List) {
          for (final part in parts) {
            inspectBlock(part);
          }
        }
      }
    }

    // 5. 若反代把 Interactions 包装回 OpenAI choices 结构，最后再兜底一次
    if (candidates.isEmpty && decoded['choices'] is List) {
      final fallback = _extractChatAssets(decoded);
      return (
        candidates: fallback.candidates,
        textReply:
            fallback.textReply ?? (texts.isEmpty ? null : texts.join('\n')),
        interactionId: interactionId,
      );
    }

    final joinedText = texts.join('\n').trim();
    return (
      candidates: candidates,
      textReply: joinedText.isEmpty ? null : joinedText,
      interactionId: interactionId,
    );
  }

  /// 从 OpenAI 兼容 `/chat/completions` 响应提取全部位图与 SVG 候选
  static ({
    List<_MediaCandidate> candidates,
    String? textReply,
    String? interactionId,
  })
  _extractChatAssets(dynamic decoded) {
    final urls = ImageEditService.extractImageCandidates(decoded);
    final candidates = <_MediaCandidate>[];
    final seen = <String>{};

    void addCandidate(_MediaCandidate c) {
      if (c.source.isEmpty) return;
      if (seen.add(c.source)) candidates.add(c);
    }

    for (final url in urls) {
      addCandidate(_MediaCandidate(source: url));
    }

    if (decoded is Map<String, dynamic>) {
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty && choices[0] is Map) {
        final message = (choices[0] as Map)['message'];
        if (message is Map) {
          final content = message['content'];
          if (content is String && content.isNotEmpty) {
            for (final svg in _ImageEditResponseParser._extractInlineSvgs(
              content,
            )) {
              addCandidate(
                _MediaCandidate(
                  source: svg,
                  mimeType: 'image/svg+xml',
                  isInlineSvgText: true,
                ),
              );
            }
          } else if (content is List) {
            for (final part in content) {
              if (part is! Map) continue;
              final mime = (part['mime_type'] ?? part['mimeType']) as String?;
              if (mime != null &&
                  mime.toLowerCase().contains('svg') &&
                  part['data'] is String &&
                  (part['data'] as String).isNotEmpty) {
                addCandidate(
                  _MediaCandidate(
                    source: 'data:image/svg+xml;base64,${part['data']}',
                    mimeType: 'image/svg+xml',
                  ),
                );
              } else if (part['type'] == 'text' && part['text'] is String) {
                for (final svg in _ImageEditResponseParser._extractInlineSvgs(
                  part['text'] as String,
                )) {
                  addCandidate(
                    _MediaCandidate(
                      source: svg,
                      mimeType: 'image/svg+xml',
                      isInlineSvgText: true,
                    ),
                  );
                }
              }
            }
          }
        }
      }
    }

    return (
      candidates: candidates,
      textReply: _ImageEditResponseParser._extractPlainText(decoded),
      interactionId: null,
    );
  }

  /// 从 `/images/generations` 响应 (Seedream / OpenAI Images) 提取全部位图候选与图层描述
  ///
  /// 支持 `data[].url` 与 `data[].b64_json`；若图层拆分条目包含 `z_index`，
  /// 按 `z_index` 升序稳定排列，保证 Layer 0 (底图) 始终位于首位。
  static ({
    List<_MediaCandidate> candidates,
    String? textReply,
    String? interactionId,
  })
  _extractImagesGenerationsAssets(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      return (candidates: const [], textReply: null, interactionId: null);
    }
    final rawData = decoded['data'];
    if (rawData is! List || rawData.isEmpty) {
      return _extractChatAssets(decoded);
    }

    final indexed = <({int index, int? zIndex, Map<String, dynamic> item})>[];
    for (var i = 0; i < rawData.length; i++) {
      final entry = rawData[i];
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final rawZ = map['z_index'];
      final zIndex = rawZ is num ? rawZ.toInt() : null;
      indexed.add((index: i, zIndex: zIndex, item: map));
    }

    final hasZIndex = indexed.any((e) => e.zIndex != null);
    if (hasZIndex) {
      indexed.sort((a, b) {
        final za = a.zIndex ?? (1 << 30);
        final zb = b.zIndex ?? (1 << 30);
        final cmp = za.compareTo(zb);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
    }

    final candidates = <_MediaCandidate>[];
    final seen = <String>{};
    final notes = <String>[];

    void addCandidate(_MediaCandidate candidate) {
      if (candidate.source.isEmpty) return;
      if (seen.add(candidate.source)) {
        candidates.add(candidate);
      }
    }

    for (final entry in indexed) {
      final item = entry.item;
      final rawFormat = (item['output_format'] as String? ?? '')
          .trim()
          .toLowerCase();
      final mime = imageMimeFromExtension(
        rawFormat,
        includeGif: false,
        fallback: (item['mime_type'] as String?) ?? 'image/png',
      );

      final url = (item['url'] as String?)?.trim() ?? '';
      final b64 = (item['b64_json'] as String?)?.trim() ?? '';
      if (url.isNotEmpty) {
        addCandidate(_MediaCandidate(source: url, mimeType: mime));
      } else if (b64.isNotEmpty) {
        final dataUrl = b64.startsWith('data:')
            ? b64
            : 'data:$mime;base64,$b64';
        addCandidate(_MediaCandidate(source: dataUrl, mimeType: mime));
      }

      final name = (item['name'] as String?)?.trim() ?? '';
      final desc = (item['description'] as String?)?.trim() ?? '';
      final revised = (item['revised_prompt'] as String?)?.trim() ?? '';
      if (name.isNotEmpty || desc.isNotEmpty) {
        final layerTag = entry.zIndex != null
            ? 'Layer ${entry.zIndex}'
            : 'Layer ${entry.index}';
        final detail = [name, desc].where((s) => s.isNotEmpty).join(' - ');
        notes.add('$layerTag: $detail');
      } else if (revised.isNotEmpty) {
        notes.add(revised);
      }
    }

    if (candidates.isEmpty) {
      return _extractChatAssets(decoded);
    }

    return (
      candidates: candidates,
      textReply: notes.isEmpty ? null : notes.join('\n'),
      interactionId: null,
    );
  }
}

abstract final class _ImageEditResponseParser {
  /// 从完整响应 JSON 中提取全部图片 URL 候选 (data URL 与 http 链接)
  ///
  /// 兼容四种返回格式，按可信度从高到低排序：
  /// 1. choices[0].message.images 数组 (OpenRouter)
  /// 2. choices[0].message.content 内容块数组 (image_url / output_image)
  /// 3. choices[0].message.content 字符串 (markdown 图片 / 裸 data URL)
  static List<String> extractImageCandidates(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return const [];
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return const [];
    final first = choices[0];
    if (first is! Map<String, dynamic>) return const [];
    final message = first['message'];
    if (message is! Map<String, dynamic>) return const [];

    final candidates = <String>[];

    // 1. message.images 数组
    final images = message['images'];
    if (images is List) {
      for (final item in images) {
        final url = _urlOfImageEntry(item);
        if (url != null && !candidates.contains(url)) candidates.add(url);
      }
    }

    // 2. content 内容块数组
    final content = message['content'];
    if (content is List) {
      for (final part in content) {
        if (part is Map<String, dynamic>) {
          final url = _urlOfImageEntry(part);
          if (url != null && !candidates.contains(url)) candidates.add(url);
        }
      }
    }

    // 3. content 字符串：markdown 图片 + 裸 data URL
    if (content is String && content.isNotEmpty) {
      candidates.addAll(_extractUrlsFromText(content, candidates));
    }

    return candidates;
  }

  /// 从文本中提取完整的 `<svg ...>...</svg>` 片段 (含 fenced code block 内)
  static List<String> _extractInlineSvgs(String text) {
    if (!text.toLowerCase().contains('<svg')) return const [];
    final matches = RegExp(
      r'<svg\b[\s\S]*?</svg>',
      caseSensitive: false,
    ).allMatches(text);
    return [
      for (final m in matches)
        if ((m.group(0) ?? '').trim().isNotEmpty) m.group(0)!.trim(),
    ];
  }

  static String _stripInlineMediaFromText(String text) {
    return text
        .replaceAll(
          RegExp(
            r'```(?:svg|xml)?\s*<svg\b[\s\S]*?</svg>\s*```',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'<svg\b[\s\S]*?</svg>', caseSensitive: false), '')
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '')
        .replaceAll(RegExp(r'data:image/[^;\s]+;base64,[A-Za-z0-9+/=]+'), '')
        .trim();
  }

  /// 从 message 中提取模型附带的纯文字回复 (去掉图片 URL 与内联 SVG，供结果摘要展示)
  static String? _extractPlainText(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return null;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices[0];
    if (first is! Map<String, dynamic>) return null;
    final message = first['message'];
    if (message is! Map<String, dynamic>) return null;

    final content = message['content'];
    if (content is String) {
      final text = _stripInlineMediaFromText(content);
      return text.isEmpty ? null : text;
    }
    if (content is List) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is Map<String, dynamic> && part['type'] == 'text') {
          final text = part['text'];
          if (text is String) {
            final cleaned = _stripInlineMediaFromText(text);
            if (cleaned.isNotEmpty) buffer.write(cleaned);
          }
        }
      }
      final text = buffer.toString().trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }

  /// 解析单个图片条目 / 内容块的 URL 字段
  static String? _urlOfImageEntry(dynamic item) {
    if (item is! Map) return null;
    final type = item['type'];
    if (type is String &&
        type != 'image_url' &&
        type != 'image' &&
        type != 'output_image') {
      return null;
    }
    // {image_url: {url}} 或 {url: ...} 或 {b64_json: ...}
    final imageurl = item['image_url'];
    if (imageurl is Map<String, dynamic>) {
      final url = imageurl['url'];
      if (url is String && url.isNotEmpty) return url;
    }
    if (imageurl is String && imageurl.isNotEmpty) return imageurl;
    final url = item['url'];
    if (url is String && url.isNotEmpty) return url;
    final b64 = item['b64_json'];
    if (b64 is String && b64.isNotEmpty) return 'data:image/png;base64,$b64';
    return null;
  }

  /// 从文本中提取 markdown 图片与裸 data URL
  static List<String> _extractUrlsFromText(String text, List<String> existing) {
    final result = <String>[];
    void add(String url) {
      if (url.isNotEmpty && !existing.contains(url) && !result.contains(url)) {
        result.add(url);
      }
    }

    // markdown: ![alt](url)
    for (final match in RegExp(r'!\[[^\]]*\]\(([^)]+)\)').allMatches(text)) {
      add(match.group(1)?.trim() ?? '');
    }
    // 裸 data URL (包含 image/png, image/jpeg, image/webp, image/svg+xml 等)
    for (final match in RegExp(
      r'data:image/[a-zA-Z0-9.+-]+;base64,[A-Za-z0-9+/=]+',
    ).allMatches(text)) {
      add(match.group(0) ?? '');
    }
    return result;
  }

  static Uint8List? base64TryDecode(String input) {
    try {
      return base64Decode(input.trim());
    } catch (_) {
      return null;
    }
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_models.dart';

/// SVG 魔数探测时最多解码的头部 UTF-8 字节数 (覆盖 BOM、XML 声明、注释与 DOCTYPE)
const int _svgSniffPrefixBytes = 4096;

/// 多图层 HTTP 并发下载上限 (避免顺序串行阻塞，同时避免瞬时连接风暴)
const int _maxConcurrentDownloads = 4;

const int _maxMediaRedirects = 3;

const Set<String> _sensitiveRedirectHeaders = {
  'x-goog-api-key',
  'authorization',
  'api-revision',
  'content-type',
  'accept',
};

final RegExp _svgRootPattern = RegExp(
  r'^(?:<\?xml[\s\S]*?\?>\s*|<!--[\s\S]*?-->\s*|<!DOCTYPE[\s\S]*?>\s*)*<svg\b',
  caseSensitive: false,
);

/// 根据文件头魔数探测输入位图 MIME 类型
String detectImageEditMimeType(Uint8List bytes) =>
    sniffSupportedImageMimeType(bytes, strict: true);

/// 校验字节是否为受支持的位图格式 (PNG / JPEG / WebP / GIF)
bool looksLikeRasterImage(Uint8List bytes) =>
    looksLikeSupportedRasterImage(bytes);

/// 校验字节是否为有效的 SVG XML 文本
bool looksLikeSvgBytes(Uint8List bytes) {
  if (bytes.length < 10) return false;
  if (looksLikeRasterImage(bytes)) return false;
  final prefix = bytes.length <= _svgSniffPrefixBytes
      ? bytes
      : Uint8List.sublistView(bytes, 0, _svgSniffPrefixBytes);
  final text = utf8.decode(prefix, allowMalformed: true).trimLeft();
  final cleaned = text.startsWith('\uFEFF')
      ? text.substring(1).trimLeft()
      : text;
  return _svgRootPattern.hasMatch(cleaned);
}

Uint8List? tryDecodeBase64(String input) {
  try {
    return base64Decode(input.trim());
  } catch (_) {
    return null;
  }
}

/// 从文本中提取完整的 `<svg ...>...</svg>` 片段 (含 fenced code block 内)
List<String> extractInlineSvgs(String text) {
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

String stripInlineMediaFromText(String text) {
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

/// 解析单个图片条目 / 内容块的 URL 字段
String? urlOfImageEntry(Object? item) {
  if (item is! Map<Object?, Object?>) return null;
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
List<String> extractUrlsFromText(String text, List<String> existing) {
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

/// 按位图优先规则分类已获取的原始字节
({Uint8List bytes, bool isSvg})? classifyMediaBytes(
  Uint8List bytes, {
  required bool explicitSvg,
}) {
  if (explicitSvg) {
    return looksLikeSvgBytes(bytes) ? (bytes: bytes, isSvg: true) : null;
  }
  if (looksLikeRasterImage(bytes)) {
    return (bytes: bytes, isSvg: false);
  }
  if (looksLikeSvgBytes(bytes)) {
    return (bytes: bytes, isSvg: true);
  }
  return null;
}

/// 解码内联 SVG 文本或 data URL 候选 (供后台 Isolate 批量解码与单候选兜底共用)
({Uint8List bytes, bool isSvg})? resolveInlineMediaCandidate(
  ImageEditMediaCandidate candidate,
) {
  if (candidate.isInlineSvgText) {
    final bytes = Uint8List.fromList(utf8.encode(candidate.source.trim()));
    return looksLikeSvgBytes(bytes) ? (bytes: bytes, isSvg: true) : null;
  }

  final src = candidate.source;
  if (!src.startsWith('data:')) return null;
  final commaIdx = src.indexOf(',');
  if (commaIdx < 0) return null;
  final header = src.substring(5, commaIdx).toLowerCase();
  final payload = src.substring(commaIdx + 1);
  final Uint8List? bytes;
  if (header.contains(';base64')) {
    bytes = tryDecodeBase64(payload);
  } else {
    bytes = Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
  }
  if (bytes == null) return null;
  return classifyMediaBytes(
    bytes,
    explicitSvg: candidate.isSvg || header.contains('svg'),
  );
}

/// 远程媒体候选安全下载器（含 SSRF 校验、重定向脱敏、体积上限与并发池）
class ImageEditMediaDownloader {
  const ImageEditMediaDownloader({
    required this.client,
    required this.hostLookup,
    required this.maxMediaDownloadBytes,
  });

  final http.Client client;
  final Future<List<InternetAddress>> Function(String host) hostLookup;
  final int maxMediaDownloadBytes;

  Future<void> downloadPendingCandidates({
    required List<({int index, ImageEditMediaCandidate candidate})>
    pendingDownloads,
    required List<({Uint8List bytes, bool isSvg})?> resolvedSlots,
    required Uri sourceUri,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    if (pendingDownloads.isEmpty) return;
    final workerCount = math.min(
      _maxConcurrentDownloads,
      pendingDownloads.length,
    );
    var nextCursor = 0;
    await Future.wait(
      List.generate(workerCount, (_) async {
        while (true) {
          final cursor = nextCursor;
          if (cursor >= pendingDownloads.length) break;
          nextCursor = cursor + 1;
          final job = pendingDownloads[cursor];
          resolvedSlots[job.index] = await resolveMediaCandidate(
            job.candidate,
            sourceUri: sourceUri,
            headers: headers,
            timeout: timeout,
          );
        }
      }),
    );
  }

  /// 下载或解码单个媒体候选 (data URL / http 链接 / 内联 SVG 文本)
  Future<({Uint8List bytes, bool isSvg})?> resolveMediaCandidate(
    ImageEditMediaCandidate candidate, {
    required Uri sourceUri,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    if (candidate.isInlineSvgText || candidate.source.startsWith('data:')) {
      return runIsolated(resolveInlineMediaCandidate, candidate);
    }

    final src = candidate.source;
    if (!src.startsWith('http://') && !src.startsWith('https://')) {
      return null;
    }

    try {
      final initialUri = Uri.tryParse(src);
      if (initialUri == null) return null;
      return await _downloadWithRedirects(
        initialUri: initialUri,
        candidate: candidate,
        sourceUri: sourceUri,
        headers: headers,
        timeout: timeout,
      );
    } catch (_) {
      return null;
    }
  }

  Future<({Uint8List bytes, bool isSvg})?> _downloadWithRedirects({
    required Uri initialUri,
    required ImageEditMediaCandidate candidate,
    required Uri sourceUri,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    var currentUri = initialUri;
    var currentHeaders = _isSameOrigin(currentUri, sourceUri)
        ? Map<String, String>.from(headers)
        : const <String, String>{'Accept': 'image/*, image/svg+xml'};

    for (var redirectCount = 0; ; redirectCount++) {
      if (!await _isAllowedMediaUri(currentUri, sourceUri, timeout: timeout)) {
        return null;
      }

      final request = http.Request('GET', currentUri)
        ..followRedirects = false
        ..headers.addAll(currentHeaders);

      final streamedResp = await client.send(request).timeout(timeout);
      final statusCode = streamedResp.statusCode;

      if (_isRedirectStatus(statusCode)) {
        await _discardStream(streamedResp.stream);
        if (redirectCount >= _maxMediaRedirects) return null;
        final location = streamedResp.headers['location']?.trim();
        if (location == null || location.isEmpty) return null;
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
      if (declaredLength != null && declaredLength > maxMediaDownloadBytes) {
        await _discardStream(streamedResp.stream);
        return null;
      }

      final bytes = await _readBoundedBytes(streamedResp.stream, timeout);
      if (bytes == null) return null;

      final respContentType =
          streamedResp.headers['content-type']?.toLowerCase() ?? '';
      return classifyMediaBytes(
        bytes,
        explicitSvg: candidate.isSvg || respContentType.contains('svg'),
      );
    }
  }

  Future<Uint8List?> _readBoundedBytes(
    http.ByteStream stream,
    Duration timeout,
  ) async {
    final builder = BytesBuilder(copy: false);
    var receivedBytes = 0;
    await for (final chunk in stream.timeout(timeout)) {
      receivedBytes += chunk.length;
      if (receivedBytes > maxMediaDownloadBytes) {
        return null;
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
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
    if (scheme != 'https' && !sameOrigin) return false;
    if (sameOrigin) return true;

    final literalIp = InternetAddress.tryParse(uri.host);
    final List<InternetAddress> resolved;
    if (literalIp != null) {
      resolved = <InternetAddress>[literalIp];
    } else {
      try {
        resolved = await hostLookup(uri.host).timeout(timeout);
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

  static bool _isSameOrigin(Uri a, Uri b) {
    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        a.port == b.port;
  }

  static bool _isBlockedIpv4Bytes(List<int> raw) {
    if (raw.length != 4) return true;
    final b0 = raw[0];
    final b1 = raw[1];
    if (b0 == 0 || b0 == 10 || b0 == 127 || b0 >= 224) return true;
    if (b0 == 100 && (b1 & 0xC0) == 64) return true;
    if (b0 == 169 && b1 == 254) return true;
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
    if (b0 == 192 && b1 == 168) return true;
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
      var allZero = true;
      for (final b in raw) {
        if (b != 0) {
          allZero = false;
          break;
        }
      }
      if (allZero) return true;
      var isV6Loopback = raw[15] == 1;
      for (var i = 0; i < 15 && isV6Loopback; i++) {
        if (raw[i] != 0) isV6Loopback = false;
      }
      if (isV6Loopback) return true;
      if ((raw[0] & 0xFE) == 0xFC) return true;
      if (raw[0] == 0xFE && (raw[1] & 0xC0) == 0x80) return true;
      if (raw[0] == 0xFF) return true;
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
}

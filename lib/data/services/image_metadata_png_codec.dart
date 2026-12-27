part of 'image_metadata_service.dart';

/// PNG 元数据 Chunk 编解码、嵌入与隐写/文本块抹除分部
abstract final class _ImageMetadataPngCodec {
  /// 将标准的 NovelAI 元数据文本块 (Title, Software, Source, Description, Comment) 嵌入到 PNG 中
  static Uint8List embedNovelAiMetadata({
    required Uint8List pngBytes,
    required NaiGenerationParams params,
    required int seed,
  }) {
    if (!ImageMetadataService.isPngHeader(pngBytes)) return pngBytes;

    try {
      final commentJson = jsonEncode(params.toMetadataComment(seed: seed));
      final chunks = PngIsolateCodec.chunks(pngBytes);
      final output = BytesBuilder(copy: false);
      output.add(Uint8List.sublistView(pngBytes, 0, 8)); // PNG 签名

      var inserted = false;
      for (final chunk in chunks) {
        // 在 IHDR 之后立即插入元数据块
        if (!inserted && chunk.type != 'IHDR') {
          inserted = true;
          _writeTextChunk(output, 'Title', 'AI generated image');
          _writeTextChunk(output, 'Software', 'NovelAI');
          _writeTextChunk(output, 'Source', params.model.label);
          _writeTextChunk(output, 'Description', params.effectivePrompt);
          _writeTextChunk(output, 'Comment', commentJson);
        }
        // 过滤旧的重名文本块，避免重复
        if (chunk.type == 'tEXt' ||
            chunk.type == 'iTXt' ||
            chunk.type == 'zTXt') {
          final entry =
              _decodeTextChunk(chunk.data) ??
              _decodeInternationalTextChunk(chunk.data) ??
              _decodeCompressedTextChunk(chunk.data);
          if (entry != null &&
              {
                'Title',
                'Software',
                'Source',
                'Description',
                'Comment',
              }.contains(entry.$1)) {
            continue;
          }
        }
        output.add(chunk.rawBytes);
      }

      if (!inserted) {
        _writeTextChunk(output, 'Title', 'AI generated image');
        _writeTextChunk(output, 'Software', 'NovelAI');
        _writeTextChunk(output, 'Source', params.model.label);
        _writeTextChunk(output, 'Description', params.effectivePrompt);
        _writeTextChunk(output, 'Comment', commentJson);
      }

      return output.toBytes();
    } catch (_) {
      return pngBytes;
    }
  }

  /// 判断文本是否可完整映射到 Latin-1 (PNG tEXt 块规范编码)。
  static bool _isLatin1Text(String text) => text.runes.every((r) => r <= 0xFF);

  /// 写入 PNG 文本块，遵循 PNG 规范保证官方读取器不乱码：
  /// - 文本可映射 Latin-1 时写 tEXt (规范规定 tEXt 为 Latin-1 字节)；
  /// - 含中文等非 Latin-1 字符时改写未压缩 iTXt (规范规定的 UTF-8 国际文本块)。
  /// 修复前直接把 UTF-8 字节塞进 tEXt，官方读取器按 Latin-1 解码出乱码。
  static void _writeTextChunk(
    BytesBuilder builder,
    String keyword,
    String text,
  ) {
    final keywordBytes = latin1.encode(keyword);
    if (_isLatin1Text(text)) {
      final textBytes = latin1.encode(text);
      final data = Uint8List(keywordBytes.length + 1 + textBytes.length);
      data.setAll(0, keywordBytes);
      data[keywordBytes.length] = 0; // null 分隔符
      data.setAll(keywordBytes.length + 1, textBytes);
      PngIsolateCodec.writeChunk(builder, 'tEXt', data);
    } else {
      final textBytes = utf8.encode(text);
      // keyword 终止符 + 压缩标志 0 (未压缩) + 压缩方法 0 + 空语言标签 + 空翻译关键词，共 5 个零字节
      final data = Uint8List(keywordBytes.length + 5 + textBytes.length);
      data.setAll(0, keywordBytes);
      data.setAll(keywordBytes.length + 5, textBytes);
      PngIsolateCodec.writeChunk(builder, 'iTXt', data);
    }
  }

  // ==================== 3. 元数据删除 / 抹除 (Strip Metadata) ====================

  static Uint8List stripPngMetadata(Uint8List bytes) {
    if (PngIsolateCodec.isPng(bytes) && !PngIsolateCodec.mayHaveAlpha(bytes)) {
      return PngIsolateCodec.stripTextChunks(bytes);
    }
    final image = decodeExportPixels(bytes);
    final rgb = ImageMetadataService.stripStealthAlpha(image.rgba);
    return PngIsolateCodec.encode(image, rgb: rgb);
  }

  /// PNG tEXt/zTXt 正文解码：优先按 UTF-8 解码 (官方网页可能把 UTF-8 字节写入
  /// tEXt 块)，字节序列不是合法 UTF-8 时回退 Latin-1 以兼容老图。
  /// 纯 ASCII 内容两种编码结果一致，不受探测影响。
  static String _decodeTextChunkValue(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  static (String, String)? _decodeTextChunk(Uint8List data) {
    final separator = data.indexOf(0);
    if (separator <= 0) return null;
    return (
      latin1.decode(data.sublist(0, separator)),
      _decodeTextChunkValue(data.sublist(separator + 1)),
    );
  }

  static const int _maxTextChunkDecodedBytes = 4 * 1024 * 1024;

  static (String, String)? _decodeInternationalTextChunk(Uint8List data) {
    final keywordEnd = data.indexOf(0);
    if (keywordEnd <= 0 || keywordEnd + 5 > data.length) return null;

    var cursor = keywordEnd + 1;
    final compressionFlag = data[cursor++];
    final compressionMethod = data[cursor++];
    final languageEnd = data.indexOf(0, cursor);
    if (languageEnd < 0) return null;
    cursor = languageEnd + 1;
    final translatedKeywordEnd = data.indexOf(0, cursor);
    if (translatedKeywordEnd < 0) return null;
    cursor = translatedKeywordEnd + 1;

    List<int> textBytes = data.sublist(cursor);
    if (compressionFlag == 1) {
      if (compressionMethod != 0) return null;
      try {
        textBytes = BoundedDecompression.zlibDecode(
          textBytes,
          maxBytes: _maxTextChunkDecodedBytes,
        );
      } catch (_) {
        return null;
      }
    } else if (compressionFlag != 0) {
      return null;
    }

    try {
      return (
        latin1.decode(data.sublist(0, keywordEnd)),
        utf8.decode(textBytes),
      );
    } catch (_) {
      return null;
    }
  }

  static (String, String)? _decodeCompressedTextChunk(Uint8List data) {
    final keywordEnd = data.indexOf(0);
    if (keywordEnd <= 0 || keywordEnd + 2 > data.length) return null;
    final compressionMethod = data[keywordEnd + 1];
    if (compressionMethod != 0) return null;
    try {
      final decoded = BoundedDecompression.zlibDecode(
        data.sublist(keywordEnd + 2),
        maxBytes: _maxTextChunkDecodedBytes,
      );
      return (
        latin1.decode(data.sublist(0, keywordEnd)),
        _decodeTextChunkValue(decoded),
      );
    } catch (_) {
      return null;
    }
  }
}

// ==================== Isolate 入口 (统一走 isolated_compute) ====================

ImageMetadataResult? _parseMetadataIsolate(IsolateBytes bytes) {
  return ImageMetadataService.parseMetadata(bytes.materialize());
}

Uint8List _stripMetadataIsolate(IsolateBytes bytes) =>
    ImageMetadataService.stripPngMetadata(bytes.materialize());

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
      final chunks = _parsePngChunks(pngBytes);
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
      _writeChunk(builder, 'tEXt', data);
    } else {
      final textBytes = utf8.encode(text);
      // keyword 终止符 + 压缩标志 0 (未压缩) + 压缩方法 0 + 空语言标签 + 空翻译关键词，共 5 个零字节
      final data = Uint8List(keywordBytes.length + 5 + textBytes.length);
      data.setAll(0, keywordBytes);
      data.setAll(keywordBytes.length + 5, textBytes);
      _writeChunk(builder, 'iTXt', data);
    }
  }

  // ==================== 3. 元数据删除 / 抹除 (Strip Metadata) ====================

  /// 抹除 PNG 图片的所有元数据文本块和 Alpha LSB 隐写数据
  static Future<Uint8List> stripPngMetadataAsync(Uint8List bytes) async {
    if (ImageMetadataService.isPngHeader(bytes) && !pngMayHaveAlpha(bytes)) {
      return runIsolated(_stripPngTextIsolate, IsolateBytes(bytes));
    }
    final decoded = await decodeToRawRgba(bytes);
    if (decoded == null) return bytes;
    final rgba = await runIsolated(_clearAlphaIsolate, (
      bytes: IsolateBytes(decoded.rgba),
      clearAlpha: pngMayHaveAlpha(bytes),
    ));
    return encodeRawRgbaToPng(rgba, decoded.width, decoded.height);
  }

  /// RGB PNG 无 alpha 时只删除文本/私有块，无需解码整幅图像。
  static bool pngMayHaveAlpha(Uint8List bytes) {
    if (!ImageMetadataService.isPngHeader(bytes) || bytes.length < 33) {
      return false;
    }
    final type = bytes[25];
    if (type == 4 || type == 6) return true;
    return _parsePngChunks(bytes).any((chunk) => chunk.type == 'tRNS');
  }

  static void clearAlphaLsbInPlace(Uint8List rgba) {
    for (var i = 3; i < rgba.length; i += 4) {
      rgba[i] &= 0xFE;
    }
  }

  static Uint8List _clearAlphaIsolate(
    ({IsolateBytes bytes, bool clearAlpha}) task,
  ) {
    final rgba = task.bytes.materialize();
    if (task.clearAlpha) clearAlphaLsbInPlace(rgba);
    return rgba;
  }

  static Uint8List stripPngTextChunks(Uint8List bytes) {
    if (!ImageMetadataService.isPngHeader(bytes)) return bytes;
    const removed = {'tEXt', 'iTXt', 'zTXt', 'eXIf', 'dSIG', 'prWm'};
    final output = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(bytes, 0, 8));
    for (final chunk in _parsePngChunks(bytes)) {
      if (!removed.contains(chunk.type)) output.add(chunk.rawBytes);
    }
    return output.takeBytes();
  }

  /// 同步抹除 PNG 图片元数据
  static Uint8List stripPngMetadata(Uint8List bytes) {
    if (!ImageMetadataService.isPngHeader(bytes)) {
      // 非 PNG 图片通过解码/重新编码抹除元数据
      try {
        final decoded = img.decodeImage(bytes);
        if (decoded != null) {
          decoded.textData = null;
          decoded.iccProfile = null;
          return Uint8List.fromList(img.encodePng(decoded));
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'ImageMetadataPngCodec',
          operation: 'stripPngMetadata.nonPngReencode',
          error: e,
          stackTrace: st,
        );
      }
      return bytes;
    }

    try {
      // 1. 解析并过滤 PNG chunks，剔除 tEXt, iTXt, zTXt, eXIf, dSIG, XML
      final chunks = _parsePngChunks(bytes);
      final metadataChunkTypes = {
        'tEXt',
        'iTXt',
        'zTXt',
        'eXIf',
        'dSIG',
        'prWm',
      };

      final output = BytesBuilder(copy: false);
      output.add(bytes.sublist(0, 8)); // PNG 签名

      for (final chunk in chunks) {
        if (!metadataChunkTypes.contains(chunk.type)) {
          output.add(chunk.rawBytes);
        }
      }

      final filteredBytes = output.toBytes();

      // 2. 清除 Alpha 通道 LSB 隐写位 (彻底防止隐写数据残留)
      final decoded = img.decodePng(filteredBytes);
      if (decoded != null && decoded.hasAlpha) {
        for (var x = 0; x < decoded.width; x++) {
          for (var y = 0; y < decoded.height; y++) {
            final p = decoded.getPixel(x, y);
            p.a = p.a.toInt() & 0xFE;
          }
        }
        return Uint8List.fromList(img.encodePng(decoded));
      }

      return filteredBytes;
    } catch (_) {
      return bytes;
    }
  }

  // ==================== 4. 统一导出处理管道 ====================
  // (可见水印合成 / 盲水印 / 元数据抹除统一管道已迁至 WatermarkService.processExportImage)

  // ==================== 私有辅助方法 ====================

  static List<_PngChunk> _parsePngChunks(Uint8List bytes) {
    final chunks = <_PngChunk>[];
    var offset = 8;

    while (offset < bytes.length) {
      if (offset + 12 > bytes.length) break;

      final length = ByteData.sublistView(
        bytes,
        offset,
        offset + 4,
      ).getUint32(0);

      final type = latin1.decode(bytes.sublist(offset + 4, offset + 8));
      if (offset + 12 + length > bytes.length) break;

      final data = Uint8List.sublistView(
        bytes,
        offset + 8,
        offset + 8 + length,
      );
      chunks.add(
        _PngChunk(
          type,
          data,
          Uint8List.sublistView(bytes, offset, offset + 12 + length),
        ),
      );
      offset += 12 + length;
    }

    return chunks;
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

  static void _writeChunk(BytesBuilder builder, String type, Uint8List data) {
    final lengthBytes = ByteData(4)..setUint32(0, data.length);
    builder.add(lengthBytes.buffer.asUint8List());

    final typeBytes = latin1.encode(type);
    builder.add(typeBytes);
    builder.add(data);

    final crcInput = Uint8List(typeBytes.length + data.length);
    crcInput.setAll(0, typeBytes);
    crcInput.setAll(typeBytes.length, data);
    final crc = _crc32(crcInput);
    final crcBytes = ByteData(4)..setUint32(0, crc);
    builder.add(crcBytes.buffer.asUint8List());
  }

  static int _crc32(Uint8List data) {
    const table = [
      0x00000000,
      0x77073096,
      0xee0e612c,
      0x990951ba,
      0x076dc419,
      0x706af48f,
      0xe963a535,
      0x9e6495a3,
      0x0edb8832,
      0x79dcb8a4,
      0xe0d5e91e,
      0x97d2d988,
      0x09b64c2b,
      0x7eb17cbd,
      0xe7b82d07,
      0x90bf1d91,
      0x1db71064,
      0x6ab020f2,
      0xf3b97148,
      0x84be41de,
      0x1adad47d,
      0x6ddde4eb,
      0xf4d4b551,
      0x83d385c7,
      0x136c9856,
      0x646ba8c0,
      0xfd62f97a,
      0x8a65c9ec,
      0x14015c4f,
      0x63066cd9,
      0xfa0f3d63,
      0x8d080df5,
      0x3b6e20c8,
      0x4c69105e,
      0xd56041e4,
      0xa2677172,
      0x3c03e4d1,
      0x4b04d447,
      0xd20d85fd,
      0xa50ab56b,
      0x35b5a8fa,
      0x42b2986c,
      0xdbbbc9d6,
      0xacbcf940,
      0x32d86ce3,
      0x45df5c75,
      0xdcd60dcf,
      0xabd13d59,
      0x26d930ac,
      0x51de003a,
      0xc8d75180,
      0xbfd06116,
      0x21b4f4b5,
      0x56b3c423,
      0xcfba9599,
      0xb8bda50f,
      0x2802b89e,
      0x5f058808,
      0xc60cd9b2,
      0xb10be924,
      0x2f6f7c87,
      0x58684c11,
      0xc1611dab,
      0xb6662d3d,
      0x76dc4190,
      0x01db7106,
      0x98d220bc,
      0xefd5102a,
      0x71b18589,
      0x06b6b51f,
      0x9fbfe4a5,
      0xe8b8d433,
      0x7807c9a2,
      0x0f00f934,
      0x9609a88e,
      0xe10e9818,
      0x7f6a0dbb,
      0x086d3d2d,
      0x91646c97,
      0xe6635c01,
      0x6b6b51f4,
      0x1c6c6162,
      0x856530d8,
      0xf262004e,
      0x6c0695ed,
      0x1b01a57b,
      0x8208f4c1,
      0xf50fc457,
      0x65b0d9c6,
      0x12b7e950,
      0x8bbeb8ea,
      0xfcb9887c,
      0x62dd1ddf,
      0x15da2d49,
      0x8cd37cf3,
      0xfbd44c65,
      0x4db26158,
      0x3ab551ce,
      0xa3bc0074,
      0xd4bb30e2,
      0x4adfa541,
      0x3dd895d7,
      0xa4d1c46d,
      0xd3d6f4fb,
      0x4369e96a,
      0x346ed9fc,
      0xad678846,
      0xda60b8d0,
      0x44042d73,
      0x33031de5,
      0xaa0a4c5f,
      0xdd0d7cc9,
      0x5005713c,
      0x270241aa,
      0xbe0b1010,
      0xc90c2086,
      0x5768b525,
      0x206f85b3,
      0xb966d409,
      0xce61e49f,
      0x5edef90e,
      0x29d9c998,
      0xb0d09822,
      0xc7d7a8b4,
      0x59b33d17,
      0x2eb40d81,
      0xb7bd5c3b,
      0xc0ba6cad,
      0xedb88320,
      0x9abfb3b6,
      0x03b6e20c,
      0x74b1d29a,
      0xead54739,
      0x9dd277af,
      0x04db2615,
      0x73dc1683,
      0xe3630b12,
      0x94643b84,
      0x0d6d6a3e,
      0x7a6a5aa8,
      0xe40ecf0b,
      0x9309ff9d,
      0x0a00ae27,
      0x7d079eb1,
      0xf00f9344,
      0x8708a3d2,
      0x1e01f268,
      0x6906c2fe,
      0xf762575d,
      0x806567cb,
      0x196c3671,
      0x6e6b06e7,
      0xfed41b76,
      0x89d32be0,
      0x10da7a5a,
      0x67dd4acc,
      0xf9b9df6f,
      0x8ebeeff9,
      0x17b7be43,
      0x60b08ed5,
      0xd6d6a3e8,
      0xa1d1937e,
      0x38d8c2c4,
      0x4fdff252,
      0xd1bb67f1,
      0xa6bc5767,
      0x3fb506dd,
      0x48b2364b,
      0xd80d2bda,
      0xaf0a1b4c,
      0x36034af6,
      0x41047a60,
      0xdf60efc3,
      0xa867df55,
      0x316e8eef,
      0x4669be79,
      0xcb61b38c,
      0xbc66831a,
      0x256fd2a0,
      0x5268e236,
      0xcc0c7795,
      0xbb0b4703,
      0x220216b9,
      0x5505262f,
      0xc5ba3bbe,
      0xb2bd0b28,
      0x2bb45a92,
      0x5cb36a04,
      0xc2d7ffa7,
      0xb5d0cf31,
      0x2cd99e8b,
      0x5bdeae1d,
      0x9b64c2b0,
      0xec63f226,
      0x756aa39c,
      0x026d930a,
      0x9c0906a9,
      0xeb0e363f,
      0x72076785,
      0x05005713,
      0x95bf4a82,
      0xe2b87a14,
      0x7bb12bae,
      0x0cb61b38,
      0x92d28e9b,
      0xe5d5be0d,
      0x7cdcefb7,
      0x0bdbdf21,
      0x86d3d2d4,
      0xf1d4e242,
      0x68ddb3f8,
      0x1fda836e,
      0x81be16cd,
      0xf6b9265b,
      0x6fb077e1,
      0x18b74777,
      0x88085ae6,
      0xff0f6a70,
      0x66063bca,
      0x11010b5c,
      0x8f659eff,
      0xf862ae69,
      0x616bffd3,
      0x166ccf45,
      0xa00ae278,
      0xd70dd2ee,
      0x4e048354,
      0x3903b3c2,
      0xa7672661,
      0xd06016f7,
      0x4969474d,
      0x3e6e77db,
      0xaed16a4a,
      0xd9d65adc,
      0x40df0b66,
      0x37d83bf0,
      0xa9bcae53,
      0xdebb9ec5,
      0x47b2cf7f,
      0x30b5ffe9,
      0xbdbdf21c,
      0xcabac28a,
      0x53b39330,
      0x24b4a3a6,
      0xbad03605,
      0xcdd70693,
      0x54de5729,
      0x23d967bf,
      0xb3667a2e,
      0xc4614ab8,
      0x5d681b02,
      0x2a6f2b94,
      0xb40bbe37,
      0xc30c8ea1,
      0x5a05df1b,
      0x2d02ef8d,
    ];

    var crc = 0xffffffff;
    for (final byte in data) {
      crc = (crc >>> 8) ^ table[(crc ^ byte) & 0xff];
    }
    return crc ^ 0xffffffff;
  }
}

class _PngChunk {
  const _PngChunk(this.type, this.data, this.rawBytes);
  final String type;
  final Uint8List data;
  final Uint8List rawBytes;
}

// ==================== Isolate 入口 (统一走 isolated_compute) ====================

ImageMetadataResult? _parseMetadataIsolate(IsolateBytes bytes) {
  return ImageMetadataService.parseMetadata(bytes.materialize());
}

Uint8List _stripPngTextIsolate(IsolateBytes bytes) =>
    ImageMetadataService.stripPngTextChunks(bytes.materialize());

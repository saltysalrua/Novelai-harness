import 'dart:io';
import 'dart:typed_data';

/// 8 位非预乘像素。只在导出 isolate 内使用，不传输展开后的大缓冲。
typedef ExportPixels = ({int width, int height, Uint8List rgba});

/// PNG 读写只依赖 Dart 原生 zlib，调用方在后台 isolate 内执行。
abstract final class PngIsolateCodec {
  static const _signature = [137, 80, 78, 71, 13, 10, 26, 10];
  static const _metadata = {'tEXt', 'iTXt', 'zTXt', 'eXIf', 'dSIG', 'prWm'};

  static bool isPng(Uint8List bytes) {
    if (bytes.length < _signature.length) return false;
    for (var i = 0; i < _signature.length; i++) {
      if (bytes[i] != _signature[i]) return false;
    }
    return true;
  }

  /// 复用输入视图，元数据读取和无 Alpha 脱敏都不复制 IDAT。
  static Iterable<({String type, Uint8List data, Uint8List rawBytes})> chunks(
    Uint8List bytes,
  ) sync* {
    final view = ByteData.sublistView(bytes);
    var offset = 8;
    while (offset + 12 <= bytes.length) {
      final end = offset + 12 + view.getUint32(offset);
      if (end > bytes.length) break;
      final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
      yield (
        type: type,
        data: Uint8List.sublistView(bytes, offset + 8, end - 4),
        rawBytes: Uint8List.sublistView(bytes, offset, end),
      );
      if (type == 'IEND') break;
      offset = end;
    }
  }

  static bool mayHaveAlpha(Uint8List bytes) {
    if (!isPng(bytes) || bytes.length < 33) return false;
    if (bytes[25] == 4 || bytes[25] == 6) return true;
    // tRNS 必须在第一个 IDAT 前。
    for (final chunk in chunks(bytes)) {
      if (chunk.type == 'tRNS') return true;
      if (chunk.type == 'IDAT') break;
    }
    return false;
  }

  static Uint8List stripTextChunks(Uint8List bytes) {
    if (!isPng(bytes)) return bytes;
    final output = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(bytes, 0, 8));
    for (final chunk in chunks(bytes)) {
      if (!_metadata.contains(chunk.type)) output.add(chunk.rawBytes);
    }
    return output.length == bytes.length ? bytes : output.takeBytes();
  }

  /// 常见的非交错 RGB/RGBA 直接解码。其他合法格式交给通用图片解码器。
  static ExportPixels? tryDecode(Uint8List bytes) {
    if (!isPng(bytes)) return null;
    final header = ByteData.sublistView(bytes);
    if (bytes.length < 33 ||
        header.getUint32(8) != 13 ||
        header.getUint32(12) != 0x49484452) {
      throw const FormatException('Invalid PNG header');
    }
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    // 先检查尺寸，避免损坏的 IHDR 触发无界分配。支持 8192 × 8192 超分图。
    if (height == 0 || width == 0 || width > (64 * 1024 * 1024) ~/ height) {
      throw const FormatException('Invalid or oversized PNG dimensions');
    }
    final color = bytes[25];
    if (bytes[24] != 8 ||
        (color != 2 && color != 6) ||
        bytes[26] != 0 ||
        bytes[27] != 0 ||
        bytes[28] != 0 ||
        (color == 2 && mayHaveAlpha(bytes))) {
      return null;
    }
    final rows = _PngRows(width, height, color == 6 ? 4 : 3);
    final decoder = ZLibDecoder().startChunkedConversion(rows);
    for (final chunk in chunks(bytes)) {
      if (chunk.type == 'IDAT') decoder.add(chunk.data);
    }
    decoder.close();
    return (width: width, height: height, rgba: rows.rgba);
  }

  /// 逐行 Sub 滤镜。输出 RGB 时跳过 Alpha，不另建整图 RGB 副本。
  static Uint8List encode(ExportPixels image, {bool rgb = false}) {
    final (:width, :height, :rgba) = image;
    final header = ByteData(13)
      ..setUint32(0, width)
      ..setUint32(4, height)
      ..setUint8(8, 8)
      ..setUint8(9, rgb ? 2 : 6);
    final output = BytesBuilder(copy: false)..add(_signature);
    writeChunk(output, 'IHDR', header.buffer.asUint8List());
    final encoder = ZLibEncoder(
      level: 3,
    ).startChunkedConversion(_IdatSink(output));
    final channels = rgb ? 3 : 4;
    final row = Uint8List(1 + width * channels)..[0] = 1;
    for (var y = 0; y < height; y++) {
      final start = y * width * 4;
      row.setRange(1, 1 + channels, rgba, start);
      var dst = 1 + channels;
      final end = start + width * 4;
      for (var i = start + 4; i < end; i += 4) {
        row[dst++] = rgba[i] - rgba[i - 4];
        row[dst++] = rgba[i + 1] - rgba[i - 3];
        row[dst++] = rgba[i + 2] - rgba[i - 2];
        if (!rgb) row[dst++] = rgba[i + 3] - rgba[i - 1];
      }
      encoder.add(row);
    }
    encoder.close();
    writeChunk(output, 'IEND', const []);
    return output.takeBytes();
  }

  static final _crcTable = Uint32List.fromList(
    List<int>.generate(256, (n) {
      var value = n;
      for (var i = 0; i < 8; i++) {
        value = (value >>> 1) ^ (value.isOdd ? 0xedb88320 : 0);
      }
      return value;
    }),
  );

  static void writeChunk(BytesBuilder output, String type, List<int> data) {
    final name = type.codeUnits;
    final table = _crcTable;
    var crc = 0xffffffff;
    for (final byte in name) {
      crc = (crc >>> 8) ^ table[(crc ^ byte) & 0xff];
    }
    for (var i = 0; i < data.length; i++) {
      crc = (crc >>> 8) ^ table[(crc ^ data[i]) & 0xff];
    }
    output
      ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
      ..add(name)
      ..add(data)
      ..add((ByteData(4)..setUint32(0, crc ^ 0xffffffff)).buffer.asUint8List());
  }
}

/// 一个连续的 zlib 流可以跨越多个 IDAT。直接写出压缩块，省去中间拼接。
final class _IdatSink implements Sink<List<int>> {
  _IdatSink(this.output);
  final BytesBuilder output;

  @override
  void add(List<int> data) => PngIsolateCodec.writeChunk(output, 'IDAT', data);

  @override
  void close() {}
}

/// 解压块与行边界无关。只保留相邻两行，按 IHDR 限定解压输出长度。
final class _PngRows implements Sink<List<int>> {
  _PngRows(int width, int height, this.channels)
    : rgba = Uint8List(width * height * 4),
      _current = Uint8List(width * channels + 1),
      _previous = Uint8List(width * channels + 1);

  final int channels;
  final Uint8List rgba;
  Uint8List _current;
  Uint8List _previous;
  int _filled = 0;
  int _written = 0;

  @override
  void add(List<int> data) {
    var offset = 0;
    while (offset < data.length) {
      if (_written == rgba.length) {
        throw const FormatException('Excess PNG data');
      }
      final count = (data.length - offset).clamp(0, _current.length - _filled);
      _current.setRange(_filled, _filled + count, data, offset);
      _filled += count;
      offset += count;
      if (_filled != _current.length) continue;
      _unfilter(_current, _previous, channels);
      if (channels == 4) {
        final end = _written + _current.length - 1;
        rgba.setRange(_written, end, _current, 1);
        _written = end;
      } else {
        for (var i = 1; i < _current.length; i += 3) {
          rgba[_written++] = _current[i];
          rgba[_written++] = _current[i + 1];
          rgba[_written++] = _current[i + 2];
          rgba[_written++] = 255;
        }
      }
      final previous = _previous;
      _previous = _current;
      _current = previous;
      _filled = 0;
    }
  }

  @override
  void close() {
    if (_written != rgba.length) {
      throw const FormatException('Truncated PNG data');
    }
  }

  static void _unfilter(Uint8List row, Uint8List prev, int step) {
    switch (row[0]) {
      case 0:
        return;
      case 1:
        for (var i = step + 1; i < row.length; i++) {
          row[i] += row[i - step];
        }
      case 2:
        for (var i = 1; i < row.length; i++) {
          row[i] += prev[i];
        }
      case 3:
        for (var i = 1; i < row.length; i++) {
          final left = i > step ? row[i - step] : 0;
          row[i] += (left + prev[i]) >> 1;
        }
      case 4:
        for (var i = 1; i < row.length; i++) {
          final left = i > step ? row[i - step] : 0;
          final up = prev[i];
          final corner = i > step ? prev[i - step] : 0;
          final pa = (up - corner).abs();
          final pb = (left - corner).abs();
          final pc = (left + up - 2 * corner).abs();
          row[i] += pa <= pb && pa <= pc
              ? left
              : pb <= pc
              ? up
              : corner;
        }
      default:
        throw const FormatException('Invalid PNG row filter');
    }
  }
}

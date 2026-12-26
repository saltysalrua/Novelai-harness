import 'dart:typed_data';

/// 流式 length-prefixed 二进制帧缓冲区（支持大端 4 字节长度头）
class ByteFrameBuffer {
  Uint8List _buffer = Uint8List(4096);
  int _readOffset = 0;
  int _writeOffset = 0;

  int get available => _writeOffset - _readOffset;

  void append(List<int> chunk) {
    if (chunk.isEmpty) return;
    final rem = available;
    final needed = rem + chunk.length;
    if (_writeOffset + chunk.length > _buffer.length) {
      if (needed <= _buffer.length) {
        if (rem > 0) {
          _buffer.setRange(0, rem, _buffer, _readOffset);
        }
        _readOffset = 0;
        _writeOffset = rem;
      } else {
        var newCap = _buffer.length * 2;
        while (newCap < needed) {
          newCap *= 2;
        }
        final next = Uint8List(newCap);
        if (rem > 0) {
          next.setRange(0, rem, _buffer, _readOffset);
        }
        _buffer = next;
        _readOffset = 0;
        _writeOffset = rem;
      }
    }
    _buffer.setRange(_writeOffset, _writeOffset + chunk.length, chunk);
    _writeOffset += chunk.length;
  }

  int peekUint32BE() {
    return (_buffer[_readOffset] << 24) |
        (_buffer[_readOffset + 1] << 16) |
        (_buffer[_readOffset + 2] << 8) |
        _buffer[_readOffset + 3];
  }

  Uint8List takeFrame(int messageLength) {
    final start = _readOffset + 4;
    final end = start + messageLength;
    final frame = _buffer.sublist(start, end);
    _readOffset = end;
    if (_readOffset == _writeOffset) {
      _readOffset = 0;
      _writeOffset = 0;
    }
    return frame;
  }

  Uint8List takeRemaining() {
    if (available <= 0) return Uint8List(0);
    final out = _buffer.sublist(_readOffset, _writeOffset);
    _readOffset = 0;
    _writeOffset = 0;
    return out;
  }
}

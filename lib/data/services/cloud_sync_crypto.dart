import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';

/// 端到端加密/解密异常（口令错误、密文被篡改或格式损坏）
class CloudSyncCryptoException implements Exception {
  final String message;
  const CloudSyncCryptoException(this.message);

  @override
  String toString() => message;
}

/// 客户端端到端认证加密服务 (纯 Dart 零原生依赖)
///
/// 算法套件：
/// - 密钥派生：PBKDF2-HMAC-SHA256 (默认 100,000 轮，输出 64 字节拆为 32B 加密密钥 + 32B MAC 密钥)
/// - 流加密：ChaCha20 (RFC 8439，256-bit key + 96-bit nonce + 32-bit counter)
/// - 完整性认证：HMAC-SHA256 (Encrypt-then-MAC，覆盖 version || salt || nonce || ciphertext)
class CloudSyncCrypto {
  static const int currentVersion = 1;
  static const String algorithmName = 'chacha20-hmac-sha256-pbkdf2';
  static const int defaultIterations = 100000;
  static const int saltLength = 16;
  static const int nonceLength = 12;

  /// 将 JSON 对象端到端加密为可安全存入云端 D1 的密文信封
  static Map<String, dynamic> encryptJson(
    Map<String, dynamic> payload, {
    required String passphrase,
    int iterations = defaultIterations,
    Uint8List? saltOverride,
    Uint8List? nonceOverride,
  }) {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.isEmpty) {
      throw const CloudSyncCryptoException('端到端加密口令不能为空');
    }
    final salt = saltOverride ?? _randomBytes(saltLength);
    final nonce = nonceOverride ?? _randomBytes(nonceLength);
    if (salt.length != saltLength || nonce.length != nonceLength) {
      throw const CloudSyncCryptoException('加密随机盐或 Nonce 长度非法');
    }

    final keyMaterial = pbkdf2HmacSha256(
      password: Uint8List.fromList(utf8.encode(trimmedPass)),
      salt: salt,
      iterations: iterations,
      dkLen: 64,
    );
    final encKey = Uint8List.sublistView(keyMaterial, 0, 32);
    final macKey = Uint8List.sublistView(keyMaterial, 32, 64);

    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final ciphertext = chacha20Xor(
      key: encKey,
      nonce: nonce,
      counter: 1,
      input: plaintext,
    );
    final mac = _computeMac(
      macKey: macKey,
      version: currentVersion,
      iterations: iterations,
      salt: salt,
      nonce: nonce,
      ciphertext: ciphertext,
    );

    return {
      'v': currentVersion,
      'alg': algorithmName,
      'iter': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ct': base64Encode(ciphertext),
      'mac': base64Encode(mac),
    };
  }

  /// 校验认证标签并解密云端密文信封；口令错误或数据被篡改时抛出异常
  static Map<String, dynamic> decryptJson(
    Map<String, dynamic> envelope, {
    required String passphrase,
  }) {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.isEmpty) {
      throw const CloudSyncCryptoException('请先填写端到端加密口令以解密密钥');
    }
    final version = readJsonNullableInt(envelope, 'v');
    final alg = envelope['alg'] as String?;
    final iterations = readJsonInt(envelope, 'iter', defaultIterations);
    if (version != currentVersion || alg != algorithmName) {
      throw const CloudSyncCryptoException('不支持的加密信封版本或算法');
    }
    if (iterations < 1000 || iterations > 2000000) {
      throw const CloudSyncCryptoException('加密迭代参数非法');
    }

    late final Uint8List salt;
    late final Uint8List nonce;
    late final Uint8List ciphertext;
    late final Uint8List expectedMac;
    try {
      salt = Uint8List.fromList(base64Decode(envelope['salt'] as String));
      nonce = Uint8List.fromList(base64Decode(envelope['nonce'] as String));
      ciphertext = Uint8List.fromList(base64Decode(envelope['ct'] as String));
      expectedMac = Uint8List.fromList(base64Decode(envelope['mac'] as String));
    } catch (_) {
      throw const CloudSyncCryptoException('加密信封编码损坏');
    }
    if (salt.length != saltLength ||
        nonce.length != nonceLength ||
        expectedMac.length != 32) {
      throw const CloudSyncCryptoException('加密信封字段长度非法');
    }

    final keyMaterial = pbkdf2HmacSha256(
      password: Uint8List.fromList(utf8.encode(trimmedPass)),
      salt: salt,
      iterations: iterations,
      dkLen: 64,
    );
    final encKey = Uint8List.sublistView(keyMaterial, 0, 32);
    final macKey = Uint8List.sublistView(keyMaterial, 32, 64);

    final actualMac = _computeMac(
      macKey: macKey,
      version: version!,
      iterations: iterations,
      salt: salt,
      nonce: nonce,
      ciphertext: ciphertext,
    );
    if (!_constantTimeEquals(expectedMac, actualMac)) {
      throw const CloudSyncCryptoException('端到端加密口令错误或云端密文已损坏');
    }

    final plaintext = chacha20Xor(
      key: encKey,
      nonce: nonce,
      counter: 1,
      input: ciphertext,
    );
    try {
      final decoded = jsonDecode(utf8.decode(plaintext));
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncCrypto',
        operation: 'decryptJson.decodePlaintext',
        error: error,
        stackTrace: stackTrace,
      );
    }
    throw const CloudSyncCryptoException('解密后的明文 JSON 格式无效');
  }

  /// 在后台 Isolate 中执行端到端加密，避免 100,000 轮 PBKDF2 阻塞主线程 UI
  static Future<Map<String, dynamic>> encryptJsonAsync(
    Map<String, dynamic> payload, {
    required String passphrase,
    int iterations = defaultIterations,
    Uint8List? saltOverride,
    Uint8List? nonceOverride,
  }) {
    return Isolate.run(
      () => encryptJson(
        payload,
        passphrase: passphrase,
        iterations: iterations,
        saltOverride: saltOverride,
        nonceOverride: nonceOverride,
      ),
    );
  }

  /// 在后台 Isolate 中校验认证标签并解密云端密文信封，避免 PBKDF2 阻塞主线程 UI
  static Future<Map<String, dynamic>> decryptJsonAsync(
    Map<String, dynamic> envelope, {
    required String passphrase,
  }) {
    return Isolate.run(() => decryptJson(envelope, passphrase: passphrase));
  }

  /// PBKDF2-HMAC-SHA256 (RFC 2898)
  static Uint8List pbkdf2HmacSha256({
    required Uint8List password,
    required Uint8List salt,
    required int iterations,
    required int dkLen,
  }) {
    const hLen = 32;
    final blockCount = (dkLen + hLen - 1) ~/ hLen;
    final output = Uint8List(blockCount * hLen);
    final hmac = Hmac(sha256, password);

    final saltWithIndex = Uint8List(salt.length + 4)..setAll(0, salt);
    for (var block = 1; block <= blockCount; block++) {
      saltWithIndex[salt.length] = (block >>> 24) & 0xff;
      saltWithIndex[salt.length + 1] = (block >>> 16) & 0xff;
      saltWithIndex[salt.length + 2] = (block >>> 8) & 0xff;
      saltWithIndex[salt.length + 3] = block & 0xff;

      var u = Uint8List.fromList(hmac.convert(saltWithIndex).bytes);
      final t = Uint8List.fromList(u);
      for (var iter = 1; iter < iterations; iter++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hLen; j++) {
          t[j] ^= u[j];
        }
      }
      output.setAll((block - 1) * hLen, t);
    }
    return Uint8List.sublistView(output, 0, dkLen);
  }

  /// ChaCha20 流加密 / 解密 (RFC 8439)
  static Uint8List chacha20Xor({
    required Uint8List key,
    required Uint8List nonce,
    required int counter,
    required Uint8List input,
  }) {
    if (key.length != 32) {
      throw ArgumentError('ChaCha20 key must be 32 bytes');
    }
    if (nonce.length != 12) {
      throw ArgumentError('ChaCha20 nonce must be 12 bytes');
    }
    final out = Uint8List(input.length);
    final state = Uint32List(16);
    final working = Uint32List(16);
    final keystream = Uint8List(64);
    final ksView = ByteData.sublistView(keystream);

    // "expand 32-byte k"
    state[0] = 0x61707865;
    state[1] = 0x3320646e;
    state[2] = 0x79622d32;
    state[3] = 0x6b206574;

    final keyView = ByteData.sublistView(key);
    for (var i = 0; i < 8; i++) {
      state[4 + i] = keyView.getUint32(i * 4, Endian.little);
    }
    final nonceView = ByteData.sublistView(nonce);
    state[13] = nonceView.getUint32(0, Endian.little);
    state[14] = nonceView.getUint32(4, Endian.little);
    state[15] = nonceView.getUint32(8, Endian.little);

    var blockCounter = counter & 0xffffffff;
    for (var offset = 0; offset < input.length; offset += 64) {
      state[12] = blockCounter;
      blockCounter = (blockCounter + 1) & 0xffffffff;
      working.setAll(0, state);

      for (var round = 0; round < 10; round++) {
        // Column rounds
        _quarterRound(working, 0, 4, 8, 12);
        _quarterRound(working, 1, 5, 9, 13);
        _quarterRound(working, 2, 6, 10, 14);
        _quarterRound(working, 3, 7, 11, 15);
        // Diagonal rounds
        _quarterRound(working, 0, 5, 10, 15);
        _quarterRound(working, 1, 6, 11, 12);
        _quarterRound(working, 2, 7, 8, 13);
        _quarterRound(working, 3, 4, 9, 14);
      }

      for (var i = 0; i < 16; i++) {
        ksView.setUint32(
          i * 4,
          (working[i] + state[i]) & 0xffffffff,
          Endian.little,
        );
      }

      final remaining = input.length - offset;
      final blockLen = remaining < 64 ? remaining : 64;
      for (var i = 0; i < blockLen; i++) {
        out[offset + i] = input[offset + i] ^ keystream[i];
      }
    }
    return out;
  }

  static void _quarterRound(Uint32List x, int a, int b, int c, int d) {
    x[a] = (x[a] + x[b]) & 0xffffffff;
    x[d] = _rotl32(x[d] ^ x[a], 16);
    x[c] = (x[c] + x[d]) & 0xffffffff;
    x[b] = _rotl32(x[b] ^ x[c], 12);
    x[a] = (x[a] + x[b]) & 0xffffffff;
    x[d] = _rotl32(x[d] ^ x[a], 8);
    x[c] = (x[c] + x[d]) & 0xffffffff;
    x[b] = _rotl32(x[b] ^ x[c], 7);
  }

  static int _rotl32(int v, int n) =>
      ((v << n) & 0xffffffff) | ((v & 0xffffffff) >>> (32 - n));

  static Uint8List _computeMac({
    required Uint8List macKey,
    required int version,
    required int iterations,
    required Uint8List salt,
    required Uint8List nonce,
    required Uint8List ciphertext,
  }) {
    final header = ByteData(8)
      ..setUint32(0, version, Endian.big)
      ..setUint32(4, iterations, Endian.big);
    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode(algorithmName))
      ..add(header.buffer.asUint8List())
      ..add(salt)
      ..add(nonce)
      ..add(ciphertext);
    return Uint8List.fromList(
      Hmac(sha256, macKey).convert(builder.takeBytes()).bytes,
    );
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }
}

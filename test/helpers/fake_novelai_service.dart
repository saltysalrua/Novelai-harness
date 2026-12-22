import 'dart:typed_data';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';

import 'test_png_fixtures.dart';

/// 假图服务：跳过网络直接返回测试 PNG 字节拷贝。
class FakeNovelAiService extends NovelAiService {
  final List<int> _responseBytes;

  FakeNovelAiService({List<int>? responseBytes})
    : _responseBytes = responseBytes ?? kTestPngBytes;

  @override
  Future<List<Uint8List>> generateImage({
    required String apiKey,
    required NaiGenerationParams params,
  }) async {
    return [Uint8List.fromList(_responseBytes)];
  }
}

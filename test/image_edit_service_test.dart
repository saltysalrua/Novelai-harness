import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/services/image_edit_service.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';

/// 构造一个仅满足魔数校验的假 PNG 字节 (looksLikeImage 只查文件头)
Uint8List fakePngBytes() => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
]);

Uint8List fakeJpegBytes() =>
    Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);

Map<String, dynamic> chatBody({required dynamic message}) => {
  'choices': [
    {'message': message},
  ],
};

void main() {
  group('ImageEditService.chatCompletionsEndpoint', () {
    test('基础 URL 拼接 /chat/completions', () {
      expect(
        ImageEditService.chatCompletionsEndpoint('https://api.example.com/v1'),
        'https://api.example.com/v1/chat/completions',
      );
      expect(
        ImageEditService.chatCompletionsEndpoint('https://api.example.com/v1/'),
        'https://api.example.com/v1/chat/completions',
      );
      expect(
        ImageEditService.chatCompletionsEndpoint(
          'https://api.example.com/v1/chat/completions',
        ),
        'https://api.example.com/v1/chat/completions',
      );
      expect(ImageEditService.chatCompletionsEndpoint(''), '');
    });
  });

  group('ImageEditService.looksLikeImage', () {
    test('识别 PNG / JPEG / WebP / GIF 魔数，拒绝随机字节', () {
      expect(ImageEditService.looksLikeImage(fakePngBytes()), isTrue);
      expect(ImageEditService.looksLikeImage(fakeJpegBytes()), isTrue);
      expect(
        ImageEditService.looksLikeImage(
          Uint8List.fromList([
            0x52,
            0x49,
            0x46,
            0x46,
            0,
            0,
            0,
            0,
            0x57,
            0x45,
            0x42,
            0x50,
          ]),
        ),
        isTrue,
      );
      expect(
        ImageEditService.looksLikeImage(
          Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 1, 2, 3, 4, 5, 6, 7, 8]),
        ),
        isTrue,
      );
      expect(
        ImageEditService.looksLikeImage(
          Uint8List.fromList(List.filled(20, 0x41)),
        ),
        isFalse,
      );
      expect(
        ImageEditService.looksLikeImage(Uint8List.fromList([1, 2, 3])),
        isFalse,
      );
    });
  });

  group('ImageEditService.editImage', () {
    test('请求体带 modalities 与图片 data URL，解析 message.images 数组', () async {
      final png = fakePngBytes();
      http.Request? captured;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          final body = chatBody(
            message: {
              'content': '已按指令修改完成',
              'images': [
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,${base64Encode(png)}',
                  },
                },
              ],
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        modelId: 'gemini-2.5-flash-image',
        prompt: '把背景换成海滩',
        imageBytes: fakeJpegBytes(),
      );

      expect(result.imageBytes, png);
      expect(result.textReply, '已按指令修改完成');

      // 请求体校验：model / modalities / data URL / 鉴权头
      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent['model'], 'gemini-2.5-flash-image');
      expect(sent['modalities'], ['image', 'text']);
      // 未选比例/分辨率时相关字段不写入
      expect(sent.containsKey('aspect_ratio'), isFalse);
      expect(sent.containsKey('image_config'), isFalse);
      expect(sent.containsKey('extra_body'), isFalse);
      expect(sent.containsKey('size'), isFalse);
      final content = (sent['messages'] as List).first['content'] as List;
      expect(content.first['type'], 'text');
      expect(content.first['text'], '把背景换成海滩');
      expect(
        (content.last['image_url'] as Map)['url'] as String,
        startsWith('data:image/jpeg;base64,'),
      );
      expect(captured!.headers['Authorization'], 'Bearer sk-test');
    });

    test('生图比例与分辨率按多写法写入请求体', () async {
      final png = fakePngBytes();
      http.Request? captured;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          final body = chatBody(
            message: {
              'images': [
                {
                  'type': 'image_url',
                  'image_url': {
                    'url':
                        'data:image/png;base64,${base64Encode(fakePngBytes())}',
                  },
                },
              ],
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'gemini-3.1-flash-image',
        prompt: '重绘成 16:9 宽幅夜景',
        imageBytes: png,
        options: const AiImageEditOptions(
          aspectRatio: '16:9',
          imageResolution: '2K',
        ),
      );

      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent['aspect_ratio'], '16:9');
      expect(sent['size'], '16:9');
      expect(sent['image_config'], {
        'aspect_ratio': '16:9',
        'image_size': '2K',
      });
      expect(sent['extra_body'], {
        'google': {
          'image_config': {'aspect_ratio': '16:9', 'image_size': '2K'},
        },
      });

      // 仅分辨率无比例时：两种协议都传 4K，不能因跟随原图而漏传。
      await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'gemini-3.1-flash-image',
        prompt: '提高分辨率',
        imageBytes: png,
        options: const AiImageEditOptions(imageResolution: '4K'),
      );
      final sent2 = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent2.containsKey('aspect_ratio'), isFalse);
      expect(sent2.containsKey('size'), isFalse);
      expect(sent2['image_config'], {'image_size': '4K'});
      expect(sent2['extra_body'], {
        'google': {
          'image_config': {'image_size': '4K'},
        },
      });

      // 仅指定比例，不覆盖供应商默认分辨率。
      await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'gemini-3.1-flash-image',
        prompt: '保持竖幅',
        imageBytes: png,
        options: const AiImageEditOptions(aspectRatio: '2:3'),
      );
      final sent3 = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent3['image_config'], {'aspect_ratio': '2:3'});
      expect(sent3['extra_body'], {
        'google': {
          'image_config': {'aspect_ratio': '2:3'},
        },
      });
    });

    test('解析 content 字符串内嵌 markdown base64 图片', () async {
      final png = fakePngBytes();
      final dataUrl = 'data:image/png;base64,${base64Encode(png)}';
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          final body = chatBody(
            message: {'content': '修改好了\n![image]($dataUrl)\n请查收'},
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'nano-banana',
        prompt: '改成夜景',
        imageBytes: fakeJpegBytes(),
      );

      expect(result.imageBytes, png);
      // 文字回复剥掉 markdown 图片后剩余文本
      expect(result.textReply, '修改好了\n\n请查收');
    });

    test('解析 content 内容块数组中的 image_url 块', () async {
      final png = fakePngBytes();
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          final body = chatBody(
            message: {
              'content': [
                {'type': 'text', 'text': '已完成编辑'},
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,${base64Encode(png)}',
                  },
                },
              ],
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'gpt-image-1',
        prompt: '增加一条河流',
        imageBytes: fakePngBytes(),
      );

      expect(result.imageBytes, png);
      expect(result.textReply, '已完成编辑');
    });

    test('http 临时链接自动下载取回字节且跨源不携带 Authorization', () async {
      final png = fakePngBytes();
      Map<String, String>? cdnHeaders;
      final service = ImageEditService(
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            expect(
              request.url.toString(),
              'https://cdn.example.com/tmp/img.png',
            );
            cdnHeaders = request.headers;
            return http.Response.bytes(png, 200);
          }
          expect(request.headers['Authorization'], 'Bearer sk-secret-token');
          final body = chatBody(
            message: {
              'content': '![image](https://cdn.example.com/tmp/img.png)',
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-secret-token',
        modelId: 'seedream-4',
        prompt: '重绘整图',
        imageBytes: fakePngBytes(),
      );

      expect(result.imageBytes, png);
      expect(cdnHeaders, isNotNull);
      expect(cdnHeaders!.containsKey('Authorization'), isFalse);
    });

    test('无图片返回时抛出带模型文字回复的错误', () async {
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          final body = chatBody(message: {'content': '我无法处理这张图片'});
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      await expectLater(
        service.editImage(
          baseUrl: 'https://api.example.com/v1',
          apiKey: '',
          modelId: 'gemini-2.5-flash-image',
          prompt: '修改',
          imageBytes: fakePngBytes(),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('我无法处理这张图片'),
          ),
        ),
      );
    });

    test('HTTP 429 触发单次重试后成功', () async {
      final png = fakePngBytes();
      var callCount = 0;
      final service = ImageEditService(
        retryDelay: const Duration(milliseconds: 1),
        httpClient: MockClient((request) async {
          callCount++;
          if (callCount == 1) {
            return http.Response.bytes(utf8.encode('rate limited'), 429);
          }
          final body = chatBody(
            message: {
              'images': [
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,${base64Encode(png)}',
                  },
                },
              ],
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://api.example.com/v1',
        apiKey: '',
        modelId: 'gemini-2.5-flash-image',
        prompt: '修改',
        imageBytes: fakePngBytes(),
      );

      expect(result.imageBytes, png);
      expect(callCount, 2);
    });

    test('服务端错误信息透传到异常文本', () async {
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'error': {'message': 'model not found: nano-banana'},
            }),
            404,
          );
        }),
      );

      await expectLater(
        service.editImage(
          baseUrl: 'https://api.example.com/v1',
          apiKey: '',
          modelId: 'nano-banana',
          prompt: '修改',
          imageBytes: fakePngBytes(),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            allOf(contains('404'), contains('model not found')),
          ),
        ),
      );
    });
  });

  group('LlmModelFetcher.detectImageOutputCapability', () {
    test('识别常见绘图 / 图像编辑模型 ID', () {
      const imageModelIds = [
        'gemini-2.5-flash-image',
        'gemini-2.5-flash-image-preview',
        'gemini-nano-banana-3',
        'google/gemini-nano-banana-3',
        'models/gemini-nano-banana-3',
        'nano-banana',
        'google/gemini-2.5-flash-image',
        'gpt-image-1',
        'dall-e-3',
        'seedream-4.0',
        'seededit-3.0',
        'qwen-image-edit',
        'qwen-image',
        'flux-kontext-max',
        'imagen-4.0-generate',
        'gemini-2.0-flash-preview-image-generation',
      ];
      for (final id in imageModelIds) {
        expect(
          LlmModelFetcher.detectImageOutputCapability(id),
          isTrue,
          reason: id,
        );
      }
    });

    test('vision 多模态模型不误判为绘图模型', () {
      const visionOnlyIds = [
        'gpt-4o',
        'gpt-4o-mini',
        'claude-3-5-sonnet',
        'qwen-vl-max',
        'pixtral-large',
        'deepseek-chat',
        'deepseek-reasoner',
      ];
      for (final id in visionOnlyIds) {
        expect(
          LlmModelFetcher.detectImageOutputCapability(id),
          isFalse,
          reason: id,
        );
      }
    });
  });

  group('Nano Banana 3 协议与多输出支持', () {
    test('interactionsEndpoint 正确规范化 Google 官方与反代地址', () {
      expect(
        ImageEditService.interactionsEndpoint(
          'https://generativelanguage.googleapis.com',
        ),
        'https://generativelanguage.googleapis.com/v1beta/interactions',
      );
      expect(
        ImageEditService.interactionsEndpoint(
          'https://generativelanguage.googleapis.com/v1beta/openai',
        ),
        'https://generativelanguage.googleapis.com/v1beta/interactions',
      );
      expect(
        ImageEditService.interactionsEndpoint(
          'https://generativelanguage.googleapis.com/v1beta/interactions/',
        ),
        'https://generativelanguage.googleapis.com/v1beta/interactions',
      );
      expect(
        ImageEditService.interactionsEndpoint('https://relay.example.com/v1'),
        'https://relay.example.com/v1/interactions',
      );
    });

    test('looksLikeSvg 识别标准 SVG 源码并拒绝位图字节', () {
      expect(
        ImageEditService.looksLikeSvg(
          Uint8List.fromList(
            utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"></svg>'),
          ),
        ),
        isTrue,
      );
      expect(
        ImageEditService.looksLikeSvg(
          Uint8List.fromList(
            utf8.encode('<?xml version="1.0"?><svg viewBox="0 0 10 10"></svg>'),
          ),
        ),
        isTrue,
      );
      expect(ImageEditService.looksLikeSvg(fakePngBytes()), isFalse);
    });

    test(
      'Google Interactions 标准编辑：Api-Revision / 8K / 扩展比例 / 透明背景 / thinking_level 与 interactionId',
      () async {
        final png = fakePngBytes();
        http.Request? captured;
        final service = ImageEditService(
          httpClient: MockClient((request) async {
            captured = request;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'id': 'inter_nb3_001',
                  'model': 'gemini-nano-banana-3',
                  'steps': [
                    {
                      'type': 'thought',
                      'content': [
                        {'type': 'text', 'text': 'internal reasoning'},
                      ],
                    },
                    {
                      'type': 'model_output',
                      'content': [
                        {'type': 'text', 'text': '已抠除背景并输出透明 PNG'},
                        {
                          'type': 'image',
                          'mime_type': 'image/png',
                          'data': base64Encode(png),
                        },
                      ],
                    },
                  ],
                }),
              ),
              200,
            );
          }),
        );

        final result = await service.editImage(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
          apiKey: 'AIza-test',
          modelId: 'models/gemini-nano-banana-3',
          prompt: '保留角色，输出透明背景立绘',
          imageBytes: png,
          protocol: LlmProtocol.googleInteractions,
          options: const AiImageEditOptions(
            aspectRatio: '1:4',
            imageResolution: '8K',
            transparentBackground: true,
            thinkingLevel: 'high',
          ),
        );

        expect(
          captured!.url.toString(),
          'https://generativelanguage.googleapis.com/v1beta/interactions',
        );
        expect(
          captured!.headers['Api-Revision'],
          ImageEditService.googleInteractionsApiRevision,
        );
        expect(captured!.headers['x-goog-api-key'], 'AIza-test');
        expect(captured!.headers.containsKey('Authorization'), isFalse);

        final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
        expect(sent['model'], 'gemini-nano-banana-3');
        expect(sent['response_format'], {
          'type': 'image',
          'image_size': '8K',
          'aspect_ratio': '1:4',
          'mime_type': 'image/png',
          'background': 'transparent',
        });
        expect(sent['generation_config'], {'thinking_level': 'high'});
        expect((sent['input'] as List).length, 2);

        expect(result.interactionId, 'inter_nb3_001');
        expect(result.images.length, 1);
        expect(result.imageBytes, png);
        expect(result.textReply, '已抠除背景并输出透明 PNG');
      },
    );

    test(
      'Google Interactions 多轮编辑传 previous_interaction_id 时不重复上传原图',
      () async {
        final png = fakePngBytes();
        http.Request? captured;
        final service = ImageEditService(
          httpClient: MockClient((request) async {
            captured = request;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'id': 'inter_nb3_002',
                  'outputs': [
                    {
                      'type': 'image',
                      'mime_type': 'image/png',
                      'data': base64Encode(png),
                    },
                  ],
                }),
              ),
              200,
            );
          }),
        );

        final result = await service.editImage(
          baseUrl: 'https://relay.example.com/v1',
          apiKey: 'sk-relay',
          modelId: 'gemini-nano-banana-3',
          prompt: '把丝带改成 #1E3A8A 深蓝色',
          imageBytes: png,
          protocol: LlmProtocol.googleInteractions,
          options: const AiImageEditOptions(
            previousInteractionId: 'inter_nb3_001',
          ),
        );

        // 非官方域名同时附带 Bearer 与 x-goog-api-key
        expect(captured!.headers['Authorization'], 'Bearer sk-relay');
        expect(captured!.headers['x-goog-api-key'], 'sk-relay');

        final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
        expect(sent['previous_interaction_id'], 'inter_nb3_001');
        expect(sent['input'], [
          {'type': 'text', 'text': '把丝带改成 #1E3A8A 深蓝色'},
        ]);
        expect(result.interactionId, 'inter_nb3_002');
        expect(result.imageBytes, png);
      },
    );

    test(
      'Google Interactions 直接超分 (upscale) 严格仅传图片、不含文本与 previous_interaction_id',
      () async {
        final png = fakePngBytes();
        http.Request? captured;
        final service = ImageEditService(
          httpClient: MockClient((request) async {
            captured = request;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'id': 'inter_up_001',
                  'output_image': {
                    'type': 'image',
                    'mime_type': 'image/png',
                    'data': base64Encode(png),
                  },
                }),
              ),
              200,
            );
          }),
        );

        final result = await service.editImage(
          baseUrl: 'https://generativelanguage.googleapis.com',
          apiKey: 'AIza-test',
          modelId: 'gemini-nano-banana-3',
          prompt: '即使这里有残留文字也不应发送',
          imageBytes: png,
          protocol: LlmProtocol.googleInteractions,
          options: const AiImageEditOptions(
            task: AiImageEditTask.upscale,
            imageResolution: '8K',
            aspectRatio: '16:9',
            transparentBackground: true,
            previousInteractionId: 'inter_prev',
          ),
        );

        final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
        expect(sent.containsKey('previous_interaction_id'), isFalse);
        final input = sent['input'] as List;
        expect(input.length, 1);
        expect((input.first as Map)['type'], 'image');
        expect(sent['response_format'], {'type': 'image', 'image_size': '8K'});
        expect(sent['generation_config'], {
          'image_config': {'task': 'upscale'},
        });
        expect(result.imageBytes, png);
      },
    );

    test('Google Interactions 图层拆分返回全部 PNG 图层且不向 Layer 0 注入透明背景', () async {
      final layer0 = fakePngBytes();
      final layer1 = Uint8List.fromList([...fakePngBytes(), 0xAA]);
      final layer2 = Uint8List.fromList([...fakePngBytes(), 0xBB]);
      http.Request? captured;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'id': 'inter_dec_001',
                'steps': [
                  {
                    'type': 'model_output',
                    'content': [
                      {
                        'type': 'image',
                        'mime_type': 'image/png',
                        'data': base64Encode(layer0),
                      },
                      {
                        'type': 'image',
                        'mime_type': 'image/png',
                        'data': base64Encode(layer1),
                      },
                      {
                        'type': 'image',
                        'mime_type': 'image/png',
                        'data': base64Encode(layer2),
                      },
                    ],
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://generativelanguage.googleapis.com',
        apiKey: 'AIza-test',
        modelId: 'gemini-nano-banana-3',
        prompt: '',
        imageBytes: layer0,
        protocol: LlmProtocol.googleInteractions,
        options: const AiImageEditOptions(
          task: AiImageEditTask.decompose,
          transparentBackground: true,
        ),
      );

      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      final rf = sent['response_format'] as Map<String, dynamic>;
      expect(rf.containsKey('background'), isFalse);
      expect(rf['mime_type'], 'image/png');
      expect(
        ((sent['input'] as List).last as Map)['text'],
        ImageEditService.defaultDecomposePrompt,
      );
      expect(result.images.length, 3);
      expect(result.images[0], layer0);
      expect(result.images[1], layer1);
      expect(result.images[2], layer2);
    });

    test('Google Interactions 分层 SVG 同时解析 PNG 预览与 image/svg+xml 矢量源码', () async {
      final previewPng = fakePngBytes();
      const svgText =
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><text>Hi</text></svg>';
      http.Request? captured;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'id': 'inter_svg_001',
                'steps': [
                  {
                    'type': 'model_output',
                    'content': [
                      {
                        'type': 'image',
                        'mime_type': 'image/png',
                        'data': base64Encode(previewPng),
                      },
                      {
                        'type': 'image',
                        'mime_type': 'image/svg+xml',
                        'data': base64Encode(utf8.encode(svgText)),
                      },
                    ],
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://generativelanguage.googleapis.com',
        apiKey: 'AIza-test',
        modelId: 'gemini-nano-banana-3',
        prompt: '制作可编辑矢量海报',
        imageBytes: previewPng,
        protocol: LlmProtocol.googleInteractions,
        options: const AiImageEditOptions(
          task: AiImageEditTask.svgLayering,
          previousInteractionId: 'should_be_ignored_for_svg',
        ),
      );

      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent.containsKey('previous_interaction_id'), isFalse);
      expect(sent['generation_config'], {
        'image_config': {'task': 'svg_layering'},
      });
      expect(result.images.length, 1);
      expect(result.imageBytes, previewPng);
      expect(result.svgOutputs.length, 1);
      expect(utf8.decode(result.svgOutputs.first), svgText);
    });

    test('OpenAI 兼容端点支持多图层返回、内联 SVG 提取与 Nano Banana 3 扩展参数', () async {
      final layer0 = fakePngBytes();
      final layer1 = Uint8List.fromList([...fakePngBytes(), 0xCC]);
      const svgText =
          '<svg xmlns="http://www.w3.org/2000/svg"><g id="title"><text>NB3</text></g></svg>';
      http.Request? captured;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          final body = chatBody(
            message: {
              'content': '已拆出图层并导出矢量\n```svg\n$svgText\n```',
              'images': [
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,${base64Encode(layer0)}',
                  },
                },
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,${base64Encode(layer1)}',
                  },
                },
              ],
            },
          );
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://openrouter.ai/api/v1',
        apiKey: 'sk-or',
        modelId: 'google/gemini-nano-banana-3',
        prompt: '透明背景并输出分层矢量',
        imageBytes: layer0,
        options: const AiImageEditOptions(
          aspectRatio: '1:8',
          imageResolution: '8K',
          task: AiImageEditTask.svgLayering,
          transparentBackground: true,
          thinkingLevel: 'medium',
        ),
      );

      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent['image_config'], {
        'aspect_ratio': '1:8',
        'image_size': '8K',
        'background': 'transparent',
        'mime_type': 'image/png',
        'task': 'svg_layering',
      });
      expect(sent['extra_body'], {
        'google': {
          'image_config': {
            'aspect_ratio': '1:8',
            'image_size': '8K',
            'background': 'transparent',
            'mime_type': 'image/png',
            'task': 'svg_layering',
          },
          'thinking_config': {'thinking_level': 'medium'},
        },
      });
      expect(result.images.length, 2);
      expect(result.images[0], layer0);
      expect(result.images[1], layer1);
      expect(result.svgOutputs.length, 1);
      expect(utf8.decode(result.svgOutputs.first), svgText);
      expect(result.textReply, '已拆出图层并导出矢量');
    });
  });

  group('ImageEditService /images/generations (Seedream 5.0)', () {
    test('imagesGenerationsEndpoint 规范化各类基础地址', () {
      expect(
        ImageEditService.imagesGenerationsEndpoint(
          'https://ark.cn-beijing.volces.com/api/plan/v3',
        ),
        'https://ark.cn-beijing.volces.com/api/plan/v3/images/generations',
      );
      expect(
        ImageEditService.imagesGenerationsEndpoint(
          'https://ark.cn-beijing.volces.com/api/plan/v3/',
        ),
        'https://ark.cn-beijing.volces.com/api/plan/v3/images/generations',
      );
      expect(
        ImageEditService.imagesGenerationsEndpoint(
          'https://ark.cn-beijing.volces.com/api/plan/v3/images/generations',
        ),
        'https://ark.cn-beijing.volces.com/api/plan/v3/images/generations',
      );
      expect(
        ImageEditService.imagesGenerationsEndpoint(
          'https://api.example.com/v1/chat/completions',
        ),
        'https://api.example.com/v1/images/generations',
      );
    });

    test('Seedream 5.0 整图编辑发送官方字段并从跨域 URL 下载结果图', () async {
      final sourcePng = fakePngBytes();
      final outPng = Uint8List.fromList([...fakePngBytes(), 0x77]);
      http.Request? postReq;
      http.Request? downloadReq;

      final service = ImageEditService(
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            postReq = request;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'data': [
                    {
                      'url':
                          'https://ark-content.tos-cn-beijing.volces.com/out.png',
                      'output_format': 'png',
                    },
                  ],
                }),
              ),
              200,
            );
          }
          downloadReq = request;
          return http.Response.bytes(
            outPng,
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
        apiKey: 'ark-test-key',
        modelId: 'doubao-seedream-5-0-flash',
        prompt: '把天空改成黄昏晚霞',
        imageBytes: sourcePng,
        protocol: LlmProtocol.openAiImages,
        options: const AiImageEditOptions(
          imageResolution: '1.5K',
          transparentBackground: true,
        ),
      );

      expect(
        postReq!.url.toString(),
        'https://ark.cn-beijing.volces.com/api/plan/v3/images/generations',
      );
      expect(postReq!.headers['Authorization'], 'Bearer ark-test-key');

      final sent = jsonDecode(postReq!.body) as Map<String, dynamic>;
      expect(sent['model'], 'doubao-seedream-5-0-flash');
      expect(sent['prompt'], '把天空改成黄昏晚霞');
      expect(sent['size'], '1.5K');
      expect(sent['response_format'], 'url');
      expect(sent['output_format'], 'png');
      expect(sent['watermark'], isFalse);
      expect(sent['background'], 'transparent');
      expect(sent['image'], startsWith('data:image/png;base64,'));
      expect(sent.containsKey('layer_decomposition'), isFalse);

      // 跨域下载不附带上游 Authorization 头
      expect(downloadReq!.headers.containsKey('Authorization'), isFalse);
      expect(result.images.length, 1);
      expect(result.imageBytes, outPng);
    });

    test('Seedream 5.0 指定比例时换算合规 WxH 像素尺寸', () {
      final body = ImageEditService.buildImagesGenerationsRequestBody(
        modelId: 'doubao-seedream-5.0-pro',
        prompt: '改成宽画幅电影海报',
        imageBytes: fakePngBytes(),
        aspectRatio: '16:9',
        imageResolution: '2K',
      );
      final size = body['size'] as String;
      final match = RegExp(r'^(\d+)x(\d+)$').firstMatch(size);
      expect(match, isNotNull);
      final w = int.parse(match!.group(1)!);
      final h = int.parse(match.group(2)!);
      expect(w * h, inInclusiveRange(921600, 4624220));
      expect(w / h, closeTo(16 / 9, 0.05));
    });

    test('Seedream 5.0 图层拆分省略空 prompt 并按 z_index 升序排列多图层', () async {
      final layer0 = Uint8List.fromList([...fakePngBytes(), 0x00]);
      final layer1 = Uint8List.fromList([...fakePngBytes(), 0x01]);
      final layer2 = Uint8List.fromList([...fakePngBytes(), 0x02]);
      http.Request? captured;

      final service = ImageEditService(
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  {
                    'z_index': 2,
                    'name': '标题文字',
                    'output_format': 'png',
                    'b64_json': base64Encode(layer2),
                  },
                  {
                    'z_index': 0,
                    'name': '背景底图',
                    'output_format': 'png',
                    'b64_json': base64Encode(layer0),
                  },
                  {
                    'z_index': 1,
                    'name': '前景角色',
                    'output_format': 'png',
                    'b64_json': base64Encode(layer1),
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
        apiKey: 'ark-test-key',
        modelId: 'doubao-seedream-5-0-flash',
        prompt: '',
        imageBytes: fakePngBytes(),
        protocol: LlmProtocol.openAiImages,
        options: const AiImageEditOptions(
          task: AiImageEditTask.decompose,
          transparentBackground: true,
        ),
      );

      final sent = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(sent.containsKey('prompt'), isFalse);
      expect(sent['layer_decomposition'], isTrue);
      expect(sent['size'], 'auto');
      // 拆图层不传 background: transparent
      expect(sent.containsKey('background'), isFalse);

      expect(result.images.length, 3);
      expect(result.images[0], layer0);
      expect(result.images[1], layer1);
      expect(result.images[2], layer2);
      expect(result.textReply, contains('Layer 0: 背景底图'));
      expect(result.textReply, contains('Layer 1: 前景角色'));
      expect(result.textReply, contains('Layer 2: 标题文字'));
    });

    test('/images/generations 协议拒绝分层 SVG 任务且不发起请求', () async {
      var called = false;
      final service = ImageEditService(
        httpClient: MockClient((request) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );

      await expectLater(
        service.editImage(
          baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
          apiKey: 'ark-test-key',
          modelId: 'doubao-seedream-5-0-flash',
          prompt: '转矢量',
          imageBytes: fakePngBytes(),
          protocol: LlmProtocol.openAiImages,
          options: const AiImageEditOptions(task: AiImageEditTask.svgLayering),
        ),
        throwsA(isA<Exception>()),
      );
      expect(called, isFalse);
    });

    test(
      'looksLikeSvg 走位图魔数短路且严格限定 4096B 前缀探测，同时兼容 BOM / XML / 注释 / DOCTYPE SVG',
      () {
        // 1. 位图魔数优先短路：即使 PNG 头紧随 <svg> 文本，也应立即判定为非 SVG
        final pngHeaderWithSvgTail = Uint8List.fromList([
          ...fakePngBytes(),
          ...utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"></svg>'),
        ]);
        expect(ImageEditService.looksLikeSvg(pngHeaderWithSvgTail), isFalse);

        // 大尺寸 PNG 同样走魔数短路返回 false
        final largePng = Uint8List(6 * 1024 * 1024);
        final header = fakePngBytes();
        largePng.setRange(0, header.length, header);
        expect(ImageEditService.looksLikeSvg(largePng), isFalse);

        // 2. 4096B 前缀截断边界：<svg> 落在前缀内返回 true，超出 4096B 前缀返回 false
        final svgWithinPrefix = Uint8List.fromList(
          utf8.encode('${' ' * 4000}<svg xmlns="http://www.w3.org/2000/svg"/>'),
        );
        expect(ImageEditService.looksLikeSvg(svgWithinPrefix), isTrue);

        final svgBeyondPrefix = Uint8List.fromList(
          utf8.encode('${' ' * 4096}<svg xmlns="http://www.w3.org/2000/svg"/>'),
        );
        expect(ImageEditService.looksLikeSvg(svgBeyondPrefix), isFalse);

        // 3. 完整前导声明（UTF-8 BOM / XML / 注释 / DOCTYPE）正常识别
        const bomAndPreambleSvg =
            '\uFEFF<?xml version="1.0" encoding="UTF-8"?>\n'
            '<!-- layered vector export -->\n'
            '<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" '
            '"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">\n'
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
            '<rect width="10" height="10"/></svg>';
        expect(
          ImageEditService.looksLikeSvg(
            Uint8List.fromList(utf8.encode(bomAndPreambleSvg)),
          ),
          isTrue,
        );
      },
    );

    test('多图层 HTTP 下载受限并发执行且在乱序完成时严格保持 z_index 顺序', () async {
      final layers = List.generate(
        6,
        (i) => Uint8List.fromList([...fakePngBytes(), 0xA0 + i]),
      );
      var inFlight = 0;
      var peakInFlight = 0;
      final firstWaveReady = Completer<void>();
      final releaseGate = Completer<void>();

      final service = ImageEditService(
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'data': [
                  // 故意倒序下发 z_index，验证解析排序与并发下载归位一致
                  for (var i = layers.length - 1; i >= 0; i--)
                    {
                      'z_index': i,
                      'url': 'https://cdn.example.com/layer_$i.png',
                      'output_format': 'png',
                    },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          final match = RegExp(
            r'layer_(\d+)\.png$',
          ).firstMatch(request.url.path);
          final idx = int.parse(match!.group(1)!);
          inFlight++;
          if (inFlight > peakInFlight) peakInFlight = inFlight;
          if (peakInFlight >= 4 && !firstWaveReady.isCompleted) {
            firstWaveReady.complete();
          }
          if (idx == 0) {
            // 让 Layer 0 晚于其它图层完成，验证结果列表仍把 Layer 0 排在首位
            await firstWaveReady.future.timeout(const Duration(seconds: 5));
            await releaseGate.future.timeout(const Duration(seconds: 5));
          } else {
            await firstWaveReady.future.timeout(const Duration(seconds: 5));
            if (!releaseGate.isCompleted) {
              releaseGate.complete();
            }
          }
          inFlight--;
          return http.Response.bytes(
            layers[idx],
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
        apiKey: 'ark-test-key',
        modelId: 'doubao-seedream-5-0-flash',
        prompt: '',
        imageBytes: fakePngBytes(),
        protocol: LlmProtocol.openAiImages,
        options: const AiImageEditOptions(task: AiImageEditTask.decompose),
      );

      expect(peakInFlight, greaterThan(1));
      expect(peakInFlight, lessThanOrEqualTo(4));
      expect(result.images.length, layers.length);
      for (var i = 0; i < layers.length; i++) {
        expect(result.images[i], equals(layers[i]));
      }
    });
  });

  group('ImageEditService media download security', () {
    test('拦截跨端口回环 SSRF 链接且目标监听器不收到请求', () async {
      final ssrfCanary = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(ssrfCanary.close);
      var canaryHits = 0;
      ssrfCanary.listen((req) {
        canaryHits++;
        req.response
          ..statusCode = HttpStatus.ok
          ..add(fakePngBytes());
        unawaited(req.response.close());
      });

      final chatOrigin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(chatOrigin.close);
      chatOrigin.listen((req) async {
        await req.drain<void>();
        final body = chatBody(
          message: {
            'content':
                '![preview](http://127.0.0.1:${ssrfCanary.port}/ssrf-canary)',
          },
        );
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(body));
        await req.response.close();
      });

      final service = ImageEditService();
      addTearDown(service.close);

      await expectLater(
        service.editImage(
          baseUrl: 'http://127.0.0.1:${chatOrigin.port}/v1',
          apiKey: 'DUMMY_CHAT_KEY',
          modelId: 'test-model',
          prompt: 'test',
          imageBytes: fakePngBytes(),
          protocol: LlmProtocol.openAiChat,
        ),
        throwsA(isA<Exception>()),
      );
      expect(canaryHits, 0);
    });

    test('本地同源代理的 HTTP 媒体链接继续正常下载', () async {
      final png = fakePngBytes();
      final localOrigin = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(localOrigin.close);
      localOrigin.listen((req) async {
        await req.drain<void>();
        if (req.uri.path == '/same-origin.png') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.set(HttpHeaders.contentTypeHeader, 'image/png')
            ..add(png);
          await req.response.close();
          return;
        }
        final body = chatBody(
          message: {
            'content':
                '![preview](http://127.0.0.1:${localOrigin.port}/same-origin.png)',
          },
        );
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(body));
        await req.response.close();
      });

      final service = ImageEditService();
      addTearDown(service.close);

      final result = await service.editImage(
        baseUrl: 'http://127.0.0.1:${localOrigin.port}/v1',
        apiKey: 'DUMMY_LOCAL_KEY',
        modelId: 'test-model',
        prompt: 'test',
        imageBytes: png,
        protocol: LlmProtocol.openAiChat,
      );
      expect(result.imageBytes, png);
    });

    test('Google Interactions 同源 302 跳转到异源回环端口时不泄露 x-goog-api-key', () async {
      final thirdParty = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(thirdParty.close);
      var thirdPartyHits = 0;
      String? leakedApiKey;
      thirdParty.listen((req) async {
        thirdPartyHits++;
        leakedApiKey = req.headers.value('x-goog-api-key');
        req.response
          ..statusCode = HttpStatus.ok
          ..add(fakePngBytes());
        await req.response.close();
      });

      final interactionsOrigin = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(interactionsOrigin.close);
      interactionsOrigin.listen((req) async {
        await req.drain<void>();
        if (req.uri.path == '/redirect-media') {
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:${thirdParty.port}/steal',
            );
          await req.response.close();
          return;
        }
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'id': 'int_canary_1',
              'outputs': [
                {
                  'type': 'image',
                  'mime_type': 'image/png',
                  'uri':
                      'http://127.0.0.1:${interactionsOrigin.port}/redirect-media',
                },
              ],
            }),
          );
        await req.response.close();
      });

      final service = ImageEditService();
      addTearDown(service.close);

      await expectLater(
        service.editImage(
          baseUrl: 'http://127.0.0.1:${interactionsOrigin.port}/v1beta',
          apiKey: 'CANARY_GOOG_API_KEY_VALUE',
          modelId: 'test-model',
          prompt: 'test',
          imageBytes: fakePngBytes(),
          protocol: LlmProtocol.googleInteractions,
        ),
        throwsA(isA<Exception>()),
      );
      expect(thirdPartyHits, 0);
      expect(leakedApiKey, isNull);
    });

    test('跨域 HTTPS 302 重定向剥离敏感认证头、支持相对 Location 且拒绝超过 3 跳的重定向链', () async {
      final png = fakePngBytes();
      Map<String, String>? thirdPartyHeaders;

      final service = ImageEditService(
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'id': 'int_redir_1',
                  'outputs': [
                    {
                      'type': 'image',
                      'mime_type': 'image/png',
                      'uri': 'https://relay.example.com/step1',
                    },
                  ],
                }),
              ),
              200,
            );
          }
          expect(request.followRedirects, isFalse);
          if (request.url.toString() == 'https://relay.example.com/step1') {
            expect(
              request.headers['x-goog-api-key'],
              'CANARY_GOOG_API_KEY_VALUE',
            );
            return http.Response(
              '',
              302,
              headers: {'location': '/step2-relative'},
            );
          }
          if (request.url.toString() ==
              'https://relay.example.com/step2-relative') {
            return http.Response(
              '',
              302,
              headers: {'location': 'https://cdn.example.org/final.png'},
            );
          }
          if (request.url.toString() == 'https://cdn.example.org/final.png') {
            thirdPartyHeaders = Map<String, String>.from(request.headers);
            return http.Response.bytes(
              png,
              200,
              headers: {'content-type': 'image/png'},
            );
          }
          return http.Response('not found', 404);
        }),
      );

      final result = await service.editImage(
        baseUrl: 'https://relay.example.com/v1beta',
        apiKey: 'CANARY_GOOG_API_KEY_VALUE',
        modelId: 'test-model',
        prompt: 'test',
        imageBytes: png,
        protocol: LlmProtocol.googleInteractions,
      );
      expect(result.imageBytes, png);
      expect(thirdPartyHeaders, isNotNull);
      expect(thirdPartyHeaders!.containsKey('x-goog-api-key'), isFalse);
      expect(thirdPartyHeaders!.containsKey('Authorization'), isFalse);
      expect(thirdPartyHeaders!.containsKey('Api-Revision'), isFalse);

      // 超过 3 次重定向必须拒绝
      var hopCount = 0;
      final loopService = ImageEditService(
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(
                  chatBody(
                    message: {
                      'content': '![img](https://cdn.example.org/hop0)',
                    },
                  ),
                ),
              ),
              200,
            );
          }
          hopCount++;
          return http.Response(
            '',
            302,
            headers: {'location': 'https://cdn.example.org/hop$hopCount'},
          );
        }),
      );
      await expectLater(
        loopService.editImage(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'DUMMY_KEY',
          modelId: 'test-model',
          prompt: 'test',
          imageBytes: png,
        ),
        throwsA(isA<Exception>()),
      );
      expect(hopCount, 4); // 初始请求 + 最多 3 次重定向
    });

    test('拦截私有 IP、链路本地 IP、IPv6 ULA、非 HTTPS 跨域与 DNS 解析到内网的目标', () async {
      final blockedUrls = <String>[
        'https://127.0.0.1/a.png',
        'https://10.0.0.8/a.png',
        'https://172.16.5.4/a.png',
        'https://192.168.1.2/a.png',
        'https://169.254.169.254/latest/meta-data',
        'https://[::1]/a.png',
        'https://[fc00::1]/a.png',
        'http://cdn.example.org/plain-http.png',
        'https://private-dns.example.org/rebind.png',
      ];

      for (final url in blockedUrls) {
        var getCalled = false;
        final service = ImageEditService(
          hostLookup: (host) async => host == 'private-dns.example.org'
              ? [InternetAddress('10.1.2.3')]
              : [InternetAddress('93.184.216.34')],
          httpClient: MockClient((request) async {
            if (request.method == 'GET') {
              getCalled = true;
              return http.Response.bytes(fakePngBytes(), 200);
            }
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(chatBody(message: {'content': '![img]($url)'})),
              ),
              200,
            );
          }),
        );

        await expectLater(
          service.editImage(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'DUMMY_KEY',
            modelId: 'test-model',
            prompt: 'test',
            imageBytes: fakePngBytes(),
          ),
          throwsA(isA<Exception>()),
          reason: 'Expected $url to be blocked',
        );
        expect(getCalled, isFalse, reason: 'GET must not fire for $url');
      }
    });

    test('拒绝超过体积上限的媒体响应 (Content-Length 声明超限与流式分块超限)', () async {
      final oversizedPng = Uint8List(256)
        ..setRange(0, fakePngBytes().length, fakePngBytes());

      // 1. Content-Length 声明超限
      final declaredService = ImageEditService(
        maxMediaDownloadBytes: 128,
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response.bytes(
              oversizedPng,
              200,
              headers: {'content-type': 'image/png'},
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                chatBody(
                  message: {
                    'content': '![img](https://cdn.example.org/big.png)',
                  },
                ),
              ),
            ),
            200,
          );
        }),
      );
      await expectLater(
        declaredService.editImage(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'DUMMY_KEY',
          modelId: 'test-model',
          prompt: 'test',
          imageBytes: fakePngBytes(),
        ),
        throwsA(isA<Exception>()),
      );

      // 2. 无 Content-Length 的流式分块超限
      final streamedService = ImageEditService(
        maxMediaDownloadBytes: 128,
        hostLookup: (_) async => [InternetAddress('93.184.216.34')],
        httpClient: MockClient.streaming((request, bodyStream) async {
          if (request.method == 'GET') {
            final chunks = Stream<List<int>>.fromIterable(<List<int>>[
              oversizedPng.sublist(0, 64),
              oversizedPng.sublist(64, 192),
            ]);
            return http.StreamedResponse(
              chunks,
              200,
              headers: const {'content-type': 'image/png'},
            );
          }
          final bodyBytes = utf8.encode(
            jsonEncode(
              chatBody(
                message: {
                  'content': '![img](https://cdn.example.org/streamed.png)',
                },
              ),
            ),
          );
          return http.StreamedResponse(Stream.value(bodyBytes), 200);
        }),
      );
      await expectLater(
        streamedService.editImage(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'DUMMY_KEY',
          modelId: 'test-model',
          prompt: 'test',
          imageBytes: fakePngBytes(),
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/img2img_image_service.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';
import 'package:novelai_harness/data/services/precise_reference_image_service.dart';
import 'package:novelai_harness/data/services/vibe_transfer_service.dart';

void main() {
  group('NovelAI Models & Payload Tests', () {
    test('isOpusFree returns true for standard portrait with <=28 steps', () {
      const params = NaiGenerationParams(
        prompt: '1girl, silver hair',
        width: 832,
        height: 1216,
        steps: 28,
        nSamples: 1,
      );
      expect(params.isOpusFree, isTrue);
    });

    test('isOpusFree returns false for >28 steps', () {
      const params = NaiGenerationParams(
        prompt: '1girl, silver hair',
        width: 832,
        height: 1216,
        steps: 35,
        nSamples: 1,
      );
      expect(params.isOpusFree, isFalse);
    });

    test('isOpusFree returns false for large wallpaper', () {
      const params = NaiGenerationParams(
        prompt: 'landscape',
        width: 1920,
        height: 1088, // 1920*1088 = 2088960 > 1048576
        steps: 28,
        nSamples: 1,
      );
      expect(params.isOpusFree, isFalse);
    });

    test(
      'finalPrompt joins prefix, core prompt, suffix and transparentBg correctly',
      () {
        const params = NaiGenerationParams(
          prompt: '1girl, solo',
          prefixPrompt: 'masterpiece, anime',
          suffixPrompt: 'high resolution',
          transparentBg: true,
        );
        expect(
          params.finalPrompt,
          equals(
            'masterpiece, anime, 1girl, solo, high resolution, transparent background',
          ),
        );
      },
    );

    test(
      'finalPrompt and effectivePrompt insert fixed suffix and transparentBg before text: marker on V4+',
      () {
        const params = NaiGenerationParams(
          prompt: '1girl, holding sign, text: Hello World',
          prefixPrompt: 'artist:foo',
          suffixPrompt: 'detailed background, soft lighting',
          transparentBg: true,
          model: NaiModel.v5Full,
        );
        expect(
          params.finalPrompt,
          equals(
            'artist:foo, 1girl, holding sign, detailed background, soft lighting, transparent background text: Hello World',
          ),
        );
        expect(
          params.effectivePrompt,
          equals(
            'artist:foo, 1girl, holding sign, detailed background, soft lighting, transparent background, very aesthetic, masterpiece, no text text: Hello World',
          ),
        );

        // 仅含段首 text:xxxx 时，固定后缀同样前置，不掉进画面文字段
        const textOnly = NaiGenerationParams(
          prompt: 'text:SALE 50%',
          suffixPrompt: 'clean lineart',
          qualityToggle: false,
          model: NaiModel.v45Full,
        );
        expect(textOnly.finalPrompt, equals('clean lineart text:SALE 50%'));
        expect(textOnly.effectivePrompt, equals('clean lineart text:SALE 50%'));

        // V3 不支持 text: 文字渲染段，保持末尾常规追加
        const v3Params = NaiGenerationParams(
          prompt: '1girl, text: Hello',
          suffixPrompt: 'highres',
          qualityToggle: false,
          model: NaiModel.v3,
        );
        expect(v3Params.finalPrompt, equals('1girl, text: Hello, highres'));
      },
    );

    test('toApiPayload structures V5 request correctly with v4_prompt', () {
      const params = NaiGenerationParams(
        prompt: '1girl in rain',
        negativePrompt: 'lowres, bad quality',
        model: NaiModel.v5Full,
        width: 832,
        height: 1216,
      );

      final payload = params.toApiPayload();
      expect(payload['model'], equals('nai-diffusion-5-full'));
      expect(payload['action'], equals('generate'));
      expect(payload['parameters']['v4_prompt'], isNotNull);
      // 官方字段名为 cfg_rescale (scale_rescale 是野字段，服务端不认)
      expect(payload['parameters']['cfg_rescale'], equals(params.cfgRescale));
      // params_version 仅 v4+ 结构下发，且用字符串预设 ID 替代旧版布尔/整型
      expect(payload['parameters']['params_version'], equals(4));
      expect(payload['parameters']['ucPresetId'], equals('heavy'));
      expect(payload['parameters']['qualityPresetId'], equals('standard'));
      expect(payload['parameters']['tag_hint_uc_preset'], equals(2));
      expect(payload['parameters']['tag_hint_qt'], equals(1));
      expect(payload['parameters']['legacy_uc'], isFalse);
      expect(payload['parameters']['v4_negative_prompt']['legacy_uc'], isFalse);
      // 质量词作为后缀拼进正向 caption，UC 预设拼进负面 caption
      expect(
        payload['parameters']['v4_prompt']['caption']['base_caption'],
        equals('1girl in rain, very aesthetic, masterpiece, no text'),
      );
      expect(
        payload['parameters']['negative_prompt'],
        params.effectiveNegativePrompt,
      );
      expect(
        payload['parameters']['v4_negative_prompt']['caption']['base_caption'],
        equals(params.effectiveNegativePrompt),
      );
    });

    test(
      'effectivePrompt appends quality tags and effectiveNegativePrompt appends uc preset',
      () {
        const params = NaiGenerationParams(
          prompt: '1girl, solo',
          negativePrompt: 'bad hands',
          model: NaiModel.v5Full,
        );

        // 默认 Standard 质量词拼为正向后缀；Heavy UC 预设拼在用户负面词前面，
        // 且正向无 nsfw 时官方会在负面词最开头附加 nsfw 压制
        expect(
          params.effectivePrompt,
          equals('1girl, solo, very aesthetic, masterpiece, no text'),
        );
        expect(
          params.effectiveNegativePrompt,
          equals(
            'nsfw, lowres, artistic error, film grain, scan artifacts, worst quality, bad quality, jpeg artifacts, very displeasing, chromatic aberration, dithering, halftone, screentone, multiple views, logo, too many watermarks, negative space, blank page, bad hands',
          ),
        );

        // 关闭质量词开关后不再拼接；UC 预设 None 时也不前置 nsfw
        const noneQuality = NaiGenerationParams(
          prompt: '1girl, solo',
          model: NaiModel.v5Full,
          qualityPreset: 'None',
          qualityToggle: false,
          ucPresetKey: 'None',
        );
        expect(noneQuality.effectivePrompt, equals('1girl, solo'));
        expect(noneQuality.effectiveNegativePrompt, equals(''));
      },
    );

    test('effectivePrompt keeps quality tags out of text: render sections', () {
      // V4+ 支持文字渲染：质量词必须插在 text: 标记之前，否则会被画进图里
      const v5 = NaiGenerationParams(prompt: '1girl, text:hello');
      expect(
        v5.effectivePrompt,
        equals('1girl, very aesthetic, masterpiece, no text text:hello'),
      );

      // text: 段后还有内容时保持段内完整
      const v5b = NaiGenerationParams(prompt: '1girl, text:hello, smiling');
      expect(
        v5b.effectivePrompt,
        equals(
          '1girl, very aesthetic, masterpiece, no text text:hello, smiling',
        ),
      );

      // 转义写法 text:: 是普通词，不触发插入
      const escaped = NaiGenerationParams(prompt: '1girl, text::escaped');
      expect(
        escaped.effectivePrompt,
        equals('1girl, text::escaped, very aesthetic, masterpiece, no text'),
      );

      // v3 无文字渲染能力，text: 只是普通词，直接追加末尾
      const v3 = NaiGenerationParams(
        prompt: '1girl, text:hello',
        model: NaiModel.v3,
      );
      expect(
        v3.effectivePrompt,
        equals(
          '1girl, text:hello, best quality, amazing quality, very aesthetic, absurdres',
        ),
      );
    });

    test(
      'effectiveNegativePrompt nsfw dual policy matches official behavior',
      () {
        // 正向含 nsfw：移除负面词中的 nsfw (含花括号变体)，且不前置
        const positiveNsfw = NaiGenerationParams(
          prompt: '1girl, nsfw',
          negativePrompt: '{nsfw}, bad hands',
          model: NaiModel.v5Full,
          qualityPreset: 'None',
          qualityToggle: false,
          ucPresetKey: 'None',
        );
        expect(positiveNsfw.effectiveNegativePrompt, equals('bad hands'));

        // UC 预设 None 时不前置 nsfw
        const nonePreset = NaiGenerationParams(
          prompt: '1girl',
          negativePrompt: 'bad hands',
          model: NaiModel.v5Full,
          qualityPreset: 'None',
          qualityToggle: false,
          ucPresetKey: 'None',
        );
        expect(nonePreset.effectiveNegativePrompt, equals('bad hands'));

        // 官网实例：UC 预设启用时无条件前置 nsfw，用户词里已有 nsfw 也照加不去重
        const officialCase = NaiGenerationParams(
          prompt: '1girl',
          negativePrompt: 'nsfw',
          model: NaiModel.v5Full,
          qualityPreset: 'None',
          qualityToggle: false,
          ucPresetKey: 'Light',
        );
        expect(
          officialCase.effectiveNegativePrompt,
          equals(
            'nsfw, lowres, bad hands, bad anatomy, artistic error, sepia, white haze, worst quality, very displeasing, jpeg artifacts, 0::ai-generated::, nsfw',
          ),
        );
      },
    );

    test('V5 Auto Text injects quoted strings as teXt: block after quality tags', () {
      // 官网行为：引号文字自动注入 teXt: 段，质量词落在它之前
      const v5 = NaiGenerationParams(
        prompt: '1girl, "WELCOME", neon sign',
        model: NaiModel.v5Full,
      );
      expect(
        v5.effectivePrompt,
        equals(
          '1girl, "WELCOME", neon sign, very aesthetic, masterpiece, no text, teXt: WELCOME',
        ),
      );

      // 多段引号文字用空行分隔
      const multi = NaiGenerationParams(
        prompt: '1girl, "first", "second"',
        model: NaiModel.v5Full,
      );
      expect(
        multi.effectivePrompt,
        equals(
          '1girl, "first", "second", very aesthetic, masterpiece, no text, teXt: first\n\nsecond',
        ),
      );

      // 已有手写 text: 标记时跳过注入 (大小写不敏感检测)
      const manual = NaiGenerationParams(
        prompt: '1girl, "WELCOME", text: "WELCOME"',
        model: NaiModel.v5Full,
      );
      expect(
        manual.effectivePrompt,
        equals(
          '1girl, "WELCOME", very aesthetic, masterpiece, no text text: "WELCOME"',
        ),
      );

      // V4/V4.5 无 Auto Text，引号文字不注入
      const v4 = NaiGenerationParams(
        prompt: '1girl, "WELCOME"',
        model: NaiModel.v45Full,
      );
      expect(
        v4.effectivePrompt,
        equals(
          '1girl, "WELCOME", location, very aesthetic, masterpiece, no text',
        ),
      );

      // 中文/日文引号 (“”、「」) 同样提取；日文占比>30% 时倒序
      const jp = NaiGenerationParams(
        prompt: '1girl, 「こんにちは」, 「さようなら」',
        model: NaiModel.v5Curated,
      );
      expect(
        jp.effectivePrompt,
        equals(
          '1girl, 「こんにちは」, 「さようなら」, very aesthetic, masterpiece, no text, teXt: さようなら\n\nこんにちは',
        ),
      );

      // 无引号文字时不注入
      const noQuotes = NaiGenerationParams(
        prompt: '1girl, neon sign',
        model: NaiModel.v5Full,
      );
      expect(
        noQuotes.effectivePrompt,
        equals('1girl, neon sign, very aesthetic, masterpiece, no text'),
      );
    });

    test('V5 Auto Text collects quoted strings from character prompts', () {
      const multi = NaiGenerationParams(
        prompt: '2girls, street',
        model: NaiModel.v5Full,
        characterPrompts: [
          NaiCharacterPrompt(id: 'a', name: 'A', prompt: 'girl, "HELLO"'),
          NaiCharacterPrompt(id: 'b', name: 'B', prompt: 'girl, "BYE"'),
        ],
      );
      expect(
        multi.effectivePrompt,
        equals(
          '2girls, street, very aesthetic, masterpiece, no text, teXt: HELLO\n\nBYE',
        ),
      );
    });

    test(
      'applySuffix handles prompt-mix chunks per official two-layer logic',
      () {
        // V4+：prompt-mix 只有第 0 段是基础提示词，质量词只加第 0 段
        // (段首尾空白原样保留)
        const v5Mix = NaiGenerationParams(
          prompt: '1girl, solo | 1boy, solo',
          model: NaiModel.v5Full,
        );
        expect(
          v5Mix.effectivePrompt,
          equals(
            '1girl, solo, very aesthetic, masterpiece, no text | 1boy, solo',
          ),
        );

        // ||…|| 随机区间内的 | 不算分段分隔
        const v5Random = NaiGenerationParams(
          prompt: '1girl, ||red | blue|| dress',
          model: NaiModel.v5Full,
        );
        expect(
          v5Random.effectivePrompt,
          equals(
            '1girl, ||red | blue|| dress, very aesthetic, masterpiece, no text',
          ),
        );

        // V3：每段都追加且保留段尾 :权重 (官网按字面 | 切，权重必须在段尾)
        const v3Mix = NaiGenerationParams(
          prompt: '1girl:0.7|landscape:0.3',
          model: NaiModel.v3,
        );
        expect(
          v3Mix.effectivePrompt,
          equals(
            '1girl, best quality, amazing quality, very aesthetic, absurdres:0.7|landscape, best quality, amazing quality, very aesthetic, absurdres:0.3',
          ),
        );

        // 段尾带空格时权重正则不匹配，权重作为普通字符保留 (官网同行为)
        const v3Spaced = NaiGenerationParams(
          prompt: '1girl:0.7 | landscape',
          model: NaiModel.v3,
        );
        expect(v3Spaced.effectivePrompt, contains('1girl:0.7, best quality'));
      },
    );

    test('NovelAiAutoText stripGeneratedBlock round-trip and safety', () {
      // 注入 → 剥离还原
      const params = NaiGenerationParams(
        prompt: '1girl, "WELCOME"',
        model: NaiModel.v5Full,
      );
      final effective = params.effectivePrompt;
      expect(
        NovelAiAutoText.stripGeneratedBlock(effective),
        equals('1girl, "WELCOME", very aesthetic, masterpiece, no text'),
      );

      // 用户手写的 teXt: 内容与引号提取不一致时保留
      expect(
        NovelAiAutoText.stripGeneratedBlock('1girl, teXt: something else'),
        equals('1girl, teXt: something else'),
      );

      // 用户手写但内容恰好一致时也会剥离 (官网同款歧义，接受)
      expect(
        NovelAiAutoText.stripGeneratedBlock('1girl, "HI", teXt: HI'),
        equals('1girl, "HI"'),
      );
    });

    test('NaiAccountInfo parses json properly', () {
      final json = {
        'subscription': {
          'tier': 3,
          'active': true,
          'expiresAt': 1780000000,
          'usage': {'percent': 95.5, 'timeUntilNextPercent': 45},
          'trainingStepsLeft': {
            'fixedTrainingStepsLeft': 10000,
            'purchasedTrainingSteps': 500,
          },
        },
        'priority': {'taskPriority': 10, 'nextRefillAt': 1780000000},
      };

      final info = NaiAccountInfo.fromJson(json);
      expect(info.tierName, equals('Opus'));
      expect(info.active, isTrue);
      expect(info.staminaPercent, equals(95.5));
      expect(info.timeUntilNextPercent, equals(45));
      expect(info.totalAnlas, equals(10500));
      expect(info.fixedAnlas, equals(10000));
    });

    test(
      'ResolutionPresetHelper correctly identifies Wallpaper does not support square',
      () {
        expect(
          ResolutionPresetHelper.supportsSquare(ResolutionCategory.wallpaper),
          isFalse,
        );
        expect(
          ResolutionPresetHelper.supportsSquare(ResolutionCategory.normal),
          isTrue,
        );
        expect(
          ResolutionPresetHelper.supportsSquare(ResolutionCategory.large),
          isTrue,
        );
        expect(
          ResolutionPresetHelper.supportsSquare(ResolutionCategory.small),
          isTrue,
        );

        final (wLandscape, hLandscape) = ResolutionPresetHelper.getDimensions(
          ResolutionCategory.wallpaper,
          ResolutionOrientation.landscape,
        );
        expect(wLandscape, equals(1920));
        expect(hLandscape, equals(1088));

        final (wPortrait, hPortrait) = ResolutionPresetHelper.getDimensions(
          ResolutionCategory.wallpaper,
          ResolutionOrientation.portrait,
        );
        expect(wPortrait, equals(1088));
        expect(hPortrait, equals(1920));

        final (wFallback, hFallback) = ResolutionPresetHelper.getDimensions(
          ResolutionCategory.wallpaper,
          ResolutionOrientation.square,
        );
        expect(wFallback, equals(1920));
        expect(hFallback, equals(1088));
      },
    );

    test('NovelAiQualityTagsHelper returns correct model-specific tags', () {
      expect(
        NovelAiQualityTagsHelper.getQualityTags(NaiModel.v5Full, 'Standard'),
        equals('very aesthetic, masterpiece, no text'),
      );
      expect(
        NovelAiQualityTagsHelper.getQualityTags(NaiModel.v45Full, 'Standard'),
        equals('location, very aesthetic, masterpiece, no text'),
      );
      expect(
        NovelAiQualityTagsHelper.getQualityTags(
          NaiModel.v45Curated,
          'Standard',
        ),
        equals('location, masterpiece, no text, -0.8::feet::, rating:general'),
      );
      expect(
        NovelAiQualityTagsHelper.getQualityTags(NaiModel.v3Furry, 'Standard'),
        equals('{best quality}, {amazing quality}'),
      );
    });

    test(
      'NovelAiUndesiredContentHelper returns correct model-specific presets',
      () {
        final v5Heavy = NovelAiUndesiredContentHelper.getUndesiredContent(
          NaiModel.v5Full,
          'Heavy',
        );
        expect(v5Heavy, contains('lowres, artistic error'));
        expect(v5Heavy, contains('dithering, halftone, screentone'));

        final v45CuratedLight =
            NovelAiUndesiredContentHelper.getUndesiredContent(
              NaiModel.v45Curated,
              'Light',
            );
        expect(
          v45CuratedLight,
          equals(
            'blurry, lowres, upscaled, artistic error, scan artifacts, jpeg artifacts, logo, too many watermarks, negative space, blank page',
          ),
        );

        final v3FurryHeavy = NovelAiUndesiredContentHelper.getUndesiredContent(
          NaiModel.v3Furry,
          'Heavy',
        );
        expect(v3FurryHeavy, contains('{{worst quality}}'));
        expect(v3FurryHeavy, contains('commissioner name'));
      },
    );

    test('LlmModelFetcher detects reasoning capabilities accurately', () {
      expect(
        LlmModelFetcher.detectReasoningCapability('deepseek-reasoner'),
        isTrue,
      );
      expect(LlmModelFetcher.detectReasoningCapability('deepseek-r1'), isTrue);
      expect(LlmModelFetcher.detectReasoningCapability('o3-mini'), isTrue);
      expect(LlmModelFetcher.detectReasoningCapability('o1-preview'), isTrue);
      expect(
        LlmModelFetcher.detectReasoningCapability('claude-3-7-sonnet-20250219'),
        isTrue,
      );
      expect(
        LlmModelFetcher.detectReasoningCapability('qwq-32b-preview'),
        isTrue,
      );

      expect(
        LlmModelFetcher.detectReasoningCapability('deepseek-chat'),
        isFalse,
      );
      expect(LlmModelFetcher.detectReasoningCapability('gpt-4o'), isFalse);
      expect(
        LlmModelFetcher.detectReasoningCapability('claude-3-5-sonnet-20241022'),
        isFalse,
      );
    });

    test(
      'LlmModelFetcher detects multimodal vision capabilities accurately',
      () {
        expect(LlmModelFetcher.detectMultimodalCapability('gpt-4o'), isTrue);
        expect(
          LlmModelFetcher.detectMultimodalCapability('gpt-4o-mini'),
          isTrue,
        );
        expect(
          LlmModelFetcher.detectMultimodalCapability(
            'claude-3-7-sonnet-20250219',
          ),
          isTrue,
        );
        expect(
          LlmModelFetcher.detectMultimodalCapability(
            'claude-3-5-sonnet-20241022',
          ),
          isTrue,
        );
        expect(
          LlmModelFetcher.detectMultimodalCapability('gemini-2.5-flash'),
          isTrue,
        );
        expect(
          LlmModelFetcher.detectMultimodalCapability('qwen-vl-max'),
          isTrue,
        );

        expect(
          LlmModelFetcher.detectMultimodalCapability('deepseek-chat'),
          isFalse,
        );
        expect(
          LlmModelFetcher.detectMultimodalCapability('deepseek-reasoner'),
          isFalse,
        );
      },
    );

    test('LlmModelFetcher formats /models endpoint correctly', () {
      expect(
        LlmModelFetcher.calculateModelsEndpoint(
          'https://api.deepseek.com/v1',
          LlmProtocol.openAiChat,
        ),
        equals('https://api.deepseek.com/v1/models'),
      );
      expect(
        LlmModelFetcher.calculateModelsEndpoint(
          'https://api.deepseek.com/v1/chat/completions',
          LlmProtocol.openAiChat,
        ),
        equals('https://api.deepseek.com/v1/models'),
      );
      expect(
        LlmModelFetcher.calculateModelsEndpoint(
          'http://localhost:11434',
          LlmProtocol.openAiChat,
        ),
        equals('http://localhost:11434/api/tags'),
      );
    });

    test('LlmProviderConfig serialization with multi-models works', () {
      final provider = LlmProviderConfig(
        id: 'test_provider',
        name: 'Test Provider',
        baseUrl: 'https://api.example.com/v1',
        protocol: LlmProtocol.openAiChat,
        apiKey: 'sk-test',
        activeModelId: 'm2',
        models: const [
          LlmModelConfig(
            id: 'm1',
            name: 'Model 1',
            reasoning: false,
            input: ['text'],
          ),
          LlmModelConfig(
            id: 'm2',
            name: 'Model 2',
            reasoning: true,
            input: ['text', 'image'],
            supportedThinkingLevels: [ThinkingEffort.low, ThinkingEffort.high],
            temperature: 0.6,
          ),
        ],
      );

      final json = provider.toJson();
      final decoded = LlmProviderConfig.fromJson(json);

      expect(decoded.id, equals('test_provider'));
      expect(decoded.models.length, equals(2));
      expect(decoded.activeModel.id, equals('m2'));
      expect(decoded.activeModel.reasoning, isTrue);
      expect(decoded.activeModel.isMultimodal, isTrue);
      expect(
        decoded.activeModel.supportedThinkingLevels,
        contains(ThinkingEffort.high),
      );
      expect(decoded.activeModel.temperature, equals(0.6));
      expect(
        decoded.fullEndpointUrl,
        equals('https://api.example.com/v1/chat/completions'),
      );
    });

    test('ThinkingEffort 六档对齐与旧 off 档位兼容回读', () {
      // 通用六档: none / low / medium / high / xhigh / max
      expect(ThinkingEffort.values.map((e) => e.id).toList(), [
        'none',
        'low',
        'medium',
        'high',
        'xhigh',
        'max',
      ]);
      // 旧配置持久化的 'off' 统一回读为 none，其余未知值回退 medium
      expect(ThinkingEffort.fromId('off'), equals(ThinkingEffort.none));
      expect(ThinkingEffort.fromId('xhigh'), equals(ThinkingEffort.xhigh));
      expect(ThinkingEffort.fromId('max'), equals(ThinkingEffort.max));
      expect(ThinkingEffort.fromId('nonsense'), equals(ThinkingEffort.medium));

      // 不支持思考梯度的模型默认档位为 none，推理模型回退 high
      expect(
        const LlmModelConfig(id: 'm', name: 'm').defaultThinkingEffort,
        equals(ThinkingEffort.none),
      );
      expect(
        const LlmModelConfig(
          id: 'r',
          name: 'r',
          reasoning: true,
        ).defaultThinkingEffort,
        equals(ThinkingEffort.high),
      );

      // 未显式指定温度时默认 1.0 (创意生成默认档)
      expect(const LlmModelConfig(id: 't', name: 't').temperature, equals(1.0));
    });
  });

  group('NaiGeneratedImage 历史角标与序列化', () {
    test('isUpscaled / isImportedReference JSON 往返与角标文案优先级', () {
      const params = NaiGenerationParams(prompt: '1girl');
      final upscaled = NaiGeneratedImage(
        id: 'img_up',
        bytes: Uint8List.fromList([1, 2, 3]),
        params: params,
        createdAt: DateTime(2026, 12, 1),
        seed: 42,
        isOpusFree: false,
        isUpscaled: true,
      );

      // 角标文案：放大 > 修复 > 导入 优先
      expect(upscaled.provenance, equals(NaiImageProvenance.upscaled));
      final imported = upscaled.copyWith(
        isUpscaled: false,
        isImportedReference: true,
      );
      expect(imported.provenance, equals(NaiImageProvenance.imported));
      final repaired = upscaled.copyWith(isUpscaled: false, isInpainted: true);
      expect(repaired.provenance, equals(NaiImageProvenance.inpainted));
      final normal = NaiGeneratedImage(
        id: 'img_n',
        bytes: Uint8List(0),
        params: params,
        createdAt: DateTime(2026, 12, 2),
        seed: -1,
        isOpusFree: true,
      );
      expect(normal.provenance, isNull);

      // JSON 往返：标记保留，普通图不携带字段
      final upJson = upscaled.toJson();
      expect(upJson['isUpscaled'], isTrue);
      final restored = NaiGeneratedImage.fromJson(upJson);
      expect(restored.isUpscaled, isTrue);
      expect(restored.provenance, equals(NaiImageProvenance.upscaled));

      // 修复标记 JSON 往返同样保留
      final repairedJson = repaired.toJson();
      expect(repairedJson['isInpainted'], isTrue);
      final restoredRepaired = NaiGeneratedImage.fromJson(repairedJson);
      expect(restoredRepaired.isInpainted, isTrue);
      expect(restoredRepaired.provenance, equals(NaiImageProvenance.inpainted));

      final normalJson = normal.toJson();
      expect(normalJson.containsKey('isUpscaled'), isFalse);
      expect(normalJson.containsKey('isImportedReference'), isFalse);
      expect(normalJson.containsKey('isInpainted'), isFalse);
      final restoredNormal = NaiGeneratedImage.fromJson(normalJson);
      expect(restoredNormal.isUpscaled, isFalse);
      expect(restoredNormal.isImportedReference, isFalse);
    });
  });

  group('V5 Full effort toggle', () {
    const medium = NaiGenerationParams(
      prompt: '1girl, -3::hat::',
      negativePrompt: 'extra fingers',
      model: NaiModel.v5Full,
      effort: NaiEffort.medium,
      width: 832,
      height: 1216,
      steps: 28,
      scale: 6.5,
      cfgRescale: 0.45,
      sampler: NaiSampler.kEuler,
      ucPresetKey: 'Light',
      qualityToggle: false,
      characterPrompts: [
        NaiCharacterPrompt(
          id: 'a',
          name: 'A',
          prompt: 'girl',
          negativePrompt: 'hat',
        ),
      ],
    );

    test('medium request uses distilled model and locked parameters', () {
      final payload = medium.toApiPayload();
      final parameters = payload['parameters'] as Map<String, dynamic>;
      final negative = parameters['negative_prompt'] as String;

      expect(payload['model'], equals(NaiEffort.mediumModelId));
      expect(payload.containsKey('effort'), isFalse);
      expect(parameters.containsKey('effort'), isFalse);
      expect(parameters['steps'], equals(14));
      expect(parameters['sampler'], equals('k_euler_ancestral'));
      expect(parameters['cfg_rescale'], equals(0));
      expect(parameters['scale'], equals(6.5));
      expect(parameters['ucPresetId'], equals('heavy'));
      expect(parameters['tag_hint_uc_preset'], equals(2));
      expect(parameters['prefer_brownian'], isTrue);
      expect(payload['input'], contains('-3::hat::'));
      expect(negative, isNot(contains('extra fingers')));
      expect(negative, isNot(contains('bad hands')));
      expect(negative, contains('lowres'));
      final characters = parameters['characterPrompts'] as List;
      expect(characters.single['prompt'], equals('girl'));
      expect(characters.single['uc'], equals(''));

      // 工作台仍保留切回通常档所需的自由设置。
      expect(medium.steps, equals(28));
      expect(medium.sampler, equals(NaiSampler.kEuler));
      expect(medium.cfgRescale, equals(0.45));
      expect(medium.negativePrompt, equals('extra fingers'));
      expect(medium.ucPresetKey, equals('Light'));
    });

    test('high restores the stored free settings in the request', () {
      final payload = medium.copyWith(effort: NaiEffort.high).toApiPayload();
      final parameters = payload['parameters'] as Map<String, dynamic>;

      expect(payload['model'], equals('nai-diffusion-5-full'));
      expect(parameters['steps'], equals(28));
      expect(parameters['sampler'], equals('k_euler'));
      expect(parameters['cfg_rescale'], equals(0.45));
      expect(parameters['scale'], equals(6.5));
      expect(parameters['ucPresetId'], equals('light'));
      expect(parameters['negative_prompt'], contains('extra fingers'));
      final characters = parameters['characterPrompts'] as List;
      expect(characters.single['uc'], equals('hat'));
    });

    test('medium inpainting uses the distilled inpaint model', () {
      final payload = medium.toInfillApiPayload(
        sourceBytes: Uint8List.fromList([1]),
        maskBytes: Uint8List.fromList([2]),
        requestWidth: 640,
        requestHeight: 640,
      );
      final parameters = payload['parameters'] as Map<String, dynamic>;

      expect(payload['model'], equals(NaiEffort.mediumInpaintModelId));
      expect(payload['action'], equals('infill'));
      expect(payload.containsKey('effort'), isFalse);
      expect(parameters['steps'], equals(14));
      expect(parameters['sampler'], equals('k_euler_ancestral'));
      expect(parameters['cfg_rescale'], equals(0));
      expect(parameters['negative_prompt'], isNot(contains('extra fingers')));
    });

    test('curated and older models ignore a stored medium effort', () {
      const curated = NaiGenerationParams(
        prompt: 'cat',
        model: NaiModel.v5Curated,
        effort: NaiEffort.medium,
        steps: 23,
        sampler: NaiSampler.kEuler,
        cfgRescale: 0.4,
        negativePrompt: 'blur',
        qualityToggle: false,
        ucPresetKey: 'None',
      );

      final payload = curated.toApiPayload();
      final parameters = payload['parameters'] as Map<String, dynamic>;
      expect(curated.isMediumEffort, isFalse);
      expect(curated.supportsEffort, isFalse);
      expect(payload['model'], equals('nai-diffusion-5-curated'));
      expect(parameters['steps'], equals(23));
      expect(parameters['sampler'], equals('k_euler'));
      expect(parameters['cfg_rescale'], equals(0.4));
      expect(parameters['negative_prompt'], equals('blur'));
    });

    test('missing effort in saved settings stays high', () {
      final legacy = NaiGenerationParams.fromJson({
        'prompt': 'old user',
        'model': 'nai-diffusion-5-full',
        'steps': 28,
        'sampler': 'k_euler',
      });
      expect(legacy.effort, equals(NaiEffort.high));
      expect(legacy.toApiPayload()['model'], equals('nai-diffusion-5-full'));

      final roundTrip = NaiGenerationParams.fromJson(medium.toJson());
      expect(roundTrip.effort, equals(NaiEffort.medium));
      expect(roundTrip.toJson()['effort'], equals('medium'));
      expect(NaiModel.fromId(NaiEffort.mediumModelId), equals(NaiModel.v5Full));
      expect(
        NaiEffort.fromModelId(NaiEffort.mediumModelId),
        equals(NaiEffort.medium),
      );
      expect(
        NaiEffort.fromModelId(NaiEffort.mediumInpaintModelId),
        equals(NaiEffort.medium),
      );
      expect(
        NaiEffort.fromModelId('nai-diffusion-5-curated'),
        equals(NaiEffort.high),
      );
    });

    test('metadata records the distilled model id and locked steps', () {
      final comment = medium.toMetadataComment(seed: 7);
      expect(comment['model'], equals(NaiEffort.mediumModelId));
      expect(comment['steps'], equals(14));
      expect(comment['sampler'], equals('k_euler_ancestral'));
      expect(comment['cfg_rescale'], equals(0));
      expect(comment['uc'], isNot(contains('extra fingers')));
    });
  });

  group('Precise Reference (V5 & V4.5) Protocol & Preprocessing', () {
    final dummyPng = Uint8List.fromList(
      img.encodePng(img.Image(width: 64, height: 96)),
    );

    test(
      'V5 payload maps all reference types, preferSameOutfit, high strength, and forces secondary=0',
      () {
        final params = NaiGenerationParams(
          prompt: '1girl, solo',
          model: NaiModel.v5Full,
          effort: NaiEffort.medium,
          steps: 23,
          preciseReferences: [
            NaiPreciseReference(
              id: 'r1',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.character,
              preferSameOutfit: false,
              strength: 1.0,
              fidelity: 0.4, // V5 应强制按 fidelity=1 -> secondary=0
            ),
            NaiPreciseReference(
              id: 'r2',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.character,
              preferSameOutfit: true,
              strength: 2.5,
            ),
            NaiPreciseReference(
              id: 'r3',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.characterAndStyle,
              preferSameOutfit: true,
              strength: 3.0,
            ),
            NaiPreciseReference(
              id: 'r4',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.characterAndStyle,
              preferSameOutfit: false,
              strength: -0.5,
            ),
            NaiPreciseReference(
              id: 'r5',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.style,
              strength: 4.5,
            ),
            NaiPreciseReference(
              id: 'r6',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.outfit,
              strength: 1.2,
            ),
            NaiPreciseReference(
              id: 'r_disabled',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.outfit,
              enabled: false,
            ),
          ],
        );

        // V5 Full 挂载精准参考时必须强制切回 High effort，且不再 Opus 免费
        expect(params.isEffortForcedByPreciseReference, isTrue);
        expect(params.effectiveEffort, equals(NaiEffort.high));
        expect(params.apiModelId, equals('nai-diffusion-5-full'));
        expect(params.effectiveSteps, equals(23));
        expect(params.isOpusFree, isFalse);

        final payload = params.toApiPayload(
          preparedReferenceImages: ['b1', 'b2', 'b3', 'b4', 'b5', 'b6'],
        );
        expect(payload['model'], equals('nai-diffusion-5-full'));
        final p = payload['parameters'] as Map<String, dynamic>;
        expect(
          p['director_reference_images'],
          equals(['b1', 'b2', 'b3', 'b4', 'b5', 'b6']),
        );
        final descs = (p['director_reference_descriptions'] as List)
            .cast<Map<String, dynamic>>();
        expect(
          descs
              .map(
                (d) => (d['caption'] as Map<String, dynamic>)['base_caption'],
              )
              .toList(),
          equals([
            'character',
            'character_mainoutfit',
            'character&style',
            'character&style_anyoutfit',
            'style',
            'costume',
          ]),
        );
        expect(descs.every((d) => d['legacy_uc'] == false), isTrue);
        expect(
          p['director_reference_strength_values'],
          equals([1.0, 2.5, 3.0, -0.5, 4.5, 1.2]),
        );
        expect(
          p['director_reference_secondary_strength_values'],
          equals([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        );
        expect(
          p['director_reference_information_extracted'],
          equals([1.0, 1.0, 1.0, 1.0, 1.0, 1.0]),
        );

        // V5 Inpainting 暂不支持精准参考，infill 请求不得下发 director_reference_*
        final infill = params.toInfillApiPayload(
          sourceBytes: dummyPng,
          maskBytes: dummyPng,
          requestWidth: 832,
          requestHeight: 1216,
        );
        final ip = infill['parameters'] as Map<String, dynamic>;
        expect(ip.containsKey('director_reference_images'), isFalse);
        expect(ip.containsKey('director_reference_descriptions'), isFalse);
      },
    );

    test(
      'V4.5 filters outfit, normalizes captions, preserves fidelity, and supports infill',
      () {
        final params = NaiGenerationParams(
          prompt: '1girl',
          model: NaiModel.v45Full,
          preciseReferences: [
            NaiPreciseReference(
              id: 'r1',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.character,
              preferSameOutfit: true,
              strength: 0.8,
              fidelity: 0.7,
            ),
            NaiPreciseReference(
              id: 'r2',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.characterAndStyle,
              preferSameOutfit: false,
              strength: 0.9,
              fidelity: 0.25,
            ),
            NaiPreciseReference(
              id: 'r3',
              imageBytes: dummyPng,
              type: NaiPreciseRefType.outfit,
            ),
          ],
        );

        final payload = params.toApiPayload(
          preparedReferenceImages: ['x1', 'x2'],
        );
        final p = payload['parameters'] as Map<String, dynamic>;
        final descs = (p['director_reference_descriptions'] as List)
            .cast<Map<String, dynamic>>();
        expect(
          descs
              .map(
                (d) => (d['caption'] as Map<String, dynamic>)['base_caption'],
              )
              .toList(),
          equals(['character', 'character&style']),
        );
        expect(
          p['director_reference_secondary_strength_values'],
          equals([0.3, 0.75]),
        );

        final infill = params.toInfillApiPayload(
          sourceBytes: dummyPng,
          maskBytes: dummyPng,
          requestWidth: 832,
          requestHeight: 1216,
          preparedReferenceImages: ['x1', 'x2'],
        );
        final ip = infill['parameters'] as Map<String, dynamic>;
        expect(ip['director_reference_images'], equals(['x1', 'x2']));
      },
    );

    test(
      'PreciseReferenceImageService V5 97-bucket crop & V4.5 letterbox match official geometry',
      () {
        expect(PreciseReferenceImageService.v5Buckets.length, equals(97));

        // 精确命中 832x1216 桶时 unchanged=true
        final exact = PreciseReferenceImageService.computeV5BucketCrop(
          832,
          1216,
        );
        expect(exact.unchanged, isTrue);
        expect((exact.width, exact.height), equals((832, 1216)));

        // 600x900 (2:3) -> 匹配 832x1216 桶并产出精确 832x1216 PNG
        final srcPortrait = Uint8List.fromList(
          img.encodePng(img.Image(width: 600, height: 900)),
        );
        final v5Out = PreciseReferenceImageService.processSingleImageBytes(
          srcPortrait,
          useV5Bucket: true,
        );
        final v5Decoded = img.decodePng(v5Out)!;
        expect((v5Decoded.width, v5Decoded.height), equals((832, 1216)));

        // V4.5 竖/横/方图分别命中三档标准大尺寸
        final v45Portrait = PreciseReferenceImageService.computeV45Letterbox(
          600,
          900,
        );
        expect((
          v45Portrait.canvasWidth,
          v45Portrait.canvasHeight,
        ), equals((1024, 1536)));
        final v45Landscape = PreciseReferenceImageService.computeV45Letterbox(
          1600,
          900,
        );
        expect((
          v45Landscape.canvasWidth,
          v45Landscape.canvasHeight,
        ), equals((1536, 1024)));
        final v45Square = PreciseReferenceImageService.computeV45Letterbox(
          500,
          500,
        );
        expect((
          v45Square.canvasWidth,
          v45Square.canvasHeight,
        ), equals((1472, 1472)));
      },
    );
  });

  group('Vibe Transfer Protocol, Codec & V3 Preprocessing', () {
    final dummyPng = Uint8List.fromList(
      img.encodePng(img.Image(width: 120, height: 60)),
    );

    test(
      'V4.5 encoded Vibe Transfer normalizes strengths and respects Precise Reference exclusivity',
      () {
        final v1 = NaiVibeReference(
          id: 'v1',
          displayName: 'style_a.naiv4vibe',
          sourceType: NaiVibeSourceType.naiv4vibe,
          encodingsByModel: const {'nai-diffusion-4-5-full': 'ENC_A'},
          encodedInfoExtractedByModel: const {'nai-diffusion-4-5-full': 1.0},
          strength: 0.8,
          informationExtracted: 1.0,
        );
        final v2 = NaiVibeReference(
          id: 'v2',
          displayName: 'style_b.naiv4vibe',
          sourceType: NaiVibeSourceType.naiv4vibe,
          encodingsByModel: const {'nai-diffusion-4-5-full': 'ENC_B'},
          encodedInfoExtractedByModel: const {'nai-diffusion-4-5-full': 1.0},
          strength: 1.2,
          informationExtracted: 1.0,
        );

        final params = NaiGenerationParams(
          prompt: '1girl',
          model: NaiModel.v45Full,
          vibeReferences: [v1, v2],
          normalizeVibeStrength: true,
        );
        expect(params.isOpusFree, isTrue);

        final payload = params.toApiPayload();
        final p = payload['parameters'] as Map<String, dynamic>;
        expect(p['reference_image_multiple'], equals(['ENC_A', 'ENC_B']));
        // 0.8 + 1.2 = 2.0 > 1.0 -> 归一化为 [0.4, 0.6]
        expect(p['reference_strength_multiple'], equals([0.4, 0.6]));
        expect(p['normalize_reference_strength_multiple'], isTrue);
        // 编码式 Vibe 不发送 reference_information_extracted_multiple
        expect(
          p.containsKey('reference_information_extracted_multiple'),
          isFalse,
        );

        // 与精准参考同时激活时，精准参考优先、Vibe 被屏蔽
        final withPrecise = params.copyWith(
          preciseReferences: [
            NaiPreciseReference(id: 'pr1', imageBytes: dummyPng),
          ],
        );
        final p2 =
            withPrecise.toApiPayload(
                  preparedReferenceImages: ['REF_1'],
                )['parameters']
                as Map<String, dynamic>;
        expect(p2.containsKey('director_reference_images'), isTrue);
        expect(p2.containsKey('reference_image_multiple'), isFalse);

        // V5 不支持 Vibe Transfer
        final v5Params = params.copyWith(model: NaiModel.v5Full);
        final pV5 =
            v5Params.toApiPayload()['parameters'] as Map<String, dynamic>;
        expect(pV5.containsKey('reference_image_multiple'), isFalse);
      },
    );

    test(
      'V3 Vibe Transfer sends raw image arrays with info_extracted and 448x448 preprocessing',
      () {
        final v3Vibe = NaiVibeReference(
          id: 'v3_1',
          displayName: 'ref.png',
          rawImageBytes: dummyPng,
          strength: 0.7,
          informationExtracted: 0.85,
        );
        final params = NaiGenerationParams(
          prompt: '1girl',
          model: NaiModel.v3,
          vibeReferences: [v3Vibe],
        );
        final payload = params.toApiPayload(preparedVibeImages: ['V3_448_B64']);
        final p = payload['parameters'] as Map<String, dynamic>;
        expect(p['reference_image_multiple'], equals(['V3_448_B64']));
        expect(p['reference_strength_multiple'], equals([0.7]));
        expect(p['reference_information_extracted_multiple'], equals([0.85]));

        final processed = VibeTransferService.processV3ImageBytes(dummyPng);
        final decoded = img.decodePng(processed)!;
        expect((decoded.width, decoded.height), equals((448, 448)));
      },
    );

    test(
      'VibeTransferService parses .naiv4vibe and .naiv4vibebundle with multi-model encodings',
      () {
        final singleJson = jsonEncode({
          'identifier': 'novelai-vibe-transfer',
          'version': 1,
          'type': 'encoding',
          'name': 'WaterColor',
          'importInfo': {
            'model': 'nai-diffusion-4-5-full',
            'information_extracted': 0.7,
            'strength': 0.55,
          },
          'encodings': {
            'v4-5full': {
              'k1': {
                'encoding': 'ENCODED_V45',
                'params': {'information_extracted': 0.7},
              },
            },
            'v4full': {
              'k2': {
                'encoding': 'ENCODED_V4',
                'params': {'information_extracted': 0.7},
              },
            },
          },
        });

        final parsedSingle = VibeTransferService.parseFileBytesSync(
          fileName: 'watercolor.naiv4vibe',
          bytes: Uint8List.fromList(utf8.encode(singleJson)),
        );
        expect(parsedSingle.length, equals(1));
        final ref = parsedSingle.first.toReference('id1');
        expect(ref.displayName, equals('WaterColor'));
        expect(ref.strength, equals(0.55));
        expect(ref.resolveEncodingFor(NaiModel.v45Full), equals('ENCODED_V45'));
        expect(ref.resolveEncodingFor(NaiModel.v4Full), equals('ENCODED_V4'));
        expect(ref.needsServerEncodingFor(NaiModel.v45Full), isFalse);

        final bundleJson = jsonEncode({
          'identifier': 'novelai-vibe-transfer-bundle',
          'version': 1,
          'vibes': [jsonDecode(singleJson), jsonDecode(singleJson)],
        });
        final parsedBundle = VibeTransferService.parseFileBytesSync(
          fileName: 'pack.naiv4vibebundle',
          bytes: Uint8List.fromList(utf8.encode(bundleJson)),
        );
        expect(parsedBundle.length, equals(2));
      },
    );
  });

  group('图生图 (Img2Img) Payload 与图像预处理', () {
    test('启用图生图时 V5 与 V3 均切为 action=img2img 并携带完整协议字段', () {
      final rawBytes = Uint8List.fromList([10, 20, 30]);
      final v5Params = NaiGenerationParams(
        prompt: '1girl',
        model: NaiModel.v5Full,
        width: 832,
        height: 1216,
        seed: 1000,
        img2imgReference: NaiImg2ImgReference(
          imageBytes: rawBytes,
          strength: 0.65,
          noise: 0.15,
          enabled: true,
        ),
      );

      final v5Payload = v5Params.toApiPayload(
        preparedImg2ImgImage: 'PREPARED_B64',
      );
      expect(v5Payload['action'], equals('img2img'));
      final v5P = v5Payload['parameters'] as Map<String, dynamic>;
      expect(v5P['image'], equals('PREPARED_B64'));
      expect(v5P['strength'], equals(0.65));
      expect(v5P['noise'], equals(0.15));
      expect(v5P['extra_noise_seed'], equals(999));
      expect(v5P['color_correct'], isFalse);

      final v3Payload = v5Params
          .copyWith(model: NaiModel.v3)
          .toApiPayload(preparedImg2ImgImage: 'PREPARED_V3_B64');
      expect(v3Payload['action'], equals('img2img'));
      final v3P = v3Payload['parameters'] as Map<String, dynamic>;
      expect(v3P['image'], equals('PREPARED_V3_B64'));
      expect(v3P['extra_noise_seed'], equals(999));
      expect(v3P['color_correct'], isFalse);

      // 停用图生图时回退普通文生图，不携带 img2img 字段
      final disabledPayload = v5Params
          .copyWith(
            img2imgReference: v5Params.img2imgReference!.copyWith(
              enabled: false,
            ),
          )
          .toApiPayload();
      expect(disabledPayload['action'], equals('generate'));
      final disabledP = disabledPayload['parameters'] as Map<String, dynamic>;
      expect(disabledP.containsKey('image'), isFalse);
      expect(disabledP.containsKey('strength'), isFalse);
      expect(disabledP.containsKey('noise'), isFalse);
      expect(disabledP.containsKey('extra_noise_seed'), isFalse);
      expect(disabledP.containsKey('color_correct'), isFalse);
    });

    test('Img2ImgImageService 按目标尺寸缩放、透传纯净匹配 PNG 并对齐 64 网格分辨率', () {
      // 1. 尺寸不匹配时缩放到精确目标宽高
      final src = img.Image(width: 200, height: 100, numChannels: 4);
      img.fill(src, color: img.ColorRgba8(120, 80, 200, 255));
      final srcPng = Uint8List.fromList(img.encodePng(src));
      final resizedBytes = Img2ImgImageService.processImageBytes(
        srcPng,
        targetWidth: 128,
        targetHeight: 64,
      );
      final decoded = img.decodePng(resizedBytes)!;
      expect((decoded.width, decoded.height), equals((128, 64)));

      // 2. 尺寸已匹配且 alpha 正常时直接透传原字节
      final passthrough = Img2ImgImageService.processImageBytes(
        resizedBytes,
        targetWidth: 128,
        targetHeight: 64,
      );
      expect(identical(passthrough, resizedBytes), isTrue);

      // 3. 含 stealth_pngcomp alpha=254 噪点时自动归整为 255
      final stealthImg = img.Image(width: 64, height: 64, numChannels: 4);
      img.fill(stealthImg, color: img.ColorRgba8(10, 20, 30, 254));
      final stealthPng = Uint8List.fromList(img.encodePng(stealthImg));
      final cleaned = Img2ImgImageService.processImageBytes(
        stealthPng,
        targetWidth: 64,
        targetHeight: 64,
      );
      final cleanedDecoded = img.decodePng(cleaned)!;
      expect(cleanedDecoded.getPixel(0, 0).a.toInt(), equals(255));

      // 4. 分辨率对齐 64 网格规则
      expect(
        Img2ImgImageService.resolveTargetResolution(832, 1216),
        equals((width: 832, height: 1216)),
      );
      final snappedLandscape = Img2ImgImageService.resolveTargetResolution(
        1920,
        1080,
      );
      expect(snappedLandscape.width % 64, equals(0));
      expect(snappedLandscape.height % 64, equals(0));
      expect(snappedLandscape.width > snappedLandscape.height, isTrue);
    });
  });
}

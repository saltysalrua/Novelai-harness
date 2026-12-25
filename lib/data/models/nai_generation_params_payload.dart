part of 'nai_generation_params.dart';

/// toMetadataComment 与 toApiPayload 共用的多角色 payload 结构
class _NaiCharacterPayloadParts {
  final List<Map<String, dynamic>> charCaptions;
  final List<Map<String, dynamic>> negativeCharCaptions;
  final List<Map<String, dynamic>> characterPrompts;

  const _NaiCharacterPayloadParts({
    required this.charCaptions,
    required this.negativeCharCaptions,
    required this.characterPrompts,
  });
}

String _encodeInfillBodyWorker(
  ({
    Map<String, dynamic> payload,
    IsolateBytes sourceBytes,
    IsolateBytes maskBytes,
  })
  args,
) {
  final params = args.payload['parameters'] as Map<String, dynamic>;
  params['image'] = base64Encode(args.sourceBytes.materialize());
  params['mask'] = base64Encode(args.maskBytes.materialize());
  return jsonEncode(args.payload);
}

extension _NaiGenerationParamsPayloadExt on NaiGenerationParams {
  /// 构建 Vibe Transfer 协议字段块 (仅普通生图支持，Inpainting 不下发)。
  Map<String, dynamic> _buildVibeTransferPayload({
    List<String>? preparedVibeImages,
  }) {
    final activeVibes = effectiveVibeReferences();
    if (activeVibes.isEmpty) return const {};

    if (model.usesEncodedVibeTransfer) {
      final encodings = <String>[];
      final rawStrengths = <double>[];
      if (preparedVibeImages != null &&
          preparedVibeImages.length == activeVibes.length) {
        for (var i = 0; i < activeVibes.length; i++) {
          final enc = preparedVibeImages[i];
          if (enc.isEmpty) continue;
          encodings.add(enc);
          rawStrengths.add(activeVibes[i].strength);
        }
      } else {
        for (final vibe in activeVibes) {
          final enc = vibe.resolveEncodingFor(model);
          if (enc == null || enc.isEmpty) continue;
          encodings.add(enc);
          rawStrengths.add(vibe.strength);
        }
      }
      if (encodings.isEmpty) return const {};
      final normalizedStrengths = NaiVibeReference.normalizeStrengths(
        rawStrengths,
        normalize: normalizeVibeStrength,
      );
      return {
        'reference_image_multiple': encodings,
        'reference_strength_multiple': normalizedStrengths,
        'normalize_reference_strength_multiple': normalizeVibeStrength,
      };
    }

    // V3 / Furry V3 原图式 Vibe Transfer
    final encodedImages =
        (preparedVibeImages != null &&
            preparedVibeImages.length == activeVibes.length)
        ? preparedVibeImages
        : activeVibes
              .where((v) => v.hasRawImage)
              .map((v) => base64Encode(v.rawImageBytes!))
              .toList();
    if (encodedImages.length != activeVibes.length) return const {};
    return {
      'reference_image_multiple': encodedImages,
      'reference_information_extracted_multiple': activeVibes
          .map((v) => v.informationExtracted)
          .toList(),
      'reference_strength_multiple': activeVibes
          .map((v) => v.strength)
          .toList(),
    };
  }

  /// 构建精准参考 (Director Reference) 协议字段块；无生效参考时返回空 Map。
  Map<String, dynamic> _buildPreciseReferencePayload({
    required bool forInpaint,
    List<String>? preparedReferenceImages,
  }) {
    final activeRefs = effectivePreciseReferences(forInpaint: forInpaint);
    if (activeRefs.isEmpty) return const {};

    final encodedImages =
        (preparedReferenceImages != null &&
            preparedReferenceImages.length == activeRefs.length)
        ? preparedReferenceImages
        : activeRefs.map((r) => base64Encode(r.imageBytes)).toList();

    return {
      'director_reference_images': encodedImages,
      'director_reference_descriptions': activeRefs
          .map(
            (r) => {
              'caption': {
                'base_caption': r.resolveApiDescription(model),
                'char_captions': <dynamic>[],
              },
              'legacy_uc': false,
            },
          )
          .toList(),
      'director_reference_information_extracted': activeRefs
          .map((r) => r.informationExtracted)
          .toList(),
      'director_reference_strength_values': activeRefs
          .map((r) => r.strength)
          .toList(),
      'director_reference_secondary_strength_values': activeRefs
          .map((r) => r.resolveApiSecondaryStrength(model))
          .toList(),
    };
  }

  Map<String, dynamic> _buildApiPayload({
    bool streaming = false,
    List<String>? preparedReferenceImages,
    List<String>? preparedVibeImages,
    String? preparedImg2ImgImage,
  }) {
    final apiPrompt = effectivePrompt;
    final apiNegative = requestNegativePrompt;
    final isV4OrAbove = model.isV4OrAbove;
    final requestSampler = effectiveSampler;
    final activeImg2Img = hasEffectiveImg2Img ? img2imgReference : null;
    final action = activeImg2Img != null ? 'img2img' : 'generate';
    // 官网对 Euler Ancestral + 非 Native 噪声调度固定开启布朗尼修正，保持一致
    final usesBrownianEulerAncestral =
        requestSampler == NaiSampler.kEulerAncestral &&
        noiseSchedule != NoiseSchedule.native;

    final baseParameters = <String, dynamic>{
      'width': width,
      'height': height,
      'scale': scale,
      'cfg_rescale': effectiveCfgRescale,
      'sampler': requestSampler.id,
      'noise_schedule': noiseSchedule.id,
      'steps': effectiveSteps,
      'n_samples': nSamples,
      'ucPresetId': requestUcPresetId,
      'qualityPresetId': _qualityPresetId,
      'tag_hint_uc_preset': requestUcPresetTagHint,
      'tag_hint_qt': _qualityTagHint,
      'dynamic_thresholding': false,
      'controlnet_strength': 1,
      'legacy': false,
      'add_original_image': false,
      'image_format': 'png',
      if (activeImg2Img != null) ...{
        'image': preparedImg2ImgImage ?? base64Encode(activeImg2Img.imageBytes),
        'strength': activeImg2Img.clampedStrength,
        'noise': activeImg2Img.clampedNoise,
        'extra_noise_seed': seed - 1,
        'color_correct': false,
      },
      // 流式端点必须显式声明 msgpack 分帧，否则服务端不会输出 intermediate 中间帧
      if (streaming) 'stream': 'msgpack',
      // 官网在负面词为空时改发 uc 空串
      if (apiNegative.isEmpty) 'uc': '' else 'negative_prompt': apiNegative,
      'seed': seed,
      if (usesBrownianEulerAncestral) ...{
        'deliberate_euler_ancestral_bug': false,
        'prefer_brownian': true,
      },
    };

    if (isV4OrAbove) {
      // 多角色隔离: characterPrompts + v4_prompt 的 char_captions (仅启用角色)。
      // AI's Choice 用 use_coords=false 关闭位置约束，但仍保留协议必需的
      // center/centers 结构；自定义定位时 use_coords=true，手动指定过的角色
      // 用其坐标，未指定的按启用顺序自动布局；V4/V4.5 官方限制 5x5 网格，
      // 坐标量化到 1/4 步长，V5 为自由连续小数坐标。
      final parts = _buildCharacterPayloadParts();
      final useCoords = this.useCoords;
      final referenceFields = _buildPreciseReferencePayload(
        forInpaint: false,
        preparedReferenceImages: preparedReferenceImages,
      );
      final vibeFields = _buildVibeTransferPayload(
        preparedVibeImages: preparedVibeImages,
      );

      return {
        'input': apiPrompt,
        'model': apiModelId,
        'action': action,
        'parameters': {
          ...baseParameters,
          ...referenceFields,
          ...vibeFields,
          'params_version': 4,
          'use_coords': useCoords,
          'legacy_v3_extend': false,
          'legacy_uc': false,
          'characterPrompts': parts.characterPrompts,
          'v4_prompt': {
            'caption': {
              'base_caption': apiPrompt,
              'char_captions': parts.charCaptions,
            },
            'use_coords': useCoords,
            'use_order': true,
          },
          'v4_negative_prompt': {
            'caption': {
              'base_caption': apiNegative,
              'char_captions': parts.negativeCharCaptions,
            },
            'legacy_uc': false,
          },
        },
      };
    }

    // v3 时代模型才下发 SMEA 开关 (同时支持 V3 原图式 Vibe Transfer)
    final v3VibeFields = _buildVibeTransferPayload(
      preparedVibeImages: preparedVibeImages,
    );
    return {
      'input': apiPrompt,
      'model': apiModelId,
      'action': action,
      'parameters': {
        ...baseParameters,
        ...v3VibeFields,
        'sm': false,
        'sm_dyn': false,
      },
    };
  }

  Future<String> _encodeInfillApiBodyAsync({
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
    bool streaming = false,
    List<String>? preparedReferenceImages,
  }) {
    final payload = _buildInfillApiPayload(
      sourceBytes: sourceBytes,
      maskBytes: maskBytes,
      requestWidth: requestWidth,
      requestHeight: requestHeight,
      strength: strength,
      noise: noise,
      streaming: streaming,
      preparedReferenceImages: preparedReferenceImages,
      preparedSourceBase64: '',
      preparedMaskBase64: '',
    );
    final totalBinaryBytes = sourceBytes.length + maskBytes.length;
    if (totalBinaryBytes < kIsolateBase64ThresholdBytes &&
        estimateJsonEncodedSize(payload, limit: kIsolateJsonThresholdBytes) <
            kIsolateJsonThresholdBytes) {
      final params = payload['parameters'] as Map<String, dynamic>;
      params['image'] = base64Encode(sourceBytes);
      params['mask'] = base64Encode(maskBytes);
      return Future<String>.value(jsonEncode(payload));
    }
    return runIsolated(_encodeInfillBodyWorker, (
      payload: payload,
      sourceBytes: IsolateBytes(sourceBytes),
      maskBytes: IsolateBytes(maskBytes),
    ));
  }

  Future<Map<String, dynamic>> _buildInfillApiPayloadAsync({
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
    bool streaming = false,
    List<String>? preparedReferenceImages,
  }) async {
    final encoded = await Future.wait<String>([
      base64EncodeIsolated(sourceBytes),
      base64EncodeIsolated(maskBytes),
    ]);
    return _buildInfillApiPayload(
      sourceBytes: sourceBytes,
      maskBytes: maskBytes,
      requestWidth: requestWidth,
      requestHeight: requestHeight,
      strength: strength,
      noise: noise,
      streaming: streaming,
      preparedReferenceImages: preparedReferenceImages,
      preparedSourceBase64: encoded[0],
      preparedMaskBase64: encoded[1],
    );
  }

  Map<String, dynamic> _buildInfillApiPayload({
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
    bool streaming = false,
    List<String>? preparedReferenceImages,
    String? preparedSourceBase64,
    String? preparedMaskBase64,
  }) {
    final apiPrompt = effectivePrompt;
    final apiNegative = requestNegativePrompt;
    final inpaintModel = apiInpaintModelId;
    final isV4OrAbove = model.isV4OrAbove;
    final requestSampler = effectiveSampler;

    final usesBrownianEulerAncestral =
        requestSampler == NaiSampler.kEulerAncestral &&
        noiseSchedule != NoiseSchedule.native;

    final baseParameters = <String, dynamic>{
      'width': requestWidth,
      'height': requestHeight,
      'scale': scale,
      'cfg_rescale': effectiveCfgRescale,
      'sampler': requestSampler.id,
      'noise_schedule': noiseSchedule.id,
      'steps': effectiveSteps,
      'n_samples': nSamples,
      'ucPresetId': requestUcPresetId,
      'qualityPresetId': _qualityPresetId,
      'tag_hint_uc_preset': requestUcPresetTagHint,
      'tag_hint_qt': _qualityTagHint,
      'dynamic_thresholding': false,
      'controlnet_strength': 1,
      'legacy': false,
      'add_original_image': false,
      'image_format': 'png',
      'image': preparedSourceBase64 ?? base64Encode(sourceBytes),
      'mask': preparedMaskBase64 ?? base64Encode(maskBytes),
      'strength': strength,
      'noise': noise,
      'extra_noise_seed': seed - 1,
      if (streaming) 'stream': 'msgpack',
      if (apiNegative.isEmpty) 'uc': '' else 'negative_prompt': apiNegative,
      'seed': seed,
      if (usesBrownianEulerAncestral) ...{
        'deliberate_euler_ancestral_bug': false,
        'prefer_brownian': true,
      },
    };

    if (isV4OrAbove) {
      final parts = _buildCharacterPayloadParts();
      final useCoords = this.useCoords;
      final referenceFields = _buildPreciseReferencePayload(
        forInpaint: true,
        preparedReferenceImages: preparedReferenceImages,
      );

      return {
        'input': apiPrompt,
        'model': inpaintModel,
        'action': 'infill',
        'parameters': {
          ...baseParameters,
          ...referenceFields,
          'params_version': 4,
          'use_coords': useCoords,
          'legacy_v3_extend': false,
          'legacy_uc': false,
          'characterPrompts': parts.characterPrompts,
          'v4_prompt': {
            'caption': {
              'base_caption': apiPrompt,
              'char_captions': parts.charCaptions,
            },
            'use_coords': useCoords,
            'use_order': true,
          },
          'v4_negative_prompt': {
            'caption': {
              'base_caption': apiNegative,
              'char_captions': parts.negativeCharCaptions,
            },
            'legacy_uc': false,
          },
        },
      };
    }

    return {
      'input': apiPrompt,
      'model': inpaintModel,
      'action': 'infill',
      'parameters': {...baseParameters, 'sm': false, 'sm_dyn': false},
    };
  }

  /// 构建 V4+ 多角色的三套官方协议结构 (正向/负向 char_captions 与
  /// characterPrompts 条目)，toApiPayload 与 toMetadataComment 共用，
  /// 保证请求与嵌入 PNG 的元数据完全同构。
  _NaiCharacterPayloadParts _buildCharacterPayloadParts() {
    final enabledCharacters = enabledCharacterPrompts;
    final useCoords = this.useCoords;
    final quantize = model.isV5
        ? (double v) => v.clamp(0.0, 1.0)
        : NaiCharacterPositionLayout.gridQuantize;

    final charCaptions = <Map<String, dynamic>>[];
    final negativeCharCaptions = <Map<String, dynamic>>[];
    final characterPromptEntries = <Map<String, dynamic>>[];
    for (var i = 0; i < enabledCharacters.length; i++) {
      final character = enabledCharacters[i];
      // 与本地 Aaalice 参考一致，AI 选择也必须提供完整角色结构。
      // 此时中心只是占位，不使用用户留存的自定义位置，约束由 use_coords 关闭。
      final raw = useCoords
          ? character.resolveCenter(i, enabledCharacters.length)
          : const (x: 0.5, y: 0.5);
      final center = (x: quantize(raw.x), y: quantize(raw.y));
      charCaptions.add({
        'centers': [
          {'x': center.x, 'y': center.y},
        ],
        'char_caption': character.prompt,
      });
      negativeCharCaptions.add({
        'centers': [
          {'x': center.x, 'y': center.y},
        ],
        'char_caption': isMediumEffort ? '' : character.negativePrompt,
      });
      final characterUc = isMediumEffort ? '' : character.negativePrompt;
      characterPromptEntries.add({
        'center': {'x': center.x, 'y': center.y},
        'prompt': character.prompt,
        'uc': characterUc,
        'enabled': true,
      });
    }
    return _NaiCharacterPayloadParts(
      charCaptions: charCaptions,
      negativeCharCaptions: negativeCharCaptions,
      characterPrompts: characterPromptEntries,
    );
  }

  Map<String, dynamic> _buildMetadataComment({required int seed}) {
    final apiPrompt = effectivePrompt;
    final apiNegative = requestNegativePrompt;
    final isV4OrAbove = model.isV4OrAbove;
    final requestSampler = effectiveSampler;
    // 官网对 Euler Ancestral + 非 Native 噪声调度固定开启布朗尼修正，保持一致
    final usesBrownianEulerAncestral =
        requestSampler == NaiSampler.kEulerAncestral &&
        noiseSchedule != NoiseSchedule.native;

    final comment = <String, dynamic>{
      'prompt': apiPrompt,
      'uc': apiNegative,
      'steps': effectiveSteps,
      'height': height,
      'width': width,
      'scale': scale,
      'uncond_scale': 0.0,
      'cfg_rescale': effectiveCfgRescale,
      'seed': seed,
      'n_samples': nSamples,
      'noise_schedule': noiseSchedule.id,
      'sampler': requestSampler.id,
      'sm': false,
      'sm_dyn': false,
      'model': apiModelId,
      'version': isV4OrAbove ? 1 : 'v3',
      'legacy_v3_extend': false,
      'legacy_uc': false,
      // 结构化预设提示：qualityToggle/qualityPreset/ucPreset 供本程序回读还原，
      // tag_hint_* 为官网 V5 起随请求回显的数字提示 (qt: 0/1/3，uc: 0/2/3/4/5)
      'qualityToggle': qualityToggle,
      'qualityPreset': qualityPreset,
      'ucPreset': isMediumEffort ? 'Heavy' : ucPresetKey,
      'effort': effectiveEffort.id,
      'tag_hint_qt': _qualityTagHint,
      'tag_hint_uc_preset': requestUcPresetTagHint,
      if (transparentBg) 'tag_hint_transparent_background': true,
      if (usesBrownianEulerAncestral) ...{
        'deliberate_euler_ancestral_bug': false,
        'prefer_brownian': true,
      },
    };

    if (isV4OrAbove) {
      final parts = _buildCharacterPayloadParts();
      comment['v4_prompt'] = {
        'caption': {
          'base_caption': apiPrompt,
          'char_captions': parts.charCaptions,
        },
        'use_coords': useCoords,
        'use_order': true,
        'legacy_uc': false,
      };
      comment['v4_negative_prompt'] = {
        'caption': {
          'base_caption': apiNegative,
          'char_captions': parts.negativeCharCaptions,
        },
        'use_coords': false,
        'use_order': false,
        'legacy_uc': false,
      };
    }
    return comment;
  }
}

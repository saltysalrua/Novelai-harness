/// NovelAI 图像生成请求参数与官方 payload 构建。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/banned_word_sanitizer.dart';
import 'package:novelai_harness/data/models/nai_catalog.dart';
import 'package:novelai_harness/data/models/nai_character_prompt.dart';
import 'package:novelai_harness/data/models/nai_img2img_reference.dart';
import 'package:novelai_harness/data/models/nai_precise_reference.dart';
import 'package:novelai_harness/data/models/nai_prompt_presets.dart';
import 'package:novelai_harness/data/models/nai_vibe_reference.dart';

part 'nai_generation_params_json.dart';
part 'nai_generation_params_payload.dart';

/// 图像生成请求参数
@immutable
class NaiGenerationParams {
  final String prompt;
  final String negativePrompt;
  final NaiModel model;

  /// V5 Full 算力档位。其它模型忽略；缺省为通常，兼容旧存档。
  final NaiEffort effort;
  final int width;
  final int height;
  final int steps;
  final double scale;
  final double cfgRescale;
  final NaiSampler sampler;
  final NoiseSchedule noiseSchedule;
  final int seed;
  final NaiSeedMode seedMode;
  final NaiSeedTiming seedTiming;
  final int nSamples;
  final bool qualityToggle;
  final String qualityPreset;
  final String ucPresetKey;
  final bool transparentBg;
  final String? prefixPrompt;
  final String? suffixPrompt;
  final bool applyFixedPrompts;

  /// 是否从返回给 Agent 的参数文本里去掉 [bannedWords]。
  /// 不改编辑框、存档，也不改送往 NovelAI / ComfyUI 的原文。
  final bool stripBannedWords;

  /// 用户维护的违禁词，换行、逗号或分号分隔。
  /// 仅在 [stripBannedWords] 开启时，从 Agent 读到的参数文本里去掉。
  final String bannedWords;

  /// 多角色提示词列表 (仅 V4+ 模型生效，V5 最多 22 个、V4/V4.5 最多 6 个)
  final List<NaiCharacterPrompt> characterPrompts;

  /// 全局角色位置模式：true = AI 自动布局 (官方 AI's Choice，use_coords=false)，
  /// false = 自定义定位 (发送 use_coords=true 与各角色 center)
  final bool characterAiPosition;

  /// 精准参考图列表 (Precise Reference / Director Reference；仅 V5 / V4.5 生效，
  /// 仅驻留内存工作台状态，不写入 SharedPreferences 配置 JSON)
  final List<NaiPreciseReference> preciseReferences;

  /// Vibe Transfer 参考列表 (V4.5 / V4 / V3 生效；V5 不支持；与精准参考互斥；
  /// 仅驻留内存工作台状态，不写入 SharedPreferences 配置 JSON)
  final List<NaiVibeReference> vibeReferences;

  /// 多张编码式 Vibe (V4/V4.5) 是否开启强度归一化 (官网默认 true)
  final bool normalizeVibeStrength;

  /// 图生图 (Image-to-Image) 底图与强度/噪声配置 (仅驻留内存工作台状态，
  /// 不写入 SharedPreferences 配置 JSON)
  final NaiImg2ImgReference? img2imgReference;

  const NaiGenerationParams({
    required this.prompt,
    this.negativePrompt = '',
    this.model = NaiModel.v5Full,
    this.effort = NaiEffort.high,
    this.width = 832,
    this.height = 1216,
    this.steps = 28,
    this.scale = 5.0,
    this.cfgRescale = 0.0,
    this.sampler = NaiSampler.kEuler,
    this.noiseSchedule = NoiseSchedule.karras,
    this.seed = -1,
    this.seedMode = NaiSeedMode.random,
    this.seedTiming = NaiSeedTiming.before,
    this.nSamples = 1,
    this.qualityToggle = true,
    this.qualityPreset = 'Standard',
    this.ucPresetKey = 'Heavy',
    this.transparentBg = false,
    this.prefixPrompt,
    this.suffixPrompt,
    this.applyFixedPrompts = true,
    this.stripBannedWords = false,
    this.bannedWords = '',
    this.characterPrompts = const [],
    this.characterAiPosition = true,
    this.preciseReferences = const [],
    this.vibeReferences = const [],
    this.normalizeVibeStrength = true,
    this.img2imgReference,
  });

  /// 除主正/负提示词 ([prompt] / [negativePrompt]) 外，是否存在任意结构性参数差异。
  /// 新增字段时须同步更新此处，确保工作台参数变更通知不会静默漏发。
  bool hasStructuralDiff(NaiGenerationParams other) =>
      model != other.model ||
      effort != other.effort ||
      width != other.width ||
      height != other.height ||
      steps != other.steps ||
      scale != other.scale ||
      cfgRescale != other.cfgRescale ||
      sampler != other.sampler ||
      noiseSchedule != other.noiseSchedule ||
      seed != other.seed ||
      seedMode != other.seedMode ||
      seedTiming != other.seedTiming ||
      nSamples != other.nSamples ||
      qualityToggle != other.qualityToggle ||
      qualityPreset != other.qualityPreset ||
      ucPresetKey != other.ucPresetKey ||
      transparentBg != other.transparentBg ||
      prefixPrompt != other.prefixPrompt ||
      suffixPrompt != other.suffixPrompt ||
      applyFixedPrompts != other.applyFixedPrompts ||
      stripBannedWords != other.stripBannedWords ||
      bannedWords != other.bannedWords ||
      !identical(characterPrompts, other.characterPrompts) ||
      characterAiPosition != other.characterAiPosition ||
      !identical(preciseReferences, other.preciseReferences) ||
      !identical(vibeReferences, other.vibeReferences) ||
      normalizeVibeStrength != other.normalizeVibeStrength ||
      !identical(img2imgReference, other.img2imgReference);

  /// 返回给 Agent 前按违禁词开关处理一段文本。
  /// 关闭或列表为空时原样返回。生成请求不使用此方法。
  String textForAgent(String text) {
    if (!stripBannedWords || text.isEmpty || bannedWords.trim().isEmpty) {
      return text;
    }
    return BannedWordSanitizer.strip(text, bannedWords);
  }

  /// 组合最终正向词 (前缀 + 核心词 + 后缀 + 透明背景标签)。
  ///
  /// 后缀与透明背景标签走官网两层追加逻辑 ([NovelAiPromptText.applySuffix])：
  /// V4+ 模型支持 `text:` 文字渲染时自动插在 `text:` 标记之前，避免被模型当成画面文字。
  String get finalPrompt {
    final headParts = <String>[];
    if (applyFixedPrompts &&
        prefixPrompt != null &&
        prefixPrompt!.trim().isNotEmpty) {
      headParts.add(prefixPrompt!.trim());
    }
    if (prompt.trim().isNotEmpty) {
      headParts.add(prompt.trim());
    }
    var result = headParts.join(', ');

    if (applyFixedPrompts &&
        suffixPrompt != null &&
        suffixPrompt!.trim().isNotEmpty) {
      result = NovelAiPromptText.applySuffix(
        result,
        suffixPrompt!.trim(),
        isV4OrAbove: model.isV4OrAbove,
        supportsTextRendering: model.supportsTextRendering,
      );
    }
    if (transparentBg) {
      result = NovelAiPromptText.applySuffix(
        result,
        'transparent background',
        isV4OrAbove: model.isV4OrAbove,
        supportsTextRendering: model.supportsTextRendering,
      );
    }
    return result;
  }

  /// 组合实际发送的正向词：
  /// 1. 质量词后缀 (官网两层追加：prompt-mix 分段 + text: 标记前置)；
  /// 2. V5 系列模型的 Auto Text——把引号包住的文字注入 `teXt:` 渲染段
  ///    (官网在质量词之后追加，因此质量词永远落在 teXt: 之前)。
  String get effectivePrompt {
    final qualityTags = qualityToggle
        ? NovelAiQualityTagsHelper.getQualityTags(model, qualityPreset)
        : '';
    final withQuality = qualityTags.trim().isEmpty
        ? finalPrompt
        : NovelAiPromptText.applySuffix(
            finalPrompt,
            qualityTags,
            isV4OrAbove: model.isV4OrAbove,
            supportsTextRendering: model.supportsTextRendering,
          );

    if (!model.isV5) return withQuality;
    final enabled = enabledCharacterPrompts;
    final characters = <NaiAutoTextCharacter>[
      for (var i = 0; i < enabled.length; i++)
        () {
          final center = enabled[i].resolveCenter(i, enabled.length);
          return (
            prompt: enabled[i].prompt,
            centerX: center.x,
            centerY: center.y,
          );
        }(),
    ];
    return NovelAiAutoText.apply(
      withQuality,
      characters: characters,
      useCoords: useCoords,
    );
  }

  /// 组合实际发送的负面词 (官方 UC 预设前缀 + 自定义排除词)。
  /// 官网把预设内容拼在用户负面提示词前面，并做 nsfw 双向处理：
  /// 正向词不含 nsfw 时在负面词最开头附加 nsfw 压制；含 nsfw 时反而移除以放开。
  String get effectiveNegativePrompt =>
      _composeNegative(presetKey: ucPresetKey, userNegative: negativePrompt);

  /// 节约档固定使用 Heavy 排除词，不拼接用户排除词。
  String get requestNegativePrompt => isMediumEffort
      ? _composeNegative(presetKey: 'Heavy', userNegative: '')
      : effectiveNegativePrompt;

  String _composeNegative({
    required String presetKey,
    required String userNegative,
  }) {
    final ucText = NovelAiUndesiredContentHelper.getUndesiredContent(
      model,
      presetKey,
    );
    var effective = [
      ucText,
      userNegative.trim(),
    ].where((s) => s.isNotEmpty).join(', ');

    if (NovelAiPromptText.containsNsfwTag(prompt)) {
      // 正向已有 nsfw：从负面词移除，避免自我冲突
      effective = NovelAiPromptText.removeNsfwTag(effective);
    } else if (presetKey != 'None') {
      // 官方 UC 预设启用时在负面词最开头前置 nsfw 压制；
      // 用户词里已有 nsfw 也照加不误 (官网不去重)，None 时不前置
      effective = 'nsfw, $effective';
    }
    return effective;
  }

  /// 当前模型下实际生效的精准参考图列表。
  /// [forInpaint] 为 true 时按模型是否支持局部重绘参考过滤 (V5 暂不支持，返回空)。
  List<NaiPreciseReference> effectivePreciseReferences({
    bool forInpaint = false,
  }) {
    if (preciseReferences.isEmpty || !model.supportsPreciseReference) {
      return const [];
    }
    return preciseReferences
        .where((r) => r.isEffectiveFor(model, forInpaint: forInpaint))
        .toList();
  }

  /// 是否存在激活的精准参考图 (普通文生图)
  bool get hasEffectivePreciseReferences =>
      effectivePreciseReferences().isNotEmpty;

  /// 当前模型下实际生效的 Vibe Transfer 列表。
  /// 对齐官网互斥规则：V5 不支持 Vibe Transfer；V4.5 下若已激活精准参考则屏蔽 Vibe。
  List<NaiVibeReference> effectiveVibeReferences() {
    if (vibeReferences.isEmpty ||
        !model.supportsVibeTransfer ||
        hasEffectivePreciseReferences) {
      return const [];
    }
    return vibeReferences.where((v) => v.isEffectiveFor(model)).toList();
  }

  /// 是否存在激活的图生图底图 (普通生图将走 action = img2img)
  bool get hasEffectiveImg2Img => img2imgReference?.isEffective ?? false;

  /// 算力开关只在 V5 Full 上生效。
  bool get supportsEffort => model == NaiModel.v5Full;

  /// V5 Full 启用精准参考时强制走 High effort (官网规则：节约档不支持精准参考)
  bool get isEffortForcedByPreciseReference =>
      supportsEffort && hasEffectivePreciseReferences;

  NaiEffort get effectiveEffort =>
      supportsEffort && !isEffortForcedByPreciseReference
      ? effort
      : NaiEffort.high;

  bool get isMediumEffort => effectiveEffort == NaiEffort.medium;

  /// 实际请求的模型 id。节约档换成蒸馏模型，不另发 effort 字段。
  String get apiModelId => isMediumEffort ? NaiEffort.mediumModelId : model.id;

  String get apiInpaintModelId =>
      isMediumEffort ? NaiEffort.mediumInpaintModelId : model.inpaintModelId;

  int get effectiveSteps => isMediumEffort ? NaiEffort.mediumSteps : steps;

  NaiSampler get effectiveSampler =>
      isMediumEffort ? NaiEffort.mediumSampler : sampler;

  /// 节约档不支持提示词引导重缩放，请求里固定为 0。
  double get effectiveCfgRescale => isMediumEffort ? 0 : cfgRescale;

  String get requestUcPresetId => isMediumEffort ? 'heavy' : _ucPresetId;

  int get requestUcPresetTagHint => isMediumEffort ? 2 : _ucPresetTagHint;

  /// 参与生成的角色列表 (启用且提示词非空)
  List<NaiCharacterPrompt> get enabledCharacterPrompts => characterPrompts
      .where((c) => c.enabled && c.prompt.trim().isNotEmpty)
      .toList();

  /// 是否下发自定义坐标：关闭全局 AI 自动布局且存在启用角色时才为 true。
  /// 官方 AI's Choice (characterAiPosition=true) 下不发任何位置参数，由模型自行安排。
  bool get useCoords =>
      !characterAiPosition && enabledCharacterPrompts.isNotEmpty;

  /// 官方质量预设字符串 ID (params_version 4 用字符串而非旧版布尔开关)
  String get _qualityPresetId {
    if (!qualityToggle) return 'none';
    final hasLight = model.isV5;
    return (qualityPreset == 'Light' && hasLight) ? 'light' : 'standard';
  }

  /// 官方 UC 预设字符串 ID
  String get _ucPresetId => switch (ucPresetKey) {
    'Heavy' => 'heavy',
    'Light' => 'light',
    'Human Focus' => 'humanFocus',
    'Furry Focus' => 'furryFocus',
    _ => 'none',
  };

  /// 官网随请求下发的质量预设数字提示 (0=none 1=standard 3=light)
  int get _qualityTagHint {
    if (!qualityToggle) return 0;
    return (qualityPreset == 'Light' && model.isV5) ? 3 : 1;
  }

  /// 官网随请求下发的 UC 预设数字提示 (0=none 2=heavy 3=light 4=humanFocus 5=furryFocus)
  int get _ucPresetTagHint => switch (ucPresetKey) {
    'Heavy' => 2,
    'Light' => 3,
    'Human Focus' => 4,
    'Furry Focus' => 5,
    _ => 0,
  };

  /// 判定是否符合 Opus 免点数条件 (像素数 <= 1048576 且 步数 <= 28 且 样本数 = 1，
  /// 且无精准参考、且 Vibe 未超 4 张免费槽位也无待服务端编码的原图)。
  bool get isOpusFree {
    if (hasEffectivePreciseReferences) return false;
    final activeVibes = effectiveVibeReferences();
    if (activeVibes.length > 4) return false;
    if (activeVibes.any((v) => v.needsServerEncodingFor(model))) return false;
    return width * height <= 1048576 && effectiveSteps <= 28 && nSamples == 1;
  }

  /// 构建发送给 NovelAI 官方的 JSON 请求体
  /// [streaming] 为 true 时附带 stream=msgpack 参数，请求流式中间帧 (仅 V4+ 模型支持)
  /// [preparedReferenceImages] 为经后台 Isolate 按官网桶尺寸/黑底预处理后的纯 Base64 PNG 列表
  /// [preparedVibeImages] 为 V4/V4.5 编码向量或 V3 448×448 PNG 的 Base64 列表
  /// [preparedImg2ImgImage] 为经后台 Isolate 对齐到 `(width, height)` 后的纯 Base64 PNG
  Map<String, dynamic> toApiPayload({
    bool streaming = false,
    List<String>? preparedReferenceImages,
    List<String>? preparedVibeImages,
    String? preparedImg2ImgImage,
  }) => _buildApiPayload(
    streaming: streaming,
    preparedReferenceImages: preparedReferenceImages,
    preparedVibeImages: preparedVibeImages,
    preparedImg2ImgImage: preparedImg2ImgImage,
  );

  /// 在单次后台 Isolate 中完成源图/蒙版 Base64 编码与整包 JSON 序列化，
  /// 避免单次 Infill 请求串联启动多次 Isolate；小载荷直接在当前线程同步完成。
  Future<String> encodeInfillApiBodyAsync({
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
    bool streaming = false,
    List<String>? preparedReferenceImages,
  }) => _encodeInfillApiBodyAsync(
    sourceBytes: sourceBytes,
    maskBytes: maskBytes,
    requestWidth: requestWidth,
    requestHeight: requestHeight,
    strength: strength,
    noise: noise,
    streaming: streaming,
    preparedReferenceImages: preparedReferenceImages,
  );

  /// 构建发送给 NovelAI 官方的 Inpainting (局部重绘 / Infill) 请求体
  Map<String, dynamic> toInfillApiPayload({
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
  }) => _buildInfillApiPayload(
    sourceBytes: sourceBytes,
    maskBytes: maskBytes,
    requestWidth: requestWidth,
    requestHeight: requestHeight,
    strength: strength,
    noise: noise,
    streaming: streaming,
    preparedReferenceImages: preparedReferenceImages,
    preparedSourceBase64: preparedSourceBase64,
    preparedMaskBase64: preparedMaskBase64,
  );

  NaiGenerationParams copyWith({
    String? prompt,
    String? negativePrompt,
    NaiModel? model,
    NaiEffort? effort,
    int? width,
    int? height,
    int? steps,
    double? scale,
    double? cfgRescale,
    NaiSampler? sampler,
    NoiseSchedule? noiseSchedule,
    int? seed,
    NaiSeedMode? seedMode,
    NaiSeedTiming? seedTiming,
    int? nSamples,
    bool? qualityToggle,
    String? qualityPreset,
    String? ucPresetKey,
    bool? transparentBg,
    String? prefixPrompt,
    String? suffixPrompt,
    bool? applyFixedPrompts,
    bool? stripBannedWords,
    String? bannedWords,
    List<NaiCharacterPrompt>? characterPrompts,
    bool? characterAiPosition,
    List<NaiPreciseReference>? preciseReferences,
    List<NaiVibeReference>? vibeReferences,
    bool? normalizeVibeStrength,
    NaiImg2ImgReference? img2imgReference,
    bool clearImg2ImgReference = false,
  }) {
    return NaiGenerationParams(
      prompt: prompt ?? this.prompt,
      negativePrompt: negativePrompt ?? this.negativePrompt,
      model: model ?? this.model,
      effort: effort ?? this.effort,
      width: width ?? this.width,
      height: height ?? this.height,
      steps: steps ?? this.steps,
      scale: scale ?? this.scale,
      cfgRescale: cfgRescale ?? this.cfgRescale,
      sampler: sampler ?? this.sampler,
      noiseSchedule: noiseSchedule ?? this.noiseSchedule,
      seed: seed ?? this.seed,
      seedMode: seedMode ?? this.seedMode,
      seedTiming: seedTiming ?? this.seedTiming,
      nSamples: nSamples ?? this.nSamples,
      qualityToggle: qualityToggle ?? this.qualityToggle,
      qualityPreset: qualityPreset ?? this.qualityPreset,
      ucPresetKey: ucPresetKey ?? this.ucPresetKey,
      transparentBg: transparentBg ?? this.transparentBg,
      prefixPrompt: prefixPrompt ?? this.prefixPrompt,
      suffixPrompt: suffixPrompt ?? this.suffixPrompt,
      applyFixedPrompts: applyFixedPrompts ?? this.applyFixedPrompts,
      stripBannedWords: stripBannedWords ?? this.stripBannedWords,
      bannedWords: bannedWords ?? this.bannedWords,
      characterPrompts: characterPrompts ?? this.characterPrompts,
      characterAiPosition: characterAiPosition ?? this.characterAiPosition,
      preciseReferences: preciseReferences ?? this.preciseReferences,
      vibeReferences: vibeReferences ?? this.vibeReferences,
      normalizeVibeStrength:
          normalizeVibeStrength ?? this.normalizeVibeStrength,
      img2imgReference: clearImg2ImgReference
          ? null
          : (img2imgReference ?? this.img2imgReference),
    );
  }

  Map<String, dynamic> toJson() => _naiGenerationParamsToJson(this);

  factory NaiGenerationParams.fromJson(Map<String, dynamic> json) =>
      _naiGenerationParamsFromJson(json);

  /// 构造嵌入 PNG Comment 文本块的标准 NovelAI 元数据 Map
  /// (2026-12 对齐官网实测格式: prompt/uc 携带完整生效文本)。
  Map<String, dynamic> toMetadataComment({required int seed}) =>
      _buildMetadataComment(seed: seed);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NaiGenerationParams &&
          prompt == other.prompt &&
          negativePrompt == other.negativePrompt &&
          model == other.model &&
          effort == other.effort &&
          width == other.width &&
          height == other.height &&
          steps == other.steps &&
          scale == other.scale &&
          cfgRescale == other.cfgRescale &&
          sampler == other.sampler &&
          noiseSchedule == other.noiseSchedule &&
          seed == other.seed &&
          seedMode == other.seedMode &&
          seedTiming == other.seedTiming &&
          nSamples == other.nSamples &&
          qualityToggle == other.qualityToggle &&
          qualityPreset == other.qualityPreset &&
          ucPresetKey == other.ucPresetKey &&
          transparentBg == other.transparentBg &&
          prefixPrompt == other.prefixPrompt &&
          suffixPrompt == other.suffixPrompt &&
          applyFixedPrompts == other.applyFixedPrompts &&
          stripBannedWords == other.stripBannedWords &&
          bannedWords == other.bannedWords &&
          listEquals(characterPrompts, other.characterPrompts) &&
          characterAiPosition == other.characterAiPosition &&
          listEquals(preciseReferences, other.preciseReferences) &&
          listEquals(vibeReferences, other.vibeReferences) &&
          normalizeVibeStrength == other.normalizeVibeStrength &&
          img2imgReference == other.img2imgReference;

  @override
  int get hashCode => Object.hashAll([
    prompt,
    negativePrompt,
    model,
    effort,
    width,
    height,
    steps,
    scale,
    cfgRescale,
    sampler,
    noiseSchedule,
    seed,
    seedMode,
    seedTiming,
    nSamples,
    qualityToggle,
    qualityPreset,
    ucPresetKey,
    transparentBg,
    prefixPrompt,
    suffixPrompt,
    applyFixedPrompts,
    stripBannedWords,
    bannedWords,
    Object.hashAll(characterPrompts),
    characterAiPosition,
    Object.hashAll(preciseReferences),
    Object.hashAll(vibeReferences),
    normalizeVibeStrength,
    img2imgReference,
  ]);
}

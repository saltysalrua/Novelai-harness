part of 'nai_generation_params.dart';

Map<String, dynamic> _naiGenerationParamsToJson(NaiGenerationParams params) => {
  'prompt': params.prompt,
  'negativePrompt': params.negativePrompt,
  'model': params.model.id,
  'effort': params.effort.id,
  'width': params.width,
  'height': params.height,
  'steps': params.steps,
  'scale': params.scale,
  'cfgRescale': params.cfgRescale,
  'sampler': params.sampler.id,
  'noiseSchedule': params.noiseSchedule.id,
  'seed': params.seed,
  'seedMode': params.seedMode.id,
  'seedTiming': params.seedTiming.id,
  'nSamples': params.nSamples,
  'qualityToggle': params.qualityToggle,
  'qualityPreset': params.qualityPreset,
  'ucPresetKey': params.ucPresetKey,
  'transparentBg': params.transparentBg,
  'prefixPrompt': params.prefixPrompt,
  'suffixPrompt': params.suffixPrompt,
  'applyFixedPrompts': params.applyFixedPrompts,
  'stripBannedWords': params.stripBannedWords,
  'bannedWords': params.bannedWords,
  'characterPrompts': params.characterPrompts.map((c) => c.toJson()).toList(),
  'characterAiPosition': params.characterAiPosition,
  'normalizeVibeStrength': params.normalizeVibeStrength,
};

NaiGenerationParams _naiGenerationParamsFromJson(Map<String, dynamic> json) {
  double parseDouble(String key, double fallback) {
    final raw = json[key];
    return raw is num ? raw.toDouble() : fallback;
  }

  int parseInt(String key, int fallback) {
    final raw = json[key];
    return raw is num ? raw.toInt() : fallback;
  }

  List<NaiCharacterPrompt> characters = const [];
  if (json['characterPrompts'] is List) {
    characters = (json['characterPrompts'] as List)
        .whereType<Map<String, dynamic>>()
        .map(NaiCharacterPrompt.fromJson)
        .toList();
  }

  return NaiGenerationParams(
    prompt: json['prompt'] as String? ?? '',
    negativePrompt: json['negativePrompt'] as String? ?? '',
    model: json['model'] is String
        ? NaiModel.fromId(json['model'] as String)
        : NaiModel.v5Full,
    effort: NaiEffort.fromId(json['effort'] as String?),
    width: parseInt('width', 832),
    height: parseInt('height', 1216),
    steps: parseInt('steps', 28),
    scale: parseDouble('scale', 5.0),
    cfgRescale: parseDouble('cfgRescale', 0.0),
    sampler: json['sampler'] is String
        ? NaiSampler.fromId(json['sampler'] as String)
        : NaiSampler.kEuler,
    noiseSchedule: json['noiseSchedule'] is String
        ? NoiseSchedule.fromId(json['noiseSchedule'] as String)
        : NoiseSchedule.karras,
    seed: parseInt('seed', -1),
    seedMode: NaiSeedMode.fromId(json['seedMode'] as String?),
    seedTiming: NaiSeedTiming.fromId(json['seedTiming'] as String?),
    nSamples: parseInt('nSamples', 1),
    qualityToggle: json['qualityToggle'] as bool? ?? true,
    qualityPreset: json['qualityPreset'] as String? ?? 'Standard',
    ucPresetKey: json['ucPresetKey'] as String? ?? 'Heavy',
    transparentBg: json['transparentBg'] as bool? ?? false,
    prefixPrompt: json['prefixPrompt'] as String?,
    suffixPrompt: json['suffixPrompt'] as String?,
    applyFixedPrompts: json['applyFixedPrompts'] as bool? ?? true,
    stripBannedWords: json['stripBannedWords'] as bool? ?? false,
    bannedWords: json['bannedWords'] as String? ?? '',
    characterPrompts: characters,
    characterAiPosition: json['characterAiPosition'] as bool? ?? true,
    normalizeVibeStrength: json['normalizeVibeStrength'] as bool? ?? true,
  );
}

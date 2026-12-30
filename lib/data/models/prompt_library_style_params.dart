import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/nai_catalog.dart';
import 'package:novelai_harness/data/models/nai_generation_params.dart';
import 'package:novelai_harness/data/models/nai_prompt_presets.dart';

/// 画风词条附带的可选模型参数与官方预设（空字段表示应用时保持工作台原值）。
@immutable
class PromptLibraryStyleParams {
  /// 官方负面词预设 (Undesired Content: Heavy / Light / Human Focus / Furry Focus / None)
  final String? ucPresetKey;

  /// 官方质量词预设 (Standard / Light / None；None 表示关闭质量词)
  final String? qualityPreset;

  /// 模型
  final NaiModel? model;

  /// V5 Full 算力档位 (仅 V5 Full 生效)
  final NaiEffort? effort;

  /// 采样器
  final NaiSampler? sampler;

  /// 噪声调度
  final NoiseSchedule? noiseSchedule;

  /// 采样步数 (1..50)
  final int? steps;

  /// 提示词引导强度 CFG Scale (1.0..15.0)
  final double? scale;

  /// 提示词引导重缩放 CFG Rescale (0.0..1.0)
  final double? cfgRescale;

  const PromptLibraryStyleParams({
    this.ucPresetKey,
    this.qualityPreset,
    this.model,
    this.effort,
    this.sampler,
    this.noiseSchedule,
    this.steps,
    this.scale,
    this.cfgRescale,
  });

  /// 从当前工作台生成参数提取全套画风模型参数与官方预设。
  factory PromptLibraryStyleParams.fromGenerationParams(
    NaiGenerationParams params,
  ) {
    final normalizedQuality = params.qualityToggle
        ? (NovelAiQualityTagsHelper.getAvailablePresets(
                params.model,
              ).contains(params.qualityPreset)
              ? params.qualityPreset
              : 'Standard')
        : 'None';
    return PromptLibraryStyleParams(
      ucPresetKey: normalizeUcPresetKey(params.ucPresetKey),
      qualityPreset: normalizeQualityPreset(normalizedQuality),
      model: params.model,
      effort: params.model == NaiModel.v5Full ? params.effort : null,
      sampler: params.sampler,
      noiseSchedule: params.noiseSchedule,
      steps: params.steps.clamp(1, 50),
      scale: _roundTo(params.scale.clamp(1.0, 15.0).toDouble(), 1),
      cfgRescale: _roundTo(params.cfgRescale.clamp(0.0, 1.0).toDouble(), 2),
    );
  }

  /// 是否未配置任何参数或预设
  bool get isEmpty =>
      ucPresetKey == null &&
      qualityPreset == null &&
      model == null &&
      effort == null &&
      sampler == null &&
      noiseSchedule == null &&
      steps == null &&
      scale == null &&
      cfgRescale == null;

  bool get isNotEmpty => !isEmpty;

  /// 已配置的字段数
  int get fieldCount =>
      (ucPresetKey != null ? 1 : 0) +
      (qualityPreset != null ? 1 : 0) +
      (model != null ? 1 : 0) +
      (effort != null ? 1 : 0) +
      (sampler != null ? 1 : 0) +
      (noiseSchedule != null ? 1 : 0) +
      (steps != null ? 1 : 0) +
      (scale != null ? 1 : 0) +
      (cfgRescale != null ? 1 : 0);

  /// 规范化无效/越界字段；若全部为空则返回 `null`。
  PromptLibraryStyleParams? normalizedOrNull() {
    final nextModel = model;
    final nextEffort = (nextModel == null || nextModel == NaiModel.v5Full)
        ? effort
        : null;
    final nextUc = normalizeUcPresetKey(ucPresetKey);
    var nextQuality = normalizeQualityPreset(qualityPreset);
    if (nextModel != null &&
        nextQuality != null &&
        !NovelAiQualityTagsHelper.getAvailablePresets(
          nextModel,
        ).contains(nextQuality)) {
      nextQuality = 'Standard';
    }
    final nextSteps = steps?.clamp(1, 50);
    final nextScale = scale != null
        ? _roundTo(scale!.clamp(1.0, 15.0).toDouble(), 1)
        : null;
    final nextCfgRescale = cfgRescale != null
        ? _roundTo(cfgRescale!.clamp(0.0, 1.0).toDouble(), 2)
        : null;

    final normalized = PromptLibraryStyleParams(
      ucPresetKey: nextUc,
      qualityPreset: nextQuality,
      model: nextModel,
      effort: nextEffort,
      sampler: sampler,
      noiseSchedule: noiseSchedule,
      steps: nextSteps,
      scale: nextScale,
      cfgRescale: nextCfgRescale,
    );
    return normalized.isEmpty ? null : normalized;
  }

  /// 将已配置的字段覆盖应用到目标 [NaiGenerationParams]（未配置项保持原值）。
  NaiGenerationParams applyTo(NaiGenerationParams current) {
    if (isEmpty) return current;
    final nextModel = model ?? current.model;
    final nextEffort = (effort != null && nextModel == NaiModel.v5Full)
        ? effort!
        : current.effort;

    String? nextQualityPreset;
    bool? nextQualityToggle;
    if (qualityPreset != null) {
      final available = NovelAiQualityTagsHelper.getAvailablePresets(nextModel);
      final resolved = available.contains(qualityPreset)
          ? qualityPreset!
          : 'Standard';
      nextQualityPreset = resolved;
      nextQualityToggle = resolved != 'None';
    }

    final nextUc = ucPresetKey != null
        ? normalizeUcPresetKey(ucPresetKey)
        : null;

    return current.copyWith(
      model: model,
      effort: nextEffort,
      sampler: sampler,
      noiseSchedule: noiseSchedule,
      steps: steps?.clamp(1, 50),
      scale: scale != null
          ? _roundTo(scale!.clamp(1.0, 15.0).toDouble(), 1)
          : null,
      cfgRescale: cfgRescale != null
          ? _roundTo(cfgRescale!.clamp(0.0, 1.0).toDouble(), 2)
          : null,
      ucPresetKey: nextUc,
      qualityPreset: nextQualityPreset,
      qualityToggle: nextQualityToggle,
    );
  }

  PromptLibraryStyleParams copyWith({
    String? ucPresetKey,
    bool clearUcPresetKey = false,
    String? qualityPreset,
    bool clearQualityPreset = false,
    NaiModel? model,
    bool clearModel = false,
    NaiEffort? effort,
    bool clearEffort = false,
    NaiSampler? sampler,
    bool clearSampler = false,
    NoiseSchedule? noiseSchedule,
    bool clearNoiseSchedule = false,
    int? steps,
    bool clearSteps = false,
    double? scale,
    bool clearScale = false,
    double? cfgRescale,
    bool clearCfgRescale = false,
  }) {
    final nextModel = clearModel ? null : (model ?? this.model);
    final rawEffort = clearEffort ? null : (effort ?? this.effort);
    final nextEffort = (nextModel == null || nextModel == NaiModel.v5Full)
        ? rawEffort
        : null;
    var nextQuality = clearQualityPreset
        ? null
        : (qualityPreset ?? this.qualityPreset);
    if (nextModel != null &&
        nextQuality != null &&
        !NovelAiQualityTagsHelper.getAvailablePresets(
          nextModel,
        ).contains(nextQuality)) {
      nextQuality = 'Standard';
    }
    return PromptLibraryStyleParams(
      ucPresetKey: clearUcPresetKey ? null : (ucPresetKey ?? this.ucPresetKey),
      qualityPreset: nextQuality,
      model: nextModel,
      effort: nextEffort,
      sampler: clearSampler ? null : (sampler ?? this.sampler),
      noiseSchedule: clearNoiseSchedule
          ? null
          : (noiseSchedule ?? this.noiseSchedule),
      steps: clearSteps ? null : (steps ?? this.steps),
      scale: clearScale ? null : (scale ?? this.scale),
      cfgRescale: clearCfgRescale ? null : (cfgRescale ?? this.cfgRescale),
    );
  }

  /// 生成跨层可用的简洁摘要（不依赖 BuildContext）。
  String buildCompactSummary() {
    final parts = <String>[
      if (model != null) model!.label.replaceFirst('NAI-Diffusion-', ''),
      if (effort != null) 'Effort: ${effort!.id}',
      if (ucPresetKey != null) 'UC: $ucPresetKey',
      if (qualityPreset != null) 'Quality: $qualityPreset',
      if (sampler != null) sampler!.label,
      if (noiseSchedule != null) noiseSchedule!.label,
      if (steps != null) '${steps}steps',
      if (scale != null) 'CFG ${scale!.toStringAsFixed(1)}',
      if (cfgRescale != null) 'Rescale ${cfgRescale!.toStringAsFixed(2)}',
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (ucPresetKey != null) 'ucPresetKey': ucPresetKey,
    if (qualityPreset != null) 'qualityPreset': qualityPreset,
    if (model != null) 'model': model!.id,
    if (effort != null) 'effort': effort!.id,
    if (sampler != null) 'sampler': sampler!.id,
    if (noiseSchedule != null) 'noiseSchedule': noiseSchedule!.id,
    if (steps != null) 'steps': steps,
    if (scale != null) 'scale': scale,
    if (cfgRescale != null) 'cfgRescale': cfgRescale,
  };

  /// 从 JSON（同时兼容驼峰与下划线键名）解析；无任何有效字段时返回 `null`。
  static PromptLibraryStyleParams? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);

    final ucRaw =
        json['ucPresetKey'] ?? json['uc_preset_key'] ?? json['uc_preset'];
    final qualityRaw = json['qualityPreset'] ?? json['quality_preset'];
    final modelRaw = json['model'];
    final effortRaw = json['effort'];
    final samplerRaw = json['sampler'];
    final scheduleRaw = json['noiseSchedule'] ?? json['noise_schedule'];

    final steps = readJsonNullableInt(json, 'steps');
    final scale =
        readJsonNullableDouble(json, 'scale') ??
        readJsonNullableDouble(json, 'cfg');
    final cfgRescale =
        readJsonNullableDouble(json, 'cfgRescale') ??
        readJsonNullableDouble(json, 'cfg_rescale');

    final candidate = PromptLibraryStyleParams(
      ucPresetKey: ucRaw is String ? normalizeUcPresetKey(ucRaw) : null,
      qualityPreset: qualityRaw is String
          ? normalizeQualityPreset(qualityRaw)
          : null,
      model: modelRaw is String ? parseModelOrNull(modelRaw) : null,
      effort: effortRaw is String ? parseEffortOrNull(effortRaw) : null,
      sampler: samplerRaw is String ? parseSamplerOrNull(samplerRaw) : null,
      noiseSchedule: scheduleRaw is String
          ? parseNoiseScheduleOrNull(scheduleRaw)
          : null,
      steps: steps,
      scale: scale,
      cfgRescale: cfgRescale,
    );
    return candidate.normalizedOrNull();
  }

  static String? normalizeUcPresetKey(String? raw) {
    if (raw == null) return null;
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty) return null;
    return switch (norm) {
      'heavy' => 'Heavy',
      'light' => 'Light',
      'human' || 'human focus' || 'human_focus' => 'Human Focus',
      'furry' || 'furry focus' || 'furry_focus' => 'Furry Focus',
      'none' || 'off' => 'None',
      _ => null,
    };
  }

  static String? normalizeQualityPreset(String? raw) {
    if (raw == null) return null;
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty) return null;
    return switch (norm) {
      'standard' => 'Standard',
      'light' => 'Light',
      'none' || 'off' => 'None',
      _ => null,
    };
  }

  static NaiModel? parseModelOrNull(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final normalized = trimmed
        .toLowerCase()
        .replaceAll('.', '-')
        .replaceAll('_', '-');
    for (final m in NaiModel.values) {
      if (m.id == trimmed ||
          m.id == normalized ||
          m.name.toLowerCase() == trimmed.toLowerCase() ||
          m.label.toLowerCase() == trimmed.toLowerCase() ||
          m.label.toLowerCase().replaceAll('.', '-') == normalized) {
        return m;
      }
    }
    return null;
  }

  static NaiEffort? parseEffortOrNull(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final e in NaiEffort.values) {
      if (e.id == norm || e.name == norm) return e;
    }
    return null;
  }

  static NaiSampler? parseSamplerOrNull(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final s in NaiSampler.values) {
      if (s.id == norm ||
          s.name.toLowerCase() == norm ||
          s.label.toLowerCase() == norm) {
        return s;
      }
    }
    return null;
  }

  static NoiseSchedule? parseNoiseScheduleOrNull(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final n in NoiseSchedule.values) {
      if (n.id == norm ||
          n.name.toLowerCase() == norm ||
          n.label.toLowerCase() == norm) {
        return n;
      }
    }
    return null;
  }

  static double _roundTo(double value, int fractionDigits) {
    final factor = fractionDigits == 1 ? 10.0 : 100.0;
    return (value * factor).round() / factor;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PromptLibraryStyleParams &&
        other.ucPresetKey == ucPresetKey &&
        other.qualityPreset == qualityPreset &&
        other.model == model &&
        other.effort == effort &&
        other.sampler == sampler &&
        other.noiseSchedule == noiseSchedule &&
        other.steps == steps &&
        other.scale == scale &&
        other.cfgRescale == cfgRescale;
  }

  @override
  int get hashCode => Object.hash(
    ucPresetKey,
    qualityPreset,
    model,
    effort,
    sampler,
    noiseSchedule,
    steps,
    scale,
    cfgRescale,
  );

  @override
  String toString() => 'PromptLibraryStyleParams(${buildCompactSummary()})';
}

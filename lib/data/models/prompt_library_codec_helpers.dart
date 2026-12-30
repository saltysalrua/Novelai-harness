import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/nai_precise_reference.dart';
import 'package:novelai_harness/data/models/nai_vibe_reference.dart';
import 'package:novelai_harness/data/models/prompt_library_style_params.dart';

/// Shared stateless JSON parsing and serialization helpers for fields mirrored
/// between local Prompt Library models (`prompt_library_models.dart`) and cloud
/// sync records (`prompt_library_sync_models.dart`).
class PromptLibraryCodecHelpers {
  PromptLibraryCodecHelpers._();

  static bool isCharacterCategory(String category) {
    final c = category.trim().toLowerCase();
    return c == '角色' || c == 'character';
  }

  static bool isStyleCategory(String category) {
    final c = category.trim().toLowerCase();
    return c == '风格' || c == '画风' || c == 'style';
  }

  static bool supportsNegativePrompt(String category) =>
      isCharacterCategory(category) || isStyleCategory(category);

  static NaiVibeSourceType parseVibeSourceType(String? raw) {
    return switch (raw?.trim()) {
      'naiv4vibe' => NaiVibeSourceType.naiv4vibe,
      'naiv4vibebundle' => NaiVibeSourceType.naiv4vibebundle,
      'pngEmbedded' => NaiVibeSourceType.pngEmbedded,
      _ => NaiVibeSourceType.rawImage,
    };
  }

  static ({
    String id,
    String? fileName,
    NaiPreciseRefType type,
    bool preferSameOutfit,
    double strength,
    double fidelity,
    double informationExtracted,
    bool enabled,
  })
  parsePreciseRefSharedFields(
    Map<String, dynamic> json, {
    required String fallbackId,
  }) {
    final type = NaiPreciseRefType.fromId(json['type'] as String?);
    final rawId = (json['id'] as String?)?.trim();
    return (
      id: rawId != null && rawId.isNotEmpty ? rawId : fallbackId,
      fileName: (json['fileName'] as String?)?.trim(),
      type: type,
      preferSameOutfit: json['preferSameOutfit'] is bool
          ? json['preferSameOutfit'] as bool
          : type == NaiPreciseRefType.characterAndStyle,
      strength: readJsonDouble(json, 'strength', 1.0),
      fidelity: readJsonDouble(json, 'fidelity', 1.0),
      informationExtracted: readJsonDouble(json, 'informationExtracted', 1.0),
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  static Map<String, dynamic> buildPreciseRefSharedJson({
    required String id,
    required String? fileName,
    required NaiPreciseRefType type,
    required bool preferSameOutfit,
    required double strength,
    required double fidelity,
    required double informationExtracted,
    required bool enabled,
  }) => <String, dynamic>{
    'id': id,
    if (fileName != null && fileName.trim().isNotEmpty) 'fileName': fileName,
    'type': type.id,
    'preferSameOutfit': preferSameOutfit,
    'strength': strength,
    'fidelity': fidelity,
    'informationExtracted': informationExtracted,
    'enabled': enabled,
  };

  static Map<String, String> parseVibeEncodingsByModel(Object? raw) {
    final encodings = <String, String>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = e.key.toString().trim();
        final v = e.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          encodings[k] = v;
        }
      }
    }
    return encodings;
  }

  static Map<String, double> parseVibeInfoExtractedByModel(Object? raw) {
    final infoMap = <String, double>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = e.key.toString().trim();
        final v = e.value;
        if (k.isNotEmpty && v is num) {
          infoMap[k] = v.toDouble();
        }
      }
    }
    return infoMap;
  }

  static ({
    String id,
    String displayName,
    NaiVibeSourceType sourceType,
    Map<String, String> encodingsByModel,
    Map<String, double> encodedInfoExtractedByModel,
    double strength,
    double informationExtracted,
    bool enabled,
  })
  parseVibeRefSharedFields(
    Map<String, dynamic> json, {
    required String fallbackId,
  }) {
    final rawId = (json['id'] as String?)?.trim();
    final rawDisplayName = (json['displayName'] as String?)?.trim();
    return (
      id: rawId != null && rawId.isNotEmpty ? rawId : fallbackId,
      displayName: rawDisplayName != null && rawDisplayName.isNotEmpty
          ? rawDisplayName
          : 'Vibe',
      sourceType: parseVibeSourceType(json['sourceType'] as String?),
      encodingsByModel: parseVibeEncodingsByModel(json['encodingsByModel']),
      encodedInfoExtractedByModel: parseVibeInfoExtractedByModel(
        json['encodedInfoExtractedByModel'],
      ),
      strength: readJsonDouble(
        json,
        'strength',
        NaiVibeReference.defaultStrength,
      ),
      informationExtracted: readJsonDouble(
        json,
        'informationExtracted',
        NaiVibeReference.defaultInfoExtracted,
      ).clamp(0.01, 1.0).toDouble(),
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  static Map<String, dynamic> buildVibeRefSharedJson({
    required String id,
    required String displayName,
    required NaiVibeSourceType sourceType,
    required Map<String, String> encodingsByModel,
    required Map<String, double> encodedInfoExtractedByModel,
    required double strength,
    required double informationExtracted,
    required bool enabled,
  }) => <String, dynamic>{
    'id': id,
    'displayName': displayName,
    'sourceType': sourceType.name,
    if (encodingsByModel.isNotEmpty) 'encodingsByModel': encodingsByModel,
    if (encodedInfoExtractedByModel.isNotEmpty)
      'encodedInfoExtractedByModel': encodedInfoExtractedByModel,
    'strength': strength,
    'informationExtracted': informationExtracted,
    'enabled': enabled,
  };

  static List<T> parseJsonObjectList<T>(
    Object? raw,
    T? Function(Map<String, dynamic> item) parse,
  ) {
    final result = <T>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          final parsed = parse(item);
          if (parsed != null) result.add(parsed);
        }
      }
    }
    return result;
  }

  static List<String> parseLinkedEntryIds(Object? raw) {
    final result = <String>[];
    if (raw is List) {
      final seen = <String>{};
      for (final item in raw) {
        final v = item.toString().trim();
        if (v.isNotEmpty && seen.add(v)) result.add(v);
      }
    }
    return result;
  }

  static List<String> parseTags(Object? raw) {
    if (raw is List<dynamic>) {
      return raw.map((e) => e.toString()).toList();
    }
    return const [];
  }

  static ({
    String id,
    String title,
    String category,
    String series,
    String prompt,
    String negativePrompt,
    String prefixPrompt,
    String suffixPrompt,
    PromptLibraryStyleParams? styleParams,
    List<String> linkedEntryIds,
    bool isFavorite,
    bool isBuiltin,
    List<String> tags,
  })
  parseEntrySharedFields(
    Map<String, dynamic> json, {
    required String defaultTitle,
    required String defaultCategory,
  }) {
    final cat = json['category'] as String? ?? defaultCategory;
    final allowNeg = supportsNegativePrompt(cat);
    final allowStyle = isStyleCategory(cat);
    return (
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? defaultTitle,
      category: cat,
      series: (json['series'] as String?)?.trim() ?? '',
      prompt: json['prompt'] as String? ?? '',
      negativePrompt: allowNeg ? (json['negativePrompt'] as String? ?? '') : '',
      prefixPrompt: allowStyle ? (json['prefixPrompt'] as String? ?? '') : '',
      suffixPrompt: allowStyle ? (json['suffixPrompt'] as String? ?? '') : '',
      styleParams: allowStyle
          ? PromptLibraryStyleParams.fromJson(json['styleParams'])
          : null,
      linkedEntryIds: parseLinkedEntryIds(json['linkedEntryIds']),
      isFavorite: json['isFavorite'] as bool? ?? false,
      isBuiltin: json['isBuiltin'] as bool? ?? false,
      tags: parseTags(json['tags']),
    );
  }

  static Map<String, dynamic> buildEntrySharedJson({
    required String id,
    required String title,
    required String category,
    required String series,
    required String prompt,
    required String negativePrompt,
    required String prefixPrompt,
    required String suffixPrompt,
    PromptLibraryStyleParams? styleParams,
    required List<Map<String, dynamic>> characterPromptsJson,
    required List<String> linkedEntryIds,
    required bool isFavorite,
    required bool isBuiltin,
    required List<String> tags,
  }) {
    final trimmedSeries = series.trim();
    final allowNeg = supportsNegativePrompt(category);
    final allowStyle = isStyleCategory(category);
    final normalizedStyleParams = allowStyle
        ? styleParams?.normalizedOrNull()
        : null;
    return <String, dynamic>{
      'id': id,
      'title': title,
      'category': category,
      if (trimmedSeries.isNotEmpty) 'series': trimmedSeries,
      'prompt': prompt,
      'negativePrompt': allowNeg ? negativePrompt : '',
      if (allowStyle && prefixPrompt.isNotEmpty) 'prefixPrompt': prefixPrompt,
      if (allowStyle && suffixPrompt.isNotEmpty) 'suffixPrompt': suffixPrompt,
      if (normalizedStyleParams != null)
        'styleParams': normalizedStyleParams.toJson(),
      if (characterPromptsJson.isNotEmpty)
        'characterPrompts': characterPromptsJson,
      if (linkedEntryIds.isNotEmpty) 'linkedEntryIds': linkedEntryIds,
      'isFavorite': isFavorite,
      'isBuiltin': isBuiltin,
      'tags': tags,
    };
  }
}

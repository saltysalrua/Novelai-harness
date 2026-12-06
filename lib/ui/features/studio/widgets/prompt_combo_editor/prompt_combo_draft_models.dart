part of '../prompt_combo_edit_dialog.dart';

class _DraftPreciseRef {
  final String id;
  final String? savedPath;
  final Uint8List? pendingBytes;
  final String? fileName;
  final NaiPreciseRefType type;
  final bool preferSameOutfit;
  final double strength;
  final double fidelity;
  final double informationExtracted;
  final bool enabled;

  const _DraftPreciseRef({
    required this.id,
    this.savedPath,
    this.pendingBytes,
    this.fileName,
    this.type = NaiPreciseRefType.characterAndStyle,
    this.preferSameOutfit = true,
    this.strength = 1.0,
    this.fidelity = 1.0,
    this.informationExtracted = 1.0,
    this.enabled = true,
  });

  factory _DraftPreciseRef.fromSaved(PromptLibraryPreciseRef ref) =>
      _DraftPreciseRef(
        id: ref.id,
        savedPath: ref.imagePath,
        fileName: ref.fileName,
        type: ref.type,
        preferSameOutfit: ref.preferSameOutfit,
        strength: ref.strength,
        fidelity: ref.fidelity,
        informationExtracted: ref.informationExtracted,
        enabled: ref.enabled,
      );

  _DraftPreciseRef copyWith({
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
  }) {
    final nextType = type ?? this.type;
    final nextPreferSameOutfit =
        preferSameOutfit ??
        (type != null && type != this.type
            ? type == NaiPreciseRefType.characterAndStyle
            : this.preferSameOutfit);
    return _DraftPreciseRef(
      id: id,
      savedPath: savedPath,
      pendingBytes: pendingBytes,
      fileName: fileName,
      type: nextType,
      preferSameOutfit: nextPreferSameOutfit,
      strength: strength ?? this.strength,
      fidelity: fidelity ?? this.fidelity,
      informationExtracted: informationExtracted,
      enabled: enabled,
    );
  }
}

class _DraftVibeRef {
  final String id;
  final String displayName;
  final NaiVibeSourceType sourceType;
  final String? savedRawPath;
  final Uint8List? pendingRawBytes;
  final String? savedThumbPath;
  final Uint8List? pendingThumbBytes;
  final Map<String, String> encodingsByModel;
  final Map<String, double> encodedInfoExtractedByModel;
  final double strength;
  final double informationExtracted;
  final bool enabled;

  const _DraftVibeRef({
    required this.id,
    required this.displayName,
    this.sourceType = NaiVibeSourceType.rawImage,
    this.savedRawPath,
    this.pendingRawBytes,
    this.savedThumbPath,
    this.pendingThumbBytes,
    this.encodingsByModel = const {},
    this.encodedInfoExtractedByModel = const {},
    this.strength = NaiVibeReference.defaultStrength,
    this.informationExtracted = NaiVibeReference.defaultInfoExtracted,
    this.enabled = true,
  });

  factory _DraftVibeRef.fromSaved(PromptLibraryVibeRef vibe) => _DraftVibeRef(
    id: vibe.id,
    displayName: vibe.displayName,
    sourceType: vibe.sourceType,
    savedRawPath: vibe.rawImagePath,
    savedThumbPath: vibe.thumbnailPath,
    encodingsByModel: Map<String, String>.from(vibe.encodingsByModel),
    encodedInfoExtractedByModel: Map<String, double>.from(
      vibe.encodedInfoExtractedByModel,
    ),
    strength: vibe.strength,
    informationExtracted: vibe.informationExtracted,
    enabled: vibe.enabled,
  );

  Uint8List? get displayBytes =>
      (pendingThumbBytes != null && pendingThumbBytes!.isNotEmpty)
      ? pendingThumbBytes
      : ((pendingRawBytes != null && pendingRawBytes!.isNotEmpty)
            ? pendingRawBytes
            : null);

  String? get displayPath =>
      (savedThumbPath != null && savedThumbPath!.trim().isNotEmpty)
      ? savedThumbPath
      : ((savedRawPath != null && savedRawPath!.trim().isNotEmpty)
            ? savedRawPath
            : null);

  _DraftVibeRef copyWith({double? strength, double? informationExtracted}) =>
      _DraftVibeRef(
        id: id,
        displayName: displayName,
        sourceType: sourceType,
        savedRawPath: savedRawPath,
        pendingRawBytes: pendingRawBytes,
        savedThumbPath: savedThumbPath,
        pendingThumbBytes: pendingThumbBytes,
        encodingsByModel: encodingsByModel,
        encodedInfoExtractedByModel: encodedInfoExtractedByModel,
        strength: strength ?? this.strength,
        informationExtracted: informationExtracted ?? this.informationExtracted,
        enabled: enabled,
      );
}

class _DraftComboCharacter {
  final TextEditingController nameController;
  final TextEditingController promptController;
  final TextEditingController negativeController;

  _DraftComboCharacter({
    String name = '',
    String prompt = '',
    String negativePrompt = '',
  }) : nameController = TextEditingController(text: name),
       promptController = TextEditingController(text: prompt),
       negativeController = TextEditingController(text: negativePrompt);

  void dispose() {
    nameController.dispose();
    promptController.dispose();
    negativeController.dispose();
  }
}

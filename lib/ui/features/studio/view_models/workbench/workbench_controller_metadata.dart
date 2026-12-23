part of 'workbench_controller.dart';

extension WorkbenchControllerMetadata on WorkbenchController {
  T? _tryParseMetadataEnum<T>(
    String? raw,
    T Function(String) parser,
    String fieldName,
  ) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return parser(raw);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkbenchController',
        operation: 'parseMetadata.$fieldName',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  List<NaiCharacterPrompt>? _buildCharacterPromptsFromMetadata(
    ImageMetadataResult metadata,
  ) {
    if (metadata.characterPrompts.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (var i = 0; i < metadata.characterPrompts.length; i++)
        NaiCharacterPrompt(
          id: 'char_${now}_$i',
          name: _host.l10n.vmCharacterDefaultName(i + 1),
          prompt: metadata.characterPrompts[i],
          negativePrompt: i < metadata.characterNegativePrompts.length
              ? metadata.characterNegativePrompts[i]
              : '',
        ),
    ];
  }

  /// 仅应用选中的有效元数据；省略选项时保持原有全部回填行为。
  void applyMetadataToWorkbench(
    ImageMetadataResult metadata, {
    Set<MetadataImportField>? fields,
  }) {
    final selected = metadata.importableFields;
    if (fields != null) selected.retainAll(fields);
    if (selected.isEmpty) return;
    bool includes(MetadataImportField field) => selected.contains(field);

    final resolvedModel = _tryParseMetadataEnum(
      metadata.model,
      NaiModel.fromId,
      'model',
    );
    final resolvedSampler = _tryParseMetadataEnum(
      metadata.sampler,
      NaiSampler.fromId,
      'sampler',
    );
    final resolvedSchedule = _tryParseMetadataEnum(
      metadata.noiseSchedule,
      NoiseSchedule.fromId,
      'noiseSchedule',
    );
    final charPrompts = _buildCharacterPromptsFromMetadata(metadata);

    final newParams = _params.copyWith(
      prompt: includes(MetadataImportField.prompt) ? metadata.prompt : null,
      negativePrompt: includes(MetadataImportField.negativePrompt)
          ? metadata.negativePrompt
          : null,
      model: includes(MetadataImportField.model) ? resolvedModel : null,
      effort:
          includes(MetadataImportField.model) &&
              metadata.model != null &&
              metadata.model!.isNotEmpty
          ? NaiEffort.fromModelId(metadata.model!)
          : null,
      sampler: includes(MetadataImportField.sampler) ? resolvedSampler : null,
      noiseSchedule: includes(MetadataImportField.noiseSchedule)
          ? resolvedSchedule
          : null,
      width:
          includes(MetadataImportField.resolution) && (metadata.width ?? 0) > 0
          ? metadata.width
          : null,
      height:
          includes(MetadataImportField.resolution) && (metadata.height ?? 0) > 0
          ? metadata.height
          : null,
      steps: includes(MetadataImportField.steps) ? metadata.steps : null,
      scale: includes(MetadataImportField.scale) ? metadata.scale : null,
      cfgRescale: includes(MetadataImportField.cfgRescale)
          ? metadata.cfgRescale
          : null,
      seed: includes(MetadataImportField.seed) ? metadata.seed : null,
      qualityToggle: includes(MetadataImportField.quality)
          ? metadata.qualityToggle
          : null,
      qualityPreset: includes(MetadataImportField.quality)
          ? metadata.qualityPreset
          : null,
      ucPresetKey: includes(MetadataImportField.ucPreset)
          ? metadata.ucPreset
          : null,
      transparentBg: includes(MetadataImportField.transparentBackground)
          ? metadata.transparentBackground
          : null,
      characterPrompts: includes(MetadataImportField.characters)
          ? charPrompts
          : null,
      // 元数据导入角色不含手动坐标时，默认恢复 AI 自动布局，避免沿用旧的自定义定位状态
      characterAiPosition: includes(MetadataImportField.characters)
          ? true
          : null,
    );

    _host.setStatusMessage(_host.l10n.vmMetadataApplied);
    updateParams(newParams);
    _host.requestGlobalNotify();
  }
}

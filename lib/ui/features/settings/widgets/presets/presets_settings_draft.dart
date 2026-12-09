part of '../presets_settings_tab.dart';

/// Presets 页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class PresetsSettingsDraft {
  PresetsSettingsDraft(AppConfig config, {this.onChanged}) {
    presets = (config.presets.isNotEmpty ? config.presets : BuiltinPresets.all)
        .map((p) => p.copyWith())
        .toList();
    activePresetId = config.activePresetId;
    if (!presets.any((p) => p.id == activePresetId)) {
      activePresetId = presets.first.id;
    }
    selectedPresetId = activePresetId;

    final current = currentPreset;
    nameController = TextEditingController(text: current.name);
    descController = TextEditingController(text: current.description);
    promptController = TextEditingController(text: current.systemPrompt);
    nameController.addListener(_handleFormFieldChanged);
    descController.addListener(_handleFormFieldChanged);
    promptController.addListener(_handleFormFieldChanged);
  }

  final VoidCallback? onChanged;

  void notifyChanged() => onChanged?.call();

  void _handleFormFieldChanged() {
    if (_loadingForm) return;
    notifyChanged();
  }

  late final List<AgentPreset> presets;
  late String selectedPresetId;
  late String activePresetId;
  bool _loadingForm = false;

  late final TextEditingController nameController;
  late final TextEditingController descController;
  late final TextEditingController promptController;

  AgentPreset get currentPreset => presets.firstWhere(
    (p) => p.id == selectedPresetId,
    orElse: () => presets.first,
  );

  /// 生成包含当前表单未提交编辑的只读预设列表快照（用于脏检查，不修改草稿）。
  List<AgentPreset> snapshotPresets([String? fallbackName]) {
    if (_loadingForm || currentPreset.isBuiltin) {
      return List<AgentPreset>.unmodifiable(presets);
    }
    return presets
        .map((p) {
          if (p.id != selectedPresetId) return p;
          return p.copyWith(
            name: nameController.text.trim().isEmpty
                ? (fallbackName ?? '自定义预设')
                : nameController.text,
            description: descController.text,
            systemPrompt: promptController.text,
          );
        })
        .toList(growable: false);
  }

  /// 将表单内容写回当前编辑的预设条目
  void syncFromForm([String? fallbackName]) {
    if (_loadingForm || currentPreset.isBuiltin) return;
    final idx = presets.indexWhere((p) => p.id == selectedPresetId);
    if (idx >= 0) {
      presets[idx] = presets[idx].copyWith(
        name: nameController.text.trim().isEmpty
            ? (fallbackName ?? '自定义预设')
            : nameController.text,
        description: descController.text,
        systemPrompt: promptController.text,
      );
    }
  }

  /// 载入指定预设到表单
  void loadPresetToForm(AgentPreset preset) {
    _loadingForm = true;
    try {
      selectedPresetId = preset.id;
      nameController.text = preset.name;
      descController.text = preset.description;
      promptController.text = preset.systemPrompt;
    } finally {
      _loadingForm = false;
    }
  }

  void appendImportedPresets(
    List<AgentPreset> imported, [
    String? fallbackName,
  ]) {
    if (imported.isEmpty) return;
    syncFromForm(fallbackName);
    presets.addAll(imported);
    loadPresetToForm(imported.first);
    notifyChanged();
  }

  /// 切换当前编辑的预设，切换前自动同步表单
  void switchPreset(String newPresetId, [String? fallbackName]) {
    if (newPresetId == selectedPresetId) return;
    syncFromForm(fallbackName);
    loadPresetToForm(
      presets.firstWhere(
        (p) => p.id == newPresetId,
        orElse: () => presets.first,
      ),
    );
  }

  /// 设为启动时生效的默认预设
  void setActivePreset(String presetId) {
    if (activePresetId == presetId) return;
    activePresetId = presetId;
    notifyChanged();
  }

  /// 新建预设并载入表单
  void addNewPreset(
    List<String> allToolNames, {
    String? defaultName,
    String? defaultDescription,
    String? defaultPrompt,
    String? fallbackName,
  }) {
    syncFromForm(fallbackName);
    final newPreset = AgentPreset(
      id: 'preset_${DateTime.now().millisecondsSinceEpoch}',
      name: defaultName ?? '新预设 ${presets.length + 1}',
      description: defaultDescription ?? '自定义 Agent 预设描述',
      systemPrompt: defaultPrompt ?? '你是由 NovelAI Harness 驱动的绘画创作助手。',
      enabledSkillIds: const ['v5-architect'],
      enabledToolNames: allToolNames,
      allowedModifiableParams: PresetParamKeys.all,
      isBuiltin: false,
    );
    presets.add(newPreset);
    loadPresetToForm(newPreset);
    notifyChanged();
  }

  /// 复制预设并载入表单
  void duplicatePreset(
    AgentPreset preset, {
    String? duplicateName,
    String? fallbackName,
  }) {
    syncFromForm(fallbackName);
    final clone = preset.copyWith(
      id: 'preset_${DateTime.now().millisecondsSinceEpoch}',
      name: duplicateName ?? '${preset.name} (副本)',
      isBuiltin: false,
    );
    presets.add(clone);
    loadPresetToForm(clone);
    notifyChanged();
  }

  /// 删除指定预设 (至少保留一个)
  void deletePreset(String presetId, [String? fallbackName]) {
    if (presets.length <= 1) return;
    syncFromForm(fallbackName);
    presets.removeWhere((p) => p.id == presetId);
    if (selectedPresetId == presetId) {
      selectedPresetId = presets.first.id;
      loadPresetToForm(presets.first);
    }
    if (activePresetId == presetId) {
      activePresetId = presets.first.id;
    }
    notifyChanged();
  }

  /// 开关预设内的技能
  void toggleSkill(String skillId, bool enable, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _toggleListField(
      enabled: enable,
      read: (p) => p.enabledSkillIds,
      write: (p, v) => p.copyWith(enabledSkillIds: v),
      value: skillId,
    );
  }

  /// 开关预设内的常驻前缀技能 (必须已启用)
  void togglePinnedSkill(String skillId, bool pin, [String? fallbackName]) {
    syncFromForm(fallbackName);
    final idx = presets.indexWhere((p) => p.id == selectedPresetId);
    if (idx < 0 || presets[idx].isBuiltin) return;
    if (pin && !presets[idx].enabledSkillIds.contains(skillId)) return;
    _toggleListField(
      enabled: pin,
      read: (p) => p.pinnedSkillIds,
      write: (p, v) => p.copyWith(pinnedSkillIds: v),
      value: skillId,
    );
  }

  /// 批量设置预设内的技能
  void setAllSkills(List<String> skillIds, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _replaceListField(
      write: (p, v) => p.copyWith(enabledSkillIds: v),
      values: skillIds,
    );
  }

  /// 开关预设内的工具
  void toggleTool(String toolName, bool enable, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _toggleListField(
      enabled: enable,
      read: (p) => p.enabledToolNames,
      write: (p, v) => p.copyWith(enabledToolNames: v),
      value: toolName,
    );
  }

  /// 批量设置预设内的工具
  void setAllTools(List<String> toolNames, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _replaceListField(
      write: (p, v) => p.copyWith(enabledToolNames: v),
      values: toolNames,
    );
  }

  /// 开关预设内允许修改的生图参数
  void toggleParam(String paramKey, bool enable, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _toggleListField(
      enabled: enable,
      read: (p) => p.allowedModifiableParams,
      write: (p, v) => p.copyWith(allowedModifiableParams: v),
      value: paramKey,
    );
  }

  /// 批量设置预设内允许修改的生图参数
  void setAllParams(List<String> paramKeys, [String? fallbackName]) {
    syncFromForm(fallbackName);
    _replaceListField(
      write: (p, v) => p.copyWith(allowedModifiableParams: v),
      values: paramKeys,
    );
  }

  /// 开关预设是否允许通过 CodeMode 调用已连接的 MCP 工具
  void setAllowMcpTools(bool allow, [String? fallbackName]) {
    syncFromForm(fallbackName);
    final idx = presets.indexWhere((p) => p.id == selectedPresetId);
    if (idx < 0 || presets[idx].isBuiltin) return;
    presets[idx] = presets[idx].copyWith(allowMcpTools: allow);
    notifyChanged();
  }

  void _replaceListField({
    required AgentPreset Function(AgentPreset, List<String>) write,
    required List<String> values,
  }) {
    final idx = presets.indexWhere((p) => p.id == selectedPresetId);
    if (idx < 0 || presets[idx].isBuiltin) return;
    presets[idx] = write(presets[idx], List<String>.of(values));
    notifyChanged();
  }

  void _toggleListField({
    required bool enabled,
    required List<String> Function(AgentPreset) read,
    required AgentPreset Function(AgentPreset, List<String>) write,
    required String value,
  }) {
    final idx = presets.indexWhere((p) => p.id == selectedPresetId);
    if (idx < 0) return;
    final current = presets[idx];
    final list = read(current).toList();
    if (enabled) {
      if (!list.contains(value)) list.add(value);
    } else {
      list.remove(value);
    }
    presets[idx] = write(current, list);
    notifyChanged();
  }

  void replaceSkillReferences(String oldId, String? newId) {
    syncFromForm();
    for (var index = 0; index < presets.length; index++) {
      final ids = presets[index].enabledSkillIds
          .map((id) => id == oldId ? newId : id)
          .whereType<String>()
          .toSet()
          .toList();
      final pinnedIds = presets[index].pinnedSkillIds
          .map((id) => id == oldId ? newId : id)
          .whereType<String>()
          .toSet()
          .toList();
      presets[index] = presets[index].copyWith(
        enabledSkillIds: ids,
        pinnedSkillIds: pinnedIds,
      );
    }
    notifyChanged();
  }

  void dispose() {
    nameController.removeListener(_handleFormFieldChanged);
    descController.removeListener(_handleFormFieldChanged);
    promptController.removeListener(_handleFormFieldChanged);
    nameController.dispose();
    descController.dispose();
    promptController.dispose();
  }
}

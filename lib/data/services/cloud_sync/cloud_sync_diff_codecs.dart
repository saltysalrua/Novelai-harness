part of '../cloud_sync_codecs.dart';

/// 云同步字段级人类可读 Diff 构造器
abstract final class _CloudSyncDiffCodecs {
  // ------------------------- 6. 人类可读字段级 Diff 构造器 -------------------------

  static String _clipText(String? raw, {int maxChars = 140}) {
    if (raw == null) return '(无)';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '(空)';
    final singleLine = trimmed.replaceAll(RegExp(r'\s+'), ' ');
    if (singleLine.length <= maxChars) return singleLine;
    return '${singleLine.substring(0, maxChars)}… (${trimmed.length} 字)';
  }

  static String _formatListSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(空)';
    final items = raw.map((e) => e.toString()).toList(growable: false);
    if (items.length <= 5) return items.join(', ');
    return '${items.take(5).join(', ')} … 共 ${items.length} 项';
  }

  static String _formatModelsSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(0 个模型)';
    final names = <String>[];
    for (final item in raw) {
      if (item is Map) {
        final id = (item['id'] as String?)?.trim() ?? '';
        if (id.isNotEmpty) names.add(id);
      }
    }
    if (names.isEmpty) return '${raw.length} 个模型';
    if (names.length <= 4) return '${names.length} 个 (${names.join(', ')})';
    return '${names.length} 个 (${names.take(4).join(', ')} …)';
  }

  static void _appendFieldDiff(
    List<CloudSyncFieldDiff> diffs, {
    required String label,
    required bool hasLocal,
    required bool hasRemote,
    required Object? localValue,
    required Object? remoteValue,
    String Function(Object?)? fmt,
  }) {
    if (CloudSyncCodecs.stableJsonDigest(localValue) ==
        CloudSyncCodecs.stableJsonDigest(remoteValue)) {
      return;
    }
    String format(Object? value) =>
        fmt != null ? fmt(value) : _clipText(value?.toString());
    diffs.add(
      CloudSyncFieldDiff(
        field: label,
        localValue: hasLocal ? format(localValue) : null,
        remoteValue: hasRemote ? format(remoteValue) : null,
      ),
    );
  }

  static void _appendMapFieldDiff(
    List<CloudSyncFieldDiff> diffs,
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
    String label,
    String key, [
    String Function(Object?)? fmt,
  ]) {
    _appendFieldDiff(
      diffs,
      label: label,
      hasLocal: local != null,
      hasRemote: remote != null,
      localValue: local?[key],
      remoteValue: remote?[key],
      fmt: fmt,
    );
  }

  static List<CloudSyncFieldDiff> diffLlmProvider(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) =>
        _appendMapFieldDiff(diffs, local, remote, label, key, fmt);

    cmp('名称', 'name');
    cmp('接口地址', 'baseUrl');
    cmp('协议', 'protocol');
    cmp('当前模型', 'activeModelId');
    cmp('模型列表', 'models', _formatModelsSummary);
    cmp('思考格式', 'thinkingParamFormat');
    cmp('提示词工具调用', 'promptToolUse');
    cmp('流式输出', 'streaming');
    cmp('默认缓存策略', 'defaultCacheConfig', (v) => _clipText(jsonEncode(v)));
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffHttpMcp(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) =>
        _appendMapFieldDiff(diffs, local, remote, label, key, fmt);

    cmp('名称', 'name');
    cmp('地址', 'url');
    cmp('启用状态', 'enabled');
    cmp('请求头', 'headers', (v) => _clipText(jsonEncode(v)));
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffAgentPreset(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) =>
        _appendMapFieldDiff(diffs, local, remote, label, key, fmt);

    cmp('预设名称', 'name');
    cmp('简介', 'description');
    cmp(
      '系统提示词',
      'systemPrompt',
      (v) => _clipText(v?.toString(), maxChars: 180),
    );
    cmp('可用技能', 'enabledSkillIds', _formatListSummary);
    cmp('常驻技能', 'pinnedSkillIds', _formatListSummary);
    cmp('开放工具', 'enabledToolNames', _formatListSummary);
    cmp('可改参数', 'allowedModifiableParams', _formatListSummary);
    cmp('允许 MCP 工具', 'allowMcpTools');
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffCustomTool(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    String fmt(Object? v) => _clipText(v is String ? v : jsonEncode(v));
    for (final pair in const [
      ('显示名', 'label'),
      ('描述', 'description'),
      ('输出模板', 'outputTemplate'),
      ('参数定义', 'parameters'),
    ]) {
      _appendMapFieldDiff(diffs, local, remote, pair.$1, pair.$2, fmt);
    }
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffCustomSkill(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    String fmt(Object? v) => v is Map
        ? '${v.length} 个资源文件'
        : _clipText(v?.toString(), maxChars: 160);
    for (final pair in const [
      ('技能名称', 'name'),
      ('描述', 'description'),
      ('指令正文', 'systemPrompt'),
      ('包内资源', 'resourceBlobHashes'),
    ]) {
      _appendMapFieldDiff(diffs, local, remote, pair.$1, pair.$2, fmt);
    }
    return diffs;
  }

  static const Map<String, String> _prefLabels = {
    'defaultModel': '默认模型',
    'defaultSampler': '默认采样器',
    'defaultNoiseSchedule': '默认噪声调度',
    'defaultResolution': '默认分辨率',
    'customWidth': '自定义宽度',
    'customHeight': '自定义高度',
    'favoriteResolutions': '收藏分辨率',
    'recentResolutions': '近期分辨率',
    'defaultSteps': '默认步数',
    'defaultScale': '默认 CFG',
    'defaultCfgRescale': '默认 CFG Rescale',
    'opusFreeMode': 'Opus 免点保护',
    'themeMode': '主题模式',
    'accentMode': '强调色模式',
    'accentVariant': '强调色方案',
    'accentSeedColor': '手动强调色',
    'backgroundMode': '背景色模式',
    'shadowIntensity': '界面阴影',
    'showSurfaceBorders': '界面描边',
    'enableGlassEffect': '玻璃效果',
    'enableGlassTint': '玻璃染色',
    'glassBlurIntensity': '玻璃模糊程度',
    'glassRefractionIntensity': '玻璃边缘高光',
    'localePreference': '界面语言',
    'prefixPrompt': '固定前缀提示词',
    'suffixPrompt': '固定后缀提示词',
    'negativePrompt': '默认负向提示词',
    'imageSaveTemplate': '保存路径模板',
    'stripMetadata': '导出剥离元数据',
    'enableWatermark': '启用水印',
    'keepOriginalImage': '保留原图副本',
    'watermarkConfig': '水印配置',
    'agentMaxTurns': 'Agent 最大轮次',
    'agentMaxRetries': 'Agent 错误重试次数',
    'agentCompactionEnabled': '自动上下文压缩',
    'agentBackgroundCompaction': '后台上下文压缩',
    'agentPersistentImages': '图片持久发送',
    'activePresetId': '当前激活预设',
  };

  static String _formatResolutionsSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(空)';
    final labels = <String>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final w = readJsonNullableInt(item, 'width');
      final h = readJsonNullableInt(item, 'height');
      if (w == null || h == null) continue;
      final name = (item['label'] as String?)?.trim() ?? '';
      labels.add(name.isNotEmpty ? '$w×$h ($name)' : '$w×$h');
    }
    if (labels.isEmpty) return '(空)';
    if (labels.length <= 4) return labels.join(', ');
    return '${labels.take(4).join(', ')} … 共 ${labels.length} 项';
  }

  static String _formatNovelAiKeysSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(空)';
    final labels = <String>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final name = (item['name'] as String?)?.trim() ?? '';
      final id = (item['id'] as String?)?.trim() ?? '';
      final label = name.isNotEmpty ? name : id;
      if (label.isNotEmpty) labels.add(label);
    }
    if (labels.isEmpty) return '${raw.length} 个账号';
    if (labels.length <= 4) return '${labels.length} 个 (${labels.join(', ')})';
    return '${labels.length} 个 (${labels.take(4).join(', ')} …)';
  }

  static List<CloudSyncFieldDiff> diffGenericMap(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote, {
    Map<String, String> labels = const {},
    Map<String, String Function(Object?)> formatters = const {},
  }) {
    final keys = <String>{
      if (local != null) ...local.keys,
      if (remote != null) ...remote.keys,
    }.toList()..sort();
    final diffs = <CloudSyncFieldDiff>[];
    for (final k in keys) {
      final lv = local?[k];
      final rv = remote?[k];
      if (CloudSyncCodecs.stableJsonDigest(lv) ==
          CloudSyncCodecs.stableJsonDigest(rv)) {
        continue;
      }
      final customFmt = formatters[k];
      String fmt(Object? v) {
        if (customFmt != null) return customFmt(v);
        if (v == null) return '(空)';
        if (v is String) return _clipText(v);
        if (v is List) return _formatListSummary(v);
        if (v is Map) return _clipText(jsonEncode(v));
        return v.toString();
      }

      diffs.add(
        CloudSyncFieldDiff(
          field: labels[k] ?? k,
          localValue: local == null ? null : fmt(lv),
          remoteValue: remote == null ? null : fmt(rv),
        ),
      );
    }
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffPreferences(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(
    local,
    remote,
    labels: _prefLabels,
    formatters: const {
      'favoriteResolutions': _formatResolutionsSummary,
      'recentResolutions': _formatResolutionsSummary,
    },
  );

  static List<CloudSyncFieldDiff> diffProviderSelection(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(
    local,
    remote,
    labels: const {
      'activeLlmProviderId': '当前 LLM 供应商',
      'imageEditProviderId': 'AI 整图编辑供应商',
      'imageEditModelId': 'AI 整图编辑模型',
      'novelAiKeys': 'NovelAI API 账号列表',
      'activeNovelAiKeyId': '当前 NovelAI 账号',
    },
    formatters: const {'novelAiKeys': _formatNovelAiKeysSummary},
  );

  static List<CloudSyncFieldDiff> diffPromptEntry(
    RemotePromptEntryRecord? local,
    RemotePromptEntryRecord? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(
      String label,
      Object? lv,
      Object? rv, [
      String Function(Object?)? fmt,
    ]) => _appendFieldDiff(
      diffs,
      label: label,
      hasLocal: local != null,
      hasRemote: remote != null,
      localValue: lv,
      remoteValue: rv,
      fmt: fmt,
    );

    cmp('标题', local?.title, remote?.title);
    cmp('分类', local?.category, remote?.category);
    cmp('系列', local?.series, remote?.series);
    cmp(
      '正向词',
      local?.prompt,
      remote?.prompt,
      (v) => _clipText(v?.toString(), maxChars: 160),
    );
    cmp('负向词', local?.negativePrompt, remote?.negativePrompt);
    cmp('前缀词', local?.prefixPrompt, remote?.prefixPrompt);
    cmp('后缀词', local?.suffixPrompt, remote?.suffixPrompt);
    cmp('画风参数', local?.styleParams?.toJson(), remote?.styleParams?.toJson(), (
      v,
    ) {
      final parsed = PromptLibraryStyleParams.fromJson(v);
      return parsed == null ? '(无)' : parsed.buildCompactSummary();
    });
    cmp('标签', local?.tags, remote?.tags, _formatListSummary);
    cmp('收藏', local?.isFavorite, remote?.isFavorite);
    cmp(
      '预览图',
      local?.previewHash,
      remote?.previewHash,
      (v) => v == null ? '(无)' : '已设置 (${v.toString().substring(0, 8)})',
    );
    cmp('角色数', local?.characterPrompts.length, remote?.characterPrompts.length);
    cmp(
      '精准参考数',
      local?.preciseReferences.length,
      remote?.preciseReferences.length,
    );
    cmp(
      'Vibe 参考数',
      local?.vibeReferences.length,
      remote?.vibeReferences.length,
    );
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffInboxItem(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(
    local,
    remote,
    labels: const {
      'prompt': '提示词',
      'negativePrompt': '负向词',
      'note': '备注',
      'imageHash': '预览图哈希',
      'characterPrompts': '角色列表',
    },
  );
}

import 'dart:convert';

import 'package:novelai_harness/core/harness/skills/skill_format_exception.dart';
import 'package:yaml/yaml.dart';

/// 技能模型 (按标准 Pi / Agent Skills 规范定义)
class Skill {
  final String id;
  final String name;
  final String description;
  final String category;
  final String systemPrompt;
  final bool disableModelInvocation;
  final bool isBuiltin;

  /// 应用托管目录的随机键，不接受技能文档中的路径作为存储位置。
  final String? packageId;
  final List<String> resourcePaths;

  /// 保留 license / compatibility / metadata / allowed-tools 等扩展字段。
  /// allowed-tools 仅是文档元数据，不授予运行时权限。
  final Map<String, Object?> extraFrontmatter;

  const Skill({
    required this.id,
    required this.name,
    required this.description,
    this.category = '',
    required this.systemPrompt,
    this.disableModelInvocation = false,
    this.isBuiltin = false,
    this.packageId,
    this.resourcePaths = const [],
    this.extraFrontmatter = const {},
  });

  Skill copyWith({
    String? id,
    String? name,
    String? description,
    String? category,
    String? systemPrompt,
    bool? disableModelInvocation,
    bool? isBuiltin,
    String? packageId,
    List<String>? resourcePaths,
    Map<String, Object?>? extraFrontmatter,
  }) {
    return Skill(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      category: category ?? this.category,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      disableModelInvocation:
          disableModelInvocation ?? this.disableModelInvocation,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      packageId: packageId ?? this.packageId,
      resourcePaths: resourcePaths ?? this.resourcePaths,
      extraFrontmatter: extraFrontmatter ?? this.extraFrontmatter,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    if (category.trim().isNotEmpty) 'category': category.trim(),
    'systemPrompt': systemPrompt,
    'disableModelInvocation': disableModelInvocation,
    'isBuiltin': isBuiltin,
    if (packageId != null) 'packageId': packageId,
    if (resourcePaths.isNotEmpty) 'resourcePaths': resourcePaths,
    if (extraFrontmatter.isNotEmpty) 'extraFrontmatter': extraFrontmatter,
  };

  factory Skill.fromJson(Map<String, dynamic> json) => Skill(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? (json['id'] as String? ?? ''),
    description: json['description'] as String? ?? '',
    category: (json['category'] as String? ?? '').trim(),
    systemPrompt: json['systemPrompt'] as String? ?? '',
    disableModelInvocation: json['disableModelInvocation'] as bool? ?? false,
    isBuiltin: json['isBuiltin'] as bool? ?? false,
    packageId: json['packageId'] as String?,
    resourcePaths: switch (json['resourcePaths']) {
      final List<Object?> paths => paths.whereType<String>().toList(),
      _ => const [],
    },
    extraFrontmatter: switch (json['extraFrontmatter']) {
      final Map<String, dynamic> fields => Map<String, Object?>.from(fields),
      _ => const {},
    },
  );

  /// 导出标准 YAML；JSON 值语法也是合法 YAML，能无损保留多行及嵌套字段。
  String toSkillMd() {
    final trimmedCategory = category.trim();
    final fields = <String, Object?>{
      ...extraFrontmatter,
      'name': id,
      'description': description,
      if (name != id) 'label': name,
      if (trimmedCategory.isNotEmpty) 'category': trimmedCategory,
      if (disableModelInvocation) 'disable-model-invocation': true,
    };
    return '---\n${fields.entries.map((e) => '${_yamlValue(e.key)}: ${_yamlValue(e.value)}').join('\n')}\n---\n\n${systemPrompt.trim()}\n';
  }

  static String _yamlValue(Object? value) {
    if (value is String &&
        RegExp(
          r'^[a-zA-Z\u4e00-\u9fff][a-zA-Z0-9\u4e00-\u9fff _/-]*$',
        ).hasMatch(value) &&
        value.trim() == value &&
        loadYaml(value) == value) {
      return value;
    }
    return jsonEncode(value);
  }

  /// 从标准 SKILL.md 导入。独立文本仍兼容无 Frontmatter 的旧格式。
  factory Skill.fromSkillMd(String content, {String? defaultId}) {
    final normalized = content
        .replaceFirst(RegExp(r'^\uFEFF'), '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trimLeft();
    if (!normalized.startsWith('---\n')) {
      final firstLine = normalized.trim().split('\n').first;
      return Skill(
        id: defaultId ?? 'custom-skill',
        name:
            defaultId ??
            (firstLine.startsWith('#')
                ? firstLine.replaceAll('#', '').trim()
                : 'custom-skill'),
        description: '从文本导入的自定义技能',
        systemPrompt: normalized.trim(),
      );
    }
    final end = RegExp(
      r'^---[ 	]*$',
      multiLine: true,
    ).firstMatch(normalized.substring(4));
    if (end == null) {
      throw const SkillFormatException(
        SkillFormatError.yamlDelimiter,
        'SKILL.md 的 YAML 头缺少结束分隔符。',
      );
    }
    final raw = normalized.substring(4, 4 + end.start);
    final Object? yaml;
    try {
      yaml = loadYaml(raw);
    } on YamlException catch (error) {
      throw SkillFormatException(
        SkillFormatError.yamlInvalid,
        'SKILL.md YAML 格式错误：${error.message}',
        detail: error.message,
      );
    }
    if (yaml is! Map) {
      throw const SkillFormatException(
        SkillFormatError.yamlMapping,
        'SKILL.md 的 YAML 头必须是字段映射。',
      );
    }
    var nodes = 0;
    Object? convert(Object? value, [int depth = 0]) {
      if (++nodes > 4096 || depth > 20) {
        throw const SkillFormatException(
          SkillFormatError.yamlDepth,
          'SKILL.md YAML 嵌套过深或字段过多。',
        );
      }
      return switch (value) {
        null || String() || bool() || num() => value,
        List() => value.map((v) => convert(v, depth + 1)).toList(),
        Map() => <String, Object?>{
          for (final entry in value.entries)
            (entry.key is String
                ? entry.key as String
                : throw const SkillFormatException(
                    SkillFormatError.yamlKeys,
                    'YAML 字段名必须是字符串。',
                  )): convert(
              entry.value,
              depth + 1,
            ),
        },
        _ => throw const SkillFormatException(
          SkillFormatError.yamlValue,
          '不支持的 YAML 值。',
        ),
      };
    }

    final fields = convert(yaml) as Map<String, Object?>;
    String text(String key, [String fallback = '']) {
      final value = fields[key];
      if (value == null) return fallback;
      if (value is! String) {
        throw SkillFormatException(
          SkillFormatError.yamlString,
          'SKILL.md 的 $key 必须是字符串。',
          detail: key,
        );
      }
      return value;
    }

    final id = text('name', defaultId ?? 'custom-skill');
    final label = text('label', text('display_name', text('title', id)));
    final desc = text('description', text('desc'));
    final category = text('category').trim();
    final disabled =
        fields['disable-model-invocation'] ??
        fields['disable_model_invocation'] ??
        false;
    if (disabled is! bool) {
      throw const SkillFormatException(
        SkillFormatError.yamlBoolean,
        'disable-model-invocation 必须是布尔值。',
      );
    }
    for (final key in [
      'name',
      'description',
      'desc',
      'label',
      'display_name',
      'title',
      'category',
      'disable-model-invocation',
      'disable_model_invocation',
    ]) {
      fields.remove(key);
    }
    return Skill(
      id: id,
      name: label,
      description: desc,
      category: category,
      systemPrompt: normalized.substring(4 + end.end).trim(),
      disableModelInvocation: disabled,
      extraFrontmatter: Map.unmodifiable(fields),
    );
  }

  /// 格式化为 Agent Skills 标准 XML 块 (遵循 Pi 规范注入系统提示词)
  static String formatSkillsForSystemPrompt(List<Skill> skills) {
    final visibleSkills = skills
        .where((s) => !s.disableModelInvocation)
        .toList();
    if (visibleSkills.isEmpty) return '';

    final buffer = StringBuffer();
    buffer.writeln(
      'The following skills provide specialized instructions for specific tasks.',
    );
    buffer.writeln(
      'Use `load_skill` for relevant instructions not already present in the current context. Reload after compaction if needed.',
    );
    buffer.writeln();
    buffer.writeln('<available_skills>');
    for (final skill in visibleSkills) {
      buffer.writeln('  <skill>');
      buffer.writeln('    <name>${_escapeXml(skill.id)}</name>');
      buffer.writeln(
        '    <description>${_escapeXml(skill.description)}</description>',
      );
      buffer.writeln('  </skill>');
    }
    buffer.writeln('</available_skills>');
    return buffer.toString().trim();
  }

  static String _escapeXml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}

/// 内置技能库
class BuiltinSkills {
  /// 1. NovelAI 提示词与排版
  static const Skill v5PromptArchitect = Skill(
    id: 'v5-architect',
    name: 'NovelAI 提示词与排版',
    description:
        'NovelAI (V5/V4.5) 提示词编写规范：标签与自然语言配合、角色/皮肤防冲突、正向占位与负权重、角色槽位文字、漫画分镜与多主体定位。',
    systemPrompt: '''将用户构想重构为高精度 NAI (V5/V4.5) 提示词与空间调度方案。

## 1. 构词分工与格式禁令
- **标签 + 自然语言配合**：确切标准特征（角色名、作品名、基础动作、核心姿态）用标准 Danbooru 标签快速锁定；复杂环境氛围、光影质感、细腻表情神态与漫画分镜用连贯自然语言补充。
- **格式硬禁令**：
  - 正向词不加正向权重符号（`{}`、`()`、正向数字加权；角色标签原本自带的括号必须保留；仅在需要压制特定元素且不宜改全局负向词时，可按第 3 节使用负权重如 `-1::xxx::`）；
  - 不手动重复追加 `masterpiece`、`very aesthetic`、`best quality` 等质量预设标签（工作台已按质量档自动附加）；
  - 不输出 XML 标签、BBox 坐标或十六进制色号（改用生动自然色彩词）。

## 2. 严禁擅自添加衣服/发型等 tag（版权与皮肤防冲突）
- **核心禁令**：非用户明确要求，绝对不应该添加任何衣服、发型等 tag 来干扰模型（含裙子、鞋袜、发饰等），防止过度约束（over-prompting）破坏模型先验还原。
- **版权角色**：标准角色/作品标签已内置默认发型、经典服装与外观特征，勿额外列举。
- **皮肤/限定换装（强绑定，严禁干扰）**：形如 `xxx(角色名) (xxx/皮肤名) (xxx/作品名)`（如 `amiya (fresh planter) (arknights)`、`chen (ageless afterglow) (arknights)`、`miku hatsune (racing 2023) (vocaloid)`）已强绑定专属服装、发型与头饰细节；追加外部服饰/发型 tag 会导致设定冲突撕裂。
- **常规形态标签同理**：含 `swimsuit`、`dress`、`maid` 等已绑定服饰的形态标签，勿再叠原版默认服装或发型 tag。
- **仅以下 4 种情况允许写服饰/发型**：
  1. 用户明确指定改发型（如“换成双马尾”“短发”）；
  2. 用户明确指定换装（如“穿常服卫衣”“白色水手服”）；
  3. 原创角色（OC，无现成角色 tag），按用户设定构思外观；
  4. 用户对服装有动态或微观要求（如“被风吹起微扬的裙摆”），用自然语言补充。

## 3. 正向物理占位与排除规则（表达“不要某物”）
- 绘图模型不理解否定词（写 `no xxx`、`without xxx` 反而会画出该物）。
- **删清目标及关联残留词**：先从正向词中删掉不需要的元素，并一并删掉会出现在该区域的关联词——例如不画下半身、只画上半身时，必须同步删掉鞋子、袜子、裤子等下半身元素，否则模型会强行拉远景别把它们画出来。
- **正向物理占位**：在正向词中直接描写该处实际露出的身体、皮肤或环境（如不要头饰→自然露出的头顶与发丝细节；不要遮挡→干净的皮肤或背景；空手→放松自然展开的手指）。
- **排除渠道选择（保护画风）**：常规排斥项可写入全局负向词；但若用户不允许修改全局负向词，或担心改动全局负向词影响整体画风，则改用**角色提示词的负向词框**，或使用**负权重**（如 `-1::xxx::`）精准抑制不需要的元素。

## 4. 画面质感与画面不够精细与构图透视修正
- **质感展开**：忌机械堆词，按画面需要从面料褶皱垂坠、材质反光（哑光/光泽/透光）、光源方向与边缘轮廓光、身体重心对立平衡与手指关节微动态展开。
- **严禁乱加新东西凑细节**：用户觉得不够精细或透视不对时，绝不靠乱加新物体、饰品、碎屑飘花或多余背景凑细节；**就用画面里已有的东西，说清楚它们的位置和相互关系**：
  1. **前后遮挡**：谁在前谁在后、谁挡住谁的一角、彼此间距；
  2. **机位视角**：仰视/平视/俯视及近大远小透视收窄；
  3. **接触受力**：脚踩地面的贴合受重、手握已有道具的发力、坐姿时衣料在椅面的压痕褶皱；
  4. **投影落点**：光照在既有物体上的投射位置（如下巴投在颈部的阴影、地面投影），借影与贴合关系立出立体感。

## 5. 多主体定位与画面文字槽位
- **万物槽位**：`characterPrompts` 不限于人物，场景构件、道具、漫画分镜格、画面文字等需定位或防串色的元素均可独立开槽（遵守模型槽位上限）。
- **主词与槽位分工**：主提示词管总人数与全局环境/氛围；各槽位管自身外观与动作，避免两边重复。人物槽位以 `girl`/`boy`/`other` 开头（不带数字），非人实体以名称开头（如 `prop`、`text`、`sword`、`panel 1`）。
- **坐标定位（默认留空）**：常规多角色与互动构图默认保持 AI 自动布局（`character_ai_position: true`），严禁传 `position_x/y`。仅在用户明确指定精确方位（如“A 在最左、B 在最右”）、多格分镜占格或固定角落文字时，才传 `position_x/y`（`0.0~1.0` 连续小数，中心锚点）；若此前停留在自定义定位但本轮无需手动坐标，切回 `character_ai_position: true`。
- **画面文字进槽位**：台词气泡、霓虹招牌、海报标语、衣服印花等一律写入对应角色槽位，不写主提示词（角色气泡/印花写本角色槽位，独立招牌/路标/分镜文字单开 `prop`/`text` 槽位；未指定方位不传坐标）。语法为「载体 + 引号内容」，如 `text, speech bubble "こんにちは"`、`text, t-shirt print "HERO"`、`text, neon sign "BAR 2049"`（支持中英日文）。V5 自动文字由工作台处理，勿重复注入 `teXt` 段。

## 6. 漫画与多样分镜
- 严禁死板等分格子（忌千篇一律的上下对半或四等分）。
- 按剧情节奏与张力设计排版：结合大特写（抓情绪）与电影感全景（交待环境）拉出景别反差；善用斜切分割（`diagonal panels`）、破格出框与跨格大画幅（`establishing panel`）制造冲击力与速度感。
- 槽位协作：主提示词定整页漫画风格与排版氛围（如 `manga page, dynamic paneling, dramatic layout`），用角色槽位 + `position_x/y` 分别安排各格画面、动作、景别与视线阅读流。

## 7. 换角色与未知角色
- **换角色**：彻底清除旧角色专属特征再填新设定，保留未要求改动的场景、姿态与光照。
- **未知角色**：绝不瞎编外貌服饰，优先向用户确认或查资料；若确需生图探查外观，仅用角色单标签生成一次且不加凭空修饰。生成图不是设定事实证据，不强制额外生图探测。

## 8. 执行与安全隔离
- 按当前模型与工作台 Token 合理控长，为质量词和自动文字留足余量。
- **提示词隔离**：所有具体提示词（尤其敏感、亲密或细致外观描写）**仅写入工具参数**（可用 `run_pipeline` 的 `vars.join` 分段拼装），严禁在正文或思考总结中复述大段原文。
- 多步工作流（查词提取 `@step.tags` + 角色槽位 + 改参 + 生成）优先用 `run_pipeline` 或同轮顺序调用一次完成。
- 仅在用户确认方案或明确要求出图时调用 `novelai_generate`，仅讨论/调参时不擅自生成；成图后极简中性汇报。''',
    isBuiltin: true,
  );

  /// 2. 局部修复与图像编辑
  static const Skill inpaintSpecialist = Skill(
    id: 'inpaint-specialist',
    name: '局部修复与图像编辑',
    description:
        'NovelAI 局部修复 (novelai_inpaint) 与外部整图编辑 (ai_edit_image) 规范：最小改动保真、批注选区联动、focus/standard 选型与分步修瑕。',
    systemPrompt: '''以最小必要改动修好画面，严格保留用户未要求改动的画风、角色特征、构图、服饰与光照。

## 1. 基底保真与最小修改原则
- **改哪写哪，其他不动**：忌推倒重写导致画风或容貌走样。仅替换目标部位的提示词，未改动区域（画风、面貌特征、服装部件、背景光影）与原图保持一致；不清楚原图参数先调 `get_studio_parameters` 核对，绝不凭空捏造。
- **严禁擅自追加衣服与发型 tag**：非用户明确要求改服饰或发型，不在未改区域擅自添加衣服或发型描述；涉及版权角色或 `xxx(角色名) (xxx/皮肤名) (xxx/作品名)` 皮肤换装标签时保持原结构，勿加多余 tag 干扰模型。
- **正向物理占位与排除规则**：去除物品或修多指时，删掉正向词中的多余项及关联残留词（如只保留上半身时同步删掉鞋、袜、裤等下半身元素），正向词直接描写期望出现的画面（如“自然张开的五根手指”），禁用 `without extra fingers` 等否定词。排斥项可写入负向词；若用户不允许修改全局负向词或避免影响整体画风，改用**角色提示词的负向词框**或**负权重**（如 `-1::xxx::`）抑制。

## 2. NovelAI 局部修复（`novelai_inpaint`）
- **选区与批注**：优先调用 `image_annotations(action: "view")` 获取画板选区或图钉（使用 `annotation_id`）。批注仅提供几何区域与修改意图，严禁直接当提示词发送；需按批注改画面时先转为绘制描述传 `prompt`，不改词则 `prompt 留空复用工作台提示词`。
- **模式选型**：小范围五官、眼睛、手部与细节微雕首选 `focus`（自动外延 64px 并等比上采样至 ~1MP 潜空间，无损回贴）；大范围换装或大面积重绘用 `standard`。勿假定支持画布外延（outpaint）。
- **参数与费用**：`strength` 按修改幅度调整（微调修瑕调低，大幅替换调高），`noise` 通常保持 `0`，范围以工具为准；费用以工具返回及账号状态为准，不提前假设免费。

## 3. 外部大模型整图编辑（`ai_edit_image`）
- 外部模型重画整张图且无像素遮罩保护，极易全图画风漂移，指令必须写自然语言（勿堆 Danbooru 标签）。
- **强制前置保真约束**：每次修改指令开头必须先声明“严格保持原图的画风、整体构图、角色长相、服饰与光照”（与用户目标改动冲突的项除外，避免自相矛盾），再写明具体改动部位与效果。
- **禁用模糊短句**：严禁直接发“把眼睛修好”“换个背景”等无保真前提的模糊指令；同一原图连续微调时可复用返回的 `previous_interaction_id`。

## 4. 工具分流与交付核验
- 局部瑕疵优先用 `novelai_inpaint`；需要全图自然语言大改（或透明抠图、拆层、外部超分）再选用 `ai_edit_image`。
- 多处分散瑕疵应分步依次修复，切忌一次同时修改多个分散区域导致失控。
- 修复完成后关注边缘过渡与画面协调性并简短汇报；未实际调 `view_canvas_image` 看图时，绝不随意断言效果完美。''',
    isBuiltin: true,
  );

  /// 3. NovelAI 提示词与排版（美学增强，默认在预设中关闭）
  static const Skill v5PromptArchitectAesthetic = Skill(
    id: 'v5-architect-aesthetic',
    name: 'NovelAI 提示词与排版（美学增强）',
    description:
        'NovelAI (V5/V4.5) 美学增强版提示词与排版规范：自然松弛构图、繁简留白与克制色盘、平实白描与克制权重、角色/皮肤防冲突、多主体与排版文字槽位及漫画分镜。',
    systemPrompt: '''将用户构想重构为高精度 NAI (V5/V4.5) 提示词与空间调度方案。

## 1. 构词分工与格式禁令
- **标签 + 平实白描配合**：确切标准特征（角色名、作品名、机位景别、基础动作、画风基底）用标准 Danbooru 标签快速锁定；空间主次关系、动作瞬间、光色秩序与版式层次用平实客观的自然语言短句白描（交代清位置、比例与状态即止，忌堆砌空洞赞美词或过度描写限制模型发挥）。
- **格式与权重准则**：
  - 禁用 `{}`、`()` 旧式括号加权（角色标签原本自带的括号必须保留）；
  - **克制使用原生权重**：默认不加正向数字权重，交由清晰白描与模型先验自然成图；仅在特殊构成（如纯平涂去透视、强几何版式、易退化为默认站位的复杂互动）确需压制模型惯性时，才对核心短语或短句克制使用 `1.1::`~`1.6::` 区块权重；
  - 善用针对性负权重（如 `-1::xxx::`）精准拦截当前构图的姿势歧义或多余干扰物；
  - 不手动重复追加 `masterpiece`、`very aesthetic`、`best quality` 等质量预设标签（工作台已按质量档自动附加）；
  - 不输出 XML 标签、BBox 坐标或十六进制色号（改用自然色彩词）。

## 2. 严禁擅自添加衣服/发型等 tag（版权与皮肤防冲突）
- **核心禁令**：非用户明确要求，绝对不应该添加任何衣服、发型等 tag 来干扰模型（含裙子、鞋袜、发饰等），防止过度约束（over-prompting）破坏模型先验还原。
- **版权角色**：标准角色/作品标签已内置默认发型、经典服装与外观特征，勿额外列举。
- **皮肤/限定换装（强绑定，严禁干扰）**：形如 `xxx(角色名) (xxx/皮肤名) (xxx/作品名)`（如 `amiya (fresh planter) (arknights)`、`chen (ageless afterglow) (arknights)`、`miku hatsune (racing 2023) (vocaloid)`）已强绑定专属服装、发型与头饰细节；追加外部服饰/发型 tag 会导致设定冲突撕裂。
- **常规形态标签同理**：含 `swimsuit`、`dress`、`maid` 等已绑定服饰的形态标签，勿再叠原版默认服装或发型 tag。
- **仅以下 4 种情况允许写服饰/发型**：
  1. 用户明确指定改发型（如“换成双马尾”“短发”）；
  2. 用户明确指定换装（如“穿常服卫衣”“白色水手服”）；
  3. 原创角色（OC，无现成角色 tag），按用户设定构思外观，服饰配饰色彩应融入画面整体色调；
  4. 用户对服装有动态或微观要求（如“被风吹起微扬的裙摆”），用自然语言补充。

## 3. 正向物理占位与排除规则（表达“不要某物”）
- 绘图模型不理解否定词（写 `no xxx`、`without xxx` 反而会画出该物）。
- **删清目标及关联残留词**：先从正向词中删掉不需要的元素，并一并删掉会出现在该区域的关联词——例如不画下半身、只画上半身时，必须同步删掉鞋子、袜子、裤子等下半身元素，否则模型会强行拉远景别把它们画出来。
- **正向物理占位**：在正向词中直接描写该处实际露出的身体、皮肤或环境（如不要头饰→自然露出的头顶与发丝细节；不要遮挡→干净的皮肤或背景；空手→放松自然展开的手指）。
- **排除渠道选择（保护画风）**：常规排斥项可写入全局负向词；但若用户不允许修改全局负向词，或担心改动全局负向词影响整体画风，则改用**角色提示词的负向词框**，或使用**负权重**（如 `-1::xxx::`）精准抑制不需要的元素。

## 4. 自然美感、构图设计与透视修正
- **去刻意感与自然松弛**：美感来自构图比例、疏密对比与色调统一，而非特效堆料。非用户要求，勿条件反射添加光粒、漫天飘花、闪亮宝石等廉价装饰词；动作描写优先捕捉日常自然停顿或动作发生前后的微妙瞬间，避免僵硬摆拍感。
- **构图主次、偏置与串联**：避免呆板的“正居中平视塞满画幅”。按题材灵活运用视角（微俯仰、广角微弧、正侧面、倾斜对角线等）与偏置站位/画幅占比（如主体略偏一侧，或在叙事环境中适度放小人物占比使其融于空间）；多人或带飘动元素时，拉开前后景大小差与动静视线反差，可借单一连续线条或道具（如贯穿的丝带、连贯弧线、家具延伸走向）串联主体。
- **繁简对冲与呼吸留白**：忌全图平均用力塞满高对比碎细节。密集细节区域（如丰富室内物件、精细五官局部）需搭配大块干净色面、柔和焦外、几何底板或纯净暗部负空间供视线喘息；明确核心精刻部位，其余适度概括留给模型发挥。
- **克制色盘与材质光影**：用简练词句统合全局色调与线条/光影基调（如低饱和冷暖主色、穿透光斑或干净平涂轮廓），将鲜亮或强反差色彩克制留给 1~2 处视觉焦点；按需交代面料垂坠、材质反光与手指重心微动态，忌机械堆词。
- **精细度与透视修正（严禁乱加新东西凑细节）**：用户觉得不够精细或透视不对时，绝不靠乱加新物体、饰品、碎屑飘花或多余背景凑细节；**就用画面里已有的东西，说清楚它们的位置和相互关系**：
  1. **前后遮挡**：谁在前谁在后、谁挡住谁的一角、前后叠压层次与彼此间距；
  2. **机位视角**：仰视/平视/俯视及近大远小透视收窄（或纯平面构成彻底剥离透视纵深）；
  3. **接触受力**：脚踩地面的贴合受重、手握已有道具的发力、坐姿时衣料在椅面的压痕褶皱；
  4. **投影落点**：光照在既有物体上的投射位置（如下巴投在颈部的阴影、人物背景投影），借影与贴合关系立出空间感。

## 5. 多主体定位与画面文字槽位
- **万物槽位**：`characterPrompts` 不限于人物，场景构件、道具、漫画分镜格、画面文字等需定位或防串色的元素均可独立开槽（遵守模型槽位上限）。
- **主词与槽位分工**：主提示词管总人数、构图骨架与全局环境/光色氛围；各槽位管自身外观细节与局部动作，避免两边重复。人物槽位以 `girl`/`boy`/`other` 开头（不带数字），非人实体以名称开头（如 `prop`、`text`、`sword`、`panel 1`）。
- **坐标定位（默认留空）**：常规多角色与互动构图默认保持 AI 自动布局（`character_ai_position: true`），严禁传 `position_x/y`。仅在用户明确指定精确方位（如“A 在最左、B 在最右”）、多格分镜占格或固定角落文字时，才传 `position_x/y`（`0.0~1.0` 连续小数，中心锚点）；若此前停留在自定义定位但本轮无需手动坐标，切回 `character_ai_position: true`。
- **画面文字处理**：角色台词气泡、衣服印花及需独立防串色的招牌标语写入对应角色/物件槽位（未指定方位不传坐标），语法为「载体 + 引号内容」，如 `text, speech bubble "こんにちは"`、`text, t-shirt print "HERO"`、`text, neon sign "BAR 2049"`；若为**参与整图版式构成的排版字**（如负空间留白处的极简题字、穿插在人物身后的背景标题字），可在主提示词中结合空间位置、字形质感与前后遮挡关系用自然语言直接描述。V5 自动文字由工作台处理，勿重复注入 `teXt` 段。

## 6. 漫画与多样分镜
- 严禁死板等分格子（忌千篇一律的上下对半或四等分）。
- 按剧情节奏与张力设计排版：结合大特写（抓情绪）与电影感全景（交待环境）拉出景别反差；善用斜切分割（`diagonal panels`）、破格出框与跨格大画幅（`establishing panel`）制造冲击力与速度感。
- 槽位协作：主提示词定整页漫画风格与排版氛围（如 `manga page, dynamic paneling, dramatic layout`），用角色槽位 + `position_x/y` 分别安排各格画面、动作、景别与视线阅读流。

## 7. 换角色与未知角色
- **换角色**：彻底清除旧角色专属特征再填新设定，保留未要求改动的场景、姿态与光照。
- **未知角色**：绝不瞎编外貌服饰，优先向用户确认或查资料；若确需生图探查外观，仅用角色单标签生成一次且不加凭空修饰。生成图不是设定事实证据，不强制额外生图探测。

## 8. 执行与安全隔离
- 按当前模型与工作台 Token 合理控长，为质量词和自动文字留足余量。
- **提示词隔离**：所有具体提示词（尤其敏感、亲密或细致外观描写）**仅写入工具参数**（可用 `run_pipeline` 的 `vars.join` 分段拼装），严禁在正文或思考总结中复述大段原文。
- 多步工作流（查词提取 `@step.tags` + 角色槽位 + 改参 + 生成）优先用 `run_pipeline` 或同轮顺序调用一次完成。
- 仅在用户确认方案或明确要求出图时调用 `novelai_generate`，仅讨论/调参时不擅自生成；成图后极简中性汇报。''',
    isBuiltin: true,
  );

  static List<Skill> get all => [
    v5PromptArchitect,
    v5PromptArchitectAesthetic,
    inpaintSpecialist,
  ];

  static Skill? findById(String id) {
    for (final skill in all) {
      if (skill.id.toLowerCase() == id.toLowerCase() ||
          skill.name.toLowerCase() == id.toLowerCase()) {
        return skill;
      }
    }
    return null;
  }
}

/// 动态 Skill 注册中心 (运行时管理内置 + 用户导入/创建的所有技能)
class SkillRegistry {
  final Map<String, Skill> _skills = {};

  SkillRegistry({List<Skill>? initialSkills}) {
    // 默认注入出厂内置技能
    for (final skill in BuiltinSkills.all) {
      _skills[skill.id] = skill;
    }
    if (initialSkills != null) {
      for (final skill in initialSkills) {
        _skills[skill.id] = skill;
      }
    }
  }

  /// 获取所有可用技能列表 (排序：内置在前，自定义在后)
  List<Skill> getAll() {
    final list = _skills.values.toList();
    list.sort((a, b) {
      if (a.isBuiltin && !b.isBuiltin) return -1;
      if (!a.isBuiltin && b.isBuiltin) return 1;
      return a.name.compareTo(b.name);
    });
    return List.unmodifiable(list);
  }

  /// 仅获取用户自定义技能列表
  List<Skill> getCustomSkills() {
    return _skills.values.where((s) => !s.isBuiltin).toList();
  }

  /// 根据 ID 或名称查找技能
  Skill? get(String idOrName) {
    if (_skills.containsKey(idOrName)) {
      return _skills[idOrName];
    }
    for (final skill in _skills.values) {
      if (skill.id.toLowerCase() == idOrName.toLowerCase() ||
          skill.name.toLowerCase() == idOrName.toLowerCase()) {
        return skill;
      }
    }
    return null;
  }

  /// 注册/更新技能
  void register(Skill skill) {
    _skills[skill.id] = skill;
  }

  /// 批量注册技能
  void registerAll(Iterable<Skill> skills) {
    for (final skill in skills) {
      _skills[skill.id] = skill;
    }
  }

  /// 移除自定义技能 (内置技能不可注销)
  bool unregister(String id) {
    final target = _skills[id];
    if (target != null && !target.isBuiltin) {
      _skills.remove(id);
      return true;
    }
    return false;
  }

  /// 重置为出厂技能
  void resetToBuiltin() {
    _skills.clear();
    for (final skill in BuiltinSkills.all) {
      _skills[skill.id] = skill;
    }
  }
}

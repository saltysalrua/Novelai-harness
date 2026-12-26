import 'package:intl/intl.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/tools/local_image_path_guard.dart';

/// 回调类型，用于生图成功后通知 UI 刷新画板
typedef OnImageGeneratedCallback = void Function(NaiGeneratedImage image);
typedef OnStreamProgressCallback = void Function(NaiStreamProgress progress);
typedef OnParamsUsedCallback = void Function(NaiGenerationParams params);

/// 回调类型：生图请求真正发出前通知 UI
/// (供工作台捕获浏览位置并应用生图前的种子更新，与手动生图同语义)
typedef OnBeforeGenerateCallback = void Function();

/// 回调类型：获取当前已缓存的账号信息 (可能为 null，表示未加载)
typedef CurrentAccountInfoGetter = NaiAccountInfo? Function();

/// 付费生图确认回调：当预计消耗非零时，向用户申请确认；返回 true 则继续生成，false 则取消
typedef OnConfirmPaidGenerationCallback =
    Future<bool> Function({
      required NaiGenerationParams params,
      required int estimatedCost,
    });

/// 付费超分确认回调：当超分预计消耗非零时，向用户申请确认；返回 true 则继续，false 则取消
typedef OnConfirmPaidUpscaleCallback =
    Future<bool> Function({
      required int estimatedCost,
      required int inputWidth,
      required int inputHeight,
    });

/// 构建付费生图的原因说明 (供确认弹问与取消提示共用)
///
/// 参数超出 Opus 免费区间时列出具体原因；参数在免费区间内但仍需扣费时
/// (非 Opus 订阅或 V5 体力透支)，返回空列表由调用方补充说明。
List<String> buildPaidGenerationReasons(NaiGenerationParams params) {
  final reasons = <String>[];
  if (params.width * params.height > AnlasCalculator.opusFreeMaxPixels) {
    reasons.add(
      '尺寸 ${params.width}x${params.height}（像素数超出 ${AnlasCalculator.opusFreeMaxPixels} 限制）',
    );
  }
  if (params.effectiveSteps > AnlasCalculator.opusFreeMaxSteps) {
    reasons.add(
      '采样步数 ${params.effectiveSteps} 步（超出 ${AnlasCalculator.opusFreeMaxSteps} 步限制）',
    );
  }
  if (params.nSamples > 1) {
    reasons.add('生成张数 ${params.nSamples} 张（超出 1 张限制）');
  }
  final activePrecise = params.effectivePreciseReferences().length;
  if (activePrecise > 0) {
    final extra =
        activePrecise *
        AnlasCalculator.preciseReferenceCostPerImage *
        params.nSamples;
    reasons.add('精准参考 $activePrecise 张（+$extra Anlas）');
  }
  final activeVibes = params.effectiveVibeReferences();
  if (activeVibes.isNotEmpty) {
    final extraSlots = activeVibes.length > AnlasCalculator.vibeFreeSlotLimit
        ? activeVibes.length - AnlasCalculator.vibeFreeSlotLimit
        : 0;
    if (extraSlots > 0) {
      final slotCost =
          extraSlots *
          AnlasCalculator.vibeExtraSlotCostPerImage *
          params.nSamples;
      reasons.add('Vibe 超过 4 张槽位（+$slotCost Anlas）');
    }
    if (params.model.usesEncodedVibeTransfer) {
      final pendingEncode = activeVibes
          .where((v) => v.needsServerEncodingFor(params.model))
          .length;
      if (pendingEncode > 0) {
        final encodeCost =
            pendingEncode * AnlasCalculator.vibeEncodeCostPerImage;
        reasons.add('Vibe 首次编码 $pendingEncode 条（+$encodeCost Anlas）');
      }
    }
  }
  return reasons;
}

/// 1. 生图工具 (以工作台当前参数直接触发 NovelAI 官方绘图)
class NovelAiGenerateTool extends AgentTool {
  final NovelAiRepository repository;
  final ConfigService configService;
  final NaiGenerationParams Function() getCurrentParams;
  final OnImageGeneratedCallback? onGenerated;
  final OnStreamProgressCallback? onProgress;
  final OnConfirmPaidGenerationCallback? onConfirmPaidGeneration;
  final CurrentAccountInfoGetter? getAccountInfo;
  final OnBeforeGenerateCallback? onBeforeGenerate;
  final Future<bool> Function()? ensureVibesEncoded;

  NovelAiGenerateTool({
    required this.repository,
    required this.configService,
    required this.getCurrentParams,
    this.onGenerated,
    this.onProgress,
    this.onConfirmPaidGeneration,
    this.getAccountInfo,
    this.onBeforeGenerate,
    this.ensureVibesEncoded,
  }) : super(
         name: 'novelai_generate',
         label: '图像生成',
         executionMode: ToolExecutionMode.sequential,
         description:
             '使用工作台当前参数触发 NovelAI 绘图；如需改词或调参，应先调用 update_studio_parameters（可同轮按序调用）。预计扣点时自动向用户确认。',
         parameters: const {
           'type': 'object',
           'properties': <String, dynamic>{},
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await configService.loadConfig();
      if (config.novelAiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未配置 NovelAI API Key，请先在设置中填写 Token。',
        );
      }

      var params = getCurrentParams();
      if (params.prompt.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：工作台提示词为空。请先调用 update_studio_parameters 填入提示词后再触发生成。',
        );
      }

      // 预计消耗闸门与付费确认
      final costGate = await _estimateAndConfirmCost(
        toolCallId: toolCallId,
        config: config,
        params: params,
      );
      if (costGate.error != null) return costGate.error!;
      final estimatedCost = costGate.estimatedCost!;

      // V4/V4.5 含待编码 Vibe 时先完成预编码并写回缓存，再带入编码结果生图
      if (ensureVibesEncoded != null &&
          params.model.usesEncodedVibeTransfer &&
          params.effectiveVibeReferences().any(
            (v) => v.needsServerEncodingFor(params.model),
          )) {
        final encodedOk = await ensureVibesEncoded!();
        if (!encodedOk) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：Vibe Transfer 编码失败，已中止本次生图。',
          );
        }
        params = params.copyWith(
          vibeReferences: getCurrentParams().vibeReferences,
        );
      }

      // 发起前通知 UI 捕获"是否正在看最新图"快照
      // (此时新图尚未入历史，isViewingLatest 反映的是生成前的真实浏览位置)
      onBeforeGenerate?.call();
      // 工作台的 before 种子策略在上面的回调中执行。仅更新种子，
      // 保留已通过费用确认的模型/尺寸等请求快照，不重取整份参数。
      params = params.copyWith(seed: getCurrentParams().seed);

      final resultImage = await _executeGenerateRequest(config, params);
      if (resultImage == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未能生成有效图像。',
        );
      }

      onGenerated?.call(resultImage);
      return ToolResult(
        toolCallId: toolCallId,
        content: _formatGenerationSummary(params, resultImage, estimatedCost),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '生图失败: $e');
    }
  }

  Future<({int? estimatedCost, ToolResult? error})> _estimateAndConfirmCost({
    required String toolCallId,
    required AppConfig config,
    required NaiGenerationParams params,
  }) async {
    // 预计消耗闸门: 账号信息未加载且参数超出免费区间时先在线拉取，避免误判
    var account = getAccountInfo?.call();
    if (account == null && !params.isOpusFree) {
      try {
        account = await repository.fetchAccountInfo(apiKey: config.novelAiKey);
      } catch (e, st) {
        // 拉取失败时按保守策略继续 (走参数区间判定)
        DiagnosticLogger.logError(
          scope: 'NovelAiTools',
          operation: 'generateImage.fetchAccountInfo',
          error: e,
          stackTrace: st,
        );
      }
    }
    final estimatedCost = account != null
        ? AnlasCalculator.estimateGenerationCost(
            params: params,
            isOpus: account.isOpus,
            opusQuotaExhausted: account.v5QuotaExhausted,
          )
        : (params.isOpusFree ? 0 : AnlasCalculator.invalidCost);

    // 检查是否需要扣费: 预计消耗非零时向用户申请确认
    if (estimatedCost != 0 && onConfirmPaidGeneration != null) {
      final confirmed = await onConfirmPaidGeneration!(
        params: params,
        estimatedCost: estimatedCost,
      );
      if (!confirmed) {
        final reasons = buildPaidGenerationReasons(params);
        final reasonText = estimatedCost > 0
            ? (reasons.isEmpty ? '当前账号无 Opus 免费额度' : reasons.join('，'))
            : '无法估算点数消耗';
        return (
          estimatedCost: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content:
                '已取消生成：本次生图（$reasonText）预计消耗 '
                '${estimatedCost > 0 ? '$estimatedCost Anlas 点数' : 'Anlas 点数'}，用户已拒绝扣费。'
                '请先调用 update_studio_parameters 将参数调整到免费区间（如尺寸 <= 832x1216 且 步数 <= 28）或征求用户进一步指示。',
          ),
        );
      }
    }

    return (estimatedCost: estimatedCost, error: null);
  }

  Future<NaiGeneratedImage?> _executeGenerateRequest(
    AppConfig config,
    NaiGenerationParams params,
  ) async {
    if (config.enableStreamPreview) {
      NaiGeneratedImage? resultImage;
      final stream = repository.generateStream(
        apiKey: config.novelAiKey,
        params: params,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
      );

      await for (final p in stream) {
        onProgress?.call(p);
        if (p.isFinal && p.generatedImage != null) {
          resultImage = p.generatedImage;
        }
      }
      return resultImage;
    }

    final generatedList = await repository.generate(
      apiKey: config.novelAiKey,
      params: params,
      saveDir: config.saveDirectory,
      enablePersistence: config.enableImagePersistence,
      maxImages: config.maxPersistentImages,
      autoSave: config.autoSaveImages,
      imageSaveTemplate: config.imageSaveTemplate,
      stripMetadata: config.stripMetadata,
      enableWatermark: config.enableWatermark,
      keepOriginalImage: config.keepOriginalImage,
      watermarkConfig: config.watermarkConfig,
      watermarkBytes: config.watermarkConfig.imageBytes,
    );
    return generatedList.isNotEmpty ? generatedList.first : null;
  }

  String _formatGenerationSummary(
    NaiGenerationParams params,
    NaiGeneratedImage image,
    int estimatedCost,
  ) {
    final costText = estimatedCost > 0
        ? '预计 $estimatedCost Anlas'
        : (estimatedCost == 0 ? '0 Anlas (Opus 免费)' : '消耗点数 (未能获取账号信息)');

    final resultBuffer = StringBuffer();
    resultBuffer.writeln('生图完成：');
    if (image.isUnsaved) {
      resultBuffer.writeln('状态: 未保存 (已进入缓存，可在画板右下角手动保存)');
    } else if (image.localFilePath != null) {
      resultBuffer.writeln('保存路径: ${image.localFilePath}');
    }
    resultBuffer.writeln('模型: ${params.model.label}');
    resultBuffer.writeln('尺寸: ${params.width}x${params.height}');
    resultBuffer.writeln('步数: ${params.effectiveSteps} 步');
    resultBuffer.writeln(
      'CFG: ${params.scale} (Rescale: ${params.effectiveCfgRescale})',
    );
    if (params.supportsEffort) {
      resultBuffer.writeln('算力: ${params.isMediumEffort ? '节约' : '通常'}');
    }
    resultBuffer.writeln('随机种子: ${image.seed}');
    resultBuffer.writeln('点数状态: $costText');
    return resultBuffer.toString().trim();
  }
}

/// 2. 图像放大工具
class NovelAiUpscaleTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;
  final OnImageGeneratedCallback? _onUpscaled;
  final CurrentAccountInfoGetter? getAccountInfo;
  final OnConfirmPaidUpscaleCallback? onConfirmPaidUpscale;

  NovelAiUpscaleTool({
    required this._repository,
    required this._configService,
    this._onUpscaled,
    this.getAccountInfo,
    this.onConfirmPaidUpscale,
  }) : super(
         name: 'novelai_upscale',
         label: 'NovelAI 图像超分放大',
         executionMode: ToolExecutionMode.sequential,
         description:
             '调用 NovelAI 官方超分算法 (V5 换代新模型，固定倍率输出) 将指定图片无损放大。'
             '按输入面积分档计费（Opus 用户输入不超 640x640 免费），预计消耗非零时会先向用户确认。',
         parameters: {
           'type': 'object',
           'properties': {
             'image_path': {
               'type': 'string',
               'description': '待放大的本地图片路径（留空则默认放大画板中的最新图像）',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      if (config.novelAiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未配置 NovelAI API Key。',
        );
      }

      final resolved = await _resolveTargetImage(toolCallId, args, config);
      if (resolved.error != null) return resolved.error!;
      var targetImage = resolved.image!;

      // 懒加载原图后再计费，不能用空缓存或缩略图猜尺寸。
      final sourceBytes = await _repository.loadHistoryImageBytes(targetImage);
      if (sourceBytes == null || sourceBytes.isEmpty) {
        throw StateError('待放大原图缺失或为空');
      }
      targetImage = targetImage.copyWith(bytes: sourceBytes);

      // 付费闸门: 按输入面积分档计费，预计消耗非零时先向用户确认
      final dims = await AnlasCalculator.decodeImageDimensions(
        targetImage.bytes,
      );
      if (dims == null || dims.width <= 0 || dims.height <= 0) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：无法解析待放大图像的尺寸，目标数据不是有效的图片。',
        );
      }
      final costGate = await _estimateAndConfirmUpscaleCost(
        toolCallId: toolCallId,
        config: config,
        inputWidth: dims.width,
        inputHeight: dims.height,
      );
      if (costGate.error != null) return costGate.error!;
      final upscaleCost = costGate.cost!;

      final upscaled = await _repository.upscale(
        apiKey: config.novelAiKey,
        sourceImage: targetImage,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
      );

      _onUpscaled?.call(upscaled);

      final costSuffix = '\n点数消耗: ${AnlasCalculator.describeCost(upscaleCost)}';
      final saveSuffix = upscaled.isUnsaved
          ? '\n状态: 未保存 (已进入缓存，可在画板右下角手动保存)'
          : '\n保存路径: ${upscaled.localFilePath ?? '内存中'}';

      return ToolResult(
        toolCallId: toolCallId,
        content:
            '图像超分放大完成 (${upscaled.params.width}x${upscaled.params.height})'
            '$saveSuffix'
            '$costSuffix',
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '图像放大失败: $e');
    }
  }

  Future<({NaiGeneratedImage? image, ToolResult? error})> _resolveTargetImage(
    String toolCallId,
    Map<String, dynamic> args,
    AppConfig config,
  ) async {
    final imagePath = parseOptionalStringArg(args['image_path']);
    if (imagePath != null && imagePath.trim().isNotEmpty) {
      final loaded = await LocalImagePathGuard.loadValidatedImage(
        rawPath: imagePath,
        allowedRoots: [config.saveDirectory],
      );
      if (!loaded.isValid) {
        return (
          image: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: loaded.errorMessage!,
          ),
        );
      }
      return (
        image: NaiGeneratedImage(
          id: 'file_${DateTime.now().millisecondsSinceEpoch}',
          bytes: loaded.bytes!,
          localFilePath: loaded.canonicalPath!,
          params: NaiGenerationParams(
            prompt: 'Upscaled Image',
            width: loaded.width!,
            height: loaded.height!,
          ),
          createdAt: DateTime.now(),
          seed: 0,
          isOpusFree: false,
        ),
        error: null,
      );
    }

    if (_repository.history.isNotEmpty) {
      return (image: _repository.history.first, error: null);
    }

    return (
      image: null,
      error: ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：未找到可放大的图像，请先生成或提供图片路径。',
      ),
    );
  }

  Future<({int? cost, ToolResult? error})> _estimateAndConfirmUpscaleCost({
    required String toolCallId,
    required AppConfig config,
    required int inputWidth,
    required int inputHeight,
  }) async {
    var account = getAccountInfo?.call();
    if (account == null) {
      try {
        account = await _repository.fetchAccountInfo(apiKey: config.novelAiKey);
      } catch (e, st) {
        // 拉取失败时按非 Opus 保守估算
        DiagnosticLogger.logError(
          scope: 'NovelAiTools',
          operation: 'upscaleImage.fetchAccountInfo',
          error: e,
          stackTrace: st,
        );
      }
    }
    final upscaleCost = AnlasCalculator.estimateUpscaleCost(
      inputWidth: inputWidth,
      inputHeight: inputHeight,
      isOpus: account?.isOpus ?? false,
    );
    if (upscaleCost > 0 && onConfirmPaidUpscale != null) {
      final confirmed = await onConfirmPaidUpscale!(
        estimatedCost: upscaleCost,
        inputWidth: inputWidth,
        inputHeight: inputHeight,
      );
      if (!confirmed) {
        return (
          cost: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content:
                '已取消放大：将输入尺寸 ${inputWidth}x$inputHeight 的图片执行官方超分，'
                '预计消耗 $upscaleCost Anlas，用户已拒绝扣费。',
          ),
        );
      }
    }
    return (cost: upscaleCost, error: null);
  }
}

/// 3. Tag 联想工具
class NovelAiSuggestTagsTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;

  NovelAiSuggestTagsTool({
    required this._repository,
    required this._configService,
  }) : super(
         name: 'novelai_suggest_tags',
         label: 'NovelAI 标签联想',
         description: '查询官方 Danbooru Tag 联想补全与使用频次。',
         parameters: {
           'type': 'object',
           'properties': {
             'query': {
               'type': 'string',
               'description': '要查询的标签前缀或关键词（例如 silver hair, cat ears）',
             },
           },
           'required': ['query'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      final rawQuery = args['query'] ?? args['keyword'] ?? args['q'];
      final query = switch (rawQuery) {
        final String s => s.trim(),
        final List<Object?> l =>
          l
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .join(', '),
        null => '',
        _ => rawQuery.toString().trim(),
      };
      if (query.isEmpty) {
        return ToolResult.error(toolCallId: toolCallId, content: '错误：查询词不能为空。');
      }
      if (config.novelAiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未配置 NovelAI API Key，无法调用官方标签联想。',
        );
      }

      final rawLimit = args['limit'];
      final limit = (switch (rawLimit) {
        final num n => n.toInt(),
        final String s => int.tryParse(s.trim()) ?? 10,
        _ => 10,
      }).clamp(1, 30);

      final tags = await _repository.suggestTags(
        apiKey: config.novelAiKey,
        query: query,
      );

      if (tags.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '未找到与 "$query" 相关的官方标签。',
        );
      }

      final buffer = StringBuffer();
      buffer.writeln('找到以下标签建议：');
      for (final t in tags.take(limit)) {
        buffer.writeln(
          '- ${t.tag} (用量: ${t.count}, 匹配度: ${(t.confidence * 100).toStringAsFixed(1)}%)',
        );
      }

      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '标签查询失败: $e');
    }
  }
}

/// 4. 账号状态与体力查询工具
class NovelAiAccountInfoTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;

  NovelAiAccountInfoTool({
    required this._repository,
    required this._configService,
  }) : super(
         name: 'novelai_account_info',
         label: 'NovelAI 账号与体力查询',
         description: '查询当前 NovelAI 账号的订阅等级、Anlas 点数余额以及 V5 专属体力池余量。',
         parameters: {'type': 'object', 'properties': <String, dynamic>{}},
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      if (config.novelAiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未配置 NovelAI API Key。',
        );
      }

      final info = await _repository.fetchAccountInfo(
        apiKey: config.novelAiKey,
      );

      final buffer = StringBuffer();
      buffer.writeln('NovelAI 账号状态：');
      buffer.writeln('• 订阅等级: ${info.tierName}');
      buffer.writeln('• 账号状态: ${info.active ? '激活中' : '未激活'}');
      if (info.expiresAt != null) {
        buffer.writeln(
          '• 会员到期时间: ${DateFormat('yyyy-MM-dd HH:mm').format(info.expiresAt!)}',
        );
      }
      buffer.writeln('• V5 专属体力池: ${info.staminaPercent.toStringAsFixed(1)}%');
      if (info.v5QuotaExhausted) {
        buffer.writeln('• V5 体力配额已透支，生图将按正常价消耗 Anlas');
      }
      if (info.timeUntilNextPercent > 0) {
        buffer.writeln('• 体力恢复: ${info.timeUntilNextPercent} 秒后 +1%');
      }
      buffer.writeln(
        '• 总可用 Anlas: ${info.totalAnlas} (赠送: ${info.fixedAnlas}, 购买: ${info.purchasedAnlas})',
      );

      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '查询账号失败: $e');
    }
  }
}

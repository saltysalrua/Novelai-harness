import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/nai_generation_params.dart';
import 'package:novelai_harness/data/models/nai_image_result.dart';
import 'package:novelai_harness/data/services/models_dev_catalog.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 账单供应商名称显示回归测试:
/// 旧账本/旧会话记录的供应商可能是 id (如 provider_时间戳)，
/// 展示时必须映射为用户设定的供应商名称，且同名行需合并。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudioViewModel viewModel;
  late Directory sessionBase;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sessionBase = Directory.systemTemp.createTempSync('nai_bill_name_test_');
    viewModel = StudioViewModel(sessionLogBaseDir: sessionBase.path);
    await viewModel.init();
  });

  tearDown(() async {
    // Context checkpoints are queued; finish them before deleting their files.
    await viewModel.flushPendingSaves();
    viewModel.dispose();
    try {
      sessionBase.deleteSync(recursive: true);
    } catch (_) {
      // 目录清理失败不影响断言
    }
  });

  test('内置供应商 id 映射为设定名称且同名行合并', () {
    // 旧记录用 id，新记录直接用名称，两条应合并为一行
    viewModel.usageLedger.record(
      key: 'usage_a',
      provider: 'deepseek',
      model: 'deepseek-chat',
      usage: const TokenUsage(input: 1000, output: 200),
    );
    viewModel.usageLedger.record(
      key: 'usage_b',
      provider: 'DeepSeek',
      model: 'deepseek-chat',
      usage: const TokenUsage(input: 500, output: 100),
    );

    final summary = viewModel.buildBillSummary(BillPeriod.all);
    expect(summary.models.length, equals(1));
    expect(summary.models.first.name, equals('DeepSeek/deepseek-chat'));
    expect(summary.models.first.requests, equals(2));
    expect(summary.models.first.usage.input, equals(1500));
    expect(summary.models.first.usage.output, equals(300));
  });

  test('provider_ 前缀的迁移 id 映射为用户设定的名称', () async {
    const legacyId = 'provider_1730000000000';
    const custom = LlmProviderConfig(
      id: legacyId,
      name: '我的中转站',
      baseUrl: 'https://example.com/v1',
      apiKey: '',
      activeModelId: 'gpt-test',
      models: [LlmModelConfig(id: 'gpt-test', name: 'GPT Test')],
    );
    await viewModel.updateConfig(
      viewModel.config.copyWith(
        llmProviders: const [custom],
        activeLlmProviderId: legacyId,
      ),
    );

    expect(
      viewModel.displayNameForModelKey('$legacyId/gpt-test'),
      equals('我的中转站/gpt-test'),
    );

    viewModel.usageLedger.record(
      key: 'usage_c',
      provider: legacyId,
      model: 'gpt-test',
      usage: const TokenUsage(input: 300),
    );
    final summary = viewModel.buildBillSummary(BillPeriod.all);
    expect(summary.models, isNotEmpty);
    expect(summary.models.first.name, equals('我的中转站/gpt-test'));
  });

  test('未配置的供应商 id 保持原样展示', () {
    expect(
      viewModel.displayNameForModelKey('provider_111111/gpt-x'),
      equals('provider_111111/gpt-x'),
    );
    // 无斜杠分隔的键不处理
    expect(viewModel.displayNameForModelKey('plain'), equals('plain'));
  });

  test('buildBillSummary 按模型单价与 models.dev 缓存汇总费用', () async {
    const pricedProvider = LlmProviderConfig(
      id: 'relay',
      name: '中转站',
      baseUrl: 'https://relay.example.com/v1',
      apiKey: '',
      activeModelId: 'claude-custom',
      models: [
        LlmModelConfig(
          id: 'claude-custom',
          name: 'Claude Custom',
          pricing: LlmModelPricing(
            inputPerMillion: 3.0,
            outputPerMillion: 15.0,
            cacheReadPerMillion: 0.3,
          ),
        ),
      ],
    );
    await viewModel.updateConfig(
      viewModel.config.copyWith(
        llmProviders: const [pricedProvider],
        activeLlmProviderId: 'relay',
      ),
    );

    ModelsDevCatalog.instance.debugSeedIndex({
      'gpt-4o': const [
        ModelsDevModelInfo(
          providerId: 'openai',
          id: 'gpt-4o',
          name: 'GPT-4o',
          reasoning: false,
          thinkingLevels: [],
          input: ['text', 'image'],
          pricing: LlmModelPricing(
            inputPerMillion: 2.5,
            outputPerMillion: 10.0,
          ),
        ),
      ],
    });
    addTearDown(ModelsDevCatalog.instance.debugReset);

    viewModel.usageLedger.record(
      key: 'cost_1',
      provider: 'relay',
      model: 'claude-custom',
      usage: const TokenUsage(
        input: 1000000,
        output: 100000,
        cacheRead: 1000000,
      ),
    );
    viewModel.usageLedger.record(
      key: 'cost_2',
      provider: 'OpenAI',
      model: 'gpt-4o',
      usage: const TokenUsage(input: 200000, output: 100000),
    );
    viewModel.usageLedger.record(
      key: 'cost_3',
      provider: 'Local',
      model: 'unpriced-model',
      usage: const TokenUsage(input: 5000),
    );

    final summary = viewModel.buildBillSummary(BillPeriod.all);
    expect(summary.pricedModelCount, 2);
    expect(summary.unpricedModelCount, 1);
    // relay: 1*3 + 0.1*15 + 1*0.3 = 4.8; gpt-4o: 0.2*2.5 + 0.1*10 = 1.5; total = 6.3
    expect(summary.totalCostUsd, closeTo(6.3, 1e-9));

    final unpricedRow = summary.models.singleWhere(
      (m) => m.modelId == 'unpriced-model',
    );
    expect(unpricedRow.costUsd, isNull);
  });

  test('recordGeneratedImageStat 分类生图来源并忽略外部导入参考图', () {
    final now = DateTime.now();
    NaiGeneratedImage makeImage({
      required String id,
      bool isOpusFree = false,
      bool isImportedReference = false,
      bool isInpainted = false,
      bool isAiEdited = false,
      String? outputModel,
    }) => NaiGeneratedImage(
      id: id,
      bytes: Uint8List(0),
      params: const NaiGenerationParams(prompt: '1girl'),
      outputModel: outputModel,
      createdAt: now,
      seed: 1,
      isOpusFree: isOpusFree,
      isImportedReference: isImportedReference,
      isInpainted: isInpainted,
      isAiEdited: isAiEdited,
    );

    viewModel.recordGeneratedImageStat(
      makeImage(id: 'gen_1', isOpusFree: true),
    );
    viewModel.recordGeneratedImageStat(
      makeImage(id: 'inpaint_1', isInpainted: true, isOpusFree: false),
    );
    viewModel.recordGeneratedImageStat(
      makeImage(id: 'edit_1', isAiEdited: true, outputModel: 'gpt-image-1'),
    );
    // 外部导入图不计入生图统计
    viewModel.recordGeneratedImageStat(
      makeImage(id: 'ref_1', isImportedReference: true),
    );

    final imgSummary = viewModel.buildImageBillSummary(BillPeriod.all);
    expect(imgSummary.totalCount, 3);
    expect(imgSummary.opusFreeCount, 1);
    expect(imgSummary.paidCount, 2);
    expect(imgSummary.bySource[ImageGenSource.novelai], 1);
    expect(imgSummary.bySource[ImageGenSource.inpaint], 1);
    expect(imgSummary.bySource[ImageGenSource.aiEdit], 1);
  });
}

import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/llm_model_pricing.dart';

export 'package:novelai_harness/core/harness/types.dart' show TokenUsage;

/// 账单统计周期 (纯结构化枚举，UI 文案由 l10n billPeriod* 词条接管)
enum BillPeriod { today, last7d, last30d, all }

/// 单个模型的用量汇总行
class BillModelUsage {
  final String name; // "provider/model"
  final int requests;
  final TokenUsage usage;
  final LlmModelPricing? pricing;
  final double? costUsd;

  const BillModelUsage({
    required this.name,
    required this.requests,
    required this.usage,
    this.pricing,
    this.costUsd,
  });

  /// 供应商段 (取首个 '/' 之前；无斜杠时为空)
  String get provider {
    final slash = name.indexOf('/');
    return slash > 0 ? name.substring(0, slash) : '';
  }

  /// 模型 ID 段 (取首个 '/' 之后；无斜杠时返回完整 name)
  String get modelId {
    final slash = name.indexOf('/');
    return slash > 0 && slash < name.length - 1
        ? name.substring(slash + 1)
        : name;
  }
}

/// 一个周期内的账单汇总
class BillSummary {
  final BillPeriod period;
  final int requests;
  final TokenUsage usage;
  final List<BillModelUsage> models;
  final double totalCostUsd;
  final int pricedModelCount;
  final int unpricedModelCount;

  const BillSummary({
    required this.period,
    required this.requests,
    required this.usage,
    required this.models,
    this.totalCostUsd = 0.0,
    this.pricedModelCount = 0,
    this.unpricedModelCount = 0,
  });

  bool get hasAnyPricedModel => pricedModelCount > 0;
}

/// 生图统计来源标识常量 (稳定持久化键，UI 文案由 l10n 映射)
class ImageGenSource {
  static const String novelai = 'novelai';
  static const String inpaint = 'inpaint';
  static const String upscale = 'upscale';
  static const String comfyui = 'comfyui';
  static const String aiEdit = 'ai_edit';
  static const String preview = 'preview';

  static const List<String> knownOrder = [
    novelai,
    inpaint,
    upscale,
    comfyui,
    aiEdit,
    preview,
  ];
}

/// 单个「来源 + 模型」的生图统计行
class BillImageUsageRow {
  final String source;
  final String model;
  final int count;
  final int opusFreeCount;
  final int paidCount;

  const BillImageUsageRow({
    required this.source,
    required this.model,
    required this.count,
    this.opusFreeCount = 0,
    this.paidCount = 0,
  });
}

/// 一个周期内的生图统计汇总
class BillImageSummary {
  final BillPeriod period;
  final int totalCount;
  final int opusFreeCount;
  final int paidCount;
  final Map<String, int> bySource;
  final List<BillImageUsageRow> rows;

  const BillImageSummary({
    required this.period,
    required this.totalCount,
    required this.opusFreeCount,
    required this.paidCount,
    required this.bySource,
    required this.rows,
  });
}

/// 格式化 token 数: 1.2K / 3.4M / 1.2B
String formatTokenCount(int value) {
  final absolute = value.abs();
  if (absolute >= 1000000000) {
    return '${(value / 1000000000).toStringAsFixed(1)}B';
  }
  if (absolute >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }
  if (absolute >= 1000) {
    return '${(value / 1000).toStringAsFixed(1)}K';
  }
  return value.toString();
}

/// 格式化美元金额 (极小金额保留 4 位，<$1 保留 3 位，>=$1 保留 2 位)
String formatUsdAmount(double amount) {
  if (!amount.isFinite || amount <= 0) return '\$0.00';
  if (amount < 0.0001) return '<\$0.0001';
  if (amount < 0.01) return '\$${amount.toStringAsFixed(4)}';
  if (amount < 1.0) return '\$${amount.toStringAsFixed(3)}';
  return '\$${amount.toStringAsFixed(2)}';
}

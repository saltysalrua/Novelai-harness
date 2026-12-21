/// 提示词 token 预算档位：
/// - [normal]：未超过任何阈值；
/// - [featureLimited]：超过黄档 (V5 文字渲染支持上限，文字渲染功能受限)；
/// - [overLimit]：超过模型 token 硬上限 (超出部分被截断)。
enum PromptTokenBudgetLevel { normal, featureLimited, overLimit }

/// token 计数明细条目种类 (UI 层负责本地化文案)
enum PromptTokenBreakdownKind {
  prompt,
  fixedAffixes,
  qualityTags,
  characters,
  negativePrompt,
  ucPreset,
  characterNegatives,
}

class PromptTokenBreakdownEntry {
  const PromptTokenBreakdownEntry({required this.kind, required this.tokens});

  final PromptTokenBreakdownKind kind;
  final int tokens;
}

/// 一次计数的结果：用量 + 硬上限 + 黄档 (可空) + 明细。
class PromptTokenUsage {
  const PromptTokenUsage({
    required this.used,
    required this.hardLimit,
    this.softLimit,
    this.estimated = false,
    this.breakdown = const [],
  });

  final int used;
  final int hardLimit;

  /// 黄档阈值 (仅 V5 有：官方文字渲染 token 支持上限)，null 表示无黄档。
  final int? softLimit;

  /// 是否为启发式估算 (V3 CLIP 无词表资产 / 分词器尚未加载完成)。
  final bool estimated;

  final List<PromptTokenBreakdownEntry> breakdown;

  bool get isOverLimit => used > hardLimit;

  PromptTokenBudgetLevel get level {
    if (used > hardLimit) return PromptTokenBudgetLevel.overLimit;
    final soft = softLimit;
    if (soft != null && used > soft) {
      return PromptTokenBudgetLevel.featureLimited;
    }
    return PromptTokenBudgetLevel.normal;
  }
}

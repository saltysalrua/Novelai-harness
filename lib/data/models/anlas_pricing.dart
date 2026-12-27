/// NovelAI Anlas 计费公开常量（供 UI 展示预估费用与 [AnlasCalculator] 共享）
abstract final class AnlasPricing {
  /// Opus 免费像素数上限 (1024x1024)
  static const int opusFreeMaxPixels = 1024 * 1024;

  /// 每张精准参考图每张生成图片的附加费用 (V5 与 V4.5 均为 5 Anlas)
  static const int preciseReferenceCostPerImage = 5;

  /// Vibe Transfer 免费槽位上限 (前 4 张免生成附加费，第 5 张起每张每图 +2 Anlas)
  static const int vibeFreeSlotLimit = 4;

  /// 超出免费槽位后的 Vibe Transfer 每张每图附加费
  static const int vibeExtraSlotCostPerImage = 2;

  /// V4 / V4.5 原始图首次编码为 Vibe 的单次费用 (2 Anlas / 张)
  static const int vibeEncodeCostPerImage = 2;
}

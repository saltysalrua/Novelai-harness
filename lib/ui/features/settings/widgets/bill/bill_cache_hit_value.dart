import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

/// 账单页缓存命中率上报完整度
enum BillCacheReportStatus { complete, partial, unreported }

/// 账单页缓存命中率展示数据：未报告或部分报告的未报告部分按 0% 命中计入。
class BillCacheHitInfo {
  final String displayValue;
  final BillCacheReportStatus status;

  const BillCacheHitInfo({required this.displayValue, required this.status});

  bool get needsNotice => status != BillCacheReportStatus.complete;

  factory BillCacheHitInfo.fromUsage(TokenUsage usage) {
    if (usage.totalInput <= 0) {
      return const BillCacheHitInfo(
        displayValue: '-',
        status: BillCacheReportStatus.complete,
      );
    }
    final ratio = usage.cacheRead / usage.totalInput;
    final label = '${(ratio * 100).toStringAsFixed(1)}%';
    if (usage.cacheReadReported) {
      return BillCacheHitInfo(
        displayValue: label,
        status: BillCacheReportStatus.complete,
      );
    }
    return BillCacheHitInfo(
      displayValue: label,
      status: usage.cacheRead > 0
          ? BillCacheReportStatus.partial
          : BillCacheReportStatus.unreported,
    );
  }
}

/// 缓存命中率数值 + 右上角说明角标（桌面端悬停、移动端/桌面端点击均可查看原因）
class BillCacheHitValue extends StatelessWidget {
  final TokenUsage usage;
  final TextStyle textStyle;
  final double badgeSize;

  /// 在居中表格列中对称预留左右占位，确保纯数字本身严格居中对齐表头，不受右侧角标影响。
  final bool centerNumberWithBadge;

  const BillCacheHitValue({
    super.key,
    required this.usage,
    required this.textStyle,
    this.badgeSize = 11.5,
    this.centerNumberWithBadge = false,
  });

  static const double badgeGap = 2.0;

  @override
  Widget build(BuildContext context) {
    final info = BillCacheHitInfo.fromUsage(usage);
    final slotWidth = badgeGap + badgeSize;
    if (!info.needsNotice) {
      return Text(
        info.displayValue,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyle,
      );
    }

    final colors = context.colors;
    final l10n = context.l10n;
    final reason = switch (info.status) {
      BillCacheReportStatus.partial => l10n.billCacheHitPartialReason,
      BillCacheReportStatus.unreported => l10n.billCacheHitUnreportedReason,
      BillCacheReportStatus.complete => '',
    };
    final badgeColor = info.status == BillCacheReportStatus.partial
        ? colors.warning
        : colors.textMuted;

    return AppTooltip(
      message: reason,
      triggerMode: TooltipTriggerMode.tap,
      waitDuration: AppMotionDurations.tooltipTapDelay,
      showDuration: const Duration(seconds: 4),
      preferBelow: false,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (centerNumberWithBadge) SizedBox(width: slotWidth),
            Flexible(
              child: Text(
                info.displayValue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            const SizedBox(width: badgeGap),
            Icon(
              Icons.info_outline_rounded,
              size: badgeSize,
              color: badgeColor,
            ),
          ],
        ),
      ),
    );
  }
}

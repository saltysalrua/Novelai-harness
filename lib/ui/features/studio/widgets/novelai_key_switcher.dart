import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 解析 NovelAI API Key 展示名称（优先用户备注，留空回退为「账号 N」）。
String novelAiKeyDisplayName(
  AppLocalizations l10n,
  NovelAiApiKeyProfile profile,
  int index,
) {
  final custom = profile.name.trim();
  if (custom.isNotEmpty) return custom;
  return l10n.settingsApiKeyDefaultLabel(index + 1);
}

/// 弹出 NovelAI API Key 快捷切换面板：
/// - 宽屏桌面使用 [showAnchoredPopover] 原生外壳，无额外嵌套描边与硬分割线；
/// - 窄屏 / 移动端使用 [showAppBottomSheet] 从底部柔和滑出；
/// - 支持一键并发拉取全部账号的点数与 V5 体力，并实时回显在每行账号下方。
Future<void> showNovelAiKeySwitcher(
  BuildContext anchorContext, {
  required StudioViewModel viewModel,
  bool useBottomSheet = false,
  VoidCallback? onManageApiKeys,
}) async {
  AppTooltipCoordinator.dismissAll();
  if (useBottomSheet) {
    final l10n = anchorContext.l10n;
    final colors = anchorContext.colors;
    await showAppBottomSheet<void>(
      context: anchorContext,
      useRootNavigator: true,
      maxHeightFactor: 0.65,
      header: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final hasKeys = viewModel.config.effectiveNovelAiKeys.any(
            (k) => k.apiKey.trim().isNotEmpty,
          );
          return Row(
            children: [
              Expanded(
                child: AppIconLabel(
                  leading: Icon(
                    Icons.vpn_key_outlined,
                    size: 17,
                    color: colors.primary,
                  ),
                  label: l10n.dockSwitchApiKeyTitle,
                  gap: 8,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (hasKeys)
                AppAsyncIconButton(
                  key: const Key('key_switcher_refresh_all_button'),
                  isLoading: viewModel.isRefreshingAllAccounts,
                  icon: Icons.refresh_rounded,
                  size: 32,
                  iconSize: 16.5,
                  loadingIndicatorSize: 14,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.dockRefreshAllAccountsTooltip,
                  onPressed: viewModel.refreshAllAccountInfos,
                ),
            ],
          );
        },
      ),
      builder: (sheetContext) => _NovelAiKeySwitcherContent(
        viewModel: viewModel,
        isBottomSheet: true,
        onSelectKey: (id) {
          Navigator.of(sheetContext).pop();
          unawaited(viewModel.switchNovelAiKey(id));
        },
        onManageApiKeys: onManageApiKeys == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onManageApiKeys();
              },
      ),
    );
    return;
  }

  await showAnchoredPopover<void>(
    context: anchorContext,
    preferAbove: false,
    gap: 6,
    minWidth: 256,
    maxWidth: 308,
    maxHeight: 380,
    builder: (popoverContext) => _NovelAiKeySwitcherContent(
      viewModel: viewModel,
      isBottomSheet: false,
      onSelectKey: (id) {
        Navigator.of(popoverContext).pop();
        unawaited(viewModel.switchNovelAiKey(id));
      },
      onManageApiKeys: onManageApiKeys == null
          ? null
          : () {
              Navigator.of(popoverContext).pop();
              onManageApiKeys();
            },
    ),
  );
}

/// 只读导览预览：直接复用生产账号切换面板内容（屏蔽点击，零配置改动）。
class NovelAiKeySwitcherPreview extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool isBottomSheet;

  const NovelAiKeySwitcherPreview({
    super.key,
    required this.viewModel,
    this.isBottomSheet = false,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(
        child: _NovelAiKeySwitcherContent(
          viewModel: viewModel,
          isBottomSheet: isBottomSheet,
          onSelectKey: (_) {},
          onManageApiKeys: () {},
        ),
      ),
    );
  }
}

class _NovelAiKeySwitcherContent extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool isBottomSheet;
  final ValueChanged<String> onSelectKey;
  final VoidCallback? onManageApiKeys;

  const _NovelAiKeySwitcherContent({
    required this.viewModel,
    required this.isBottomSheet,
    required this.onSelectKey,
    this.onManageApiKeys,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final keys = viewModel.config.effectiveNovelAiKeys;
        final activeId = viewModel.config.effectiveActiveNovelAiKeyId;
        final hasValidKeys = keys.any((k) => k.apiKey.trim().isNotEmpty);

        return Padding(
          padding: isBottomSheet
              ? const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.mdLg,
                )
              : const EdgeInsets.all(AppSpacing.xsSm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isBottomSheet)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.sm,
                    AppSpacing.xxs,
                    AppSpacing.xxs,
                    AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.dockSwitchApiKeyTitle,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      if (hasValidKeys)
                        AppAsyncIconButton(
                          key: const Key('key_switcher_refresh_all_button'),
                          isLoading: viewModel.isRefreshingAllAccounts,
                          icon: Icons.refresh_rounded,
                          size: 26,
                          iconSize: 14.5,
                          loadingIndicatorSize: 12,
                          variant: AppIconButtonVariant.ghost,
                          tooltip: l10n.dockRefreshAllAccountsTooltip,
                          onPressed: viewModel.refreshAllAccountInfos,
                        ),
                    ],
                  ),
                ),
              if (keys.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.mdLg,
                  ),
                  child: Text(
                    l10n.dockApiKeyEmptyHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < keys.length; i++)
                          _KeySwitcherOptionRow(
                            key: ValueKey('nai_key_option_${keys[i].id}'),
                            label: novelAiKeyDisplayName(l10n, keys[i], i),
                            maskedKey: keys[i].maskedKey,
                            accountInfo: viewModel.accountInfoForKey(
                              keys[i].id,
                            ),
                            errorText: viewModel.accountErrorForKey(keys[i].id),
                            isSelected: keys[i].id == activeId,
                            isRefreshing: viewModel.isRefreshingAllAccounts,
                            isBottomSheet: isBottomSheet,
                            onTap: () => onSelectKey(keys[i].id),
                          ),
                      ],
                    ),
                  ),
                ),
              if (onManageApiKeys != null) ...[
                const SizedBox(height: AppSpacing.xsSm),
                _KeySwitcherActionRow(
                  icon: Icons.tune_rounded,
                  label: l10n.dockManageApiKeys,
                  isBottomSheet: isBottomSheet,
                  onTap: onManageApiKeys!,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _KeySwitcherOptionRow extends StatelessWidget {
  final String label;
  final String maskedKey;
  final NaiAccountInfo? accountInfo;
  final String? errorText;
  final bool isSelected;
  final bool isRefreshing;
  final bool isBottomSheet;
  final VoidCallback onTap;

  const _KeySwitcherOptionRow({
    super.key,
    required this.label,
    required this.maskedKey,
    required this.accountInfo,
    required this.errorText,
    required this.isSelected,
    required this.isRefreshing,
    required this.isBottomSheet,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final info = accountInfo;

    // 统一以 cardBackground 为底做实色混色，防止半透明插值发灰
    final baseBgColor = isSelected
        ? context.tintSurface(colors.primary, alpha: AppOpacity.selectedTint)
        : colors.cardBackground;
    final hoverBgColor = isSelected
        ? context.tintSurface(
            colors.primary,
            alpha: AppOpacity.selectedHoverTint,
          )
        : colors.mutedBackground;

    final Widget secondaryInfo;
    if (info != null) {
      secondaryInfo = Padding(
        padding: const EdgeInsets.only(top: 3),
        child: _SwitcherAccountInlineSummary(
          info: info,
          isBottomSheet: isBottomSheet,
        ),
      );
    } else if (isRefreshing) {
      secondaryInfo = Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: Center(
                child: AppMatrixDotLoader(
                  variant: AppMatrixDotVariant.orbit,
                  rounded: true,
                  dotSize: 1.5,
                  gap: 1.0,
                  activeColor: colors.primary,
                  baseColor: colors.primary.withValues(
                    alpha: AppOpacity.borderSubtle,
                  ),
                ),
              ),
            ),
            if (maskedKey.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.xsSm),
              Flexible(
                child: Text(
                  maskedKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoStyle(
                    fontSize: isBottomSheet ? 11.5 : 10.5,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    } else if (errorText != null && errorText!.isNotEmpty) {
      secondaryInfo = Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xxs),
        child: Text(
          l10n.settingsApiKeyFetchFailed,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: isBottomSheet ? 11.5 : 10.5,
            color: colors.error,
          ),
        ),
      );
    } else if (maskedKey.isNotEmpty) {
      secondaryInfo = Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Text(
          maskedKey,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.monoStyle(
            fontSize: isBottomSheet ? 11.5 : 10.5,
            color: colors.textMuted,
          ),
        ),
      );
    } else {
      secondaryInfo = const SizedBox.shrink();
    }

    return AppTactileSurface(
      tier: AppTactileTier.row,
      hapticTier: AppHapticTier.selection,
      onTap: onTap,
      backgroundColor: baseBgColor,
      hoverColor: hoverBgColor,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: EdgeInsets.symmetric(
        horizontal: isBottomSheet ? 12 : 8,
        vertical: isBottomSheet ? 10 : 7,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isBottomSheet ? 13.5 : 12.5,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? colors.primary : colors.textPrimary,
                  ),
                ),
                AnimatedSize(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.quick,
                  ),
                  curve: AppMotionCurves.smoothOut,
                  alignment: Alignment.topLeft,
                  child: secondaryInfo,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (isSelected)
            Icon(Icons.check_rounded, size: 15, color: colors.primary),
        ],
      ),
    );
  }
}

class _SwitcherAccountInlineSummary extends StatelessWidget {
  final NaiAccountInfo info;
  final bool isBottomSheet;

  const _SwitcherAccountInlineSummary({
    required this.info,
    required this.isBottomSheet,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final staminaColor = info.staminaPercent >= 80
        ? colors.success
        : info.staminaPercent >= 30
        ? colors.warning
        : colors.error;
    final fontSize = isBottomSheet ? 11.5 : 10.5;

    return Wrap(
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AppBadge(
          label: info.tierName,
          shape: AppBadgeShape.rounded,
          variant: AppBadgeVariant.primary,
          fontSize: isBottomSheet ? 10 : 9.5,
        ),
        Text(
          '${info.totalAnlas} Anlas',
          style: AppTheme.monoStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        Text(
          '${info.staminaPercent.toStringAsFixed(0)}%',
          style: AppTheme.monoStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: staminaColor,
          ),
        ),
      ],
    );
  }
}

class _KeySwitcherActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isBottomSheet;
  final VoidCallback onTap;

  const _KeySwitcherActionRow({
    required this.icon,
    required this.label,
    required this.isBottomSheet,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.row,
      hapticTier: AppHapticTier.light,
      onTap: onTap,
      backgroundColor: colors.cardBackground,
      hoverColor: colors.mutedBackground,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: EdgeInsets.symmetric(
        horizontal: isBottomSheet ? 12 : 8,
        vertical: isBottomSheet ? 10 : 7,
      ),
      child: AppIconLabel(
        leading: Icon(
          icon,
          size: isBottomSheet ? 16 : 14,
          color: colors.textSecondary,
        ),
        label: label,
        gap: 8,
        style: TextStyle(
          fontSize: isBottomSheet ? 13 : 12,
          fontWeight: FontWeight.w500,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

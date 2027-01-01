import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_banner_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';

/// 节点 6：动效实验室 A（图标切换 / 文本切换 / 数字弹出 / 成功勾选 / 错误晃动 / 流光 / 思考状态 / 点阵加载器）
class DeveloperMotionStatesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionStatesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionStatesShowcase> createState() =>
      _DeveloperMotionStatesShowcaseState();
}

class _DeveloperMotionStatesShowcaseState
    extends State<DeveloperMotionStatesShowcase> {
  static const List<IconData> _swapIcons = [
    Icons.play_arrow_rounded,
    Icons.pause_rounded,
    Icons.check_rounded,
    Icons.tune_rounded,
  ];
  static const int _swapTextCount = 4;
  static const int _thinkingStageCount = 4;

  final AppErrorShakeController _shakeController = AppErrorShakeController();
  final math.Random _random = math.Random();
  int _iconIndex = 0;
  int _textIndex = 0;
  int _numberValue = 1280;
  int _checkReplayKey = 0;
  int _thinkingIndex = 0;
  bool _shimmerEnabled = true;

  @override
  void didUpdateWidget(covariant DeveloperMotionStatesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _replayAll();
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _replayAll() {
    setState(() {
      _iconIndex = (_iconIndex + 1) % _swapIcons.length;
      _textIndex = (_textIndex + 1) % _swapTextCount;
      _numberValue = 1000 + _random.nextInt(8999);
      _checkReplayKey++;
      _thinkingIndex = (_thinkingIndex + 1) % _thinkingStageCount;
    });
    _shakeController.shake();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final swapTexts = <String>[
      l10n.devBoardSwapIdle,
      l10n.devBoardSwapQueued,
      l10n.devBoardSwapRendered,
      l10n.devBoardSwapSaved,
    ];
    final thinkingStages = <String>[
      l10n.devBoardThinkingComposition,
      l10n.devBoardThinkingTags,
      l10n.devBoardThinkingLighting,
      l10n.devBoardThinkingEngine,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 图标切换 + 文本切换
        Row(
          children: [
            Expanded(
              child: _MotionTile(
                title: 'AppIconSwap',
                actionLabel: l10n.devBoardActionToggle,
                onAction: () => setState(
                  () => _iconIndex = (_iconIndex + 1) % _swapIcons.length,
                ),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppIconSwap(
                      swapKey: _iconIndex,
                      child: Icon(
                        _swapIcons[_iconIndex],
                        size: 24,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MotionTile(
                title: 'AppTextSwap',
                actionLabel: l10n.devBoardActionToggle,
                onAction: () => setState(
                  () => _textIndex = (_textIndex + 1) % _swapTextCount,
                ),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppTextSwap(
                      text: swapTexts[_textIndex],
                      alignment: Alignment.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 数字跳入 + 成功勾选
        Row(
          children: [
            Expanded(
              child: _MotionTile(
                title: 'AppNumberPopIn',
                actionLabel: l10n.devBoardActionTrigger,
                onAction: () =>
                    setState(() => _numberValue = 1000 + _random.nextInt(8999)),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppNumberPopIn(
                      value: '$_numberValue',
                      staggerTrailingOnly: false,
                      style: AppTheme.monoStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MotionTile(
                title: 'AppSuccessCheck',
                actionLabel: l10n.devBoardActionReplay,
                onAction: () => setState(() => _checkReplayKey++),
                child: SizedBox(
                  height: 36,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppSuccessCheck(replayKey: _checkReplayKey, size: 24),
                      const SizedBox(width: AppSpacing.md),
                      AppSuccessCheck(
                        replayKey: _checkReplayKey,
                        size: 26,
                        showCircle: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 错误晃动
        _MotionTile(
          title: 'AppErrorShake (12-error-state-shake)',
          actionLabel: l10n.devBoardActionTrigger,
          onAction: _shakeController.shake,
          child: AppErrorShake(
            controller: _shakeController,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.errorSurface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: colors.error.withValues(
                    alpha: AppOpacity.borderActive,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: colors.error,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.devBoardErrorApiKeyInvalid,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 流光文本 + 思考状态
        _MotionTile(
          title: 'AppShimmerText & AppThinkingStatus',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() {
            _thinkingIndex = (_thinkingIndex + 1) % _thinkingStageCount;
          }),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppShimmerText(
                      text: l10n.devBoardShimmerText,
                      enabled: _shimmerEnabled,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppInlineLink(
                    label: _shimmerEnabled ? 'Pause' : 'Play',
                    onTap: () =>
                        setState(() => _shimmerEnabled = !_shimmerEnabled),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              AppThinkingStatus(
                status: thinkingStages[_thinkingIndex],
                shimmering: _shimmerEnabled,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 4x4 点阵加载器全 4 模式
        const DeveloperSectionLabel(title: 'AppMatrixDotLoader (4 Variants)'),
        Row(
          children: [
            for (final (variant, label) in const [
              (AppMatrixDotVariant.scan, 'scan'),
              (AppMatrixDotVariant.twinkle, 'twinkle'),
              (AppMatrixDotVariant.orbit, 'orbit'),
              (AppMatrixDotVariant.pulse, 'pulse'),
            ]) ...[
              if (variant != AppMatrixDotVariant.scan)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.smMd,
                    horizontal: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: context.surfaceBorder,
                  ),
                  child: Column(
                    children: [
                      AppMatrixDotLoader(
                        variant: variant,
                        dotSize: 3.0,
                        gap: 2.5,
                        rounded: variant == AppMatrixDotVariant.orbit,
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 节点 7：动效实验室 B（卡片自适应 / 面板揭示 / 宽缩显隐 / 交错揭示 / 悬停抬升 / 骨架揭示 / 进度条）
class DeveloperMotionRevealShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionRevealShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionRevealShowcase> createState() =>
      _DeveloperMotionRevealShowcaseState();
}

class _DeveloperMotionRevealShowcaseState
    extends State<DeveloperMotionRevealShowcase> {
  bool _cardExpanded = false;
  bool _panelVisible = true;
  bool _panelBlur = false;
  Alignment _panelAlignment = Alignment.topLeft;
  bool _morphVisible = true;
  bool _staggerVisible = true;
  int _staggerKey = 0;
  bool _skeletonLoaded = false;
  double _progress = 0.68;

  @override
  void didUpdateWidget(covariant DeveloperMotionRevealShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _cardExpanded = !_cardExpanded;
        _panelVisible = !_panelVisible;
        _morphVisible = !_morphVisible;
        _staggerVisible = true;
        _staggerKey++;
        _skeletonLoaded = !_skeletonLoaded;
        _progress = _progress >= 0.9
            ? 0.25
            : (_progress + 0.25).clamp(0.1, 1.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 卡片尺寸自适应
        _MotionTile(
          title: 'AppCardResize (01-card-resize)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _cardExpanded = !_cardExpanded),
          child: AppCardResize(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.smMd),
              decoration: BoxDecoration(
                color: colors.primaryTint,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _cardExpanded
                        ? l10n.devBoardCardExpandedTitle
                        : l10n.devBoardCardCompactTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                  if (_cardExpanded) ...[
                    const SizedBox(height: AppSpacing.xsSm),
                    Text(
                      l10n.devBoardCardExpandedDesc,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 条件面板滑动揭示
        _MotionTile(
          title: 'AppPanelReveal (07-panel-reveal)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _panelVisible = !_panelVisible),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xs,
                children: [
                  AppInlineLink(
                    label:
                        '${l10n.devBoardPanelRevealBlurToggle}: ${_panelBlur ? 'ON' : 'OFF'}',
                    onTap: () => setState(() => _panelBlur = !_panelBlur),
                  ),
                  AppInlineLink(
                    label: _panelAlignment == Alignment.topLeft
                        ? l10n.devBoardPanelRevealAlignTopLeft
                        : l10n.devBoardPanelRevealAlignTopCenter,
                    onTap: () => setState(() {
                      _panelAlignment = _panelAlignment == Alignment.topLeft
                          ? Alignment.topCenter
                          : Alignment.topLeft;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              AppPanelReveal(
                visible: _panelVisible,
                enableBlur: _panelBlur,
                alignment: _panelAlignment,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.smMd),
                  decoration: BoxDecoration(
                    color: colors.mutedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text(
                    l10n.devBoardPanelRevealBody,
                    style: TextStyle(fontSize: 12, color: colors.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 水平动态宽缩显隐
        _MotionTile(
          title: 'AppMorphVisibility',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _morphVisible = !_morphVisible),
          child: Row(
            children: [
              AppActionButton(
                label: 'Fixed',
                variant: AppActionButtonVariant.outlined,
                onPressed: () {},
              ),
              AppMorphVisibility(
                visible: _morphVisible,
                leadingGap: AppSpacing.sm,
                child: AppActionButton(
                  label: 'Morphing',
                  icon: Icons.download_rounded,
                  variant: AppActionButtonVariant.primary,
                  onPressed: () {},
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppActionButton(
                label: 'Sibling',
                variant: AppActionButtonVariant.tonal,
                onPressed: () {},
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 交错上升揭示
        _MotionTile(
          title: 'AppStaggerReveal (18-texts-reveal)',
          actionLabel: l10n.devBoardActionReplay,
          onAction: () => setState(() {
            _staggerVisible = true;
            _staggerKey++;
          }),
          child: Column(
            key: ValueKey<int>(_staggerKey),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.xs),
                  child: AppStaggerReveal(
                    index: i,
                    visible: _staggerVisible,
                    enableBlur: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.xsSm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.elevatedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.smMd),
                        border: context.surfaceBorder,
                      ),
                      child: Text(
                        'Stagger Item #${i + 1} · +${i * 40}ms',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 悬停抬升与回弹
        const DeveloperSectionLabel(
          title: 'AppHoverLift (11-avatar-group-hover)',
        ),
        Row(
          children: [
            for (final (icon, label) in const [
              (Icons.brush_rounded, 'Brush'),
              (Icons.auto_fix_high_rounded, 'Inpaint'),
              (Icons.hd_rounded, 'VSR'),
              (Icons.cloud_done_outlined, 'Sync'),
            ]) ...[
              if (icon != Icons.brush_rounded)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppHoverLift(
                  onTap: () {},
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.smMd,
                    ),
                    decoration: BoxDecoration(
                      color: colors.mutedBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: context.surfaceBorder,
                    ),
                    child: Column(
                      children: [
                        Icon(icon, size: 16, color: colors.primary),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 骨架屏揭示
        _MotionTile(
          title: 'AppSkeletonReveal (14-skeleton-reveal)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _skeletonLoaded = !_skeletonLoaded),
          child: AppSkeletonReveal(
            isLoaded: _skeletonLoaded,
            skeleton: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonBox(width: 140, height: 12),
                SizedBox(height: AppSpacing.xsSm),
                AppSkeletonBox(height: 10),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.devBoardSkeletonReadyTitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  l10n.devBoardSkeletonReadyDesc,
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 进度条（阈值确定态 + 不定态流光）
        DeveloperSectionLabel(
          title: 'AppProgressBar (${(_progress * 100).round()}%)',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconButton(
                icon: Icons.remove_rounded,
                tooltip: l10n.devBoardProgressDecrease,
                size: 22,
                variant: AppIconButtonVariant.outlined,
                onPressed: () => setState(
                  () => _progress = (_progress - 0.25).clamp(0.05, 1.0),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: l10n.devBoardProgressIncrease,
                size: 22,
                variant: AppIconButtonVariant.outlined,
                onPressed: () => setState(
                  () => _progress = (_progress + 0.25).clamp(0.05, 1.0),
                ),
              ),
            ],
          ),
        ),
        AppProgressBar(value: _progress, height: 6, useThresholdColors: true),
        const SizedBox(height: AppSpacing.sm),
        const AppProgressBar(height: 4),
      ],
    );
  }
}

/// 节点 8：全局浮层、弹窗、堆叠横幅、触感分级与设计令牌色卡
class DeveloperOverlaysTokensShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperOverlaysTokensShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperOverlaysTokensShowcase> createState() =>
      _DeveloperOverlaysTokensShowcaseState();
}

class _DeveloperOverlaysTokensShowcaseState
    extends State<DeveloperOverlaysTokensShowcase> {
  final AppBannerController _bannerController = AppBannerController();
  int _bannerSeq = 0;
  bool _hasSeededInitialBanner = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasSeededInitialBanner) {
      _hasSeededInitialBanner = true;
      _pushDemoBanner();
    }
  }

  @override
  void didUpdateWidget(covariant DeveloperOverlaysTokensShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pushDemoBanner(stableId: 'dev_board_replay_banner');
      });
    }
  }

  @override
  void dispose() {
    _bannerController.dispose();
    super.dispose();
  }

  void _pushDemoBanner({String? stableId}) {
    _bannerSeq++;
    const tones = AppToastTone.values;
    final tone = tones[(_bannerSeq - 1) % tones.length];
    _bannerController.push(
      id: stableId,
      title: 'Banner #$_bannerSeq',
      message: context.l10n.devBoardBannerStackHint,
      tone: tone,
      autoDismiss: null,
    );
  }

  void _showBoardToast(
    String message, {
    AppToastTone tone = AppToastTone.info,
  }) {
    showAppToast(context, message: message, tone: tone);
  }

  Future<void> _openConfirmDialog({required bool isDestructive}) async {
    final l10n = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: isDestructive
          ? l10n.devBoardConfirmDestructiveTitle
          : l10n.devBoardConfirmStandardTitle,
      message: l10n.devBoardConfirmMessage,
      confirmLabel: isDestructive
          ? l10n.devBoardConfirmDelete
          : l10n.devBoardConfirmOk,
      isDestructive: isDestructive,
    );
    if (!mounted || ok == null) return;
    _showBoardToast(
      ok ? l10n.devBoardToastConfirmed : l10n.devBoardToastCancelled,
      tone: ok ? AppToastTone.success : AppToastTone.info,
    );
  }

  Future<void> _openPromptDialog() async {
    final l10n = context.l10n;
    final result = await showAppModalDialog<String>(
      context: context,
      builder: (_) => AppPromptDialog(
        title: l10n.devBoardInputDialogTitle,
        initialValue: 'SaltToast',
        hintText: l10n.devBoardInputDialogHint,
        icon: Icons.edit_outlined,
      ),
    );
    if (!mounted || result == null) return;
    _showBoardToast(
      l10n.devBoardToastInputValue(result),
      tone: AppToastTone.success,
    );
  }

  Future<void> _openBottomSheet() async {
    await showAppBottomSheet<void>(
      context: context,
      header: Text(
        'AppBottomSheet',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: context.colors.textPrimary,
        ),
      ),
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sheetCtx.l10n.devBoardBottomSheetDesc,
              style: TextStyle(
                fontSize: 13,
                color: sheetCtx.colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppActionButton(
              label: sheetCtx.l10n.devBoardBottomSheetClose,
              variant: AppActionButtonVariant.primary,
              onPressed: () => Navigator.of(sheetCtx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openColorPicker() async {
    final picked = await AppColorPickerDialog.show(
      context,
      initialColor: context.colors.primary,
      title: 'AppColorPickerDialog',
    );
    if (!mounted || picked == null) return;
    final hex = picked
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .substring(2)
        .toUpperCase();
    _showBoardToast(
      context.l10n.devBoardToastColorPicked(hex),
      tone: AppToastTone.info,
    );
  }

  void _openContextMenu(TapUpDetails details) {
    final l10n = context.l10n;
    showAppContextMenu(
      context,
      position: details.globalPosition,
      actions: [
        ContextMenuItem(
          icon: Icons.copy_rounded,
          label: l10n.devBoardMenuCopyItem,
          onTap: () => _showBoardToast(l10n.devBoardToastCopyTriggered),
        ),
        ContextMenuItem(
          icon: Icons.play_arrow_rounded,
          label: l10n.devBoardMenuRunAction,
          onTap: () => _showBoardToast(
            l10n.devBoardToastActionDone,
            tone: AppToastTone.success,
          ),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          icon: Icons.delete_outline_rounded,
          label: l10n.devBoardMenuDeleteSample,
          isDestructive: true,
          onTap: () => _showBoardToast(
            l10n.devBoardToastDangerTriggered,
            tone: AppToastTone.warning,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppToast & UndoToast'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppActionButton(
              label: 'Info',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => _showBoardToast(
                l10n.devBoardToastInfoSample,
                tone: AppToastTone.info,
              ),
            ),
            AppActionButton(
              label: 'Success',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => _showBoardToast(
                l10n.devBoardToastSuccessSample,
                tone: AppToastTone.success,
              ),
            ),
            AppActionButton(
              label: 'Warning',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => _showBoardToast(
                l10n.devBoardToastWarningSample,
                tone: AppToastTone.warning,
              ),
            ),
            AppActionButton(
              label: 'Error',
              variant: AppActionButtonVariant.danger,
              onPressed: () => _showBoardToast(
                l10n.devBoardToastErrorSample,
                tone: AppToastTone.error,
              ),
            ),
            AppActionButton(
              label: 'Undo (5s)',
              icon: Icons.undo_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => showUndoToast(
                context,
                message: l10n.devBoardToastRemovedSample,
                onUndo: () {
                  if (mounted) {
                    _showBoardToast(
                      l10n.devBoardToastUndoDelete,
                      tone: AppToastTone.success,
                    );
                  }
                },
                onCommit: () {},
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(
          title: 'Dialogs, BottomSheet & ContextMenu',
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppActionButton(
              label: 'Confirm',
              variant: AppActionButtonVariant.outlined,
              onPressed: () =>
                  unawaited(_openConfirmDialog(isDestructive: false)),
            ),
            AppActionButton(
              label: 'Danger Confirm',
              variant: AppActionButtonVariant.danger,
              onPressed: () =>
                  unawaited(_openConfirmDialog(isDestructive: true)),
            ),
            AppActionButton(
              label: 'Prompt',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openPromptDialog()),
            ),
            AppActionButton(
              label: 'BottomSheet',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openBottomSheet()),
            ),
            AppActionButton(
              label: 'ColorPicker',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openColorPicker()),
            ),
            GestureDetector(
              onTapUp: _openContextMenu,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xsSm,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryTint,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  'ContextMenu',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        DeveloperSectionLabel(
          title: 'AppBannerStack (32-banner-stacking)',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppInlineLink(
                label: l10n.devBoardActionPushBanner,
                icon: Icons.add_rounded,
                onTap: _pushDemoBanner,
              ),
              const SizedBox(width: AppSpacing.sm),
              AppInlineLink(
                label: l10n.devBoardActionClearBanners,
                onTap: _bannerController.clear,
              ),
            ],
          ),
        ),
        AppBannerStack(
          controller: _bannerController,
          width: double.infinity,
          itemExtent: 58,
          stackFromTop: true,
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppHaptics'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (tier, label) in const [
              (AppHapticTier.selection, 'Selection'),
              (AppHapticTier.light, 'Light'),
              (AppHapticTier.medium, 'Medium'),
              (AppHapticTier.heavy, 'Heavy'),
            ])
              AppActionButton(
                label: label,
                variant: AppActionButtonVariant.tonal,
                hapticTier: tier,
                onPressed: () => AppHaptics.trigger(tier),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'Theme Tokens (Colors & Radius)'),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          children: [
            for (final (label, color) in [
              ('primary', colors.primary),
              ('success', colors.success),
              ('warning', colors.warning),
              ('error', colors.error),
              ('coral', colors.coral),
              ('artist', colors.tagArtist),
              ('char', colors.tagCharacter),
              ('copy', colors.tagCopyright),
              ('meta', colors.tagMeta),
            ])
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.smMd),
                  border: context.surfaceBorder,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      label,
                      style: AppTheme.monoStyle(
                        fontSize: 10.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MotionTile extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback onAction;
  final Widget child;

  const _MotionTile({
    required this.title,
    required this.actionLabel,
    required this.onAction,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.smMd),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: context.surfaceBorder,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              AppInlineLink(label: actionLabel, onTap: onAction),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      ),
    );
  }
}

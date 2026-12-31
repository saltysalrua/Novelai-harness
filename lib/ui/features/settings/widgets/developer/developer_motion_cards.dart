import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_banner_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_expressive_button_group.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_liquid_merge_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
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
  static const List<String> _swapTexts = ['待命', '排队中…', '渲染完成', '已保存到本地'];
  static const List<String> _thinkingStages = [
    '分析画面构图与景深…',
    '检索 Danbooru 角色标签…',
    '优化光影与色彩权重…',
    '调度生成引擎…',
  ];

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
      _textIndex = (_textIndex + 1) % _swapTexts.length;
      _numberValue = 1000 + _random.nextInt(8999);
      _checkReplayKey++;
      _thinkingIndex = (_thinkingIndex + 1) % _thinkingStages.length;
    });
    _shakeController.shake();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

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
                  () => _textIndex = (_textIndex + 1) % _swapTexts.length,
                ),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppTextSwap(
                      text: _swapTexts[_textIndex],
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
                      'API Key 校验未通过',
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
            _thinkingIndex = (_thinkingIndex + 1) % _thinkingStages.length;
          }),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppShimmerText(
                      text: 'ShaderMask 持续流光扫掠…',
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
                status: _thinkingStages[_thinkingIndex],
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
                    border: Border.all(color: colors.borderSubtle),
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
                    _cardExpanded ? '展开态容器（300ms smoothOut）' : '紧凑态容器',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                  if (_cardExpanded) ...[
                    const SizedBox(height: AppSpacing.xsSm),
                    Text(
                      '自动测量新旧高度并平滑过渡，适配动态详情卡片与状态栏展开。',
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
          child: AppPanelReveal(
            visible: _panelVisible,
            enableBlur: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.smMd),
              decoration: BoxDecoration(
                color: colors.mutedBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Text(
                '高度裁剪 + 位移 + 轻模糊同步揭示',
                style: TextStyle(fontSize: 12, color: colors.textPrimary),
              ),
            ),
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
                        border: Border.all(color: colors.borderSubtle),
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
                      border: Border.all(color: colors.borderDefault),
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
                  '真实数据已就绪',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '交叉溶解 + 轻模糊过渡完成并释放骨架 Ticker',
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
                tooltip: '减少进度',
                size: 22,
                variant: AppIconButtonVariant.outlined,
                onPressed: () => setState(
                  () => _progress = (_progress - 0.25).clamp(0.05, 1.0),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: '增加进度',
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
        const SizedBox(height: AppSpacing.md),
        _ExpressiveGlassLab(triggerAllEpoch: widget.triggerAllEpoch),
      ],
    );
  }
}

/// 液态玻璃折射 + M3E 推挤按钮组 + 果冻双弹簧滑块一体化交互演示卡
class _ExpressiveGlassLab extends StatefulWidget {
  final int triggerAllEpoch;

  const _ExpressiveGlassLab({required this.triggerAllEpoch});

  @override
  State<_ExpressiveGlassLab> createState() => _ExpressiveGlassLabState();
}

class _ExpressiveGlassLabState extends State<_ExpressiveGlassLab> {
  final ScrollController _adaptiveScrollController = ScrollController();
  int _selectedToolIndex = 0;
  int _selectedPillIndex = 0;
  bool _mergeExpanded = true;
  bool _scrolledDown = false;

  @override
  void dispose() {
    _adaptiveScrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _ExpressiveGlassLab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _selectedToolIndex = (_selectedToolIndex + 1) % 4;
        _selectedPillIndex = (_selectedPillIndex + 1) % 3;
        _mergeExpanded = !_mergeExpanded;
      });
      unawaited(_toggleAdaptiveScroll());
    }
  }

  Future<void> _toggleAdaptiveScroll() async {
    if (!_adaptiveScrollController.hasClients) return;
    _scrolledDown = !_scrolledDown;
    final target = _scrolledDown ? 72.0 : 0.0;
    await AppMotion.scrollTo(
      _adaptiveScrollController,
      target,
      context: context,
      duration: AppMotionDurations.medium,
      curve: AppMotionCurves.decelerate,
    );
  }

  Future<void> _openLiquidMenuPopover(BuildContext anchorContext) async {
    await showAnchoredPopover<void>(
      context: anchorContext,
      preferAbove: false,
      alignRight: true,
      gap: AppSpacing.xs,
      minWidth: 168,
      maxWidth: 184,
      maxHeight: 220,
      builder: (popoverContext) {
        final colors = popoverContext.colors;
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (icon, label) in const [
                (Icons.search_rounded, '检索记录'),
                (Icons.tune_rounded, '光学参数'),
                (Icons.auto_awesome_rounded, '重播动效'),
                (Icons.settings_outlined, '外观设置'),
              ])
                InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.smMd),
                  onTap: () => Navigator.of(popoverContext).pop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 15, color: colors.textSecondary),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'MaterialGlass · LiquidMerge & ExpressiveGroup',
          trailing: AppInlineLink(
            label: _mergeExpanded ? '融回' : '吐出',
            onTap: () => setState(() => _mergeExpanded = !_mergeExpanded),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Container(
            height: 112,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.primaryTint,
                  colors.elevatedBackground,
                  colors.primary.withValues(alpha: AppOpacity.tintStrong),
                ],
              ),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _ExpressiveLabDotPainter(
                      dotColor: colors.primary.withValues(
                        alpha: AppOpacity.borderActive,
                      ),
                    ),
                  ),
                ),
                AppLiquidMergeDock(
                  expanded: _mergeExpanded,
                  direction: AxisDirection.right,
                  gap: AppSpacing.sm,
                  surface: AppFloatingDockSurface.glassDock,
                  primaryPadding: const EdgeInsets.all(AppSpacing.xsSm),
                  secondaryPadding: const EdgeInsets.all(AppSpacing.xsSm),
                  primary: AppExpressiveButtonGroup(
                    height: 38.0,
                    gap: AppSpacing.xs,
                    restingRadius: AppRadius.pill,
                    items: [
                      for (final (idx, icon, label) in const [
                        (0, Icons.auto_awesome_rounded, '创作'),
                        (1, Icons.tune_rounded, '参数'),
                        (2, Icons.brush_rounded, '修复'),
                        (3, Icons.collections_outlined, '画廊'),
                      ])
                        AppExpressiveGroupItem(
                          width: 44.0,
                          isSelected: _selectedToolIndex == idx,
                          tooltip: label,
                          onTap: () => setState(() => _selectedToolIndex = idx),
                          child: Icon(
                            icon,
                            size: 18,
                            color: _selectedToolIndex == idx
                                ? colors.primary
                                : colors.textPrimary,
                          ),
                        ),
                    ],
                  ),
                  secondary: AppIconButton(
                    icon: Icons.add_rounded,
                    tooltip: '快捷生成',
                    size: 38,
                    iconSize: 20,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.primary,
                    onPressed: () =>
                        setState(() => _mergeExpanded = !_mergeExpanded),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'Adaptive Glass Chrome & Liquid Popover',
          trailing: AppInlineLink(
            label: _scrolledDown ? '回到顶部' : '滚入玻璃',
            onTap: () => unawaited(_toggleAdaptiveScroll()),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Container(
            height: 148,
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: AppScrollGlassTracker(
              fadeDistance: 44.0,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SingleChildScrollView(
                    controller: _adaptiveScrollController,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.smMd,
                      AppSpacing.xxl + AppSpacing.xl,
                      AppSpacing.smMd,
                      AppSpacing.smMd,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          height: 82,
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                colors.primary.withValues(
                                  alpha: AppOpacity.borderActive,
                                ),
                                colors.primaryTint,
                                colors.elevatedBackground,
                              ],
                            ),
                          ),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Text(
                              '上滑覆盖顶栏，右上按钮自动浮现液态玻璃托底',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.smMd,
                          ),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: colors.elevatedBackground,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Text(
                            '点击右上 ⋮ 演示锚点液态生长与内容离焦聚焦',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: AppSpacing.xsSm,
                    right: AppSpacing.sm,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppAdaptiveGlassChrome(
                          radius: AppRadius.pill,
                          opticalHeight: 32.0,
                          child: AppIconButton(
                            icon: Icons.add_rounded,
                            tooltip: '滚动演示',
                            size: 32,
                            iconSize: 17,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.ghost,
                            onPressed: () => unawaited(_toggleAdaptiveScroll()),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        AppAdaptiveGlassChrome(
                          radius: AppRadius.pill,
                          opticalHeight: 32.0,
                          child: Builder(
                            builder: (menuAnchorCtx) => AppIconButton(
                              icon: Icons.more_vert_rounded,
                              tooltip: '液态玻璃菜单',
                              size: 32,
                              iconSize: 17,
                              radius: AppRadius.pill,
                              variant: AppIconButtonVariant.ghost,
                              onPressed: () => unawaited(
                                _openLiquidMenuPopover(menuAnchorCtx),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          selectedValue: _selectedPillIndex,
          variant: AppPillVariant.soft,
          expand: true,
          items: const [
            AppSegmentedItem(value: 0, label: '清透'),
            AppSegmentedItem(value: 1, label: '平衡'),
            AppSegmentedItem(value: 2, label: '磨砂'),
          ],
          onValueChanged: (v) => setState(() => _selectedPillIndex = v),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        SizedBox(
          height: 36,
          child: AppPageStack(
            index: _selectedPillIndex,
            itemCount: 3,
            itemBuilder: (context, index) {
              final label = switch (index) {
                0 => '清透挡 · 拖拽上方滑块体验连续液态拉伸与吸附',
                1 => '平衡挡 · 切换页签同步触发微景深玻璃聚焦转场',
                _ => '磨砂挡 · 全部动效自动适配减弱动态效果偏好',
              };
              return Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ExpressiveLabDotPainter extends CustomPainter {
  final Color dotColor;

  const _ExpressiveLabDotPainter({required this.dotColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    const step = 18.0;
    for (var y = step * 0.5; y < size.height; y += step) {
      for (var x = step * 0.5; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 2.4, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ExpressiveLabDotPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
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

  @override
  void initState() {
    super.initState();
    _pushDemoBanner();
  }

  @override
  void didUpdateWidget(covariant DeveloperOverlaysTokensShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _pushDemoBanner(stableId: 'dev_board_replay_banner');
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
      message: '32-banner-stacking · 悬停可展开队列',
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
    final ok = await showAppConfirmDialog(
      context,
      title: isDestructive ? '破坏性操作确认' : '标准确认弹窗',
      message: '演示 AppConfirmDialog 与 06-modal 缩放淡入动效。',
      confirmLabel: isDestructive ? '确认删除' : '确定',
      isDestructive: isDestructive,
    );
    if (!mounted || ok == null) return;
    _showBoardToast(
      ok ? '已点击确认' : '已取消',
      tone: ok ? AppToastTone.success : AppToastTone.info,
    );
  }

  Future<void> _openPromptDialog() async {
    final result = await showAppModalDialog<String>(
      context: context,
      builder: (_) => const AppPromptDialog(
        title: '单行输入弹窗',
        initialValue: 'NovelAI Harness',
        hintText: '留空提交可触发错误晃动',
        icon: Icons.edit_outlined,
      ),
    );
    if (!mounted || result == null) return;
    _showBoardToast('输入值: $result', tone: AppToastTone.success);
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
              '自适应高度底部弹层，顶部 AppRadius.xl 圆角与平滑面板曲线。',
              style: TextStyle(
                fontSize: 13,
                color: sheetCtx.colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppActionButton(
              label: '关闭弹层',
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
    _showBoardToast('已选颜色 #$hex', tone: AppToastTone.info);
  }

  void _openContextMenu(TapUpDetails details) {
    showAppContextMenu(
      context,
      position: details.globalPosition,
      actions: [
        ContextMenuItem(
          icon: Icons.copy_rounded,
          label: '复制项目',
          onTap: () => _showBoardToast('触发复制'),
        ),
        ContextMenuItem(
          icon: Icons.play_arrow_rounded,
          label: '执行操作',
          onTap: () => _showBoardToast('操作已完成', tone: AppToastTone.success),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          icon: Icons.delete_outline_rounded,
          label: '删除示例',
          isDestructive: true,
          onTap: () => _showBoardToast('触发危险动作', tone: AppToastTone.warning),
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
              onPressed: () =>
                  _showBoardToast('Info Toast · 信息提示', tone: AppToastTone.info),
            ),
            AppActionButton(
              label: 'Success',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => _showBoardToast(
                'Success Toast · 操作成功',
                tone: AppToastTone.success,
              ),
            ),
            AppActionButton(
              label: 'Warning',
              variant: AppActionButtonVariant.outlined,
              onPressed: () => _showBoardToast(
                'Warning Toast · 注意检查',
                tone: AppToastTone.warning,
              ),
            ),
            AppActionButton(
              label: 'Error',
              variant: AppActionButtonVariant.danger,
              onPressed: () => _showBoardToast(
                'Error Toast · 请求失败',
                tone: AppToastTone.error,
              ),
            ),
            AppActionButton(
              label: 'Undo (5s)',
              icon: Icons.undo_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => showUndoToast(
                context,
                message: '已移除示例项目',
                onUndo: () {
                  if (mounted) {
                    _showBoardToast('已撤回删除', tone: AppToastTone.success);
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
                  border: Border.all(color: colors.borderSubtle),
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
        border: Border.all(color: colors.borderSubtle),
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

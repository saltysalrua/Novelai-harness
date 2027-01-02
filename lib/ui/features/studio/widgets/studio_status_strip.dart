import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/novelai_key_switcher.dart';

/// 账号 / 点数 / V5 体力 / ComfyUI 状态条呈现形态
enum StudioStatusStripVariant {
  /// 窄屏/生成坞内嵌卡片条（允许窄宽折行）
  dock,

  /// 桌面标题栏紧凑单行胶囊（位于窗口控制三键左侧）
  titleBar,
}

/// 统一账号与后端状态条 (账号等级/Anlas/V5 体力 或 ComfyUI 连接状态 + 切换/刷新按钮)
class StudioStatusStrip extends StatefulWidget {
  final StudioViewModel viewModel;
  final StudioStatusStripVariant variant;
  final bool compact;
  final VoidCallback? onOpenApiKeySettings;

  const StudioStatusStrip({
    super.key,
    required this.viewModel,
    this.variant = StudioStatusStripVariant.dock,
    this.compact = false,
    this.onOpenApiKeySettings,
  });

  @override
  State<StudioStatusStrip> createState() => _StudioStatusStripState();
}

class _StudioStatusStripState extends State<StudioStatusStrip> {
  late final ValueNotifier<bool> _isV5ModelNotifier;
  late Listenable _listenable;

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel,
    _isV5ModelNotifier,
    widget.viewModel.comfyUi,
  ]);

  void _onWorkbenchChanged() {
    final nextIsV5 = widget.viewModel.params.model.isV5;
    if (_isV5ModelNotifier.value != nextIsV5) {
      _isV5ModelNotifier.value = nextIsV5;
    }
  }

  @override
  void initState() {
    super.initState();
    _isV5ModelNotifier = ValueNotifier<bool>(
      widget.viewModel.params.model.isV5,
    );
    widget.viewModel.workbench.addListener(_onWorkbenchChanged);
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant StudioStatusStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      oldWidget.viewModel.workbench.removeListener(_onWorkbenchChanged);
      widget.viewModel.workbench.addListener(_onWorkbenchChanged);
      _isV5ModelNotifier.value = widget.viewModel.params.model.isV5;
      _listenable = _buildListenable();
    }
  }

  @override
  void dispose() {
    widget.viewModel.workbench.removeListener(_onWorkbenchChanged);
    _isV5ModelNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final viewModel = widget.viewModel;
        final info = viewModel.accountInfo;

        return switch (widget.variant) {
          StudioStatusStripVariant.titleBar =>
            viewModel.isComfyUiMode
                ? _TitleBarComfyChip(viewModel: viewModel)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _TitleBarKeySwitchChip(
                        viewModel: viewModel,
                        onOpenApiKeySettings: widget.onOpenApiKeySettings,
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      info == null
                          ? _TitleBarEmptyAccountChip(viewModel: viewModel)
                          : _TitleBarAccountChip(
                              viewModel: viewModel,
                              info: info,
                            ),
                    ],
                  ),
          StudioStatusStripVariant.dock => _DockStatusContainer(
            child: viewModel.isComfyUiMode
                ? _DockComfyStatusRow(
                    viewModel: viewModel,
                    compact: widget.compact,
                  )
                : (info == null
                      ? _DockEmptyAccountRow(
                          viewModel: viewModel,
                          compact: widget.compact,
                          onOpenApiKeySettings: widget.onOpenApiKeySettings,
                        )
                      : _DockAccountStatusRow(
                          viewModel: viewModel,
                          info: info,
                          compact: widget.compact,
                          onOpenApiKeySettings: widget.onOpenApiKeySettings,
                        )),
          ),
        };
      },
    );
  }
}

/// 桌面标题栏扁平可点交互热区（默认无边框融于顶栏，Hover 浮现柔和语义底色，整块点击即刷新）
///
/// 全部段内图文统一采用相同行高 (`12 * 1.5 = 18px`) 的 [Text.rich] 排布：
/// 文本共享原生 alphabetic 基线，徽标/圆点/环形体力仪/刷新图标一律经
/// `PlaceholderAlignment.middle` 锚定字体真实光学中轴，兼顾动态宽缩显隐与像素级对齐。
class _TitleBarInteractiveChip extends StatefulWidget {
  final Widget Function(BuildContext context, TextStyle baseStyle)
  contentBuilder;
  final bool isLoading;
  final String tooltip;
  final VoidCallback onRefresh;

  const _TitleBarInteractiveChip({
    required this.contentBuilder,
    required this.isLoading,
    required this.tooltip,
    required this.onRefresh,
  });

  @override
  State<_TitleBarInteractiveChip> createState() =>
      _TitleBarInteractiveChipState();
}

class _TitleBarInteractiveChipState extends State<_TitleBarInteractiveChip> {
  bool _isHovered = false;

  @override
  void didUpdateWidget(covariant _TitleBarInteractiveChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isLoading && _isHovered) {
      _isHovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isMacOs = context.isMacPlatform;
    final effectiveHovered = _isHovered && !widget.isLoading;
    final refreshColor = effectiveHovered
        ? colors.textPrimary
        : colors.textMuted.withValues(alpha: AppOpacity.mutedHoverStrong);
    final baseStyle = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 12,
      height: 1.5,
      leadingDistribution: TextLeadingDistribution.even,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: colors.textPrimary,
    );

    final chip = MouseRegion(
      cursor: widget.isLoading
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) {
        if (!widget.isLoading && !_isHovered) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (_isHovered) setState(() => _isHovered = false);
      },
      child: AppTactilePressable(
        tier: AppTactileTier.button,
        hapticTier: AppHapticTier.light,
        enabled: !widget.isLoading,
        onTap: widget.isLoading ? null : widget.onRefresh,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          height: isMacOs ? 26 : 30,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // 保持同色相零透明起点，避免与 Colors.transparent (透明黑) 插值产生发灰闪烁
            color: effectiveHovered
                ? colors.mutedBackground
                : colors.mutedBackground.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              widget.contentBuilder(context, baseStyle),
              Text.rich(
                TextSpan(
                  style: baseStyle,
                  children: [
                    const TextSpan(text: '\u200B'),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.sm),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: Center(
                            child: AppIconSwap(
                              swapKey: widget.isLoading ? 'loading' : 'refresh',
                              duration: AppMotionDurations.fast,
                              enableBlur: false,
                              child: widget.isLoading
                                  ? SizedBox(
                                      key: const ValueKey('loading'),
                                      width: 12,
                                      height: 12,
                                      child: Center(
                                        child: AppMatrixDotLoader(
                                          variant: AppMatrixDotVariant.orbit,
                                          rounded: true,
                                          dotSize: 1.8,
                                          gap: 1.2,
                                          activeColor: colors.primary,
                                          baseColor: colors.primary.withValues(
                                            alpha: AppOpacity.borderSubtle,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      Icons.refresh_rounded,
                                      key: const ValueKey('refresh'),
                                      size: 13.5,
                                      color: refreshColor,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                softWrap: false,
              ),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      button: true,
      enabled: !widget.isLoading,
      label: widget.tooltip,
      child: _wrapTooltipIfOverlayPresent(
        context,
        message: widget.tooltip,
        child: chip,
      ),
    );
  }
}

/// 标题栏：扁平融合 NovelAI API Key 快速切换按钮
///
/// 存在多 Key 或当前 Key 已命名时展示「账号名 + 下拉箭头」紧凑热区，
/// 单一默认 Key 时收拢为轻量切换图标，与右侧点数/体力刷新条保持同高同圆角。
class _TitleBarKeySwitchChip extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onOpenApiKeySettings;

  const _TitleBarKeySwitchChip({
    required this.viewModel,
    this.onOpenApiKeySettings,
  });

  @override
  State<_TitleBarKeySwitchChip> createState() => _TitleBarKeySwitchChipState();
}

class _TitleBarKeySwitchChipState extends State<_TitleBarKeySwitchChip> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isMacOs = context.isMacPlatform;
    final keys = widget.viewModel.config.effectiveNovelAiKeys;
    final activeId = widget.viewModel.config.effectiveActiveNovelAiKeyId;
    final activeIndex = keys.indexWhere((k) => k.id == activeId);
    final activeProfile = activeIndex >= 0
        ? keys[activeIndex]
        : (keys.isNotEmpty ? keys.first : null);
    final showLabel =
        activeProfile != null &&
        (keys.length > 1 || activeProfile.name.trim().isNotEmpty);
    final labelText = showLabel
        ? novelAiKeyDisplayName(
            l10n,
            activeProfile,
            activeIndex >= 0 ? activeIndex : 0,
          )
        : '';
    final fgColor = _isHovered ? colors.textPrimary : colors.textSecondary;

    return Builder(
      builder: (triggerContext) {
        final chip = MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) {
            if (!_isHovered) setState(() => _isHovered = true);
          },
          onExit: (_) {
            if (_isHovered) setState(() => _isHovered = false);
          },
          child: AppTactilePressable(
            tier: AppTactileTier.button,
            hapticTier: AppHapticTier.light,
            onTap: () => showNovelAiKeySwitcher(
              triggerContext,
              viewModel: widget.viewModel,
              onManageApiKeys: widget.onOpenApiKeySettings,
            ),
            child: AnimatedContainer(
              key: const Key('titlebar_nai_key_switch_button'),
              duration: AppMotion.resolveDuration(
                triggerContext,
                AppMotionDurations.quick,
              ),
              curve: AppMotionCurves.smoothOut,
              height: isMacOs ? 26 : 30,
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? AppSpacing.sm : AppSpacing.mdLg / 2,
              ),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _isHovered
                    ? colors.mutedBackground
                    : colors.mutedBackground.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: showLabel
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.swap_horiz_rounded,
                          size: 14,
                          color: fgColor,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 92),
                          child: Text(
                            labelText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                              leadingDistribution: TextLeadingDistribution.even,
                              color: fgColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 14,
                          color: colors.textMuted,
                        ),
                      ],
                    )
                  : Icon(Icons.swap_horiz_rounded, size: 14.5, color: fgColor),
            ),
          ),
        );

        return Semantics(
          container: true,
          button: true,
          label: l10n.dockSwitchApiKeyTooltip,
          child: _wrapTooltipIfOverlayPresent(
            triggerContext,
            message: l10n.dockSwitchApiKeyTooltip,
            child: chip,
          ),
        );
      },
    );
  }
}

/// 仅当存在祖先 [Overlay] 时包裹 [Tooltip]（macOS 根级标题栏挂载在 Navigator 之外，
/// 无 Overlay 祖先，避免触发 `No Overlay widget found` 且不引入双层嵌套 Overlay）。
Widget _wrapTooltipIfOverlayPresent(
  BuildContext context, {
  required String message,
  required Widget child,
}) {
  if (Overlay.maybeOf(context) == null) {
    return child;
  }
  return AppTooltip(
    triggerMode: TooltipTriggerMode.longPress,
    message: message,
    waitDuration: AppMotionDurations.verySlow,
    excludeFromSemantics: true,
    child: child,
  );
}

/// 标题栏微点分隔符（替代生硬竖线）
class _TitleBarDotSeparator extends StatelessWidget {
  const _TitleBarDotSeparator();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.mdLg / 2),
      child: Container(
        width: 3,
        height: 3,
        decoration: BoxDecoration(
          color: context.colors.textMuted.withValues(alpha: AppOpacity.half),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// 标题栏：扁平融合账号状态条（柔色无框等级标 + 等宽数字点数 + 动态显隐环形体力仪）
class _TitleBarAccountChip extends StatelessWidget {
  final StudioViewModel viewModel;
  final NaiAccountInfo info;

  const _TitleBarAccountChip({required this.viewModel, required this.info});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final showStamina = viewModel.params.model.isV5;
    final percent = (info.staminaPercent / 100.0).clamp(0.0, 1.0);
    final staminaColor = info.staminaPercent >= 80
        ? colors.success
        : info.staminaPercent >= 30
        ? colors.warning
        : colors.error;

    return _TitleBarInteractiveChip(
      isLoading: viewModel.isLoadingAccount,
      tooltip: context.l10n.dockRefreshTooltip,
      onRefresh: () => viewModel.refreshAccountInfo(showError: true),
      contentBuilder: (context, baseStyle) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.mdLg / 2),
                    child: Container(
                      padding: AppPillMetrics.paddingForContent(
                        fontSize: 10.5,
                        lineHeight: 1.0,
                        vertical: 2.5,
                        normalHorizontal: AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(
                          alpha: AppOpacity.tintMedium,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        info.tierName,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                          height: 1.0,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ),
                  ),
                ),
                TextSpan(
                  text: '${info.totalAnlas}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                TextSpan(
                  text: ' Anlas',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
          // V5 模型切入/切出时复用 AppMorphVisibility 动态宽缩显隐（同移动端条件下载键）
          AppMorphVisibility(
            visible: showStamina,
            child: Text.rich(
              TextSpan(
                style: baseStyle,
                children: [
                  const WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: _TitleBarDotSeparator(),
                  ),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: AppSpacing.smMd / 2,
                      ),
                      child: SizedBox(
                        width: 12,
                        height: 12,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: percent),
                          duration: AppMotion.resolveDuration(
                            context,
                            AppMotionDurations.fast,
                          ),
                          curve: AppMotionCurves.smoothOut,
                          builder: (context, animatedValue, _) =>
                              CircularProgressIndicator(
                                value: animatedValue,
                                strokeWidth: 2.0,
                                strokeCap: StrokeCap.round,
                                backgroundColor: colors.borderDefault
                                    .withValues(alpha: AppOpacity.mutedHover),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  staminaColor,
                                ),
                              ),
                        ),
                      ),
                    ),
                  ),
                  TextSpan(
                    text: '${info.staminaPercent.toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: staminaColor,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ],
      ),
    );
  }
}

/// 标题栏：未获取账号信息时的扁平点击刷新入口
class _TitleBarEmptyAccountChip extends StatelessWidget {
  final StudioViewModel viewModel;

  const _TitleBarEmptyAccountChip({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _TitleBarInteractiveChip(
      isLoading: viewModel.isLoadingAccount,
      tooltip: context.l10n.dockRefreshTooltip,
      onRefresh: () => viewModel.refreshAccountInfo(showError: true),
      contentBuilder: (context, baseStyle) => Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: colors.textMuted,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            TextSpan(
              text: context.l10n.dockNoAccountInfo,
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// 标题栏：ComfyUI Bridge 扁平连接状态条
class _TitleBarComfyChip extends StatelessWidget {
  final StudioViewModel viewModel;

  const _TitleBarComfyChip({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final status = viewModel.comfyUi.connectionStatus;

    final statusColor = switch (status) {
      ComfyUiConnectionStatus.connected => colors.success,
      ComfyUiConnectionStatus.connecting => colors.warning,
      ComfyUiConnectionStatus.disconnected => colors.error,
    };
    final statusText = switch (status) {
      ComfyUiConnectionStatus.connected => l10n.comfyStatusConnected,
      ComfyUiConnectionStatus.connecting => l10n.comfyStatusConnecting,
      ComfyUiConnectionStatus.disconnected => l10n.comfyStatusDisconnected,
    };

    return _TitleBarInteractiveChip(
      isLoading: status == ComfyUiConnectionStatus.connecting,
      tooltip: l10n.dockRefreshTooltip,
      onRefresh: viewModel.comfyUi.refreshStatus,
      contentBuilder: (context, baseStyle) => Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.mdLg / 2),
                child: AnimatedContainer(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.quick,
                  ),
                  curve: AppMotionCurves.smoothOut,
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            TextSpan(
              text: statusText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _TitleBarDotSeparator(),
            ),
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  viewModel.config.comfyUiBaseUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    leadingDistribution: TextLeadingDistribution.even,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// 底部操作坞顶部统一状态条容器 (对齐工作台微边框胶囊容器语言)
class _DockStatusContainer extends StatelessWidget {
  final Widget child;

  const _DockStatusContainer({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      ),
      decoration: BoxDecoration(
        color: colors.mutedBackground.withValues(alpha: AppOpacity.mutedSoft),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: child,
    );
  }
}

/// 未获取账号信息时的紧凑状态行
class _DockEmptyAccountRow extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final VoidCallback? onOpenApiKeySettings;

  const _DockEmptyAccountRow({
    required this.viewModel,
    required this.compact,
    this.onOpenApiKeySettings,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.dockNoAccountInfo,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
            overflow: compact ? null : TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        _DockKeySwitchButton(
          viewModel: viewModel,
          compact: compact,
          onOpenApiKeySettings: onOpenApiKeySettings,
        ),
        const SizedBox(width: AppSpacing.xxs),
        _RefreshButton(viewModel: viewModel, compact: compact),
      ],
    );
  }
}

/// 账号等级 / Anlas 点数 / V5 体力内联单行状态条 (极端窄宽自动折行)
class _DockAccountStatusRow extends StatelessWidget {
  final StudioViewModel viewModel;
  final NaiAccountInfo info;
  final bool compact;
  final VoidCallback? onOpenApiKeySettings;

  const _DockAccountStatusRow({
    required this.viewModel,
    required this.info,
    required this.compact,
    this.onOpenApiKeySettings,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showStamina = viewModel.params.model.isV5;
    final percent = (info.staminaPercent / 100.0).clamp(0.0, 1.0);
    final staminaColor = info.staminaPercent >= 80
        ? colors.success
        : info.staminaPercent >= 30
        ? colors.warning
        : colors.error;
    final keys = viewModel.config.effectiveNovelAiKeys;
    final activeId = viewModel.config.effectiveActiveNovelAiKeyId;
    final activeIndex = keys.indexWhere((k) => k.id == activeId);
    final activeProfile = activeIndex >= 0
        ? keys[activeIndex]
        : (keys.isNotEmpty ? keys.first : null);
    final showKeyName =
        activeProfile != null &&
        (keys.length > 1 || activeProfile.name.trim().isNotEmpty);

    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showKeyName) ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 88),
                      child: Text(
                        novelAiKeyDisplayName(
                          l10n,
                          activeProfile,
                          activeIndex >= 0 ? activeIndex : 0,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                  ],
                  AppBadge(
                    label: info.tierName,
                    shape: AppBadgeShape.rounded,
                    variant: AppBadgeVariant.primary,
                    fontSize: 10.5,
                  ),
                  const SizedBox(width: AppSpacing.xsSm),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppNumberPopIn(
                        value: '${info.totalAnlas}',
                        enableBlur: false,
                        style: AppTheme.monoStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        ' Anlas',
                        style: AppTheme.monoStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              AppMorphVisibility(
                visible: showStamina,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 1,
                      height: 12,
                      color: colors.borderDefault,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      l10n.v5Stamina,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                    SizedBox(
                      width: 38,
                      child: AppProgressBar(
                        value: percent,
                        color: staminaColor,
                        backgroundColor: colors.borderDefault.withValues(
                          alpha: AppOpacity.mutedHover,
                        ),
                        height: 4,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.smMd / 2),
                    Text(
                      '${info.staminaPercent.toStringAsFixed(0)}%',
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: staminaColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        _DockKeySwitchButton(
          viewModel: viewModel,
          compact: compact,
          onOpenApiKeySettings: onOpenApiKeySettings,
        ),
        const SizedBox(width: AppSpacing.xxs),
        _RefreshButton(viewModel: viewModel, compact: compact),
      ],
    );
  }
}

/// 生成坞状态条内嵌 API Key 切换按钮
class _DockKeySwitchButton extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final VoidCallback? onOpenApiKeySettings;

  const _DockKeySwitchButton({
    required this.viewModel,
    required this.compact,
    this.onOpenApiKeySettings,
  });

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (triggerContext) => AppIconButton(
        key: const Key('dock_nai_key_switch_button'),
        icon: Icons.swap_horiz_rounded,
        size: compact ? 36 : 24,
        iconSize: compact ? 18 : 14.5,
        variant: AppIconButtonVariant.ghost,
        tooltip: context.l10n.dockSwitchApiKeyTooltip,
        onPressed: () => showNovelAiKeySwitcher(
          triggerContext,
          viewModel: viewModel,
          useBottomSheet: compact,
          onManageApiKeys: onOpenApiKeySettings,
        ),
      ),
    );
  }
}

/// 账号信息刷新按钮
class _RefreshButton extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool compact;

  const _RefreshButton({required this.viewModel, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return AppAsyncIconButton(
      isLoading: viewModel.isLoadingAccount,
      icon: Icons.refresh_rounded,
      size: compact ? 36 : 24,
      iconSize: compact ? 18 : 14,
      loadingIndicatorSize: compact ? 15 : 12,
      variant: AppIconButtonVariant.ghost,
      tooltip: context.l10n.dockRefreshTooltip,
      onPressed: () => viewModel.refreshAccountInfo(showError: true),
    );
  }
}

/// ComfyUI 模式状态行：连接状态点 + 文案 + 服务地址 + 刷新按钮
class _DockComfyStatusRow extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool compact;

  const _DockComfyStatusRow({required this.viewModel, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final status = viewModel.comfyUi.connectionStatus;

    final statusColor = switch (status) {
      ComfyUiConnectionStatus.connected => colors.success,
      ComfyUiConnectionStatus.connecting => colors.warning,
      ComfyUiConnectionStatus.disconnected => colors.error,
    };
    final statusText = switch (status) {
      ComfyUiConnectionStatus.connected => l10n.comfyStatusConnected,
      ComfyUiConnectionStatus.connecting => l10n.comfyStatusConnecting,
      ComfyUiConnectionStatus.disconnected => l10n.comfyStatusDisconnected,
    };

    return Row(
      children: [
        AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppTextSwap(
                text: statusText,
                enableBlur: false,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              Text(
                viewModel.config.comfyUiBaseUrl,
                style: AppTheme.monoStyle(
                  fontSize: 11.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.xsSm),
        AppAsyncIconButton(
          isLoading: status == ComfyUiConnectionStatus.connecting,
          icon: Icons.refresh_rounded,
          size: compact ? 36 : 24,
          iconSize: compact ? 18 : 14,
          loadingIndicatorSize: compact ? 15 : 12,
          variant: AppIconButtonVariant.ghost,
          tooltip: l10n.dockRefreshTooltip,
          onPressed: viewModel.comfyUi.refreshStatus,
        ),
      ],
    );
  }
}

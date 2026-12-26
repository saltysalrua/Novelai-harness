import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/generate_dock.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint_canvas_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint_page.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters_page.dart';
import 'package:novelai_harness/ui/features/studio/widgets/precise_reference_page.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompts_page.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 左侧工作台面板：四页面 (参数设置 / 提示词管理 / 精准参考 / 修复设置) + 底部生成操作坞。
/// 各页首次访问时挂载，隐藏页不随工作台通知重建；切页保留输入与滚动位置。
/// 窄屏 (`compact == true`) 下在局部修复页签同屏整合修复画板与可折叠参数抽屉。
class ParameterCard extends StatelessWidget {
  final StudioViewModel viewModel;
  final StudioSidebarTab activeTab;
  final bool compact;
  final bool connectedLeft;
  final VoidCallback? onExitInpaint;

  const ParameterCard({
    super.key,
    required this.viewModel,
    this.activeTab = StudioSidebarTab.parameters,
    this.compact = false,
    this.connectedLeft = false,
    this.onExitInpaint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pageIndex = switch (activeTab) {
      StudioSidebarTab.parameters => 0,
      StudioSidebarTab.prompts => 1,
      StudioSidebarTab.reference => 2,
      StudioSidebarTab.inpaint => 3,
      StudioSidebarTab.library => 0,
    };

    return ExcludeSemantics(
      // The root is not the only exclusion: expose the active workstation
      // page to macOS assistive technology as well.
      excluding: kIsWeb || defaultTargetPlatform != TargetPlatform.macOS,
      child: Container(
        clipBehavior: compact ? Clip.none : Clip.antiAlias,
        decoration: compact
            ? BoxDecoration(color: colors.canvasBackground)
            : ShapeDecoration(
                color: colors.cardBackground,
                shape: StudioPanelShapeBorder(
                  outerSide: BorderSide(color: colors.borderDefault),
                  radius: AppRadius.lg,
                  roundLeft: !connectedLeft,
                  roundRight: true,
                ),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 页面主体 (根据侧边栏 Tab 切换)，底部柔和渐隐接入常驻生成操作坞（无硬分割线）
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: AppPageStack(
                      index: pageIndex,
                      itemCount: 4,
                      itemBuilder: (context, index) => switch (index) {
                        0 => ParametersPage(viewModel: viewModel),
                        1 => PromptsPage(viewModel: viewModel),
                        2 => PreciseReferencePage(viewModel: viewModel),
                        _ =>
                          compact
                              ? MobileUnifiedInpaintWorkspace(
                                  viewModel: viewModel,
                                  onExitInpaint: onExitInpaint,
                                )
                              : InpaintPage(viewModel: viewModel),
                      },
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: AppEdgeScrim(
                      side: AppEdgeScrimSide.bottom,
                      height: 24,
                      scrimColor: compact
                          ? colors.canvasBackground
                          : colors.cardBackground,
                    ),
                  ),
                ],
              ),
            ),

            // 底部常驻操作面板 (宽屏仅保留主按钮，状态条已移至标题栏；窄屏保留内嵌状态条)
            GenerateDock(
              viewModel: viewModel,
              compact: compact,
              showStatusStrip: compact,
            ),
          ],
        ),
      ),
    );
  }
}

/// 窄屏端局部修复沉浸式工作台：全出血蒙版画板 + 悬浮毛玻璃工具坞 + 浮层参数抽屉 (不挤压画布)
class MobileUnifiedInpaintWorkspace extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onExitInpaint;

  const MobileUnifiedInpaintWorkspace({
    super.key,
    required this.viewModel,
    this.onExitInpaint,
  });

  @override
  State<MobileUnifiedInpaintWorkspace> createState() =>
      MobileUnifiedInpaintWorkspaceState();
}

class MobileUnifiedInpaintWorkspaceState
    extends State<MobileUnifiedInpaintWorkspace> {
  bool _paramsExpanded = false;
  bool _wasExecuting = false;

  @override
  void initState() {
    super.initState();
    _wasExecuting =
        widget.viewModel.inpaint.isExecutingInpaint ||
        widget.viewModel.inpaint.isExecutingAiEdit;
    widget.viewModel.inpaint.addListener(_onInpaintChanged);
  }

  @override
  void didUpdateWidget(covariant MobileUnifiedInpaintWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.inpaint.removeListener(_onInpaintChanged);
      _wasExecuting =
          widget.viewModel.inpaint.isExecutingInpaint ||
          widget.viewModel.inpaint.isExecutingAiEdit;
      widget.viewModel.inpaint.addListener(_onInpaintChanged);
    }
  }

  @override
  void dispose() {
    widget.viewModel.inpaint.removeListener(_onInpaintChanged);
    super.dispose();
  }

  void _onInpaintChanged() {
    final isExecuting =
        widget.viewModel.inpaint.isExecutingInpaint ||
        widget.viewModel.inpaint.isExecutingAiEdit;
    final shouldCollapseParams =
        !_wasExecuting && isExecuting && _paramsExpanded;
    _wasExecuting = isExecuting;
    if (shouldCollapseParams && mounted) {
      setState(() => _paramsExpanded = false);
    }
  }

  void _toggleParams() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _paramsExpanded = !_paramsExpanded);
  }

  void _closeParams() {
    if (!_paramsExpanded) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _paramsExpanded = false);
  }

  /// 系统返回键优先收起全屏修复设置页，未展开时返回 false 交由外层退出修复模式
  bool dismissParamsOverlay() {
    if (!_paramsExpanded) return false;
    _closeParams();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final vm = widget.viewModel;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. 全出血修复画板 (打开全屏修复设置时保活不丢缩放与蒙版状态)
        ColoredBox(
          color: colors.canvasBackground,
          child: InpaintRepairCanvas(
            viewModel: vm,
            compact: true,
            onExit: widget.onExitInpaint,
            paramsExpanded: _paramsExpanded,
            onToggleParams: _toggleParams,
          ),
        ),

        // 2. 全屏修复设置页覆盖层 (对齐移动端创作页与词库页全屏返回栏规范，保活 InpaintPage State)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_paramsExpanded,
            child: AppPanelReveal(
              visible: _paramsExpanded,
              animateSize: false,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.medium,
              enableBlur: false,
              maintainState: true,
              child: ColoredBox(
                color: colors.canvasBackground,
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 顶部无底悬浮返回栏：毛玻璃正圆返回键 + 修复设置标题 + 账号/体力胶囊 + 导入键
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.sm,
                          AppSpacing.md,
                          6,
                        ),
                        child: Row(
                          children: [
                            AppIconButton(
                              key: const Key('mobile_inpaint_params_close'),
                              icon: Icons.arrow_back_rounded,
                              tooltip: l10n.close,
                              size: 36,
                              iconSize: 18,
                              radius: AppRadius.pill,
                              variant: AppIconButtonVariant.glass,
                              onPressed: _closeParams,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: AppIconLabel(
                                leading: Icon(
                                  Icons.tune_rounded,
                                  size: 17,
                                  color: colors.primary,
                                ),
                                label: l10n.inpaintPageTitle,
                                gap: 6,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            _CompactInpaintAccountChip(viewModel: vm),
                            const SizedBox(width: 6),
                            AppIconButton(
                              icon: Icons.add_photo_alternate_outlined,
                              tooltip: l10n.inpaintImportImage,
                              size: 36,
                              iconSize: 17.5,
                              radius: AppRadius.pill,
                              variant: AppIconButtonVariant.glass,
                              onPressed: () {
                                _closeParams();
                                unawaited(
                                  pickAndImportImageForInpaint(context, vm),
                                );
                              },
                            ),
                          ],
                        ),
                      ),

                      // 全屏修复参数表单 (保活不丢失滚动位置与输入草稿)，底部柔和渐隐过渡到操作栏
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fill(
                              child: InpaintPage(
                                viewModel: vm,
                                showHeader: false,
                              ),
                            ),
                            const Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: AppEdgeScrim(
                                side: AppEdgeScrimSide.bottom,
                                height: 20,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 底部操作栏：独立消费 viewInsets 与 inpaint 通知，避免键盘动画/画笔描边牵连整页重建
                      _CompactInpaintSheetActionBar(viewModel: vm),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 移动端修复参数抽屉底部主行动栏 (仅此处局部订阅 viewInsets 与 inpaint 状态)
class _CompactInpaintSheetActionBar extends StatefulWidget {
  final StudioViewModel viewModel;

  const _CompactInpaintSheetActionBar({required this.viewModel});

  @override
  State<_CompactInpaintSheetActionBar> createState() =>
      _CompactInpaintSheetActionBarState();
}

class _CompactInpaintSheetActionBarState
    extends State<_CompactInpaintSheetActionBar> {
  late Listenable _listenable;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.inpaint,
    ]);
  }

  @override
  void didUpdateWidget(covariant _CompactInpaintSheetActionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = Listenable.merge([
        widget.viewModel,
        widget.viewModel.inpaint,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    final l10n = context.l10n;
    final vm = widget.viewModel;

    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final isAiEdit = vm.inpaint.params.mode == InpaintMode.aiEdit;
        final isExecuting =
            vm.inpaint.isExecutingInpaint || vm.inpaint.isExecutingAiEdit;
        final hasImage = vm.inpaint.sourceImage != null;

        return Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            6,
            AppSpacing.lg,
            10,
          ),
          color: colors.cardBackground,
          child: AppActionButton(
            key: const Key('mobile_inpaint_sheet_start_button'),
            icon: isAiEdit
                ? Icons.auto_awesome
                : (vm.inpaint.hasResults
                      ? Icons.refresh_rounded
                      : Icons.auto_fix_high_outlined),
            label: isExecuting
                ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
                : (isAiEdit
                      ? l10n.startAiEdit
                      : (vm.inpaint.hasResults
                            ? l10n.inpaintRetry
                            : l10n.startInpaint)),
            variant: AppActionButtonVariant.primary,
            isLoading: isExecuting,
            height: 42,
            radius: AppRadius.pill,
            onPressed: (!hasImage || isExecuting || vm.isGenerating)
                ? null
                : () => vm.inpaint.executeInpaint(),
          ),
        );
      },
    );
  }
}

/// 移动端修复参数抽屉顶栏内的精简账号/体力胶囊 (点击即可刷新，平时零占用主画布空间)
class _CompactInpaintAccountChip extends StatefulWidget {
  final StudioViewModel viewModel;

  const _CompactInpaintAccountChip({required this.viewModel});

  @override
  State<_CompactInpaintAccountChip> createState() =>
      _CompactInpaintAccountChipState();
}

class _CompactInpaintAccountChipState
    extends State<_CompactInpaintAccountChip> {
  late Listenable _listenable;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.workbench,
    ]);
  }

  @override
  void didUpdateWidget(covariant _CompactInpaintAccountChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = Listenable.merge([
        widget.viewModel,
        widget.viewModel.workbench,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        if (viewModel.isComfyUiMode) return const SizedBox.shrink();
        final info = viewModel.accountInfo;
        if (info == null) return const SizedBox.shrink();
        final showStamina = viewModel.params.model.isV5;
        final text = showStamina
            ? '${info.totalAnlas} · V5 ${info.staminaPercent.toStringAsFixed(0)}%'
            : '${info.totalAnlas} Anlas';
        return Tooltip(
          message: context.l10n.dockRefreshTooltip,
          child: AppTactilePressable(
            tier: AppTactileTier.micro,
            hapticTier: AppHapticTier.light,
            focusBorderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: () => viewModel.refreshAccountInfo(showError: true),
            child: AppBadge.pill(
              label: text,
              variant: AppBadgeVariant.neutral,
              fontSize: 10.5,
            ),
          ),
        );
      },
    );
  }
}

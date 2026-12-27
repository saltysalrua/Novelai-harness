import 'dart:async';

import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 内嵌于 Agent 对话流中的交互提问与点数确认卡片
///
/// - 单题/二元确认：紧凑单页展示；
/// - 多题 (2~4 题)：分页卡片展示，带顶部步骤进度条与 `< 1 / N >` 导航，
///   单选题选择后自动翻至下一题，支持随时回翻修改。
class InlineAgentQuestionCard extends StatefulWidget {
  final ActiveQuestionView prompt;
  final ValueChanged<List<String>> onSubmit;
  final VoidCallback onCancel;

  const InlineAgentQuestionCard({
    super.key,
    required this.prompt,
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<InlineAgentQuestionCard> createState() =>
      _InlineAgentQuestionCardState();
}

class _InlineAgentQuestionCardState extends State<InlineAgentQuestionCard>
    with SingleTickerProviderStateMixin {
  static const double _pageEnterStartOpacity = 0.72;

  late List<Set<int>> _selectedIndices;
  late List<TextEditingController> _customControllers;
  late final AnimationController _pageAnimController;
  late final Animation<double> _pageCurved;
  late final Animation<double> _pageOpacity;

  int _currentPage = 0;
  int _pageDirection = 1;
  Timer? _autoAdvanceTimer;

  @override
  void initState() {
    super.initState();
    _initSelections();
    _pageAnimController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
      value: 1.0,
    );
    _pageCurved = _pageAnimController.drive(
      CurveTween(curve: AppMotionCurves.smoothOut),
    );
    _pageOpacity = _pageAnimController.drive(
      Tween<double>(
        begin: _pageEnterStartOpacity,
        end: 1.0,
      ).chain(CurveTween(curve: AppMotionCurves.smoothOut)),
    );
  }

  @override
  void didUpdateWidget(covariant InlineAgentQuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.prompt, widget.prompt)) {
      _autoAdvanceTimer?.cancel();
      _autoAdvanceTimer = null;
      _disposeControllers();
      _initSelections();
      _currentPage = 0;
      _pageDirection = 1;
      _pageAnimController.value = 1.0;
    }
  }

  void _initSelections() {
    _selectedIndices = List.generate(
      widget.prompt.questions.length,
      (_) => <int>{},
    );
    _customControllers = List.generate(
      widget.prompt.questions.length,
      (_) => TextEditingController(),
    );
  }

  void _disposeControllers() {
    for (final c in _customControllers) {
      c.dispose();
    }
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _pageAnimController.dispose();
    _disposeControllers();
    super.dispose();
  }

  bool _isQuestionAnswered(int index) {
    final q = widget.prompt.questions[index];
    final hasSelected = _selectedIndices[index].isNotEmpty;
    final hasCustom =
        q.allowCustomInput && _customControllers[index].text.trim().isNotEmpty;
    return hasSelected || hasCustom;
  }

  int get _answeredCount {
    var count = 0;
    for (var i = 0; i < widget.prompt.questions.length; i++) {
      if (_isQuestionAnswered(i)) count++;
    }
    return count;
  }

  bool get _isAllAnswered => _answeredCount == widget.prompt.questions.length;

  int? _findFirstUnansweredIndex({int? after}) {
    final total = widget.prompt.questions.length;
    if (after != null) {
      for (var i = after + 1; i < total; i++) {
        if (!_isQuestionAnswered(i)) return i;
      }
    }
    for (var i = 0; i < total; i++) {
      if (!_isQuestionAnswered(i)) return i;
    }
    return null;
  }

  void _goToPage(int targetPage) {
    final total = widget.prompt.questions.length;
    final clamped = targetPage.clamp(0, total - 1);
    if (clamped == _currentPage) return;

    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
    FocusManager.instance.primaryFocus?.unfocus();

    final reduceMotion = AppMotion.shouldReduceMotion(context);
    setState(() {
      _pageDirection = clamped > _currentPage ? 1 : -1;
      _currentPage = clamped;
    });
    if (reduceMotion) {
      _pageAnimController.value = 1.0;
    } else {
      _pageAnimController.forward(from: 0.0);
    }
  }

  void _scheduleAutoAdvanceFrom(int qIndex) {
    final total = widget.prompt.questions.length;
    if (total <= 1 || qIndex != _currentPage) return;

    final int? targetPage;
    if (_currentPage < total - 1) {
      targetPage = _currentPage + 1;
    } else if (!_isAllAnswered) {
      targetPage = _findFirstUnansweredIndex();
    } else {
      targetPage = null;
    }
    final nextIndex = targetPage;
    if (nextIndex == null || nextIndex == _currentPage) return;

    _autoAdvanceTimer?.cancel();
    final delay = AppMotion.shouldReduceMotion(context)
        ? AppMotionDurations.micro
        : AppMotionDurations.questionAutoAdvance;
    _autoAdvanceTimer = Timer(delay, () {
      if (!mounted || _currentPage != qIndex) return;
      _goToPage(nextIndex);
    });
  }

  void _submit() {
    if (!_isAllAnswered) return;
    _autoAdvanceTimer?.cancel();
    final answers = <String>[];
    for (var i = 0; i < widget.prompt.questions.length; i++) {
      final q = widget.prompt.questions[i];
      final custom = q.allowCustomInput
          ? _customControllers[i].text.trim()
          : '';
      if (custom.isNotEmpty) {
        answers.add(custom);
      } else {
        final labels =
            _selectedIndices[i].map((idx) => q.options[idx].label).toList()
              ..sort();
        answers.add(labels.join('、'));
      }
    }
    widget.onSubmit(answers);
  }

  void _cancel() {
    _autoAdvanceTimer?.cancel();
    widget.onCancel();
  }

  void _toggleOption(int qIndex, int optIdx, bool multiSelect) {
    _autoAdvanceTimer?.cancel();
    setState(() {
      if (multiSelect) {
        if (_selectedIndices[qIndex].contains(optIdx)) {
          _selectedIndices[qIndex].remove(optIdx);
        } else {
          _selectedIndices[qIndex].add(optIdx);
        }
      } else {
        _selectedIndices[qIndex] = {optIdx};
      }
      _customControllers[qIndex].clear();
    });
    if (!multiSelect) {
      _scheduleAutoAdvanceFrom(qIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final questions = widget.prompt.questions;
    final isMultiPage = questions.length > 1;
    final activeIndex = _currentPage.clamp(0, questions.length - 1);
    final activeQuestion = questions[activeIndex];
    final isSingleBinaryConfirm =
        !isMultiPage &&
        activeQuestion.options.length == 2 &&
        !activeQuestion.allowCustomInput;

    final headerText = activeQuestion.header ?? l10n.askCardDefaultHeader;
    final isPayment = widget.prompt.isPayment;
    final accentColor = isPayment ? colors.warning : colors.primary;

    final isLastPage = activeIndex == questions.length - 1;
    final currentAnswered = _isQuestionAnswered(activeIndex);
    final showNextInsteadOfSubmit =
        isMultiPage && !isLastPage && !_isAllAnswered;

    return SelectionContainer.disabled(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: isPayment
              ? Border.all(
                  color: colors.warning.withValues(
                    alpha: context.isFlatShadowMode ? 0.5 : 0.35,
                  ),
                )
              : context.flatFallbackBorder,
          boxShadow: context.shadowSurface,
        ),
        child: AppSurfaceToneScope(
          tone: AppSurfaceTone.elevated,
          child: AppCardResize(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                14,
                AppSpacing.md,
                14,
                AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 顶部标题栏：圆角柔色图标托盘 + 当前标题 + 状态胶囊/分页器
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(AppRadius.sm + 2),
                        ),
                        child: Icon(
                          isPayment
                              ? Icons.monetization_on_outlined
                              : Icons.help_outline_rounded,
                          size: 14.5,
                          color: accentColor,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: isMultiPage
                            ? AppTextSwap(
                                text: headerText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                enableBlur: false,
                                duration: AppMotionDurations.quick,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              )
                            : Text(
                                headerText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      if (isMultiPage)
                        _buildPageControls(
                          activeIndex: activeIndex,
                          total: questions.length,
                        )
                      else
                        AppBadge(
                          label: l10n.askCardPendingConfirm,
                          variant: isPayment
                              ? AppBadgeVariant.warning
                              : AppBadgeVariant.neutral,
                          fontSize: 11,
                        ),
                    ],
                  ),

                  // 多题可点击步骤进度条
                  if (isMultiPage) ...[
                    const SizedBox(height: 9),
                    _buildStepProgressBar(
                      activeIndex: activeIndex,
                      total: questions.length,
                    ),
                  ],

                  const SizedBox(height: 10),

                  // 当前问题内容区（多题时单向方向滑入，零交叉叠影）
                  ClipRect(
                    child: FadeTransition(
                      opacity: _pageOpacity,
                      child: AnimatedBuilder(
                        animation: _pageCurved,
                        builder: (context, child) {
                          final dx =
                              _pageDirection *
                              AppMotionDistances.base *
                              (1.0 - _pageCurved.value);
                          return Transform.translate(
                            offset: Offset(dx, 0),
                            child: child,
                          );
                        },
                        child: Builder(
                          builder: (scopedContext) => _buildQuestionItem(
                            scopedContext,
                            activeIndex,
                            activeQuestion,
                            isSingleBinaryConfirm: isSingleBinaryConfirm,
                            isPayment: isPayment,
                            isLastPage: isLastPage,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 底部操作栏（二元直选卡片直接点击即提交，无需重复按钮栏）
                  if (!isSingleBinaryConfirm) ...[
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      mainAxisAlignment: isMultiPage
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.end,
                      children: [
                        AppActionButton(
                          label: l10n.cancel,
                          variant: AppActionButtonVariant.ghost,
                          height: 32,
                          radius: AppRadius.pill,
                          onPressed: _cancel,
                        ),
                        if (!isMultiPage) const SizedBox(width: AppSpacing.sm),
                        if (showNextInsteadOfSubmit)
                          AppActionButton(
                            label: l10n.askCardNextQuestion,
                            icon: Icons.arrow_forward_rounded,
                            variant: currentAnswered
                                ? AppActionButtonVariant.primary
                                : AppActionButtonVariant.outlined,
                            height: 32,
                            radius: AppRadius.pill,
                            onPressed: () => _goToPage(activeIndex + 1),
                          )
                        else
                          AppActionButton(
                            label: l10n.askCardSubmit,
                            icon: Icons.check_rounded,
                            variant: AppActionButtonVariant.primary,
                            height: 32,
                            radius: AppRadius.pill,
                            onPressed: _isAllAnswered ? _submit : null,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageControls({required int activeIndex, required int total}) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton(
          icon: Icons.chevron_left_rounded,
          size: 24,
          iconSize: 16,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.ghost,
          tooltip: l10n.askCardPrevQuestionTooltip,
          onPressed: activeIndex > 0 ? () => _goToPage(activeIndex - 1) : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            '${activeIndex + 1} / $total',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colors.textSecondary,
            ),
          ),
        ),
        AppIconButton(
          icon: Icons.chevron_right_rounded,
          size: 24,
          iconSize: 16,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.ghost,
          tooltip: l10n.askCardNextQuestionTooltip,
          onPressed: activeIndex < total - 1
              ? () => _goToPage(activeIndex + 1)
              : null,
        ),
      ],
    );
  }

  Widget _buildStepProgressBar({required int activeIndex, required int total}) {
    final colors = context.colors;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );

    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: AppTactilePressable(
              tier: AppTactileTier.micro,
              focusBorderRadius: BorderRadius.circular(AppRadius.pill),
              onTap: () => _goToPage(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: AnimatedContainer(
                  duration: duration,
                  curve: AppMotionCurves.smoothOut,
                  height: 3,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    color: i == activeIndex
                        ? colors.primary
                        : (_isQuestionAnswered(i)
                              ? colors.primary.withValues(alpha: 0.42)
                              : colors.borderSubtle),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildQuestionItem(
    BuildContext context,
    int qIndex,
    ActiveQuestionItemView question, {
    required bool isSingleBinaryConfirm,
    required bool isPayment,
    required bool isLastPage,
  }) {
    final colors = context.colors;

    return Column(
      key: ValueKey<int>(qIndex),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          question.question,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: colors.textPrimary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 10),

        if (isSingleBinaryConfirm)
          LayoutBuilder(
            builder: (context, constraints) {
              final stackVertically = constraints.maxWidth < 250;
              final primaryOption = question.options[0];
              final secondaryOption = question.options[1];
              final primaryTile = _BinaryConfirmTile(
                option: primaryOption,
                isPrimary: true,
                accentColor: isPayment ? colors.warning : colors.primary,
                onTap: () => widget.onSubmit([primaryOption.label]),
              );
              final secondaryTile = _BinaryConfirmTile(
                option: secondaryOption,
                isPrimary: false,
                accentColor: isPayment ? colors.warning : colors.primary,
                onTap: _cancel,
              );
              if (stackVertically) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    primaryTile,
                    const SizedBox(height: AppSpacing.sm),
                    secondaryTile,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: primaryTile),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: secondaryTile),
                  ],
                ),
              );
            },
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (
                var optIdx = 0;
                optIdx < question.options.length;
                optIdx++
              ) ...[
                if (optIdx > 0) const SizedBox(height: 6),
                _QuestionOptionTile(
                  option: question.options[optIdx],
                  isSelected: _selectedIndices[qIndex].contains(optIdx),
                  multiSelect: question.multiSelect,
                  onTap: () =>
                      _toggleOption(qIndex, optIdx, question.multiSelect),
                ),
              ],
            ],
          ),

        if (question.allowCustomInput && !isSingleBinaryConfirm) ...[
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              boxShadow: context.shadowControl,
            ),
            child: TextField(
              controller: _customControllers[qIndex],
              style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
              textInputAction: isLastPage
                  ? TextInputAction.done
                  : TextInputAction.next,
              onChanged: (_) {
                _autoAdvanceTimer?.cancel();
                setState(() {});
              },
              onSubmitted: (_) {
                if (!isLastPage && _isQuestionAnswered(qIndex)) {
                  _goToPage(qIndex + 1);
                } else if (_isAllAnswered) {
                  _submit();
                } else {
                  final nextUnanswered = _findFirstUnansweredIndex(
                    after: qIndex,
                  );
                  if (nextUnanswered != null) {
                    _goToPage(nextUnanswered);
                  }
                }
              },
              decoration: appSoftInputDecoration(
                context,
                hintText: context.l10n.askCardCustomInputHint,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 9,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _BinaryConfirmTile extends StatefulWidget {
  final ActiveQuestionOptionView option;
  final bool isPrimary;
  final Color accentColor;
  final VoidCallback onTap;

  const _BinaryConfirmTile({
    required this.option,
    required this.isPrimary,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_BinaryConfirmTile> createState() => _BinaryConfirmTileState();
}

class _BinaryConfirmTileState extends State<_BinaryConfirmTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final accent = widget.accentColor;
    final bgColor = widget.isPrimary
        ? Color.alphaBlend(
            accent.withValues(alpha: _hovered ? 0.16 : 0.10),
            colors.cardBackground,
          )
        : (_hovered
              ? Color.alphaBlend(
                  colors.textPrimary.withValues(alpha: isDark ? 0.06 : 0.035),
                  colors.cardBackground,
                )
              : colors.cardBackground);
    final fallbackBorder = context.flatFallbackBorderColor;
    final Color? borderColor = widget.isPrimary
        ? (context.isFlatShadowMode || _hovered
              ? accent.withValues(alpha: _hovered ? 0.6 : 0.42)
              : accent.withValues(alpha: 0.25))
        : (fallbackBorder != null
              ? (_hovered ? colors.borderHover : fallbackBorder)
              : null);
    final borderRadius = BorderRadius.circular(AppRadius.lg);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        maxTiltDeg: 0.0,
        hapticTier: widget.isPrimary
            ? AppHapticTier.medium
            : AppHapticTier.light,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
            boxShadow: context.shadowControl,
          ),
          foregroundDecoration: borderColor != null
              ? BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(color: borderColor),
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconLabel(
                leading: Icon(
                  widget.isPrimary
                      ? Icons.check_circle_outline_rounded
                      : Icons.close_rounded,
                  size: 14.5,
                  color: widget.isPrimary ? accent : colors.textSecondary,
                ),
                label: widget.option.label,
                gap: 6,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.isPrimary ? accent : colors.textPrimary,
                ),
              ),
              if (widget.option.description != null &&
                  widget.option.description!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  widget.option.description!,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionOptionTile extends StatefulWidget {
  final ActiveQuestionOptionView option;
  final bool isSelected;
  final bool multiSelect;
  final VoidCallback onTap;

  const _QuestionOptionTile({
    required this.option,
    required this.isSelected,
    required this.multiSelect,
    required this.onTap,
  });

  @override
  State<_QuestionOptionTile> createState() => _QuestionOptionTileState();
}

class _QuestionOptionTileState extends State<_QuestionOptionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSelected = widget.isSelected;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );

    // 全部使用 Color.alphaBlend 合成不透明实色，避免 AnimatedContainer 在
    // 实色 cardBackground 与低透明度主色之间做 Color.lerp 时中间帧闪出脏灰。
    final bgColor = isSelected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: _hovered ? 0.12 : 0.08),
            colors.cardBackground,
          )
        : (_hovered
              ? Color.alphaBlend(
                  colors.primary.withValues(alpha: 0.045),
                  colors.cardBackground,
                )
              : colors.cardBackground);

    final fallbackBorder = context.flatFallbackBorderColor;
    final borderRadius = BorderRadius.circular(AppRadius.lg);
    final BoxBorder? foregroundBorder = isSelected
        ? Border.all(
            color: Color.alphaBlend(
              colors.primary.withValues(alpha: 0.65),
              colors.cardBackground,
            ),
            width: 1.2,
          )
        : (fallbackBorder != null
              ? Border.all(
                  color: _hovered ? colors.borderHover : fallbackBorder,
                )
              : null);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        maxTiltDeg: 0.0,
        hapticTier: AppHapticTier.selection,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotionCurves.smoothOut,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
            boxShadow: context.shadowControl,
          ),
          foregroundDecoration: foregroundBorder != null
              ? BoxDecoration(
                  borderRadius: borderRadius,
                  border: foregroundBorder,
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.multiSelect)
                IgnorePointer(
                  child: AppCheckbox(
                    value: isSelected,
                    size: 16.0,
                    onChanged: (_) {},
                  ),
                )
              else
                AnimatedContainer(
                  duration: duration,
                  curve: AppMotionCurves.smoothOut,
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? colors.primary : colors.borderDefault,
                      width: 1.5,
                    ),
                    color: isSelected
                        ? colors.primary
                        : colors.primary.withValues(alpha: 0.0),
                  ),
                  child: AppIconSwap(
                    swapKey: isSelected,
                    enableBlur: false,
                    duration: AppMotionDurations.quick,
                    child: isSelected
                        ? Icon(
                            Icons.check_rounded,
                            key: const ValueKey<bool>(true),
                            size: 10.5,
                            color: colors.onPrimary,
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.option.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected ? colors.primary : colors.textPrimary,
                      ),
                    ),
                    if (widget.option.description != null &&
                        widget.option.description!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.option.description!,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

class CharacterWheelCycleListener extends StatefulWidget {
  final StudioViewModel viewModel;
  final Widget child;
  final Duration throttle;

  const CharacterWheelCycleListener({
    super.key,
    required this.viewModel,
    required this.child,
    this.throttle = Duration.zero,
  });

  @override
  State<CharacterWheelCycleListener> createState() =>
      _CharacterWheelCycleListenerState();
}

class _CharacterWheelCycleListenerState
    extends State<CharacterWheelCycleListener> {
  DateTime? _lastSwitch;

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    // 非编辑模式或仅单个角色时不拦截滚轮；依赖祖先随 viewModel 通知重建
    // 来切换挂载状态，避免常驻 Listener 抢走底层滚动容器的信号注册权
    if (!viewModel.workbench.isEditingCharacterPositions ||
        viewModel.params.characterPrompts.length <= 1) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: (signal) {
        if (signal is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(signal, (_) {
          final now = DateTime.now();
          if (widget.throttle != Duration.zero &&
              _lastSwitch != null &&
              now.difference(_lastSwitch!) < widget.throttle) {
            return;
          }
          _lastSwitch = now;
          if (signal.scrollDelta.dy > 0) {
            viewModel.workbench.cycleSelectedCharacter(1);
          } else if (signal.scrollDelta.dy < 0) {
            viewModel.workbench.cycleSelectedCharacter(-1);
          }
        });
      },
      child: widget.child,
    );
  }
}

/// 性别推导与显示信息
typedef CharacterChipDisplay = ({
  IconData? genderIcon,
  String label,
  Color color,
});

CharacterChipDisplay resolveCharacterChipDisplay(
  NaiCharacterPrompt character,
  int index,
) {
  final prompt = character.prompt.toLowerCase();
  final tags = prompt
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  IconData? genderIcon;
  // 粉/蓝/紫性别三色为业务身份色 (跨主题恒定)，非主题语义色
  Color color = characterGenderColor(NaiCharacterGender.other);

  final isFemale = tags.any(
    (t) =>
        t == '1girl' ||
        t == 'girl' ||
        t == 'female' ||
        t == 'woman' ||
        t.contains('girl'),
  );
  final isMale = tags.any(
    (t) =>
        t == '1boy' ||
        t == 'boy' ||
        t == 'male' ||
        t == 'man' ||
        t.contains('boy'),
  );

  if (isFemale) {
    genderIcon = Icons.female_rounded;
    color = characterGenderColor(NaiCharacterGender.female);
  } else if (isMale) {
    genderIcon = Icons.male_rounded;
    color = characterGenderColor(NaiCharacterGender.male);
  }

  String label = character.name.trim();
  if (label.isEmpty ||
      RegExp(
        r'^(?:角色|Character)\s*\d+$',
        caseSensitive: false,
      ).hasMatch(label)) {
    if (tags.isNotEmpty) {
      label = tags.first;
      if (genderIcon != null && tags.length > 1) {
        label = tags[1];
      }
    }
  }

  return (genderIcon: genderIcon, label: label, color: color);
}

/// 角色位置交互覆盖层 (直接叠加在图像或临时占位卡片之上)
///
/// 键盘交互 (方向键循环切换 / ESC 退出) 统一由 StudioView 的全局

// ==================== Notion 风格画板悬浮操作栏 ====================

/// 角色或水印位置编辑中悬浮的控制栏 (顶部快捷切换/锚点 + 右下角完成编辑微胶囊)
class CanvasPositionFloatingControls extends StatelessWidget {
  final StudioViewModel viewModel;

  const CanvasPositionFloatingControls({super.key, required this.viewModel});

  Widget _buildDoneEditingPill(
    BuildContext context, {
    required VoidCallback onPressed,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        boxShadow: context.shadowSurface,
      ),
      child: AppActionButton(
        variant: AppActionButtonVariant.primary,
        icon: Icons.check_rounded,
        label: context.l10n.posControlsDoneEditing,
        iconSize: 16,
        height: 38,
        radius: AppRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.mdLg),
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildWatermarkFloatingControls(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        // 右下角：完成编辑微胶囊（避让移动端底部全面屏指示条）
        Positioned(
          bottom: safePadding.bottom + 18,
          right: safePadding.right + 18,
          child: _buildDoneEditingPill(
            context,
            onPressed: () =>
                viewModel.canvas.setEditingWatermarkPosition(false),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (viewModel.canvas.isEditingWatermarkPosition) {
      return _buildWatermarkFloatingControls(context);
    }

    final params = viewModel.params;
    final characters = params.characterPrompts;
    final selectedId =
        viewModel.workbench.selectedCharacterId ??
        (characters.isNotEmpty ? characters.first.id : null);
    final safePadding = MediaQuery.paddingOf(context);
    final topOffset = safePadding.top > 0
        ? safePadding.top + AppSpacing.sm
        : 14.0;

    return Stack(
      children: [
        // 1. 顶部中央：多角色切换芯片条 (避让移动端状态栏，超宽时横向滚动不越界)
        if (characters.isNotEmpty)
          Positioned(
            top: topOffset,
            left: safePadding.left + AppSpacing.md,
            right: safePadding.right + AppSpacing.md,
            child: Center(
              child: CharacterWheelCycleListener(
                viewModel: viewModel,
                child: AppFloatingDock(
                  surface: AppFloatingDockSurface.glassPill,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xsSm,
                    vertical: AppSpacing.smMd / 2,
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < characters.length; i++) ...[
                          if (i > 0) const SizedBox(width: AppSpacing.xs),
                          _FloatingCharacterChip(
                            character: characters[i],
                            index: i,
                            isSelected: characters[i].id == selectedId,
                            onTap: () => viewModel.workbench.selectCharacterId(
                              characters[i].id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

        // 2. 右下角：Notion 风格完成编辑胶囊（避让移动端底部全面屏指示条）
        Positioned(
          bottom: safePadding.bottom + 18,
          right: safePadding.right + 18,
          child: _buildDoneEditingPill(
            context,
            onPressed: () =>
                viewModel.workbench.setEditingCharacterPositions(false),
          ),
        ),
      ],
    );
  }
}

class _FloatingCharacterChip extends StatelessWidget {
  final NaiCharacterPrompt character;
  final int index;
  final bool isSelected;
  final VoidCallback onTap;

  const _FloatingCharacterChip({
    required this.character,
    required this.index,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final display = resolveCharacterChipDisplay(character, index);

    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      backgroundColor: isSelected ? colors.primary : colors.mutedBackground,
      hoverColor: isSelected
          ? colors.primary
          : colors.mutedBackground.withValues(
              alpha: AppOpacity.mutedHoverStrong,
            ),
      padding: AppPillMetrics.paddingForContent(
        fontSize: 12.0,
        vertical: AppSpacing.xs,
        normalHorizontal: AppSpacing.xsSm,
        trailingIconSize: display.label.isEmpty && display.genderIcon != null
            ? 13.0
            : null,
      ),
      semanticLabel: display.label.isNotEmpty
          ? '${index + 1} ${display.label}'
          : '${index + 1}',
      semanticSelected: isSelected,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${index + 1}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isSelected ? colors.onPrimary : colors.textPrimary,
            ),
          ),
          if (display.genderIcon != null) ...[
            const SizedBox(width: AppSpacing.xsSm / 2),
            Icon(
              display.genderIcon,
              size: 13,
              color: isSelected ? colors.onPrimary : display.color,
            ),
          ],
          if (display.label.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 90),
              child: Text(
                display.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  color: isSelected ? colors.onPrimary : colors.textPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

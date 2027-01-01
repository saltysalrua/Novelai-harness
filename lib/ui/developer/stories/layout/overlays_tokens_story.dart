import 'dart:async';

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
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'layout.overlays_tokens',
  category: DevStoryCategory.layout,
  title: 'Dialogs, Sheets, Toasts & Haptics',
  subtitle:
      'ui/core/widgets/app_{confirm,prompt,bottom_sheet,toast,undo_toast}*',
  icon: Icons.layers_outlined,
  estimatedHeight: 780,
  order: 10,
)
Widget buildLayoutOverlaysTokensStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperOverlaysTokensShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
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

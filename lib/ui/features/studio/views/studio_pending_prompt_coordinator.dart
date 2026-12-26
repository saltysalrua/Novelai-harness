import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 协调 Agent 暂停交互 (`ask_user` / 点数消耗确认) 的跨页通知横幅与顶层 Toast 生命周期。
class StudioPendingPromptCoordinator {
  static const String _bannerId = 'agent_pending_prompt';

  AgentQuestionPrompt? _lastNotifiedPrompt;
  VoidCallback? _dismissOverlayToast;

  void dismiss(StudioViewModel viewModel) {
    viewModel.bannerController.dismiss(_bannerId);
    _dismissOverlayToast?.call();
    _dismissOverlayToast = null;
  }

  void dispose() {
    _dismissOverlayToast?.call();
    _dismissOverlayToast = null;
  }

  /// Agent 触发暂停交互时：若用户不在 Agent 页，推送带一键直达操作的通知横幅；
  /// 回到 Agent 页或完成交互后自动收起。
  void sync({
    required BuildContext context,
    required bool mounted,
    required StudioViewModel viewModel,
    required bool isViewingAgentPage,
    required VoidCallback onNavigateToQuestion,
  }) {
    final activePrompt = viewModel.chat.activeQuestionPrompt;
    if (activePrompt == null) {
      _lastNotifiedPrompt = null;
      dismiss(viewModel);
      return;
    }

    if (isViewingAgentPage) {
      dismiss(viewModel);
      return;
    }

    if (identical(activePrompt, _lastNotifiedPrompt)) return;
    _lastNotifiedPrompt = activePrompt;
    if (!mounted) return;

    final l10n = context.l10n;
    final firstQuestion = activePrompt.questions.isNotEmpty
        ? activePrompt.questions.first
        : null;
    final headerText = firstQuestion?.header ?? '';
    final isPayment =
        activePrompt.isPayment ||
        headerText.contains('点数') ||
        headerText.contains('付费') ||
        headerText.toLowerCase().contains('anlas');
    final title = isPayment
        ? l10n.askCardNoticePaymentTitle
        : l10n.askCardNoticeQuestionTitle;
    final message = firstQuestion?.question.trim().isNotEmpty == true
        ? firstQuestion!.question.trim()
        : (headerText.isNotEmpty ? headerText : l10n.askCardDefaultHeader);
    final tone = isPayment ? AppToastTone.warning : AppToastTone.info;
    final icon = isPayment
        ? Icons.monetization_on_outlined
        : Icons.help_outline_rounded;

    if (isPayment) {
      AppHaptics.medium();
    } else {
      AppHaptics.light();
    }

    // 若当前顶部覆盖着设置弹窗等模态路由，直接在根 Overlay 弹出顶层提示，
    // 避免用户关闭弹窗回到宽屏三栏时底层残留多余横幅；否则推送工作台右上角常驻横幅。
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _dismissOverlayToast?.call();
      _dismissOverlayToast = showAppToast(
        context,
        title: title,
        message: message,
        tone: tone,
        icon: icon,
        duration: const Duration(seconds: 8),
        actionLabel: l10n.askCardNoticeAction,
        onAction: onNavigateToQuestion,
        alignment: Alignment.topCenter,
        margin: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          0,
        ),
      );
      return;
    }

    viewModel.bannerController.push(
      id: _bannerId,
      title: title,
      message: message,
      tone: tone,
      icon: icon,
      actionLabel: l10n.askCardNoticeAction,
      onAction: onNavigateToQuestion,
      autoDismiss: null,
    );
  }
}

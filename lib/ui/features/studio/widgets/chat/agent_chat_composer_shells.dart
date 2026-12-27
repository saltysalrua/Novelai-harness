import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';

/// 移动端 Stage B `+` 工具浮层：收纳图片附件、@词库与 /指令
Future<String?> showCompactChatToolsPopover(BuildContext anchorContext) {
  final colors = anchorContext.colors;
  final l10n = anchorContext.l10n;

  return showAnchoredPopover<String>(
    context: anchorContext,
    preferAbove: true,
    maxWidth: 260,
    maxHeight: 240,
    builder: (popCtx) {
      Widget tile({
        required Key key,
        required IconData icon,
        required String title,
        required String value,
      }) {
        return AppTactileSurface(
          key: key,
          tier: AppTactileTier.row,
          borderRadius: BorderRadius.circular(AppRadius.md),
          hoverColor: colors.mutedBackground.withValues(alpha: 0.6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          semanticLabel: title,
          semanticButton: true,
          onTap: () => Navigator.of(popCtx).pop(value),
          child: Row(
            children: [
              Icon(icon, size: 17, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tile(
              key: const ValueKey('chat_mobile_tool_attachment'),
              icon: Icons.attach_file_rounded,
              title: l10n.chatAddAttachmentTooltip,
              value: 'attachment',
            ),
            tile(
              key: const ValueKey('chat_mobile_tool_library'),
              icon: Icons.collections_bookmark_outlined,
              title: l10n.chatLibraryPickerTooltip,
              value: 'library',
            ),
            tile(
              key: const ValueKey('chat_mobile_tool_slash'),
              icon: Icons.terminal_rounded,
              title: '/',
              value: 'slash',
            ),
          ],
        ),
      );
    },
  );
}

/// 移动端 Stage B 悬浮毛玻璃胶囊输入栏：
/// 单行时呈现 L1 药丸胶囊，换行或附加图片/隐式词库时平滑过渡为 xl=16 圆角矩形；
/// 左 `+` (附件/@词库/指令) + 输入框 + 上下文圆环 + 正圆发送/停止键。
class AgentChatCompactFloatingComposer extends StatelessWidget {
  final ValueListenable<bool> hasFocusListenable;
  final ValueListenable<bool> hasDraftListenable;
  final ValueListenable<bool> compactExpandedListenable;
  final GlobalKey fieldSubtreeKey;
  final bool hasPendingAttachments;
  final Widget contextStatus;
  final Widget implicitAutoLinksPreview;
  final Widget attachmentPreview;
  final Widget Function(bool isExpanded) fieldBuilder;
  final Widget Function(bool hasDraft) sendButtonBuilder;
  final ValueChanged<BuildContext> onOpenToolsPopover;

  const AgentChatCompactFloatingComposer({
    super.key,
    required this.hasFocusListenable,
    required this.hasDraftListenable,
    required this.compactExpandedListenable,
    required this.fieldSubtreeKey,
    required this.hasPendingAttachments,
    required this.contextStatus,
    required this.implicitAutoLinksPreview,
    required this.attachmentPreview,
    required this.fieldBuilder,
    required this.sendButtonBuilder,
    required this.onOpenToolsPopover,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final Widget plusButton = Builder(
      builder: (btnCtx) => Stack(
        clipBehavior: Clip.none,
        children: [
          AppIconButton(
            key: const ValueKey('chat_mobile_tools_button'),
            icon: Icons.add_rounded,
            size: 36,
            iconSize: 19,
            radius: AppRadius.pill,
            tooltip: l10n.chatAddAttachmentTooltip,
            variant: AppIconButtonVariant.ghost,
            backgroundColor: colors.mutedBackground.withValues(alpha: 0.7),
            onPressed: () => onOpenToolsPopover(btnCtx),
          ),
          if (hasPendingAttachments)
            Positioned(
              top: 2,
              right: 2,
              child: IgnorePointer(
                child: Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final Widget send = ValueListenableBuilder<bool>(
      valueListenable: hasDraftListenable,
      builder: (context, hasDraft, _) => sendButtonBuilder(hasDraft),
    );

    // 统一 radius=25 + left/right/bottom=7 (25 - 7 = 18 = 36px 按钮半径)：
    // 单行(50px)为全圆药丸，展开时仅顶部向上舒展，底部 + / 上下文 / 发送按钮 0px 位移纹丝不动。
    const radius = 25.0;

    return ValueListenableBuilder<bool>(
      valueListenable: compactExpandedListenable,
      builder: (context, isExpanded, _) {
        final fieldWidget = KeyedSubtree(
          key: fieldSubtreeKey,
          child: fieldBuilder(isExpanded),
        );
        final dockContent = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            implicitAutoLinksPreview,
            attachmentPreview,
            AnimatedSize(
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.fast,
              ),
              curve: AppMotionCurves.smoothOut,
              alignment: Alignment.bottomCenter,
              child: isExpanded
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            9,
                            2,
                            9,
                            AppSpacing.sm,
                          ),
                          child: fieldWidget,
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            plusButton,
                            const Spacer(),
                            SizedBox(
                              height: 36,
                              child: Center(child: contextStatus),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            send,
                          ],
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        plusButton,
                        const SizedBox(width: 6),
                        Expanded(child: fieldWidget),
                        const SizedBox(width: 2),
                        SizedBox(
                          height: 36,
                          child: Center(child: contextStatus),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        send,
                      ],
                    ),
            ),
          ],
        );

        return ValueListenableBuilder<bool>(
          valueListenable: hasFocusListenable,
          child: dockContent,
          builder: (context, hasFocus, child) => AppFloatingDock(
            key: const ValueKey('mobile_chat_floating_composer'),
            surface: AppFloatingDockSurface.glassDock,
            radius: radius,
            borderColor: hasFocus
                ? colors.primary.withValues(alpha: 0.55)
                : null,
            padding: EdgeInsets.fromLTRB(7, isExpanded ? 10 : 7, 7, 7),
            child: child!,
          ),
        );
      },
    );
  }
}

/// 一体化现代聊天输入容器 (桌面端维持 L0 xl=16 圆角矩形 + L2 正圆形发送键):
/// 图片附件预览 + 多行文本域 + 底部单一聚合工具栏 (附件、合并模型/思考选择器、上下文、发送/停止)。
class AgentChatDesktopComposer extends StatelessWidget {
  final ValueListenable<bool> hasFocusListenable;
  final ValueListenable<bool> hasDraftListenable;
  final bool processingImage;
  final bool libraryPickerOpen;
  final Widget field;
  final Widget implicitAutoLinksPreview;
  final Widget attachmentPreview;
  final Widget modelThinkingTrigger;
  final Widget contextStatus;
  final Widget Function(bool hasDraft) sendButtonBuilder;
  final VoidCallback onPickImageFiles;
  final ValueChanged<BuildContext> onOpenLibraryMentionPicker;

  const AgentChatDesktopComposer({
    super.key,
    required this.hasFocusListenable,
    required this.hasDraftListenable,
    required this.processingImage,
    required this.libraryPickerOpen,
    required this.field,
    required this.implicitAutoLinksPreview,
    required this.attachmentPreview,
    required this.modelThinkingTrigger,
    required this.contextStatus,
    required this.sendButtonBuilder,
    required this.onPickImageFiles,
    required this.onOpenLibraryMentionPicker,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final attachment = AppAsyncIconButton(
      isLoading: processingImage,
      icon: Icons.attach_file_rounded,
      size: 28,
      iconSize: 16,
      tooltip: l10n.chatAddAttachmentTooltip,
      loadingTooltip: l10n.chatAddAttachmentTooltip,
      variant: AppIconButtonVariant.ghost,
      onPressed: onPickImageFiles,
    );
    final libraryPicker = Builder(
      builder: (btnCtx) => AppIconButton(
        key: const ValueKey('chat_library_picker_button'),
        icon: Icons.collections_bookmark_outlined,
        size: 28,
        iconSize: 15.5,
        tooltip: l10n.chatLibraryPickerTooltip,
        variant: libraryPickerOpen
            ? AppIconButtonVariant.primary
            : AppIconButtonVariant.ghost,
        onPressed: () => onOpenLibraryMentionPicker(btnCtx),
      ),
    );
    final Widget send = ValueListenableBuilder<bool>(
      valueListenable: hasDraftListenable,
      builder: (context, hasDraft, _) => sendButtonBuilder(hasDraft),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: hasFocusListenable,
      builder: (context, hasFocus, child) => AppCard(
        radius: AppRadius.xl,
        backgroundColor: colors.elevatedBackground,
        selectedBackgroundColor: colors.elevatedBackground,
        borderWidth: 0,
        isSelected: hasFocus,
        selectedBorderColor: colors.primary.withValues(alpha: 0.65),
        selectedBorderWidth: 1.2,
        child: child!,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          implicitAutoLinksPreview,
          attachmentPreview,
          field,
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
            child: Row(
              children: [
                attachment,
                const SizedBox(width: 2),
                libraryPicker,
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: modelThinkingTrigger,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                contextStatus,
                const SizedBox(width: AppSpacing.xs),
                send,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 聊天文本输入域：包装斜杠/提及补全焦点冒泡、边缘稳定选区与桌面/窄屏排版样式
class AgentChatMessageField extends StatelessWidget {
  final LayerLink layerLink;
  final GlobalKey inputFieldKey;
  final Object tapRegionGroupId;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final FocusOnKeyEventCallback onMessageKeyEvent;
  final FocusOnKeyEventCallback onSuggestionKeyEvent;
  final bool compactSingleLine;
  final bool compactExpanded;

  const AgentChatMessageField({
    super.key,
    required this.layerLink,
    required this.inputFieldKey,
    required this.tapRegionGroupId,
    required this.controller,
    required this.focusNode,
    required this.scrollController,
    required this.onMessageKeyEvent,
    required this.onSuggestionKeyEvent,
    this.compactSingleLine = false,
    this.compactExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CompositedTransformTarget(
      link: layerLink,
      child: Focus(
        onKeyEvent: onMessageKeyEvent,
        // 焦点冒泡先处理补全，避免 Enter 被外层发送快捷键抢走。
        child: Focus(
          onKeyEvent: onSuggestionKeyEvent,
          child: StableEdgeSelection(
            controller: scrollController,
            child: TextField(
              key: inputFieldKey,
              groupId: tapRegionGroupId,
              controller: controller,
              focusNode: focusNode,
              scrollController: scrollController,
              scrollPadding: EdgeInsets.zero,
              minLines: compactSingleLine ? 1 : 2,
              maxLines: 5,
              textAlignVertical: compactSingleLine && !compactExpanded
                  ? TextAlignVertical.center
                  : null,
              style: TextStyle(
                fontSize: compactExpanded ? 14 : 13.5,
                height: compactSingleLine && !compactExpanded ? 1.3 : 1.45,
                color: colors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: context.l10n.chatInputHint,
                hintMaxLines: compactSingleLine && !compactExpanded ? 1 : null,
                hintStyle: TextStyle(fontSize: 13, color: colors.textMuted),
                isDense: true,
                filled: false,
                contentPadding: compactExpanded
                    ? const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: AppSpacing.xs,
                      )
                    : (compactSingleLine
                          ? const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: 7,
                            )
                          : const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              10,
                              AppSpacing.md,
                              AppSpacing.xs,
                            )),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 发送 / 停止输出切换按钮（保留 ValueKey 与语义提示）
class AgentChatSendOrStopButton extends StatelessWidget {
  const AgentChatSendOrStopButton({
    super.key,
    required this.isStreaming,
    required this.hasDraft,
    required this.compact,
    required this.onStop,
    required this.onSend,
  });

  final bool isStreaming;
  final bool hasDraft;
  final bool compact;
  final VoidCallback onStop;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showStop = isStreaming && !hasDraft;
    final buttonSize = compact ? 36.0 : 30.0;
    final stopIconSize = compact ? 17.0 : 15.0;
    final sendIconSize = compact ? 18.0 : 16.0;

    return showStop
        ? AppIconButton(
            key: const ValueKey('chat_stop_button'),
            icon: Icons.stop_rounded,
            size: buttonSize,
            iconSize: stopIconSize,
            radius: AppRadius.pill,
            tooltip: compact ? l10n.chatStopOutputMobile : l10n.chatStopOutput,
            iconColor: colors.error,
            variant: AppIconButtonVariant.tonal,
            onPressed: onStop,
          )
        : AppAsyncIconButton(
            key: const ValueKey('chat_send_button'),
            isLoading: false,
            icon: Icons.arrow_upward_rounded,
            size: buttonSize,
            iconSize: sendIconSize,
            radius: AppRadius.pill,
            tooltip: isStreaming
                ? l10n.chatQueueFollowUpTooltip
                : l10n.chatSendTooltip,
            loadingTooltip: l10n.chatSendingTooltip,
            variant: AppIconButtonVariant.primary,
            onPressed: onSend,
          );
  }
}

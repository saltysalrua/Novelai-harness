import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_overlay_transition_shell.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_dispatcher.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_mention_panel.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_chat_composer_shells.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_chat_queued_messages_strip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/user_message_row.dart'
    show showChatFilePreviewDialog;
import 'package:novelai_harness/ui/features/studio/widgets/chat_context_status.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_image_thumbnail.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/slash_suggestion_panel.dart';
import 'package:pasteboard/pasteboard.dart';

part 'chat/agent_chat_composer_action_morph.dart';
part 'chat/agent_chat_input_attachments.dart';
part 'chat/agent_chat_input_draft.dart';
part 'chat/agent_chat_input_previews.dart';
part 'chat/agent_chat_input_send.dart';
part 'chat/agent_chat_input_suggestion_actions.dart';
part 'chat/agent_chat_input_suggestions.dart';
part 'chat/agent_chat_model_picker.dart';
part 'chat/agent_chat_model_picker_lists.dart';
part 'chat/agent_chat_model_picker_sheet.dart';

/// Agent 对话卡底部一体化输入与控制区 (桌面/移动端统一):
/// 图片附件预览 + 多行文本输入框 + 底部内嵌工具栏 (附件 / 模型与思考选择器 / 上下文 / 发送停止)
class AgentChatInputBar extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;

  /// 发送成功后的回调 (用于滚动到消息流底部)
  final VoidCallback? onSent;

  /// 斜杠指令触发的界面导航动作（打开回溯、会话管理、导出弹窗）
  final VoidCallback? onOpenRewind;
  final VoidCallback? onOpenSessions;
  final VoidCallback? onOpenExport;

  const AgentChatInputBar({
    super.key,
    required this.viewModel,
    this.onSent,
    this.onOpenRewind,
    this.onOpenSessions,
    this.onOpenExport,
    this.compact = false,
  });

  @override
  State<AgentChatInputBar> createState() => _AgentChatInputBarState();
}

/// 输入栏待发送图片附件：归一化后的 PNG 字节 (缩略图用) + 消息模型
class _PendingAttachment {
  final Uint8List bytes;
  final AgentMessageImage image;
  const _PendingAttachment({required this.bytes, required this.image});
}

class _AgentChatInputBarState extends State<AgentChatInputBar> {
  late final ChatMentionTextController _inputController;
  final ScrollController _inputScrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();
  final GlobalKey _inputFieldKey = GlobalKey();
  final GlobalKey _fieldSubtreeKey = GlobalKey();
  final GlobalKey _composerShellKey = GlobalKey();
  final LayerLink _layerLink = LayerLink();
  final LayerLink _composerLayerLink = LayerLink();
  final Object _composerTapRegionGroupId = Object();
  final OverlayPortalController _overlayController = OverlayPortalController();

  /// 待发送图片/动图/视频分帧附件 (粘贴/选择文件后暂存)
  final List<_PendingAttachment> _pendingAttachments = [];

  /// 待发送文本/代码/配置文件附件
  final List<AgentMessageFile> _pendingFiles = [];

  /// 通过 `/skill` 挂载到本轮对话的技能胶囊列表
  final List<SlashSkillChipInfo> _stagedSkills = [];

  /// 通过 `/session` 授权并引用到本轮对话的历史会话胶囊列表
  final List<SlashSessionChipInfo> _stagedSessions = [];

  /// 附件归一化进行中 (预览栏显示处理指示)
  bool _processingImage = false;

  /// 当前展示的斜杠指令或 `@` 词库补全建议与面板开关态（支持关闭退场动效）
  List<SlashSuggestion> _suggestions = const [];
  SlashCommandCategory? _slashCategoryFilter;
  String? _expandedSlashCommand;
  bool _forceSlashPaletteOpen = false;
  List<MentionSuggestionItem> _mentionSuggestions = const [];
  ActiveCharacterMention? _activeMention;
  String? _mentionCategoryFilter;
  PromptLibrarySeriesGroup? _expandedMentionSeries;
  bool _suggestionsVisible = false;
  int _selectedIndex = 0;

  /// 模型与思考档位浮层 / 词库关联浮层是否打开
  bool _pickerOpen = false;
  bool _libraryPickerOpen = false;

  /// 正文隐式自动关联到的词库项（实时透明展示）及本轮手动排除集合
  List<ImplicitLibraryMatch> _implicitMatches = const [];
  final Set<String> _suppressedImplicitKeys = {};
  Timer? _implicitMatchDebounceTimer;
  String? _lastSerializedDraft;

  /// 窄粒度状态通知器：仅在焦点、草稿非空态或移动端展开态布尔翻转时触发局部重建，
  /// 避免逐键或光标移动重绘整个输入栏与悬浮坞。
  final ValueNotifier<bool> _hasFocusNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hasDraftNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _compactExpandedNotifier = ValueNotifier<bool>(
    false,
  );

  /// 模型触发器单行文字宽度测量缓存（仅在标签或字体度量变化时重新分配 TextPainter）
  _ModelTriggerWidthCache? _modelTriggerWidthCache;

  /// 会话用量 Tooltip 轻量缓存（仅在会话、消息边界、累计用量、缓存亲和度或语言变化时重算）
  _SessionUsageTooltipCache? _sessionUsageTooltipCache;

  /// 按 Esc 后记录当前输入，避免同类补全立即重新弹出
  String _dismissedToken = '';

  /// 输入框实测宽度 (帧后回调中缓存，禁止在 build/layout 阶段读 size)
  double _fieldWidth = 320.0;

  /// 已套用的回溯草稿代数，避免同一轮恢复被重复写进输入框。
  int _appliedRestoreEpoch = 0;

  /// 已排进帧后回调、尚未写入输入框的回溯代数。
  int? _scheduledRestoreEpoch;

  /// 已套用的词库角色插入代数，避免重复插入。
  int _appliedInsertionEpoch = 0;

  /// 已排进帧后回调的词库角色插入代数。
  int? _scheduledInsertionEpoch;

  @override
  void initState() {
    super.initState();
    _inputController = ChatMentionTextController(
      entriesProvider: () => widget.viewModel.library.entries,
      mentionIndexProvider: () => widget.viewModel.library.mentionIndex,
      onChipRemoved: () {
        if (mounted) _inputFocusNode.requestFocus();
      },
      onChipTap: _handleMentionChipTap,
    );
    final restore = widget.viewModel.chat.composerRestore;
    if (restore != null) {
      _appliedRestoreEpoch = restore.epoch;
      _inputController.setSerializedText(restore.text);
      _pendingAttachments.addAll(_attachmentsFrom(restore.images));
      _pendingFiles.addAll(restore.files.take(kMaxChatFileAttachments));
      widget.viewModel.chat.acknowledgeComposerRestore(restore.epoch);
      _scheduleComposerFocus();
    } else {
      final draft = widget.viewModel.chat.chatDraft;
      _inputController.setSerializedText(draft);
      final insertion = widget.viewModel.chat.composerInsertion;
      if (insertion != null) {
        _appliedInsertionEpoch = insertion.epoch;
        widget.viewModel.chat.acknowledgeComposerInsertion(insertion.epoch);
        if (insertion.focus) {
          _scheduleComposerFocus();
          _scheduleRevealCaret();
        }
      }
    }
    final initialSerialized = _inputController.toSerializedText();
    _lastSerializedDraft = initialSerialized;
    _inputController.addListener(_handleDraftChanged);
    _inputController.addListener(_updateComposerSuggestions);
    _inputFocusNode.addListener(_handleInputFocusChanged);
    widget.viewModel.promptLibraryNotifier.addListener(_onPromptLibraryChanged);
    _refreshImplicitMatches(notify: false, serializedText: initialSerialized);
    _syncComposerNotifiers(serialized: initialSerialized);
    // 焦点节点自身拦截 Ctrl+V / Ctrl+C / Ctrl+X：
    // 粘贴支持文本角色解码与图片附件，复制/剪切将行内卡片占位符还原为 @[标题]。
    _inputFocusNode.onKeyEvent = _handleInputNodeKeyEvent;
  }

  @override
  void didUpdateWidget(covariant AgentChatInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      oldWidget.viewModel.promptLibraryNotifier.removeListener(
        _onPromptLibraryChanged,
      );
      widget.viewModel.promptLibraryNotifier.addListener(
        _onPromptLibraryChanged,
      );
    }
    final restore = widget.viewModel.chat.composerRestore;
    if (restore != null && restore.epoch != _appliedRestoreEpoch) {
      // 回溯发生在本栏已挂载时 (例如 /undo)：等本帧布局结束后再改控制器，
      // 避免在 build 期间改文本触发补全 setState。
      if (_scheduledRestoreEpoch != restore.epoch) {
        final epoch = restore.epoch;
        _scheduledRestoreEpoch = epoch;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scheduledRestoreEpoch = null;
          final current = widget.viewModel.chat.composerRestore;
          if (current == null || current.epoch != epoch) return;
          _appliedRestoreEpoch = epoch;
          _applyComposerRestore(current);
        });
      }
      return;
    }

    final insertion = widget.viewModel.chat.composerInsertion;
    if (insertion != null && insertion.epoch != _appliedInsertionEpoch) {
      if (_scheduledInsertionEpoch != insertion.epoch) {
        final epoch = insertion.epoch;
        _scheduledInsertionEpoch = epoch;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scheduledInsertionEpoch = null;
          final current = widget.viewModel.chat.composerInsertion;
          if (current == null || current.epoch != epoch) return;
          _appliedInsertionEpoch = epoch;
          _applyComposerInsertion(current);
        });
      }
      return;
    }

    if (!identical(oldWidget.viewModel, widget.viewModel) &&
        widget.viewModel.chat.chatDraft !=
            _inputController.toSerializedText()) {
      _inputController.setSerializedText(widget.viewModel.chat.chatDraft);
    }
  }

  @override
  void dispose() {
    _cancelImplicitMatchDebounce();
    _inputController.removeListener(_handleDraftChanged);
    _inputController.removeListener(_updateComposerSuggestions);
    _inputFocusNode.removeListener(_handleInputFocusChanged);
    widget.viewModel.promptLibraryNotifier.removeListener(
      _onPromptLibraryChanged,
    );
    _hasFocusNotifier.dispose();
    _hasDraftNotifier.dispose();
    _compactExpandedNotifier.dispose();
    _inputController.dispose();
    _inputScrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _mutateState(VoidCallback fn) => setState(fn);

  Widget _buildSendOrStopButton({
    required bool isStreaming,
    required bool hasDraft,
    required bool compact,
  }) {
    final showStop = isStreaming && !hasDraft;
    return _ComposerActionMorph(
      isStreaming: showStop,
      child: AgentChatSendOrStopButton(
        isStreaming: isStreaming,
        hasDraft: hasDraft,
        compact: compact,
        onStop: widget.viewModel.chat.abortChat,
        onSend: _handleSend,
      ),
    );
  }

  bool _shouldShowCacheAffinityHint(
    LlmProviderConfig activeProvider,
    LlmModelConfig activeModel,
  ) {
    if (activeModel.cacheConfig.affinity != LlmCacheAffinity.off) return false;
    final host = Uri.tryParse(activeProvider.baseUrl.trim())?.host
        .toLowerCase();
    const officialHosts = {
      'api.openai.com',
      'api.anthropic.com',
      'generativelanguage.googleapis.com',
      'api.deepseek.com',
    };
    return host == null || !officialHosts.contains(host);
  }

  @override
  Widget build(BuildContext context) {
    final activeProvider = widget.viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final currentEffort = widget.viewModel.currentThinkingEffort;
    final isStreaming = widget.viewModel.chat.isChatStreaming;
    final contextStatus = ChatContextStatus(
      usage: widget.viewModel.chat.contextUsageSnapshot,
      modelName: '${activeProvider.name} · ${activeModel.name}',
      activeModelKey: '${activeProvider.name}/${activeModel.id}',
      sessionModelUsage: widget.viewModel.chat.sessionModelUsage,
      cacheHealthBuilder: widget.viewModel.chat.analyzeSessionCacheHealth,
      liveListenable: widget.viewModel.chat,
      liveSnapshotReader: () => (
        usage: widget.viewModel.chat.contextUsageSnapshot,
        sessionModelUsage: widget.viewModel.chat.sessionModelUsage,
        cacheHealth: widget.viewModel.chat.analyzeSessionCacheHealth(),
      ),
      showCacheAffinityHint: _shouldShowCacheAffinityHint(
        activeProvider,
        activeModel,
      ),
      sessionUsageBuilder: _buildSessionUsageTooltip,
      compact: widget.compact,
      preferAbove: widget.compact,
    );

    final topContextBars = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildStagedSessionsPreview(),
        _buildStagedSkillsPreview(),
        _buildImplicitAutoLinksPreview(),
      ],
    );

    final composerShell = widget.compact
        ? AgentChatCompactFloatingComposer(
            hasFocusListenable: _hasFocusNotifier,
            hasDraftListenable: _hasDraftNotifier,
            compactExpandedListenable: _compactExpandedNotifier,
            fieldSubtreeKey: _fieldSubtreeKey,
            processingImage: _processingImage,
            hasPendingAttachments:
                _pendingAttachments.isNotEmpty || _pendingFiles.isNotEmpty,
            contextStatus: contextStatus,
            implicitAutoLinksPreview: topContextBars,
            attachmentPreview: _buildAttachmentPreview(),
            fieldBuilder: (isExpanded) => _buildMessageField(
              compactSingleLine: true,
              compactExpanded: isExpanded,
            ),
            sendButtonBuilder: (hasDraft) => _buildSendOrStopButton(
              isStreaming: isStreaming,
              hasDraft: hasDraft,
              compact: true,
            ),
            onOpenToolsPopover: _openToolsPopover,
          )
        : AgentChatDesktopComposer(
            hasFocusListenable: _hasFocusNotifier,
            hasDraftListenable: _hasDraftNotifier,
            processingImage: _processingImage,
            libraryPickerOpen: _libraryPickerOpen,
            field: _buildMessageField(),
            implicitAutoLinksPreview: topContextBars,
            attachmentPreview: _buildAttachmentPreview(),
            modelThinkingTrigger: _buildModelThinkingTrigger(
              activeModel,
              currentEffort,
            ),
            contextStatus: contextStatus,
            sendButtonBuilder: (hasDraft) => _buildSendOrStopButton(
              isStreaming: isStreaming,
              hasDraft: hasDraft,
              compact: false,
            ),
            onOpenToolsPopover: _openToolsPopover,
          );

    return Padding(
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.sm,
            )
          : const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.md,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 斜杠指令与 @词库补全悬浮层 (渲染到根 Overlay，锚定在整条输入栏上方)
          OverlayPortal(
            controller: _overlayController,
            overlayChildBuilder: _buildSlashOverlay,
          ),
          AgentChatQueuedMessagesStrip(
            viewModel: widget.viewModel,
            compact: widget.compact,
          ),
          CompositedTransformTarget(
            link: _composerLayerLink,
            child: KeyedSubtree(key: _composerShellKey, child: composerShell),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageField({
    bool compactSingleLine = false,
    bool compactExpanded = false,
  }) => AgentChatMessageField(
    layerLink: _layerLink,
    inputFieldKey: _inputFieldKey,
    tapRegionGroupId: _composerTapRegionGroupId,
    controller: _inputController,
    focusNode: _inputFocusNode,
    scrollController: _inputScrollController,
    onMessageKeyEvent: _handleMessageKeyEvent,
    onSuggestionKeyEvent: _handleComposerSuggestionKey,
    compactSingleLine: compactSingleLine,
    compactExpanded: compactExpanded,
  );
}

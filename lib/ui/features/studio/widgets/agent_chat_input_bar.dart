import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/types.dart';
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

  void _applyComposerInsertion(ComposerInsertion insertion) {
    final currentText = _inputController.toSerializedText();
    final draft = widget.viewModel.chat.chatDraft;
    final nextText = currentText == draft
        ? currentText
        : (draft.endsWith(insertion.text)
              ? draft
              : '$currentText${insertion.text}');
    _inputController.setSerializedText(nextText);
    widget.viewModel.chat.acknowledgeComposerInsertion(insertion.epoch);
    if (insertion.focus) {
      _scheduleComposerFocus();
    }
    _scheduleRevealCaret();
  }

  void _onPromptLibraryChanged() {
    if (!mounted) return;
    _inputController.upgradeRawMentions();
    _updateComposerSuggestions();
    _refreshImplicitMatches();
  }

  void _applyComposerRestore(ComposerRestore restore) {
    _cancelImplicitMatchDebounce();
    _inputController.setSerializedText(restore.text);
    setState(() {
      _pendingAttachments
        ..clear()
        ..addAll(_attachmentsFrom(restore.images));
      _pendingFiles
        ..clear()
        ..addAll(restore.files.take(kMaxChatFileAttachments));
    });
    _syncComposerNotifiers();
    widget.viewModel.chat.acknowledgeComposerRestore(restore.epoch);
    _scheduleComposerFocus();
    _scheduleRevealCaret();
  }

  List<_PendingAttachment> _attachmentsFrom(List<AgentMessageImage> images) {
    final result = <_PendingAttachment>[];
    for (final image in images) {
      if (image.base64.isEmpty) continue;
      if (result.length >= kMaxChatImageAttachments) break;
      result.add(_PendingAttachment(bytes: image.bytes, image: image));
    }
    return result;
  }

  void _scheduleComposerFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocusNode.requestFocus();
    });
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

  static const Duration _implicitMatchDebounce =
      AppMotionDurations.searchDebounce;

  String? _lastSerializedDraft;

  void _cancelImplicitMatchDebounce() {
    _implicitMatchDebounceTimer?.cancel();
    _implicitMatchDebounceTimer = null;
  }

  void _syncComposerNotifiers({String? serialized}) {
    final draftText =
        serialized ??
        _lastSerializedDraft ??
        _inputController.toSerializedText();
    final hasDraft =
        draftText.trim().isNotEmpty ||
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _stagedSkills.isNotEmpty ||
        _stagedSessions.isNotEmpty;
    if (_hasDraftNotifier.value != hasDraft) {
      _hasDraftNotifier.value = hasDraft;
    }

    final rawText = _inputController.text;
    final hasExtraRows =
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _processingImage ||
        _implicitMatches.isNotEmpty ||
        _stagedSkills.isNotEmpty ||
        _stagedSessions.isNotEmpty;
    final isExpanded =
        hasExtraRows || rawText.contains('\n') || rawText.runes.length >= 16;
    if (_compactExpandedNotifier.value != isExpanded) {
      _compactExpandedNotifier.value = isExpanded;
    }
  }

  void _handleDraftChanged() {
    final serialized = _inputController.toSerializedText();
    // 仅在文本内容真正变化时同步草稿并调度防抖隐式匹配，移动光标零扫描
    if (serialized == _lastSerializedDraft) return;
    _lastSerializedDraft = serialized;
    widget.viewModel.chat.updateChatDraft(serialized);
    _syncComposerNotifiers(serialized: serialized);
    _scheduleImplicitMatchRefresh(serialized);
  }

  void _scheduleImplicitMatchRefresh(String serialized) {
    _implicitMatchDebounceTimer?.cancel();
    if (serialized.trim().isEmpty) {
      _implicitMatchDebounceTimer = null;
      _refreshImplicitMatches(serializedText: serialized);
      return;
    }
    _implicitMatchDebounceTimer = Timer(_implicitMatchDebounce, () {
      _implicitMatchDebounceTimer = null;
      if (!mounted) return;
      _refreshImplicitMatches(serializedText: serialized);
    });
  }

  void _refreshImplicitMatches({bool notify = true, String? serializedText}) {
    _cancelImplicitMatchDebounce();
    final serialized = serializedText ?? _inputController.toSerializedText();
    final mentionIndex = widget.viewModel.library.mentionIndex;
    final next = previewImplicitLibraryMatches(
      serialized,
      mentionIndex.entries,
      suppressedKeys: _suppressedImplicitKeys,
      index: mentionIndex,
    );
    var changed = next.length != _implicitMatches.length;
    if (!changed) {
      for (var i = 0; i < next.length; i++) {
        if (next[i].key != _implicitMatches[i].key) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    if (notify && mounted) {
      setState(() => _implicitMatches = next);
    } else {
      _implicitMatches = next;
    }
    _syncComposerNotifiers(serialized: serialized);
  }

  Future<void> _handleMentionChipTap(
    int tokenIndex,
    String rawToken,
    BuildContext chipContext,
  ) async {
    if (!mounted) return;
    await showAnchoredPopover<void>(
      context: chipContext,
      preferAbove: true,
      minWidth: widget.compact ? 280 : 260,
      maxWidth: widget.compact ? 380 : 320,
      maxHeight: 380,
      builder: (_) => MentionChipPopoverSheet(
        rawToken: rawToken,
        allEntries: widget.viewModel.library.entries,
        onSwapToken: (nextToken) {
          _inputController.replaceTokenAt(tokenIndex, nextToken);
          _inputFocusNode.requestFocus();
          _scheduleRevealCaret();
        },
        onAppendToken: (token) {
          _inputController.appendMentionAtCursor(token);
          _inputFocusNode.requestFocus();
          _scheduleRevealCaret();
        },
        onRemove: () {
          _inputController.removeTokenAt(tokenIndex);
          _inputFocusNode.requestFocus();
        },
      ),
    );
  }

  Future<void> _openLibraryMentionPicker(BuildContext anchorContext) async {
    if (!mounted) return;
    setState(() => _libraryPickerOpen = true);
    final viewportSize = MediaQuery.sizeOf(context);
    final viewportPadding = MediaQuery.paddingOf(context);
    final safeCompactWidth =
        (viewportSize.width -
                viewportPadding.left -
                viewportPadding.right -
                AppSpacing.md * 2)
            .clamp(260.0, 440.0)
            .toDouble();
    final minWidth = widget.compact ? safeCompactWidth : 320.0;
    final maxWidth = widget.compact ? safeCompactWidth : 380.0;
    try {
      await showAnchoredPopover<void>(
        context: anchorContext,
        preferAbove: true,
        minWidth: minWidth,
        maxWidth: maxWidth,
        maxHeight: 440,
        builder: (_) => ListenableBuilder(
          listenable: widget.viewModel.promptLibraryNotifier,
          builder: (context, _) => LibraryMentionPickerSheet(
            entries: widget.viewModel.library.entries,
            referencedTokensProvider: () =>
                _inputController.referencedNormalizedTokens(),
            onToggleToken: (token) {
              final ref = _inputController.referencedNormalizedTokens();
              if (ref.contains(token.trim().toLowerCase())) {
                _inputController.removeMentionByToken(token);
              } else {
                _inputController.appendMentionAtCursor(token);
              }
            },
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _libraryPickerOpen = false);
        _inputFocusNode.requestFocus();
        _scheduleRevealCaret();
      }
    }
  }

  /// 失焦时收起补全面板，重新聚焦时按当前文本重算
  void _handleInputFocusChanged() {
    final focused = _inputFocusNode.hasFocus;
    if (_hasFocusNotifier.value != focused) {
      _hasFocusNotifier.value = focused;
    }
    if (focused) {
      _updateComposerSuggestions();
    } else {
      _hideSuggestions();
    }
  }

  bool get _isComposing {
    final range = _inputController.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  KeyEventResult _handleMessageKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter ||
        _isComposing) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final isPrimary = context.platform == TargetPlatform.macOS
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    if (widget.viewModel.chat.isChatStreaming &&
        isPrimary &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed) {
      _handleSend(steeringOverride: true);
      return KeyEventResult.handled;
    }
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (keyboard.isShiftPressed) {
      _insertTextAtSelection('\n');
      return KeyEventResult.handled;
    }
    // 生成中 Enter 默认按当前队列模式投递（顺延 / 插话），停止仍用停止键或 Esc
    _handleSend();
    return KeyEventResult.handled;
  }

  void _handleSend({bool? steeringOverride}) {
    if (_isComposing) return;
    final isStreaming = widget.viewModel.chat.isChatStreaming;
    final text = _inputController.toSerializedText().trim();
    final attachments = List<_PendingAttachment>.of(_pendingAttachments);
    final files = List<AgentMessageFile>.of(_pendingFiles);
    final stagedSkills = List<SlashSkillChipInfo>.of(_stagedSkills);
    final stagedSessions = List<SlashSessionChipInfo>.of(_stagedSessions);
    if (text.isEmpty &&
        attachments.isEmpty &&
        files.isEmpty &&
        stagedSkills.isEmpty &&
        stagedSessions.isEmpty) {
      return;
    }

    final parsedSlash = parseSlashCommandInput(text);
    final stagedSkillContext = stagedSkills.isNotEmpty
        ? formatSkillContextBlockByIds(
            stagedSkills.map((s) => s.id),
            widget.viewModel.availableSkills,
          )
        : null;
    final stagedSessionContext = stagedSessions.isNotEmpty
        ? formatSessionReferenceContextBlock(stagedSessions)
        : null;
    final combinedStagedParts = <String>[
      if (stagedSkillContext != null && stagedSkillContext.trim().isNotEmpty)
        stagedSkillContext.trim(),
      if (stagedSessionContext != null &&
          stagedSessionContext.trim().isNotEmpty)
        stagedSessionContext.trim(),
    ];
    final combinedStagedContext = combinedStagedParts.isEmpty
        ? null
        : combinedStagedParts.join('\n\n');

    if (parsedSlash != null) {
      if (isStreaming && !parsedSlash.command.allowedWhileStreaming) {
        _showNotice(context.l10n.vmChatSlashBusy);
        return;
      }
      if ((attachments.isNotEmpty || files.isNotEmpty) &&
          !parsedSlash.command.supportsTrailingPrompt) {
        _showNotice(context.l10n.vmChatSlashNoImage);
        return;
      }

      final suppressed = Set<String>.from(_suppressedImplicitKeys);
      final imagesPayload = attachments.isEmpty
          ? null
          : [for (final a in attachments) a.image];
      final filesPayload = files.isEmpty ? null : files;

      _cancelImplicitMatchDebounce();
      _lastSerializedDraft = '';
      _inputController.clearAll();
      widget.viewModel.chat.updateChatDraft('');
      _hideSuggestions();
      _syncComposerNotifiers(serialized: '');
      unawaited(
        _runSlashSend(
          text: text,
          imagesPayload: imagesPayload,
          filesPayload: filesPayload,
          suppressed: suppressed,
          extraLlmContext: combinedStagedContext,
          steeringOverride: steeringOverride,
        ),
      );
      return;
    }

    // 仅图片/动图/视频视觉附件需要多模态模型；纯文本/代码文件附件所有模型均可发送
    if (attachments.isNotEmpty && !_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionNotice);
      return;
    }

    final String effectiveText;
    if (text.isNotEmpty || attachments.isNotEmpty || files.isNotEmpty) {
      effectiveText = text;
    } else if (stagedSessions.isNotEmpty) {
      effectiveText = context.l10n.slashSessionSendDefaultPrompt(
        stagedSessions.map((s) => s.title).join('、'),
      );
    } else if (stagedSkills.isNotEmpty) {
      effectiveText = context.l10n.slashSkillSendDefaultPrompt(
        stagedSkills.map((s) => s.name).join('、'),
      );
    } else {
      effectiveText = text;
    }

    final suppressed = Set<String>.from(_suppressedImplicitKeys);
    final imagesPayload = attachments.isEmpty
        ? null
        : [for (final a in attachments) a.image];
    final filesPayload = files.isEmpty ? null : files;

    if (isStreaming) {
      final enqueued = widget.viewModel.chat.enqueueChatMessage(
        effectiveText,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: combinedStagedContext,
        steering: steeringOverride ?? false,
      );
      if (!enqueued) return;
      _clearComposerAfterSend();
      return;
    }

    _clearComposerAfterSend();
    unawaited(
      widget.viewModel.chat.sendChatMessage(
        effectiveText,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: combinedStagedContext,
      ),
    );
    widget.onSent?.call();
  }

  void _clearComposerAfterSend() {
    _cancelImplicitMatchDebounce();
    _lastSerializedDraft = '';
    _inputController.clearAll();
    widget.viewModel.chat.updateChatDraft('');
    setState(() {
      _pendingAttachments.clear();
      _pendingFiles.clear();
      _stagedSkills.clear();
      _stagedSessions.clear();
      _suppressedImplicitKeys.clear();
      _implicitMatches = const [];
    });
    _syncComposerNotifiers(serialized: '');
  }

  Future<void> _runSlashSend({
    required String text,
    required List<AgentMessageImage>? imagesPayload,
    required List<AgentMessageFile>? filesPayload,
    required Set<String> suppressed,
    required String? extraLlmContext,
    bool? steeringOverride,
  }) async {
    final result = await widget.viewModel.chat.executeSlashCommand(text);
    if (!mounted) return;

    if (result.mountedSkill case final skill?) {
      _mountStagedSkill(skill);
    }
    if (result.mountedSession case final session?) {
      _mountStagedSession(session);
    }
    if (result.toastMessage case final msg? when msg.trim().isNotEmpty) {
      _showSlashToast(msg, warning: result.isWarningToast);
    }
    if (result.uiAction case final action?) {
      _handleSlashUiAction(action);
    }

    final forwarded = result.forwardPrompt?.trim();
    if (forwarded == null || forwarded.isEmpty) return;

    // 切换模型后实时校验新激活模型的视觉能力
    if (imagesPayload != null &&
        imagesPayload.isNotEmpty &&
        !_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionNotice);
      return;
    }

    final combinedExtra = [
      if (extraLlmContext != null && extraLlmContext.trim().isNotEmpty)
        extraLlmContext.trim(),
      if (result.forwardLlmContext != null &&
          result.forwardLlmContext!.trim().isNotEmpty)
        result.forwardLlmContext!.trim(),
    ].join('\n\n');
    final resolvedExtra = combinedExtra.isEmpty ? null : combinedExtra;

    setState(() {
      _pendingAttachments.clear();
      _pendingFiles.clear();
      _stagedSkills.clear();
      _stagedSessions.clear();
      _suppressedImplicitKeys.clear();
      _implicitMatches = const [];
    });
    _syncComposerNotifiers(serialized: '');

    if (widget.viewModel.chat.isChatStreaming) {
      widget.viewModel.chat.enqueueChatMessage(
        forwarded,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: resolvedExtra,
        steering: steeringOverride ?? false,
      );
      return;
    }

    unawaited(
      widget.viewModel.chat.sendChatMessage(
        forwarded,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: resolvedExtra,
      ),
    );
    widget.onSent?.call();
  }

  void _consumeSlashDispatchResult(SlashDispatchResult result) {
    if (result.mountedSkill case final skill?) {
      _mountStagedSkill(skill);
    }
    if (result.mountedSession case final session?) {
      _mountStagedSession(session);
    }
    if (result.toastMessage case final msg? when msg.trim().isNotEmpty) {
      _showSlashToast(msg, warning: result.isWarningToast);
    }
    if (result.uiAction case final action?) {
      _handleSlashUiAction(action);
    }
  }

  void _handleSlashUiAction(SlashUiAction action) {
    switch (action) {
      case SlashUiAction.openRewind:
        widget.onOpenRewind?.call();
      case SlashUiAction.openSessions:
        widget.onOpenSessions?.call();
      case SlashUiAction.openExport:
        widget.onOpenExport?.call();
    }
  }

  void _mountStagedSkill(SlashSkillChipInfo skill) {
    if (_stagedSkills.any((s) => s.id == skill.id)) return;
    setState(() => _stagedSkills.add(skill));
    _syncComposerNotifiers();
  }

  void _toggleStagedSkill(SlashSkillChipInfo skill) {
    final existingIdx = _stagedSkills.indexWhere((s) => s.id == skill.id);
    setState(() {
      if (existingIdx >= 0) {
        _stagedSkills.removeAt(existingIdx);
      } else {
        _stagedSkills.add(skill);
      }
    });
    _syncComposerNotifiers();
  }

  void _mountStagedSession(SlashSessionChipInfo session) {
    if (_stagedSessions.any((s) => s.id == session.id)) return;
    setState(() => _stagedSessions.add(session));
    _syncComposerNotifiers();
  }

  void _toggleStagedSession(SlashSessionChipInfo session) {
    final existingIdx = _stagedSessions.indexWhere((s) => s.id == session.id);
    if (existingIdx >= 0) {
      setState(() => _stagedSessions.removeAt(existingIdx));
      widget.viewModel.chat.revokeSessionReference(session.id);
    } else {
      setState(() => _stagedSessions.add(session));
      widget.viewModel.chat.grantSessionReference(session.id, session.title);
    }
    _syncComposerNotifiers();
  }

  void _showSlashToast(String message, {bool warning = false}) {
    showAppToast(
      context,
      message: message,
      tone: warning ? AppToastTone.warning : AppToastTone.info,
      duration: AppToastDurations.short,
      enableBlur: false,
    );
  }

  /// 当前激活模型是否支持图片输入
  bool _isActiveModelMultimodal() =>
      widget.viewModel.config.activeLlmProvider.activeModel.isMultimodal;

  void _showNotice(String message) {
    showAppToast(
      context,
      message: message,
      tone: AppToastTone.warning,
      duration: AppToastDurations.short,
      enableBlur: false,
    );
  }

  // ------------------ 图片附件 (粘贴 / 选择文件) ------------------

  /// 焦点节点按键拦截：处理 Ctrl+V（含图片/角色解码）以及含角色卡片选区的 Ctrl+C / Ctrl+X
  KeyEventResult _handleInputNodeKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isPrimary = context.platform == TargetPlatform.macOS
        ? HardwareKeyboard.instance.isMetaPressed
        : HardwareKeyboard.instance.isControlPressed;
    if (!isPrimary) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyV) {
      unawaited(_handlePaste());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX) {
      final sel = _inputController.selection;
      if (sel.isValid &&
          !sel.isCollapsed &&
          _inputController.containsMentionInRange(sel.start, sel.end)) {
        final serialized = _inputController.serializeRange(sel.start, sel.end);
        unawaited(Clipboard.setData(ClipboardData(text: serialized)));
        if (key == LogicalKeyboardKey.keyX) {
          _insertTextAtSelection('');
        }
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  EditableTextState? _findEditableText() {
    final root = _inputFieldKey.currentContext;
    if (root is! Element) return null;
    EditableTextState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  void _scheduleRevealCaret() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_inputScrollController.hasClients) return;
      final editable = _findEditableText();
      final selection = _inputController.selection;
      if (editable == null || !editable.mounted || !selection.isValid) return;
      editable.bringIntoView(selection.extent);
    });
  }

  void _insertTextAtSelection(String text) {
    final value = _inputController.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final nextValue = TextEditingValue(
      text: value.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    final editable = _findEditableText();
    if (editable != null && editable.mounted) {
      editable.userUpdateTextEditingValue(
        nextValue,
        SelectionChangedCause.keyboard,
      );
    } else {
      _inputController.value = nextValue;
    }
    _scheduleRevealCaret();
  }

  /// 粘贴：剪贴板有文本时按默认行为插入光标处；
  /// 无文本时读取剪贴板图片并加入待发送附件 (截图/网页图片直接 Ctrl+V)
  Future<void> _handlePaste() async {
    final textData = await Clipboard.getData('text/plain');
    if (!mounted) return;
    final text = textData?.text;
    if (text != null && text.isNotEmpty) {
      _insertTextAtSelection(_inputController.encodeSerializedText(text));
      return;
    }

    final imageBytes = await Pasteboard.image;
    if (imageBytes == null || imageBytes.isEmpty) return;
    await _addImageAttachment(imageBytes);
  }

  /// 📎 按钮选择本地附件（支持静态图 / GIF 动图 / MP4 等视频 / 文本与代码文件）
  Future<void> _pickAttachmentFiles() async {
    final isDesktop = context.isDesktopPlatform;
    final files = await widget.viewModel.pickLocalFiles(
      type: isDesktop ? PickedFileKind.custom : PickedFileKind.any,
      allowedExtensions: isDesktop ? kChatAttachmentAllowedExtensions : null,
      loadBytes: !isDesktop,
    );
    for (final file in files) {
      if (!mounted) return;
      await _addPickedAttachment(file);
    }
  }

  Future<void> _addPickedAttachment(PickedFilePayload picked) async {
    setState(() => _processingImage = true);
    _syncComposerNotifiers();
    final result = await widget.viewModel.processPickedChatAttachment(picked);
    if (!mounted) return;
    setState(() => _processingImage = false);

    if (result.error != null) {
      _syncComposerNotifiers();
      _showNotice(result.error!);
      return;
    }
    if (result.image != null) {
      if (_pendingAttachments.length >= kMaxChatImageAttachments) {
        _syncComposerNotifiers();
        _showNotice(
          context.l10n.chatMaxAttachmentsNotice(kMaxChatImageAttachments),
        );
        return;
      }
      final img = result.image!;
      setState(() {
        _pendingAttachments.add(
          _PendingAttachment(bytes: img.bytes, image: img),
        );
      });
      _syncComposerNotifiers();
      if (!_isActiveModelMultimodal()) {
        _showNotice(context.l10n.chatModelNoVisionBeforeSendNotice);
      }
      return;
    }
    if (result.file != null) {
      if (_pendingFiles.length >= kMaxChatFileAttachments) {
        _syncComposerNotifiers();
        _showNotice(
          context.l10n.chatMaxFileAttachmentsNotice(kMaxChatFileAttachments),
        );
        return;
      }
      setState(() => _pendingFiles.add(result.file!));
      _syncComposerNotifiers();
    }
  }

  /// 归一化并加入待发送附件；超上限或解码失败时提示
  Future<void> _addImageAttachment(Uint8List rawBytes) async {
    if (_pendingAttachments.length >= kMaxChatImageAttachments) {
      _showNotice(
        context.l10n.chatMaxAttachmentsNotice(kMaxChatImageAttachments),
      );
      return;
    }

    setState(() => _processingImage = true);
    _syncComposerNotifiers();
    final image = await widget.viewModel.processPastedChatImage(rawBytes);
    if (!mounted) return;
    setState(() => _processingImage = false);

    if (image == null) {
      _syncComposerNotifiers();
      _showNotice(context.l10n.chatImageParseFailedNotice);
      return;
    }
    setState(() {
      _pendingAttachments.add(
        _PendingAttachment(bytes: image.bytes, image: image),
      );
    });
    _syncComposerNotifiers();
    if (!_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionBeforeSendNotice);
    }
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
    final host = Uri.tryParse(
      activeProvider.baseUrl.trim(),
    )?.host.toLowerCase();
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

  /// `+` 三合一工具浮层（桌面/窄屏共用）：收纳图片附件、@词库与 /指令
  Future<void> _openToolsPopover(BuildContext anchorContext) async {
    if (!mounted) return;
    final action = await showChatToolsPopover(anchorContext);

    if (!mounted || action == null) return;
    switch (action) {
      case 'attachment':
        await _pickAttachmentFiles();
      case 'library':
        if (anchorContext.mounted) {
          await _openLibraryMentionPicker(anchorContext);
        }
      case 'slash':
        _inputFocusNode.requestFocus();
        _dismissedToken = '';
        if (_inputController.text.trim().isEmpty) {
          _inputController.value = const TextEditingValue(
            text: '/',
            selection: TextSelection.collapsed(offset: 1),
          );
          _forceSlashPaletteOpen = false;
        } else if (!_inputController.text.startsWith('/')) {
          // 输入框已有草稿时不强行插入 `/` 破坏内容，直接唤起指令面板
          _forceSlashPaletteOpen = true;
        }
        _expandedSlashCommand = null;
        _slashCategoryFilter = null;
        _updateComposerSuggestions();
    }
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

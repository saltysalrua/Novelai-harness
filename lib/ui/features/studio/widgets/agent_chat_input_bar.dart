import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/usage_ledger_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_mention_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_context_status.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_image_attachment.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/slash_command_overlay.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'chat/agent_chat_input_suggestions.dart';
part 'chat/agent_chat_model_picker.dart';

/// 思考等级档位本地化展示名
String _localizedEffortLabel(AppLocalizations l10n, ThinkingEffort effort) =>
    switch (effort) {
      ThinkingEffort.none => l10n.chatThinkingEffortNone,
      ThinkingEffort.low => l10n.chatThinkingEffortLow,
      ThinkingEffort.medium => l10n.chatThinkingEffortMedium,
      ThinkingEffort.high => l10n.chatThinkingEffortHigh,
      ThinkingEffort.xhigh => l10n.chatThinkingEffortXHigh,
      ThinkingEffort.max => l10n.chatThinkingEffortMax,
    };

/// Agent 对话卡底部一体化输入与控制区 (桌面/移动端统一):
/// 图片附件预览 + 多行文本输入框 + 底部内嵌工具栏 (附件 / 模型与思考选择器 / 上下文 / 发送停止)
class AgentChatInputBar extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;

  /// 发送成功后的回调 (用于滚动到消息流底部)
  final VoidCallback? onSent;

  const AgentChatInputBar({
    super.key,
    required this.viewModel,
    this.onSent,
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
  final LayerLink _layerLink = LayerLink();
  final Object _composerTapRegionGroupId = Object();
  final OverlayPortalController _overlayController = OverlayPortalController();

  /// 待发送图片附件 (粘贴/选择文件后暂存)
  final List<_PendingAttachment> _pendingAttachments = [];

  /// 图片归一化进行中 (缩略图栏显示处理指示)
  bool _processingImage = false;

  /// 当前展示的斜杠指令或 `@` 词库补全建议与面板开关态（支持关闭退场动效）
  List<SlashSuggestion> _suggestions = const [];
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

  static const Duration _implicitMatchDebounce = Duration(milliseconds: 150);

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
        draftText.trim().isNotEmpty || _pendingAttachments.isNotEmpty;
    if (_hasDraftNotifier.value != hasDraft) {
      _hasDraftNotifier.value = hasDraft;
    }

    final rawText = _inputController.text;
    final hasExtraRows =
        _pendingAttachments.isNotEmpty ||
        _processingImage ||
        _implicitMatches.isNotEmpty;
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
      maxWidth: 320,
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
    try {
      await showAnchoredPopover<void>(
        context: anchorContext,
        preferAbove: true,
        maxWidth: 360,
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
    final isPrimary = Theme.of(context).platform == TargetPlatform.macOS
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
    if (text.isEmpty && attachments.isEmpty) return;

    if (isStreaming && text.startsWith('/')) {
      _showNotice(context.l10n.vmChatSlashNoImage);
      return;
    }

    // 图片附件需要当前模型具备视觉能力
    if (attachments.isNotEmpty && !_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionNotice);
      return;
    }

    final suppressed = Set<String>.from(_suppressedImplicitKeys);
    final imagesPayload = attachments.isEmpty
        ? null
        : [for (final a in attachments) a.image];

    if (isStreaming) {
      final enqueued = widget.viewModel.chat.enqueueChatMessage(
        text,
        images: imagesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        steering: steeringOverride ?? false,
      );
      if (!enqueued) return;
      _cancelImplicitMatchDebounce();
      _lastSerializedDraft = '';
      _inputController.clearAll();
      widget.viewModel.chat.updateChatDraft('');
      setState(() {
        _pendingAttachments.clear();
        _suppressedImplicitKeys.clear();
        _implicitMatches = const [];
      });
      _syncComposerNotifiers(serialized: '');
      return;
    }

    _cancelImplicitMatchDebounce();
    _lastSerializedDraft = '';
    _inputController.clearAll();
    widget.viewModel.chat.updateChatDraft('');
    setState(() {
      _pendingAttachments.clear();
      _suppressedImplicitKeys.clear();
      _implicitMatches = const [];
    });
    _syncComposerNotifiers(serialized: '');
    widget.viewModel.chat.sendChatMessage(
      text,
      images: imagesPayload,
      suppressedImplicitLibraryKeys: suppressed,
    );
    widget.onSent?.call();
  }

  /// 当前激活模型是否支持图片输入
  bool _isActiveModelMultimodal() =>
      widget.viewModel.config.activeLlmProvider.activeModel.isMultimodal;

  void _showNotice(String message) {
    showAppToast(
      context,
      message: message,
      tone: AppToastTone.warning,
      duration: const Duration(seconds: 2),
      enableBlur: false,
    );
  }

  // ------------------ 图片附件 (粘贴 / 选择文件) ------------------

  /// 焦点节点按键拦截：处理 Ctrl+V（含图片/角色解码）以及含角色卡片选区的 Ctrl+C / Ctrl+X
  KeyEventResult _handleInputNodeKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isPrimary = Theme.of(context).platform == TargetPlatform.macOS
        ? HardwareKeyboard.instance.isMetaPressed
        : HardwareKeyboard.instance.isControlPressed;
    if (!isPrimary) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyV) {
      _handlePaste();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX) {
      final sel = _inputController.selection;
      if (sel.isValid &&
          !sel.isCollapsed &&
          _inputController.containsMentionInRange(sel.start, sel.end)) {
        final serialized = _inputController.serializeRange(sel.start, sel.end);
        Clipboard.setData(ClipboardData(text: serialized));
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

  /// 📎 按钮选择本地图片文件
  Future<void> _pickImageFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (result == null) return;
    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) continue;
      await _addImageAttachment(bytes);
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
    final image = await processImageAttachment(rawBytes);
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
    final colors = context.colors;
    final l10n = context.l10n;
    final showStop = isStreaming && !hasDraft;
    final buttonSize = compact ? 36.0 : 30.0;
    final stopIconSize = compact ? 17.0 : 15.0;
    final sendIconSize = compact ? 18.0 : 16.0;

    return _ComposerActionMorph(
      isStreaming: showStop,
      child: showStop
          ? AppIconButton(
              key: const ValueKey('chat_stop_button'),
              icon: Icons.stop_rounded,
              size: buttonSize,
              iconSize: stopIconSize,
              radius: AppRadius.pill,
              tooltip: compact
                  ? l10n.chatStopOutputMobile
                  : l10n.chatStopOutput,
              iconColor: colors.error,
              variant: AppIconButtonVariant.outlined,
              onPressed: widget.viewModel.chat.abortChat,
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
              onPressed: _handleSend,
            ),
    );
  }

  /// 输入框上方排队消息条：默认等待回复结束发送；点击条目发送键立即提升至下轮工具结束后发送
  Widget _buildQueuedMessagesStrip() {
    return ListenableBuilder(
      listenable: widget.viewModel.chat,
      builder: (context, _) {
        final chat = widget.viewModel.chat;
        final steeringItems = chat.queuedSteeringInputs;
        final followUpItems = chat.queuedFollowUpInputs;
        if (steeringItems.isEmpty && followUpItems.isEmpty) {
          return const SizedBox.shrink();
        }
        final colors = context.colors;
        final l10n = context.l10n;
        final allEntries = <(QueuedAgentInput item, bool isSteering)>[
          for (final item in steeringItems) (item, true),
          for (final item in followUpItems) (item, false),
        ];

        final listBody = ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 132),
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 10 : 8,
              vertical: widget.compact ? 6 : 5,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < allEntries.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: widget.compact ? 8 : 6,
                      thickness: 0.8,
                      color: colors.borderSubtle,
                    ),
                  _buildQueuedMessageRow(
                    item: allEntries[i].$1,
                    isSteering: allEntries[i].$2,
                    l10n: l10n,
                  ),
                ],
              ],
            ),
          ),
        );

        final Widget surface = widget.compact
            ? AppFloatingDock(
                key: const ValueKey('chat_queued_messages_strip'),
                surface: AppFloatingDockSurface.glassDock,
                radius: AppRadius.xl,
                padding: EdgeInsets.zero,
                child: listBody,
              )
            : Container(
                key: const ValueKey('chat_queued_messages_strip'),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: listBody,
              );

        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AppCardResize(
            alignment: Alignment.bottomCenter,
            child: surface,
          ),
        );
      },
    );
  }

  Widget _buildQueuedMessageRow({
    required QueuedAgentInput item,
    required bool isSteering,
    required AppLocalizations l10n,
  }) {
    final colors = context.colors;
    final trimmed = item.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final imageCount = item.images?.length ?? 0;
    final previewText = trimmed.isNotEmpty
        ? (imageCount > 0
              ? '$trimmed · ${l10n.chatQueueImageSummary(imageCount)}'
              : trimmed)
        : l10n.chatQueueImageSummary(imageCount);

    final actionSize = widget.compact ? 28.0 : 22.0;
    final actionIconSize = widget.compact ? 15.0 : 13.0;

    return Padding(
      key: ValueKey('chat_queued_item_${item.id}'),
      padding: EdgeInsets.symmetric(vertical: widget.compact ? 3 : 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            isSteering ? Icons.bolt_rounded : Icons.schedule_rounded,
            size: widget.compact ? 15 : 14,
            color: isSteering ? colors.primary : colors.textMuted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              previewText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: widget.compact ? 12.5 : 12,
                color: isSteering ? colors.textPrimary : colors.textSecondary,
                fontWeight: isSteering ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (isSteering)
            AppBadge(
              label: l10n.chatQueueSteerPendingBadge,
              variant: AppBadgeVariant.primary,
              fontSize: 10,
            )
          else
            AppIconButton(
              key: ValueKey('chat_queue_promote_${item.id}'),
              icon: Icons.arrow_upward_rounded,
              size: actionSize,
              iconSize: actionIconSize,
              radius: AppRadius.pill,
              tooltip: l10n.chatQueuePromoteTooltip,
              variant: AppIconButtonVariant.primary,
              onPressed: () =>
                  widget.viewModel.chat.promoteQueuedMessageToSteering(item.id),
            ),
          SizedBox(width: widget.compact ? 4 : 2),
          AppIconButton(
            key: ValueKey('chat_queue_remove_${item.id}'),
            icon: Icons.close_rounded,
            size: actionSize,
            iconSize: actionIconSize,
            radius: AppRadius.pill,
            tooltip: l10n.chatQueueRemoveTooltip,
            variant: AppIconButtonVariant.ghost,
            onPressed: () => widget.viewModel.chat.removeQueuedMessage(item.id),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeProvider = widget.viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final currentEffort = widget.viewModel.currentThinkingEffort;
    final contextStatus = ChatContextStatus(
      usage: widget.viewModel.chat.contextUsage,
      modelName: '${activeProvider.name} · ${activeModel.name}',
      sessionUsageBuilder: _buildSessionUsageTooltip,
      compact: widget.compact,
      preferAbove: widget.compact,
    );

    return Padding(
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(12, 4, 12, 8)
          : const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 斜杠指令补全悬浮层 (渲染到根 Overlay，锚定在输入框上方)
          OverlayPortal(
            controller: _overlayController,
            overlayChildBuilder: _buildSlashOverlay,
          ),
          _buildQueuedMessagesStrip(),
          widget.compact
              ? _buildCompactFloatingComposer(contextStatus: contextStatus)
              : _buildMessageComposer(
                  activeProvider: activeProvider,
                  activeModel: activeModel,
                  currentEffort: currentEffort,
                  contextStatus: contextStatus,
                ),
        ],
      ),
    );
  }

  /// 移动端 Stage B 悬浮毛玻璃胶囊输入栏：
  /// 单行时呈现 L1 药丸胶囊，换行或附加图片/隐式词库时平滑过渡为 xl=16 圆角矩形；
  /// 左 `+` (附件/@词库/指令) + 输入框 + 上下文圆环 + 正圆发送/停止键。
  Widget _buildCompactFloatingComposer({required Widget contextStatus}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isStreaming = widget.viewModel.chat.isChatStreaming;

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
            onPressed: () => _openCompactToolsPopover(btnCtx),
          ),
          if (_pendingAttachments.isNotEmpty)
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
      valueListenable: _hasDraftNotifier,
      builder: (context, hasDraft, _) => _buildSendOrStopButton(
        isStreaming: isStreaming,
        hasDraft: hasDraft,
        compact: true,
      ),
    );

    // 统一 radius=25 + left/right/bottom=7 (25 - 7 = 18 = 36px 按钮半径)：
    // 单行(50px)为全圆药丸，展开时仅顶部向上舒展，底部 + / 上下文 / 发送按钮 0px 位移纹丝不动。
    const radius = 25.0;

    return ValueListenableBuilder<bool>(
      valueListenable: _compactExpandedNotifier,
      builder: (context, isExpanded, _) {
        final fieldWidget = KeyedSubtree(
          key: _fieldSubtreeKey,
          child: _buildMessageField(
            compactSingleLine: true,
            compactExpanded: isExpanded,
          ),
        );
        final dockContent = AnimatedSize(
          duration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
          curve: AppMotionCurves.smoothOut,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildImplicitAutoLinksPreview(),
              _buildAttachmentPreview(),
              if (isExpanded) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 2, 9, 8),
                  child: fieldWidget,
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    plusButton,
                    const Spacer(),
                    SizedBox(height: 36, child: Center(child: contextStatus)),
                    const SizedBox(width: 4),
                    send,
                  ],
                ),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    plusButton,
                    const SizedBox(width: 6),
                    Expanded(child: fieldWidget),
                    const SizedBox(width: 2),
                    SizedBox(height: 36, child: Center(child: contextStatus)),
                    const SizedBox(width: 4),
                    send,
                  ],
                ),
            ],
          ),
        );

        return ValueListenableBuilder<bool>(
          valueListenable: _hasFocusNotifier,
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

  /// 移动端 Stage B `+` 工具浮层：收纳图片附件、@词库与 /指令
  Future<void> _openCompactToolsPopover(BuildContext anchorContext) async {
    if (!mounted) return;
    final colors = context.colors;
    final l10n = context.l10n;

    final action = await showAnchoredPopover<String>(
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
          padding: const EdgeInsets.all(8),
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

    if (!mounted || action == null) return;
    switch (action) {
      case 'attachment':
        await _pickImageFiles();
      case 'library':
        if (anchorContext.mounted) {
          await _openLibraryMentionPicker(anchorContext);
        }
      case 'slash':
        _inputFocusNode.requestFocus();
        if (!_inputController.text.startsWith('/')) {
          _insertTextAtSelection('/');
        }
        _updateComposerSuggestions();
    }
  }

  /// 一体化现代聊天输入容器 (桌面端维持 L0 xl=16 圆角矩形 + L2 正圆形发送键):
  /// 图片附件预览 + 多行文本域 + 底部单一聚合工具栏 (附件、合并模型/思考选择器、上下文、发送/停止)。
  Widget _buildMessageComposer({
    required LlmProviderConfig activeProvider,
    required LlmModelConfig activeModel,
    required ThinkingEffort currentEffort,
    required Widget contextStatus,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final field = _buildMessageField();
    final attachment = AppAsyncIconButton(
      isLoading: _processingImage,
      icon: Icons.attach_file_rounded,
      size: 28,
      iconSize: 16,
      tooltip: l10n.chatAddAttachmentTooltip,
      loadingTooltip: l10n.chatAddAttachmentTooltip,
      variant: AppIconButtonVariant.ghost,
      onPressed: _pickImageFiles,
    );
    final libraryPicker = Builder(
      builder: (btnCtx) => AppIconButton(
        key: const ValueKey('chat_library_picker_button'),
        icon: Icons.collections_bookmark_outlined,
        size: 28,
        iconSize: 15.5,
        tooltip: l10n.chatLibraryPickerTooltip,
        variant: _libraryPickerOpen
            ? AppIconButtonVariant.primary
            : AppIconButtonVariant.ghost,
        onPressed: () => _openLibraryMentionPicker(btnCtx),
      ),
    );
    // 生成中且输入框为空时显示停止键；有输入文字/附件时原位切回发送键加入排队。
    final isStreaming = widget.viewModel.chat.isChatStreaming;
    final Widget send = ValueListenableBuilder<bool>(
      valueListenable: _hasDraftNotifier,
      builder: (context, hasDraft, _) => _buildSendOrStopButton(
        isStreaming: isStreaming,
        hasDraft: hasDraft,
        compact: false,
      ),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: _hasFocusNotifier,
      builder: (context, hasFocus, child) => AppCard(
        radius: AppRadius.xl,
        backgroundColor: colors.elevatedBackground,
        borderColor: hasFocus
            ? colors.primary.withValues(alpha: 0.65)
            : colors.borderDefault,
        child: child!,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildImplicitAutoLinksPreview(),
          _buildAttachmentPreview(),
          field,
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
            child: Row(
              children: [
                attachment,
                const SizedBox(width: 2),
                libraryPicker,
                const SizedBox(width: 4),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _buildModelThinkingTrigger(
                      activeModel,
                      currentEffort,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                contextStatus,
                const SizedBox(width: 4),
                send,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageField({
    bool compactSingleLine = false,
    bool compactExpanded = false,
  }) {
    final colors = context.colors;
    return CompositedTransformTarget(
      link: _layerLink,
      child: Focus(
        onKeyEvent: _handleMessageKeyEvent,
        // 焦点冒泡先处理补全，避免 Enter 被外层发送快捷键抢走。
        child: Focus(
          onKeyEvent: _handleComposerSuggestionKey,
          child: StableEdgeSelection(
            controller: _inputScrollController,
            child: TextField(
              key: _inputFieldKey,
              groupId: _composerTapRegionGroupId,
              controller: _inputController,
              focusNode: _inputFocusNode,
              scrollController: _inputScrollController,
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
                    ? const EdgeInsets.symmetric(horizontal: 2, vertical: 4)
                    : (compactSingleLine
                          ? const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 7,
                            )
                          : const EdgeInsets.fromLTRB(12, 10, 12, 4)),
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

part of '../agent_chat_input_bar.dart';

extension _AgentChatInputAttachments on _AgentChatInputBarState {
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
    _mutateState(() => _processingImage = true);
    _syncComposerNotifiers();
    final result = await widget.viewModel.processPickedChatAttachment(picked);
    if (!mounted) return;
    _mutateState(() => _processingImage = false);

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
      _mutateState(() {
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
      _mutateState(() => _pendingFiles.add(result.file!));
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

    _mutateState(() => _processingImage = true);
    _syncComposerNotifiers();
    final image = await widget.viewModel.processPastedChatImage(rawBytes);
    if (!mounted) return;
    _mutateState(() => _processingImage = false);

    if (image == null) {
      _syncComposerNotifiers();
      _showNotice(context.l10n.chatImageParseFailedNotice);
      return;
    }
    _mutateState(() {
      _pendingAttachments.add(
        _PendingAttachment(bytes: image.bytes, image: image),
      );
    });
    _syncComposerNotifiers();
    if (!_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionBeforeSendNotice);
    }
  }
}

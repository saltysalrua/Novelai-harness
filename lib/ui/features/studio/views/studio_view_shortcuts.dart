part of 'studio_view.dart';

/// 工作台全局快捷键分发、双击 ESC 回溯与全局 Ctrl+V 剪贴板粘贴路由
extension _StudioViewShortcuts on _StudioViewState {
  bool _isTypingText() {
    final currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus == null || currentFocus.context == null) return false;
    final widget = currentFocus.context!.widget;
    if (widget is EditableText) return true;
    return currentFocus.context!
            .findAncestorWidgetOfExactType<EditableText>() !=
        null;
  }

  bool _handleGlobalKeyEvents(KeyEvent event) {
    // 仅处理按下与长按重复；ESC 重复必须一并吞掉，否则会穿透到根级
    // 双击 ESC 判定，长按 ESC 误触发回溯视图
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    // 输出期间 Esc 不依赖输入框/补全菜单的焦点冒泡，优先停止 Agent。
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) return true;
      if (_viewModel.chat.isChatStreaming) {
        _handleGlobalEsc();
        return true;
      }
    }

    // 当处于批注模式时：
    if (_viewModel.board.isAnnotatingImage) {
      if (_isTypingText()) return false;
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) {
          _viewModel.board.setAnnotatingImage(false);
        }
        return true;
      }
    }

    // 当处于角色或水印位置编辑模式时：
    if (_viewModel.workbench.isEditingCharacterPositions) {
      if (_isTypingText()) return false;

      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowUp) {
        _viewModel.workbench.cycleSelectedCharacter(-1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.arrowDown) {
        _viewModel.workbench.cycleSelectedCharacter(1);
        return true;
      }
      if (key == LogicalKeyboardKey.escape) {
        // 仅首次按下退出，重复事件只消费不动作
        if (event is KeyDownEvent) {
          _viewModel.workbench.setEditingCharacterPositions(false);
        }
        return true;
      }
    }

    if (_viewModel.canvas.isEditingWatermarkPosition) {
      if (_isTypingText()) return false;
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) {
          _viewModel.canvas.setEditingWatermarkPosition(false);
        }
        return true;
      }
    }

    // 全局快捷键 Ctrl+V / Cmd+V 粘贴图片（仅顶层主路由生效，避免在弹窗上穿透叠弹）
    final isControlOrCmd =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (isControlOrCmd && event.logicalKey == LogicalKeyboardKey.keyV) {
      final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (isTopRoute &&
          !_isTypingText() &&
          !_viewModel.workbench.isEditingCharacterPositions &&
          !_viewModel.canvas.isEditingWatermarkPosition &&
          !_viewModel.board.isAnnotatingImage) {
        if (event is KeyDownEvent) {
          _handleGlobalPaste();
        }
        return true;
      }
    }

    // 全局 Ctrl+O / Cmd+O：全局展开/折叠对话思考块 (与 Pi TUI 习惯一致)。
    // 走 HardwareKeyboard 优先分发而非焦点链 CallbackShortcuts，
    // 下拉菜单/覆盖层聚焦、焦点悬空等场景同样百分百生效
    if (isControlOrCmd && event.logicalKey == LogicalKeyboardKey.keyO) {
      // 长按重复事件只消费不动作
      if (event is KeyDownEvent) {
        _viewModel.chat.toggleThinkingExpanded();
      }
      return true;
    }

    // 浏览器式整体 UI 缩放：Ctrl+= 放大 / Ctrl+- 缩小 / Ctrl+0 重置。
    // 输入框聚焦时交还给文本编辑链路 (打字场景不该抢键)；
    // 长按 KeyRepeatEvent 连续步进 (与方向键循环同理)。
    if (isControlOrCmd) {
      final key = event.logicalKey;
      final bool isZoomKey;
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.numpadAdd ||
          key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        isZoomKey = true;
      } else if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        isZoomKey = true;
      } else {
        isZoomKey = false;
      }
      if (isZoomKey && !_isTypingText()) {
        if (key == LogicalKeyboardKey.equal ||
            key == LogicalKeyboardKey.numpadAdd) {
          _viewModel.layout.zoomInUi();
        } else if (key == LogicalKeyboardKey.minus ||
            key == LogicalKeyboardKey.numpadSubtract) {
          _viewModel.layout.zoomOutUi();
        } else {
          _viewModel.layout.resetUiZoom();
        }
        return true;
      }
    }

    return false;
  }

  /// 全局 Ctrl+V 粘贴处理：
  /// - 剪贴板为 `.naiv4vibe` / `.naiv4vibebundle` 文件时直接导入 Vibe Transfer；
  /// - 剪贴板为图片时弹出选择弹窗，由用户决定读取元数据、设为精准参考、
  ///   设为 Vibe Transfer 或导入大画布参考图。
  Future<void> _handleGlobalPaste() async {
    if (_isHandlingGlobalPaste) return;
    _isHandlingGlobalPaste = true;
    try {
      // 1. 优先识别复制的官方 Vibe 文件 (.naiv4vibe / .naiv4vibebundle)
      if (!kIsWeb) {
        final files = await Pasteboard.files();
        if (files.isNotEmpty) {
          final firstPath = files.first;
          final lower = firstPath.toLowerCase();
          if (lower.endsWith('.naiv4vibe') ||
              lower.endsWith('.naiv4vibebundle')) {
            final file = File(firstPath);
            if (await file.exists()) {
              final bytes = await file.readAsBytes();
              if (bytes.isNotEmpty && mounted) {
                final fileName = firstPath.split(Platform.pathSeparator).last;
                final added = await _viewModel.workbench
                    .importVibeReferencesFromFile(
                      fileName: fileName,
                      bytes: bytes,
                      switchToTab: true,
                    );
                if (added > 0 && mounted) {
                  if (_isNarrowViewport) {
                    _openMobileComposer(tab: StudioSidebarTab.reference);
                  }
                  showCanvasSnackBar(context, context.l10n.canvasAddedToVibe);
                }
                return;
              }
            }
          }
        }
      }

      // 2. 读取剪贴板图片 (优先原始文件路径以保留完整 PNG 元数据)
      final (imageBytes, fileName) =
          await ImageMetadataService.readClipboardImageAsync();
      if (imageBytes == null || imageBytes.isEmpty || !mounted) return;

      final resolvedName =
          fileName ?? context.l10n.studioClipboardImageDefaultName;
      await promptAndHandleImportedImage(
        context,
        _viewModel,
        imageBytes: imageBytes,
        fileName: resolvedName,
        dialogTitle: context.l10n.pasteDialogTitle,
        onSwitchToStudioPanel: () {
          if (_isNarrowViewport) {
            final tab = _viewModel.layout.activeSidebarTab;
            if (tab != StudioSidebarTab.inpaint &&
                tab != StudioSidebarTab.library) {
              _openMobileComposer(tab: tab);
            }
          }
        },
      );
    } catch (_) {
    } finally {
      _isHandlingGlobalPaste = false;
    }
  }

  /// 根级 ESC：双击 400ms 内进入回溯视图；单击中断生成/流式
  ///
  /// 输出期间由 HardwareKeyboard 优先分发，其余场景由焦点链分发。
  /// 对话卡通过 onEscape 复用同一计时器，避免跨焦点双击判定失效。
  void _handleGlobalEsc() {
    final now = DateTime.now();
    final isDoublePress =
        _lastRootEscTime != null &&
        now.difference(_lastRootEscTime!) <= const Duration(milliseconds: 400);
    _lastRootEscTime = now;

    if (isDoublePress) {
      _lastRootEscTime = null;
      if (_viewModel.chat.isChatStreaming) {
        _viewModel.chat.abortChat();
      }
      _chatCardKey.currentState?.openRewindView();
      return;
    }

    if (_viewModel.chat.isChatStreaming) {
      _viewModel.chat.abortChat();
      return;
    }

    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      _viewModel.layout.setActiveSidebarTab(
        _previousSidebarTab,
        expandSidebar: false,
      );
      return;
    }

    if (_viewModel.board.isAnnotatingImage) {
      _viewModel.board.setAnnotatingImage(false);
      return;
    }

    if (_viewModel.workbench.isEditingCharacterPositions) {
      _viewModel.workbench.setEditingCharacterPositions(false);
      return;
    }

    if (_viewModel.canvas.isEditingWatermarkPosition) {
      _viewModel.canvas.setEditingWatermarkPosition(false);
      return;
    }

    if (_viewModel.isGenerating) {
      _viewModel.abortGeneration();
    } else if (_viewModel.chat.isChatStreaming) {
      _viewModel.chat.abortChat();
    }
  }
}

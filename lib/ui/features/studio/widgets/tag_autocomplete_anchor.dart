import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/prompt_ast_engine.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_overlay_transition_shell.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/tag_search_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_autocomplete_card.dart';

bool _isSpaceChar(String c) =>
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\u3000';

/// 标签自动补全悬浮锚点组件
///
/// 挂载在任何提示词输入框周围，监听光标与文本变化，智能在右侧图片栏左侧边缘弹出浮动补全建议卡片。
/// Y 轴精准对齐当前输入光标指针行，上下键带边界阻尼与滚动置顶 (alignment: 0.0)，支持全键盘导航与鼠标精准点击。
class TagAutocompleteAnchor extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String>? onChanged;
  final Widget child;
  final bool enabled;

  /// 是否在建议项中显示中文释义 (设置项控制)
  final bool showTranslation;

  /// 离线词典查询回调（未注入时默认走 TagSearchController）
  final Future<List<TagSuggestion>> Function(String query, {int limit})?
  onSearchOfflineTags;

  /// 在线语义检索回调（未注入时默认走 TagSearchController）
  final Future<List<TagSuggestion>> Function(String query, {int limit})?
  onSearchOnlineTags;

  /// 在线语义检索开关检查（未注入时默认走 TagSearchController）
  final bool Function()? isOnlineSemanticEnabled;

  /// 中日韩查询判定（未注入时默认走 TagSearchController）
  final bool Function(String query)? isCjkQuery;

  const TagAutocompleteAnchor({
    super.key,
    required this.controller,
    required this.focusNode,
    this.onChanged,
    required this.child,
    this.enabled = true,
    this.showTranslation = true,
    this.onSearchOfflineTags,
    this.onSearchOnlineTags,
    this.isOnlineSemanticEnabled,
    this.isCjkQuery,
  });

  @override
  State<TagAutocompleteAnchor> createState() => _TagAutocompleteAnchorState();
}

class _TagAutocompleteAnchorState extends State<TagAutocompleteAnchor> {
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  List<TagSuggestion> _suggestions = [];
  List<TagSuggestion> _displaySuggestions = [];
  int _selectedIndex = 0;
  int _displaySelectedIndex = 0;
  String _activeQuery = '';
  String _displayQuery = '';
  String? _dismissedQuery;
  bool _overlayVisible = false;
  bool _mobileExpanded = false;
  int _replaceStart = 0;
  int _replaceEnd = 0;
  int _fullSegmentEnd = 0;
  bool _isKeyboardNavigating = false;
  double _cachedCaretY = 0.0;

  Timer? _debounceTimer;
  int _searchEpoch = 0;

  bool _isCurrentSearch(int epoch) =>
      mounted &&
      widget.enabled &&
      widget.focusNode.hasFocus &&
      epoch == _searchEpoch;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant TagAutocompleteAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      widget.focusNode.addListener(_onFocusChanged);
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.focusNode != widget.focusNode ||
        oldWidget.onSearchOfflineTags != widget.onSearchOfflineTags ||
        oldWidget.onSearchOnlineTags != widget.onSearchOnlineTags ||
        oldWidget.isOnlineSemanticEnabled != widget.isOnlineSemanticEnabled ||
        oldWidget.isCjkQuery != widget.isCjkQuery ||
        oldWidget.enabled != widget.enabled) {
      _hideOverlay(immediate: true);
    }
    if (oldWidget.showTranslation != widget.showTranslation &&
        _overlayEntry != null) {
      _markOverlayNeedsBuildSafely();
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _removeOverlayEntryImmediately();
    widget.controller.removeListener(_onTextChanged);
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (widget.focusNode.hasFocus) {
      // 获得焦点时，等待一帧光标就绪后立即触发自动补全检查
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.focusNode.hasFocus) {
          _activeQuery = '';
          _onTextChanged();
        }
      });
    } else {
      _debounceTimer?.cancel();
      _searchEpoch++;
      // 延迟 120ms 检查失焦，避免鼠标点击建议项瞬间被隐藏阻断
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted && !widget.focusNode.hasFocus && _overlayEntry != null) {
          _hideOverlay();
        }
      });
    }
  }

  void _onTextChanged() {
    if (!widget.enabled || !widget.focusNode.hasFocus) {
      _hideOverlay();
      return;
    }

    // 输入法组字过程中不触发补全 (拼音/候选阶段不弹卡、不干扰)
    if (widget.controller.value.composing.isValid) {
      _hideOverlay();
      return;
    }

    final text = widget.controller.text;
    final selection = widget.controller.selection;
    if (!selection.isValid || selection.start != selection.end) {
      _hideOverlay();
      return;
    }

    final queryData = PromptAstEngine.extractActiveQuery(text, selection.start);
    if (queryData == null || queryData.query.isEmpty) {
      _dismissedQuery = null;
      _hideOverlay();
      return;
    }

    final q = queryData.query;
    if (_dismissedQuery != null && _dismissedQuery == q) {
      _hideOverlay();
      return;
    }
    if (_dismissedQuery != null && _dismissedQuery != q) {
      _dismissedQuery = null;
    }

    _replaceStart = queryData.replaceStart;
    _replaceEnd = queryData.replaceEnd;
    _fullSegmentEnd = queryData.fullSegmentEnd;
    _cachedCaretY = _getCaretLocalY();

    if (q == _activeQuery) {
      _markOverlayNeedsBuildSafely();
      return;
    }

    _activeQuery = q;
    final epoch = ++_searchEpoch;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 80), () {
      unawaited(_searchAndShow(q, epoch));
    });
  }

  Future<void> _searchAndShow(String query, int epoch) async {
    if (!_isCurrentSearch(epoch)) return;
    final tagSearch = TagSearchController();

    // 1) 离线词库立即可用：前缀/别名/中文释义匹配
    final offline =
        await (widget.onSearchOfflineTags ?? tagSearch.searchOfflineTags)(
          query,
          limit: 8,
        );
    if (!_isCurrentSearch(epoch)) return;

    // 2) 判断是否需要在线语义增强 (DanbooruSearch HF Space，10~30s 慢路径)：
    //    - 中文查询：语义搜词能把模糊描述映射到标准标签，是主增强场景
    //    - 英文查询：离线结果不足 3 条时用语义搜词兜底 (拼写容错)
    final isCjk = (widget.isCjkQuery ?? tagSearch.isCjkQuery)(query);
    final onlineEnabled =
        (widget.isOnlineSemanticEnabled ??
        () => tagSearch.isOnlineSemanticEnabled)();
    final wantsOnline =
        onlineEnabled &&
        ((isCjk && query.trim().length >= 2) ||
            (!isCjk && query.trim().length >= 4 && offline.length < 3));

    if (offline.isEmpty) {
      if (!wantsOnline) {
        _hideOverlay();
        return;
      }
      // 无离线结果但在线检索中：先收起旧查询的悬浮卡，
      // 避免旧建议在 10~30s 的慢路径期间悬挂不更新
      _dismissOverlayOnly();
      _suggestions = const [];
      _selectedIndex = 0;
      _isKeyboardNavigating = false;
    } else {
      _suggestions = List.of(offline);
      _selectedIndex = 0;
      _isKeyboardNavigating = false;
      _showOverlay();
    }

    if (!wantsOnline) return;

    // 在线慢路径防抖：等用户停止输入 400ms 再发请求，
    // 避免连续击键时每个中间态都打一发 10~30s 的语义检索
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!_isCurrentSearch(epoch)) return;

    // 3) 在线语义搜索：结果到达后与离线合并去重 (在线优先)
    try {
      final online =
          await (widget.onSearchOnlineTags ?? tagSearch.searchOnlineTags)(
            query,
            limit: 8,
          );
      if (!_isCurrentSearch(epoch)) return;

      if (online.isEmpty) {
        if (_suggestions.isEmpty) _hideOverlay();
        return;
      }

      final merged = List<TagSuggestion>.of(online);
      final seen = <String>{for (final s in merged) s.tag.toLowerCase()};
      for (final s in _suggestions) {
        if (seen.add(s.tag.toLowerCase())) merged.add(s);
      }

      _suggestions = merged.take(12).toList();
      _selectedIndex = 0;
      _isKeyboardNavigating = false;
      _showOverlay();
    } catch (_) {
      // 旧请求失败不能清除新查询的结果。
      if (_isCurrentSearch(epoch) && _suggestions.isEmpty) _hideOverlay();
    }
  }

  void _showOverlay() {
    if (_displayQuery != _activeQuery) {
      _mobileExpanded = false;
    }
    _displaySuggestions = List<TagSuggestion>.of(_suggestions);
    _displayQuery = _activeQuery;
    _displaySelectedIndex = _selectedIndex;
    _overlayVisible = true;
    if (_overlayEntry == null) {
      _overlayEntry = _createOverlayEntry();
      Overlay.of(context).insert(_overlayEntry!);
    } else {
      _markOverlayNeedsBuildSafely();
    }
  }

  void _hideOverlay({bool immediate = false}) {
    _debounceTimer?.cancel();
    _searchEpoch++;
    if (immediate) {
      _removeOverlayEntryImmediately();
    } else {
      _dismissOverlayOnly();
    }
    _activeQuery = '';
  }

  void _markOverlayNeedsBuildSafely() {
    final entry = _overlayEntry;
    if (entry == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_overlayEntry, entry)) {
          entry.markNeedsBuild();
        }
      });
      return;
    }
    entry.markNeedsBuild();
  }

  /// 移动端用户主动点关闭：记住被手动关闭的查询词，保持输入框焦点与软键盘不收起，
  /// 直到查询词改变才重新弹出。
  void _dismissCurrentQuery() {
    _dismissedQuery = _activeQuery;
    _hideOverlay();
  }

  /// 仅移除悬浮卡片但保留当前查询词 (在线慢路径检索期间先收起旧结果，
  /// 结果落地后由 [show] 路径重新弹出，且不干扰 _activeQuery 过期校验)
  void _dismissOverlayOnly() {
    if (_overlayEntry == null) {
      _overlayVisible = false;
      return;
    }
    if (!mounted || AppMotion.shouldReduceMotion(context)) {
      _removeOverlayEntryImmediately();
      return;
    }
    if (_overlayVisible) {
      _overlayVisible = false;
      _markOverlayNeedsBuildSafely();
    }
  }

  void _handleOverlayDismissComplete() {
    if (_overlayVisible) return;
    _removeOverlayEntryImmediately();
  }

  void _removeOverlayEntryImmediately() {
    _overlayVisible = false;
    _mobileExpanded = false;
    _displaySelectedIndex = 0;
    _displaySuggestions = const [];
    _displayQuery = '';
    _overlayEntry?.remove();
    _overlayEntry?.dispose();
    _overlayEntry = null;
  }

  RenderEditable? _findRenderEditable(RenderObject? root) {
    if (root == null) return null;
    if (root is RenderEditable) return root;
    RenderEditable? result;
    root.visitChildren((child) {
      result ??= _findRenderEditable(child);
    });
    return result;
  }

  double _getCaretLocalY() {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return 0.0;

    final selection = widget.controller.selection;
    final offset = selection.isValid ? selection.baseOffset : 0;
    final renderEditable = _findRenderEditable(renderBox);

    if (renderEditable != null && renderEditable.hasSize) {
      try {
        final caretRect = renderEditable.getLocalRectForCaret(
          TextPosition(offset: offset),
        );
        // 经 renderBox.globalToLocal 逆变换回输入框局部坐标系：
        // 直接用两个全局坐标相减会带上 UI 缩放倍率 (zoom≠1 时光标 Y 判定
        // 被放大 zoom 倍，悬浮卡飞偏)
        final caretLocal = renderBox.globalToLocal(
          renderEditable.localToGlobal(caretRect.topLeft),
        );
        return caretLocal.dy.clamp(0.0, renderBox.size.height);
      } catch (_) {
        return 0.0;
      }
    }
    return 0.0;
  }

  OverlayEntry _createOverlayEntry() {
    return OverlayEntry(
      builder: (overlayContext) {
        final screenSize = MediaQuery.sizeOf(overlayContext);
        final mediaPadding = MediaQuery.paddingOf(overlayContext);
        final viewInsets = MediaQuery.viewInsetsOf(overlayContext);
        final platform = overlayContext.platform;
        final isTouchPlatform =
            platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS;
        // 窄屏始终使用键盘顶部单行建议条；平板横屏等宽屏仅在软键盘弹出时切换为单行条，
        // 宽屏无软键盘（外接键盘 / 桌面多栏）继续沿用右侧悬浮完整补全卡。
        final isMobileBar =
            screenSize.width < 600 ||
            (isTouchPlatform && viewInsets.bottom > 0);

        if (isMobileBar) {
          final bottomInset = viewInsets.bottom > 0
              ? viewInsets.bottom
              : mediaPadding.bottom;
          final availAboveBar =
              screenSize.height - bottomInset - mediaPadding.top - 120.0;
          final maxExpandedHeight = availAboveBar.clamp(120.0, 240.0);

          return Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset,
            child: TextFieldTapRegion(
              child: RepaintBoundary(
                child: AppOverlayTransitionShell(
                  visible: _overlayVisible,
                  style: AppOverlayTransitionStyle.bottomBar,
                  onDismissComplete: _handleOverlayDismissComplete,
                  child: MobileTagAutocompleteBar(
                    suggestions: _displaySuggestions,
                    query: _displayQuery,
                    showTranslation: widget.showTranslation,
                    expanded: _mobileExpanded,
                    maxExpandedHeight: maxExpandedHeight,
                    onSelect: _applySuggestion,
                    onToggleExpand: () {
                      _mobileExpanded = !_mobileExpanded;
                      _markOverlayNeedsBuildSafely();
                    },
                    onDismiss: _dismissCurrentQuery,
                  ),
                ),
              ),
            ),
          );
        }

        final renderBox = context.findRenderObject() as RenderBox?;
        bool placeOnRight = true;
        double caretY = _cachedCaretY;
        final cardWidth = math.min(320.0, screenSize.width - 16.0);

        if (renderBox != null && renderBox.hasSize) {
          // 窗口全局坐标 → Overlay 布局坐标 (UI 缩放感知)：
          // globalOffset 是窗口坐标，而 screenSize 是缩放后逻辑屏幕尺寸，
          // 直接比较在 zoom≠1 时左右翻转与底部防溢出判定全部失真
          final anchorInOverlay = globalToOverlayOf(
            overlayContext,
            renderBox.localToGlobal(Offset.zero),
            rootOverlay: false,
          );
          final rightEdge = anchorInOverlay.dx + renderBox.size.width;
          if (rightEdge + cardWidth + 20 > screenSize.width ||
              renderBox.size.width > screenSize.width * 0.6) {
            placeOnRight = false;
          }

          // 屏幕底部防溢出保护：若光标处弹出卡片会超出屏幕底边缘 (扣除软键盘)，适度上移
          final safeBottom = screenSize.height - viewInsets.bottom - 20;
          final globalCaretY = anchorInOverlay.dy + caretY;
          const estimatedCardHeight = 280.0;
          if (globalCaretY + estimatedCardHeight > safeBottom) {
            final overflow = (globalCaretY + estimatedCardHeight) - safeBottom;
            caretY = (caretY - overflow).clamp(0.0, double.infinity);
          }
        }

        return Positioned(
          width: cardWidth,
          child: CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            targetAnchor: placeOnRight
                ? Alignment.topRight
                : Alignment.bottomLeft,
            followerAnchor: Alignment.topLeft,
            offset: placeOnRight ? Offset(12, caretY) : Offset(0, caretY + 24),
            child: TextFieldTapRegion(
              child: RepaintBoundary(
                child: AppOverlayTransitionShell(
                  visible: _overlayVisible,
                  style: AppOverlayTransitionStyle.popover,
                  alignment: placeOnRight
                      ? Alignment.topLeft
                      : Alignment.topCenter,
                  onDismissComplete: _handleOverlayDismissComplete,
                  child: TagAutocompleteCard(
                    suggestions: _displaySuggestions,
                    selectedIndex: _displaySelectedIndex,
                    query: _displayQuery,
                    showTranslation: widget.showTranslation,
                    isKeyboardNavigated: _isKeyboardNavigating,
                    onSelect: _applySuggestion,
                    onHover: (idx) {
                      if (_selectedIndex != idx) {
                        _selectedIndex = idx;
                        _displaySelectedIndex = idx;
                        _isKeyboardNavigating = false;
                        _markOverlayNeedsBuildSafely();
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _applySuggestion(TagSuggestion suggestion) {
    final text = widget.controller.text;
    final tag = suggestion.insertText ?? suggestion.tag;

    // 重新提取当前光标处的最新 query 信息
    final queryData = PromptAstEngine.extractActiveQuery(
      text,
      widget.controller.selection.start,
    );

    final replaceStart = queryData?.replaceStart ?? _replaceStart;
    final replaceEnd = queryData?.replaceEnd ?? _replaceEnd;
    final coreEnd = queryData?.coreEnd ?? replaceEnd;
    final fullSegmentEnd = queryData?.fullSegmentEnd ?? _fullSegmentEnd;
    final syntaxPrefix = queryData?.syntaxPrefix ?? '';
    final syntaxSuffix = queryData?.syntaxSuffix ?? '';

    // 数值权重头未闭合 (如 1.2::silv)：补全时自动补上闭合 ::，
    // 否则权重会一直蔓延到提示词末尾
    final hasUnclosedWeightHead =
        syntaxPrefix.endsWith('::') && !syntaxSuffix.contains('::');
    final insertTag = hasUnclosedWeightHead ? '$tag::' : tag;

    // 核心标签替换 (保留外部的括号或数值权重结构)
    final clampedStart = replaceStart.clamp(0, text.length);
    final clampedEnd = replaceEnd.clamp(clampedStart, text.length);
    final clampedCoreEnd = coreEnd.clamp(clampedStart, text.length);
    // 中英混排补全：替换词与后续文本在书写体系边界相接时补一个空格
    // (如 `过曝|high` -> `overexposure high`，避免粘连成 `overexposurehigh`)
    final needsSpaceAfter =
        clampedEnd < clampedCoreEnd &&
        clampedEnd < text.length &&
        !_isSpaceChar(text[clampedEnd]);
    final separator = needsSpaceAfter ? ' ' : '';
    final beforeCore = text.substring(0, clampedStart);
    final afterCore = text.substring(clampedEnd);
    final coreReplaced = '$beforeCore$insertTag$separator$afterCore';

    // 替换是否吞掉了整个核心 (决定逗号追加与光标落点)；
    // 光标在核心中间时只替换了当前单词，不额外追加逗号
    final consumedWholeCore = clampedEnd >= clampedCoreEnd;

    // 计算替换后的 segment 结束位置 (即闭合括号/:: 之后)
    final delta = insertTag.length - (clampedEnd - clampedStart);
    final clampedFullEnd = fullSegmentEnd.clamp(clampedEnd, text.length);
    final newFullSegmentEnd = (clampedFullEnd + delta).clamp(
      0,
      coreReplaced.length,
    );

    // 检查闭合符号外部后面是否已有逗号
    final textAfterSegment = coreReplaced.substring(newFullSegmentEnd);
    final needsComma =
        consumedWholeCore && !textAfterSegment.trimLeft().startsWith(',');

    String finalText;
    int newCursorPos;

    if (needsComma) {
      final beforeTail = coreReplaced.substring(0, newFullSegmentEnd);
      final tail = coreReplaced.substring(newFullSegmentEnd);
      // 逗号只加在整个权重结构的最外侧
      final textWithComma = '$beforeTail, $tail';
      final cursor = beforeTail.length + 2;
      finalText = textWithComma;
      newCursorPos = cursor;
    } else if (!consumedWholeCore) {
      // 光标在核心中间：只替换了当前单词，光标落在补全词 (及其后置空格) 之后
      finalText = coreReplaced;
      newCursorPos = clampedStart + insertTag.length + separator.length;
    } else {
      // 后面已有逗号：若有语法包裹，光标跳到闭合符号之后；若是普通标签，光标在标签后
      finalText = coreReplaced;
      newCursorPos = newFullSegmentEnd;
    }

    widget.controller.value = TextEditingValue(
      text: finalText,
      selection: TextSelection.collapsed(
        offset: newCursorPos.clamp(0, finalText.length),
      ),
    );

    widget.onChanged?.call(finalText);
    _hideOverlay();

    // 保持焦点在输入框
    widget.focusNode.requestFocus();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_overlayEntry == null || !_overlayVisible || _suggestions.isEmpty) {
      return KeyEventResult.ignored;
    }

    // 输入法组字期间按键交给输入法 (候选导航/确认)，避免抢占回车与方向键
    if (widget.controller.value.composing.isValid) {
      return KeyEventResult.ignored;
    }

    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      // 下方向键：有边界阻尼 (到底停止，不循环)
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        if (_selectedIndex < _suggestions.length - 1) {
          _selectedIndex++;
          _displaySelectedIndex = _selectedIndex;
          _isKeyboardNavigating = true;
          _markOverlayNeedsBuildSafely();
        }
        return KeyEventResult.handled;
      }
      // 上方向键：有边界阻尼 (到头停止，不循环)
      else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        if (_selectedIndex > 0) {
          _selectedIndex--;
          _displaySelectedIndex = _selectedIndex;
          _isKeyboardNavigating = true;
          _markOverlayNeedsBuildSafely();
        }
        return KeyEventResult.handled;
      }
      // Tab / Enter：确认选中当前选中的项目
      else if (event.logicalKey == LogicalKeyboardKey.tab ||
          event.logicalKey == LogicalKeyboardKey.enter) {
        if (_selectedIndex >= 0 && _selectedIndex < _suggestions.length) {
          _applySuggestion(_suggestions[_selectedIndex]);
          return KeyEventResult.handled;
        }
      }
      // ESC：收起悬浮窗
      else if (event.logicalKey == LogicalKeyboardKey.escape) {
        _hideOverlay();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _handleKeyEvent,
      child: CompositedTransformTarget(link: _layerLink, child: widget.child),
    );
  }
}

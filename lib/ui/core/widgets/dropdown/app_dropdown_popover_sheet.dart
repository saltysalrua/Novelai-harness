part of '../app_dropdown.dart';

/// 只读导览预览：直接复用生产下拉浮层列表（不抢占焦点、不触发写入）。
class AppDropdownMenuPreview<T> extends StatelessWidget {
  final List<AppDropdownItem<T>> items;
  final T selectedValue;
  final double fontSize;
  final bool multilineMenu;

  const AppDropdownMenuPreview({
    super.key,
    required this.items,
    required this.selectedValue,
    this.fontSize = 13.0,
    this.multilineMenu = false,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(
        child: _AppDropdownPopoverSheet<T>(
          items: items,
          selectedValue: selectedValue,
          fontSize: fontSize,
          multilineMenu: multilineMenu,
          showSearch: false,
          autofocus: false,
        ),
      ),
    );
  }
}

class _AppDropdownPopoverSheet<T> extends StatefulWidget {
  final List<AppDropdownItem<T>> items;
  final T selectedValue;
  final double fontSize;
  final bool multilineMenu;
  final bool showSearch;
  final String? searchHint;
  final bool autofocus;

  const _AppDropdownPopoverSheet({
    required this.items,
    required this.selectedValue,
    required this.fontSize,
    required this.multilineMenu,
    required this.showSearch,
    this.searchHint,
    this.autofocus = true,
  });

  @override
  State<_AppDropdownPopoverSheet<T>> createState() =>
      _AppDropdownPopoverSheetState<T>();
}

class _AppDropdownPopoverSheetState<T>
    extends State<_AppDropdownPopoverSheet<T>>
    with AppAutocompleteHoverMixin {
  String _query = '';
  int _activeIndex = -1;
  late final ScrollController _scrollController;
  late final FocusNode _sheetFocusNode;
  late final FocusNode _searchFocusNode;
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  List<AppDropdownItem<T>> get _filteredItems => _query.isEmpty
      ? widget.items
      : widget.items
            .where((item) => item.label.toLowerCase().contains(_query))
            .toList();

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _sheetFocusNode = FocusNode(
      onKeyEvent: (node, event) => _handleSheetKeyEvent(event),
    );
    _searchFocusNode = FocusNode(
      onKeyEvent: (node, event) => _handleSearchKeyEvent(event),
    );
    final selectedIdx = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    if (selectedIdx >= 0) {
      _activeIndex = selectedIdx;
      if (selectedIdx > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _activeIndex == selectedIdx) {
            _scrollActiveIntoView(
              selectedIdx,
              policy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
        });
      }
    } else if (widget.items.isNotEmpty) {
      _activeIndex = 0;
    }
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _sheetFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _hasModifierKeyPressed() {
    final kb = HardwareKeyboard.instance;
    return kb.isShiftPressed ||
        kb.isControlPressed ||
        kb.isAltPressed ||
        kb.isMetaPressed;
  }

  void _scrollActiveIntoView(
    int index, {
    required ScrollPositionAlignmentPolicy policy,
    int remainingAlignmentPasses = 2,
  }) {
    if (!mounted || _activeIndex != index) return;
    final rowContext = _rowKeys[index]?.currentContext;
    if (rowContext != null) {
      Scrollable.ensureVisible(
        rowContext,
        duration: Duration.zero,
        alignmentPolicy: policy,
      );
      return;
    }
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final double targetOffset;
    if (remainingAlignmentPasses == 2) {
      final estimatedExtent = widget.multilineMenu
          ? 56.0
          : kMinInteractiveDimension;
      targetOffset = (index * estimatedExtent).clamp(
        0.0,
        position.maxScrollExtent,
      );
    } else {
      final mountedIndices = _rowKeys.entries
          .where((e) => e.value.currentContext != null)
          .map((e) => e.key)
          .toList();
      if (mountedIndices.isEmpty) return;
      final minMounted = mountedIndices.reduce(math.min);
      final maxMounted = mountedIndices.reduce(math.max);
      final step = position.viewportDimension * 0.8;
      if (index > maxMounted) {
        targetOffset = (position.pixels + step).clamp(
          0.0,
          position.maxScrollExtent,
        );
      } else if (index < minMounted) {
        targetOffset = (position.pixels - step).clamp(
          0.0,
          position.maxScrollExtent,
        );
      } else {
        return;
      }
    }
    _scrollController.jumpTo(targetOffset);
    if (remainingAlignmentPasses > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeIndex == index) {
          _scrollActiveIntoView(
            index,
            policy: policy,
            remainingAlignmentPasses: remainingAlignmentPasses - 1,
          );
        }
      });
    }
  }

  void _selectHighlighted(List<AppDropdownItem<T>> filtered) {
    if (filtered.isEmpty) return;
    final idx = (_activeIndex >= 0 && _activeIndex < filtered.length)
        ? _activeIndex
        : 0;
    Navigator.of(context).pop<({T value})>((value: filtered[idx].value));
  }

  void _moveActiveIndex(
    AppMenuNavigationIntent intent,
    List<AppDropdownItem<T>> filtered,
  ) {
    if (filtered.isEmpty) return;
    final previousIndex = _activeIndex;
    final next = resolveNextMenuIndex(
      itemCount: filtered.length,
      currentIndex: _activeIndex,
      intent: intent,
    );
    markAutocompleteKeyboardNav();
    if (next >= 0 && next != _activeIndex) {
      final policy = switch (intent) {
        AppMenuNavigationIntent.first =>
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        AppMenuNavigationIntent.last =>
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        AppMenuNavigationIntent.next || AppMenuNavigationIntent.previous =>
          next < previousIndex
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      };
      setState(() => _activeIndex = next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeIndex == next) {
          _scrollActiveIntoView(next, policy: policy);
        }
      });
    }
  }

  KeyEventResult _handleSearchKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_hasModifierKeyPressed()) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveActiveIndex(AppMenuNavigationIntent.next, _filteredItems);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveActiveIndex(AppMenuNavigationIntent.previous, _filteredItems);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleSheetKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // 搜索框聚焦时首次 ESC 退焦到列表节点，保留方向键/回车导航；再按 ESC 冒泡给外层关闭浮层
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_searchFocusNode.hasFocus) {
        _sheetFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_searchFocusNode.hasFocus || _hasModifierKeyPressed()) {
      return KeyEventResult.ignored;
    }
    final filtered = _filteredItems;
    final intent = resolveMenuNavigationIntent(event.logicalKey);
    if (intent != null) {
      _moveActiveIndex(intent, filtered);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      if (filtered.isNotEmpty) {
        _selectHighlighted(filtered);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final filtered = _filteredItems;
    final platform = context.platform;
    final isDesktop =
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux;

    return Focus(
      focusNode: _sheetFocusNode,
      autofocus: widget.autofocus && !(widget.showSearch && isDesktop),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xsSm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showSearch) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs,
                  AppSpacing.xs,
                  AppSpacing.xs,
                  AppSpacing.xsSm,
                ),
                child: AppSearchField(
                  autofocus: isDesktop,
                  focusNode: _searchFocusNode,
                  debounceDuration: AppMotionDurations.searchDebounce,
                  hintText: widget.searchHint,
                  onChanged: (q) {
                    final nextQuery = q.trim().toLowerCase();
                    _rowKeys.clear();
                    setState(() {
                      _query = nextQuery;
                      _activeIndex = 0;
                    });
                    if (_scrollController.hasClients) {
                      _scrollController.jumpTo(0);
                    }
                  },
                  onSubmitted: (_) => _selectHighlighted(_filteredItems),
                ),
              ),
            ],
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xxl,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 22,
                              color: colors.textMuted,
                            ),
                            const SizedBox(height: AppSpacing.xsSm),
                            Text(
                              context.maybeL10n?.commonNoMatchingOptions ??
                                  '无匹配选项',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : AppScrollFadeEdge(
                      scrimColor: colors.cardBackground,
                      child: AppPopoverListView(
                        controller: _scrollController,
                        padding: EdgeInsets.zero,
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final rowKey = _rowKeys.putIfAbsent(
                            index,
                            GlobalKey.new,
                          );
                          return _AppDropdownMenuItemTile<T>(
                            rowKey: rowKey,
                            item: item,
                            isSelected: item.value == widget.selectedValue,
                            isHighlighted: index == _activeIndex,
                            isLast: index == filtered.length - 1,
                            fontSize: widget.fontSize,
                            multilineMenu: widget.multilineMenu,
                            onHover: (event) => handleAutocompletePointerHover(
                              event,
                              index,
                              (hoveredIndex) {
                                if (_activeIndex != hoveredIndex) {
                                  setState(() => _activeIndex = hoveredIndex);
                                }
                              },
                            ),
                            onTap: () =>
                                Navigator.of(context)
                                    .pop<({T value})>((value: item.value)),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

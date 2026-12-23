import 'package:flutter/services.dart';

/// Shared keyboard navigation direction for menu and dropdown lists.
enum AppMenuNavigationIntent { next, previous, first, last }

/// Maps a [LogicalKeyboardKey] to a menu navigation intent, or `null` if unrelated.
AppMenuNavigationIntent? resolveMenuNavigationIntent(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowDown) {
    return AppMenuNavigationIntent.next;
  }
  if (key == LogicalKeyboardKey.arrowUp) {
    return AppMenuNavigationIntent.previous;
  }
  if (key == LogicalKeyboardKey.home) {
    return AppMenuNavigationIntent.first;
  }
  if (key == LogicalKeyboardKey.end) {
    return AppMenuNavigationIntent.last;
  }
  return null;
}

/// Computes the next enabled index for [intent] with wrap-around, skipping any
/// index where [isEnabled] returns `false` (such as dividers or disabled rows).
///
/// Returns `-1` when [itemCount] is 0 or no item is enabled.
int resolveNextMenuIndex({
  required int itemCount,
  required int currentIndex,
  required AppMenuNavigationIntent intent,
  bool Function(int index)? isEnabled,
}) {
  if (itemCount <= 0) return -1;
  bool check(int i) => isEnabled == null || isEnabled(i);

  switch (intent) {
    case AppMenuNavigationIntent.first:
      for (var i = 0; i < itemCount; i++) {
        if (check(i)) return i;
      }
      return -1;
    case AppMenuNavigationIntent.last:
      for (var i = itemCount - 1; i >= 0; i--) {
        if (check(i)) return i;
      }
      return -1;
    case AppMenuNavigationIntent.next:
      final start = (currentIndex >= 0 && currentIndex < itemCount)
          ? currentIndex
          : -1;
      for (var step = 1; step <= itemCount; step++) {
        final candidate = (start + step) % itemCount;
        if (check(candidate)) return candidate;
      }
      return -1;
    case AppMenuNavigationIntent.previous:
      final start = (currentIndex >= 0 && currentIndex < itemCount)
          ? currentIndex
          : itemCount;
      for (var step = 1; step <= itemCount; step++) {
        final candidate = (start - step) % itemCount;
        final wrapped = candidate < 0 ? candidate + itemCount : candidate;
        if (check(wrapped)) return wrapped;
      }
      return -1;
  }
}

import 'dart:collection';

/// Generic binary min-heap helper for top-K ranking by numeric score.
///
/// Maintains at most [capacity] highest-scoring items in a min-heap so the
/// smallest retained score sits at index 0 for O(1) threshold checks and
/// O(log K) replacement.
class TopKMinHeap<T> {
  TopKMinHeap({required this.capacity, required this.scoreOf})
    : assert(capacity >= 0);

  final int capacity;
  final double Function(T) scoreOf;
  final List<T> _items = <T>[];

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  UnmodifiableListView<T> get items => UnmodifiableListView<T>(_items);

  /// Returns whether a candidate with [score] should be inserted into the heap.
  bool accepts(double score) {
    if (capacity <= 0) return false;
    return _items.length < capacity || score > scoreOf(_items[0]);
  }

  /// Inserts [item] if the heap has room or [item] outscores the current root.
  void add(T item) {
    if (capacity <= 0) return;
    if (_items.length < capacity) {
      minHeapPush(_items, item, scoreOf);
    } else if (scoreOf(item) > scoreOf(_items[0])) {
      minHeapReplaceRoot(_items, item, scoreOf);
    }
  }

  /// Returns a new list containing the retained items sorted descending by score.
  List<T> toSortedDescending() {
    final sorted = List<T>.of(_items);
    sorted.sort((a, b) => scoreOf(b).compareTo(scoreOf(a)));
    return sorted;
  }
}

/// Pushes [item] into a binary min-heap ordered by [scoreOf].
void minHeapPush<T>(List<T> heap, T item, double Function(T) scoreOf) {
  var i = heap.length;
  heap.add(item);
  final itemScore = scoreOf(item);
  while (i > 0) {
    final parent = (i - 1) >> 1;
    if (itemScore >= scoreOf(heap[parent])) break;
    heap[i] = heap[parent];
    heap[parent] = item;
    i = parent;
  }
}

/// Replaces the root of a non-empty binary min-heap ordered by [scoreOf] and
/// restores the heap invariant.
void minHeapReplaceRoot<T>(List<T> heap, T item, double Function(T) scoreOf) {
  heap[0] = item;
  final len = heap.length;
  final itemScore = scoreOf(item);
  var i = 0;
  while (true) {
    final left = (i << 1) + 1;
    if (left >= len) break;
    final right = left + 1;
    var smallest = left;
    var smallestScore = scoreOf(heap[left]);
    if (right < len) {
      final rightScore = scoreOf(heap[right]);
      if (rightScore < smallestScore) {
        smallest = right;
        smallestScore = rightScore;
      }
    }
    if (smallestScore >= itemScore) break;
    heap[i] = heap[smallest];
    heap[smallest] = item;
    i = smallest;
  }
}

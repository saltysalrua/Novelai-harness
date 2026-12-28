part of 'session_log_service.dart';

/// 活跃检查点仍放在顶层，兼容旧客户端。仅在记忆或摘要变化、离开分支时
/// 留下历史检查点，避免为线性对话的每一条消息重复保存整个 messageIds。
class _SessionCheckpoints {
  static const _historyKey = r'harness$branchCheckpoints';
  static const int maxSavedCheckpoints = 32;
  final _saved = <String, Map<String, Object?>>{};
  Map<String, Object?> current = const {};

  int get savedCount => _saved.length;

  bool hasSaved(String entryId) => _saved.containsKey(entryId);

  static Map<String, Object?> _payload(Map<String, Object?> state) =>
      Map<String, Object?>.of(state)
        ..remove(kSessionLeafEntryIdKey)
        ..remove(_historyKey);

  static _SessionCheckpoints read(
    Map<String, Object?> json,
    List<SessionEntryMeta> path, {
    required String? leaf,
    bool fork = false,
  }) {
    final result = _SessionCheckpoints();
    final copiedIds = fork ? path.map((e) => e.id).toSet() : null;
    if (json[_historyKey] case final Map<String, Object?> saved) {
      for (final item in saved.entries) {
        if (copiedIds != null && !copiedIds.contains(item.key)) continue;
        if (item.value case final Map<String, Object?> state) {
          result._saved[item.key] = _payload(state);
        }
      }
    }
    final active = _payload(json);
    final persisted = json[kSessionLeafEntryIdKey];
    if (persisted is String &&
        persisted.isNotEmpty &&
        (copiedIds == null || copiedIds.contains(persisted)) &&
        active.isNotEmpty) {
      result._saved[persisted] = active;
    }
    result._select(
      path,
      preferred: persisted == null || persisted == leaf ? active : null,
    );
    return result;
  }

  void _select(List<SessionEntryMeta> path, {Map<String, Object?>? preferred}) {
    final messages = [
      for (final e in path)
        if (e.isMessage) e.messageId,
    ];
    bool compatible(Map<String, Object?> state) {
      final ids = state['messageIds'];
      if (ids is! List) return true;
      if (ids.length > messages.length) return false;
      for (var i = 0; i < ids.length; i++) {
        if (ids[i] != messages[i]) return false;
      }
      return true;
    }

    if (preferred != null && preferred.isNotEmpty && compatible(preferred)) {
      current = preferred;
      return;
    }
    current = const {};
    for (final entry in path.reversed) {
      final state = _saved[entry.id];
      if (state != null && compatible(state)) {
        current = state;
        return;
      }
    }
  }

  void prune({Set<String> protectedIds = const {}}) {
    if (_saved.length <= maxSavedCheckpoints) return;
    final evictable = <String>[
      for (final key in _saved.keys)
        if (!protectedIds.contains(key)) key,
    ];
    for (final key in evictable) {
      if (_saved.length <= maxSavedCheckpoints) break;
      _saved.remove(key);
    }
  }

  void move(
    String? previous,
    List<SessionEntryMeta> path, {
    Set<String> protectedIds = const {},
  }) {
    if (previous != null && current.isNotEmpty) {
      _saved.remove(previous);
      _saved[previous] = current;
    }
    _select(path);
    final leafId = path.isNotEmpty ? path.last.id : null;
    prune(
      protectedIds: {
        ...protectedIds,
        if (leafId != null && leafId.isNotEmpty) leafId,
      },
    );
  }

  static String _content(Map<String, Object?> state) => jsonEncode(
    Map<String, Object?>.of(state)
      ..remove('messageIds')
      ..remove('replySequence'),
  );

  void save(
    String? leaf,
    Map<String, Object?> state, {
    Set<String> protectedIds = const {},
  }) {
    final next = _payload(state);
    if (leaf != null &&
        (_saved.containsKey(leaf) || _content(current) != _content(next))) {
      _saved.remove(leaf);
      _saved[leaf] = next;
      prune(protectedIds: {...protectedIds, leaf});
    }
    current = next;
  }

  Map<String, Object?> snapshotPayload(String? leaf) => <String, Object?>{
    ...current,
    kSessionLeafEntryIdKey: ?leaf,
    if (_saved.isNotEmpty)
      _historyKey: <String, Object?>{
        for (final entry in _saved.entries)
          entry.key: Map<String, Object?>.of(entry.value),
      },
  };

  String encode(String? leaf) => jsonEncode(snapshotPayload(leaf));
}

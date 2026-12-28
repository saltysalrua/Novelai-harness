import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/session_models.dart';

/// 将会话消息树投影为轮次级 Git Graph 拓扑结构（纯函数，零副作用）。
///
/// 布局规则：
/// - 时间自上而下（旧 → 新），与对话流阅读顺序一致；
/// - 当前活跃路径（Root → HEAD）固定占最左主轨（Lane 0）；
/// - 历史分叉与兄弟支线从分叉点向右滑出到 `lane + 1`，支线结束后立即释放轨道，
///   确保零交叉、最小横向轨道宽度；
/// - HEAD 下方保留的既有后续沿主轨虚线自然延续，与回溯树融为一体。
abstract final class SessionTurnGraphBuilder {
  static bool _isTurnStart(SessionEntryMeta entry) =>
      entry.role == 'user' || entry.role == 'system';

  /// 从持久化会话消息树构建完整 Git Graph。
  static SessionTurnGraph fromMessageTree({
    required Map<String?, List<SessionEntryMeta>> childrenByParent,
    required Set<String> activeMessageIds,
    required String? activeLastMessageId,
  }) {
    final rootEntries = childrenByParent[null];
    if (rootEntries == null || rootEntries.isEmpty) {
      return const SessionTurnGraph();
    }

    final visitedEntries = <String>{};
    final roots = _buildChildren(
      parentEntryId: null,
      parentNodeId: null,
      turnDepth: 0,
      inHeadContinuation: activeLastMessageId == null,
      childrenByParent: childrenByParent,
      activeMessageIds: activeMessageIds,
      activeLastMessageId: activeLastMessageId,
      visitedEntries: visitedEntries,
    );
    if (roots.isEmpty) return const SessionTurnGraph();

    return _layoutForest(roots);
  }

  /// 当会话尚未落盘（如纯内存测试消息）时，根据消息流生成单轨线性 Git Graph 兜底。
  static SessionTurnGraph fromLinearMessages(List<AgentMessage> messages) {
    if (messages.isEmpty) return const SessionTurnGraph();

    final nodes = <_RawTurnNode>[];
    AgentMessage? currentUser;
    AgentMessage? currentLastResponse;
    String assistantPreview = '';
    var toolCount = 0;
    var imageCount = 0;

    void flush() {
      final user = currentUser;
      if (user == null) return;
      final tail = currentLastResponse ?? user;
      final turnNumber = nodes.length + 1;
      nodes.add(
        _RawTurnNode(
          node: SessionTurnNode(
            id: user.id,
            parentNodeId: nodes.isEmpty ? null : nodes.last.node.id,
            userEntryId: null,
            userMessageId: user.id,
            tailEntryId: tail.id,
            tailMessageId: tail.id,
            turnNumber: turnNumber,
            userPreview: _compactPreview(user.content),
            assistantPreview: assistantPreview,
            toolCount: toolCount,
            imageCount: imageCount,
            timestamp: user.createdAt,
            isOnActivePath: true,
            isHead: false,
            isHeadContinuation: false,
            isReplyBranch: false,
            hasResponse: currentLastResponse != null,
            isBackedBySessionLog: false,
          ),
        ),
      );
      currentUser = null;
      currentLastResponse = null;
      assistantPreview = '';
      toolCount = 0;
      imageCount = 0;
    }

    for (final msg in messages) {
      if (msg.role == AgentRole.user ||
          (msg.role == AgentRole.system &&
              msg.isUserSystemInstruction &&
              msg.content.trim().isNotEmpty)) {
        flush();
        currentUser = msg;
        imageCount = msg.images.length;
      } else if (msg.role == AgentRole.assistant) {
        if (currentUser == null) continue;
        currentLastResponse = msg;
        final cleaned = _compactPreview(ReplyMarker.strip(msg.content));
        if (cleaned.isNotEmpty) {
          assistantPreview = cleaned;
        }
      } else if (msg.role == AgentRole.tool) {
        if (currentUser == null) continue;
        currentLastResponse = msg;
        toolCount++;
        if (msg.hasToolImage) imageCount++;
      }
    }
    flush();

    if (nodes.isEmpty) return const SessionTurnGraph();

    // 标记末尾节点为 HEAD 并串成单链
    final rows = <SessionGraphRow>[];
    for (var i = 0; i < nodes.length; i++) {
      final raw = nodes[i].node;
      final isHead = i == nodes.length - 1;
      final node = SessionTurnNode(
        id: raw.id,
        parentNodeId: raw.parentNodeId,
        userEntryId: raw.userEntryId,
        userMessageId: raw.userMessageId,
        tailEntryId: raw.tailEntryId,
        tailMessageId: raw.tailMessageId,
        turnNumber: raw.turnNumber,
        userPreview: raw.userPreview,
        assistantPreview: raw.assistantPreview,
        toolCount: raw.toolCount,
        imageCount: raw.imageCount,
        timestamp: raw.timestamp,
        isOnActivePath: true,
        isHead: isHead,
        isHeadContinuation: false,
        isReplyBranch: false,
        hasResponse: raw.hasResponse,
        isBackedBySessionLog: false,
      );
      rows.add(
        SessionGraphRow(
          node: node,
          rowIndex: i,
          lane: 0,
          parentLane: i == 0 ? null : 0,
          parentEdgeActive: i > 0,
          parentEdgeDashed: false,
          hasBottomEdge: !isHead,
          bottomEdgeActive: !isHead,
          bottomEdgeDashed: false,
        ),
      );
    }

    return SessionTurnGraph(
      rows: List.unmodifiable(rows),
      laneCount: 1,
      headRowIndex: rows.length - 1,
      branchCount: 1,
    );
  }

  static List<_RawTurnNode> _buildChildren({
    required String? parentEntryId,
    required String? parentNodeId,
    required int turnDepth,
    required bool inHeadContinuation,
    required Map<String?, List<SessionEntryMeta>> childrenByParent,
    required Set<String> activeMessageIds,
    required String? activeLastMessageId,
    required Set<String> visitedEntries,
  }) {
    final entries = childrenByParent[parentEntryId];
    if (entries == null || entries.isEmpty) return const [];

    final result = <_RawTurnNode>[];
    for (final start in entries) {
      if (start.id.isEmpty || !visitedEntries.add(start.id)) continue;

      if (_isTurnStart(start)) {
        var tail = start;
        var assistantPreview = '';
        var toolCount = 0;
        var isOnActive = activeMessageIds.contains(start.id);
        var isHead = start.id == activeLastMessageId;

        while (!isHead) {
          final nextList = childrenByParent[tail.id];
          if (nextList == null || nextList.length != 1) break;
          final next = nextList.first;
          if (_isTurnStart(next) || !visitedEntries.add(next.id)) break;
          tail = next;
          if (next.role == 'toolResult') {
            toolCount++;
          } else if (next.role == 'assistant' && next.preview.isNotEmpty) {
            final cleaned = _compactPreview(ReplyMarker.strip(next.preview));
            if (cleaned.isNotEmpty) assistantPreview = cleaned;
          }
          if (activeMessageIds.contains(next.id)) isOnActive = true;
          if (next.id == activeLastMessageId) isHead = true;
        }

        final isCont = inHeadContinuation && !isOnActive;
        final nextDepth = turnDepth + 1;
        final node = SessionTurnNode(
          id: start.id,
          parentNodeId: parentNodeId,
          userEntryId: start.id,
          userMessageId: start.messageId,
          tailEntryId: tail.id,
          tailMessageId: tail.messageId,
          turnNumber: nextDepth,
          userPreview: _compactPreview(start.preview),
          assistantPreview: assistantPreview,
          toolCount: toolCount,
          timestamp: start.timestamp ?? tail.timestamp,
          isOnActivePath: isOnActive,
          isHead: isHead,
          isHeadContinuation: isCont,
          isReplyBranch: false,
          hasResponse: tail.id != start.id,
          isBackedBySessionLog: true,
        );
        final raw = _RawTurnNode(node: node);
        raw.children.addAll(
          _buildChildren(
            parentEntryId: tail.id,
            parentNodeId: node.id,
            turnDepth: nextDepth,
            inHeadContinuation: isHead || isCont,
            childrenByParent: childrenByParent,
            activeMessageIds: activeMessageIds,
            activeLastMessageId: activeLastMessageId,
            visitedEntries: visitedEntries,
          ),
        );
        result.add(raw);
      } else {
        // 助手回复或工具结果分叉（例如同一提问的多个回复版本）
        var tail = start;
        var assistantPreview = start.role == 'assistant'
            ? _compactPreview(ReplyMarker.strip(start.preview))
            : '';
        var toolCount = start.role == 'toolResult' ? 1 : 0;
        var isOnActive = activeMessageIds.contains(start.id);
        var isHead = start.id == activeLastMessageId;

        while (!isHead) {
          final nextList = childrenByParent[tail.id];
          if (nextList == null || nextList.length != 1) break;
          final next = nextList.first;
          if (_isTurnStart(next) || !visitedEntries.add(next.id)) break;
          tail = next;
          if (next.role == 'toolResult') {
            toolCount++;
          } else if (next.role == 'assistant' && next.preview.isNotEmpty) {
            final cleaned = _compactPreview(ReplyMarker.strip(next.preview));
            if (cleaned.isNotEmpty) assistantPreview = cleaned;
          }
          if (activeMessageIds.contains(next.id)) isOnActive = true;
          if (next.id == activeLastMessageId) isHead = true;
        }

        final isCont = inHeadContinuation && !isOnActive;
        final depth = turnDepth > 0 ? turnDepth : 1;
        final node = SessionTurnNode(
          id: start.id,
          parentNodeId: parentNodeId,
          userEntryId: null,
          userMessageId: null,
          tailEntryId: tail.id,
          tailMessageId: tail.messageId,
          turnNumber: depth,
          userPreview: '',
          assistantPreview: assistantPreview,
          toolCount: toolCount,
          timestamp: start.timestamp ?? tail.timestamp,
          isOnActivePath: isOnActive,
          isHead: isHead,
          isHeadContinuation: isCont,
          isReplyBranch: true,
          hasResponse: true,
          isBackedBySessionLog: true,
        );
        final raw = _RawTurnNode(node: node);
        raw.children.addAll(
          _buildChildren(
            parentEntryId: tail.id,
            parentNodeId: node.id,
            turnDepth: depth,
            inHeadContinuation: isHead || isCont,
            childrenByParent: childrenByParent,
            activeMessageIds: activeMessageIds,
            activeLastMessageId: activeLastMessageId,
            visitedEntries: visitedEntries,
          ),
        );
        result.add(raw);
      }
    }
    return result;
  }

  static SessionTurnGraph _layoutForest(List<_RawTurnNode> roots) {
    var branchCount = 0;
    bool computeMeta(_RawTurnNode raw) {
      var hasActive = raw.node.isOnActivePath;
      if (raw.children.isEmpty) {
        branchCount++;
      } else {
        for (final child in raw.children) {
          if (computeMeta(child)) hasActive = true;
        }
      }
      raw.subtreeHasActive = hasActive;
      return hasActive;
    }

    for (final root in roots) {
      computeMeta(root);
    }

    final rows = <SessionGraphRow>[];
    var maxLane = 0;
    var headRowIndex = -1;

    _RawTurnNode pickPrimary(List<_RawTurnNode> list) {
      for (final item in list) {
        if (item.subtreeHasActive) return item;
      }
      return list.last;
    }

    void emitNode(
      _RawTurnNode raw, {
      required int lane,
      required int? parentLane,
      required bool parentEdgeActive,
      required bool parentEdgeDashed,
      required List<SessionGraphLanePass> passLanes,
    }) {
      if (lane > maxLane) maxLane = lane;
      final rowIndex = rows.length;
      if (raw.node.isHead) headRowIndex = rowIndex;

      final _RawTurnNode? primaryChild = raw.children.isEmpty
          ? null
          : pickPrimary(raw.children);
      final bottomActive =
          primaryChild != null && primaryChild.node.isOnActivePath;
      final bottomDashed =
          primaryChild != null &&
          !bottomActive &&
          (raw.node.isHead || raw.node.isHeadContinuation);

      rows.add(
        SessionGraphRow(
          node: raw.node,
          rowIndex: rowIndex,
          lane: lane,
          passThroughLanes: List<SessionGraphLanePass>.unmodifiable(passLanes),
          parentLane: parentLane,
          parentEdgeActive: parentEdgeActive,
          parentEdgeDashed: parentEdgeDashed,
          hasBottomEdge: primaryChild != null,
          bottomEdgeActive: bottomActive,
          bottomEdgeDashed: bottomDashed,
        ),
      );

      if (primaryChild == null) return;

      final secondaryChildren = [
        for (final child in raw.children)
          if (!identical(child, primaryChild)) child,
      ];

      if (secondaryChildren.isNotEmpty) {
        final nextPass = <SessionGraphLanePass>[
          ...passLanes,
          SessionGraphLanePass(
            lane: lane,
            isActive: bottomActive,
            isDashed: bottomDashed,
          ),
        ];
        final secDashed = raw.node.isHead || raw.node.isHeadContinuation;
        for (final sec in secondaryChildren) {
          emitNode(
            sec,
            lane: lane + 1,
            parentLane: lane,
            parentEdgeActive: false,
            parentEdgeDashed: secDashed,
            passLanes: nextPass,
          );
        }
      }

      emitNode(
        primaryChild,
        lane: lane,
        parentLane: lane,
        parentEdgeActive: bottomActive,
        parentEdgeDashed: bottomDashed,
        passLanes: passLanes,
      );
    }

    final primaryRoot = pickPrimary(roots);
    for (final root in roots) {
      if (identical(root, primaryRoot)) continue;
      emitNode(
        root,
        lane: 1,
        parentLane: null,
        parentEdgeActive: false,
        parentEdgeDashed: false,
        passLanes: const [],
      );
    }
    emitNode(
      primaryRoot,
      lane: 0,
      parentLane: null,
      parentEdgeActive: false,
      parentEdgeDashed: false,
      passLanes: const [],
    );

    return SessionTurnGraph(
      rows: List<SessionGraphRow>.unmodifiable(rows),
      laneCount: maxLane + 1,
      headRowIndex: headRowIndex,
      branchCount: branchCount,
    );
  }

  static String _compactPreview(String text) {
    final clean = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.length <= 120) return clean;
    return '${clean.substring(0, 120)}…';
  }
}

class _RawTurnNode {
  final SessionTurnNode node;
  final List<_RawTurnNode> children = [];
  bool subtreeHasActive = false;

  _RawTurnNode({required this.node});
}

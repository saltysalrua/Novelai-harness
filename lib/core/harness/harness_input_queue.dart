import 'dart:collection';

import 'package:novelai_harness/core/harness/types.dart';

/// 运行中排队等待发送的用户消息条目（供 UI 展示、提前插队或移除）
class QueuedAgentInput {
  final String id;
  final String text;
  final List<AgentMessageImage>? images;
  final List<AgentMessageFile>? files;
  final String? llmContext;

  const QueuedAgentInput({
    required this.id,
    required this.text,
    this.images,
    this.files,
    this.llmContext,
  });
}

/// 运行中中途纠偏（steering）与顺延追问（followUp）队列管理器
class HarnessInputQueue {
  final Queue<QueuedAgentInput> _steering = Queue();
  final Queue<QueuedAgentInput> _followUp = Queue();
  int _seq = 0;

  int get steeringLength => _steering.length;
  int get followUpLength => _followUp.length;
  bool get hasSteering => _steering.isNotEmpty;
  List<QueuedAgentInput> get steeringItems => List.unmodifiable(_steering);
  List<QueuedAgentInput> get followUpItems => List.unmodifiable(_followUp);

  bool enqueueSteering(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    final hasFiles = files != null && files.isNotEmpty;
    if (text.trim().isEmpty && !hasImages && !hasFiles) return false;
    _steering.add(
      QueuedAgentInput(
        id: 'q_${++_seq}',
        text: text,
        images: images,
        files: files,
        llmContext: llmContext,
      ),
    );
    return true;
  }

  bool enqueueFollowUp(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
  }) {
    final hasImages = images != null && images.isNotEmpty;
    final hasFiles = files != null && files.isNotEmpty;
    if (text.trim().isEmpty && !hasImages && !hasFiles) return false;
    _followUp.add(
      QueuedAgentInput(
        id: 'q_${++_seq}',
        text: text,
        images: images,
        files: files,
        llmContext: llmContext,
      ),
    );
    return true;
  }

  bool promoteFollowUpToSteering(String id) {
    QueuedAgentInput? matched;
    for (final item in _followUp) {
      if (item.id == id) {
        matched = item;
        break;
      }
    }
    if (matched == null) return false;
    _followUp.remove(matched);
    _steering.add(matched);
    return true;
  }

  bool remove(String id) {
    var removed = false;
    _followUp.removeWhere((item) {
      if (item.id == id) {
        removed = true;
        return true;
      }
      return false;
    });
    if (!removed) {
      _steering.removeWhere((item) {
        if (item.id == id) {
          removed = true;
          return true;
        }
        return false;
      });
    }
    return removed;
  }

  List<QueuedAgentInput> drainSteering() {
    if (_steering.isEmpty) return const [];
    final drained = _steering.toList(growable: false);
    _steering.clear();
    return drained;
  }

  QueuedAgentInput? takeNextFollowUp() =>
      _followUp.isEmpty ? null : _followUp.removeFirst();

  List<QueuedAgentInput> drainAll() {
    if (_steering.isEmpty && _followUp.isEmpty) return const [];
    final drained = <QueuedAgentInput>[..._steering, ..._followUp];
    _steering.clear();
    _followUp.clear();
    return List<QueuedAgentInput>.unmodifiable(drained);
  }

  bool clear() {
    if (_steering.isEmpty && _followUp.isEmpty) return false;
    _steering.clear();
    _followUp.clear();
    return true;
  }
}

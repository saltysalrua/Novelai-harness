import 'dart:convert';

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 工具签名快照：用于对比相邻两轮同一工具的定义是否变化
class HarnessToolSignatureSnapshot {
  final AgentTool tool;
  final String fingerprint;

  HarnessToolSignatureSnapshot(this.tool)
    : fingerprint = jsonEncode({
        'name': tool.name,
        'description': tool.description,
        'parameters': tool.parameters,
      });
}

/// 挂在某条用户消息上的中段系统指令 / 工具增量变更
class HarnessMidConversationDelta {
  final String instructionText;
  final List<MidConversationToolSpec> addedTools;
  final List<String> removedToolNames;

  const HarnessMidConversationDelta({
    required this.instructionText,
    required this.addedTools,
    required this.removedToolNames,
  });

  bool get isEmpty =>
      instructionText.isEmpty && addedTools.isEmpty && removedToolNames.isEmpty;
}

/// Interactions API 中段 system_input 缓存锚点与增量追踪器（纯 Dart）
class HarnessMidConversationAnchor {
  String? _providerModelKey;
  String? _systemPrompt;
  List<AgentTool>? _baseTools;
  String? _lastEffectiveSystemPrompt;
  Map<String, HarnessToolSignatureSnapshot>? _lastEffectiveTools;
  final Map<String, HarnessMidConversationDelta> _turnDeltas = {};
  final Set<String> _mountedSecondaryToolNames = {};

  String? get systemPrompt => _systemPrompt;
  List<AgentTool>? get baseTools => _baseTools;
  Set<String> get mountedSecondaryToolNames => _mountedSecondaryToolNames;

  HarnessMidConversationDelta? deltaFor(String messageId) =>
      _turnDeltas[messageId];

  List<String> mountSecondaryTools(
    Iterable<String> toolNames, {
    required bool Function(String name) isKnownTool,
  }) {
    final newlyMounted = <String>[];
    for (final raw in toolNames) {
      final name = raw.trim();
      if (name.isEmpty || !isKnownTool(name)) continue;
      if (_mountedSecondaryToolNames.add(name)) {
        newlyMounted.add(name);
      }
    }
    return newlyMounted;
  }

  void reset({bool clearMountedTools = true}) {
    _providerModelKey = null;
    _systemPrompt = null;
    _baseTools = null;
    _lastEffectiveSystemPrompt = null;
    _lastEffectiveTools = null;
    _turnDeltas.clear();
    if (clearMountedTools) {
      _mountedSecondaryToolNames.clear();
    }
  }

  /// 历史截断后若任何已记录的增量锚点被裁掉，重置缓存锚点以防增量失步
  void resetIfAnyDeltaDropped(Set<String> keptMessageIds) {
    if (_turnDeltas.isNotEmpty) {
      final droppedDelta = _turnDeltas.keys.any(
        (id) => !keptMessageIds.contains(id),
      );
      if (droppedDelta) {
        reset(clearMountedTools: true);
      }
    }
  }

  ({String systemPrompt, List<AgentTool> activeTools}) resolveTurnAnchor({
    required String userMsgId,
    required String liveSystemPrompt,
    required List<AgentTool> liveActiveTools,
    required bool useMidConv,
    required String? providerAnchorKey,
  }) {
    if (!useMidConv) {
      return (systemPrompt: liveSystemPrompt, activeTools: liveActiveTools);
    }
    if (_systemPrompt == null || _providerModelKey != providerAnchorKey) {
      reset(clearMountedTools: false);
      _providerModelKey = providerAnchorKey;
      _systemPrompt = liveSystemPrompt;
      _baseTools = List<AgentTool>.unmodifiable(liveActiveTools);
      _lastEffectiveSystemPrompt = liveSystemPrompt;
      _lastEffectiveTools = {
        for (final tool in liveActiveTools)
          tool.name: HarnessToolSignatureSnapshot(tool),
      };
    } else {
      final promptChanged = liveSystemPrompt != _lastEffectiveSystemPrompt;
      final prevTools =
          _lastEffectiveTools ?? const <String, HarnessToolSignatureSnapshot>{};
      final nextTools = {
        for (final tool in liveActiveTools)
          tool.name: HarnessToolSignatureSnapshot(tool),
      };
      final removedNames = <String>[
        for (final entry in prevTools.entries)
          if (nextTools[entry.key] == null ||
              nextTools[entry.key]!.fingerprint != entry.value.fingerprint)
            entry.key,
      ];
      final addedSpecs = <MidConversationToolSpec>[
        for (final entry in nextTools.entries)
          if (prevTools[entry.key] == null ||
              prevTools[entry.key]!.fingerprint != entry.value.fingerprint)
            MidConversationToolSpec(
              name: entry.value.tool.name,
              description: entry.value.tool.description,
              parameters: entry.value.tool.parameters,
            ),
      ];
      if (promptChanged || removedNames.isNotEmpty || addedSpecs.isNotEmpty) {
        _turnDeltas[userMsgId] = HarnessMidConversationDelta(
          instructionText: promptChanged
              ? '系统指令与工作台配置已更新。以下最新系统指令即时生效，若与先前指令冲突请以本次为准：\n\n$liveSystemPrompt'
              : '',
          addedTools: addedSpecs,
          removedToolNames: removedNames,
        );
        _lastEffectiveSystemPrompt = liveSystemPrompt;
        _lastEffectiveTools = nextTools;
      }
    }
    return (systemPrompt: _systemPrompt!, activeTools: _baseTools!);
  }

  /// 同回合工具循环中无新用户消息边界时，将新挂载的二级工具直接提升至当前轮的 activeTools，
  /// 同时同步更新基线与已生效快照，避免在 function_result 后非法插入 system_input，
  /// 也避免下一轮用户消息重复注入同一 addedTools 增量。
  List<AgentTool> promoteMidLoopTools(
    List<AgentTool> liveActiveTools, {
    required bool useMidConv,
  }) {
    if (!useMidConv || _baseTools == null) {
      return liveActiveTools;
    }
    final baseByName = {for (final tool in _baseTools!) tool.name};
    final prevEffective =
        _lastEffectiveTools ?? const <String, HarnessToolSignatureSnapshot>{};
    final additions = <AgentTool>[
      for (final tool in liveActiveTools)
        if (!baseByName.contains(tool.name) &&
            !prevEffective.containsKey(tool.name))
          tool,
    ];
    if (additions.isEmpty) {
      return _baseTools!;
    }
    _baseTools = List<AgentTool>.unmodifiable([..._baseTools!, ...additions]);
    final nextEffective = Map<String, HarnessToolSignatureSnapshot>.from(
      prevEffective,
    );
    for (final tool in additions) {
      nextEffective[tool.name] = HarnessToolSignatureSnapshot(tool);
    }
    _lastEffectiveTools = nextEffective;
    return _baseTools!;
  }
}

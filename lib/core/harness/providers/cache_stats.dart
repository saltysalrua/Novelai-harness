import 'dart:math' as math;

import 'package:novelai_harness/core/harness/types.dart';

/// 缓存浪费归因噪声阈值（低于该 Token 数视为正常变动，不记为击穿）。
const int kCacheMissNoiseFloorTokens = 1024;

/// 默认短 TTL 缓存有效期（5 分钟，对齐 OpenAI / Anthropic 默认前缀缓存 TTL）。
const int kDefaultShortCacheTtlMs = 5 * 60 * 1000;

/// 缓存击穿原因枚举。
enum CacheMissCause {
  modelChanged('模型/服务商切换'),
  ttlExpired('闲置超时（TTL 过期）'),
  prefixOrRoutingDrift('前缀变动或网关路由漂移');

  final String label;
  const CacheMissCause(this.label);
}

/// 单次有效缓存击穿记录。
class CacheMissRecord {
  final String messageId;
  final int missedTokens;
  final int idleMs;
  final bool modelChanged;
  final CacheMissCause likelyCause;

  const CacheMissRecord({
    required this.messageId,
    required this.missedTokens,
    required this.idleMs,
    required this.modelChanged,
    required this.likelyCause,
  });
}

/// 会话级缓存浪费诊断汇总。
class SessionCacheWasteSummary {
  final int totalMissedTokens;
  final int missCount;
  final List<CacheMissRecord> recentMisses;

  const SessionCacheWasteSummary({
    this.totalMissedTokens = 0,
    this.missCount = 0,
    this.recentMisses = const [],
  });

  CacheMissCause? get lastMissCause =>
      recentMisses.isEmpty ? null : recentMisses.last.likelyCause;
}

/// 沿消息时间线诊断提示词缓存击穿（移植自 `pi` 的 `cache-stats.ts`）。
///
/// 使用 [reportedCache] 粘性标记区分「支持缓存但本轮 0 命中」与
/// 「从未报告过缓存读数的供应商」，避免对不返回缓存统计的服务商产生误报。
/// 遇到 [compactionBoundaryIds] 中的消息 ID 时重置基线，压缩后的首轮不计入浪费。
SessionCacheWasteSummary analyzeSessionCacheMisses(
  List<AgentMessage> messages, {
  Set<String> compactionBoundaryIds = const {},
  int noiseFloorTokens = kCacheMissNoiseFloorTokens,
  int shortCacheTtlMs = kDefaultShortCacheTtlMs,
  int maxRecentMisses = 20,
}) {
  int? prevPromptTokens;
  String? prevModelKey;
  DateTime? prevTimestamp;
  var reportedCache = false;

  var totalMissedTokens = 0;
  var missCount = 0;
  final recentMisses = <CacheMissRecord>[];

  for (final m in messages) {
    if (compactionBoundaryIds.contains(m.id)) {
      prevPromptTokens = null;
      prevModelKey = null;
      prevTimestamp = null;
    }
    if (m.role != AgentRole.assistant) continue;

    final u = m.usage;
    if (u == null || u.totalInput <= 0) continue;

    final curPromptTokens = u.totalInput;
    final curModelKey = m.providerModelKey;

    if (u.cacheReadReported || u.cacheRead > 0) {
      reportedCache = true;
    }

    if (prevPromptTokens != null && (reportedCache || u.cacheReadReported)) {
      final expectedCached = math.min(prevPromptTokens, curPromptTokens);
      final missed = expectedCached - u.cacheRead;
      if (missed > noiseFloorTokens) {
        final rawIdleMs = prevTimestamp != null
            ? m.createdAt.difference(prevTimestamp).inMilliseconds
            : 0;
        final idleMs = rawIdleMs < 0 ? 0 : rawIdleMs;
        final modelChanged =
            prevModelKey != null &&
            curModelKey != null &&
            prevModelKey != curModelKey;
        final likelyCause = modelChanged
            ? CacheMissCause.modelChanged
            : (idleMs > shortCacheTtlMs
                  ? CacheMissCause.ttlExpired
                  : CacheMissCause.prefixOrRoutingDrift);

        totalMissedTokens += missed;
        missCount++;
        recentMisses.add(
          CacheMissRecord(
            messageId: m.id,
            missedTokens: missed,
            idleMs: idleMs,
            modelChanged: modelChanged,
            likelyCause: likelyCause,
          ),
        );
        if (recentMisses.length > maxRecentMisses) {
          recentMisses.removeAt(0);
        }
      }
    }

    prevPromptTokens = curPromptTokens;
    prevModelKey = curModelKey;
    prevTimestamp = m.createdAt;
  }

  return SessionCacheWasteSummary(
    totalMissedTokens: totalMissedTokens,
    missCount: missCount,
    recentMisses: List<CacheMissRecord>.unmodifiable(recentMisses),
  );
}

/// 单会话的提示词缓存健康诊断摘要。
///
/// 剔除首轮冷启动与超过 [idleThreshold] 的闲置过期轮次后，计算活跃连续轮次的
/// 真实缓存命中率，并统计短间隔内的意外归零次数（常由中转站多节点漂移引起）。
class SessionCacheHealth {
  final int activeTurns;
  final int activeTotalInput;
  final int activeCacheRead;
  final int midSessionResets;
  final int missedTokens;
  final int missCount;
  final CacheMissCause? lastMissCause;

  const SessionCacheHealth({
    this.activeTurns = 0,
    this.activeTotalInput = 0,
    this.activeCacheRead = 0,
    this.midSessionResets = 0,
    this.missedTokens = 0,
    this.missCount = 0,
    this.lastMissCause,
  });

  String? get lastMissReason => lastMissCause?.label;

  double? get activeHitRate =>
      activeTotalInput > 0 ? activeCacheRead / activeTotalInput : null;

  static SessionCacheHealth analyze(
    List<AgentMessage> messages, {
    Duration idleThreshold = const Duration(minutes: 5),
    Set<String> compactionBoundaryIds = const {},
  }) {
    var activeTurns = 0;
    var activeTotalInput = 0;
    var activeCacheRead = 0;
    var midSessionResets = 0;

    DateTime? prevTime;
    String? prevKey;

    for (final m in messages) {
      if (m.role != AgentRole.assistant) continue;
      final u = m.usage;
      if (u == null || u.totalInput <= 0 || !u.cacheReadReported) continue;

      final key = m.providerModelKey;
      if (prevTime != null) {
        final gap = m.createdAt.difference(prevTime);
        final sameModel = prevKey == null || key == null || prevKey == key;
        if (!gap.isNegative && gap <= idleThreshold && sameModel) {
          activeTurns++;
          activeTotalInput += u.totalInput;
          activeCacheRead += u.cacheRead;
          if (u.cacheRead == 0) {
            midSessionResets++;
          }
        }
      }
      prevTime = m.createdAt;
      prevKey = key;
    }

    final waste = analyzeSessionCacheMisses(
      messages,
      compactionBoundaryIds: compactionBoundaryIds,
      shortCacheTtlMs: idleThreshold.inMilliseconds,
    );

    return SessionCacheHealth(
      activeTurns: activeTurns,
      activeTotalInput: activeTotalInput,
      activeCacheRead: activeCacheRead,
      midSessionResets: midSessionResets,
      missedTokens: waste.totalMissedTokens,
      missCount: waste.missCount,
      lastMissCause: waste.lastMissCause,
    );
  }
}

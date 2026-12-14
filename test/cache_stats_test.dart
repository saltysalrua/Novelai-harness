import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/providers/cache_stats.dart';
import 'package:novelai_harness/core/harness/types.dart';

void main() {
  group('analyzeSessionCacheMisses', () {
    final t0 = DateTime.utc(2026, 12, 14, 10, 0, 0);

    test('从未报告缓存的供应商不误报浪费', () {
      final summary = analyzeSessionCacheMisses([
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          provider: 'plain',
          model: 'm1',
          usage: const TokenUsage(input: 4000, cacheReadReported: false),
          createdAt: t0,
        ),
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          provider: 'plain',
          model: 'm1',
          usage: const TokenUsage(input: 4500, cacheReadReported: false),
          createdAt: t0.add(const Duration(seconds: 20)),
        ),
      ]);
      expect(summary.missCount, 0);
      expect(summary.totalMissedTokens, 0);
      expect(summary.recentMisses, isEmpty);
    });

    test('粘性 reportedCache 捕获支持缓存供应商后续 0 命中，并归因模型切换 / TTL / 漂移', () {
      final summary = analyzeSessionCacheMisses([
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          provider: 'p1',
          model: 'claude-sonnet',
          usage: const TokenUsage(
            input: 500,
            cacheRead: 3500,
            cacheReadReported: true,
          ),
          createdAt: t0,
        ),
        // +20s 同模型前缀变动/网关漂移（即使该条未显式标 cacheReadReported，粘性标记仍识别）
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          provider: 'p1',
          model: 'claude-sonnet',
          usage: const TokenUsage(
            input: 4200,
            cacheRead: 0,
            cacheReadReported: false,
          ),
          createdAt: t0.add(const Duration(seconds: 20)),
        ),
        // +6m TTL 过期
        AgentMessage(
          id: 'a3',
          role: AgentRole.assistant,
          provider: 'p1',
          model: 'claude-sonnet',
          usage: const TokenUsage(
            input: 4400,
            cacheRead: 100,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(minutes: 6, seconds: 20)),
        ),
        // +10s 切换模型
        AgentMessage(
          id: 'a4',
          role: AgentRole.assistant,
          provider: 'p2',
          model: 'gpt-5',
          usage: const TokenUsage(
            input: 4600,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(minutes: 6, seconds: 30)),
        ),
      ]);

      expect(summary.missCount, 3);
      expect(summary.recentMisses[0].messageId, 'a2');
      expect(
        summary.recentMisses[0].likelyCause,
        CacheMissCause.prefixOrRoutingDrift,
      );
      expect(summary.recentMisses[0].missedTokens, 4000);

      expect(summary.recentMisses[1].messageId, 'a3');
      expect(summary.recentMisses[1].likelyCause, CacheMissCause.ttlExpired);
      expect(summary.recentMisses[1].missedTokens, 4100);

      expect(summary.recentMisses[2].messageId, 'a4');
      expect(summary.recentMisses[2].modelChanged, isTrue);
      expect(summary.recentMisses[2].likelyCause, CacheMissCause.modelChanged);
      expect(summary.recentMisses[2].missedTokens, 4500);
      expect(summary.totalMissedTokens, 4000 + 4100 + 4500);
    });

    test('遇到压缩边界后重置基线，压缩首轮不记为缓存击穿', () {
      final summary = analyzeSessionCacheMisses(
        [
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            provider: 'p1',
            model: 'claude',
            usage: const TokenUsage(
              input: 200,
              cacheRead: 4000,
              cacheReadReported: true,
            ),
            createdAt: t0,
          ),
          AgentMessage(
            id: 'compaction_1',
            role: AgentRole.user,
            content: 'summary',
            createdAt: t0.add(const Duration(seconds: 10)),
          ),
          AgentMessage(
            id: 'a2',
            role: AgentRole.assistant,
            provider: 'p1',
            model: 'claude',
            usage: const TokenUsage(
              input: 2000,
              cacheRead: 0,
              cacheReadReported: true,
            ),
            createdAt: t0.add(const Duration(seconds: 15)),
          ),
        ],
        compactionBoundaryIds: {'compaction_1'},
      );
      expect(summary.missCount, 0);
      expect(summary.totalMissedTokens, 0);
    });

    test('低于噪声阈值 (<= 1024 tokens) 的轻微变动不记入浪费', () {
      final summary = analyzeSessionCacheMisses([
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          provider: 'p1',
          model: 'm',
          usage: const TokenUsage(
            input: 100,
            cacheRead: 900,
            cacheReadReported: true,
          ),
          createdAt: t0,
        ),
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          provider: 'p1',
          model: 'm',
          usage: const TokenUsage(
            input: 1200,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(seconds: 5)),
        ),
      ]);
      expect(summary.missCount, 0);
    });
  });
}

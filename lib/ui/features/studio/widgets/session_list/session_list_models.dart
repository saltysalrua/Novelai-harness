import 'package:flutter/foundation.dart' show immutable;

import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';

/// 会话列表扁平化渲染条目：时间分组标题 / 会话项
sealed class SessionListEntry {
  const SessionListEntry();
}

final class SessionGroupHeader extends SessionListEntry {
  final SessionTimeBucket bucket;
  final String label;
  final bool isFirst;

  const SessionGroupHeader({
    required this.bucket,
    required this.label,
    required this.isFirst,
  });
}

final class SessionItemEntry extends SessionListEntry {
  final SessionInfo session;

  const SessionItemEntry(this.session);
}

enum SessionTimeBucket { today, yesterday, last7Days, earlier }

enum SessionFilterKind { all, empty, today, last7Days, earlier, model }

@immutable
class SessionFilter {
  final SessionFilterKind kind;
  final String? modelId;

  const SessionFilter.all() : kind = SessionFilterKind.all, modelId = null;
  const SessionFilter.empty() : kind = SessionFilterKind.empty, modelId = null;
  const SessionFilter.today() : kind = SessionFilterKind.today, modelId = null;
  const SessionFilter.last7Days()
    : kind = SessionFilterKind.last7Days,
      modelId = null;
  const SessionFilter.earlier()
    : kind = SessionFilterKind.earlier,
      modelId = null;
  const SessionFilter.model(this.modelId) : kind = SessionFilterKind.model;

  @override
  bool operator ==(Object other) =>
      other is SessionFilter && other.kind == kind && other.modelId == modelId;

  @override
  int get hashCode => Object.hash(kind, modelId);
}

class SessionFilterOption {
  final SessionFilter filter;
  final String label;
  final int count;

  const SessionFilterOption({
    required this.filter,
    required this.label,
    required this.count,
  });
}

SessionTimeBucket sessionTimeBucketFor(DateTime dt, DateTime todayStart) {
  final local = dt.toLocal();
  if (!local.isBefore(todayStart)) return SessionTimeBucket.today;
  final yesterdayStart = todayStart.subtract(const Duration(days: 1));
  if (!local.isBefore(yesterdayStart)) return SessionTimeBucket.yesterday;
  final weekStart = todayStart.subtract(const Duration(days: 6));
  if (!local.isBefore(weekStart)) return SessionTimeBucket.last7Days;
  return SessionTimeBucket.earlier;
}

bool matchesSessionFilter(
  SessionInfo session,
  SessionFilter filter,
  DateTime todayStart,
) {
  return switch (filter.kind) {
    SessionFilterKind.all => true,
    SessionFilterKind.empty => session.messageCount == 0,
    SessionFilterKind.today =>
      sessionTimeBucketFor(session.lastModified, todayStart) ==
          SessionTimeBucket.today,
    SessionFilterKind.last7Days => switch (sessionTimeBucketFor(
      session.lastModified,
      todayStart,
    )) {
      SessionTimeBucket.today ||
      SessionTimeBucket.yesterday ||
      SessionTimeBucket.last7Days => true,
      SessionTimeBucket.earlier => false,
    },
    SessionFilterKind.earlier =>
      sessionTimeBucketFor(session.lastModified, todayStart) ==
          SessionTimeBucket.earlier,
    SessionFilterKind.model =>
      (session.modelId?.trim() ?? '') == (filter.modelId ?? ''),
  };
}

List<SessionFilterOption> buildSessionFilterOptions(
  List<SessionInfo> allSessions,
  AppLocalizations l10n,
  DateTime todayStart,
  SessionFilter activeFilter,
) {
  if (allSessions.isEmpty) return const [];

  var emptyCount = 0;
  var todayCount = 0;
  var last7Count = 0;
  var earlierCount = 0;
  final modelCounts = <String, int>{};

  for (final s in allSessions) {
    if (s.messageCount == 0) emptyCount++;
    switch (sessionTimeBucketFor(s.lastModified, todayStart)) {
      case SessionTimeBucket.today:
        todayCount++;
        last7Count++;
      case SessionTimeBucket.yesterday:
      case SessionTimeBucket.last7Days:
        last7Count++;
      case SessionTimeBucket.earlier:
        earlierCount++;
    }
    final m = s.modelId?.trim() ?? '';
    if (m.isNotEmpty) {
      modelCounts[m] = (modelCounts[m] ?? 0) + 1;
    }
  }

  final options = <SessionFilterOption>[
    SessionFilterOption(
      filter: const SessionFilter.all(),
      label: l10n.commonAll,
      count: allSessions.length,
    ),
  ];

  void addIfUseful(SessionFilter filter, String label, int count) {
    if ((count > 0 && count < allSessions.length) || activeFilter == filter) {
      options.add(
        SessionFilterOption(filter: filter, label: label, count: count),
      );
    }
  }

  addIfUseful(const SessionFilter.empty(), l10n.sessionFilterEmpty, emptyCount);
  addIfUseful(const SessionFilter.today(), l10n.billPeriodToday, todayCount);
  if (last7Count > todayCount) {
    addIfUseful(
      const SessionFilter.last7Days(),
      l10n.billPeriodLast7Days,
      last7Count,
    );
  }
  addIfUseful(
    const SessionFilter.earlier(),
    l10n.sessionGroupEarlier,
    earlierCount,
  );

  if (modelCounts.length >= 2) {
    final sortedModels = modelCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in sortedModels.take(6)) {
      final filter = SessionFilter.model(entry.key);
      options.add(
        SessionFilterOption(
          filter: filter,
          label: entry.key,
          count: entry.value,
        ),
      );
    }
  } else if (activeFilter.kind == SessionFilterKind.model &&
      activeFilter.modelId != null) {
    options.add(
      SessionFilterOption(
        filter: activeFilter,
        label: activeFilter.modelId!,
        count: modelCounts[activeFilter.modelId!] ?? 0,
      ),
    );
  }

  // 只有「全部」且无任何可用细分条件时隐藏筛选条，避免无效占位
  if (options.length <= 1) return const [];
  return options;
}

List<SessionInfo> filterSessions(
  List<SessionInfo> allSessions, {
  required SessionFilter activeFilter,
  required String searchQuery,
  required DateTime todayStart,
}) {
  final hasFilter = activeFilter.kind != SessionFilterKind.all;
  final hasQuery = searchQuery.isNotEmpty;
  if (!hasFilter && !hasQuery) return allSessions;

  return allSessions
      .where((s) {
        if (hasFilter && !matchesSessionFilter(s, activeFilter, todayStart)) {
          return false;
        }
        if (!hasQuery) return true;
        return s.title.toLowerCase().contains(searchQuery) ||
            s.preview.toLowerCase().contains(searchQuery) ||
            (s.modelId?.toLowerCase().contains(searchQuery) ?? false);
      })
      .toList(growable: false);
}

String sessionBucketLabel(AppLocalizations l10n, SessionTimeBucket bucket) =>
    switch (bucket) {
      SessionTimeBucket.today => l10n.billPeriodToday,
      SessionTimeBucket.yesterday => l10n.sessionGroupYesterday,
      SessionTimeBucket.last7Days => l10n.billPeriodLast7Days,
      SessionTimeBucket.earlier => l10n.sessionGroupEarlier,
    };

List<SessionListEntry> buildGroupedSessionEntries(
  List<SessionInfo> sessions,
  AppLocalizations l10n,
  DateTime todayStart,
) {
  if (sessions.isEmpty) return const [];
  final entries = <SessionListEntry>[];
  SessionTimeBucket? lastBucket;

  for (final session in sessions) {
    final bucket = sessionTimeBucketFor(session.lastModified, todayStart);
    if (bucket != lastBucket) {
      entries.add(
        SessionGroupHeader(
          bucket: bucket,
          label: sessionBucketLabel(l10n, bucket),
          isFirst: lastBucket == null,
        ),
      );
      lastBucket = bucket;
    }
    entries.add(SessionItemEntry(session));
  }
  return entries;
}

String formatSessionDateTime(DateTime dt, AppLocalizations l10n) {
  final local = dt.toLocal();
  final now = DateTime.now();
  final isToday =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  String two(int n) => n.toString().padLeft(2, '0');
  final hhmm = '${two(local.hour)}:${two(local.minute)}';
  if (isToday) return hhmm;
  return l10n.sessionDateFormat(local.month, local.day, hhmm);
}

bool isRedundantSessionPreview(String title, String preview) {
  if (preview.isEmpty) return true;
  final normalizedTitle = title.trim();
  if (normalizedTitle == preview) return true;
  if (normalizedTitle.endsWith('...') || normalizedTitle.endsWith('…')) {
    final stem = normalizedTitle
        .replaceFirst(RegExp(r'(\.\.\.|…)$'), '')
        .trim();
    if (stem.length >= 6 &&
        preview.startsWith(stem) &&
        preview.length <= stem.length + 4) {
      return true;
    }
  }
  return false;
}

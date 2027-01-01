part of 'cloud_sync_service.dart';

/// 3-way 单项分类结果
enum _ThreeWayOutcome {
  noop,
  upload,
  download,
  deleteLocal,
  deleteRemote,
  conflict,
}

/// 统一 3-way 变更与冲突分类器（消除盲目 LWW 误覆盖）
_ThreeWayOutcome _classifyThreeWay({
  required PromptLibrarySyncMode mode,
  required bool usedCursor,
  required bool hasLocal,
  String? localDigest,
  DateTime? localTombstone,
  bool isLocalFactoryDefault = false,
  required bool hasRemote,
  String? remoteDigest,
  bool remoteDeleted = false,
  String? prevDigest,
}) {
  if (mode == PromptLibrarySyncMode.forcePush) {
    if (hasLocal) return _ThreeWayOutcome.upload;
    if (hasRemote && !remoteDeleted) return _ThreeWayOutcome.deleteRemote;
    return _ThreeWayOutcome.noop;
  }
  if (mode == PromptLibrarySyncMode.forcePull) {
    if (hasRemote && !remoteDeleted) return _ThreeWayOutcome.download;
    if (hasLocal) return _ThreeWayOutcome.deleteLocal;
    return _ThreeWayOutcome.noop;
  }

  // Merge mode:
  if (hasLocal && hasRemote && !remoteDeleted && localDigest == remoteDigest) {
    return _ThreeWayOutcome.noop;
  }

  if (!hasRemote) {
    if (hasLocal) {
      if (!usedCursor || prevDigest != localDigest) {
        return _ThreeWayOutcome.upload;
      }
      return _ThreeWayOutcome.noop;
    }
    if (localTombstone != null && prevDigest != null) {
      return _ThreeWayOutcome.deleteRemote;
    }
    return _ThreeWayOutcome.noop;
  }

  if (!hasLocal && localTombstone == null) {
    return remoteDeleted ? _ThreeWayOutcome.noop : _ThreeWayOutcome.download;
  }

  if (!hasLocal && localTombstone != null && remoteDeleted) {
    return _ThreeWayOutcome.noop;
  }

  final localChanged = prevDigest == null
      ? !isLocalFactoryDefault
      : (hasLocal ? prevDigest != localDigest : true);
  final remoteChanged = prevDigest == null
      ? true
      : (remoteDeleted || prevDigest != remoteDigest);

  if (!localChanged && remoteChanged) {
    return remoteDeleted
        ? _ThreeWayOutcome.deleteLocal
        : _ThreeWayOutcome.download;
  }
  if (localChanged && !remoteChanged) {
    return hasLocal ? _ThreeWayOutcome.upload : _ThreeWayOutcome.deleteRemote;
  }
  if (localChanged && remoteChanged) {
    return _ThreeWayOutcome.conflict;
  }
  return _ThreeWayOutcome.noop;
}

CloudSyncDiffAction _outcomeToDiffAction(_ThreeWayOutcome o) => switch (o) {
  _ThreeWayOutcome.upload => CloudSyncDiffAction.upload,
  _ThreeWayOutcome.download => CloudSyncDiffAction.download,
  _ThreeWayOutcome.deleteLocal => CloudSyncDiffAction.deleteLocal,
  _ThreeWayOutcome.deleteRemote => CloudSyncDiffAction.deleteRemote,
  _ThreeWayOutcome.conflict => CloudSyncDiffAction.conflict,
  _ThreeWayOutcome.noop => CloudSyncDiffAction.upload,
};

CloudSyncResolution _defaultResolutionForOutcome({
  required _ThreeWayOutcome outcome,
  DateTime? localUpdatedAt,
  DateTime? remoteUpdatedAt,
  bool hasLocal = true,
  bool remoteDeleted = false,
  bool preferRemoteOnTie = false,
}) {
  return switch (outcome) {
    _ThreeWayOutcome.upload ||
    _ThreeWayOutcome.deleteRemote => CloudSyncResolution.keepLocal,
    _ThreeWayOutcome.download ||
    _ThreeWayOutcome.deleteLocal => CloudSyncResolution.keepRemote,
    _ThreeWayOutcome.conflict => () {
      // 编辑 vs 删除冲突：默认保守保留未删除的一侧，避免默认误删用户数据
      if (hasLocal && remoteDeleted) return CloudSyncResolution.keepLocal;
      if (!hasLocal && !remoteDeleted) return CloudSyncResolution.keepRemote;
      final lMs = localUpdatedAt?.toUtc().millisecondsSinceEpoch ?? 0;
      final rMs = remoteUpdatedAt?.toUtc().millisecondsSinceEpoch ?? 0;
      if (lMs > rMs) return CloudSyncResolution.keepLocal;
      if (rMs > lMs) return CloudSyncResolution.keepRemote;
      return preferRemoteOnTie
          ? CloudSyncResolution.keepRemote
          : CloudSyncResolution.keepLocal;
    }(),
    _ThreeWayOutcome.noop => CloudSyncResolution.skip,
  };
}

/// 当用户显式选择“保留本地”覆盖远端冲突时，确保推送时间戳严格大于远端时间戳，
/// 保证线上既有 Worker v2 (`incomingMs < existingMs` 跳过保护) 100% 接收覆盖写入。
DateTime _ensurePushTimestampBeatsRemote(DateTime nowUtc, DateTime? remoteTs) {
  if (remoteTs == null) return nowUtc;
  final rUtc = remoteTs.toUtc();
  if (nowUtc.isAfter(rUtc)) return nowUtc;
  return rUtc.add(const Duration(seconds: 1));
}

/// 解析本地配置类文档的真实修改时间及时间可靠性标记。
///
/// 仅当 `localDocDigests` 命中当前追踪摘要且存在持久化 `localDocModifiedAt` 时，
/// 才认定该时间戳真实反映了用户修改发生时刻（`isReliable = true`）；
/// 否则退回同步基线或当前时刻并标记 `isReliable = false`，防止未追踪改动伪装成最新时间。
({DateTime updatedAt, bool isReliable}) _resolveTrackedLocalDocTimestamp({
  required CloudSyncState state,
  required String scopeId,
  required String docKey,
  required String currentTrackDigest,
  required bool changedAgainstPushed,
  required DateTime fallbackNowUtc,
}) {
  final compositeKey = '$scopeId:$docKey';
  if (!changedAgainstPushed) {
    final pushedTs = DateTime.tryParse(
      state.pushedDocUpdatedAt[compositeKey] ?? '',
    )?.toUtc();
    return (
      updatedAt: pushedTs ?? state.lastSyncAt ?? fallbackNowUtc,
      isReliable: pushedTs != null,
    );
  }
  final trackedDigest = state.localDocDigests[compositeKey];
  final trackedModified = DateTime.tryParse(
    state.localDocModifiedAt[compositeKey] ?? '',
  )?.toUtc();
  if (trackedDigest != null &&
      trackedDigest == currentTrackDigest &&
      trackedModified != null) {
    return (updatedAt: trackedModified, isReliable: true);
  }
  return (updatedAt: fallbackNowUtc, isReliable: false);
}

String _diffItemId(CloudSyncScope scope, String itemKey) =>
    '${scope.id}::$itemKey';

String _secretSlotTitle(
  String slotKey,
  Map<String, String> providerNamesById,
  Map<String, String> mcpNamesById, [
  Map<String, String> novelAiKeyNamesById = const {},
]) {
  if (slotKey == 'novelAiKey') {
    final name = novelAiKeyNamesById[NovelAiApiKeyProfile.defaultId];
    return name != null && name.isNotEmpty
        ? 'NovelAI API Key · $name'
        : 'NovelAI API Key';
  }
  if (slotKey.startsWith('nai:')) {
    final id = slotKey.substring(4);
    final name = novelAiKeyNamesById[id];
    return name != null && name.isNotEmpty
        ? 'NovelAI API Key · $name'
        : 'NovelAI API Key · $id';
  }
  if (slotKey == 'anySearchApiKey') return 'AnySearch API Key';
  if (slotKey == 'semanticEmbeddingApiKey') return '语义检索 Embedding Key';
  if (slotKey == 'semanticRerankApiKey') return '语义重排 Rerank Key';
  if (slotKey.startsWith('llm:')) {
    final id = slotKey.substring(4);
    final name = providerNamesById[id];
    return name != null && name.isNotEmpty ? 'LLM 密钥 · $name' : 'LLM 密钥 · $id';
  }
  if (slotKey.startsWith('mcp:')) {
    final rest = slotKey.substring(4);
    final sep = rest.indexOf(':');
    if (sep > 0) {
      final sid = rest.substring(0, sep);
      final hk = rest.substring(sep + 1);
      final name = mcpNamesById[sid] ?? sid;
      return 'MCP 认证头 · $name ($hk)';
    }
  }
  return 'API 密钥 · $slotKey';
}

/// 预览阶段捕获的通用文档项快照
class _PreparedDocItem {
  final CloudSyncDiffItem diffItem;
  final String docKey;
  final CloudSyncDocumentRecord? localDoc;
  final String? localDigest;
  final DateTime? localTombstone;
  final CloudSyncDocumentRecord? remoteDoc;

  /// 当双端修改经字段级 3-Way 合并自动消解且需要双向落盘时，持有合并后的目标载荷。
  final Map<String, dynamic>? autoMergedPayload;
  final bool autoMergedNeedsLocalApply;
  final bool autoMergedNeedsPush;

  const _PreparedDocItem({
    required this.diffItem,
    required this.docKey,
    this.localDoc,
    this.localDigest,
    this.localTombstone,
    this.remoteDoc,
    this.autoMergedPayload,
    this.autoMergedNeedsLocalApply = false,
    this.autoMergedNeedsPush = false,
  });
}

/// 预览阶段捕获的词库条单项快照
class _PreparedPromptItem {
  final CloudSyncDiffItem diffItem;
  final String entryId;
  final PromptComboEntry? localEntry;
  final RemotePromptEntryRecord? localRecord;
  final String? localDigest;
  final DateTime? localTombstone;
  final RemotePromptEntryRecord? remoteRecord;

  const _PreparedPromptItem({
    required this.diffItem,
    required this.entryId,
    this.localEntry,
    this.localRecord,
    this.localDigest,
    this.localTombstone,
    this.remoteRecord,
  });
}

/// 预览阶段捕获的 E2EE 单槽位密钥快照
class _PreparedSecretSlotItem {
  final CloudSyncDiffItem diffItem;
  final String slotKey;
  final String? localValue;
  final String? remoteValue;

  const _PreparedSecretSlotItem({
    required this.diffItem,
    required this.slotKey,
    this.localValue,
    this.remoteValue,
  });
}

/// 预览阶段捕获的账单月度桶快照
class _PreparedLedgerMonthItem {
  final CloudSyncDiffItem diffItem;
  final String month;
  final Map<String, dynamic>? localBucket;
  final Map<String, dynamic>? remoteInlineBucket;
  final CloudSyncDocumentRecord? remoteBlobDoc;
  final String? remoteDigest;
  final bool needsPushAfterMerge;

  const _PreparedLedgerMonthItem({
    required this.diffItem,
    required this.month,
    this.localBucket,
    this.remoteInlineBucket,
    this.remoteBlobDoc,
    this.remoteDigest,
    required this.needsPushAfterMerge,
  });
}

/// 词库作用域的预览快照
class _PreparedPromptLibraryScope {
  final int remoteRev;
  final int? prevCursor;
  final List<PromptComboEntry> localEntries;
  final PromptLibrarySyncState legacyState;
  final Map<String, PromptPreviewHashCacheEntry> hashCache;
  final Map<String, LocalPreviewHashInfo> localPathHashes;
  final Map<String, String> hashToLocalPath;
  final Map<String, String> prevDigests;
  final Map<String, String> currentDigests;
  final List<_PreparedPromptItem> items;
  final List<RemotePromptEntryRecord> repairPreviews;
  final Map<String, DateTime> passiveRemoteTombstones;
  final bool preserveLocalStyleParamsWhenRemoteEmpty;

  const _PreparedPromptLibraryScope({
    required this.remoteRev,
    this.prevCursor,
    required this.localEntries,
    required this.legacyState,
    required this.hashCache,
    required this.localPathHashes,
    required this.hashToLocalPath,
    required this.prevDigests,
    required this.currentDigests,
    required this.items,
    required this.repairPreviews,
    required this.passiveRemoteTombstones,
    this.preserveLocalStyleParamsWhenRemoteEmpty = false,
  });
}

/// 通用文档作用域的预览快照（待整理区 / Agent 预设包 / 会话 / 向量）
///
/// 注意：[localDocs] 仅限库内部使用，不对外暴露给 Diff 预览 UI（UI 仅消费 [CloudSyncPlan.items]）。
/// 对于 `sessions` 和 `library_vectors`，阶段一允许存入轻量延迟占位符（如 `{'_deferred': true}`、
/// 空 `blobHashes`，以及推迟至阶段二 `applySyncPlan` 才执行的 8 MiB GZIP 体积上限检查），
/// 任何读取完整 JSONL/压缩包字节的逻辑必须在阶段二按需物化。
class _PreparedDocScope {
  final CloudSyncScope scope;
  final int remoteRev;
  final int? prevCursor;
  final Map<String, CloudSyncDocumentRecord> localDocs;
  final Map<String, String> currentDigests;
  final Map<String, String> prevDigests;
  final Map<String, DateTime> baseTombstones;
  final Map<String, DateTime> passiveRemoteTombstones;
  final List<_PreparedDocItem> items;
  final Map<String, CloudPendingBlob> localBlobs;
  final Map<String, LocalPreviewHashInfo> localPathHashes;
  final Map<String, String> hashToLocalPath;
  final Map<String, PromptPreviewHashCacheEntry> hashCache;
  final List<PromptInboxItem> localInbox;
  final List<SessionInfo> localSessions;
  final Map<String, SessionInfo> sessionInfoByDocKey;
  final Map<String, SessionSyncFingerprint> sessionFingerprints;
  final Map<String, VectorModelSummary> vectorSummariesByDocKey;
  final Map<String, VectorSyncFingerprint> vectorFingerprints;
  final Map<String, SkillResourceFingerprint> skillResourceFingerprints;
  final Map<String, ({Skill skill, String relPath, String ext})>
  skillResourceSourcesByHash;

  const _PreparedDocScope({
    required this.scope,
    required this.remoteRev,
    this.prevCursor,
    required this.localDocs,
    required this.currentDigests,
    required this.prevDigests,
    required this.baseTombstones,
    required this.passiveRemoteTombstones,
    required this.items,
    this.localBlobs = const {},
    this.localPathHashes = const {},
    this.hashToLocalPath = const {},
    this.hashCache = const {},
    this.localInbox = const [],
    this.localSessions = const [],
    this.sessionInfoByDocKey = const {},
    this.sessionFingerprints = const {},
    this.vectorSummariesByDocKey = const {},
    this.vectorFingerprints = const {},
    this.skillResourceFingerprints = const {},
    this.skillResourceSourcesByHash = const {},
  });
}

/// 按需延迟加载待上传 Blob 描述符（在 `_checkMissingBlobs` 确认远端缺失前绝不读入 RAM）
class _PendingUploadBlobDescriptor {
  final String hash;
  final String ext;
  final String mimeType;
  final Future<Uint8List?> Function() loadBytes;

  const _PendingUploadBlobDescriptor({
    required this.hash,
    required this.ext,
    required this.mimeType,
    required this.loadBytes,
  });
}

/// 阶段五落盘阶段的按需 Blob 读取器（优先读取磁盘暂存下载文件，其次按需加载本地上传描述符）
class _SyncBlobReader {
  const _SyncBlobReader({
    required this.downloadedBlobPaths,
    required this.stagingRootCanonical,
    required this.pendingUploadBlobs,
  });

  final Map<String, String> downloadedBlobPaths;
  final String? stagingRootCanonical;
  final Map<String, _PendingUploadBlobDescriptor> pendingUploadBlobs;

  Future<Uint8List?> readBytes(String hash) async {
    final stagedPath = downloadedBlobPaths[hash];
    final stagingRoot = stagingRootCanonical;
    if (stagedPath != null && stagingRoot != null) {
      final confined = PathConfinement.resolveConfinedFile(stagedPath, [
        stagingRoot,
      ]);
      if (confined != null) {
        try {
          final bytes = await confined.readAsBytes();
          if (bytes.isNotEmpty) return bytes;
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'CloudSyncBlobReader',
            operation: 'readStagedDownloadBlob',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }
    final pending = pendingUploadBlobs[hash];
    if (pending != null) {
      return pending.loadBytes();
    }
    return null;
  }
}

/// 共享的本地文档快照构造器：统一计算稳定摘要、解析 `pushedDocUpdatedAt` 回退时间戳、
/// 追踪出厂默认文档键并组装 `CloudSyncDocumentRecord`，消除跨作用域重复样板代码。
class _LocalDocSnapshotBuilder {
  _LocalDocSnapshotBuilder({
    required this.scopeId,
    required this.prevDigests,
    required this.state,
    required this.nowUtc,
    this.localTrackDigests = const {},
  });

  final String scopeId;
  final Map<String, String> prevDigests;
  final CloudSyncState state;
  final DateTime nowUtc;
  final Map<String, String> localTrackDigests;

  final Map<String, CloudSyncDocumentRecord> localDocs = {};
  final Map<String, String> currentDigests = {};
  final Map<String, bool> localReliableTsByKey = {};
  final Set<String> factoryDefaultKeys = {};

  ({DateTime updatedAt, bool isReliable}) resolveTimestamp({
    required String docKey,
    required String digest,
    DateTime? fallbackWhenUnchanged,
  }) {
    final changed = prevDigests[docKey] != digest;
    final tracked = _resolveTrackedLocalDocTimestamp(
      state: state,
      scopeId: scopeId,
      docKey: docKey,
      currentTrackDigest: localTrackDigests['$scopeId:$docKey'] ?? digest,
      changedAgainstPushed: changed,
      fallbackNowUtc: nowUtc,
    );
    if (!changed &&
        fallbackWhenUnchanged != null &&
        !tracked.isReliable &&
        state.lastSyncAt == null) {
      return (updatedAt: fallbackWhenUnchanged, isReliable: false);
    }
    return tracked;
  }

  ({CloudSyncDocumentRecord record, String digest, bool isReliable}) addDoc({
    required String docKey,
    required Map<String, dynamic> payload,
    List<String> blobHashes = const [],
    bool isFactoryDefault = false,
    String? precomputedDigest,
    DateTime? fallbackWhenUnchanged,
  }) {
    final digest =
        precomputedDigest ?? CloudSyncCodecs.stableJsonDigest(payload);
    if (isFactoryDefault) {
      factoryDefaultKeys.add(docKey);
    }
    final tsInfo = resolveTimestamp(
      docKey: docKey,
      digest: digest,
      fallbackWhenUnchanged: fallbackWhenUnchanged,
    );
    localReliableTsByKey[docKey] = tsInfo.isReliable;
    final record = CloudSyncDocumentRecord(
      docKey: docKey,
      payload: payload,
      blobHashes: blobHashes,
      updatedAt: tsInfo.updatedAt,
    );
    localDocs[docKey] = record;
    currentDigests[docKey] = digest;
    return (record: record, digest: digest, isReliable: tsInfo.isReliable);
  }
}

/// 通用偏好作用域预览快照
class _PreparedPreferencesScope {
  final int remoteRev;
  final int? prevCursor;
  final Map<String, dynamic> localPayload;
  final String localDigest;
  final String? wmHash;
  final String? wmExt;
  final String? wmPath;
  final CloudSyncDocumentRecord? remoteDoc;
  final _PreparedDocItem? item;

  const _PreparedPreferencesScope({
    required this.remoteRev,
    this.prevCursor,
    required this.localPayload,
    required this.localDigest,
    this.wmHash,
    this.wmExt,
    this.wmPath,
    this.remoteDoc,
    this.item,
  });
}

/// 供应商/MCP/语义搜索 + E2EE 密钥作用域预览快照
class _PreparedProviderProfilesScope {
  final int remoteRev;
  final int? prevCursor;
  final bool migratedFromLegacySingleton;
  final Map<String, CloudSyncDocumentRecord> localDocs;
  final Map<String, String> currentDigests;
  final Map<String, String> prevDigests;
  final Map<String, DateTime> baseTombstones;
  final Map<String, DateTime> passiveRemoteTombstones;
  final List<_PreparedDocItem> profileItems;

  // E2EE 逐槽位密钥状态
  final bool e2eeEnabled;
  final bool secretsDecryptFailed;
  final CloudSyncDocumentRecord? remoteSecretsDoc;
  final Map<String, String> localSecretSlots;
  final Map<String, String> remoteSecretSlots;
  final Map<String, String> localSecretSlotOrigins;
  final Map<String, String> remoteSecretSlotOrigins;
  final List<_PreparedSecretSlotItem> secretItems;

  const _PreparedProviderProfilesScope({
    required this.remoteRev,
    this.prevCursor,
    required this.migratedFromLegacySingleton,
    required this.localDocs,
    required this.currentDigests,
    required this.prevDigests,
    required this.baseTombstones,
    required this.passiveRemoteTombstones,
    required this.profileItems,
    required this.e2eeEnabled,
    this.secretsDecryptFailed = false,
    this.remoteSecretsDoc,
    required this.localSecretSlots,
    required this.remoteSecretSlots,
    this.localSecretSlotOrigins = const {},
    this.remoteSecretSlotOrigins = const {},
    required this.secretItems,
  });
}

/// 账单账本作用域预览快照
class _PreparedUsageLedgerScope {
  final int remoteRev;
  final int? prevCursor;
  final Map<String, Map<String, dynamic>> localBuckets;
  final Map<String, String> prevDigests;
  final List<_PreparedLedgerMonthItem> items;

  const _PreparedUsageLedgerScope({
    required this.remoteRev,
    this.prevCursor,
    required this.localBuckets,
    required this.prevDigests,
    required this.items,
  });
}

/// 阶段一预览拉取生成的完整执行上下文（供阶段二 applySyncPlan 直接执行，零冗余 pull）
class _PreparedSyncContext {
  final CloudSyncConfig config;
  final PromptLibrarySyncMode mode;
  final bool isAuto;
  final CloudSyncState initialState;
  final int workerProtocolVersion;
  final DateTime preparedAtUtc;
  final int clockOffsetMs;
  final bool isLegacyV1Fallback;
  final List<String> warnings;

  final _PreparedPromptLibraryScope? promptLibrary;
  final _PreparedDocScope? promptInbox;
  final _PreparedPreferencesScope? preferences;
  final _PreparedDocScope? agentBundle;
  final Set<String> deferredSkillKeys;
  final _PreparedUsageLedgerScope? usageLedger;
  final _PreparedProviderProfilesScope? providerProfiles;
  final _PreparedDocScope? sessions;
  final _PreparedDocScope? libraryVectors;

  const _PreparedSyncContext({
    required this.config,
    required this.mode,
    required this.isAuto,
    required this.initialState,
    required this.workerProtocolVersion,
    required this.preparedAtUtc,
    this.clockOffsetMs = 0,
    this.isLegacyV1Fallback = false,
    this.warnings = const [],
    this.promptLibrary,
    this.promptInbox,
    this.preferences,
    this.agentBundle,
    this.deferredSkillKeys = const {},
    this.usageLedger,
    this.providerProfiles,
    this.sessions,
    this.libraryVectors,
  });
}

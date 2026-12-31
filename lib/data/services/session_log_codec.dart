part of 'session_log_service.dart';

typedef _LoadedSession = ({
  String path,
  String? lastEntryId,
  String? provider,
  String? modelId,
  String? thinkingLevel,
  SessionSnapshot? snapshot,
  List<SessionEntryMeta> metas,
  _SessionCheckpoints checkpoints,
});

/// Pi JSONL 会话文件解析、元信息扫描与外置图片附件编解码分部
abstract final class _SessionLogCodec {
  static String? _extractSessionIdFromFile(File file) =>
      SessionAttachmentGc.extractSessionIdFromFile(
        file,
        logScope: 'SessionLogCodec',
      );

  /// 同步读取、后台加载和启动续接共用同一套选叶规则。
  /// 仅当前会话允许用尚未落盘的叶子覆盖文件检查点，空串表示显式空路径。
  static _LoadedSession _loadSessionFile(
    File file, {
    String? preferredLeafEntryId,
  }) {
    final parsed = _parseSessionLines(file);
    final raw = SessionLogStore.readContextStateSync(file);
    final stored = raw[kSessionLeafEntryIdKey];
    final preferred =
        preferredLeafEntryId ?? (stored is String ? stored : null);
    final metas = parsed?.metas ?? const <SessionEntryMeta>[];
    final byId = <String, _ParsedSessionEntry>{
      if (parsed != null)
        for (final e in parsed.entries)
          if (e.meta.id.isNotEmpty) e.meta.id: e,
    };
    final leafId = preferred == ''
        ? null
        : byId.containsKey(preferred)
        ? preferred
        : byId.keys.lastOrNull;
    final path = _activePathEntries(byId, leafId, parsed?.entries ?? const []);
    final messages = <AgentMessage>[];
    final sessionUsage = <String, TokenUsage>{};
    final sessionTitle = parsed == null ? null : _resolveSessionTitle(parsed);
    String? provider;
    String? modelId;
    String? thinkingLevel;

    for (final e in path) {
      switch (e.meta.type) {
        case 'message':
          final msg = _parseMessageEntry(e.json, baseDirPath: file.parent.path);
          if (msg == null) continue;
          messages.add(msg);
          if (msg.role == AgentRole.assistant &&
              msg.providerModelKey != null &&
              (msg.usage?.total ?? 0) > 0) {
            final key = msg.providerModelKey!;
            sessionUsage[key] = (sessionUsage[key] ?? const TokenUsage()).add(
              msg.usage!,
            );
          }
        case 'model_change':
          provider = e.json['provider'] as String?;
          modelId = e.json['modelId'] as String?;
        case 'thinking_level_change':
          thinkingLevel = e.json['thinkingLevel'] as String?;
      }
    }

    return (
      path: file.path,
      lastEntryId: leafId,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
      snapshot: messages.isEmpty && sessionTitle == null
          ? null
          : SessionSnapshot(
              sessionId: parsed?.sessionId ?? _extractSessionIdFromFile(file),
              sessionTitle: sessionTitle,
              messages: messages,
              provider: provider,
              modelId: modelId,
              thinkingLevel: thinkingLevel,
              sessionUsage: sessionUsage,
              lastEntryId: leafId,
            ),
      metas: metas,
      checkpoints: _SessionCheckpoints.read(raw, [
        for (final e in path) e.meta,
      ], leaf: leafId ?? ''),
    );
  }

  /// 从叶子沿 parentId 回溯到根，得到活跃路径（按对话顺序）。
  ///
  /// 旧版线性文件或被外部工具改写导致父链断裂时，退化为「文件顺序到叶子为止」的线性前缀，
  /// 保证历史会话永远可读。
  static List<_ParsedSessionEntry> _activePathEntries(
    Map<String, _ParsedSessionEntry> byId,
    String? leafId,
    List<_ParsedSessionEntry> entries,
  ) {
    if (leafId == null) return const [];
    final reversed = <_ParsedSessionEntry>[];
    final seen = <String>{};
    String? cursor = leafId;
    var broken = false;
    final firstEntry = entries.firstWhere(
      (e) => e.meta.id.isNotEmpty,
      orElse: () => entries.first,
    );
    while (cursor != null && seen.add(cursor)) {
      final entry = byId[cursor];
      if (entry == null) {
        // 旧版文件把首条目挂在 session 头 id 下（头不是树节点），视为根而非断链
        final isRoot =
            reversed.isNotEmpty &&
            identical(reversed.last, firstEntry) &&
            reversed.last.meta.parentId == cursor;
        if (!isRoot) broken = true;
        break;
      }
      reversed.add(entry);
      cursor = entry.meta.parentId;
    }
    if (!broken) {
      return reversed.reversed.toList(growable: false);
    }

    // 父链断裂：退化为线性前缀（从文件开头到叶子所在位置）
    final leafSeq = byId[leafId]?.meta.seq;
    if (leafSeq == null) return reversed.reversed.toList(growable: false);
    return entries.where((e) => e.meta.seq <= leafSeq).toList(growable: false);
  }

  static _SessionLines? _parseSessionLines(File file) {
    List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } catch (_) {
      return null;
    }
    final entries = <_ParsedSessionEntry>[];
    final metas = <SessionEntryMeta>[];
    String? sessionId;
    String? sessionTitle;
    String? previousId;
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      Map<String, dynamic> json;
      try {
        json = jsonDecode(trimmed) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      final type = json['type'] as String? ?? '';
      if (i == 0 && type == 'session') {
        sessionId = json['id'] as String?;
        sessionTitle = json['title'] as String?;
        continue;
      }
      // 旧线性日志缺省 parentId 表示续接上一行，显式 null 才是独立根。
      // 只在解析副本中补齐稳定 ID，续写和分叉均可引用，原文件保持不变。
      if (type != 'session_info' || json['id'] != null) {
        if (json['id'] == null || json['id'] == '') {
          json['id'] = 'legacy_${entries.length}';
        }
        if (!json.containsKey('parentId')) {
          json['parentId'] = previousId;
        } else if (json['parentId'] == sessionId) {
          json['parentId'] = null;
        }
        previousId = json['id'] as String;
      }
      final meta = _entryMetaOf(json, type, seq: entries.length);
      entries.add(_ParsedSessionEntry(json: json, meta: meta));
      metas.add(meta);
    }
    return (
      entries: entries,
      metas: metas,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
    );
  }

  /// 会话标题是文件级元数据而非分支状态：无论落在哪条分支 (含旧版无 id 的 session_info)
  /// 均按文件顺序取最后一次改名
  static String? _resolveSessionTitle(_SessionLines parsed) {
    var title = parsed.sessionTitle;
    for (final e in parsed.entries) {
      if (e.meta.type == 'session_info') {
        title = e.json['title'] as String? ?? title;
      }
    }
    return title;
  }

  /// 从一条 JSONL 条目提取树形元信息（无 id 的旧条目如早期 session_info 以空 id 标记，不参与树链）
  static SessionEntryMeta _entryMetaOf(
    Map<String, dynamic> json,
    String type, {
    required int seq,
  }) {
    final msg = json['message'];
    final msgMap = msg is Map<String, dynamic> ? msg : null;
    final rawTimestamp = json['timestamp'];
    return SessionEntryMeta(
      id: json['id'] as String? ?? '',
      parentId: json['parentId'] as String?,
      type: type,
      role: msgMap?['role'] as String?,
      messageId: type == 'message'
          ? (msgMap?['harnessMessageId'] as String? ?? 'restored_${json['id']}')
          : null,
      timestamp: rawTimestamp is String
          ? DateTime.tryParse(rawTimestamp)
          : null,
      preview: msgMap == null
          ? ''
          : _previewOf(_joinContentText(msgMap['content'])),
      seq: seq,
    );
  }

  static String _previewOf(String text) {
    final clean = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    const max = 60;
    return clean.length > max ? '${clean.substring(0, max)}…' : clean;
  }

  /// 从 [sourcePath] 会话中复制根到 [leafEntryId] 的活跃路径条目，写入一个全新的会话文件
  /// （Pi `/fork` 语义：新文件头携带 `parentSession` 指向来源会话）。
  static ({String sessionId, _LoadedSession? loaded})? _forkSessionTask(
    ({
      String directory,
      String sourcePath,
      String leafEntryId,
      String? title,
      bool activate,
    })
    task,
  ) {
    final source = File(task.sourcePath);
    final parsed = _parseSessionLines(source);
    if (parsed == null) return null;
    final byId = <String, _ParsedSessionEntry>{
      for (final e in parsed.entries)
        if (e.meta.id.isNotEmpty) e.meta.id: e,
    };
    final leafEntryId = task.leafEntryId;
    if (!byId.containsKey(leafEntryId)) return null;
    final path = _activePathEntries(byId, leafEntryId, parsed.entries);

    final baseDir = Directory(task.directory);
    final now = DateTime.now().toUtc();
    final sessionId = SessionLogStore.uuidV4();
    final fileName =
        '${SessionTransferHelper.formatFileTimestamp(now)}_$sessionId.jsonl';
    final target = File(p.join(baseDir.path, fileName));
    final trimmedTitle = task.title?.trim();
    final header = <String, dynamic>{
      'type': 'session',
      'version': SessionLogService._sessionVersion,
      'id': sessionId,
      'timestamp': now.toIso8601String(),
      'cwd': Directory.current.path,
      'parentSession': source.path,
      if (trimmedTitle != null && trimmedTitle.isNotEmpty)
        'title': trimmedTitle,
    };

    final buffer = StringBuffer()..writeln(jsonEncode(header));
    for (final e in path) {
      buffer.writeln(jsonEncode(e.json));
    }
    final checkpoints = _SessionCheckpoints.read(
      SessionLogStore.readContextStateSync(source),
      [for (final e in path) e.meta],
      leaf: leafEntryId,
      fork: true,
    );
    AtomicFileWriter.writeStringSync(target, buffer.toString());
    AtomicFileWriter.writeStringSync(
      File('${target.path}.context.json'),
      checkpoints.encode(leafEntryId),
    );
    return (
      sessionId: sessionId,
      loaded: task.activate ? _loadSessionFile(target) : null,
    );
  }

  static Map<String, SessionInfo?> _readSessionInfos(List<String> paths) => {
    for (final path in paths) path: _parseSessionInfoFromFile(File(path)),
  };

  static SessionInfo? _parseSessionInfoFromFile(File file) {
    try {
      final lines = file.readAsLinesSync();
      if (lines.isEmpty) return null;

      final headerLine = lines.first.trim();
      final header = jsonDecode(headerLine) as Map<String, dynamic>;
      final id =
          (header['id'] as String?) ??
          _extractSessionIdFromFile(file) ??
          'unknown';
      var title = header['title'] as String?;
      final createdAt =
          DateTime.tryParse(header['timestamp'] as String? ?? '')?.toLocal() ??
          file.lastModifiedSync();
      var lastModified = file.lastModifiedSync();

      int messageCount = 0;
      int totalTokens = 0;
      String preview = '';
      String? firstUserPrompt;
      String? provider;
      String? modelId;

      for (var i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        Map<String, dynamic> entry;
        try {
          entry = jsonDecode(line) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }

        final entryTsStr = entry['timestamp'] as String?;
        if (entryTsStr != null) {
          final entryTs = DateTime.tryParse(entryTsStr)?.toLocal();
          if (entryTs != null && entryTs.isAfter(lastModified)) {
            lastModified = entryTs;
          }
        }

        final type = entry['type'] as String?;
        if (type == 'session_info') {
          title = entry['title'] as String? ?? title;
        } else if (type == 'model_change') {
          provider = entry['provider'] as String? ?? provider;
          modelId = entry['modelId'] as String? ?? modelId;
        } else if (type == 'message') {
          messageCount++;
          final msg = entry['message'] as Map<String, dynamic>?;
          if (msg != null) {
            final role = msg['role'] as String?;
            final content = _joinContentText(msg['content']);
            if (role == 'user') {
              firstUserPrompt ??= content;
              preview = content;
            } else if (role == 'assistant') {
              provider ??= msg['provider'] as String?;
              modelId ??= msg['modelId'] as String?;
              if (content.isNotEmpty) {
                preview = content;
              }
              final usage = msg['usage'] as Map<String, dynamic>?;
              if (usage != null) {
                totalTokens += readJsonInt(usage, 'totalTokens');
              }
            }
          }
        }
      }

      if (title == null || title.trim().isEmpty) {
        if (firstUserPrompt != null && firstUserPrompt.trim().isNotEmpty) {
          final clean = firstUserPrompt.trim().replaceAll('\n', ' ');
          title = clean.length > 25 ? '${clean.substring(0, 25)}...' : clean;
        } else {
          title = messageCount == 0
              ? '新会话'
              : '会话 ${id.substring(0, min(8, id.length))}';
        }
      }

      if (preview.isEmpty) {
        preview = messageCount == 0 ? '空会话' : title;
      }

      return SessionInfo(
        id: id,
        filePath: file.path,
        title: title,
        createdAt: createdAt,
        lastModified: lastModified,
        messageCount: messageCount,
        preview: preview,
        provider: provider,
        modelId: modelId,
        totalTokens: totalTokens,
      );
    } catch (_) {
      return null;
    }
  }

  static String? _saveAttachmentSync(
    String baseDirPath,
    String b64,
    String mimeType,
  ) {
    try {
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      return _saveAttachmentBytesSync(baseDirPath, bytes, mimeType);
    } catch (_) {
      return null;
    }
  }

  static String? _saveAttachmentBytesSync(
    String baseDirPath,
    List<int> bytes,
    String mimeType,
  ) {
    try {
      if (bytes.isEmpty) return null;
      final hash = sha256.convert(bytes).toString();
      final ext = imageExtensionFromMimeType(mimeType);
      final fileName = '$hash.$ext';
      final file = File(
        p.join(baseDirPath, SessionLogService.kAttachmentsDirName, fileName),
      );
      if (!file.existsSync()) {
        AtomicFileWriter.writeBytesSync(file, bytes);
      }
      return fileName;
    } catch (_) {
      return null;
    }
  }

  /// 后台 isolate 批量落盘外置图片附件（base64Decode + sha256 + 原子写盘均在后台线程执行）
  static List<({String? attachment, String? fallbackData})>
  _saveAttachmentsBatch(
    ({
      String baseDirPath,
      List<({String? base64, String? filePath, String mimeType})> items,
    })
    task,
  ) {
    final results = <({String? attachment, String? fallbackData})>[];
    final attDirPath = p.join(
      task.baseDirPath,
      SessionLogService.kAttachmentsDirName,
    );
    for (final item in task.items) {
      final b64 = item.base64;
      if (b64 != null && b64.isNotEmpty) {
        final refName = _saveAttachmentSync(
          task.baseDirPath,
          b64,
          item.mimeType,
        );
        results.add((
          attachment: refName,
          fallbackData: refName == null ? b64 : null,
        ));
        continue;
      }
      final filePath = item.filePath;
      if (filePath != null && filePath.isNotEmpty) {
        try {
          final file = File(filePath);
          // 若文件本身就在当前会话的 attachments/ 目录下且存在，直接复用文件名
          if (p.equals(p.dirname(filePath), attDirPath) && file.existsSync()) {
            results.add((attachment: p.basename(filePath), fallbackData: null));
            continue;
          }
          if (file.existsSync()) {
            final bytes = file.readAsBytesSync();
            if (bytes.length >=
                SessionLogService.kExternalAttachmentThresholdBytes) {
              final refName = _saveAttachmentBytesSync(
                task.baseDirPath,
                bytes,
                item.mimeType,
              );
              results.add((
                attachment: refName,
                fallbackData: refName == null ? base64Encode(bytes) : null,
              ));
            } else {
              results.add((
                attachment: null,
                fallbackData: bytes.isEmpty ? '' : base64Encode(bytes),
              ));
            }
            continue;
          }
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'SessionLogCodec',
            operation: 'readAttachmentBytes',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      results.add(const (attachment: null, fallbackData: ''));
    }
    return results;
  }

  static String? _resolveAttachmentPath(
    String? attachmentName,
    String? baseDirPath,
  ) => SessionAttachmentGc.resolveAttachmentPath(attachmentName, baseDirPath);

  static _LoadedSession? _readSessionTask(
    ({String directory, String? sessionId, bool fallbackToLatest, String? leaf})
    task,
  ) {
    final id = task.sessionId;
    File? file;
    if (id != null && id.isNotEmpty) {
      file = SessionLogService._findSessionInDirectory(task.directory, id);
    }
    if (task.fallbackToLatest) {
      file ??= SessionLogService._latestSessionInDirectory(task.directory);
    }
    return file == null
        ? null
        : _loadSessionFile(file, preferredLeafEntryId: task.leaf);
  }

  static void _renameSessionFile(({String path, String title}) task) {
    final file = File(task.path);
    if (!file.existsSync()) return;
    final infoEntry = <String, dynamic>{
      'type': 'session_info',
      'title': task.title,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      file.writeAsStringSync(
        '${jsonEncode(infoEntry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogService',
        operation: 'renameSessionFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static AgentMessage? _parseMessageEntry(
    Map<String, dynamic> entry, {
    String? baseDirPath,
  }) {
    final msg = entry['message'] as Map<String, dynamic>?;
    if (msg == null) return null;

    final entryId = entry['id'] as String?;
    final fallbackId =
        msg['harnessMessageId'] as String? ??
        'restored_${entryId ?? SessionLogService._hexId(8)}';
    final epochMs = readJsonNullableInt(msg, 'timestamp');
    final createdAt = epochMs != null
        ? DateTime.fromMillisecondsSinceEpoch(epochMs)
        : DateTime.tryParse(entry['timestamp'] as String? ?? '');

    switch (msg['role'] as String?) {
      case 'user':
        // 用户消息: text 块拼接正文，image 块还原图片附件，file 块还原文本/代码附件
        var userText = '';
        final restoredImages = <AgentMessageImage>[];
        final restoredFiles = <AgentMessageFile>[];
        final parts = msg['content'];
        if (parts is List) {
          for (final part in parts) {
            if (part is! Map<String, dynamic>) continue;
            switch (part['type'] as String?) {
              case 'text':
                userText += part['text'] as String? ?? '';
              case 'image':
                final attPath = _resolveAttachmentPath(
                  part['attachment'] as String?,
                  baseDirPath,
                );
                if (attPath != null) {
                  restoredImages.add(
                    AgentMessageImage(
                      base64: '',
                      mimeType: part['mimeType'] as String? ?? 'image/png',
                      filePath: attPath,
                      fileName: part['fileName'] as String?,
                      caption: part['caption'] as String?,
                      mediaKind: part['mediaKind'] as String?,
                      sourceFilePath: part['sourceFilePath'] as String?,
                    ),
                  );
                } else {
                  final restored = AgentMessageImage.fromJson(part);
                  if (restored.hasImage) {
                    restoredImages.add(restored);
                  }
                }
              case 'file':
                final restored = AgentMessageFile.fromJson(part);
                if (restored.name.isNotEmpty || restored.content.isNotEmpty) {
                  restoredFiles.add(restored);
                }
            }
          }
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.user,
          content: msg['content'] is String
              ? msg['content'] as String
              : userText,
          images: restoredImages,
          files: restoredFiles,
          llmContext: msg['llmContext'] as String?,
          createdAt: createdAt,
        );

      case 'assistant':
        var thoughts = '';
        String? thoughtSignature;
        var content = '';
        TokenUsage? usage;
        final toolCalls = <ToolCall>[];
        final reasoningRecords = <ReasoningRecord>[];
        final parts = msg['content'];
        if (parts is List) {
          for (final part in parts) {
            if (part is! Map<String, dynamic>) continue;
            switch (part['type'] as String?) {
              case 'thinking':
                thoughts += part['thinking'] as String? ?? '';
                final sig = part['signature'] as String?;
                if (sig != null && sig.isNotEmpty) {
                  thoughtSignature = sig;
                }
              case 'text':
                content += part['text'] as String? ?? '';
              case 'reasoning':
                final record = ReasoningRecord.fromSessionJson(part);
                if (!record.isEmpty) reasoningRecords.add(record);
              case 'toolCall':
                final args = part['arguments'];
                final tcSig = part['thoughtSignature'] as String?;
                if (thoughtSignature == null &&
                    tcSig != null &&
                    tcSig.isNotEmpty) {
                  thoughtSignature = tcSig;
                }
                toolCalls.add(
                  ToolCall(
                    id: part['id'] as String? ?? SessionLogService._hexId(8),
                    name: part['name'] as String? ?? '',
                    arguments: args is Map<String, dynamic>
                        ? args
                        : <String, dynamic>{},
                    thoughtSignature: tcSig,
                  ),
                );
            }
          }
        }
        if (msg['usage'] != null) {
          usage = msg['api'] == 'openai-chat'
              ? TokenUsage.fromLegacyAppJson(msg['usage'])
              : TokenUsage.fromJson(msg['usage']);
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.assistant,
          replyNumber: msg['replyNumber'] as int?,
          content: content,
          thoughts: thoughts,
          thoughtSignature: thoughtSignature,
          reasoningRecords: reasoningRecords,
          toolCalls: toolCalls.isNotEmpty ? toolCalls : null,
          usage: usage,
          provider: msg['provider'] as String?,
          model: msg['model'] as String?,
          createdAt: createdAt,
        );

      case 'toolResult':
        // 正文 text 块 + 可选单图或多图 image 内容块 (优先外置文件路径懒加载，兼容旧版内联 base64)
        String? toolImageBase64;
        String? toolImageFilePath;
        var toolImageMimeType = 'image/png';
        final extraToolImages = <AgentMessageImage>[];
        final toolContent = msg['content'];
        if (toolContent is List) {
          for (final part in toolContent) {
            if (part is Map<String, dynamic> && part['type'] == 'image') {
              final attPath = _resolveAttachmentPath(
                part['attachment'] as String?,
                baseDirPath,
              );
              final mime = part['mimeType'] as String? ?? 'image/png';
              final fileName = part['fileName'] as String?;
              final caption = part['caption'] as String?;
              final mediaKind = part['mediaKind'] as String?;
              final sourceFilePath = part['sourceFilePath'] as String?;
              final imgDisplayInChat = part['displayInChat'] as bool?;
              final imgSendImageToLlm = part['sendImageToLlm'] as bool?;
              final hasMeta =
                  (fileName != null && fileName.isNotEmpty) ||
                  (caption != null && caption.isNotEmpty) ||
                  (mediaKind != null && mediaKind.isNotEmpty) ||
                  (sourceFilePath != null && sourceFilePath.isNotEmpty) ||
                  imgDisplayInChat != null ||
                  imgSendImageToLlm != null;
              final hasPrimaryAlready =
                  toolImageFilePath != null ||
                  (toolImageBase64 != null && toolImageBase64.isNotEmpty);

              if (attPath != null) {
                if (!hasPrimaryAlready && !hasMeta) {
                  toolImageFilePath = attPath;
                  toolImageBase64 = null;
                  toolImageMimeType = mime;
                } else {
                  extraToolImages.add(
                    AgentMessageImage(
                      base64: '',
                      mimeType: mime,
                      filePath: attPath,
                      fileName: fileName,
                      caption: caption,
                      mediaKind: mediaKind,
                      sourceFilePath: sourceFilePath,
                      displayInChat: imgDisplayInChat,
                      sendImageToLlm: imgSendImageToLlm,
                    ),
                  );
                }
              } else {
                final rawData = part['data'] as String?;
                if (rawData != null &&
                    rawData.isNotEmpty &&
                    !rawData.startsWith('cloud_omitted_image://') &&
                    !rawData.startsWith('cloud_blob://') &&
                    !rawData.startsWith('cloud_blob_raw://')) {
                  if (!hasPrimaryAlready && !hasMeta) {
                    toolImageBase64 = rawData;
                    toolImageMimeType = mime;
                  } else {
                    extraToolImages.add(
                      AgentMessageImage(
                        base64: rawData,
                        mimeType: mime,
                        fileName: fileName,
                        caption: caption,
                        mediaKind: mediaKind,
                        sourceFilePath: sourceFilePath,
                        displayInChat: imgDisplayInChat,
                        sendImageToLlm: imgSendImageToLlm,
                      ),
                    );
                  }
                }
              }
            }
          }
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.tool,
          content: _joinContentText(msg['content']),
          toolCallId: msg['toolCallId'] as String?,
          toolName: msg['toolName'] as String?,
          isError: msg['isError'] as bool? ?? false,
          imageBase64: toolImageBase64,
          imageFilePath: toolImageFilePath,
          imageMimeType: toolImageMimeType,
          displayInChat: msg['displayInChat'] == true,
          sendImageToLlm: msg['sendImageToLlm'] != false,
          images: extraToolImages,
          createdAt: createdAt,
        );

      case 'system':
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.system,
          content: _joinContentText(msg['content']),
          createdAt: createdAt,
        );

      default:
        return null;
    }
  }

  static String _joinContentText(Object? content) {
    if (content is String) return content;
    if (content is List<Object?>) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is Map<String, dynamic> && part['type'] == 'text') {
          buffer.write(part['text'] as String? ?? '');
        }
      }
      return buffer.toString();
    }
    return '';
  }
}

/// 解析期临时持有的会话条目：原始 JSON + 树形元信息
class _ParsedSessionEntry {
  final Map<String, dynamic> json;
  final SessionEntryMeta meta;

  const _ParsedSessionEntry({required this.json, required this.meta});
}

/// `_parseSessionLines` 的解析结果
typedef _SessionLines = ({
  List<_ParsedSessionEntry> entries,
  List<SessionEntryMeta> metas,
  String? sessionId,
  String? sessionTitle,
});

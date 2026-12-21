part of 'session_log_service.dart';

/// Pi JSONL 会话文件解析、元信息扫描与外置图片附件编解码分部
abstract final class _SessionLogCodec {
  static String? _extractSessionIdFromFile(File file) {
    final base = p.basenameWithoutExtension(file.path);
    if (base.contains('_')) {
      return base.substring(base.indexOf('_') + 1);
    }
    try {
      final line = file.readAsLinesSync().firstOrNull;
      if (line != null) {
        final header = jsonDecode(line) as Map<String, dynamic>;
        return header['id'] as String?;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogCodec',
        operation: 'extractSessionIdFromFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  static ({
    String path,
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
  })?
  _resumeLatestFile(String directory) {
    final file = SessionLogService._latestSessionInDirectory(directory);
    if (file == null) return null;
    final tail = _tailMetaOfFile(file);
    return (
      path: file.path,
      lastEntryId: tail.lastEntryId,
      provider: tail.provider,
      modelId: tail.modelId,
      thinkingLevel: tail.thinkingLevel,
    );
  }

  static ({
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
  })
  _tailMetaOfFile(File file) {
    String? lastEntryId;
    String? provider;
    String? modelId;
    String? thinkingLevel;
    try {
      final lines = file.readAsLinesSync();
      for (final line in lines.reversed) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final entry = jsonDecode(trimmed) as Map<String, dynamic>;
          lastEntryId ??= entry['id'] as String?;
          final type = entry['type'] as String?;
          if (type == 'model_change' && provider == null && modelId == null) {
            provider = entry['provider'] as String?;
            modelId = entry['modelId'] as String?;
          } else if (type == 'thinking_level_change' && thinkingLevel == null) {
            thinkingLevel = entry['thinkingLevel'] as String?;
          }
          if (lastEntryId != null &&
              provider != null &&
              thinkingLevel != null) {
            break;
          }
        } catch (_) {
          continue;
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogCodec',
        operation: 'readTailMetaOfFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return (
      lastEntryId: lastEntryId,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
    );
  }

  static SessionSnapshot? _loadSnapshotFromFile(File file) {
    final messages = <AgentMessage>[];
    final sessionUsage = <String, TokenUsage>{};
    String? sessionId = _extractSessionIdFromFile(file);
    String? sessionTitle;
    String? provider;
    String? modelId;
    String? thinkingLevel;
    String? lastEntryId;

    List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } catch (_) {
      return null;
    }

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      Map<String, dynamic> entry;
      try {
        entry = jsonDecode(trimmed) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      final type = entry['type'] as String?;
      if (i == 0 && type == 'session') {
        sessionId = entry['id'] as String? ?? sessionId;
        sessionTitle = entry['title'] as String?;
        continue;
      }

      lastEntryId = entry['id'] as String? ?? lastEntryId;
      switch (type) {
        case 'message':
          final msg = _parseMessageEntry(entry, baseDirPath: file.parent.path);
          if (msg != null) {
            messages.add(msg);
            if (msg.role == AgentRole.assistant &&
                msg.providerModelKey != null &&
                (msg.usage?.total ?? 0) > 0) {
              final key = msg.providerModelKey!;
              sessionUsage[key] = (sessionUsage[key] ?? const TokenUsage()).add(
                msg.usage!,
              );
            }
          }
        case 'model_change':
          provider = entry['provider'] as String?;
          modelId = entry['modelId'] as String?;
        case 'thinking_level_change':
          thinkingLevel = entry['thinkingLevel'] as String?;
        case 'session_info':
          sessionTitle = entry['title'] as String? ?? sessionTitle;
      }
    }

    if (messages.isEmpty && sessionTitle == null) return null;
    return SessionSnapshot(
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      messages: messages,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
      sessionUsage: sessionUsage,
      lastEntryId: lastEntryId,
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
                totalTokens += (usage['totalTokens'] as num?)?.toInt() ?? 0;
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
      final ext = switch (mimeType.toLowerCase()) {
        'image/jpeg' => 'jpg',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'png',
      };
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

  static final RegExp _attachmentRefPattern = RegExp(
    r'"attachment"\s*:\s*"([^"\\/]+)"',
  );

  /// 扫描会话目录中所有现存 `.jsonl` 引用的附件名，删除 `attachments/` 下的孤儿文件。
  /// 若任意 `.jsonl` 读取失败则保守放弃本次清理，防止误删仍在使用的附件。
  static int _pruneOrphanedAttachmentsInDir(String baseDirPath) {
    final attDir = Directory(
      p.join(baseDirPath, SessionLogService.kAttachmentsDirName),
    );
    if (!attDir.existsSync()) return 0;

    final attachmentFiles = <File>[];
    try {
      for (final entity in attDir.listSync(followLinks: false)) {
        if (entity is File && !entity.path.endsWith('.tmp')) {
          attachmentFiles.add(entity);
        }
      }
    } catch (_) {
      return 0;
    }
    if (attachmentFiles.isEmpty) return 0;

    final referenced = <String>{};
    try {
      final dir = Directory(baseDirPath);
      if (!dir.existsSync()) return 0;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
        final content = entity.readAsStringSync();
        if (!content.contains('"attachment"')) continue;
        for (final match in _attachmentRefPattern.allMatches(content)) {
          final name = match.group(1);
          if (name != null && name.isNotEmpty) {
            referenced.add(name);
          }
        }
      }
    } catch (_) {
      return 0;
    }

    var removed = 0;
    for (final file in attachmentFiles) {
      final name = p.basename(file.path);
      if (referenced.contains(name)) continue;
      try {
        file.deleteSync();
        removed++;
      } catch (_) {}
    }
    return removed;
  }

  static String? _resolveAttachmentPath(
    String? attachmentName,
    String? baseDirPath,
  ) {
    if (attachmentName == null ||
        attachmentName.isEmpty ||
        baseDirPath == null ||
        baseDirPath.isEmpty) {
      return null;
    }
    // 严格防止路径穿越，只允许单段文件名
    if (p.basename(attachmentName) != attachmentName) return null;
    final fullPath = p.join(
      baseDirPath,
      SessionLogService.kAttachmentsDirName,
      attachmentName,
    );
    return File(fullPath).existsSync() ? fullPath : null;
  }

  /// 云同步导出时处理外置 attachment 引用：
  /// - [includeImages] 为 false 时直接替换为 `cloud_omitted_image://<mime>`，不读附件磁盘字节；
  /// - [externalAttachmentsOut] 非空时直接对原始文件字节求 SHA-256 并替换为
  ///   `cloud_blob_raw://<hash>/<mime>`，消除 Base64 编解码往返；
  /// - 其余情况保持兼容展开为标准 data Base64。
  static String _inlineExternalAttachmentsForExport(
    String jsonl,
    String baseDirPath, {
    bool includeImages = true,
    List<SessionExternalAttachmentMeta>? externalAttachmentsOut,
    String omittedImagePrefix = 'cloud_omitted_image://',
    String rawBlobPrefix = 'cloud_blob_raw://',
  }) {
    if (!jsonl.contains('"attachment"')) return jsonl;
    final lines = jsonl.split('\n');
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.contains('"attachment"')) continue;
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('{')) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) continue;
        final msg = decoded['message'];
        if (msg is! Map<String, dynamic>) continue;
        final content = msg['content'];
        if (content is! List) continue;
        var lineChanged = false;
        for (final part in content) {
          if (part is! Map<String, dynamic>) continue;
          if (part['type'] != 'image') continue;
          final att = part['attachment'] as String?;
          final path = _resolveAttachmentPath(att, baseDirPath);
          if (path == null) continue;
          final mime = (part['mimeType'] as String?)?.trim();
          final effectiveMime = (mime != null && mime.isNotEmpty)
              ? mime
              : 'image/png';
          if (!includeImages) {
            part.remove('attachment');
            part['data'] = '$omittedImagePrefix$effectiveMime';
            lineChanged = true;
            continue;
          }
          final bytes = File(path).readAsBytesSync();
          assert(() {
            SessionLogService.debugAttachmentReadCount++;
            return true;
          }());
          if (bytes.isEmpty) continue;
          part.remove('attachment');
          if (externalAttachmentsOut != null) {
            final hash = sha256.convert(bytes).toString();
            final ext = switch (effectiveMime.toLowerCase()) {
              'image/jpeg' => 'jpg',
              'image/webp' => 'webp',
              'image/gif' => 'gif',
              _ => 'png',
            };
            externalAttachmentsOut.add((
              hash: hash,
              sizeBytes: bytes.length,
              filePath: path,
              ext: ext,
              mimeType: effectiveMime,
            ));
            part['data'] = '$rawBlobPrefix$hash/$effectiveMime';
          } else {
            part['data'] = base64Encode(bytes);
          }
          lineChanged = true;
        }
        if (lineChanged) {
          lines[i] = jsonEncode(decoded);
          changed = true;
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionLogCodec',
          operation: 'inlineExternalAttachmentsForExport',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return changed ? lines.join('\n') : jsonl;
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
    final epochMs = (msg['timestamp'] as num?)?.toInt();
    final createdAt = epochMs != null
        ? DateTime.fromMillisecondsSinceEpoch(epochMs)
        : DateTime.tryParse(entry['timestamp'] as String? ?? '');

    switch (msg['role'] as String?) {
      case 'user':
        // 用户消息: text 块拼接正文，image 块还原图片附件
        var userText = '';
        final restoredImages = <AgentMessageImage>[];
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
                    ),
                  );
                } else {
                  final restored = AgentMessageImage.fromJson(part);
                  if (restored.hasImage) {
                    restoredImages.add(restored);
                  }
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
        // 正文 text 块 + 可选 image 内容块 (优先外置文件路径懒加载，兼容旧版内联 base64)
        String? toolImageBase64;
        String? toolImageFilePath;
        var toolImageMimeType = 'image/png';
        final toolContent = msg['content'];
        if (toolContent is List) {
          for (final part in toolContent) {
            if (part is Map<String, dynamic> && part['type'] == 'image') {
              final attPath = _resolveAttachmentPath(
                part['attachment'] as String?,
                baseDirPath,
              );
              if (attPath != null) {
                toolImageFilePath = attPath;
                toolImageBase64 = null;
                toolImageMimeType = part['mimeType'] as String? ?? 'image/png';
              } else {
                final rawData = part['data'] as String?;
                if (rawData != null &&
                    rawData.isNotEmpty &&
                    !rawData.startsWith('cloud_omitted_image://') &&
                    !rawData.startsWith('cloud_blob://') &&
                    !rawData.startsWith('cloud_blob_raw://')) {
                  toolImageBase64 = rawData;
                  toolImageMimeType =
                      part['mimeType'] as String? ?? 'image/png';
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

  static String _joinContentText(dynamic content) {
    if (content is String) return content;
    if (content is List) {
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

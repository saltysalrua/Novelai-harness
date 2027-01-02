import 'dart:convert';

import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 上下文导出文件格式。
enum ContextExportFormat {
  markdown('md'),
  json('json');

  final String extension;
  const ContextExportFormat(this.extension);

  static ContextExportFormat? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      null || '' || 'md' || 'markdown' => ContextExportFormat.markdown,
      'json' => ContextExportFormat.json,
      _ => null,
    };
  }
}

/// 按用户发言切分的单轮对话切片（用于 UI 勾选和按轮次截取上下文）。
class ContextTurnSlice {
  final int turnIndex;
  final AgentMessage? userMessage;
  final List<AgentMessage> messages;
  final List<int> replyNumbers;
  final int chatImageCount;
  final String userPreview;
  final String assistantPreview;
  final DateTime createdAt;

  const ContextTurnSlice({
    required this.turnIndex,
    required this.userMessage,
    required this.messages,
    required this.replyNumbers,
    required this.chatImageCount,
    required this.userPreview,
    required this.assistantPreview,
    required this.createdAt,
  });
}

/// 将选定上下文段导出为文件的请求载体（Core 层纯数据契约）。
class ContextExportRequest {
  final List<AgentMessage> messages;
  final ContextExportFormat format;
  final String? relativePath;
  final bool includeThoughts;
  final bool includeToolCalls;
  final String? title;

  const ContextExportRequest({
    required this.messages,
    this.format = ContextExportFormat.markdown,
    this.relativePath,
    this.includeThoughts = false,
    this.includeToolCalls = true,
    this.title,
  });
}

/// 上下文导出落盘结果。
class ContextExportResult {
  final String relativePath;
  final int messageCount;
  final int byteLength;

  const ContextExportResult({
    required this.relativePath,
    required this.messageCount,
    required this.byteLength,
  });
}

/// 将上下文与聊天区/画板图片打包为 ZIP 的请求载体（Core 层纯数据契约）。
class AssetBundleRequest {
  final List<AgentMessage> messages;
  final String? relativePath;
  final bool includeContext;
  final bool includeThoughts;
  final bool includeToolCalls;
  final bool includeChatImages;
  final bool includeCanvasImages;
  final int? canvasLimit;
  final List<String>? canvasImageIds;
  final String? title;

  const AssetBundleRequest({
    required this.messages,
    this.relativePath,
    this.includeContext = true,
    this.includeThoughts = false,
    this.includeToolCalls = true,
    this.includeChatImages = true,
    this.includeCanvasImages = true,
    this.canvasLimit,
    this.canvasImageIds,
    this.title,
  });
}

/// 资产打包结果。
class AssetBundleResult {
  final String relativePath;
  final int messageCount;
  final int chatImageCount;
  final int canvasImageCount;
  final int byteLength;
  final List<String> entryPaths;

  const AssetBundleResult({
    required this.relativePath,
    required this.messageCount,
    required this.chatImageCount,
    required this.canvasImageCount,
    required this.byteLength,
    required this.entryPaths,
  });
}

typedef ContextExportCallback = Future<ContextExportResult> Function(
  ContextExportRequest request,
);

typedef AssetBundleCallback = Future<AssetBundleResult> Function(
  AssetBundleRequest request,
);

/// 单条聊天区可见媒体引用（用户上传附件或 `send_chat_image` 等直出到聊天区的图片）。
class ChatImageEntry {
  final AgentMessage message;
  final AgentMessageImage image;
  final int imageIndex;
  final bool isUserAttachment;

  const ChatImageEntry({
    required this.message,
    required this.image,
    required this.imageIndex,
    required this.isUserAttachment,
  });
}

/// 会话上下文切片、聊天区媒体提取与 Markdown/JSON 格式化纯逻辑。
abstract final class ContextExportFormatter {
  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  /// 将会话消息列表按“每条 user 消息开启新一轮”切分为 1-based 轮次切片。
  static List<ContextTurnSlice> groupTurns(List<AgentMessage> messages) {
    final nonSystem = messages
        .where((m) => m.role != AgentRole.system)
        .toList(growable: false);
    if (nonSystem.isEmpty) return const [];

    final groups = <List<AgentMessage>>[];
    List<AgentMessage>? current;
    for (final msg in nonSystem) {
      if (msg.role == AgentRole.user || current == null) {
        current = <AgentMessage>[msg];
        groups.add(current);
      } else {
        current.add(msg);
      }
    }

    final slices = <ContextTurnSlice>[];
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      final userMessage = group.first.role == AgentRole.user
          ? group.first
          : null;
      final replyNumbers = <int>[
        for (final m in group)
          if (m.role == AgentRole.assistant && m.replyNumber != null)
            m.replyNumber!,
      ];
      final chatImageCount = collectChatImages(group).length;
      final userPreview = userMessage == null
          ? ''
          : _collapsePreview(userMessage.content, maxChars: 96);

      var assistantPreview = '';
      for (var j = group.length - 1; j >= 0; j--) {
        final msg = group[j];
        if (msg.role == AgentRole.assistant) {
          final stripped = ReplyMarker.strip(msg.content).trim();
          if (stripped.isNotEmpty) {
            assistantPreview = _collapsePreview(stripped, maxChars: 96);
            break;
          }
        }
      }

      slices.add(
        ContextTurnSlice(
          turnIndex: i + 1,
          userMessage: userMessage,
          messages: List<AgentMessage>.unmodifiable(group),
          replyNumbers: List<int>.unmodifiable(replyNumbers),
          chatImageCount: chatImageCount,
          userPreview: userPreview,
          assistantPreview: assistantPreview,
          createdAt: group.first.createdAt,
        ),
      );
    }
    return List<ContextTurnSlice>.unmodifiable(slices);
  }

  /// 按轮次索引集合、轮次区间、最近 N 轮或回复编号列表筛选需要导出的消息。
  static List<AgentMessage> selectMessages(
    List<AgentMessage> allMessages, {
    Set<int>? turnIndices,
    int? fromTurn,
    int? toTurn,
    int? lastTurns,
    List<int>? replyIds,
  }) {
    final nonSystem = allMessages
        .where((m) => m.role != AgentRole.system)
        .toList(growable: false);
    if (nonSystem.isEmpty) return const [];

    if (replyIds != null && replyIds.isNotEmpty) {
      final targetReplies = replyIds.toSet();
      final selectedIndices = <int>{};
      final pairedCallIds = <String>{};

      for (var i = 0; i < nonSystem.length; i++) {
        final msg = nonSystem[i];
        if (msg.role == AgentRole.assistant &&
            msg.replyNumber != null &&
            targetReplies.contains(msg.replyNumber)) {
          selectedIndices.add(i);
          for (final call in msg.toolCalls ?? const <ToolCall>[]) {
            pairedCallIds.add(call.id);
          }
          // 向前附带最近一条用户提问，确保导出上下文语义完整。
          for (var j = i - 1; j >= 0; j--) {
            if (nonSystem[j].role == AgentRole.user) {
              selectedIndices.add(j);
              break;
            }
          }
        }
      }

      if (pairedCallIds.isNotEmpty) {
        for (var i = 0; i < nonSystem.length; i++) {
          final msg = nonSystem[i];
          if (msg.role == AgentRole.tool &&
              msg.toolCallId != null &&
              pairedCallIds.contains(msg.toolCallId)) {
            selectedIndices.add(i);
          }
        }
      }

      final ordered = selectedIndices.toList()..sort();
      return List<AgentMessage>.unmodifiable([
        for (final idx in ordered) nonSystem[idx],
      ]);
    }

    final turns = groupTurns(nonSystem);
    if (turns.isEmpty) return const [];

    final Iterable<ContextTurnSlice> selectedTurns;
    if (turnIndices != null) {
      selectedTurns = turns.where((t) => turnIndices.contains(t.turnIndex));
    } else if (lastTurns != null) {
      final count = lastTurns.clamp(0, turns.length);
      selectedTurns = turns.skip(turns.length - count);
    } else if (fromTurn != null || toTurn != null) {
      final start = (fromTurn ?? 1).clamp(1, turns.length);
      final end = (toTurn ?? turns.length).clamp(1, turns.length);
      if (start > end) return const [];
      selectedTurns = turns.where(
        (t) => t.turnIndex >= start && t.turnIndex <= end,
      );
    } else {
      selectedTurns = turns;
    }

    return List<AgentMessage>.unmodifiable([
      for (final turn in selectedTurns) ...turn.messages,
    ]);
  }

  /// 提取消息序列中所有聊天区可见图片（用户附件 + 工具直出到聊天区的媒体）。
  static List<ChatImageEntry> collectChatImages(List<AgentMessage> messages) {
    final entries = <ChatImageEntry>[];
    for (final msg in messages) {
      if (msg.role == AgentRole.user) {
        var idx = 0;
        for (final img in msg.images) {
          if (!img.hasImage) continue;
          entries.add(
            ChatImageEntry(
              message: msg,
              image: img,
              imageIndex: idx++,
              isUserAttachment: true,
            ),
          );
        }
      } else if (msg.role == AgentRole.tool) {
        final displayImages = msg.chatDisplayImages;
        for (var idx = 0; idx < displayImages.length; idx++) {
          entries.add(
            ChatImageEntry(
              message: msg,
              image: displayImages[idx],
              imageIndex: idx,
              isUserAttachment: false,
            ),
          );
        }
      }
    }
    return List<ChatImageEntry>.unmodifiable(entries);
  }

  /// 过滤出实际会写入导出文档的消息列表（供 Markdown/JSON 格式化与统计共用）。
  static List<AgentMessage> filterExportableMessages(
    List<AgentMessage> messages, {
    required bool includeToolCalls,
  }) => List<AgentMessage>.unmodifiable([
    for (final msg in messages)
      if (msg.role != AgentRole.system &&
          (msg.role != AgentRole.tool ||
              includeToolCalls ||
              msg.hasChatDisplayImages))
        msg,
  ]);

  /// 将选定消息格式化为可读 Markdown 文档。
  ///
  /// [messageImagePaths] 按 `message.id -> {imageIndex: relativePath}` 精确映射
  /// 对应聊天区图片的相对路径，在 ZIP 打包时自动内联为 `![label](images/...)` 链接，
  /// 单张图片加载失败跳过时不会导致同条消息后续图片索引错位。
  static String formatMarkdown(
    List<AgentMessage> messages, {
    bool includeThoughts = false,
    bool includeToolCalls = true,
    Map<String, Map<int, String>>? messageImagePaths,
    String? title,
    DateTime? exportedAt,
  }) {
    final exportable = filterExportableMessages(
      messages,
      includeToolCalls: includeToolCalls,
    );
    final buffer = StringBuffer();
    final heading = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : 'Session Context Export';
    final timestamp = (exportedAt ?? DateTime.now()).toIso8601String();

    buffer.writeln('# $heading');
    buffer.writeln();
    buffer.writeln('- Exported At: `$timestamp`');
    buffer.writeln('- Messages: `${exportable.length}`');
    buffer.writeln();

    var turnCounter = 0;
    for (final msg in exportable) {
      switch (msg.role) {
        case AgentRole.user:
          turnCounter++;
          buffer.writeln('---');
          buffer.writeln();
          buffer.writeln('## Turn $turnCounter · User');
          buffer.writeln();
          final body = msg.content.trim();
          if (body.isNotEmpty) {
            buffer.writeln(body);
            buffer.writeln();
          }
          if (msg.files.isNotEmpty) {
            buffer.writeln('Attachments:');
            for (final file in msg.files) {
              buffer.writeln('- `${file.name}`');
            }
            buffer.writeln();
          }
          _writeImageLinks(
            buffer,
            msg,
            msg.images.where((i) => i.hasImage).toList(growable: false),
            messageImagePaths?[msg.id],
          );

        case AgentRole.assistant:
          final replySuffix = msg.replyNumber != null
              ? ' (#${msg.replyNumber})'
              : '';
          final modelSuffix = (msg.model != null && msg.model!.isNotEmpty)
              ? ' · `${msg.model}`'
              : '';
          buffer.writeln('### Assistant$replySuffix$modelSuffix');
          buffer.writeln();
          if (includeThoughts && msg.thoughts.trim().isNotEmpty) {
            buffer.writeln('<details>');
            buffer.writeln('<summary>Thoughts</summary>');
            buffer.writeln();
            buffer.writeln(msg.thoughts.trim());
            buffer.writeln();
            buffer.writeln('</details>');
            buffer.writeln();
          }
          final body = ReplyMarker.strip(msg.content).trim();
          if (body.isNotEmpty) {
            buffer.writeln(body);
            buffer.writeln();
          }
          if (includeToolCalls &&
              msg.toolCalls != null &&
              msg.toolCalls!.isNotEmpty) {
            for (final call in msg.toolCalls!) {
              final argsJson = _prettyJson.convert(call.arguments);
              final fence = _markdownFenceFor(argsJson);
              buffer.writeln('#### Tool Call · `${call.name}`');
              buffer.writeln();
              buffer.writeln('${fence}json');
              buffer.writeln(argsJson);
              buffer.writeln(fence);
              buffer.writeln();
            }
          }

        case AgentRole.tool:
          final displayImages = msg.chatDisplayImages;
          final linkedPaths = messageImagePaths?[msg.id];
          if (includeToolCalls) {
            final toolLabel = msg.toolName ?? 'tool';
            final status = msg.isError ? ' (error)' : '';
            buffer.writeln('#### Tool Result · `$toolLabel`$status');
            buffer.writeln();
            final body = msg.content.trim();
            if (body.isNotEmpty) {
              final fence = _markdownFenceFor(body);
              buffer.writeln('${fence}text');
              buffer.writeln(body);
              buffer.writeln(fence);
              buffer.writeln();
            }
          }
          if (displayImages.isNotEmpty) {
            _writeImageLinks(buffer, msg, displayImages, linkedPaths);
          }

        case AgentRole.system:
          break;
      }
    }

    return '${buffer.toString().trimRight()}\n';
  }

  /// 构建结构化 JSON 文档。
  static Map<String, dynamic> buildJsonDocument(
    List<AgentMessage> messages, {
    bool includeThoughts = false,
    bool includeToolCalls = true,
    Map<String, Map<int, String>>? messageImagePaths,
    String? title,
    DateTime? exportedAt,
  }) {
    final exportable = filterExportableMessages(
      messages,
      includeToolCalls: includeToolCalls,
    );
    final serialized = <Map<String, dynamic>>[];
    for (final msg in exportable) {
      final images = msg.role == AgentRole.user
          ? msg.images.where((i) => i.hasImage).toList(growable: false)
          : msg.chatDisplayImages;
      final paths = messageImagePaths?[msg.id];
      final includeToolDetails = msg.role != AgentRole.tool || includeToolCalls;

      final entry = <String, dynamic>{
        'id': msg.id,
        'role': msg.role.name,
        if (msg.replyNumber != null) 'replyNumber': msg.replyNumber,
        if (msg.model != null && msg.model!.isNotEmpty) 'model': msg.model,
        'createdAt': msg.createdAt.toIso8601String(),
        'content': !includeToolDetails
            ? ''
            : (msg.role == AgentRole.assistant
                  ? ReplyMarker.strip(msg.content)
                  : msg.content),
        if (includeThoughts && msg.thoughts.trim().isNotEmpty)
          'thoughts': msg.thoughts,
        if (includeToolCalls &&
            msg.toolCalls != null &&
            msg.toolCalls!.isNotEmpty)
          'toolCalls': [
            for (final call in msg.toolCalls!)
              {'id': call.id, 'name': call.name, 'arguments': call.arguments},
          ],
        if (msg.role == AgentRole.tool &&
            includeToolCalls &&
            msg.toolName != null)
          'toolName': msg.toolName,
        if (msg.role == AgentRole.tool && includeToolCalls && msg.isError)
          'isError': true,
        if (images.isNotEmpty)
          'images': [
            for (var i = 0; i < images.length; i++)
              {
                'mimeType': images[i].mimeType,
                if (images[i].fileName != null &&
                    images[i].fileName!.isNotEmpty)
                  'fileName': images[i].fileName,
                if (images[i].caption != null && images[i].caption!.isNotEmpty)
                  'caption': images[i].caption,
                'bundlePath': ?paths?[i],
              },
          ],
      };
      serialized.add(entry);
    }

    return {
      'version': 1,
      'title': (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : 'Session Context Export',
      'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
      'messageCount': serialized.length,
      'messages': serialized,
    };
  }

  /// 将选定消息序列化为格式化 JSON 文本。
  static String formatJson(
    List<AgentMessage> messages, {
    bool includeThoughts = false,
    bool includeToolCalls = true,
    Map<String, Map<int, String>>? messageImagePaths,
    String? title,
    DateTime? exportedAt,
  }) =>
      '${_prettyJson.convert(buildJsonDocument(messages, includeThoughts: includeThoughts, includeToolCalls: includeToolCalls, messageImagePaths: messageImagePaths, title: title, exportedAt: exportedAt))}\n';

  static void _writeImageLinks(
    StringBuffer buffer,
    AgentMessage msg,
    List<AgentMessageImage> images,
    Map<int, String>? relativePaths,
  ) {
    if (images.isEmpty) return;
    for (var i = 0; i < images.length; i++) {
      final img = images[i];
      final label = (img.caption != null && img.caption!.trim().isNotEmpty)
          ? img.caption!.trim()
          : (img.fileName != null && img.fileName!.trim().isNotEmpty)
          ? img.fileName!.trim()
          : (msg.role == AgentRole.user
                ? 'user_image_${i + 1}'
                : 'chat_image_${i + 1}');
      final relPath = relativePaths?[i];
      if (relPath != null && relPath.isNotEmpty) {
        final safeLabel = label.replaceAll('[', '(').replaceAll(']', ')');
        buffer.writeln('![$safeLabel]($relPath)');
      } else {
        buffer.writeln('- [Image] $label (`${img.mimeType}`)');
      }
    }
    buffer.writeln();
  }

  /// 计算不会与 [content] 内部连续反引号冲突的安全 Markdown 代码围栏。
  static String _markdownFenceFor(String content) {
    var maxRun = 0;
    var currentRun = 0;
    for (var i = 0; i < content.length; i++) {
      if (content.codeUnitAt(i) == 0x60) {
        currentRun++;
        if (currentRun > maxRun) maxRun = currentRun;
      } else {
        currentRun = 0;
      }
    }
    final length = maxRun >= 3 ? maxRun + 1 : 3;
    return '`' * length;
  }

  static String _collapsePreview(String text, {required int maxChars}) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= maxChars) return normalized;
    return '${normalized.substring(0, maxChars)}…';
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/local_image_path_guard.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/prompt_library_search.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';

part 'prompt_library/prompt_library_crud_tools.dart';
part 'prompt_library/prompt_library_preview_tools.dart';
part 'prompt_library/prompt_library_unified_tool.dart';

/// 词库条目列表读取器
typedef PromptLibraryEntriesGetter = List<PromptComboEntry> Function();

/// 词库混合语义+重排检索回调（可选，未注入时自动退回本地词法检索）
typedef PromptLibraryHybridSearcher =
    Future<PromptLibraryHybridSearchResult> Function(
      String query, {
      String category,
      String series,
    });

/// 待整理区条目列表读取器
typedef PromptLibraryInboxGetter = List<PromptInboxItem> Function();

/// 待整理区批量删除回调 (返回实际删除条数)
typedef PromptLibraryInboxDelete = Future<int> Function(Iterable<String> ids);

/// 当前模型视觉能力检查器
typedef PromptLibraryVisionChecker = bool Function();

/// 词库条目新增回调
typedef PromptLibraryAddEntry =
    Future<PromptComboEntry> Function(PromptComboEntry entry);

/// 词库条目更新回调
typedef PromptLibraryUpdateEntry =
    Future<void> Function(PromptComboEntry entry);

/// 词库条目删除回调
typedef PromptLibraryDeleteEntry = Future<void> Function(String id);

/// 画板历史图片列表获取器 (从新到旧，索引 0 为最新)
typedef PromptLibraryHistoryGetter = List<NaiGeneratedImage> Function();

/// 历史大图字节加载器 (内存缺失时按需从磁盘缓存回载)
typedef PromptLibraryImageBytesLoader =
    Future<Uint8List?> Function(NaiGeneratedImage image);

/// 预览图字节落盘器 (写入托管预览目录并返回持久化路径)
typedef PromptLibraryPreviewBytesSaver =
    Future<String?> Function(Uint8List bytes);

/// 外部图片路径复制器 (拷入托管预览目录并返回新路径)
typedef PromptLibraryPreviewPathCopier =
    Future<String?> Function(String sourcePath);

/// 将当前工作台精准参考落盘为词库托管条目
typedef PromptLibraryWorkspacePreciseSnapshot =
    Future<List<PromptLibraryPreciseRef>> Function();

/// 将当前工作台 Vibe Transfer 落盘为词库托管条目
typedef PromptLibraryWorkspaceVibeSnapshot =
    Future<List<PromptLibraryVibeRef>> Function();

/// 选择性应用词库条目回调（提示词 + 精准参考 + Vibe）
typedef PromptLibraryApplyEntryCallback =
    Future<
      ({bool appliedPrompt, int appliedPreciseCount, int appliedVibeCount})
    >
    Function(
      PromptComboEntry entry, {
      bool applyPrompt,
      bool replacePrompt,
      bool asCharacter,
      bool asStyle,
      bool applyPreciseReferences,
      bool applyVibeReferences,
      bool replaceReferences,
      Set<String>? selectedPreciseRefIds,
      Set<String>? selectedVibeRefIds,
    });

/// 格式化单条词库条目为可读文本
String formatPromptComboEntry(
  PromptComboEntry entry, {
  List<PromptComboEntry>? allEntries,
}) {
  final linkedSummary = <String>[];
  if (allEntries != null && allEntries.isNotEmpty) {
    final byId = <String, PromptComboEntry>{
      for (final e in allEntries)
        if (e.id.isNotEmpty) e.id: e,
    };
    final seen = <String>{entry.id};
    for (final id in entry.linkedEntryIds) {
      final found = byId[id];
      if (found != null && seen.add(found.id)) {
        linkedSummary.add('[${found.id}] ${found.title} (${found.category})');
      }
    }
  } else if (entry.linkedEntryIds.isNotEmpty) {
    linkedSummary.addAll(entry.linkedEntryIds);
  }

  final seriesSiblings = <String>[];
  if (entry.hasSeries && allEntries != null && allEntries.isNotEmpty) {
    final sKey = entry.series.trim().toLowerCase();
    for (final other in allEntries) {
      if (other.id == entry.id) continue;
      if (other.series.trim().toLowerCase() == sKey) {
        seriesSiblings.add('[${other.id}] ${other.title} (${other.category})');
      }
    }
  }

  final lines = <String>[
    '• [${entry.id}] ${entry.title} (${entry.category})'
        '${entry.hasSeries ? ' [系列: ${entry.series.trim()}]' : ''}'
        '${entry.isFavorite ? ' [收藏]' : ''}${entry.isBuiltin ? ' [内置]' : ''}',
    if (entry.isStyle && entry.prefixPrompt.trim().isNotEmpty)
      '  前置词: ${entry.prefixPrompt}',
    if (entry.isStyle && entry.suffixPrompt.trim().isNotEmpty)
      '  后置词: ${entry.suffixPrompt}',
    if (!entry.isStyle && entry.prompt.trim().isNotEmpty)
      '  提示词: ${entry.prompt}',
    if (entry.isStyle && entry.prompt.trim().isNotEmpty)
      '  提示词: ${entry.prompt}',
    if (entry.supportsNegative && entry.negativePrompt.isNotEmpty)
      '  负面提示词: ${entry.negativePrompt}',
    if (entry.characterPrompts.isNotEmpty) ...[
      '  多角色提示词 (${entry.characterPrompts.length} 个):',
      for (var i = 0; i < entry.characterPrompts.length; i++) ...[
        '    - 角色 ${i + 1}'
            '${entry.characterPrompts[i].name.trim().isNotEmpty ? ' (${entry.characterPrompts[i].name.trim()})' : ''}: '
            '${entry.characterPrompts[i].prompt.trim()}',
        if (entry.characterPrompts[i].negativePrompt.trim().isNotEmpty)
          '      负面词: ${entry.characterPrompts[i].negativePrompt.trim()}',
      ],
    ],
    if (seriesSiblings.isNotEmpty) '  同系列其他条目: ${seriesSiblings.join('、')}',
    if (linkedSummary.isNotEmpty) '  关联条目: ${linkedSummary.join('、')}',
    if (entry.previewImagePath != null) '  预览图: 已设置',
    if (entry.preciseReferences.isNotEmpty)
      '  精准参考 (${entry.preciseReferences.length} 张): '
          '${entry.preciseReferences.map((r) => '[${r.id}] ${r.type.id}(strength:${r.strength.toStringAsFixed(2)})').join(', ')}',
    if (entry.vibeReferences.isNotEmpty)
      '  Vibe Transfer (${entry.vibeReferences.length} 条): '
          '${entry.vibeReferences.map((v) => '[${v.id}] ${v.displayName}(strength:${v.strength.toStringAsFixed(2)}${v.encodingsByModel.isNotEmpty ? ', 已编码' : ''})').join(', ')}',
    if (entry.tags.isNotEmpty) '  标签: ${entry.tags.join(', ')}',
  ];
  return lines.join('\n');
}

/// 格式化单条待整理区条目为可读文本
String formatPromptInboxItem(PromptInboxItem item) {
  final ts = item.createdAt
      .toLocal()
      .toIso8601String()
      .replaceAll('T', ' ')
      .split('.')
      .first;
  final lines = <String>[
    '• [${item.id}] 保存时间: $ts${item.hasImage ? ' [有图片]' : ' [无图片]'}',
    if (item.prompt.trim().isNotEmpty) '  主提示词: ${item.prompt.trim()}',
    if (item.negativePrompt.trim().isNotEmpty)
      '  主负面提示词: ${item.negativePrompt.trim()}',
    if (item.characterPrompts.isNotEmpty) ...[
      '  角色提示词 (${item.characterPrompts.length} 个):',
      for (var i = 0; i < item.characterPrompts.length; i++) ...[
        '    - 角色 ${i + 1}'
            '${item.characterPrompts[i].name.trim().isNotEmpty ? ' (${item.characterPrompts[i].name.trim()})' : ''}: '
            '${item.characterPrompts[i].prompt.trim()}',
        if (item.characterPrompts[i].negativePrompt.trim().isNotEmpty)
          '      负面词: ${item.characterPrompts[i].negativePrompt.trim()}',
      ],
    ],
    if (item.note != null && item.note!.trim().isNotEmpty)
      '  备注: ${item.note!.trim()}',
  ];
  return lines.join('\n');
}

/// 预览图最大长边 (超过则等比压缩，控制词库画廊的磁盘与内存占用)
const int kPromptPreviewMaxDimension = 1024;

/// 将图片字节等比压缩到最长边不超过 [maxDimension] 的 PNG。
///
/// 解码失败或尺寸本就不超限时原样返回原始字节。
Future<Uint8List> downscalePreviewBytes(
  Uint8List bytes, {
  int maxDimension = kPromptPreviewMaxDimension,
}) async {
  if (bytes.isEmpty || maxDimension <= 0) return bytes;

  final header = parseImageHeaderDimensions(bytes);
  if (header != null && math.max(header.width, header.height) <= maxDimension) {
    return bytes;
  }

  ui.Codec? codec;
  ui.Image? source;
  ui.Picture? picture;
  ui.Image? rendered;
  try {
    int? nativeLongSide;
    // instantiateImageCodecWithSize 内部接管并释放 ImmutableBuffer，不可重复 dispose。
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final longest = math.max(width, height);
        nativeLongSide = longest;
        if (longest <= maxDimension) {
          return ui.TargetImageSize(width: width, height: height);
        }
        final scale = maxDimension / longest;
        return ui.TargetImageSize(
          width: (width * scale).round().clamp(1, maxDimension),
          height: (height * scale).round().clamp(1, maxDimension),
        );
      },
    );
    if (nativeLongSide != null && nativeLongSide! <= maxDimension) {
      return bytes;
    }

    final frame = await codec.getNextFrame();
    source = frame.image;

    final decodedLongSide = math.max(source.width, source.height);
    if (decodedLongSide <= maxDimension) {
      final data = await source.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes == 0) return bytes;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }

    final scale = maxDimension / decodedLongSide;
    final outW = math.max(1, (source.width * scale).round());
    final outH = math.max(1, (source.height * scale).round());

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );
    canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    picture = recorder.endRecording();
    rendered = await picture.toImage(outW, outH);
    final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || data.lengthInBytes == 0) return bytes;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return bytes;
  } finally {
    rendered?.dispose();
    picture?.dispose();
    source?.dispose();
    codec?.dispose();
  }
}

/// 解析 tags 参数 (字符串数组或逗号分隔字符串)
List<String> _parseTags(dynamic raw) {
  if (raw is List) {
    return raw
        .map((e) => e.toString().trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }
  if (raw is String && raw.trim().isNotEmpty) {
    return raw
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }
  return const [];
}

/// 解析多角色提示词数组 ([{name, prompt, negative_prompt}])
List<PromptInboxCharacter> _parseCharacterPrompts(dynamic raw) {
  if (raw is! List) return const [];
  final out = <PromptInboxCharacter>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final map = item.cast<String, dynamic>();
    final prompt = (map['prompt'] as String?)?.trim() ?? '';
    if (prompt.isEmpty) continue;
    final name = (map['name'] as String?)?.trim() ?? '';
    final neg =
        ((map['negative_prompt'] as String?) ??
                (map['negativePrompt'] as String?))
            ?.trim() ??
        '';
    out.add(
      PromptInboxCharacter(name: name, prompt: prompt, negativePrompt: neg),
    );
  }
  return out;
}

/// 解析关联条目 ID 列表（同时支持直接传 linked_entry_ids 与按标题查找 linked_entry_titles）
List<String> _resolveLinkedIds({
  dynamic rawIds,
  dynamic rawTitles,
  required List<PromptComboEntry> existingEntries,
  Map<String, String> batchIdByTitle = const {},
  String? excludeId,
}) {
  final result = <String>[];
  final seen = <String>{
    if (excludeId != null && excludeId.isNotEmpty) excludeId,
  };

  if (rawIds is List) {
    for (final item in rawIds) {
      final id = item.toString().trim();
      if (id.isNotEmpty && seen.add(id)) {
        result.add(id);
      }
    }
  }
  if (rawTitles is List) {
    final existingByTitle = <String, String>{
      for (final e in existingEntries) e.title.trim().toLowerCase(): e.id,
    };
    for (final item in rawTitles) {
      final key = item.toString().trim().toLowerCase();
      if (key.isEmpty) continue;
      final resolved = batchIdByTitle[key] ?? existingByTitle[key];
      if (resolved != null && resolved.isNotEmpty && seen.add(resolved)) {
        result.add(resolved);
      }
    }
  }
  return result;
}

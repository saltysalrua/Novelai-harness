/// 纯 Dart 图像类 Agent 工具共享辅助模块（零 Flutter 依赖）。
///
/// 集中管理：
/// 1. 历史图片索引参数收敛与越界校验（支持调用方自定义错误提示）；
/// 2. 图像编辑/修复工具的目标底图解析（本地路径守卫 + 显式缺失策略 + 历史回退）。
library;

import 'package:novelai_harness/core/harness/tools/local_image_path_guard.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';

/// 历史图片索引解析结果（成功时携带索引与图片，失败时携带错误 [ToolResult]）。
class HistoryImageSelection {
  final int? index;
  final NaiGeneratedImage? image;
  final ToolResult? error;

  const HistoryImageSelection._({this.index, this.image, this.error});

  factory HistoryImageSelection.ok({
    required int index,
    required NaiGeneratedImage image,
  }) => HistoryImageSelection._(index: index, image: image);

  factory HistoryImageSelection.error(ToolResult error) =>
      HistoryImageSelection._(error: error);
}

/// 将工具参数中的原始索引收敛为整数（支持 int / num / 数字字符串，其余回退 [defaultIndex]）。
int coerceToolHistoryIndex(Object? rawIndex, {int defaultIndex = 0}) {
  return switch (rawIndex) {
    final int value => value,
    final num value => value.toInt(),
    final String value => int.tryParse(value) ?? defaultIndex,
    _ => defaultIndex,
  };
}

/// 校验历史列表与索引边界，返回目标历史图片或携带调用方文案的错误 [ToolResult]。
HistoryImageSelection resolveHistoryImageSelection({
  required String toolCallId,
  required List<NaiGeneratedImage> history,
  required Object? rawIndex,
  required String emptyHistoryMessage,
  required String Function(int index, int historyLength) outOfRangeMessage,
  int defaultIndex = 0,
}) {
  if (history.isEmpty) {
    return HistoryImageSelection.error(
      ToolResult(
        toolCallId: toolCallId,
        content: emptyHistoryMessage,
        isError: true,
      ),
    );
  }

  final index = coerceToolHistoryIndex(rawIndex, defaultIndex: defaultIndex);
  if (index < 0 || index >= history.length) {
    return HistoryImageSelection.error(
      ToolResult(
        toolCallId: toolCallId,
        content: outOfRangeMessage(index, history.length),
        isError: true,
      ),
    );
  }

  return HistoryImageSelection.ok(index: index, image: history[index]);
}

/// 图像工具目标底图解析结果。
class ToolTargetImageResult {
  final NaiGeneratedImage? image;
  final ToolResult? error;

  const ToolTargetImageResult._({this.image, this.error});

  factory ToolTargetImageResult.ok(NaiGeneratedImage image) =>
      ToolTargetImageResult._(image: image);

  factory ToolTargetImageResult.error(ToolResult error) =>
      ToolTargetImageResult._(error: error);
}

/// 解析图像工具的目标底图：
/// - 若指定了非空 `image_path`，经 [LocalImagePathGuard.loadValidatedImage] 校验并加载；
///   加载失败时，[failOnMissingPath] 为 true 则直接返回错误，为 false 则回退至历史图片；
/// - 未指定路径或允许回退时，按 `image_index`（默认 0，钳制到合法范围）从 [history] 取图；
/// - 仍无可用底图时返回 [missingTargetMessage]。
Future<ToolTargetImageResult> resolveToolTargetImage({
  required String toolCallId,
  required Map<String, dynamic> args,
  required Iterable<String> allowedRoots,
  required List<NaiGeneratedImage> history,
  required String missingTargetMessage,
  bool failOnMissingPath = true,
}) async {
  NaiGeneratedImage? targetImage;
  final imagePath = args['image_path'] as String?;
  if (imagePath != null && imagePath.trim().isNotEmpty) {
    final loaded = await LocalImagePathGuard.loadValidatedImage(
      rawPath: imagePath,
      allowedRoots: allowedRoots,
    );
    if (!loaded.isValid) {
      if (failOnMissingPath) {
        return ToolTargetImageResult.error(
          ToolResult(
            toolCallId: toolCallId,
            content: loaded.errorMessage!,
            isError: true,
          ),
        );
      }
    } else {
      targetImage = NaiGeneratedImage(
        id: 'file_${DateTime.now().millisecondsSinceEpoch}',
        bytes: loaded.bytes!,
        localFilePath: loaded.canonicalPath!,
        params: NaiGenerationParams(
          prompt: '',
          width: loaded.width!,
          height: loaded.height!,
        ),
        createdAt: DateTime.now(),
        seed: 0,
        isOpusFree: false,
      );
    }
  }

  if (targetImage == null) {
    final imageIndex = (args['image_index'] as num?)?.toInt() ?? 0;
    if (history.isNotEmpty) {
      final validIndex = imageIndex.clamp(0, history.length - 1);
      targetImage = history[validIndex];
    }
  }

  if (targetImage == null) {
    return ToolTargetImageResult.error(
      ToolResult(
        toolCallId: toolCallId,
        content: missingTargetMessage,
        isError: true,
      ),
    );
  }

  return ToolTargetImageResult.ok(targetImage);
}

import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../../data/models/novelai_models.dart';
import '../../../../data/services/image_metadata_service.dart';
import '../../../../data/services/media_store_service.dart';
import '../../../../data/services/prompt_image_probe.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/context_menu.dart';
import '../view_models/studio_view_model.dart';
import 'clipboard_image_action_dialog.dart';
import 'image_lightbox.dart';
import 'metadata_reader_dialog.dart';
import 'palette_inspector_dialog.dart';

/// 画板图片的安全纵横比 (宽高非法时回退 1:1)
double imageAspectRatioOf(NaiGenerationParams params) =>
    (params.width > 0 && params.height > 0)
    ? params.width / params.height
    : 1.0;

/// 画板统一的 1 秒轻提示
void showCanvasSnackBar(
  BuildContext context,
  String message, {
  AppToastTone tone = AppToastTone.info,
}) {
  showAppToast(
    context,
    message: message,
    tone: tone,
    duration: kCanvasSnackBarDuration,
  );
}

/// 复制文本到剪贴板并弹 1 秒轻提示
void copyTextWithSnackBar(BuildContext context, String text, String message) {
  Clipboard.setData(ClipboardData(text: text));
  showCanvasSnackBar(context, message, tone: AppToastTone.success);
}

const Duration kCanvasSnackBarDuration = Duration(seconds: 1);

/// 复制图像位图到系统剪贴板 (根据全局设置决定是否去元数据/加水印，raw=true 时强制复制纯净原图)
Future<void> copyImageToClipboard(
  BuildContext context,
  StudioViewModel viewModel,
  NaiGeneratedImage image, {
  bool raw = false,
}) async {
  var success = false;
  final mediaStore = MediaStoreService.instance;
  try {
    final bytes = await viewModel.canvas.getExportImageBytes(image, raw: raw);
    if (mediaStore.isSupported) {
      // 安卓：Pasteboard 插件不支持安卓写入，系统剪贴板只认 content URI；
      // 走原生通道写缓存文件 + FileProvider URI，完整 PNG 字节含元数据。
      await mediaStore.copyImageToClipboard(bytes);
      success = true;
    } else if (raw || (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux)) {
      // 原图复制走临时文件路径保留完整 PNG Chunks 元数据；
      // Linux 端 pasteboard 插件未实现 writeImage，同样回退到 writeFiles。
      final tempDir = await getTemporaryDirectory();
      unawaited(_pruneOldClipboardRawFiles(tempDir));
      final tag = raw ? 'raw' : 'img';
      final tempFile = File(
        p.join(
          tempDir.path,
          'nai_clipboard_${tag}_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await tempFile.writeAsBytes(bytes);
      await Pasteboard.writeFiles([tempFile.path]);
    } else {
      await Pasteboard.writeImage(bytes);
    }
    success = true;
  } catch (_) {
    success = false;
  }
  if (!context.mounted) return;
  final l10n = context.l10n;
  final label = raw ? l10n.canvasCopiedRawImage : l10n.canvasCopiedImage;
  showCanvasSnackBar(
    context,
    success ? label : l10n.canvasCopyImageFailed,
    tone: success ? AppToastTone.success : AppToastTone.error,
  );
}

Future<void> _pruneOldClipboardRawFiles(Directory tempDir) async {
  try {
    final files = <({File file, DateTime modified})>[];
    await for (final entity in tempDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if ((!name.startsWith('nai_clipboard_raw_') &&
              !name.startsWith('nai_clipboard_img_')) ||
          !name.endsWith('.png')) {
        continue;
      }
      try {
        final stat = await entity.stat();
        files.add((file: entity, modified: stat.modified));
      } catch (_) {}
    }
    if (files.length <= 2) return;
    files.sort((a, b) => b.modified.compareTo(a.modified));
    for (final stale in files.skip(2)) {
      try {
        await stale.file.delete();
      } catch (_) {}
    }
  } catch (_) {}
}

Future<Uint8List?> _readPickedFileBytes(PlatformFile file) async {
  final inMemory = file.bytes;
  if (inMemory != null && inMemory.isNotEmpty) return inMemory;
  final path = file.path;
  if (path != null && path.isNotEmpty) {
    final f = File(path);
    if (await f.exists()) {
      final diskBytes = await f.readAsBytes();
      if (diskBytes.isNotEmpty) return diskBytes;
    }
  }
  return null;
}

/// 弹出图片动作选择弹窗并执行选定动作 (全局 Ctrl+V 粘贴与画板拖拽导入共用单一事实源)
Future<void> promptAndHandleImportedImage(
  BuildContext context,
  StudioViewModel viewModel, {
  required Uint8List imageBytes,
  required String fileName,
  String? dialogTitle,
  VoidCallback? onSwitchToStudioPanel,
}) async {
  if (imageBytes.isEmpty) return;
  final metadata = await ImageMetadataService.parseMetadataAsync(imageBytes);
  if (!context.mounted) return;

  final action = await ClipboardImageActionDialog.show(
    context,
    imageBytes: imageBytes,
    fileName: fileName,
    metadata: metadata,
    currentModel: viewModel.params.model,
    title: dialogTitle,
  );
  if (action == null || !context.mounted) return;

  await executeImportedImageAction(
    context,
    viewModel,
    action: action,
    imageBytes: imageBytes,
    fileName: fileName,
    metadata: metadata,
    onSwitchToStudioPanel: onSwitchToStudioPanel,
  );
}

/// 执行用户选定的图片导入目标动作
Future<void> executeImportedImageAction(
  BuildContext context,
  StudioViewModel viewModel, {
  required ClipboardImageAction action,
  required Uint8List imageBytes,
  required String fileName,
  ImageMetadataResult? metadata,
  VoidCallback? onSwitchToStudioPanel,
}) async {
  final l10n = context.l10n;
  switch (action) {
    case ClipboardImageAction.readMetadata:
      if (metadata != null && metadata.hasData) {
        await MetadataReaderDialog.show(
          context,
          metadata: metadata,
          imageBytes: imageBytes,
          fileName: fileName,
          viewModel: viewModel,
        );
      }
    case ClipboardImageAction.importToCanvas:
      final imported = await viewModel.canvas.importImageToCanvas(
        imageBytes,
        fileName: fileName,
      );
      if (imported != null && context.mounted) {
        showCanvasSnackBar(
          context,
          l10n.canvasImportedToCanvas,
          tone: AppToastTone.success,
        );
      }
    case ClipboardImageAction.setImg2Img:
      final ok = await viewModel.workbench.setImg2ImgReferenceFromBytes(
        imageBytes,
        fileName: fileName,
        switchToTab: true,
      );
      if (ok && context.mounted) {
        onSwitchToStudioPanel?.call();
        showCanvasSnackBar(
          context,
          l10n.canvasAddedToImg2Img,
          tone: AppToastTone.success,
        );
      }
    case ClipboardImageAction.sendToInpaint:
      final ok = await viewModel.inpaint.sendBytes(
        imageBytes,
        fileName: fileName,
      );
      if (ok && context.mounted) {
        onSwitchToStudioPanel?.call();
        showCanvasSnackBar(
          context,
          l10n.canvasSentToInpaint,
          tone: AppToastTone.success,
        );
      }
    case ClipboardImageAction.addPreciseReference:
      viewModel.workbench.addPreciseReferenceFromBytes(
        imageBytes,
        fileName: fileName,
        switchToTab: true,
      );
      onSwitchToStudioPanel?.call();
      showCanvasSnackBar(
        context,
        l10n.canvasAddedToReference,
        tone: AppToastTone.success,
      );
    case ClipboardImageAction.addVibeTransfer:
      final added = await viewModel.workbench.importVibeReferencesFromFile(
        fileName: fileName,
        bytes: imageBytes,
        switchToTab: true,
      );
      if (added > 0 && context.mounted) {
        onSwitchToStudioPanel?.call();
        showCanvasSnackBar(
          context,
          l10n.canvasAddedToVibe,
          tone: AppToastTone.success,
        );
      }
    case ClipboardImageAction.importToBoard:
      await viewModel.board.importReferenceImageFromBytes(
        imageBytes,
        fileName: fileName,
      );
      if (context.mounted) {
        showCanvasSnackBar(context, l10n.canvasImportedReference(fileName));
      }
  }
}

/// 弹出系统文件选择器导入本地图片，并展示统一动作选择弹窗
/// (读取生成参数 / 导入画板 / 设为图生图 / 局部修复 / 精准参考 / Vibe Transfer / 大画布参考图)
Future<void> pickAndImportImage(
  BuildContext context,
  StudioViewModel viewModel, {
  VoidCallback? onSwitchToStudioPanel,
}) async {
  try {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = await _readPickedFileBytes(file);
    if (bytes == null || bytes.isEmpty) {
      if (context.mounted) {
        showCanvasSnackBar(
          context,
          context.l10n.metadataPickImageFailed('empty file'),
          tone: AppToastTone.error,
        );
      }
      return;
    }
    if (!context.mounted) return;
    await promptAndHandleImportedImage(
      context,
      viewModel,
      imageBytes: bytes,
      fileName: file.name,
      dialogTitle: context.l10n.importImageDialogTitle,
      onSwitchToStudioPanel: onSwitchToStudioPanel,
    );
  } catch (e) {
    if (context.mounted) {
      showCanvasSnackBar(
        context,
        context.l10n.metadataPickImageFailed(e.toString()),
        tone: AppToastTone.error,
      );
    }
  }
}

/// 弹出文件选择器导入本地图片作为局部修复底图
Future<void> pickAndImportImageForInpaint(
  BuildContext context,
  StudioViewModel viewModel,
) async {
  try {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = await _readPickedFileBytes(file);
    if (bytes == null || bytes.isEmpty) return;

    final ok = await viewModel.inpaint.sendBytes(bytes, fileName: file.name);
    if (ok && context.mounted) {
      showCanvasSnackBar(
        context,
        context.l10n.canvasSentToInpaint,
        tone: AppToastTone.success,
      );
    }
  } catch (e) {
    if (context.mounted) {
      showCanvasSnackBar(
        context,
        context.l10n.metadataPickImageFailed(e.toString()),
        tone: AppToastTone.error,
      );
    }
  }
}

/// 弹出文件选择器导入外部参考图到大画布 (画板、批注画布、批注历史条共用)
Future<void> pickAndImportReferenceImage(
  BuildContext context,
  StudioViewModel viewModel, {
  Offset? dropPosition,
}) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
    allowMultiple: false,
    withData: true,
  );
  if (result == null || result.files.isEmpty) return;
  final file = result.files.first;
  final bytes = await _readPickedFileBytes(file);
  if (bytes == null || bytes.isEmpty) return;

  await viewModel.board.importReferenceImageFromBytes(
    bytes,
    fileName: file.name,
    dropPosition: dropPosition,
  );
  if (context.mounted) {
    showCanvasSnackBar(
      context,
      context.l10n.canvasImportedReference(file.name),
    );
  }
}

/// 弹出系统文件选择器读取图片参数（Android / 桌面通用：走 SAF 文档选择器保留原始 PNG Chunks 与 LSB 隐写）
Future<void> pickAndInspectImageMetadata(
  BuildContext context,
  StudioViewModel viewModel,
) async {
  try {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = await _readPickedFileBytes(file);
    if (bytes == null || bytes.isEmpty) {
      if (context.mounted) {
        showCanvasSnackBar(
          context,
          context.l10n.metadataPickImageFailed('empty file'),
          tone: AppToastTone.error,
        );
      }
      return;
    }
    final parsed = await ImageMetadataService.parseMetadataAsync(bytes);
    final dims = PromptImageProbe.probeDimensions(bytes);
    final resolvedMeta = (parsed != null && parsed.hasData)
        ? parsed
        : ImageMetadataResult(
            software: '',
            width: dims?.$1,
            height: dims?.$2,
          );
    if (!context.mounted) return;
    await MetadataReaderDialog.show(
      context,
      metadata: resolvedMeta,
      imageBytes: bytes,
      fileName: file.name,
      viewModel: viewModel,
    );
  } catch (e) {
    if (context.mounted) {
      showCanvasSnackBar(
        context,
        context.l10n.metadataPickImageFailed(e.toString()),
        tone: AppToastTone.error,
      );
    }
  }
}

/// 是否为移动端 (Android / iOS)：导出走系统 SAF 单文件写入，
/// 因为 `getDirectoryPath` 返回的 SAF 目录不能被 dart:io 可靠写入 (Android 10+ 作用域存储)。
bool get isMobilePlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// 导出图片到用户亲自挑选的位置 (含水印/脱敏处理)：
///
/// - Android：优先写入设置页自选的 SAF 导出目录 (含命名模板子目录)；
///   未选择时经 MediaStore 写入公共 `Pictures/NovelAI` (媒体库原生登记，
///   相册与文件管理器立即可见)；再失败回退 SAF 单文件写入；
/// - iOS：`FilePicker.saveFile(bytes:)` 经 SAF/ContentResolver 单文件写入，
///   命名沿用全局命名模板的纯文件名；
/// - 桌面端：目录选择 + 命名模板 / 无覆盖落盘 (ImageSavePathService + ImageFileStore)。
Future<void> exportImageToCustomDirectory(
  BuildContext context,
  StudioViewModel viewModel,
  NaiGeneratedImage image,
) async {
  try {
    if (isMobilePlatform) {
      final bytes = await viewModel.canvas.getExportImageBytes(image, raw: false);
      if (bytes.isEmpty) {
        if (context.mounted) {
          showCanvasSnackBar(
            context,
            viewModel.errorMessage ?? context.l10n.canvasSaveFailed,
          );
        }
        return;
      }
      final mediaStore = MediaStoreService.instance;
      final fileName = viewModel.canvas.resolveExportFileName(image);
      final subDir = viewModel.canvas.resolveExportSubDir(image);
      final treeUri = viewModel.config.androidExportTreeUri;
      if (mediaStore.isSupported && treeUri.isNotEmpty) {
        try {
          final relativePath = subDir.isEmpty ? fileName : '$subDir/$fileName';
          final location = await mediaStore.saveImageToDirectory(
            bytes,
            treeUri,
            relativePath,
          );
          if (!context.mounted) return;
          showCanvasSnackBar(context, context.l10n.canvasSavedImage(location));
          return;
        } on MediaStoreException catch (error) {
          // 自选目录授权失效或写入失败：继续走默认图库与 SAF 兑底链。
          debugPrint('自选目录导出失败，回退默认链: $error');
        }
      }
      if (mediaStore.isSupported) {
        try {
          final location = await mediaStore.saveImage(
            bytes,
            fileName,
            subDir: subDir.isEmpty ? 'NovelAI' : 'NovelAI/$subDir',
          );
          if (!context.mounted) return;
          showCanvasSnackBar(context, context.l10n.canvasSavedImage(location));
          return;
        } on MediaStoreException catch (error) {
          // Android 9 及以下无存储权限或媒体库写入失败：回退 SAF 单文件导出。
          debugPrint('MediaStore 导出失败，回退 SAF: $error');
        }
      }
      final savedPath = await FilePicker.platform.saveFile(
        fileName: viewModel.canvas.resolveExportFileName(image),
        bytes: bytes,
        type: FileType.image,
      );
      if (!context.mounted || savedPath == null) return;
      showCanvasSnackBar(context, context.l10n.canvasSavedImage(savedPath));
      return;
    }

    final selectedDir = await FilePicker.platform.getDirectoryPath();
    if (selectedDir == null || selectedDir.isEmpty) return;

    final ok = await viewModel.canvas.exportImageToDirectory(image, selectedDir);

    if (!context.mounted) return;
    showCanvasSnackBar(
      context,
      ok
          ? context.l10n.canvasSavedImage(selectedDir)
          : (viewModel.errorMessage ?? context.l10n.canvasSaveFailed),
    );
  } catch (_) {
    if (context.mounted) {
      showCanvasSnackBar(context, context.l10n.canvasSaveFailed);
    }
  }
}

/// 保存当前选中图片到配置目录，若未配置目录则回退导出到自选位置
Future<void> saveOrExportSelectedCanvasImage(
  BuildContext context,
  StudioViewModel viewModel,
) async {
  final l10n = context.l10n;
  if (viewModel.config.saveDirectory.isEmpty) {
    final image = viewModel.canvas.selectedImage;
    if (image == null) return;
    await exportImageToCustomDirectory(context, viewModel, image);
    return;
  }

  final ok = await viewModel.canvas.saveCurrentImageToDisk();
  if (!context.mounted) return;
  showCanvasSnackBar(
    context,
    ok
        ? l10n.canvasSavedImage(viewModel.canvas.selectedImage?.localFilePath ?? '')
        : (viewModel.errorMessage ?? l10n.canvasSaveFailed),
  );
}

/// 构建图片操作清单 (桌面右键菜单与移动端 ActionSheet 共用唯一事实源)
List<ContextMenuAction> buildImageContextMenuActions(
  BuildContext context, {
  required StudioViewModel viewModel,
  required NaiGeneratedImage image,
}) {
  if (viewModel.canvas.selectedImage?.id != image.id) {
    viewModel.canvas.selectImage(image);
  }

  final isGenerating = viewModel.isGenerating;
  final showCopyRaw = viewModel.canvas.stripMetadata || viewModel.canvas.enableWatermark;
  final l10n = context.l10n;

  return [
    ContextMenuItem(
      icon: Icons.edit_note_rounded,
      label: image.annotations.isEmpty
          ? l10n.canvasActionAddAnnotation
          : l10n.canvasActionViewAnnotation(image.annotations.length),
      onTap: () =>
          viewModel.board.setAnnotatingImage(true, targetImageId: image.id),
    ),
    ContextMenuItem(
      icon: Icons.auto_fix_high_outlined,
      label: l10n.canvasActionSendToInpaint,
      onTap: () => viewModel.inpaint.sendImage(image),
    ),
    ContextMenuItem(
      icon: Icons.transform_outlined,
      label: l10n.canvasActionSendToImg2Img,
      onTap: () async {
        final ok = await viewModel.workbench.sendImageToImg2Img(image);
        if (context.mounted && ok) {
          showCanvasSnackBar(
            context,
            l10n.canvasAddedToImg2Img,
            tone: AppToastTone.success,
          );
        }
      },
    ),
    ContextMenuItem(
      icon: Icons.style_outlined,
      label: l10n.canvasActionSendToReference,
      onTap: () async {
        final ok = await viewModel.workbench.sendImageToPreciseReference(image);
        if (context.mounted && ok) {
          showCanvasSnackBar(
            context,
            l10n.canvasAddedToReference,
            tone: AppToastTone.success,
          );
        }
      },
    ),
    ContextMenuItem(
      icon: Icons.auto_awesome_motion_outlined,
      label: l10n.canvasActionSendToVibe,
      onTap: () async {
        final ok = await viewModel.workbench.sendImageToVibeTransfer(image);
        if (context.mounted && ok) {
          showCanvasSnackBar(
            context,
            l10n.canvasAddedToVibe,
            tone: AppToastTone.success,
          );
        }
      },
    ),
    ContextMenuItem(
      icon: Icons.move_to_inbox_outlined,
      label: l10n.canvasActionSaveToLibraryInbox,
      onTap: () async {
        final saved = await viewModel.library.saveImageToInbox(image);
        if (!context.mounted) return;
        showCanvasSnackBar(
          context,
          saved != null
              ? l10n.canvasSavedToLibraryInbox
              : l10n.canvasSaveToLibraryInboxFailed,
          tone: saved != null ? AppToastTone.success : AppToastTone.warning,
        );
      },
    ),
    const ContextMenuDivider(),
    ContextMenuItem(
      icon: Icons.zoom_in_rounded,
      label: l10n.canvasActionUpscale,
      onTap: isGenerating ? null : () => viewModel.upscaleSelected(),
    ),
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows)
      ContextMenuItem(
        icon: Icons.auto_awesome_outlined,
        label: l10n.canvasActionRtxUpscale,
        onTap: isGenerating || !viewModel.supportsRtxUpscale
            ? null
            : () => viewModel.upscaleRtx(image),
      ),
    ContextMenuItem(
      icon: Icons.drive_file_move_outlined,
      label: l10n.canvasSaveToFolder,
      onTap: () => exportImageToCustomDirectory(context, viewModel, image),
    ),
    const ContextMenuDivider(),
    ContextMenuItem(
      icon: Icons.content_copy_rounded,
      label: l10n.canvasActionCopyImage,
      onTap: () => copyImageToClipboard(context, viewModel, image, raw: false),
    ),
    if (showCopyRaw)
      ContextMenuItem(
        icon: Icons.image_outlined,
        label: l10n.canvasActionCopyRawImage,
        onTap: () => copyImageToClipboard(context, viewModel, image, raw: true),
      ),
    ContextMenuItem(
      icon: Icons.copy_rounded,
      label: l10n.canvasActionCopyPrompt,
      onTap: () => copyTextWithSnackBar(
        context,
        image.params.finalPrompt,
        l10n.canvasCopiedPrompt,
      ),
    ),
    ContextMenuItem(
      icon: Icons.sync_rounded,
      label: l10n.canvasActionReuseParams,
      onTap: () {
        viewModel.updateParams(
          image.params.copyWith(
            preciseReferences: viewModel.workbench.preciseReferences,
            vibeReferences: viewModel.workbench.vibeReferences,
            normalizeVibeStrength: viewModel.workbench.normalizeVibeStrength,
            img2imgReference: viewModel.workbench.img2imgReference,
          ),
        );
        showCanvasSnackBar(context, l10n.canvasAppliedParams);
      },
    ),
    const ContextMenuDivider(),
    ContextMenuItem(
      icon: Icons.palette_outlined,
      label: l10n.canvasActionViewPalette,
      onTap: () => PaletteInspectorDialog.show(
        context,
        viewModel: viewModel,
        image: image,
      ),
    ),
    ContextMenuItem(
      icon: Icons.fullscreen_rounded,
      label: l10n.canvasActionViewLightbox,
      onTap: () => showImageLightbox(
        context,
        image,
        loader: () => viewModel.canvas.ensureImageLoaded(image),
      ),
    ),
    const ContextMenuDivider(),
    ContextMenuItem(
      icon: Icons.delete_outline_rounded,
      label: l10n.canvasActionDeleteFromHistory,
      isDestructive: true,
      onTap: () async {
        await viewModel.canvas.deleteImageFromHistory(image.id);
        if (context.mounted) {
          showCanvasSnackBar(context, l10n.canvasDeletedFromHistory);
        }
      },
    ),
    ContextMenuItem(
      icon: Icons.delete_sweep_outlined,
      label: l10n.canvasActionClearHistory,
      isDestructive: true,
      onTap: () async {
        final ok = await _confirmClearHistory(context, viewModel);
        if (ok != true) return;
        await viewModel.canvas.clearImageHistory();
        if (context.mounted) {
          showCanvasSnackBar(context, l10n.canvasClearedHistory);
        }
      },
    ),
  ];
}

/// 图片右键菜单：超分放大、复制图像、复制原图像、复制提示词、复用参数与查看大图
void showImageContextMenu(
  BuildContext context, {
  required Offset position,
  required StudioViewModel viewModel,
  required NaiGeneratedImage image,
}) {
  showStudioContextMenu(
    context,
    position: position,
    actions: buildImageContextMenuActions(
      context,
      viewModel: viewModel,
      image: image,
    ),
  );
}

/// 移动端图片底部操作菜单 (长按图片卡片或点击底栏「更多」触发)
Future<void> showMobileImageActionSheet(
  BuildContext context, {
  required StudioViewModel viewModel,
  required NaiGeneratedImage image,
}) {
  final l10n = context.l10n;
  final baseActions = buildImageContextMenuActions(
    context,
    viewModel: viewModel,
    image: image,
  );
  // 移动端额外在底部面板提供「读取图片参数」选图入口，避免桌面右键菜单过长溢出
  final insertIndex = baseActions.lastIndexWhere(
    (a) => a is ContextMenuDivider,
  );
  final readMetadataItem = ContextMenuItem(
    icon: Icons.image_search_outlined,
    label: l10n.canvasActionReadMetadata,
    onTap: () => pickAndInspectImageMetadata(context, viewModel),
  );
  final actions = [
    if (insertIndex >= 0) ...[
      ...baseActions.take(insertIndex),
      readMetadataItem,
      ...baseActions.skip(insertIndex),
    ] else ...[
      ...baseActions,
      readMetadataItem,
    ],
  ];
  final colors = context.colors;

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.cardBackground,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    isScrollControlled: true,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.lg),
      ),
      side: BorderSide(color: colors.borderDefault),
    ),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.78;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.borderHover,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Row(
                  children: [
                    Text(
                      '${image.params.width} × ${image.params.height}',
                      style: TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (!image.isImportedReference) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Seed ${image.seed}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: colors.borderDefault),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in actions)
                        if (action is ContextMenuDivider)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Divider(
                              height: 1,
                              color: colors.borderSubtle,
                            ),
                          )
                        else if (action is ContextMenuItem)
                          InkWell(
                            onTap: action.onTap == null
                                ? null
                                : () {
                                    Navigator.of(sheetContext).pop();
                                    action.onTap!();
                                  },
                            child: SizedBox(
                              height: 46,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      action.icon,
                                      size: 18,
                                      color: action.onTap == null
                                          ? colors.textMuted
                                          : (action.isDestructive
                                                ? colors.coral
                                                : colors.textSecondary),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        action.label,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: action.onTap == null
                                              ? colors.textMuted
                                              : (action.isDestructive
                                                    ? colors.coral
                                                    : colors.textPrimary),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 清空全部历史前的确认弹窗 (删除本地文件且无法撤销)
Future<bool?> _confirmClearHistory(
  BuildContext context,
  StudioViewModel viewModel,
) {
  final l10n = context.l10n;
  return showAppConfirmDialog(
    context,
    title: l10n.canvasActionClearHistory,
    message: viewModel.canvas.autoSaveImages
        ? l10n.canvasClearHistoryAutoSaveMessage(viewModel.canvas.gallery.length)
        : l10n.canvasClearHistoryManualSaveMessage(viewModel.canvas.gallery.length),
    confirmLabel: l10n.clear,
    cancelLabel: l10n.cancel,
    isDestructive: true,
  );
}

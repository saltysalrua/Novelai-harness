import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';

/// UI 层对话媒体交互载荷（零 `core/harness` 依赖，严格遵循 MVVM 分层边界）。
class ChatMediaDescriptor {
  final String mimeType;
  final String? filePath;
  final String? fileName;
  final String? mediaKind;
  final String? sourceFilePath;
  final Future<Uint8List> Function() loadBytes;

  const ChatMediaDescriptor({
    required this.mimeType,
    required this.loadBytes,
    this.filePath,
    this.fileName,
    this.mediaKind,
    this.sourceFilePath,
  });

  bool get isVideo => mediaKind == 'video';
  bool get isVideoStoryboard => mediaKind == 'video_storyboard';
  bool get isGif =>
      mediaKind == 'gif' ||
      mimeType.trim().toLowerCase() == 'image/gif' ||
      (filePath?.toLowerCase().endsWith('.gif') ?? false);
  bool get hasSourceFile =>
      sourceFilePath != null && sourceFilePath!.trim().isNotEmpty;
}

/// 对话区媒体交互回调作用域：将聊天图片/动图/视频的下载保存、内置播放与外部打开能力
/// 从 [AgentChatCard] 注入消息子树，避免跨多层消息组件透传回调，并严格保持 UI 层与数据服务解耦。
class ChatMediaActionScope extends InheritedWidget {
  final Future<String?> Function(ChatMediaDescriptor media) onSaveMedia;
  final Future<bool> Function(ChatMediaDescriptor media) onPlayVideo;
  final Future<bool> Function(ChatMediaDescriptor media) onOpenExternal;

  const ChatMediaActionScope({
    super.key,
    required this.onSaveMedia,
    required this.onPlayVideo,
    required this.onOpenExternal,
    required super.child,
  });

  static ChatMediaActionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatMediaActionScope>();

  static ChatMediaActionScope? readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatMediaActionScope>();

  @override
  bool updateShouldNotify(covariant ChatMediaActionScope oldWidget) =>
      onSaveMedia != oldWidget.onSaveMedia ||
      onPlayVideo != oldWidget.onPlayVideo ||
      onOpenExternal != oldWidget.onOpenExternal;
}

/// 触发保存聊天区媒体附件（静态图 / GIF / 原视频）并弹出结果提示。
Future<void> triggerChatMediaSave(
  BuildContext context,
  ChatMediaDescriptor media,
) async {
  final scope = ChatMediaActionScope.readOf(context);
  if (scope == null) return;
  final l10n = context.maybeL10n;
  try {
    final saved = await scope.onSaveMedia(media);
    if (!context.mounted) return;
    if (saved == null || saved.isEmpty) return;
    showAppToast(
      context,
      message: l10n?.chatMediaSavedToast(saved) ?? '已保存至 $saved',
      tone: AppToastTone.success,
    );
  } catch (_) {
    if (!context.mounted) return;
    showAppToast(
      context,
      message: l10n?.chatMediaSaveFailedToast ?? '保存失败',
      tone: AppToastTone.error,
    );
  }
}

/// 触发播放聊天区视频附件；文件不可用时弹出错误提示。
Future<void> triggerChatMediaPlayVideo(
  BuildContext context,
  ChatMediaDescriptor media,
) async {
  final scope = ChatMediaActionScope.readOf(context);
  if (scope == null) return;
  final l10n = context.maybeL10n;
  final opened = await scope.onPlayVideo(media);
  if (!opened && context.mounted) {
    showAppToast(
      context,
      message: l10n?.chatMediaOpenFailedToast ?? '无法打开该视频文件',
      tone: AppToastTone.error,
    );
  }
}

/// 触发通过外部系统应用打开聊天区视频/媒体原文件。
Future<void> triggerChatMediaOpenExternal(
  BuildContext context,
  ChatMediaDescriptor media,
) async {
  final scope = ChatMediaActionScope.readOf(context);
  if (scope == null) return;
  final l10n = context.maybeL10n;
  final opened = await scope.onOpenExternal(media);
  if (!opened && context.mounted) {
    showAppToast(
      context,
      message: l10n?.chatMediaOpenFailedToast ?? '无法打开该视频文件',
      tone: AppToastTone.error,
    );
  }
}

/// 统一弹出聊天区媒体上下文菜单（桌面端右键、移动端长按共用 [showAppContextMenu]）。
void showChatMediaContextMenu(
  BuildContext context, {
  required Offset position,
  required ChatMediaDescriptor media,
  VoidCallback? onPreviewLightbox,
}) {
  final scope = ChatMediaActionScope.readOf(context);
  if (scope == null) return;
  final l10n = context.maybeL10n;
  final hasVideoSource =
      media.hasSourceFile && (media.isVideo || media.isVideoStoryboard);

  final actions = <ContextMenuAction>[
    if (hasVideoSource)
      ContextMenuItem(
        icon: Icons.play_circle_outline_rounded,
        label: l10n?.chatMediaPlayVideo ?? '播放视频',
        onTap: () => unawaited(triggerChatMediaPlayVideo(context, media)),
      ),
    if (hasVideoSource)
      ContextMenuItem(
        icon: Icons.open_in_new_rounded,
        label: l10n?.chatMediaOpenExternal ?? '外部应用打开',
        onTap: () => unawaited(triggerChatMediaOpenExternal(context, media)),
      ),
    if (onPreviewLightbox != null)
      ContextMenuItem(
        icon: Icons.fullscreen_rounded,
        label: l10n?.canvasActionViewLightbox ?? '查看大图',
        onTap: onPreviewLightbox,
      ),
    ContextMenuItem(
      icon: Icons.download_rounded,
      label: l10n?.chatMediaDownload ?? '下载保存',
      onTap: () => unawaited(triggerChatMediaSave(context, media)),
    ),
  ];

  showAppContextMenu(context, position: position, actions: actions);
}

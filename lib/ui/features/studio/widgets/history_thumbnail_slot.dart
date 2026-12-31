import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 仅当当前卡片自身 [item.id] 对应缩略图字节变更时才触发重建的局部订阅槽，
/// 避免共享 `thumbnailBytesNotifier` 更新一张图时引发全部可见历史卡片联动重建，
/// 同时将按需磁盘解码触发收敛在生命周期回调而非 `build` 阶段。
class HistoryThumbnailSlot extends StatefulWidget {
  final StudioViewModel viewModel;
  final NaiGeneratedImage item;
  final bool deferLoad;
  final Widget Function(BuildContext context, Uint8List? bytes) builder;

  const HistoryThumbnailSlot({
    super.key,
    required this.viewModel,
    required this.item,
    this.deferLoad = false,
    required this.builder,
  });

  @override
  State<HistoryThumbnailSlot> createState() => _HistoryThumbnailSlotState();
}

class _HistoryThumbnailSlotState extends State<HistoryThumbnailSlot> {
  Uint8List? _cachedBytes;

  ValueListenable<Map<String, Uint8List>> get _notifier =>
      widget.viewModel.canvas.thumbnailBytesNotifier;

  Uint8List? _resolveBytes() {
    final thumb = widget.viewModel.canvas.getThumbnailBytes(widget.item);
    if (thumb != null && thumb.isNotEmpty) {
      return thumb;
    }
    if (widget.item.bytes.isNotEmpty) {
      return widget.item.bytes;
    }
    return null;
  }

  void _ensureLoadedIfNeeded() {
    if (widget.deferLoad) return;
    final displayPath = widget.item.displayFilePath;
    if (_cachedBytes == null && displayPath != null && displayPath.isNotEmpty) {
      unawaited(widget.viewModel.canvas.ensureThumbnailLoaded(widget.item));
    }
  }

  void _onThumbnailMapChanged() {
    final nextBytes = _resolveBytes();
    if (!identical(_cachedBytes, nextBytes)) {
      setState(() => _cachedBytes = nextBytes);
    }
  }

  @override
  void initState() {
    super.initState();
    _cachedBytes = _resolveBytes();
    _notifier.addListener(_onThumbnailMapChanged);
    _ensureLoadedIfNeeded();
  }

  @override
  void didUpdateWidget(covariant HistoryThumbnailSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldNotifier = oldWidget.viewModel.canvas.thumbnailBytesNotifier;
    if (!identical(oldNotifier, _notifier)) {
      oldNotifier.removeListener(_onThumbnailMapChanged);
      _notifier.addListener(_onThumbnailMapChanged);
    }
    _cachedBytes = _resolveBytes();
    _ensureLoadedIfNeeded();
  }

  @override
  void dispose() {
    _notifier.removeListener(_onThumbnailMapChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _cachedBytes);
  }
}

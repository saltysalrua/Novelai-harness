part of 'tool_call_blocks.dart';

/// 聊天区直出媒体画廊（单图自适应限高展示，多图紧凑双列网格；支持 GIF 原生播放、视频直发播放与长按/右键下载）
class ChatDeliveredMediaGallery extends StatelessWidget {
  final List<AgentMessageImage> images;
  final double maxSingleHeight;

  const ChatDeliveredMediaGallery({
    super.key,
    required this.images,
    this.maxSingleHeight = 340,
  });

  Widget _buildPreview(AgentMessageImage img, double maxHeight) {
    return ToolOutputImagePreview(
      media: img,
      filePath: img.filePath,
      bytes: img.filePath == null ? img.bytes : null,
      loadBytes: img.loadBytes,
      mimeType: img.mimeType,
      caption: img.caption,
      mediaKind: img.mediaKind,
      maxHeight: maxHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    if (images.length == 1) {
      return _buildPreview(images.first, maxSingleHeight);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = ((constraints.maxWidth - AppSpacing.sm) / 2).clamp(
          110.0,
          360.0,
        );
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final img in images)
              SizedBox(width: colWidth, child: _buildPreview(img, 200)),
          ],
        );
      },
    );
  }
}

typedef _FileHeaderCacheKey = ({String path, int modifiedMicros, int length});

/// 工具结果附带的图片/动图/视频预览：优先走外置文件 Image.file 零 RAM 驻留，按面板宽度量化解码尺寸；
/// GIF 动图跳过 `cacheWidth` 重采样以保持原生流畅动画播放，视频卡片支持一键播放与下载，
/// 全部媒体均支持移动端长按 / 桌面端右键下载保存。
class ToolOutputImagePreview extends StatefulWidget {
  final AgentMessageImage? media;
  final Uint8List? bytes;
  final String? filePath;
  final Future<Uint8List?> Function()? loadBytes;
  final String? mimeType;
  final String? caption;
  final String? mediaKind;
  final double? maxHeight;

  const ToolOutputImagePreview({
    super.key,
    this.media,
    this.bytes,
    this.filePath,
    this.loadBytes,
    this.mimeType,
    this.caption,
    this.mediaKind,
    this.maxHeight,
  });

  @override
  State<ToolOutputImagePreview> createState() => _ToolOutputImagePreviewState();
}

class _ToolOutputImagePreviewState extends State<ToolOutputImagePreview> {
  static const int _maxHeaderCacheEntries = 64;
  static final Map<_FileHeaderCacheKey, ({int width, int height})>
  _fileHeaderSizeCache = <_FileHeaderCacheKey, ({int width, int height})>{};

  ({int width, int height})? _probedFileSize;
  int _probeGeneration = 0;
  bool _isSaving = false;

  Future<void> _handleSaveMedia(ChatMediaDescriptor media) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await triggerChatMediaSave(context, media);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _resolveFileHeaderSize();
  }

  @override
  void didUpdateWidget(covariant ToolOutputImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pathChanged = oldWidget.filePath != widget.filePath;
    final bytesChanged = oldWidget.bytes != widget.bytes;
    if (pathChanged) {
      _probeGeneration++;
      _probedFileSize = null;
    }
    if (pathChanged || bytesChanged || _shouldProbeFileHeader) {
      _resolveFileHeaderSize();
    }
  }

  @override
  void dispose() {
    _probeGeneration++;
    super.dispose();
  }

  bool get _shouldProbeFileHeader {
    final path = widget.filePath;
    final memBytes = widget.bytes;
    return path != null &&
        path.isNotEmpty &&
        (memBytes == null || memBytes.isEmpty);
  }

  void _resolveFileHeaderSize() {
    if (!_shouldProbeFileHeader) {
      _probeGeneration++;
      return;
    }
    final path = widget.filePath!;
    final generation = ++_probeGeneration;
    unawaited(_probeFileHeaderAsync(path, generation));
  }

  Future<void> _probeFileHeaderAsync(String path, int generation) async {
    ({int width, int height})? size;
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final versionBefore = await readLocalFileVersion(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (versionBefore == null) {
          size = null;
          break;
        }
        final cacheKey = (
          path: path,
          modifiedMicros: versionBefore.modifiedMicros,
          length: versionBefore.length,
        );
        final cached = _fileHeaderSizeCache.remove(cacheKey);
        if (cached != null) {
          _fileHeaderSizeCache[cacheKey] = cached;
          size = cached;
          break;
        }
        final headerBytes = await readLocalFileHeaderBytes(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (headerBytes == null || headerBytes.isEmpty) {
          size = null;
          break;
        }
        final parsed = probeImageHeaderSize(headerBytes);
        final versionAfter = await readLocalFileVersion(path);
        if (!mounted ||
            generation != _probeGeneration ||
            widget.filePath != path) {
          return;
        }
        if (versionAfter != versionBefore) {
          continue;
        }
        size = parsed;
        if (parsed != null) {
          _cacheFileHeaderSize(cacheKey, parsed);
        }
        break;
      }
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ToolOutputImagePreview',
        operation: 'probeFileHeader',
        error: e,
        stackTrace: stackTrace,
      );
      size = null;
    }
    if (!mounted || generation != _probeGeneration || widget.filePath != path) {
      return;
    }
    if (_probedFileSize != size) {
      setState(() => _probedFileSize = size);
    }
  }

  static void _cacheFileHeaderSize(
    _FileHeaderCacheKey key,
    ({int width, int height}) size,
  ) {
    _fileHeaderSizeCache.removeWhere(
      (existingKey, _) => existingKey.path == key.path && existingKey != key,
    );
    _fileHeaderSizeCache.remove(key);
    while (_fileHeaderSizeCache.length >= _maxHeaderCacheEntries) {
      _fileHeaderSizeCache.remove(_fileHeaderSizeCache.keys.first);
    }
    _fileHeaderSizeCache[key] = size;
  }

  bool get _isGif {
    if (widget.mimeType?.trim().toLowerCase() == 'image/gif') return true;
    final p = widget.filePath?.toLowerCase() ?? '';
    return p.endsWith('.gif');
  }

  bool get _isPlayableVideo =>
      widget.mediaKind == 'video' && (widget.media?.hasSourceFile ?? false);

  String? get _badgeLabel {
    if (_isPlayableVideo) {
      final rawName =
          widget.media?.fileName ?? widget.media?.sourceFilePath ?? '';
      final dot = rawName.lastIndexOf('.');
      if (dot >= 0 && dot + 1 < rawName.length) {
        final ext = rawName.substring(dot + 1).trim().toUpperCase();
        if (ext.isNotEmpty && ext.length <= 5) return ext;
      }
      return 'VIDEO';
    }
    if (_isGif || widget.mediaKind == 'gif') return 'GIF';
    if (widget.mediaKind == 'video_storyboard') return 'VIDEO';
    return null;
  }

  ChatMediaDescriptor? _resolveEffectiveMedia() {
    final source = widget.media;
    if (source != null) {
      return ChatMediaDescriptor(
        mimeType: source.mimeType,
        filePath: source.filePath,
        fileName: source.fileName,
        mediaKind: source.mediaKind,
        sourceFilePath: source.sourceFilePath,
        loadBytes: source.loadBytes,
      );
    }
    final path = widget.filePath;
    if (path != null && path.isNotEmpty) {
      final loadBytes = widget.loadBytes;
      return ChatMediaDescriptor(
        mimeType: widget.mimeType ?? 'image/png',
        filePath: path,
        mediaKind: widget.mediaKind,
        loadBytes: () async => (await loadBytes?.call()) ?? Uint8List(0),
      );
    }
    final mem = widget.bytes;
    if (mem != null && mem.isNotEmpty) {
      return ChatMediaDescriptor(
        mimeType: widget.mimeType ?? 'image/png',
        mediaKind: widget.mediaKind,
        loadBytes: () async => mem,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final path = widget.filePath;
    final hasFile = path != null && path.isNotEmpty;
    final memBytes = widget.bytes;
    if (!hasFile && (memBytes == null || memBytes.isEmpty)) {
      return const SizedBox.shrink();
    }
    final isGif = _isGif;
    final isPlayableVideo = _isPlayableVideo;
    final badge = _badgeLabel;
    final trimmedCaption = widget.caption?.trim() ?? '';
    final effectiveMedia = _resolveEffectiveMedia();
    final hasActionScope = ChatMediaActionScope.readOf(context) != null;

    void openLightbox() {
      final Future<void> Function()? saveCallback =
          hasActionScope && effectiveMedia != null
          ? () => triggerChatMediaSave(context, effectiveMedia)
          : null;
      if (memBytes != null && memBytes.isNotEmpty) {
        showImageLightboxBytes(context, memBytes, onSave: saveCallback);
      } else if (widget.loadBytes != null) {
        showImageLightboxLoader(
          context,
          loader: widget.loadBytes,
          onSave: saveCallback,
        );
      }
    }

    return SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.xs,
          bottom: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final panelWidth = constraints.maxWidth;
                final dpr = MediaQuery.devicePixelRatioOf(context);
                // 按 128px 档位量化解码缓存宽度，拖拽分栏/缩放窗口时不逐像素触发重解码；
                // GIF 跳过 cacheWidth 避免 ResizeImage 丢失帧或增加动图解码抖动。
                final rawCacheWidth = (panelWidth * dpr).round();
                final int? cacheWidth = isGif
                    ? null
                    : (((rawCacheWidth + 127) ~/ 128) * 128).clamp(320, 1600);
                final errorFallback = ChatBrokenImageFallback(
                  iconSize: 28,
                  width: double.infinity,
                  height: 112,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                );
                final imageWidget = hasFile
                    ? LocalFileImage(
                        path: path,
                        fit: BoxFit.contain,
                        cacheWidth: cacheWidth,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => errorFallback,
                      )
                    : Image.memory(
                        memBytes!,
                        fit: BoxFit.contain,
                        cacheWidth: cacheWidth,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => errorFallback,
                      );
                final probed = memBytes != null && memBytes.isNotEmpty
                    ? probeImageHeaderSize(memBytes)
                    : _probedFileSize;
                final isCompactTile = panelWidth < 180;
                final playButtonSize = isCompactTile ? 36.0 : 48.0;
                final playIconSize = isCompactTile ? 22.0 : 30.0;
                final overlayInset = isCompactTile
                    ? AppSpacing.xs
                    : AppSpacing.xsSm;
                final downloadSize = isCompactTile ? 26.0 : 30.0;
                final downloadIconSize = isCompactTile ? 14.0 : 16.0;
                final baseImage = probed != null
                    ? ColoredBox(
                        color: colors.canvasBackground,
                        child: imageWidget,
                      )
                    : imageWidget;
                final hasOverlays = badge != null || isPlayableVideo;
                final clipped = ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: !hasOverlays
                      ? baseImage
                      : Stack(
                          fit: StackFit.passthrough,
                          children: [
                            baseImage,
                            if (isPlayableVideo)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Center(
                                    child: Container(
                                      width: playButtonSize,
                                      height: playButtonSize,
                                      decoration: BoxDecoration(
                                        color: AppChromeColors.black.withValues(
                                          alpha: AppOpacity.mutedHoverStrong,
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppChromeColors
                                              .overlaySubtleBorder,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        size: playIconSize,
                                        color: AppChromeColors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (badge != null)
                              Positioned(
                                top: overlayInset,
                                left: overlayInset,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isCompactTile
                                          ? AppSpacing.xs
                                          : AppSpacing.xsSm,
                                      vertical: isCompactTile
                                          ? 1
                                          : AppSpacing.xxs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppChromeColors.black.withValues(
                                        alpha: AppOpacity.mutedHoverStrong,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                    ),
                                    child: Text(
                                      badge,
                                      style: TextStyle(
                                        fontSize: isCompactTile ? 9 : 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                        color: AppChromeColors.white,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (isPlayableVideo &&
                                hasActionScope &&
                                effectiveMedia != null)
                              Positioned(
                                top: overlayInset,
                                right: overlayInset,
                                child: AppAsyncIconButton(
                                  icon: Icons.download_rounded,
                                  size: downloadSize,
                                  iconSize: downloadIconSize,
                                  radius: AppRadius.pill,
                                  tooltip: l10n?.chatMediaDownload ?? '下载保存',
                                  backgroundColor: AppChromeColors.black
                                      .withValues(
                                        alpha: AppOpacity.mutedHoverStrong,
                                      ),
                                  iconColor: AppChromeColors.white,
                                  isLoading: _isSaving,
                                  onPressed: _isSaving
                                      ? null
                                      : () => unawaited(
                                          _handleSaveMedia(effectiveMedia),
                                        ),
                                ),
                              ),
                          ],
                        ),
                );
                final pressable = AppTactilePressable(
                  tier: AppTactileTier.card,
                  cursor: isPlayableVideo
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.zoomIn,
                  onTap: () {
                    if (isPlayableVideo &&
                        hasActionScope &&
                        effectiveMedia != null) {
                      unawaited(
                        triggerChatMediaPlayVideo(context, effectiveMedia),
                      );
                    } else {
                      openLightbox();
                    }
                  },
                  child: clipped,
                );
                final image = (hasActionScope && effectiveMedia != null)
                    ? AppContextMenuRegion(
                        onShow: (pos) => showChatMediaContextMenu(
                          context,
                          position: pos,
                          media: effectiveMedia,
                          onPreviewLightbox: isPlayableVideo
                              ? null
                              : openLightbox,
                        ),
                        child: pressable,
                      )
                    : pressable;
                Widget framed;
                if (probed == null) {
                  framed = SizedBox(width: double.infinity, child: image);
                } else {
                  framed = AspectRatio(
                    aspectRatio: probed.width / probed.height,
                    child: image,
                  );
                }
                if (widget.maxHeight != null) {
                  framed = ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: widget.maxHeight!),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1.0,
                      child: framed,
                    ),
                  );
                }
                return framed;
              },
            ),
            if (trimmedCaption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  trimmedCaption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.textMuted,
                    height: 1.35,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/image_palette.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_file_store.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/palette_service.dart';
import 'package:novelai_harness/data/services/watermark_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/layout/layout_controller.dart';
import 'package:path/path.dart' as p;

/// 画板与图库领域控制器的宿主最小接口。
abstract interface class CanvasGalleryHost {
  AppConfig get config;
  AppLocalizations get l10n;
  StudioSidebarTab get activeSidebarTab;
  NaiGeneratedImage? get pinnedInpaintSourceImage;

  void hydratePinnedInpaintSourceBytes(String imageId, Uint8List bytes);
  void pruneBoardHistoryNodes(
    Set<String> removedIds, {
    NaiGeneratedImage? mainReplacement,
  });
  void exitInpaintModeQuietly();
  void replaceConfigInMemory(AppConfig next);
  void debounceSaveConfig();
  Future<void> updateConfig(AppConfig nextConfig);
  void setStatusMessage(String? message);
  void recordImageGeneration(NaiGeneratedImage image, {String? source});
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.generation,
    bool notify = true,
  });
}

/// 主画板选图、历史图库、自适应取色与水印导出独立领域控制器。
///
/// 通知隔离策略：
/// - 水印滑块/载荷/定位拖拽仅更新 [watermarkNotifier]，零触发本控制器或全局重建；
/// - 选图、历史增删、缩略图就绪、保存/导出与水印开关仅触发本控制器 [notifyListeners]，
///   不广播根 `StudioViewModel`，避免对话栏与提示词面板无关重建。
class CanvasGalleryController extends ChangeNotifier
    with SafeChangeNotifierMixin {
  CanvasGalleryController({
    required this._host,
    required this._repository,
    required WatermarkConfig initialWatermarkConfig,
    CanvasModeController? canvasMode,
    PaletteService? paletteService,
    AppAccentController? accentController,
    MediaStoreService? mediaStoreService,
  }) : _canvasMode = canvasMode ?? CanvasModeController(),
       _ownsCanvasMode = canvasMode == null,
       _paletteService = paletteService ?? PaletteService.instance,
       _accentController = accentController ?? AppAccentController.instance,
       _mediaStoreService = mediaStoreService ?? MediaStoreService.instance,
       watermarkNotifier = ValueNotifier<WatermarkConfig>(
         initialWatermarkConfig,
       ) {
    _wasEditingWatermark = _canvasMode.isEditingWatermark;
    _canvasMode.addListener(_onCanvasModeChanged);
  }

  final CanvasGalleryHost _host;
  final NovelAiRepository _repository;
  final CanvasModeController _canvasMode;
  final bool _ownsCanvasMode;
  final PaletteService _paletteService;
  final AppAccentController _accentController;
  final MediaStoreService _mediaStoreService;
  final AsyncRequestGuard _accentExtractGuard = AsyncRequestGuard();

  NaiGeneratedImage? _selectedImage;
  bool _isViewingGeneratingPreview = false;
  bool _hasUnseenLatest = false;
  final Set<String> _softDeletedImageIds = <String>{};

  /// 当前选中图片 ID 局部通知器：供卡片边框、底部操作坞等细粒度订阅
  final ValueNotifier<String?> selectedImageIdNotifier = ValueNotifier<String?>(
    null,
  );

  /// 保存/另存为按图片互斥，切换选图后仍能保存其他图片。
  final savingImageIdsNotifier = ValueNotifier<Set<String>>(const {});

  /// 自适应取色：最近一次已成功应用主色的图片 id（仅在通过校验并应用成功后更新）
  String? _appliedAccentImageId;

  /// 自适应取色：当前在途（含防抖待发与异步提取中）的目标图片 id
  String? _inFlightAccentImageId;
  Timer? _accentDebounceTimer;

  /// 水印配置局部通知器：滑块拖拽、盲水印打字、画板滚轮调缩放仅刷新水印面板与覆盖层。
  final ValueNotifier<WatermarkConfig> watermarkNotifier;

  bool _wasEditingWatermark = false;

  void _onCanvasModeChanged() {
    final nowEditing = _canvasMode.isEditingWatermark;
    final exitedExternally = _wasEditingWatermark && !nowEditing;
    _wasEditingWatermark = nowEditing;
    if (exitedExternally) {
      _broadcastLocal();
    }
  }

  // ------------------------- Getters -------------------------

  NaiGeneratedImage? get selectedImage => _selectedImage;
  bool get isViewingGeneratingPreview => _isViewingGeneratingPreview;
  bool get hasUnseenLatest => _hasUnseenLatest;
  bool get isViewingLatest =>
      gallery.isEmpty ||
      _selectedImage == null ||
      _selectedImage?.id == gallery.first.id;
  List<NaiGeneratedImage> get gallery => _softDeletedImageIds.isEmpty
      ? _repository.history
      : _repository.history
            .where((img) => !_softDeletedImageIds.contains(img.id))
            .toList(growable: false);

  /// 历史大图完整字节缓存通知器：避免大图加载逐帧触发 notifyListeners() 全局重建
  ValueNotifier<Map<String, Uint8List>> get imageBytesNotifier =>
      _repository.imageBytesNotifier;

  /// 历史缩略图受控 LRU 缓存通知器：供可见缩略图按需刷新，避免全局重建。
  ValueNotifier<Map<String, Uint8List>> get thumbnailBytesNotifier =>
      _repository.thumbnailBytesNotifier;

  bool get stripMetadata => _host.config.stripMetadata;
  bool get enableWatermark => _host.config.enableWatermark;
  bool get autoSaveImages => _host.config.autoSaveImages;
  bool get keepOriginalImage => _host.config.keepOriginalImage;
  WatermarkConfig get watermarkConfig => _host.config.watermarkConfig;
  bool get isEditingWatermarkPosition => _canvasMode.isEditingWatermark;

  // ------------------------- 内部广播 -------------------------

  void _broadcastLocal() {
    notifyListeners();
  }

  // ------------------------- 字节缓存与按需加载 -------------------------

  Uint8List? getImageBytes(NaiGeneratedImage image) {
    if (image.bytes.isNotEmpty) return image.bytes;
    if (_selectedImage?.id == image.id && _selectedImage!.bytes.isNotEmpty) {
      return _selectedImage!.bytes;
    }
    final pinnedInpaint = _host.pinnedInpaintSourceImage;
    if (pinnedInpaint?.id == image.id && pinnedInpaint!.bytes.isNotEmpty) {
      return pinnedInpaint.bytes;
    }
    return imageBytesNotifier.value[image.id];
  }

  /// 同步读取受控 LRU 缩略图或未落盘内联缩略图字节。
  Uint8List? getThumbnailBytes(NaiGeneratedImage image) =>
      _repository.getThumbnailBytes(image);

  /// 按需异步加载单张可见缩略图字节并写入受控 LRU 缓存。
  Future<Uint8List?> ensureThumbnailLoaded(NaiGeneratedImage image) {
    final existing = getThumbnailBytes(image);
    if (existing != null) return Future.value(existing);
    return _repository.loadThumbnailBytes(
      image,
      saveDir: _host.config.saveDirectory,
    );
  }

  /// 唯一的共享缓存由仓储按张数与字节预算治理；当前查看/修复源图单独固定驻留。
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) async {
    final pinned = getImageBytes(image);
    if (pinned != null) return pinned;
    final loaded = await _repository.loadHistoryImageBytes(image);
    if (loaded != null && loaded.isNotEmpty) {
      if (_selectedImage?.id == image.id) {
        _selectedImage = _selectedImage!.copyWith(bytes: loaded);
      }
      _host.hydratePinnedInpaintSourceBytes(image.id, loaded);
    }
    return loaded;
  }

  // ------------------------- 选图与历史图库 -------------------------

  /// 同步“当前是否聚焦于顶部流式生图预览卡片”的状态。
  void setViewingGeneratingPreview(bool value, {bool notify = true}) {
    if (_isViewingGeneratingPreview == value) return;
    _isViewingGeneratingPreview = value;
    if (notify) {
      _broadcastLocal();
    }
  }

  /// 生成过程中将画板与历史侧栏的选择焦点切回顶部的流式预览卡片。
  void selectGeneratingPreview() {
    setViewingGeneratingPreview(true);
  }

  /// 内部静默切换选中图（供大画布、超分与工具装配等协同路径调用）
  void setSelectedImageQuietly(NaiGeneratedImage? image) {
    _isViewingGeneratingPreview = false;
    _selectedImage = image;
    selectedImageIdNotifier.value = image?.id;
  }

  /// 启动/恢复历史后若当前尚未选中任何图，则自动聚焦最新一张并触发按需加载与自适应取色。
  void selectInitialHistoryImageIfEmpty() {
    if (gallery.isNotEmpty && _selectedImage == null) {
      _selectedImage = gallery.first;
      selectedImageIdNotifier.value = _selectedImage?.id;
      if (_selectedImage!.displayFilePath == null) {
        unawaited(ensureImageLoaded(_selectedImage!));
      }
      scheduleAdaptiveAccent(_selectedImage!);
    }
    _broadcastLocal();
  }

  /// 后台缩略图渐进解码回调
  void notifyHistoryThumbnails() {
    _broadcastLocal();
  }

  /// 生成完成后统一落图 (手动生成、ComfyUI、局部修复、RTX 放大与 Agent 工具共用)。
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
    bool notify = true,
    String? generationSource,
    bool recordStat = true,
  }) {
    _isViewingGeneratingPreview = false;
    if (recordStat && !image.isImportedReference) {
      _host.recordImageGeneration(image, source: generationSource);
    }
    if (wasViewingLatest || _selectedImage == null) {
      _selectedImage = image;
      selectedImageIdNotifier.value = image.id;
      scheduleAdaptiveAccent(image);
      _hasUnseenLatest = false;
    } else {
      _hasUnseenLatest = true;
    }
    _host.setStatusMessage(
      image.isUnsaved
          ? _host.l10n.vmGenDoneUnsaved
          : _host.l10n.vmGenDoneSavedTo(
              image.localFilePath ?? _host.l10n.vmGenLocalPath,
            ),
    );
    if (notify) {
      _broadcastLocal();
    }
  }

  /// 选择画板当前查看的图片
  void selectImage(NaiGeneratedImage image) {
    _isViewingGeneratingPreview = false;
    _selectedImage = image;
    selectedImageIdNotifier.value = image.id;
    // 已落盘图片由 FileImage 直接流式解码，不再急切读完整 PNG 字节进 Dart 堆
    if (image.displayFilePath == null && image.bytes.isEmpty) {
      unawaited(ensureImageLoaded(image));
    }
    scheduleAdaptiveAccent(image);
    if (gallery.isNotEmpty && image.id == gallery.first.id) {
      _hasUnseenLatest = false;
    }
    // 批注模式下不重置大画布：
    // 重置会清空用户手工摆放的参考图、便利贴与连线布局
    _broadcastLocal();
  }

  /// 快速查看最新生成的图片并消除提示气泡
  void selectLatestImage() {
    if (gallery.isNotEmpty) {
      _isViewingGeneratingPreview = false;
      _selectedImage = gallery.first;
      selectedImageIdNotifier.value = _selectedImage?.id;
      if (_selectedImage!.displayFilePath == null &&
          _selectedImage!.bytes.isEmpty) {
        unawaited(ensureImageLoaded(gallery.first));
      }
      scheduleAdaptiveAccent(gallery.first);
      _hasUnseenLatest = false;
      _broadcastLocal();
    }
  }

  /// 关闭新图片提示气泡
  void dismissUnseenBanner() {
    _hasUnseenLatest = false;
    _broadcastLocal();
  }

  /// 软删除历史记录中的单张图片（用于限时撤回弹窗；到期前不删磁盘与大画布节点）
  ({String? previousSelectedId})? softDeleteImageFromHistory(String imageId) {
    final currentGallery = gallery;
    final deletedIndex = currentGallery.indexWhere((img) => img.id == imageId);
    if (deletedIndex < 0) return null;

    final previousSelectedId = _selectedImage?.id;
    final wasSelected = previousSelectedId == imageId;
    _softDeletedImageIds.add(imageId);

    final remaining = gallery;
    if (wasSelected) {
      if (remaining.isNotEmpty) {
        final nextIndex = deletedIndex < remaining.length
            ? deletedIndex
            : remaining.length - 1;
        _selectedImage = remaining[nextIndex];
        selectedImageIdNotifier.value = _selectedImage?.id;
        unawaited(ensureImageLoaded(_selectedImage!));
        scheduleAdaptiveAccent(_selectedImage!);
      } else {
        _selectedImage = null;
        selectedImageIdNotifier.value = null;
      }
    }

    if (remaining.isEmpty ||
        (_selectedImage != null && _selectedImage!.id == remaining.first.id)) {
      _hasUnseenLatest = false;
    }
    _broadcastLocal();
    return (previousSelectedId: previousSelectedId);
  }

  /// 撤回软删除的单张历史图片
  void restoreSoftDeletedImage(String imageId, {String? previousSelectedId}) {
    if (!_softDeletedImageIds.remove(imageId)) return;
    if (previousSelectedId == imageId || _selectedImage == null) {
      for (final img in _repository.history) {
        if (img.id == imageId) {
          _isViewingGeneratingPreview = false;
          _selectedImage = img;
          selectedImageIdNotifier.value = img.id;
          unawaited(ensureImageLoaded(img));
          scheduleAdaptiveAccent(img);
          break;
        }
      }
    }
    _broadcastLocal();
  }

  /// 提交软删除的单张历史图片（真正从仓库、磁盘与大画布移除）
  Future<void> commitSoftDeletedImage(String imageId) async {
    if (!_softDeletedImageIds.remove(imageId)) return;
    await deleteImageFromHistory(imageId);
  }

  /// 从历史记录中删除单张图片并同步持久化
  Future<void> deleteImageFromHistory(String imageId) async {
    final deletedIndex = gallery.indexWhere((img) => img.id == imageId);
    if (deletedIndex < 0) return;

    final wasSelected = _selectedImage?.id == imageId;
    await _repository.deleteImage(
      imageId: imageId,
      saveDir: _host.config.saveDirectory,
      enablePersistence: _host.config.enableImagePersistence,
      maxImages: _host.config.maxPersistentImages,
    );

    if (wasSelected) {
      if (gallery.isNotEmpty) {
        final nextIndex = deletedIndex < gallery.length
            ? deletedIndex
            : gallery.length - 1;
        _selectedImage = gallery[nextIndex];
        unawaited(ensureImageLoaded(_selectedImage!));
        scheduleAdaptiveAccent(_selectedImage!);
      } else {
        _selectedImage = null;
      }
    }

    if (gallery.isEmpty ||
        (_selectedImage != null && _selectedImage!.id == gallery.first.id)) {
      _hasUnseenLatest = false;
    }

    // 同步大画布节点 (若大画布已加载)：主图节点替换为新选中图，其余删除
    _host.pruneBoardHistoryNodes({imageId}, mainReplacement: _selectedImage);

    _host.setStatusMessage(_host.l10n.vmHistoryDeleted);
    _broadcastLocal();
  }

  /// 一键清空全部历史图片 (右键菜单)：删除本地文件与持久化索引，
  /// 同步移除大画布上来自历史的图片节点 (保留外部导入的参考卡片与自由便利贴，
  /// 指向已删节点的连线/便签连接同步解绑)
  Future<void> clearImageHistory() async {
    if (gallery.isEmpty) return;

    final historyIds = gallery.map((img) => img.id).toSet();
    await _repository.clearAllHistory(
      saveDir: _host.config.saveDirectory,
      enablePersistence: _host.config.enableImagePersistence,
      autoSave: _host.config.autoSaveImages,
    );

    _selectedImage = null;
    _hasUnseenLatest = false;

    _host.pruneBoardHistoryNodes(historyIds);

    _host.setStatusMessage(_host.l10n.vmHistoryCleared);
    _broadcastLocal();
  }

  // ------------------------- 自适应取色 -------------------------

  /// 清空自适应取色去重缓存（强调色模式/方案切换时重取当前选中图）
  void resetAdaptiveAccentCache() {
    _appliedAccentImageId = null;
    _inFlightAccentImageId = null;
    _accentDebounceTimer?.cancel();
    _accentDebounceTimer = null;
    _accentExtractGuard.invalidate();
    final current = _selectedImage;
    if (current != null) {
      scheduleAdaptiveAccent(current);
    }
  }

  /// 自适应取色：后台提取指定图片主色并注入主题强调色 (350ms 防抖 + 优先缩略图)
  ///
  /// 仅 accentMode == adaptive 时生效；区分“已成功应用主色的图片”与“在途取色图片”，
  /// 快速滑停多张图时取消前一次任务；优先读取轻量缩略图字节避免加载数 MB 原图。
  void scheduleAdaptiveAccent(NaiGeneratedImage image) {
    if (!isAlive) return;
    if (_host.config.accentMode != AppAccentMode.adaptive) return;
    if (_appliedAccentImageId == image.id) {
      _accentDebounceTimer?.cancel();
      _accentDebounceTimer = null;
      _inFlightAccentImageId = null;
      _accentExtractGuard.invalidate();
      return;
    }
    if (_inFlightAccentImageId == image.id) return;
    _accentDebounceTimer?.cancel();
    final token = _accentExtractGuard.next();
    _inFlightAccentImageId = image.id;
    _accentDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      _accentDebounceTimer = null;
      if (!isAlive ||
          !_accentExtractGuard.isCurrent(token) ||
          _host.config.accentMode != AppAccentMode.adaptive ||
          _selectedImage?.id != image.id) {
        if (_accentExtractGuard.isCurrent(token)) {
          _inFlightAccentImageId = null;
        }
        return;
      }
      unawaited(() async {
        try {
          final thumb =
              getThumbnailBytes(image) ?? await ensureThumbnailLoaded(image);
          final bytes = (thumb != null && thumb.isNotEmpty)
              ? thumb
              : (image.bytes.isNotEmpty
                    ? image.bytes
                    : (await ensureImageLoaded(image) ?? Uint8List(0)));
          if (!isAlive ||
              !_accentExtractGuard.isCurrent(token) ||
              _host.config.accentMode != AppAccentMode.adaptive ||
              _selectedImage?.id != image.id) {
            return;
          }
          if (bytes.isEmpty) return;
          final palette = await _paletteService.extract(
            bytes,
            cacheKey: image.id,
          );
          if (palette == null) return;
          if (!isAlive ||
              !_accentExtractGuard.isCurrent(token) ||
              _host.config.accentMode != AppAccentMode.adaptive ||
              _selectedImage?.id != image.id) {
            return;
          }
          _accentController.applyAdaptiveSeed(Color(palette.seed));
          _appliedAccentImageId = image.id;
        } catch (e, st) {
          // 取色失败静默降级：保持当前主题不变
          DiagnosticLogger.logError(
            scope: 'CanvasGalleryController',
            operation: 'extractAdaptivePalette',
            error: e,
            stackTrace: st,
          );
        } finally {
          if (_accentExtractGuard.isCurrent(token)) {
            _inFlightAccentImageId = null;
          }
        }
      }());
    });
  }

  /// 将指定色设为手动主题强调色种子 (调色盘面板调用，立即生效并落盘)
  void setManualAccentSeed(Color seed) {
    unawaited(
      _host.updateConfig(
        _host.config.copyWith(
          accentMode: AppAccentMode.manual,
          accentSeedColor: seedColorText(seed.toARGB32()),
        ),
      ),
    );
  }

  // ------------------------- 元数据与水印设置 -------------------------

  /// 全局配置变更时同步水印通知器
  void syncWatermarkFromConfig(WatermarkConfig config) {
    if (!isAlive) return;
    if (watermarkNotifier.value != config) {
      watermarkNotifier.value = config;
    }
  }

  void setEditingWatermarkPosition(bool editing) {
    if (!isAlive || isEditingWatermarkPosition == editing) return;
    _wasEditingWatermark = editing;
    if (editing) {
      _canvasMode.enter(CanvasInteractionMode.watermarkPosition);
    } else {
      _canvasMode.exit(CanvasInteractionMode.watermarkPosition);
    }
    _broadcastLocal();
  }

  void setStripMetadata(bool value) {
    if (_host.config.stripMetadata == value) return;
    _host.replaceConfigInMemory(_host.config.copyWith(stripMetadata: value));
    _broadcastLocal();
    _host.debounceSaveConfig();
  }

  void setEnableWatermark(bool value) {
    if (_host.config.enableWatermark == value) return;
    _host.replaceConfigInMemory(_host.config.copyWith(enableWatermark: value));
    _broadcastLocal();
    _host.debounceSaveConfig();
  }

  void setKeepOriginalImage(bool value) {
    if (_host.config.keepOriginalImage == value) return;
    _host.replaceConfigInMemory(
      _host.config.copyWith(keepOriginalImage: value),
    );
    _broadcastLocal();
    _host.debounceSaveConfig();
  }

  void updateWatermarkConfig(WatermarkConfig watermarkConfig) {
    _host.replaceConfigInMemory(
      _host.config.copyWith(watermarkConfig: watermarkConfig),
    );
    watermarkNotifier.value = watermarkConfig;
    _host.debounceSaveConfig();
  }

  /// 基于当前画板图像智能计算低信息区域水印位置并应用到配置
  ///
  /// 返回是否成功 (画板无图或解析失败时返回 false)。
  Future<bool> applySmartWatermarkPosition() async {
    final source =
        _selectedImage ?? (gallery.isNotEmpty ? gallery.first : null);
    if (source == null) return false;
    final bytes = await ensureImageLoaded(source) ?? source.bytes;
    if (bytes.isEmpty) return false;
    final config = _host.config.watermarkConfig;
    try {
      final (
        posX,
        posY,
      ) = await WatermarkService.findLowInformationPositionAsync(
        bytes,
        scalePercent: config.scalePercent,
        marginPercent: config.marginPercent,
        watermarkBytes: config.imageBytes,
      );
      updateWatermarkConfig(config.copyWith(posX: posX, posY: posY));
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------- 保存 / 导出 / 外部导入 -------------------------

  /// 从点击（包括挑选目录）到写入结束都持有该 ID，异常和取消也会释放。
  Future<T?> runImageSave<T>(String imageId, Future<T> Function() save) async {
    if (!isAlive || savingImageIdsNotifier.value.contains(imageId)) {
      return null;
    }
    savingImageIdsNotifier.value = {...savingImageIdsNotifier.value, imageId};
    try {
      return await save();
    } finally {
      if (isAlive) {
        savingImageIdsNotifier.value = {...savingImageIdsNotifier.value}
          ..remove(imageId);
      }
    }
  }

  Future<bool> saveCurrentImageToDisk({String? customDir}) async {
    final image = _selectedImage;
    return image != null &&
        await saveImageToDisk(image, customDir: customDir) != null;
  }

  /// 仓储把一次导出产生的字节同时交给本地目录和图库。返回本次保存的路径，
  /// 不依赖异步操作结束时的画板选图。
  Future<String?> saveImageToDisk(
    NaiGeneratedImage image, {
    String? customDir,
  }) => runImageSave<String?>(image.id, () async {
    if (!image.isUnsaved) return null;
    final config = _host.config;
    final targetDir = (customDir != null && customDir.isNotEmpty)
        ? customDir
        : config.saveDirectory;
    if (targetDir.isEmpty) {
      _host.reportError(
        _host.l10n.vmGenNoSaveDir,
        source: AppNoticeSource.generation,
      );
      return null;
    }

    try {
      final saved = await _repository.saveUnsavedImageToDisk(
        imageId: image.id,
        persistence: config.imagePersistenceOptions.copyWith(
          saveDir: targetDir,
        ),
        fallbackBytes: getImageBytes(image),
      );
      if (!isAlive) return null;
      if (saved == null || saved.localFilePath == null) {
        _host.reportError(
          _host.l10n.vmGenSaveFailedNoTarget,
          source: AppNoticeSource.generation,
        );
        return null;
      }
      if (_selectedImage?.id == saved.id) {
        _selectedImage = saved;
      }
      _host.setStatusMessage(_host.l10n.vmGenSavedTo(saved.localFilePath!));
      _broadcastLocal();
      return saved.localFilePath;
    } catch (e) {
      if (isAlive) {
        _host.reportError(
          _host.l10n.vmGenSaveFailed('$e'),
          source: AppNoticeSource.generation,
        );
      }
      return null;
    }
  });

  /// 导出任意图片到指定文件夹 (由原生文件选择器挑选)。
  Future<bool> exportImageToDirectory(
    NaiGeneratedImage image,
    String targetDir,
  ) async {
    if (targetDir.isEmpty) return false;
    try {
      final bytes = await getExportImageBytes(image, raw: false);
      if (bytes.isEmpty) return false;
      final path = await ImageFileStore.writeAsync(
        root: targetDir,
        relativePath: ImageSavePathService.resolve(
          _host.config.imageSaveTemplate,
          ImageSaveContext.fromImage(image),
        ),
        bytes: bytes,
      );
      _host.setStatusMessage(_host.l10n.vmGenSavedTo(path));
      _broadcastLocal();
      return true;
    } catch (e) {
      _host.reportError(
        _host.l10n.vmGenSaveFailed('$e'),
        source: AppNoticeSource.generation,
      );
      return false;
    }
  }

  /// 解析当前命名模板下的导出相对子目录 (空 = 模板未分目录)，
  /// 供安卓 MediaStore 图库导出拼 Pictures/subDir 使用。
  String resolveExportSubDir(NaiGeneratedImage image) {
    final relative = ImageSavePathService.resolve(
      _host.config.imageSaveTemplate,
      ImageSaveContext.fromImage(image),
    );
    return p.dirname(relative);
  }

  String resolveExportFileName(NaiGeneratedImage image) => p.basename(
    ImageSavePathService.resolve(
      _host.config.imageSaveTemplate,
      ImageSaveContext.fromImage(image),
    ),
  );

  /// 获取用于导出/复制的图像字节 (根据全局设置决定是否去元数据或添加水印)
  Future<Uint8List> getExportImageBytes(
    NaiGeneratedImage image, {
    bool raw = false,
  }) async {
    final config = _host.config;
    final bytes = await ensureImageLoaded(image) ?? image.bytes;
    if (bytes.isEmpty) return bytes;
    if (!raw) {
      final exported = await WatermarkService.processExportImage(
        rawBytes: bytes,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
      );
      // 需要脱敏或已重编码时，跳过原先会被丢弃的整图元数据写入。
      if (config.stripMetadata || !identical(exported, bytes)) return exported;
    }
    if (image.isImportedReference) return bytes;
    return ImageMetadataService.embedNovelAiMetadata(
      pngBytes: bytes,
      params: image.params,
      seed: image.seed,
    );
  }

  /// 将外部图片直接放入工作台主画板与历史记录 (不修改图片像素，供直接加水印、导出、超分或调色盘)
  Future<NaiGeneratedImage?> importImageToCanvas(
    Uint8List bytes, {
    String? fileName,
  }) async {
    if (bytes.isEmpty) return null;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (!isAlive) return null;

    final imported = await _repository.importImageToCanvas(
      bytes: bytes,
      width: dims?.width ?? 1024,
      height: dims?.height ?? 1024,
      saveDir: _host.config.saveDirectory,
      originalFileName: fileName,
      enablePersistence: _host.config.enableImagePersistence,
      maxImages: _host.config.maxPersistentImages,
    );
    if (!isAlive) return null;

    _canvasMode.exit(CanvasInteractionMode.boardAnnotation);
    if (_host.activeSidebarTab == StudioSidebarTab.inpaint) {
      _host.exitInpaintModeQuietly();
    }
    applyGeneratedImage(imported, wasViewingLatest: true);
    return imported;
  }

  // ------------------------- 画板/元数据/剪贴板/图库服务门面 -------------------------

  Future<ImagePalette?> extractPalette(Uint8List bytes, {String? cacheKey}) =>
      _paletteService.extract(bytes, cacheKey: cacheKey);

  Future<(Uint8List?, String?)> readClipboardImage() =>
      ImageMetadataService.readClipboardImageAsync();

  Future<ImageMetadataResult?> parseImageMetadata(Uint8List bytes) =>
      ImageMetadataService.parseMetadataAsync(bytes);

  Future<String?> extractBlindWatermark(Uint8List bytes) =>
      WatermarkService.extractBlindWatermarkAsync(bytes);

  bool get isMediaStoreSupported => _mediaStoreService.isSupported;

  Future<void> copyImageToAndroidClipboard(Uint8List bytes) =>
      _mediaStoreService.copyImageToClipboard(bytes);

  Future<String> saveImageToAndroidDirectory(
    Uint8List bytes,
    String treeUri,
    String relativePath,
  ) => _mediaStoreService.saveImageToDirectory(bytes, treeUri, relativePath);

  Future<String> saveImageToAndroidGallery(
    Uint8List bytes,
    String fileName, {
    required String subDir,
  }) => _mediaStoreService.saveImage(bytes, fileName, subDir: subDir);

  @override
  void dispose() {
    markDisposed();
    _accentExtractGuard.invalidate();
    _accentDebounceTimer?.cancel();
    _accentDebounceTimer = null;
    _inFlightAccentImageId = null;
    _canvasMode.removeListener(_onCanvasModeChanged);
    if (_ownsCanvasMode) {
      _canvasMode.dispose();
    }
    selectedImageIdNotifier.dispose();
    savingImageIdsNotifier.dispose();
    watermarkNotifier.dispose();
    super.dispose();
  }
}

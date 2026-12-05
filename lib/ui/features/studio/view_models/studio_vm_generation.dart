part of 'studio_view_model.dart';

/// 生图 / 超分 / 实时预览 / 账号信息
mixin _StudioGenerationMixin on _StudioCore {
  /// 生成完成后统一落图 (手动生成与 Agent 工具共用)。
  ///
  /// [wasViewingLatest] 由调用方决定取值时机：手动生图与 Agent 工具
  /// (经 onBeforeGenerate 回调) 都在发起前捕获，但完成时会叠加当时的
  /// 实时 isViewingLatest (用户生成期间滚回顶部看预览时视为正在看最新，
  /// 避免画面已跳到新图却残留“有新图”横幅与旧选中框)。
  @override
  void _applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  }) {
    if (wasViewingLatest) {
      _selectedImage = image;
      _scheduleAdaptiveAccent(image);
      _hasUnseenLatest = false;
    } else {
      _hasUnseenLatest = true;
    }
    _statusMessage = image.isUnsaved
        ? vmL10n.vmGenDoneUnsaved
        : vmL10n.vmGenDoneSavedTo(image.localFilePath ?? vmL10n.vmGenLocalPath);
  }

  /// 手动保存当前选中的未保存 (缓存) 图片到本地存储目录 (可指定自定义目录)。
  ///
  /// 自动保存关闭时画板右下角保存按钮调用；按全局导出设置处理元数据与
  /// 水印后落盘，删除旧缓存文件。返回是否保存成功。
  @override
  Future<bool> saveCurrentImageToDisk({String? customDir}) async {
    final image = _selectedImage;
    if (image == null || !image.isUnsaved) return false;

    await ensureImageLoaded(image);

    final targetDir = (customDir != null && customDir.isNotEmpty)
        ? customDir
        : _config.saveDirectory;
    if (targetDir.isEmpty) {
      reportError(vmL10n.vmGenNoSaveDir, source: AppNoticeSource.generation);
      return false;
    }

    try {
      final saved = await _repository.saveUnsavedImageToDisk(
        imageId: image.id,
        imageSaveTemplate: _config.imageSaveTemplate,
        saveDir: targetDir,
        enablePersistence: _config.enableImagePersistence,
        maxImages: _config.maxPersistentImages,
        stripMetadata: _config.stripMetadata,
        enableWatermark: _config.enableWatermark,
        keepOriginalImage: _config.keepOriginalImage,
        watermarkConfig: _config.watermarkConfig,
        watermarkBytes: _config.watermarkConfig.imageBytes,
      );
      if (saved == null) {
        reportError(
          vmL10n.vmGenSaveFailedNoTarget,
          source: AppNoticeSource.generation,
        );
        return false;
      }
      if (_selectedImage?.id == saved.id) {
        _selectedImage = saved;
      }
      _statusMessage = vmL10n.vmGenSavedTo(saved.localFilePath!);
      notifyListeners();
      return true;
    } catch (e) {
      reportError(
        vmL10n.vmGenSaveFailed('$e'),
        source: AppNoticeSource.generation,
      );
      return false;
    }
  }

  /// 导出任意图片到指定文件夹 (由原生文件选择器挑选)。
  ///
  /// 与常规导出共用命名单一事实源 (ImageSavePathService) 与无覆盖落盘
  /// (ImageFileStore)：遵守全局命名模板与分目录、不覆盖同名文件、不改写图片自身状态。
  @override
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
          _config.imageSaveTemplate,
          ImageSaveContext.fromImage(image),
        ),
        bytes: bytes,
      );
      _statusMessage = vmL10n.vmGenSavedTo(path);
      notifyListeners();
      return true;
    } catch (e) {
      reportError(
        vmL10n.vmGenSaveFailed('$e'),
        source: AppNoticeSource.generation,
      );
      return false;
    }
  }

  /// 解析当前命名模板下的导出相对子目录 (空 = 模板未分目录)，
  /// 供安卓 MediaStore 图库导出拼 Pictures/subDir 使用。
  @override
  String resolveExportSubDir(NaiGeneratedImage image) {
    final relative = ImageSavePathService.resolve(
      _config.imageSaveTemplate,
      ImageSaveContext.fromImage(image),
    );
    return p.dirname(relative);
  }

  @override
  String resolveExportFileName(NaiGeneratedImage image) => p.basename(
    ImageSavePathService.resolve(
      _config.imageSaveTemplate,
      ImageSaveContext.fromImage(image),
    ),
  );

  /// 强行中止当前正在执行的生图流
  Future<void> abortGeneration() async {
    if (!_isGenerating) return;
    if (_isRtxUpscaling) {
      _repository.cancelRtxUpscale();
      return;
    }
    // ComfyUI 模式：置中止标记，由轮询循环自行收尾
    if (isComfyUiMode) {
      _requestComfyAbort();
      return;
    }
    await _generationSubscription?.cancel();
    _generationSubscription = null;
    _isGenerating = false;
    _liveProgressController.clear();
    _statusMessage = vmL10n.vmGenAborted;
    notifyListeners();
  }

  /// 手动快速生图 (使用左侧面板参数，支持实时流式去噪步数预览)
  @override
  Future<void> generateImage() async {
    if (_params.prompt.trim().isEmpty) {
      reportError(vmL10n.vmGenEmptyPrompt, source: AppNoticeSource.generation);
      return;
    }

    // ComfyUI 模式：改走 PromptToolkit AI Bridge 驱动流水线
    if (isComfyUiMode) {
      await generateImageViaComfyUi();
      return;
    }

    if (_config.novelAiKey.trim().isEmpty) {
      reportError(vmL10n.vmGenNoApiKey, source: AppNoticeSource.generation);
      return;
    }

    // 用户手动生图不再弹付费确认：生成坞按钮已实时显示预计点数
    // (需点数/生成图片 (N Anlas) 警示色)，足够的 UI 提醒已前置；
    // 点数消耗申请卡片只保留给 Agent (模型主动调用生图工具) 场景。
    if (_accountInfo == null) {
      await refreshAccountInfo();
    }

    final wasViewingLatest = isViewingLatest;

    // 种子生成控制：生图前变更种子 (若 timing == before)
    if (_params.seedTiming == NaiSeedTiming.before) {
      _applySeedMutationBefore();
    }

    // 生图前预先编码尚未缓存的 V4/V4.5 Vibe，并写回内存缓存以供后续复用
    if (!await ensurePendingVibesEncoded()) {
      return;
    }

    _isGenerating = true;
    _liveProgressController.begin(_params.effectiveSteps, DateTime.now());
    _errorMessage = null;
    _statusMessage = vmL10n.vmGenRequesting(
      _params.width,
      _params.height,
      _params.effectiveSteps,
    );
    notifyListeners();

    if (_config.enableStreamPreview) {
      final completer = Completer<void>();
      try {
        final stream = _repository.generateStream(
          apiKey: _config.novelAiKey,
          params: _params,
          saveDir: _config.saveDirectory,
          enablePersistence: _config.enableImagePersistence,
          maxImages: _config.maxPersistentImages,
          stripMetadata: _config.stripMetadata,
          enableWatermark: _config.enableWatermark,
          keepOriginalImage: _config.keepOriginalImage,
          watermarkConfig: _config.watermarkConfig,
          watermarkBytes: _config.watermarkConfig.imageBytes,
          autoSave: _config.autoSaveImages,
          imageSaveTemplate: _config.imageSaveTemplate,
        );

        _generationSubscription = stream.listen(
          (progress) {
            if (progress.errorMessage != null &&
                progress.errorMessage!.isNotEmpty) {
              reportError(
                progress.errorMessage!,
                source: AppNoticeSource.generation,
              );
              return;
            }

            if (progress.isFinal) {
              final newImage = progress.generatedImage;
              if (newImage != null) {
                _applyGeneratedImage(
                  newImage,
                  // 发起前在看最新，或生成期间已滚回顶部看预览，都视为正在看最新
                  wasViewingLatest: wasViewingLatest || isViewingLatest,
                );
                // 种子生成控制：生图后变更种子 (若 timing == after)
                if (_params.seedTiming == NaiSeedTiming.after) {
                  _applySeedMutationAfter(newImage.seed);
                }
              }
              _liveProgressController.complete();
              notifyListeners();
            } else {
              // 中间去噪帧：只驱动画板占位卡/历史缩略图/生成熔按钮局部刷新，
              // 不触发全局 notifyListeners()，主工作台零重绘
              _liveProgressController.updateFrame(
                previewBytes: progress.previewImage,
                currentStep: progress.currentStep,
                totalSteps: progress.totalSteps,
                progress: progress.progress,
              );
            }
          },
          onError: (e) {
            reportError(
              vmL10n.vmGenFailed('$e'),
              source: AppNoticeSource.generation,
              notify: false,
            );
            _statusMessage = null;
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );

        await completer.future;
      } catch (e) {
        reportError(
          vmL10n.vmGenFailed('$e'),
          source: AppNoticeSource.generation,
          notify: false,
        );
        _statusMessage = null;
      } finally {
        _generationSubscription = null;
        _isGenerating = false;
        _liveProgressController.clear();
        notifyListeners();
        unawaited(refreshAccountInfo());
      }
    } else {
      try {
        final results = await _repository.generate(
          apiKey: _config.novelAiKey,
          params: _params,
          saveDir: _config.saveDirectory,
          enablePersistence: _config.enableImagePersistence,
          maxImages: _config.maxPersistentImages,
          stripMetadata: _config.stripMetadata,
          enableWatermark: _config.enableWatermark,
          keepOriginalImage: _config.keepOriginalImage,
          watermarkConfig: _config.watermarkConfig,
          watermarkBytes: _config.watermarkConfig.imageBytes,
          autoSave: _config.autoSaveImages,
          imageSaveTemplate: _config.imageSaveTemplate,
        );

        if (results.isNotEmpty) {
          _applyGeneratedImage(
            results.first,
            wasViewingLatest: wasViewingLatest || isViewingLatest,
          );
          // 种子生成控制：生图后变更种子 (若 timing == after)
          if (_params.seedTiming == NaiSeedTiming.after) {
            _applySeedMutationAfter(results.first.seed);
          }
        }
      } catch (e) {
        reportError(
          vmL10n.vmGenFailed('$e'),
          source: AppNoticeSource.generation,
          notify: false,
        );
        _statusMessage = null;
      } finally {
        _isGenerating = false;
        _liveProgressController.clear();
        notifyListeners();
        unawaited(refreshAccountInfo());
      }
    }
  }

  /// 生图前根据种子模式更新种子 (当 timing == before 时触发)
  @override
  void _applySeedMutationBefore() {
    switch (_params.seedMode) {
      case NaiSeedMode.random:
        final newSeed = generateRandomSeed();
        _params = _params.copyWith(seed: newSeed);
        break;
      case NaiSeedMode.increase:
        final current = _params.seed;
        final next = current < 0
            ? generateRandomSeed()
            : (current + 1) % 4294967295;
        _params = _params.copyWith(seed: next);
        break;
      case NaiSeedMode.fixed:
        break;
    }
    if (_params.seedMode != NaiSeedMode.fixed) _scheduleParameterSave();
  }

  /// 生图后根据种子模式更新种子 (当 timing == after 时触发)
  @override
  void _applySeedMutationAfter(int generatedSeed) {
    switch (_params.seedMode) {
      case NaiSeedMode.random:
        final nextSeed = generateRandomSeed();
        _params = _params.copyWith(seed: nextSeed);
        break;
      case NaiSeedMode.increase:
        final base = generatedSeed >= 0
            ? generatedSeed
            : (_params.seed >= 0 ? _params.seed : 0);
        final nextSeed = (base + 1) % 4294967295;
        _params = _params.copyWith(seed: nextSeed);
        break;
      case NaiSeedMode.fixed:
        break;
    }
    if (_params.seedMode != NaiSeedMode.fixed) _scheduleParameterSave();
  }

  /// 超分放大当前图片 (官方新超分模型，固定倍率输出)
  @override
  Future<void> upscaleSelected() async {
    if (_selectedImage == null) {
      reportError(
        vmL10n.vmUpscaleNoImage,
        source: AppNoticeSource.generation,
      );
      return;
    }

    if (_config.novelAiKey.trim().isEmpty) {
      reportError(
        vmL10n.vmUpscaleNoApiKey,
        source: AppNoticeSource.generation,
      );
      return;
    }

    // 官方超分按输入面积分档计费；用户手动超分不弹付费确认，
    // 画板操作条与账号栏已展示点数信息，付费确认卡片只保留给 Agent 场景。

    _isGenerating = true;
    _errorMessage = null;
    _statusMessage = vmL10n.vmUpscaleRunning;
    notifyListeners();

    try {
      final loaded = await ensureImageLoaded(_selectedImage!);
      if (loaded != null && _selectedImage!.bytes.isEmpty) {
        _selectedImage = _selectedImage!.copyWith(bytes: loaded);
      }
      final upscaled = await _repository.upscale(
        apiKey: _config.novelAiKey,
        sourceImage: _selectedImage!,
        saveDir: _config.saveDirectory,
        enablePersistence: _config.enableImagePersistence,
        maxImages: _config.maxPersistentImages,
        stripMetadata: _config.stripMetadata,
        enableWatermark: _config.enableWatermark,
        keepOriginalImage: _config.keepOriginalImage,
        watermarkConfig: _config.watermarkConfig,
        watermarkBytes: _config.watermarkConfig.imageBytes,
        autoSave: _config.autoSaveImages,
        imageSaveTemplate: _config.imageSaveTemplate,
      );
      _selectedImage = upscaled;
      _statusMessage = upscaled.isUnsaved
          ? vmL10n.vmUpscaleDoneUnsaved(
              upscaled.params.width,
              upscaled.params.height,
            )
          : vmL10n.vmUpscaleDone(upscaled.params.width, upscaled.params.height);
    } catch (e) {
      reportError(
        vmL10n.vmUpscaleFailed('$e'),
        source: AppNoticeSource.generation,
        notify: false,
      );
      _statusMessage = null;
    } finally {
      _isGenerating = false;
      notifyListeners();
      unawaited(refreshAccountInfo());
    }
  }

  /// Windows 本地 RTX 放大：冻结菜单目标，不读取执行期间切换的选中图。
  Future<void> _upscaleRtxImage(NaiGeneratedImage image) async {
    if (_isGenerating || _rtxDisposed || !supportsRtxUpscale) return;
    _isGenerating = true;
    _isRtxUpscaling = true;
    _errorMessage = null;
    _statusMessage = vmL10n.vmUpscaleRunning;
    notifyListeners();
    // 配置也取快照，避免处理期间切换目录造成混用。
    final config = _config;
    try {
      final result = await _repository.upscale(
        apiKey: '',
        rtxScale: config.rtxUpscaleScale,
        sourceImage: image,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
      );
      if (_rtxDisposed) return;
      _applyGeneratedImage(result, wasViewingLatest: true);
      _statusMessage = result.isUnsaved
          ? vmL10n.vmUpscaleDoneUnsaved(
              result.params.width,
              result.params.height,
            )
          : vmL10n.vmUpscaleDone(result.params.width, result.params.height);
    } on RtxUpscaleException catch (e) {
      if (_rtxDisposed) return;
      if (e.cancelled) {
        _statusMessage = vmL10n.vmGenAborted;
      } else {
        reportError(
          vmL10n.vmUpscaleFailed('$e'),
          source: AppNoticeSource.generation,
          notify: false,
        );
        _statusMessage = null;
      }
    } catch (e) {
      if (_rtxDisposed) return;
      reportError(
        vmL10n.vmUpscaleFailed('$e'),
        source: AppNoticeSource.generation,
        notify: false,
      );
      _statusMessage = null;
    } finally {
      _isRtxUpscaling = false;
      _isGenerating = false;
      if (!_rtxDisposed) notifyListeners();
    }
  }

  /// 将外部图片直接放入工作台主画板与历史记录 (不修改图片像素，供直接加水印、导出、超分或调色盘)
  Future<NaiGeneratedImage?> importImageToCanvas(
    Uint8List bytes, {
    String? fileName,
  }) async {
    if (bytes.isEmpty) return null;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (_disposed) return null;

    final imported = await _repository.importImageToCanvas(
      bytes: bytes,
      width: dims?.width ?? 1024,
      height: dims?.height ?? 1024,
      saveDir: _config.saveDirectory,
      originalFileName: fileName,
      enablePersistence: _config.enableImagePersistence,
      maxImages: _config.maxPersistentImages,
    );
    if (_disposed) return null;

    if (board.isAnnotatingImage) {
      board.exitAnnotatingModeQuietly();
    }
    if (_activeSidebarTab == StudioSidebarTab.inpaint) {
      exitInpaintMode(expandSidebar: false);
    }
    _applyGeneratedImage(imported, wasViewingLatest: true);
    notifyListeners();
    return imported;
  }

  /// 获取用于导出/复制的图像字节 (根据全局设置决定是否去元数据或添加水印)
  @override
  Future<Uint8List> getExportImageBytes(
    NaiGeneratedImage image, {
    bool raw = false,
  }) async {
    final bytes = await ensureImageLoaded(image) ?? image.bytes;
    final rawBytes = image.isImportedReference
        ? bytes
        : ImageMetadataService.embedNovelAiMetadata(
            pngBytes: bytes,
            params: image.params,
            seed: image.seed,
          );
    if (raw) return rawBytes;

    return WatermarkService.processExportImage(
      rawBytes: rawBytes,
      stripMetadata: _config.stripMetadata,
      enableWatermark: _config.enableWatermark,
      watermarkConfig: _config.watermarkConfig,
      watermarkBytes: _config.watermarkConfig.imageBytes,
    );
  }

  /// 刷新账号与体力信息
  @override
  Future<void> refreshAccountInfo({bool showError = false}) async {
    if (_config.novelAiKey.trim().isEmpty) {
      if (_accountInfo != null) {
        _accountInfo = null;
        notifyListeners();
      }
      return;
    }

    _isLoadingAccount = true;
    notifyListeners();

    try {
      _accountInfo = await _repository.fetchAccountInfo(
        apiKey: _config.novelAiKey,
      );
    } catch (e) {
      if (showError) {
        _accountInfo = null;
        reportError(
          vmL10n.vmAccountRefreshFailed('$e'),
          source: AppNoticeSource.account,
          notify: false,
        );
      }
    } finally {
      _isLoadingAccount = false;
      notifyListeners();
    }
  }
}

part of 'studio_view_model.dart';

/// 生图 / 超分 / 实时预览 / 账号信息
mixin _StudioGenerationMixin on _StudioCore {
  /// 强行中止当前正在执行的生图流
  Future<void> abortGeneration() async {
    if (!_isGenerating) return;
    if (_isRtxUpscaling) {
      _repository.cancelRtxUpscale();
      return;
    }
    // ComfyUI 模式：置中止标记，由轮询循环自行收尾
    if (isComfyUiMode) {
      comfyUi.requestAbort();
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
      await comfyUi.generateImage();
      return;
    }

    if (_config.novelAiKey.trim().isEmpty) {
      reportError(vmL10n.vmGenNoApiKey, source: AppNoticeSource.generation);
      return;
    }

    if (_accountInfo == null) {
      await refreshAccountInfo();
    }

    final wasViewingLatest = canvas.isViewingLatest;

    // 种子生成控制：生图前变更种子 (若 timing == before)
    if (_params.seedTiming == NaiSeedTiming.before) {
      _applySeedMutationBefore();
    }

    // 生图前预先编码尚未缓存的 V4/V4.5 Vibe，并写回内存缓存以供后续复用
    if (!await workbench.ensurePendingVibesEncoded()) {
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
                canvas.applyGeneratedImage(
                  newImage,
                  // 发起前在看最新，或生成期间已滚回顶部看预览，都视为正在看最新
                  wasViewingLatest: wasViewingLatest || canvas.isViewingLatest,
                );
                // 种子生成控制：生图后变更种子 (若 timing == after)
                if (_params.seedTiming == NaiSeedTiming.after) {
                  _applySeedMutationAfter(newImage.seed);
                }
              }
              _liveProgressController.complete();
              notifyListeners();
            } else {
              // 中间去噪帧：只驱动画板占位卡/历史缩略图/生成坞按钮局部刷新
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
          canvas.applyGeneratedImage(
            results.first,
            wasViewingLatest: wasViewingLatest || canvas.isViewingLatest,
          );
          for (final extra in results.skip(1)) {
            recordGeneratedImageStat(extra, source: ImageGenSource.novelai);
          }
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
  void _applySeedMutationBefore() {
    switch (_params.seedMode) {
      case NaiSeedMode.random:
        final newSeed = generateRandomSeed();
        workbench.replaceParamsQuietly(_params.copyWith(seed: newSeed));
        break;
      case NaiSeedMode.increase:
        final current = _params.seed;
        final next = current < 0
            ? generateRandomSeed()
            : (current + 1) % 4294967295;
        workbench.replaceParamsQuietly(_params.copyWith(seed: next));
        break;
      case NaiSeedMode.fixed:
        break;
    }
  }

  /// 生图后根据种子模式更新种子 (当 timing == after 时触发)
  void _applySeedMutationAfter(int generatedSeed) {
    switch (_params.seedMode) {
      case NaiSeedMode.random:
        final nextSeed = generateRandomSeed();
        workbench.replaceParamsQuietly(_params.copyWith(seed: nextSeed));
        break;
      case NaiSeedMode.increase:
        final base = generatedSeed >= 0
            ? generatedSeed
            : (_params.seed >= 0 ? _params.seed : 0);
        final nextSeed = (base + 1) % 4294967295;
        workbench.replaceParamsQuietly(_params.copyWith(seed: nextSeed));
        break;
      case NaiSeedMode.fixed:
        break;
    }
  }

  /// 超分放大当前图片 (官方新超分模型，固定倍率输出)
  @override
  Future<void> upscaleSelected() async {
    final currentSelected = canvas.selectedImage;
    if (currentSelected == null) {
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

    _isGenerating = true;
    _errorMessage = null;
    _statusMessage = vmL10n.vmUpscaleRunning;
    notifyListeners();

    try {
      var source = currentSelected;
      final loaded = await canvas.ensureImageLoaded(source);
      if (loaded != null && source.bytes.isEmpty) {
        source = source.copyWith(bytes: loaded);
        canvas.setSelectedImageQuietly(source);
      }
      final upscaled = await _repository.upscale(
        apiKey: _config.novelAiKey,
        sourceImage: source,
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
      canvas.applyGeneratedImage(
        upscaled,
        wasViewingLatest: true,
        generationSource: ImageGenSource.upscale,
      );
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
      // 本地 RTX VSR 放大属于本地后处理，不计入 AI 生图统计
      canvas.applyGeneratedImage(result, wasViewingLatest: true, recordStat: false);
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

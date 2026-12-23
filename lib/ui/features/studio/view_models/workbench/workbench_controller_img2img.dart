part of 'workbench_controller.dart';

extension WorkbenchControllerImg2Img on WorkbenchController {
  NaiImg2ImgReference? get img2imgReference => _params.img2imgReference;
  bool get hasEffectiveImg2Img => _params.hasEffectiveImg2Img;

  ({int width, int height})? get img2imgTargetResolution {
    final ref = _params.img2imgReference;
    if (ref == null || !ref.hasDimensions) return null;
    return Img2ImgImageService.resolveTargetResolution(ref.width!, ref.height!);
  }

  Future<bool> setImg2ImgReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    double? strength,
    double? noise,
    bool switchToTab = false,
  }) async {
    if (bytes.isEmpty) return false;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (!_isAlive) return false;
    final prev = _params;
    final prevRef = _params.img2imgReference;
    final next = NaiImg2ImgReference(
      imageBytes: bytes,
      fileName: fileName,
      width: dims?.width,
      height: dims?.height,
      strength:
          (strength ?? prevRef?.strength ?? NaiImg2ImgReference.defaultStrength)
              .clamp(
                NaiImg2ImgReference.minStrength,
                NaiImg2ImgReference.maxStrength,
              )
              .toDouble(),
      noise: (noise ?? prevRef?.noise ?? NaiImg2ImgReference.defaultNoise)
          .clamp(NaiImg2ImgReference.minNoise, NaiImg2ImgReference.maxNoise)
          .toDouble(),
      enabled: true,
    );
    _params = _params.copyWith(img2imgReference: next);
    if (switchToTab) {
      _referenceSubTab = 2;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
    return true;
  }

  Future<bool> sendImageToImg2Img(NaiGeneratedImage image) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!_isAlive || bytes == null || bytes.isEmpty) return false;
    final fileName = image.localFilePath != null
        ? p.basename(image.localFilePath!)
        : '${image.id}.png';
    return setImg2ImgReferenceFromBytes(
      bytes,
      fileName: fileName,
      switchToTab: true,
    );
  }

  void updateImg2ImgReference({
    double? strength,
    double? noise,
    bool? enabled,
  }) {
    final current = _params.img2imgReference;
    if (current == null) return;
    final nextStrength = strength != null
        ? strength
              .clamp(
                NaiImg2ImgReference.minStrength,
                NaiImg2ImgReference.maxStrength,
              )
              .toDouble()
        : current.strength;
    final nextNoise = noise != null
        ? noise
              .clamp(NaiImg2ImgReference.minNoise, NaiImg2ImgReference.maxNoise)
              .toDouble()
        : current.noise;
    final nextEnabled = enabled ?? current.enabled;
    if (nextStrength == current.strength &&
        nextNoise == current.noise &&
        nextEnabled == current.enabled) {
      return;
    }
    final prev = _params;
    _params = _params.copyWith(
      img2imgReference: current.copyWith(
        strength: nextStrength,
        noise: nextNoise,
        enabled: nextEnabled,
      ),
    );
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearImg2ImgReference() {
    if (_params.img2imgReference == null) return;
    final prev = _params;
    _params = _params.copyWith(clearImg2ImgReference: true);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void applyImg2ImgTargetResolution() {
    final target = img2imgTargetResolution;
    if (target == null) return;
    if (_params.width == target.width && _params.height == target.height) {
      return;
    }
    updateParams(_params.copyWith(width: target.width, height: target.height));
  }
}

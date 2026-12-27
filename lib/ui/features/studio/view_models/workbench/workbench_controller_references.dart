part of 'workbench_controller.dart';

mixin _WorkbenchReferencesMixin on _WorkbenchControllerCore {
  void setReferenceSubTab(int index) {
    final normalized = index.clamp(0, 2);
    if (_referenceSubTab == normalized) return;
    _referenceSubTab = normalized;
    notifyListeners();
  }

  List<NaiPreciseReference> get preciseReferences => _params.preciseReferences;
  List<NaiPreciseReference> get effectivePreciseReferences =>
      _params.effectivePreciseReferences();
  int get effectivePreciseReferenceCount => effectivePreciseReferences.length;
  bool get isEffortForcedByPreciseReference =>
      _params.isEffortForcedByPreciseReference;

  void addPreciseReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (bytes.isEmpty) return;
    final prev = _params;
    final resolvedType = type ?? NaiPreciseRefType.characterAndStyle;
    final ref = NaiPreciseReference(
      id: 'pref_${DateTime.now().microsecondsSinceEpoch}_${_preciseRefGuard.next()}',
      imageBytes: bytes,
      fileName: fileName,
      type: resolvedType,
      preferSameOutfit:
          preferSameOutfit ??
          (resolvedType == NaiPreciseRefType.characterAndStyle),
      strength: strength ?? 1.0,
      fidelity: fidelity ?? 1.0,
      informationExtracted: 1.0,
      enabled: true,
    );
    _params = _params.copyWith(
      preciseReferences: replace ? [ref] : [..._params.preciseReferences, ref],
    );
    if (switchToTab) {
      _referenceSubTab = 0;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void mountPreciseReferences(
    List<NaiPreciseReference> refs, {
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (refs.isEmpty && !replace) return;
    final prev = _params;
    final stamped = refs
        .map(
          (r) => r.copyWith(
            id: 'pref_${DateTime.now().microsecondsSinceEpoch}_${_preciseRefGuard.next()}',
          ),
        )
        .toList();
    _params = _params.copyWith(
      preciseReferences: replace
          ? stamped
          : [..._params.preciseReferences, ...stamped],
    );
    if (switchToTab && stamped.isNotEmpty) {
      _referenceSubTab = 0;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  Future<bool> sendImageToPreciseReference(
    NaiGeneratedImage image, {
    NaiPreciseRefType? type,
  }) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!isAlive || bytes == null || bytes.isEmpty) return false;
    addPreciseReferenceFromBytes(
      bytes,
      fileName: image.localFilePath != null
          ? p.basename(image.localFilePath!)
          : '${image.id}.png',
      type: type,
      switchToTab: true,
    );
    return true;
  }

  void updatePreciseReference(
    String id, {
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  }) {
    final prev = _params;
    var changed = false;
    final updated = _params.preciseReferences.map((ref) {
      if (ref.id != id) return ref;
      changed = true;
      final nextPreferSameOutfit =
          preferSameOutfit ??
          (type != null && type != ref.type
              ? type == NaiPreciseRefType.characterAndStyle
              : ref.preferSameOutfit);
      return ref.copyWith(
        type: type ?? ref.type,
        preferSameOutfit: nextPreferSameOutfit,
        strength: strength ?? ref.strength,
        fidelity: fidelity ?? ref.fidelity,
        enabled: enabled ?? ref.enabled,
      );
    }).toList();

    if (!changed) return;
    _params = _params.copyWith(preciseReferences: updated);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void removePreciseReference(String id) {
    final prev = _params;
    final next = _params.preciseReferences.where((r) => r.id != id).toList();
    if (next.length == _params.preciseReferences.length) return;
    _params = _params.copyWith(preciseReferences: next);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearPreciseReferences() {
    if (_params.preciseReferences.isEmpty) return;
    final prev = _params;
    _params = _params.copyWith(preciseReferences: const []);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  List<NaiVibeReference> get vibeReferences => _params.vibeReferences;
  List<NaiVibeReference> get effectiveVibeReferences =>
      _params.effectiveVibeReferences();
  int get effectiveVibeReferenceCount => effectiveVibeReferences.length;

  bool get hasActiveReferenceGuide => _hasActiveReferenceGuideOf(_params);
  bool get normalizeVibeStrength => _params.normalizeVibeStrength;
  bool isEncodingVibe(String id) => _encodingVibeIds.contains(id);

  void setNormalizeVibeStrength(bool value) {
    if (_params.normalizeVibeStrength == value) return;
    _params = _params.copyWith(normalizeVibeStrength: value);
    notifyListeners();
    scheduleParameterSave();
  }

  Future<int> importVibeReferencesFromFile({
    required String fileName,
    required Uint8List bytes,
    double? strength,
    double? informationExtracted,
    bool replace = false,
    bool switchToTab = false,
  }) async {
    if (bytes.isEmpty) return 0;
    final parsed = await VibeTransferService.parseImportedFile(
      fileName: fileName,
      bytes: bytes,
      activeModel: _params.model,
    );
    if (!isAlive || parsed.isEmpty) return 0;

    final prev = _params;
    final created = parsed.map((item) {
      final base = item.toReference(
        'vibe_${DateTime.now().microsecondsSinceEpoch}_${_vibeRefGuard.next()}',
      );
      return base.copyWith(
        strength: strength ?? base.strength,
        informationExtracted: informationExtracted != null
            ? informationExtracted.clamp(0.01, 1.0).toDouble()
            : base.informationExtracted,
      );
    }).toList();

    if (replace) {
      _encodingVibeIds.clear();
    }
    _params = _params.copyWith(
      vibeReferences: replace
          ? created
          : [..._params.vibeReferences, ...created],
    );
    if (switchToTab) {
      _referenceSubTab = 1;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
    return created.length;
  }

  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  }) {
    if (vibes.isEmpty && !replace) return;
    final prev = _params;
    if (replace) {
      _encodingVibeIds.clear();
    }
    final stamped = vibes
        .map(
          (v) => v.copyWith(
            id: 'vibe_${DateTime.now().microsecondsSinceEpoch}_${_vibeRefGuard.next()}',
          ),
        )
        .toList();
    _params = _params.copyWith(
      vibeReferences: replace
          ? stamped
          : [..._params.vibeReferences, ...stamped],
    );
    if (switchToTab && stamped.isNotEmpty) {
      _referenceSubTab = 1;
      _host.switchToReferenceTab();
    }
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  Future<bool> sendImageToVibeTransfer(NaiGeneratedImage image) async {
    final bytes =
        await _host.ensureImageLoaded(image) ?? _host.getImageBytes(image);
    if (!isAlive || bytes == null || bytes.isEmpty) return false;
    final fileName = image.localFilePath != null
        ? p.basename(image.localFilePath!)
        : '${image.id}.png';
    final count = await importVibeReferencesFromFile(
      fileName: fileName,
      bytes: bytes,
      switchToTab: true,
    );
    return count > 0;
  }

  void updateVibeReference(
    String id, {
    double? strength,
    double? informationExtracted,
    bool? enabled,
  }) {
    final prev = _params;
    var changed = false;
    final updated = _params.vibeReferences.map((vibe) {
      if (vibe.id != id) return vibe;
      changed = true;
      return vibe.copyWith(
        strength: strength ?? vibe.strength,
        informationExtracted: informationExtracted != null
            ? informationExtracted.clamp(0.01, 1.0).toDouble()
            : vibe.informationExtracted,
        enabled: enabled ?? vibe.enabled,
      );
    }).toList();

    if (!changed) return;
    _params = _params.copyWith(vibeReferences: updated);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void cacheVibeEncoding({
    required String vibeId,
    required NaiModel model,
    required String encoding,
    required double informationExtracted,
  }) {
    if (encoding.isEmpty) return;
    var changed = false;
    final updated = _params.vibeReferences.map((vibe) {
      if (vibe.id != vibeId) return vibe;
      changed = true;
      return vibe.withEncodingForModel(
        model: model,
        encoding: encoding,
        informationExtracted: informationExtracted,
      );
    }).toList();
    if (!changed) return;
    _params = _params.copyWith(vibeReferences: updated);
    notifyListeners();
  }

  Future<bool> encodeVibeReference(String id) async {
    if (_encodingVibeIds.contains(id)) return false;
    final model = _params.model;
    if (!model.usesEncodedVibeTransfer) return false;
    final apiKey = _host.config.novelAiKey.trim();
    if (apiKey.isEmpty) {
      _host.reportError(_host.l10n.vmGenNoApiKey);
      return false;
    }

    NaiVibeReference? target;
    for (final v in _params.vibeReferences) {
      if (v.id == id) {
        target = v;
        break;
      }
    }
    if (target == null || !target.hasRawImage) return false;

    _encodingVibeIds.add(id);
    notifyListeners();
    try {
      final info = target.informationExtracted;
      final encoding = await _repository.encodeVibe(
        apiKey: apiKey,
        imageBytes: target.rawImageBytes!,
        model: model,
        informationExtracted: info,
      );
      if (!isAlive) return false;
      cacheVibeEncoding(
        vibeId: id,
        model: model,
        encoding: encoding,
        informationExtracted: info,
      );
      unawaited(_host.refreshAccountInfo());
      return true;
    } catch (e) {
      if (isAlive) {
        _host.reportError('$e');
      }
      return false;
    } finally {
      _encodingVibeIds.remove(id);
      notifyListeners();
    }
  }

  Future<bool> ensurePendingVibesEncoded() async {
    final model = _params.model;
    if (!model.usesEncodedVibeTransfer) return true;
    final pendingIds = _params
        .effectiveVibeReferences()
        .where((v) => v.needsServerEncodingFor(model))
        .map((v) => v.id)
        .toList();
    for (final id in pendingIds) {
      final ok = await encodeVibeReference(id);
      if (!ok) return false;
    }
    return true;
  }

  void removeVibeReference(String id) {
    final prev = _params;
    final next = _params.vibeReferences.where((v) => v.id != id).toList();
    if (next.length == _params.vibeReferences.length) return;
    _encodingVibeIds.remove(id);
    _params = _params.copyWith(vibeReferences: next);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }

  void clearVibeReferences() {
    if (_params.vibeReferences.isEmpty) return;
    final prev = _params;
    _encodingVibeIds.clear();
    _params = _params.copyWith(vibeReferences: const []);
    _notifyForParamTransition(prev, _params, editingChanged: false);
  }
}

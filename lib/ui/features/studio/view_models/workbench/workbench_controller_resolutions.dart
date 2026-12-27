part of 'workbench_controller.dart';

/// 分辨率收藏、备注命名、近期使用 LRU 记录与统一应用逻辑。
mixin _WorkbenchResolutionsMixin on _WorkbenchControllerCore {
  List<ResolutionEntry> get favoriteResolutions =>
      _host.config.favoriteResolutions;

  List<ResolutionEntry> get recentResolutions => _host.config.recentResolutions;

  bool isFavoriteResolution(int width, int height) {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    return favoriteResolutions.any((e) => e.width == w && e.height == h);
  }

  ResolutionEntry? findFavoriteResolution({
    String? label,
    int? width,
    int? height,
  }) {
    final trimmedLabel = label?.trim().toLowerCase() ?? '';
    if (trimmedLabel.isNotEmpty) {
      for (final item in favoriteResolutions) {
        if (item.label.trim().toLowerCase() == trimmedLabel) {
          return item;
        }
      }
      for (final item in favoriteResolutions) {
        if (item.label.trim().toLowerCase().contains(trimmedLabel) ||
            item.key.toLowerCase() == trimmedLabel) {
          return item;
        }
      }
    }
    if (width != null && height != null && width > 0 && height > 0) {
      final w = ResolutionMath.snapTo64(width);
      final h = ResolutionMath.snapTo64(height);
      for (final item in favoriteResolutions) {
        if (item.width == w && item.height == h) return item;
      }
    }
    return null;
  }

  /// 应用指定分辨率（64 对齐），并可选记录到近期使用列表。
  void applyResolution(int width, int height, {bool recordRecent = true}) {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    updateParams(_params.copyWith(width: w, height: h));
    if (recordRecent) {
      unawaited(recordRecentResolution(w, h));
    }
  }

  /// 收藏或取消收藏指定分辨率
  Future<bool> toggleFavoriteResolution(
    int width,
    int height, {
    String? label,
  }) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    if (isFavoriteResolution(w, h)) {
      await removeFavoriteResolution(w, h);
      return false;
    }
    await upsertFavoriteResolution(width: w, height: h, label: label);
    return true;
  }

  /// 添加或更新收藏分辨率（上限 [ResolutionEntry.maxFavorites] 条）
  Future<ResolutionEntry> upsertFavoriteResolution({
    required int width,
    required int height,
    String? label,
  }) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = List<ResolutionEntry>.from(
      _host.config.favoriteResolutions,
    );
    final idx = current.indexWhere((e) => e.width == w && e.height == h);
    final trimmedLabel = label?.trim();

    late final ResolutionEntry saved;
    if (idx >= 0) {
      final existing = current[idx];
      saved = existing.copyWith(
        label: trimmedLabel ?? existing.label,
        isFavorite: true,
        lastUsedAtMs: nowMs,
      );
      current[idx] = saved;
    } else {
      final recentMatch = _host.config.recentResolutions
          .where((e) => e.width == w && e.height == h)
          .firstOrNull;
      saved = ResolutionEntry(
        width: w,
        height: h,
        label: trimmedLabel ?? recentMatch?.label ?? '',
        isFavorite: true,
        useCount: recentMatch?.useCount ?? 1,
        lastUsedAtMs: nowMs,
      );
      current.insert(0, saved);
      if (current.length > ResolutionEntry.maxFavorites) {
        current.removeRange(ResolutionEntry.maxFavorites, current.length);
      }
    }

    await _host.updateConfig(
      _host.config.copyWith(
        favoriteResolutions: List<ResolutionEntry>.unmodifiable(current),
      ),
    );
    notifyListeners();
    return saved;
  }

  /// 移除收藏分辨率
  Future<bool> removeFavoriteResolution(int width, int height) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    final current = _host.config.favoriteResolutions;
    final next = current
        .where((e) => !(e.width == w && e.height == h))
        .toList();
    if (next.length == current.length) return false;
    await _host.updateConfig(
      _host.config.copyWith(
        favoriteResolutions: List<ResolutionEntry>.unmodifiable(next),
      ),
    );
    notifyListeners();
    return true;
  }

  /// 重命名收藏分辨率备注
  Future<void> renameFavoriteResolution(
    int width,
    int height,
    String label,
  ) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    final trimmed = label.trim();
    final current = _host.config.favoriteResolutions;
    final idx = current.indexWhere((e) => e.width == w && e.height == h);
    if (idx < 0) {
      await upsertFavoriteResolution(width: w, height: h, label: trimmed);
      return;
    }
    final next = List<ResolutionEntry>.from(current);
    next[idx] = next[idx].copyWith(label: trimmed);
    await _host.updateConfig(
      _host.config.copyWith(
        favoriteResolutions: List<ResolutionEntry>.unmodifiable(next),
      ),
    );
    notifyListeners();
  }

  /// 记录近期使用分辨率 (LRU 上限 [ResolutionEntry.maxRecents] 条并累加使用次数)
  Future<void> recordRecentResolution(int width, int height) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final recents = List<ResolutionEntry>.from(_host.config.recentResolutions);
    final existingIdx = recents.indexWhere(
      (e) => e.width == w && e.height == h,
    );
    final prevCount = existingIdx >= 0 ? recents[existingIdx].useCount : 0;
    final prevLabel = existingIdx >= 0 ? recents[existingIdx].label : '';
    if (existingIdx >= 0) {
      recents.removeAt(existingIdx);
    }
    recents.insert(
      0,
      ResolutionEntry(
        width: w,
        height: h,
        label: prevLabel,
        isFavorite: isFavoriteResolution(w, h),
        useCount: prevCount + 1,
        lastUsedAtMs: nowMs,
      ),
    );
    if (recents.length > ResolutionEntry.maxRecents) {
      recents.removeRange(ResolutionEntry.maxRecents, recents.length);
    }

    var favs = _host.config.favoriteResolutions;
    final favIdx = favs.indexWhere((e) => e.width == w && e.height == h);
    if (favIdx >= 0) {
      final updatedFavs = List<ResolutionEntry>.from(favs);
      updatedFavs[favIdx] = updatedFavs[favIdx].copyWith(
        useCount: updatedFavs[favIdx].useCount + 1,
        lastUsedAtMs: nowMs,
      );
      favs = List<ResolutionEntry>.unmodifiable(updatedFavs);
    }

    _host.updateConfigDebounced(
      _host.config.copyWith(
        favoriteResolutions: favs,
        recentResolutions: List<ResolutionEntry>.unmodifiable(recents),
      ),
    );
    notifyListeners();
  }

  /// 移除单条近期分辨率记录
  Future<void> removeRecentResolution(int width, int height) async {
    final w = ResolutionMath.snapTo64(width);
    final h = ResolutionMath.snapTo64(height);
    final current = _host.config.recentResolutions;
    final next = current
        .where((e) => !(e.width == w && e.height == h))
        .toList();
    if (next.length == current.length) return;
    await _host.updateConfig(
      _host.config.copyWith(
        recentResolutions: List<ResolutionEntry>.unmodifiable(next),
      ),
    );
    notifyListeners();
  }
}

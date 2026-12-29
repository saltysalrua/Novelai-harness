import 'package:flutter/foundation.dart' show immutable;

/// 移动端底部悬浮栏创作入口交互模式：
/// - [merged]：将「提示词 / 参数 / 参考」合并为一颗按钮，短按进入上次退出页，长按呼出浮层左右拖选或点选；
/// - [expanded]：将「提示词 / 参数 / 参考」作为独立按钮平铺显示在底部栏上。
enum MobileDockComposerMode {
  merged('merged'),
  expanded('expanded');

  final String storageValue;
  const MobileDockComposerMode(this.storageValue);

  static MobileDockComposerMode fromStorage(String? raw) => switch (raw) {
    'expanded' => MobileDockComposerMode.expanded,
    _ => MobileDockComposerMode.merged,
  };
}

/// 移动端 Stage A 底部悬浮栏可自定义排序与显隐的图标项（右侧主生成 CTA 固定常驻）。
enum MobileDockItem {
  composer('composer'),
  prompts('prompts'),
  parameters('parameters'),
  reference('reference'),
  importImage('import_image'),
  inpaint('inpaint'),
  save('save'),
  more('more');

  final String storageValue;
  const MobileDockItem(this.storageValue);

  bool get isComposerEntry =>
      this == MobileDockItem.composer ||
      this == MobileDockItem.prompts ||
      this == MobileDockItem.parameters ||
      this == MobileDockItem.reference;

  static MobileDockItem? fromStorage(String? raw) {
    if (raw == null) return null;
    for (final item in MobileDockItem.values) {
      if (item.storageValue == raw) return item;
    }
    return null;
  }
}

/// 移动端 Stage A 底部悬浮栏自定义配置（纯 Dart 不可变模型，支持持久化与云同步）。
@immutable
class MobileDockConfig {
  static const List<MobileDockItem> defaultMergedItems = [
    MobileDockItem.composer,
    MobileDockItem.importImage,
    MobileDockItem.inpaint,
    MobileDockItem.save,
    MobileDockItem.more,
  ];

  static const List<MobileDockItem> defaultExpandedItems = [
    MobileDockItem.prompts,
    MobileDockItem.parameters,
    MobileDockItem.reference,
    MobileDockItem.importImage,
    MobileDockItem.inpaint,
    MobileDockItem.save,
    MobileDockItem.more,
  ];

  final MobileDockComposerMode composerMode;

  /// 按从左到右顺序排列的已启用图标列表；未出现在列表中的图标视为隐藏。
  final List<MobileDockItem> items;

  const MobileDockConfig({
    this.composerMode = MobileDockComposerMode.merged,
    this.items = defaultMergedItems,
  });

  /// 当前模式下全部允许配置的图标全集（默认参考顺序）。
  List<MobileDockItem> get availableItems => switch (composerMode) {
    MobileDockComposerMode.merged => defaultMergedItems,
    MobileDockComposerMode.expanded => defaultExpandedItems,
  };

  /// 当前模式下被用户隐藏、可一键加回的图标列表。
  List<MobileDockItem> get hiddenItems {
    final active = items.toSet();
    return [
      for (final item in availableItems)
        if (!active.contains(item)) item,
    ];
  }

  /// 是否与出厂默认配置完全一致。
  bool get isDefault => this == const MobileDockConfig();

  /// 规范化列表：去重保序，并按 [composerMode] 自动折叠或展开创作入口项。
  MobileDockConfig normalized() {
    final out = <MobileDockItem>[];
    final seen = <MobileDockItem>{};
    void addUnique(MobileDockItem item) {
      if (seen.add(item)) out.add(item);
    }

    for (final item in items) {
      if (composerMode == MobileDockComposerMode.merged) {
        if (item == MobileDockItem.prompts ||
            item == MobileDockItem.parameters ||
            item == MobileDockItem.reference) {
          addUnique(MobileDockItem.composer);
        } else {
          addUnique(item);
        }
      } else {
        if (item == MobileDockItem.composer) {
          addUnique(MobileDockItem.prompts);
          addUnique(MobileDockItem.parameters);
          addUnique(MobileDockItem.reference);
        } else {
          addUnique(item);
        }
      }
    }
    return MobileDockConfig(
      composerMode: composerMode,
      items: List<MobileDockItem>.unmodifiable(out),
    );
  }

  /// 切换底部栏行为，并原地平滑折叠或展开创作入口位置。
  MobileDockConfig withComposerMode(MobileDockComposerMode nextMode) {
    if (nextMode == composerMode) return this;
    return MobileDockConfig(composerMode: nextMode, items: items).normalized();
  }

  /// 按最终插入位置调整已启用图标顺序（配合 ReorderableListView.onReorderItem 与前后移按钮）。
  MobileDockConfig moveItem(int oldIndex, int targetIndex) {
    if (oldIndex < 0 || oldIndex >= items.length) return this;
    final target = targetIndex.clamp(0, items.length - 1);
    if (oldIndex == target) return this;
    final next = List<MobileDockItem>.of(items);
    final moved = next.removeAt(oldIndex);
    next.insert(target, moved);
    return MobileDockConfig(
      composerMode: composerMode,
      items: List<MobileDockItem>.unmodifiable(next),
    );
  }

  /// 隐藏指定图标（允许隐藏任意图标；主生成按钮始终常驻不受影响）。
  MobileDockConfig removeItem(MobileDockItem item) {
    if (!items.contains(item)) return this;
    final next = items.where((e) => e != item).toList(growable: false);
    return MobileDockConfig(composerMode: composerMode, items: next);
  }

  /// 将未启用的图标加回底部栏末尾（按当前模式规范化）。
  MobileDockConfig addItem(MobileDockItem item) {
    if (items.contains(item)) return this;
    final next = [...items, item];
    return MobileDockConfig(
      composerMode: composerMode,
      items: next,
    ).normalized();
  }

  Map<String, dynamic> toJson() => {
    'composerMode': composerMode.storageValue,
    'items': [for (final item in items) item.storageValue],
  };

  factory MobileDockConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MobileDockConfig();
    final mode = MobileDockComposerMode.fromStorage(
      json['composerMode'] as String?,
    );
    final rawItems = json['items'];
    if (rawItems is! List) {
      return MobileDockConfig(
        composerMode: mode,
        items: mode == MobileDockComposerMode.expanded
            ? defaultExpandedItems
            : defaultMergedItems,
      );
    }
    final parsed = <MobileDockItem>[];
    for (final entry in rawItems) {
      final item = MobileDockItem.fromStorage(entry is String ? entry : null);
      if (item != null) parsed.add(item);
    }
    return MobileDockConfig(composerMode: mode, items: parsed).normalized();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MobileDockConfig) return false;
    if (composerMode != other.composerMode ||
        items.length != other.items.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      if (items[i] != other.items[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(composerMode, Object.hashAll(items));
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/media_store_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

part 'drawing/drawing_settings_sections.dart';

/// 绘画设置页内子分段
enum DrawingSettingsSegment { engine, storage }

/// 单个 NovelAI API Key 在设置页中的点数/体力拉取态（纯视图缓存，不参与配置持久化）
class NovelAiKeyAccountStatus {
  final NaiAccountInfo? info;
  final String? error;
  final bool isLoading;

  const NovelAiKeyAccountStatus({
    this.info,
    this.error,
    this.isLoading = false,
  });
}

/// 单个 NovelAI API Key 设置草稿条目
class NovelAiKeyDraftEntry {
  final String id;
  final TextEditingController nameController;
  final TextEditingController keyController;

  NovelAiKeyDraftEntry({required this.id, String name = '', String apiKey = ''})
    : nameController = TextEditingController(text: name),
      keyController = TextEditingController(text: apiKey);

  NovelAiApiKeyProfile toProfile() => NovelAiApiKeyProfile(
    id: id,
    name: nameController.text.trim(),
    apiKey: keyController.text.trim(),
  );
}

/// 绘画设置页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)：
/// - NovelAI 服务与保护 (多 API Key 管理 / 流式预览 / Opus 免点保护)
/// - 默认生图参数 (模型 / 采样器 / 噪声调度 / 步数 / CFG)
/// - 本地与扩展引擎 (ComfyUI 模式 / Windows RTX 本地放大倍率)
/// - 图片存储与导出 (保存目录 / 命名模板 / 自动保存 / 历史持久化)
class DrawingSettingsDraft implements NotifiableSettingsDraft {
  DrawingSettingsDraft(AppConfig config, {this.onChanged})
    : saveDirController = TextEditingController(text: config.saveDirectory),
      saveTemplateController = TextEditingController(
        text: config.imageSaveTemplate,
      ),
      _savePreviewContext = ImageSaveContext(
        params: NaiGenerationParams(
          prompt: 'sample',
          model: config.defaultModel,
          width: config.customWidth,
          height: config.customHeight,
          steps: config.defaultSteps,
          scale: config.defaultScale,
          sampler: config.defaultSampler,
          noiseSchedule: config.defaultNoiseSchedule,
        ),
        createdAt: DateTime.now(),
        seed: 123456,
      ),
      comfyBaseUrlController = TextEditingController(
        text: config.comfyUiBaseUrl,
      ),
      comfyPromptNodeController = TextEditingController(
        text: config.comfyUiPromptNodeId,
      ),
      comfyResolutionNodeController = TextEditingController(
        text: config.comfyUiResolutionNodeId,
      ),
      comfyParamsNodeController = TextEditingController(
        text: config.comfyUiParamsNodeId,
      ),
      enableStreamPreview = config.enableStreamPreview,
      opusFreeMode = config.opusFreeMode,
      model = config.defaultModel,
      sampler = config.defaultSampler,
      noiseSchedule = config.defaultNoiseSchedule,
      steps = config.defaultSteps,
      scale = config.defaultScale,
      comfyUiEnabled = config.comfyUiEnabled,
      rtxUpscaleScale = config.rtxUpscaleScale,
      enableImagePersistence = config.enableImagePersistence,
      maxPersistentImages = config.maxPersistentImages,
      autoSaveImages = config.autoSaveImages,
      androidGalleryExport = config.androidGalleryExport,
      androidExportTreeUri = config.androidExportTreeUri,
      androidExportFolderName = '' {
    final initialKeys = config.effectiveNovelAiKeys;
    if (initialKeys.isEmpty) {
      _appendNaiKeyEntry(
        NovelAiKeyDraftEntry(id: NovelAiApiKeyProfile.defaultId),
      );
      activeNaiKeyId = NovelAiApiKeyProfile.defaultId;
    } else {
      for (final item in initialKeys) {
        _appendNaiKeyEntry(
          NovelAiKeyDraftEntry(
            id: item.id,
            name: item.name,
            apiKey: item.apiKey,
          ),
        );
      }
      activeNaiKeyId = config.effectiveActiveNovelAiKeyId;
    }
    for (final controller in _textControllers) {
      controller.addListener(notifyChanged);
    }
  }

  final VoidCallback? onChanged;
  int _naiKeySeq = 0;

  @override
  void notifyChanged() => onChanged?.call();

  List<TextEditingController> get _textControllers => [
    saveDirController,
    saveTemplateController,
    comfyBaseUrlController,
    comfyPromptNodeController,
    comfyResolutionNodeController,
    comfyParamsNodeController,
  ];

  final List<NovelAiKeyDraftEntry> naiKeyEntries = [];
  final Map<String, NovelAiKeyAccountStatus> naiAccountStatuses = {};
  final ValueNotifier<int> naiKeysRevision = ValueNotifier<int>(0);
  final Map<String, VoidCallback> _naiKeyClearListeners = {};
  final List<TextEditingController> _retiredNaiControllers = [];
  bool isFetchingAllNaiAccounts = false;
  String activeNaiKeyId = NovelAiApiKeyProfile.defaultId;

  void _appendNaiKeyEntry(NovelAiKeyDraftEntry entry) {
    void onKeyEdited() {
      naiAccountStatuses.remove(entry.id);
      naiKeysRevision.value++;
    }

    _naiKeyClearListeners[entry.id] = onKeyEdited;
    entry.nameController.addListener(notifyChanged);
    entry.keyController.addListener(onKeyEdited);
    entry.keyController.addListener(notifyChanged);
    naiKeyEntries.add(entry);
  }

  void addNaiKey() {
    final id = 'nai_${DateTime.now().microsecondsSinceEpoch}_${++_naiKeySeq}';
    _appendNaiKeyEntry(NovelAiKeyDraftEntry(id: id));
    if (activeNaiKeyId.isEmpty) {
      activeNaiKeyId = id;
    }
    notifyChanged();
  }

  void selectActiveNaiKey(String id) {
    if (activeNaiKeyId == id || !naiKeyEntries.any((e) => e.id == id)) return;
    activeNaiKeyId = id;
    notifyChanged();
  }

  void removeNaiKey(String id) {
    final index = naiKeyEntries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    naiAccountStatuses.remove(id);
    if (naiKeyEntries.length <= 1) {
      naiKeyEntries.first.nameController.clear();
      naiKeyEntries.first.keyController.clear();
      notifyChanged();
      return;
    }
    final removed = naiKeyEntries.removeAt(index);
    final clearListener = _naiKeyClearListeners.remove(id);
    removed.nameController.removeListener(notifyChanged);
    if (clearListener != null) {
      removed.keyController.removeListener(clearListener);
    }
    removed.keyController.removeListener(notifyChanged);
    _retiredNaiControllers.addAll([
      removed.nameController,
      removed.keyController,
    ]);
    if (activeNaiKeyId == id) {
      activeNaiKeyId = naiKeyEntries.first.id;
    }
    notifyChanged();
  }

  /// 生成规范化后的多 Key 保存快照：
  /// - 全部留空时回退空列表与空 Key；
  /// - 仅 1 条无备注默认槽位时保持单 Key 形态，零多余 prefs 键；
  /// - 多条或含自定义备注时完整保存多 Key 列表与激活 ID。
  ({List<NovelAiApiKeyProfile> profiles, String activeId, String activeKey})
  buildNovelAiKeySnapshot() {
    final effective = <NovelAiApiKeyProfile>[
      for (final entry in naiKeyEntries)
        if (entry.nameController.text.trim().isNotEmpty ||
            entry.keyController.text.trim().isNotEmpty)
          entry.toProfile(),
    ];
    if (effective.isEmpty) {
      return (profiles: const [], activeId: '', activeKey: '');
    }
    final active = effective.firstWhere(
      (p) => p.id == activeNaiKeyId,
      orElse: () => effective.first,
    );
    if (effective.length == 1 &&
        active.id == NovelAiApiKeyProfile.defaultId &&
        active.name.isEmpty) {
      return (profiles: const [], activeId: '', activeKey: active.apiKey);
    }
    return (profiles: effective, activeId: active.id, activeKey: active.apiKey);
  }

  bool isNovelAiKeysDirty(AppConfig base) {
    final snap = buildNovelAiKeySnapshot();
    final draftEffective = snap.profiles.isNotEmpty
        ? snap.profiles
        : (snap.activeKey.isNotEmpty
              ? [
                  NovelAiApiKeyProfile(
                    id: NovelAiApiKeyProfile.defaultId,
                    apiKey: snap.activeKey,
                  ),
                ]
              : const <NovelAiApiKeyProfile>[]);
    final baseEffective = base.effectiveNovelAiKeys;
    if (!listEquals(draftEffective, baseEffective)) return true;
    final draftActiveId = snap.profiles.isNotEmpty
        ? snap.activeId
        : (snap.activeKey.isNotEmpty ? NovelAiApiKeyProfile.defaultId : '');
    return draftActiveId != base.effectiveActiveNovelAiKeyId;
  }

  final TextEditingController saveDirController;
  final TextEditingController saveTemplateController;
  final ImageSaveContext _savePreviewContext;

  ImageSaveTemplateError? get saveTemplateError =>
      ImageSavePathService.validate(saveTemplateController.text);

  String get saveTemplatePreview => ImageSavePathService.resolve(
    saveTemplateController.text,
    _savePreviewContext,
  );

  void insertSaveMacro(String macro) {
    if (macro.isEmpty) return;
    final value = saveTemplateController.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    saveTemplateController.value = TextEditingValue(
      text: value.text.replaceRange(start, end, '{$macro}'),
      selection: TextSelection.collapsed(offset: start + macro.length + 2),
    );
  }

  bool enableStreamPreview;
  bool opusFreeMode;

  NaiModel model;
  NaiSampler sampler;
  NoiseSchedule noiseSchedule;
  int steps;
  double scale;

  final TextEditingController comfyBaseUrlController;
  final TextEditingController comfyPromptNodeController;
  final TextEditingController comfyResolutionNodeController;
  final TextEditingController comfyParamsNodeController;
  bool comfyUiEnabled;
  int rtxUpscaleScale;

  bool enableImagePersistence;
  int maxPersistentImages;
  bool autoSaveImages;
  bool androidGalleryExport;
  String androidExportTreeUri;
  String androidExportFolderName;

  void dispose() {
    naiKeysRevision.dispose();
    for (final entry in naiKeyEntries) {
      final clearListener = _naiKeyClearListeners.remove(entry.id);
      entry.nameController.removeListener(notifyChanged);
      if (clearListener != null) {
        entry.keyController.removeListener(clearListener);
      }
      entry.keyController.removeListener(notifyChanged);
      entry.nameController.dispose();
      entry.keyController.dispose();
    }
    _naiKeyClearListeners.clear();
    for (final controller in _retiredNaiControllers) {
      controller.dispose();
    }
    _retiredNaiControllers.clear();
    for (final controller in _textControllers) {
      controller.removeListener(notifyChanged);
      controller.dispose();
    }
  }
}

/// 绘画设置页 (默认首页)：
/// - 引擎与参数：NovelAI 服务与保护 (首屏首行即 API Key)、默认生图参数、ComfyUI、Windows RTX 超分
/// - 存储与导出：保存目录、命名模板、自动保存与历史图片持久化
class DrawingSettingsTab extends StatefulWidget {
  final DrawingSettingsDraft draft;
  final SettingsController? controller;
  final DrawingSettingsSegment initialSegment;
  final ValueNotifier<DrawingSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const DrawingSettingsTab({
    super.key,
    required this.draft,
    this.controller,
    this.initialSegment = DrawingSettingsSegment.engine,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<DrawingSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
    AppSegmentedItem(
      value: DrawingSettingsSegment.engine,
      icon: Icons.brush_outlined,
      label: l10n.drawingSegmentEngine,
    ),
    AppSegmentedItem(
      value: DrawingSettingsSegment.storage,
      icon: Icons.folder_outlined,
      label: l10n.drawingSegmentStorage,
    ),
  ];

  @override
  State<DrawingSettingsTab> createState() => _DrawingSettingsTabState();
}

class _DrawingSettingsTabState extends State<DrawingSettingsTab>
    with SettingsSegmentStateMixin<DrawingSettingsTab, DrawingSettingsSegment> {
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _engineScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _storageScrollController =
      SmoothWheelScrollController();

  @override
  DrawingSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<DrawingSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
  }

  @override
  void dispose() {
    _engineScrollController.dispose();
    _storageScrollController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final draft = widget.draft;
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth > 984
            ? (constraints.maxWidth - 920) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        final topPad = widget.showSegmentBar ? 2.0 : 16.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, 14),
                child: AppSegmentedCardBar<DrawingSettingsSegment>(
                  highlightSelectedIcon: true,
                  scrollable: true,
                  items: DrawingSettingsTab.buildSegmentItems(l10n),
                  selectedValue: activeSegment,
                  onValueChanged: selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
                itemCount: DrawingSettingsSegment.values.length,
                itemBuilder: (context, index) => switch (DrawingSettingsSegment
                    .values[index]) {
                  DrawingSettingsSegment.engine => SingleChildScrollView(
                    controller: _engineScrollController,
                    padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, 76),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _NovelAiSection(draft: draft, controller: _controller),
                        const SizedBox(height: AppSpacing.lg),
                        LayoutBuilder(
                          builder: (context, sectionConstraints) {
                            final protectionAndMode = _ProtectionAndModeSection(
                              draft: draft,
                              showRtxUpscale: isWindows,
                            );
                            final modelAndSampler = _ModelAndSamplerSection(
                              draft: draft,
                            );
                            if (sectionConstraints.maxWidth >= 720) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: protectionAndMode),
                                  const SizedBox(width: AppSpacing.lg),
                                  Expanded(child: modelAndSampler),
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                protectionAndMode,
                                const SizedBox(height: AppSpacing.lg),
                                modelAndSampler,
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _DefaultStepsAndScaleSection(draft: draft),
                      ],
                    ),
                  ),
                  DrawingSettingsSegment.storage => SingleChildScrollView(
                    controller: _storageScrollController,
                    padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, 76),
                    child: _ImageStorageSection(
                      draft: draft,
                      controller: _controller,
                    ),
                  ),
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

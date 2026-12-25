import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/media_store_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

part 'drawing/drawing_settings_sections.dart';

/// 绘画设置页内子分段
enum DrawingSettingsSegment { engine, storage }

/// 绘画设置页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)：
/// - NovelAI 服务与保护 (API Key / 流式预览 / Opus 免点保护)
/// - 默认生图参数 (模型 / 采样器 / 噪声调度 / 步数 / CFG)
/// - 本地与扩展引擎 (ComfyUI 模式 / Windows RTX 本地放大倍率)
/// - 图片存储与导出 (保存目录 / 命名模板 / 自动保存 / 历史持久化)
class DrawingSettingsDraft implements NotifiableSettingsDraft {
  DrawingSettingsDraft(AppConfig config, {this.onChanged})
    : naiKeyController = TextEditingController(text: config.novelAiKey),
      saveDirController = TextEditingController(text: config.saveDirectory),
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
    for (final controller in _textControllers) {
      controller.addListener(notifyChanged);
    }
  }

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  List<TextEditingController> get _textControllers => [
    naiKeyController,
    saveDirController,
    saveTemplateController,
    comfyBaseUrlController,
    comfyPromptNodeController,
    comfyResolutionNodeController,
    comfyParamsNodeController,
  ];

  final TextEditingController naiKeyController;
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

  @override
  State<DrawingSettingsTab> createState() => _DrawingSettingsTabState();
}

class _DrawingSettingsTabState extends State<DrawingSettingsTab> {
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _engineScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _storageScrollController =
      SmoothWheelScrollController();
  late DrawingSettingsSegment _segment;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    _segment = widget.segmentNotifier?.value ?? widget.initialSegment;
    widget.segmentNotifier?.addListener(_onExternalSegmentChanged);
  }

  @override
  void didUpdateWidget(covariant DrawingSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.segmentNotifier != widget.segmentNotifier) {
      oldWidget.segmentNotifier?.removeListener(_onExternalSegmentChanged);
      widget.segmentNotifier?.addListener(_onExternalSegmentChanged);
      if (widget.segmentNotifier != null) {
        _segment = widget.segmentNotifier!.value;
      }
    }
  }

  void _onExternalSegmentChanged() {
    final next = widget.segmentNotifier?.value;
    if (next == null || next == _segment || !mounted) return;
    setState(() => _segment = next);
  }

  void _selectSegment(DrawingSettingsSegment seg) {
    if (_segment == seg) return;
    setState(() => _segment = seg);
    if (widget.segmentNotifier != null &&
        widget.segmentNotifier!.value != seg) {
      widget.segmentNotifier!.value = seg;
    }
  }

  @override
  void dispose() {
    widget.segmentNotifier?.removeListener(_onExternalSegmentChanged);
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
                padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 14),
                child: AppSegmentedCardBar<DrawingSettingsSegment>(
                  highlightSelectedIcon: true,
                  scrollable: true,
                  items: [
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
                  ],
                  selectedValue: _segment,
                  onValueChanged: _selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: _segment.index,
                itemCount: DrawingSettingsSegment.values.length,
                itemBuilder: (context, index) =>
                    switch (DrawingSettingsSegment.values[index]) {
                      DrawingSettingsSegment.engine => SingleChildScrollView(
                        controller: _engineScrollController,
                        padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, 76),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _NovelAiSection(draft: draft),
                            const SizedBox(height: AppSpacing.lg),
                            _DefaultGenerationSection(draft: draft),
                            const SizedBox(height: AppSpacing.lg),
                            _ComfyUiSection(draft: draft),
                            if (isWindows) ...[
                              const SizedBox(height: AppSpacing.lg),
                              _RtxUpscaleSection(draft: draft),
                            ],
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

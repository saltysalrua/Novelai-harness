import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';

/// 粘贴或导入外部图片后的目标动作
enum ClipboardImageAction {
  /// 读取图片 AI 生成元数据
  readMetadata,

  /// 直接放入工作台主画板与历史记录 (便于直接加水印、保存/导出或超分)
  importToCanvas,

  /// 设为侧边栏「图生图 (Img2Img)」底图
  setImg2Img,

  /// 设为局部修复 (Inpaint) 底图并切换到修复页签
  sendToInpaint,

  /// 添加到侧边栏「精准参考 (Precise Reference)」
  addPreciseReference,

  /// 添加到侧边栏「Vibe Transfer」
  addVibeTransfer,

  /// 导入到工作台自由大画布 / 批注板作为参考图
  importToBoard,
}

/// 粘贴 / 导入图片动作选择弹窗
///
/// 展示图片缩略图与元数据检测状态，让用户明确选择后续用途
/// (读元数据 / 图生图 / 局部修复 / 精准参考 / Vibe Transfer / 大画布)，
/// 同时支持数字键 `1~6` 快捷选择、`Enter` 确认默认项与 `ESC` 取消。
class ClipboardImageActionDialog extends StatelessWidget {
  final Uint8List imageBytes;
  final String fileName;
  final ImageMetadataResult? metadata;
  final NaiModel currentModel;
  final String? title;

  const ClipboardImageActionDialog({
    super.key,
    required this.imageBytes,
    required this.fileName,
    required this.metadata,
    required this.currentModel,
    this.title,
  });

  static Future<ClipboardImageAction?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    required String fileName,
    required ImageMetadataResult? metadata,
    required NaiModel currentModel,
    String? title,
  }) {
    return AppDialogScaffold.show<ClipboardImageAction>(
      context: context,
      builder: (_) => ClipboardImageActionDialog(
        imageBytes: imageBytes,
        fileName: fileName,
        metadata: metadata,
        currentModel: currentModel,
        title: title,
      ),
    );
  }

  List<_ActionSpec> _buildOptions(BuildContext context) {
    final l10n = context.l10n;
    final hasMetadata = metadata != null && metadata!.hasData;
    final supportsPrecise = currentModel.supportsPreciseReference;
    final supportsVibe = currentModel.supportsVibeTransfer;

    return [
      if (hasMetadata)
        _ActionSpec(
          action: ClipboardImageAction.readMetadata,
          icon: Icons.info_outline_rounded,
          title: l10n.pasteActionReadMetadata,
          highlight: true,
        ),
      _ActionSpec(
        action: ClipboardImageAction.importToCanvas,
        icon: Icons.add_photo_alternate_outlined,
        title: l10n.pasteActionImportToCanvas,
        highlight: !hasMetadata,
      ),
      _ActionSpec(
        action: ClipboardImageAction.setImg2Img,
        icon: Icons.transform_outlined,
        title: l10n.canvasActionSendToImg2Img,
      ),
      _ActionSpec(
        action: ClipboardImageAction.sendToInpaint,
        icon: Icons.auto_fix_high_outlined,
        title: l10n.pasteActionInpaint,
      ),
      _ActionSpec(
        action: ClipboardImageAction.addPreciseReference,
        icon: Icons.style_outlined,
        title: l10n.canvasActionSendToReference,
        subtitle: supportsPrecise
            ? null
            : l10n.pasteActionPreciseUnsupportedSubtitle,
        muted: !supportsPrecise,
      ),
      _ActionSpec(
        action: ClipboardImageAction.addVibeTransfer,
        icon: Icons.auto_awesome_motion_outlined,
        title: l10n.canvasActionSendToVibe,
        subtitle: supportsVibe ? null : l10n.pasteActionVibeUnsupportedSubtitle,
        muted: !supportsVibe,
      ),
      _ActionSpec(
        action: ClipboardImageAction.importToBoard,
        icon: Icons.dashboard_customize_outlined,
        title: l10n.pasteActionBoard,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasMetadata = metadata != null && metadata!.hasData;
    final options = _buildOptions(context);
    final defaultOption = options.firstWhere(
      (o) => o.highlight,
      orElse: () => options.first,
    );

    final digitKeys = <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
    ];
    final numpadKeys = <LogicalKeyboardKey>[
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpad6,
      LogicalKeyboardKey.numpad7,
    ];

    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < options.length && i < digitKeys.length; i++) ...{
          SingleActivator(digitKeys[i]): () =>
              Navigator.of(context).pop(options[i].action),
          SingleActivator(numpadKeys[i]): () =>
              Navigator.of(context).pop(options[i].action),
        },
        const SingleActivator(LogicalKeyboardKey.enter): () =>
            Navigator.of(context).pop(defaultOption.action),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
            Navigator.of(context).pop(defaultOption.action),
      },
      child: AppDialogScaffold(
        title: title ?? l10n.pasteDialogTitle,
        width: 420,
        maxHeight: 620,
        minimalChrome: true,
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xs,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 图片预览摘要条
              Container(
                padding: const EdgeInsets.all(AppSpacing.smMd),
                decoration: BoxDecoration(
                  color: colors.mutedBackground.withValues(
                    alpha: AppOpacity.mutedSoft,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Container(
                        width: 56,
                        height: 56,
                        color: colors.cardBackground,
                        child: Image.memory(
                          imageBytes,
                          fit: BoxFit.cover,
                          cacheWidth: 180,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xsSm),
                          AppBadge.pill(
                            label: hasMetadata
                                ? l10n.pasteMetadataDetected
                                : l10n.pasteMetadataNone,
                            variant: hasMetadata
                                ? AppBadgeVariant.primary
                                : AppBadgeVariant.neutral,
                            fontSize: 10.5,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.mdLg),

              // 可选动作列表
              for (var i = 0; i < options.length; i++) ...[
                Opacity(
                  opacity: options[i].muted ? 0.62 : 1.0,
                  child: AppOptionCard<ClipboardImageAction>(
                    key: Key('paste_action_${options[i].action.name}'),
                    value: options[i].action,
                    isSelected: options[i].highlight,
                    icon: options[i].icon,
                    title: '${i + 1}. ${options[i].title}',
                    subtitle: options[i].subtitle,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.smMd,
                    ),
                    onSelected: (action) => Navigator.of(context).pop(action),
                  ),
                ),
                if (i < options.length - 1)
                  const SizedBox(height: AppSpacing.sm),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionSpec {
  final ClipboardImageAction action;
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool highlight;
  final bool muted;

  const _ActionSpec({
    required this.action,
    required this.icon,
    required this.title,
    this.subtitle,
    this.highlight = false,
    this.muted = false,
  });
}

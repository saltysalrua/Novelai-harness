import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:path/path.dart' as p;

/// 水印设置面板 (Notion 极简风格：侧栏仅展示水印图像、位置胶囊与属性微调，画板联动 2D 交互定位)
///
/// 支持能力：
/// - 手动 2D 画板拖拽定位 / 缩放；
/// - 智能选位 (基于图像内容挑选信息量最低区域，可一键应用或每次导出自动重选)；
/// - 自动对比度 (按背景亮度自动加深/提亮水印)；
/// - 盲水印设置 (DCT 频域隐形水印，肉眼不可见，可在元数据弹窗中提取)。
class WatermarkPadPicker extends StatelessWidget {
  final WatermarkConfig config;
  final ValueChanged<WatermarkConfig> onChanged;
  final StudioViewModel? viewModel;
  final Future<PickedFilePayload?> Function()? onPickWatermarkImage;

  const WatermarkPadPicker({
    super.key,
    required this.config,
    required this.onChanged,
    this.viewModel,
    this.onPickWatermarkImage,
  }) : assert(
         viewModel != null || onPickWatermarkImage != null,
         'WatermarkPadPicker requires either viewModel or onPickWatermarkImage',
       );

  Future<void> _pickImage(BuildContext context) async {
    try {
      final picked = onPickWatermarkImage != null
          ? await onPickWatermarkImage!()
          : await viewModel?.pickLocalFile(
              type: PickedFileKind.custom,
              allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
              loadBytes: true,
            );
      if (picked != null && picked.hasBytes) {
        onChanged(
          config.copyWith(
            imagePath: picked.path ?? picked.name,
            imageBytes: picked.bytes,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showAppToast(
          context,
          message: context.l10n.watermarkPickImageFailed(e.toString()),
          tone: AppToastTone.error,
        );
      }
    }
  }

  String _positionLabel(AppLocalizations l10n, double x, double y) {
    if ((x - 0.0).abs() < 0.05 && (y - 0.0).abs() < 0.05) {
      return l10n.watermarkPositionTopLeft;
    }
    if ((x - 1.0).abs() < 0.05 && (y - 0.0).abs() < 0.05) {
      return l10n.watermarkPositionTopRight;
    }
    if ((x - 0.5).abs() < 0.05 && (y - 0.5).abs() < 0.05) {
      return l10n.watermarkPositionCenter;
    }
    if ((x - 0.0).abs() < 0.05 && (y - 1.0).abs() < 0.05) {
      return l10n.watermarkPositionBottomLeft;
    }
    if ((x - 1.0).abs() < 0.05 && (y - 1.0).abs() < 0.05) {
      return l10n.watermarkPositionBottomRight;
    }
    return '${(x * 100).toInt()}%, ${(y * 100).toInt()}%';
  }

  Future<void> _applySmartPosition(BuildContext context) async {
    if (viewModel == null) return;
    final ok = await viewModel!.canvas.applySmartWatermarkPosition();
    if (context.mounted) {
      final l10n = context.l10n;
      showWatermarkSnackBar(
        context,
        ok
            ? l10n.watermarkSmartPositionApplied
            : l10n.watermarkSmartPositionNoImage,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isEditingOnCanvas =
        viewModel?.canvas.isEditingWatermarkPosition ?? false;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowSurface,
      ),
      child: AppSurfaceToneScope(
        tone: AppSurfaceTone.elevated,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. 水印图片选择区 (侧边栏只显示水印图像卡片)
            _buildImagePickerRow(context),
            const SizedBox(height: AppSpacing.md),

            // 2. 位置设置 (手动 2D 画板定位 + 一键智能选位)
            Row(
              children: [
                Text(
                  l10n.watermarkPositionTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                AppIconButton(
                  icon: Icons.auto_awesome,
                  tooltip: l10n.watermarkSmartPositionTooltip,
                  variant: AppIconButtonVariant.ghost,
                  size: 24,
                  iconSize: 13,
                  iconColor: colors.primary,
                  radius: 4,
                  onPressed: () => _applySmartPosition(context),
                ),
                const Spacer(),
                // 位置胶囊：点击开启/关闭画板 2D 交互定位
                _WatermarkPositionPill(
                  label: _positionLabel(l10n, config.posX, config.posY),
                  isSelected: isEditingOnCanvas,
                  onTap: () {
                    if (viewModel != null) {
                      viewModel!.canvas.setEditingWatermarkPosition(
                        !isEditingOnCanvas,
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),

            // 3-4. 智能选位模式 & 自动对比度 (二级内嵌卡片，与外层 elevatedBackground 形成清晰层次)
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: context.flatFallbackBorder,
                boxShadow: context.shadowControl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _WatermarkSwitchRow(
                    title: l10n.watermarkAutoPosition,
                    value: config.autoPosition,
                    onChanged: (v) =>
                        onChanged(config.copyWith(autoPosition: v)),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _WatermarkSwitchRow(
                    title: l10n.watermarkAutoContrast,
                    value: config.autoContrast,
                    onChanged: (v) =>
                        onChanged(config.copyWith(autoContrast: v)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            // 5. 属性微调滑块 (缩放 / 不透明度 / 边距)
            AppNumberSlider(
              title: l10n.watermarkScalePercent,
              value: config.scalePercent,
              min: 1.0,
              max: 50.0,
              fractionDigits: 1,
              onChanged: (v) => onChanged(config.copyWith(scalePercent: v)),
            ),
            const SizedBox(height: 6),
            AppNumberSlider(
              title: l10n.watermarkOpacityPercent,
              value: config.opacity * 100.0,
              min: 10.0,
              max: 100.0,
              fractionDigits: 0,
              onChanged: (v) => onChanged(config.copyWith(opacity: v / 100.0)),
            ),
            const SizedBox(height: 6),
            AppNumberSlider(
              title: l10n.watermarkMarginPercent,
              value: config.marginPercent,
              min: 0.0,
              max: 20.0,
              fractionDigits: 1,
              onChanged: (v) => onChanged(config.copyWith(marginPercent: v)),
            ),
            const SizedBox(height: AppSpacing.md),

            // 6. 盲水印 (DCT 频域隐形水印)
            _buildBlindWatermarkSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildBlindWatermarkSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: context.flatFallbackBorder,
        boxShadow: context.shadowControl,
      ),
      child: AppSurfaceToneScope(
        tone: AppSurfaceTone.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 13,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.watermarkBlindTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              l10n.watermarkBlindSubtitle,
              style: TextStyle(fontSize: 10, color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Text(
                  l10n.charPromptEnable,
                  style: TextStyle(fontSize: 12, color: colors.textPrimary),
                ),
                const Spacer(),
                AppSwitch(
                  value: config.blindEnabled,
                  onChanged: (v) => onChanged(config.copyWith(blindEnabled: v)),
                ),
              ],
            ),
            AppPanelReveal(
              visible: config.blindEnabled,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Builder(
                      builder: (fieldContext) => TextFormField(
                        initialValue: config.blindText,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textPrimary,
                        ),
                        decoration: appSoftInputDecoration(
                          fieldContext,
                          hintText: l10n.watermarkBlindTextHint,
                          singleLine: true,
                        ),
                        onChanged: (v) =>
                            onChanged(config.copyWith(blindText: v)),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppNumberSlider.integer(
                      title: l10n.watermarkBlindStrength,
                      value: config.blindStrength,
                      min: 1,
                      max: 5,
                      onChanged: (v) =>
                          onChanged(config.copyWith(blindStrength: v)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePickerRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final canPickImage = onPickWatermarkImage != null || viewModel != null;
    if (config.imageBytes != null && config.imageBytes!.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: context.flatFallbackBorder,
          boxShadow: context.shadowControl,
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Image.memory(
                config.imageBytes!,
                width: 42,
                height: 42,
                fit: BoxFit.contain,
                cacheWidth: 128,
                gaplessPlayback: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    config.imagePath != null
                        ? p.basename(config.imagePath!)
                        : l10n.watermarkLoadedImage,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            AppIconButton(
              icon: Icons.file_upload_outlined,
              tooltip: l10n.watermarkChangeImageTooltip,
              size: 30,
              iconSize: 18,
              onPressed: canPickImage ? () => _pickImage(context) : null,
            ),
            AppIconButton(
              icon: Icons.close_rounded,
              tooltip: l10n.watermarkClearImageTooltip,
              size: 30,
              iconSize: 18,
              iconColor: colors.error,
              onPressed: () => onChanged(config.copyWith(clearImage: true)),
            ),
          ],
        ),
      );
    }

    return AppTactileSurface(
      tier: AppTactileTier.card,
      onTap: canPickImage ? () => _pickImage(context) : null,
      padding: const EdgeInsets.symmetric(
        vertical: 14,
        horizontal: AppSpacing.md,
      ),
      backgroundColor: colors.cardBackground,
      hoverColor: context.groupedRowHoverColor,
      borderColor: context.flatFallbackBorderColor,
      hoverBorderColor: context.isFlatShadowMode ? colors.borderHover : null,
      boxShadow: context.shadowControl,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      semanticButton: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.add_photo_alternate_outlined,
            size: 18,
            color: colors.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            l10n.watermarkSelectLocalImage,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 水印面板轻提示
void showWatermarkSnackBar(BuildContext context, String message) {
  showAppToast(
    context,
    message: message,
    tone: AppToastTone.info,
    duration: AppToastDurations.short,
  );
}

/// 水印面板内嵌开关行 (置于二级 cardBackground 容器中，整行可点击并带悬停反馈)
class _WatermarkSwitchRow extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _WatermarkSwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MergeSemantics(
      child: AppTactileSurface(
        tier: AppTactileTier.row,
        onTap: () => onChanged(!value),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        hoverColor: context.groupedRowHoverColor,
        borderRadius: BorderRadius.circular(AppRadius.smMd),
        focusBorderRadius: BorderRadius.circular(AppRadius.smMd),
        semanticToggled: value,
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            ExcludeSemantics(
              child: AppSwitch(
                value: value,
                onChanged: onChanged,
                semanticLabel: title,
                canRequestFocus: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 水印位置胶囊 (复用角色位置设定中的胶囊视觉与交互)
class _WatermarkPositionPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _WatermarkPositionPill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = isSelected ? colors.onPrimary : colors.primary;
    return Tooltip(
      message: context.l10n.watermarkPositionPillTooltip,
      child: AppTactileSurface(
        tier: AppTactileTier.button,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 3,
        ),
        backgroundColor: isSelected ? colors.primary : colors.cardBackground,
        hoverColor: isSelected
            ? Color.alphaBlend(
                colors.onPrimary.withValues(alpha: 0.12),
                colors.primary,
              )
            : context.groupedRowHoverColor,
        borderColor: isSelected ? null : context.flatFallbackBorderColor,
        hoverBorderColor: !isSelected && context.isFlatShadowMode
            ? colors.borderHover
            : null,
        boxShadow: isSelected ? null : context.shadowControl,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        semanticButton: true,
        semanticSelected: isSelected,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.open_with_rounded, size: 12, color: foreground),
            const SizedBox(width: AppSpacing.xs),
            Text(
              context.l10n.watermarkPositionPillLabel(label),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

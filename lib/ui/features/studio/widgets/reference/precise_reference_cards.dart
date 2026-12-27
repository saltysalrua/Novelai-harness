part of '../precise_reference_page.dart';

/// 单张精准参考图卡片 (无业务状态，纯参数驱动)
class _PreciseReferenceCard extends StatelessWidget {
  final int index;
  final NaiPreciseReference reference;
  final NaiModel model;
  final void Function({
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  })
  onChanged;
  final VoidCallback onRemove;

  const _PreciseReferenceCard({
    super.key,
    required this.index,
    required this.reference,
    required this.model,
    required this.onChanged,
    required this.onRemove,
  });

  String _typeLabel(BuildContext context, NaiPreciseRefType type) {
    final l10n = context.l10n;
    return switch (type) {
      NaiPreciseRefType.character => l10n.referenceTypeCharacter,
      NaiPreciseRefType.characterAndStyle =>
        l10n.referenceTypeCharacterAndStyle,
      NaiPreciseRefType.style => l10n.referenceTypeStyle,
      NaiPreciseRefType.outfit => l10n.referenceTypeOutfit,
    };
  }

  IconData _typeIcon(NaiPreciseRefType type) {
    return switch (type) {
      NaiPreciseRefType.character => Icons.person_outline_rounded,
      NaiPreciseRefType.characterAndStyle => Icons.auto_awesome_outlined,
      NaiPreciseRefType.style => Icons.brush_outlined,
      NaiPreciseRefType.outfit => Icons.checkroom_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final supportsOutfit = model.supportsOutfitReferences;
    final supportsFidelity = model.supportsPreciseReferenceFidelity;
    final strengthMax = model.preciseReferenceStrengthMax;
    final isOutfitIgnored =
        reference.type.requiresOutfitSupport && !supportsOutfit;

    final availableTypes = <NaiPreciseRefType>[
      NaiPreciseRefType.character,
      NaiPreciseRefType.characterAndStyle,
      NaiPreciseRefType.style,
      if (supportsOutfit || reference.type == NaiPreciseRefType.outfit)
        NaiPreciseRefType.outfit,
    ];

    final showPreferSameOutfit =
        supportsOutfit && reference.type.supportsPreferSameOutfit;

    final title =
        (reference.fileName != null && reference.fileName!.trim().isNotEmpty)
        ? reference.fileName!.trim()
        : l10n.referenceImageItemTitle(index + 1);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: reference.enabled ? colors.borderDefault : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部：缩略图 + 名称 + 开关 + 删除
          Row(
            children: [
              _ThumbnailButton(
                bytes: reference.imageBytes,
                enabled: reference.enabled,
                fallbackIcon: Icons.style_outlined,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: reference.enabled
                            ? colors.textPrimary
                            : colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    AppBadge.pill(
                      label: _typeLabel(context, reference.type),
                      variant: reference.enabled && !isOutfitIgnored
                          ? AppBadgeVariant.primary
                          : AppBadgeVariant.neutral,
                      fontSize: 10,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AppSwitch(
                value: reference.enabled,
                width: 34,
                height: 20,
                onChanged: (v) => onChanged(enabled: v),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: onRemove,
              ),
            ],
          ),

          if (isOutfitIgnored) ...[
            const SizedBox(height: AppSpacing.sm),
            _NoticeBanner(
              icon: Icons.warning_amber_rounded,
              text: l10n.referenceOutfitUnsupportedBadge,
              toneColor: colors.warning,
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // 参考类型选择
          AppDropdown<NaiPreciseRefType>(
            value: reference.type,
            enabled: reference.enabled,
            variant: AppDropdownVariant.compact,
            searchable: false,
            items: availableTypes
                .map(
                  (t) => AppDropdownItem<NaiPreciseRefType>(
                    value: t,
                    label: _typeLabel(context, t),
                    icon: _typeIcon(t),
                  ),
                )
                .toList(),
            onChanged: (v) => onChanged(type: v),
          ),

          // V5: 倾向相同服装开关 (仅 Character / Character & Style)
          if (showPreferSameOutfit) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.referencePreferSameOutfit,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: reference.enabled
                          ? colors.textSecondary
                          : colors.textMuted,
                    ),
                  ),
                ),
                AppSwitch(
                  value: reference.preferSameOutfit,
                  width: 34,
                  height: 20,
                  onChanged: reference.enabled
                      ? (v) => onChanged(preferSameOutfit: v)
                      : null,
                ),
              ],
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // 参考强度滑块 (V5: 0~5.0, V4.5: 0~1.0, 均支持输入框负值/超限)
          AppNumberSlider(
            title: l10n.referenceStrength,
            value: reference.strength,
            min: 0.0,
            max: strengthMax,
            step: 0.01,
            fractionDigits: 2,
            enabled: reference.enabled,
            allowNegativeInput: true,
            uncapInput: true,
            onChanged: (v) => onChanged(strength: v),
          ),

          // 保真度滑块 (仅 V4.5 显示；V5 已移除，强制 fidelity = 1.0)
          if (supportsFidelity) ...[
            const SizedBox(height: AppSpacing.md),
            AppNumberSlider(
              title: l10n.referenceFidelity,
              value: reference.fidelity,
              min: 0.0,
              max: 1.0,
              step: 0.01,
              fractionDigits: 2,
              enabled: reference.enabled,
              allowNegativeInput: true,
              uncapInput: true,
              onChanged: (v) => onChanged(fidelity: v),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单条 Vibe Transfer 卡片 (无业务状态，纯参数驱动)
class _VibeReferenceCard extends StatelessWidget {
  final NaiVibeReference vibe;
  final NaiModel model;
  final bool isEncoding;
  final void Function({
    double? strength,
    double? informationExtracted,
    bool? enabled,
  })
  onChanged;
  final VoidCallback onEncodeNow;
  final VoidCallback onRemove;

  const _VibeReferenceCard({
    super.key,
    required this.vibe,
    required this.model,
    required this.isEncoding,
    required this.onChanged,
    required this.onEncodeNow,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isEncodedMode = model.usesEncodedVibeTransfer;
    final hasEncoding = vibe.hasValidEncodingFor(model);
    final needsEncode = vibe.needsServerEncodingFor(model);
    final missingForModel =
        model.supportsVibeTransfer &&
        !vibe.isEffectiveFor(model) &&
        vibe.enabled;

    final String statusLabel;
    final AppBadgeVariant statusVariant;
    if (!model.supportsVibeTransfer) {
      statusLabel = l10n.vibeStatusUnsupported;
      statusVariant = AppBadgeVariant.neutral;
    } else if (!isEncodedMode) {
      statusLabel = vibe.hasRawImage
          ? l10n.vibeStatusRawV3
          : l10n.vibeStatusMissingSource;
      statusVariant = vibe.hasRawImage
          ? AppBadgeVariant.primary
          : AppBadgeVariant.warning;
    } else if (hasEncoding) {
      statusLabel = l10n.vibeStatusEncoded;
      statusVariant = AppBadgeVariant.success;
    } else if (vibe.hasRawImage) {
      statusLabel = l10n.vibeStatusNeedsEncode;
      statusVariant = AppBadgeVariant.warning;
    } else {
      statusLabel = l10n.vibeStatusMissingModelEncoding;
      statusVariant = AppBadgeVariant.warning;
    }

    // 只有持有原图时才允许修改信息提取度 (纯预编码文件固定只读)
    final canEditInfo = vibe.enabled && vibe.hasRawImage;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: vibe.enabled ? colors.borderDefault : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ThumbnailButton(
                bytes: vibe.previewBytes,
                enabled: vibe.enabled,
                fallbackIcon: Icons.auto_awesome_motion_outlined,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vibe.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: vibe.enabled
                            ? colors.textPrimary
                            : colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppBadge.pill(
                          label: statusLabel,
                          variant: vibe.enabled
                              ? statusVariant
                              : AppBadgeVariant.neutral,
                          fontSize: 10,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AppSwitch(
                value: vibe.enabled,
                width: 34,
                height: 20,
                onChanged: (v) => onChanged(enabled: v),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: onRemove,
              ),
            ],
          ),

          if (needsEncode && vibe.enabled) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                AppActionButton(
                  label: isEncoding ? l10n.vibeEncodingNow : l10n.vibeEncodeNow,
                  icon: Icons.memory_rounded,
                  variant: AppActionButtonVariant.outlined,
                  isLoading: isEncoding,
                  onPressed: isEncoding ? null : onEncodeNow,
                ),
              ],
            ),
          ],

          if (missingForModel) ...[
            const SizedBox(height: AppSpacing.sm),
            _NoticeBanner(
              icon: Icons.warning_amber_rounded,
              text: isEncodedMode
                  ? l10n.vibeMissingEncodingHint
                  : l10n.vibeV3MissingImageHint,
              toneColor: colors.warning,
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // 参考强度滑块 (0.0 ~ 1.0，支持负值或超限输入)
          AppNumberSlider(
            title: l10n.referenceStrength,
            value: vibe.strength,
            min: 0.0,
            max: 1.0,
            step: 0.01,
            fractionDigits: 2,
            enabled: vibe.enabled,
            allowNegativeInput: true,
            uncapInput: true,
            onChanged: (v) => onChanged(strength: v),
          ),

          const SizedBox(height: AppSpacing.md),

          // 信息提取度滑块 (0.01 ~ 1.0；纯预编码无原图时锁定)
          AppNumberSlider(
            title: l10n.vibeInfoExtracted,
            value: vibe.informationExtracted,
            min: 0.01,
            max: 1.0,
            step: 0.01,
            fractionDigits: 2,
            enabled: canEditInfo,
            onChanged: (v) => onChanged(informationExtracted: v),
          ),
        ],
      ),
    );
  }
}

/// 单张图生图 (Img2Img) 底图卡片 (无业务状态，纯参数驱动)
class _Img2ImgReferenceCard extends StatelessWidget {
  final NaiImg2ImgReference reference;
  final ({int width, int height})? targetResolution;
  final void Function({double? strength, double? noise, bool? enabled})
  onChanged;
  final VoidCallback? onSyncResolution;
  final VoidCallback onRemove;

  const _Img2ImgReferenceCard({
    required this.reference,
    required this.targetResolution,
    required this.onChanged,
    required this.onSyncResolution,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title =
        (reference.fileName != null && reference.fileName!.trim().isNotEmpty)
        ? reference.fileName!.trim()
        : l10n.img2imgDefaultName;
    final dimsLabel = reference.hasDimensions
        ? '${reference.width} × ${reference.height}'
        : null;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: reference.enabled ? colors.borderDefault : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ThumbnailButton(
                bytes: reference.imageBytes,
                enabled: reference.enabled,
                fallbackIcon: Icons.transform_outlined,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: reference.enabled
                            ? colors.textPrimary
                            : colors.textMuted,
                      ),
                    ),
                    if (dimsLabel != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      AppBadge.pill(
                        label: dimsLabel,
                        variant: reference.enabled
                            ? AppBadgeVariant.primary
                            : AppBadgeVariant.neutral,
                        fontSize: 10,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AppSwitch(
                value: reference.enabled,
                width: 34,
                height: 20,
                onChanged: (v) => onChanged(enabled: v),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: onRemove,
              ),
            ],
          ),

          if (targetResolution != null && onSyncResolution != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppActionButton(
              label: l10n.img2imgSyncResolution(
                targetResolution!.width,
                targetResolution!.height,
              ),
              icon: Icons.aspect_ratio_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: onSyncResolution,
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          AppNumberSlider(
            title: l10n.img2imgStrength,
            value: reference.clampedStrength,
            min: NaiImg2ImgReference.minStrength,
            max: NaiImg2ImgReference.maxStrength,
            step: 0.01,
            fractionDigits: 2,
            enabled: reference.enabled,
            onChanged: (v) => onChanged(strength: v),
          ),

          const SizedBox(height: AppSpacing.md),

          AppNumberSlider(
            title: l10n.img2imgNoise,
            value: reference.clampedNoise,
            min: NaiImg2ImgReference.minNoise,
            max: NaiImg2ImgReference.maxNoise,
            step: 0.01,
            fractionDigits: 2,
            enabled: reference.enabled,
            onChanged: (v) => onChanged(noise: v),
          ),
        ],
      ),
    );
  }
}

class _ThumbnailButton extends StatelessWidget {
  final Uint8List? bytes;
  final bool enabled;
  final IconData fallbackIcon;

  const _ThumbnailButton({
    required this.bytes,
    required this.enabled,
    required this.fallbackIcon,
  });

  void _showPreview(BuildContext context, Uint8List data) {
    showImageLightboxBytes(context, data);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = bytes;
    final hasImage = data != null && data.isNotEmpty;

    final box = Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Container(
          width: 52,
          height: 52,
          color: colors.mutedBackground,
          alignment: Alignment.center,
          child: hasImage
              ? Image.memory(
                  data,
                  fit: BoxFit.cover,
                  width: 52,
                  height: 52,
                  gaplessPlayback: true,
                  cacheWidth: 160,
                )
              : Icon(fallbackIcon, size: 22, color: colors.textMuted),
        ),
      ),
    );

    if (!hasImage) return box;
    return AppTactilePressable(
      tier: AppTactileTier.card,
      onTap: () => _showPreview(context, data),
      child: box,
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color toneColor;

  const _NoticeBanner({
    required this.icon,
    required this.text,
    required this.toneColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: toneColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: toneColor.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: toneColor),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

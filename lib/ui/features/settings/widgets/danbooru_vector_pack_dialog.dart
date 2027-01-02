import 'dart:async';

import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';

/// Danbooru 向量底包档位选择与在线下载弹窗
///
/// 使用 `AppDialogScaffold(minimalChrome: true)`：
/// - 优先拉取 GitHub Releases 的 `manifest.json`，失败自动回退内置 6 档目录；
/// - 展示 50k / 80k / 182k × (1-BIT / INT4) 档位卡片、已安装标记、实时下载进度条；
/// - 底部支持粘贴自定义直链直接下载（如镜像或 Cloudflare R2）。
class DanbooruVectorPackDialog extends StatefulWidget {
  final DanbooruVectorIndexInfo? installedInfo;
  final String initialCustomUrl;
  final SettingsController? controller;

  const DanbooruVectorPackDialog({
    super.key,
    this.installedInfo,
    this.initialCustomUrl = '',
    this.controller,
  });

  static Future<DanbooruVectorIndexInfo?> show(
    BuildContext context, {
    DanbooruVectorIndexInfo? installedInfo,
    String initialCustomUrl = '',
    SettingsController? controller,
  }) {
    return AppDialogScaffold.show<DanbooruVectorIndexInfo>(
      context: context,
      builder: (_) => DanbooruVectorPackDialog(
        installedInfo: installedInfo,
        initialCustomUrl: initialCustomUrl,
        controller: controller,
      ),
    );
  }

  @override
  State<DanbooruVectorPackDialog> createState() =>
      _DanbooruVectorPackDialogState();
}

class _DanbooruVectorPackDialogState extends State<DanbooruVectorPackDialog> {
  late final SettingsController _controller;
  late final bool _ownsController;
  late final TextEditingController _customUrlController;
  late final SmoothWheelScrollController _scrollController;
  late final ValueNotifier<({double? ratio, String text})> _progressNotifier;

  List<DanbooruVectorPackOption> _packs =
      DanbooruVectorPackCatalog.builtinPacks;
  String? _downloadingKey;
  String _errorText = '';

  bool get _isBusy => _downloadingKey != null;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    _customUrlController = TextEditingController(text: widget.initialCustomUrl);
    _scrollController = SmoothWheelScrollController();
    _progressNotifier = ValueNotifier<({double? ratio, String text})>((
      ratio: null,
      text: '',
    ));
    unawaited(_refreshManifest());
  }

  @override
  void dispose() {
    _progressNotifier.dispose();
    _scrollController.dispose();
    _customUrlController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _refreshManifest() async {
    final fetched = await _controller.fetchAvailableDanbooruVectorPacks();
    if (!mounted) return;
    setState(() => _packs = fetched);
  }

  bool _isSameAsInstalled(DanbooruVectorPackOption pack) {
    final cur = widget.installedInfo;
    if (cur == null) return false;
    return cur.count == pack.count &&
        cur.dimensions == pack.dimensions &&
        cur.quantization == pack.quantization;
  }

  String _tierLabel(AppLocalizations l10n, String tier) => switch (tier) {
    '50k' => l10n.settingsDanbooruVectorPackTier50k,
    '80k' => l10n.settingsDanbooruVectorPackTier80k,
    'full' => l10n.settingsDanbooruVectorPackTierFull,
    _ => tier,
  };

  Future<void> _startDownload({
    required String key,
    required String url,
    String? expectedSha256,
  }) async {
    if (_isBusy) return;
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return;
    _progressNotifier.value = (
      ratio: null,
      text: context.l10n.settingsDanbooruVectorIndexDownloading,
    );
    setState(() {
      _downloadingKey = key;
      _errorText = '';
    });
    try {
      final info = await _controller.installDanbooruVectorFromUrl(
        cleanUrl,
        expectedSha256: expectedSha256,
        onProgress: (received, total) {
          if (!mounted) return;
          final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
          if (total != null && total > 0) {
            final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
            _progressNotifier.value = (
              ratio: (received / total).clamp(0.0, 1.0),
              text: '$recMb / $totMb MB',
            );
          } else {
            _progressNotifier.value = (ratio: null, text: '$recMb MB');
          }
        },
      );
      if (!mounted) return;
      Navigator.of(context).pop(info);
    } catch (e) {
      if (!mounted) return;
      _progressNotifier.value = (ratio: null, text: '');
      setState(() {
        _downloadingKey = null;
        _errorText = e.toString();
      });
    }
  }

  Widget _buildPackRow(BuildContext context, DanbooruVectorPackOption pack) {
    final colors = context.colors;
    final l10n = context.l10n;
    final installed = _isSameAsInstalled(pack);
    final isDownloadingThis = _downloadingKey == pack.file;

    final actionButton = isDownloadingThis
        ? ValueListenableBuilder<({double? ratio, String text})>(
            valueListenable: _progressNotifier,
            builder: (context, progress, _) => AppActionButton(
              icon: Icons.cloud_download_rounded,
              label: progress.text,
              stableLabels: <String>[
                l10n.commonDownload,
                l10n.settingsDanbooruVectorIndexDownloading,
                '999.9 / 999.9 MB',
              ],
              height: AppFormMetrics.toolbarHeight,
              variant: installed
                  ? AppActionButtonVariant.outlined
                  : AppActionButtonVariant.primary,
              isLoading: true,
              onPressed: null,
            ),
          )
        : AppActionButton(
            icon: Icons.cloud_download_rounded,
            label: l10n.commonDownload,
            stableLabels: <String>[
              l10n.commonDownload,
              l10n.settingsDanbooruVectorIndexDownloading,
              '999.9 / 999.9 MB',
            ],
            height: AppFormMetrics.toolbarHeight,
            variant: installed
                ? AppActionButtonVariant.outlined
                : AppActionButtonVariant.primary,
            isLoading: false,
            onPressed: _isBusy
                ? null
                : () => _startDownload(
                    key: pack.file,
                    url: pack.downloadUrl,
                    expectedSha256: pack.sha256,
                  ),
          );

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smMd,
      ),
      decoration: BoxDecoration(
        color: installed ? colors.primaryTint : colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: installed
            ? Border.all(color: colors.primary)
            : context.surfaceBorder,
        boxShadow: context.shadowControl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 400;
              final metadata = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${_tierLabel(l10n, pack.tier)} · ${pack.quantLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (installed) ...[
                        const SizedBox(width: AppSpacing.sm),
                        AppBadge(
                          label: l10n.settingsDanbooruVectorPackInstalledBadge,
                          variant: AppBadgeVariant.primary,
                          shape: AppBadgeShape.rounded,
                          fontSize: 10,
                          animate: false,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${l10n.settingsDanbooruVectorIndexInfo(pack.count, pack.dimensions, pack.quantLabel, pack.sizeMb.toStringAsFixed(1))} · ${pack.model}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              );

              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    metadata,
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: Alignment.centerRight,
                      child: actionButton,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: metadata),
                  const SizedBox(width: AppSpacing.smMd),
                  actionButton,
                ],
              );
            },
          ),
          AppPanelReveal(
            visible: isDownloadingThis,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: isDownloadingThis
                  ? ValueListenableBuilder<({double? ratio, String text})>(
                      valueListenable: _progressNotifier,
                      builder: (context, progress, _) =>
                          AppProgressBar(value: progress.ratio, height: 4),
                    )
                  : const AppProgressBar(value: 0, height: 4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final isCustomDownloading = _downloadingKey == '__custom__';

    return AppDialogScaffold(
      title: l10n.settingsDanbooruVectorPackDialogTitle,
      width: 520,
      minimalChrome: true,
      barrierDismissible: !_isBusy,
      onClose: _isBusy ? null : () => Navigator.of(context).pop(),
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xs,
            AppSpacing.xl,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final pack in _packs) _buildPackRow(context, pack),
              const SizedBox(height: AppSpacing.xsSm),
              if (isCustomDownloading)
                ValueListenableBuilder<({double? ratio, String text})>(
                  valueListenable: _progressNotifier,
                  builder: (context, progress, _) => AppInputActionRow(
                    controller: _customUrlController,
                    hintText: l10n.settingsDanbooruVectorPackCustomUrlHint,
                    enabled: false,
                    maxWidth: null,
                    fillColor: colors.cardBackground,
                    actionIcon: Icons.link_rounded,
                    actionLabel: progress.text,
                    actionStableLabels: <String>[
                      l10n.commonDownload,
                      l10n.settingsDanbooruVectorIndexDownloading,
                      '999.9 / 999.9 MB',
                    ],
                    actionLoading: true,
                    onActionPressed: null,
                  ),
                )
              else
                AppInputActionRow(
                  controller: _customUrlController,
                  hintText: l10n.settingsDanbooruVectorPackCustomUrlHint,
                  enabled: !_isBusy,
                  maxWidth: null,
                  fillColor: colors.cardBackground,
                  actionIcon: Icons.link_rounded,
                  actionLabel: l10n.commonDownload,
                  actionStableLabels: <String>[
                    l10n.commonDownload,
                    l10n.settingsDanbooruVectorIndexDownloading,
                    '999.9 / 999.9 MB',
                  ],
                  actionLoading: false,
                  onActionPressed: _isBusy
                      ? null
                      : () => _startDownload(
                          key: '__custom__',
                          url: _customUrlController.text,
                        ),
                ),
              AppPanelReveal(
                visible: isCustomDownloading,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: isCustomDownloading
                      ? ValueListenableBuilder<({double? ratio, String text})>(
                          valueListenable: _progressNotifier,
                          builder: (context, progress, _) =>
                              AppProgressBar(value: progress.ratio, height: 4),
                        )
                      : const AppProgressBar(value: 0, height: 4),
                ),
              ),
              AppPanelReveal(
                visible: _errorText.isNotEmpty,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.smMd),
                  child: AppStatusBanner(isSuccess: false, message: _errorText),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.close,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

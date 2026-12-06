import 'package:flutter/material.dart';

import '../../../../data/services/danbooru_vector_index_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_dialog_scaffold.dart';
import 'settings_shared.dart';

/// Danbooru 向量底包档位选择与在线下载弹窗
///
/// 使用 `AppDialogScaffold(minimalChrome: true)`：
/// - 优先拉取 GitHub Releases 的 `manifest.json`，失败自动回退内置 6 档目录；
/// - 展示 50k / 80k / 182k × (1-BIT / INT4) 档位卡片、已安装标记、实时下载进度条；
/// - 底部支持粘贴自定义直链直接下载（如镜像或 Cloudflare R2）。
class DanbooruVectorPackDialog extends StatefulWidget {
  final DanbooruVectorIndexInfo? installedInfo;
  final String initialCustomUrl;

  const DanbooruVectorPackDialog({
    super.key,
    this.installedInfo,
    this.initialCustomUrl = '',
  });

  static Future<DanbooruVectorIndexInfo?> show(
    BuildContext context, {
    DanbooruVectorIndexInfo? installedInfo,
    String initialCustomUrl = '',
  }) {
    return AppDialogScaffold.show<DanbooruVectorIndexInfo>(
      context: context,
      builder: (_) => DanbooruVectorPackDialog(
        installedInfo: installedInfo,
        initialCustomUrl: initialCustomUrl,
      ),
    );
  }

  @override
  State<DanbooruVectorPackDialog> createState() =>
      _DanbooruVectorPackDialogState();
}

class _DanbooruVectorPackDialogState extends State<DanbooruVectorPackDialog> {
  late final TextEditingController _customUrlController;

  List<DanbooruVectorPackOption> _packs = DanbooruVectorPackCatalog.builtinPacks;
  String? _downloadingKey;
  double? _progressRatio;
  String _progressText = '';
  String _errorText = '';

  bool get _isBusy => _downloadingKey != null;

  @override
  void initState() {
    super.initState();
    _customUrlController = TextEditingController(text: widget.initialCustomUrl);
    _refreshManifest();
  }

  @override
  void dispose() {
    _customUrlController.dispose();
    super.dispose();
  }

  Future<void> _refreshManifest() async {
    final fetched = await DanbooruVectorIndexService.instance
        .fetchAvailablePacks();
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
    setState(() {
      _downloadingKey = key;
      _progressRatio = null;
      _progressText = context.l10n.settingsDanbooruVectorIndexDownloading;
      _errorText = '';
    });
    try {
      final info = await DanbooruVectorIndexService.instance.installFromUrl(
        cleanUrl,
        expectedSha256: expectedSha256,
        onProgress: (received, total) {
          if (!mounted) return;
          final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
          if (total != null && total > 0) {
            final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
            setState(() {
              _progressRatio = (received / total).clamp(0.0, 1.0);
              _progressText = '$recMb / $totMb MB';
            });
          } else {
            setState(() {
              _progressRatio = null;
              _progressText = '$recMb MB';
            });
          }
        },
      );
      if (!mounted) return;
      Navigator.of(context).pop(info);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloadingKey = null;
        _progressRatio = null;
        _progressText = '';
        _errorText = e.toString();
      });
    }
  }

  Widget _buildPackRow(BuildContext context, DanbooruVectorPackOption pack) {
    final colors = context.colors;
    final l10n = context.l10n;
    final installed = _isSameAsInstalled(pack);
    final isDownloadingThis = _downloadingKey == pack.file;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: installed ? colors.primaryTint : colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: installed ? colors.primary : colors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${_tierLabel(l10n, pack.tier)} · ${pack.quantLabel}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (installed) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Text(
                              l10n.settingsDanbooruVectorPackInstalledBadge,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${pack.count} 词 · ${pack.dimensions}d · ${pack.model} · ${pack.sizeMb.toStringAsFixed(1)} MB',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AppActionButton(
                icon: Icons.cloud_download_rounded,
                label: isDownloadingThis
                    ? _progressText
                    : l10n.settingsDanbooruVectorIndexDownload,
                variant: installed
                    ? AppActionButtonVariant.outlined
                    : AppActionButtonVariant.primary,
                isLoading: isDownloadingThis,
                onPressed: _isBusy
                    ? null
                    : () => _startDownload(
                        key: pack.file,
                        url: pack.downloadUrl,
                        expectedSha256: pack.sha256,
                      ),
              ),
            ],
          ),
          if (isDownloadingThis) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: _progressRatio,
                minHeight: 4,
              ),
            ),
          ],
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
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final pack in _packs) _buildPackRow(context, pack),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _customUrlController,
                        enabled: !_isBusy,
                        style: const TextStyle(fontSize: 12),
                        decoration: settingsSoftInputDecoration(
                          context,
                          hintText: l10n.settingsDanbooruVectorPackCustomUrlHint,
                          fillColor: colors.cardBackground,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AppActionButton(
                    icon: Icons.link_rounded,
                    label: isCustomDownloading
                        ? _progressText
                        : l10n.settingsDanbooruVectorIndexDownload,
                    isLoading: isCustomDownloading,
                    onPressed: _isBusy
                        ? null
                        : () => _startDownload(
                            key: '__custom__',
                            url: _customUrlController.text,
                          ),
                  ),
                ],
              ),
              if (isCustomDownloading) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: LinearProgressIndicator(
                    value: _progressRatio,
                    minHeight: 4,
                  ),
                ),
              ],
              if (_errorText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 14,
                      color: colors.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _errorText,
                        style: TextStyle(fontSize: 12, color: colors.error),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.close,
          variant: AppActionButtonVariant.ghost,
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';
import 'package:novelai_harness/data/services/prompt_library_mention.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/context_menu.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 词库画廊中的系列收纳堆叠卡片：
/// - 展示 1~4 张成员拼贴预览图、系列名、成员数与分类构成
/// - 点击进入该系列浏览全部形态；支持一键发送整个系列到助手、收录词条、重命名与解散
class PromptSeriesCard extends StatelessWidget {
  final PromptLibrarySeriesGroup group;
  final VoidCallback onOpen;
  final VoidCallback onSendToAgent;
  final VoidCallback onManageMembers;
  final VoidCallback onRename;
  final VoidCallback onDissolve;
  final bool loadImage;
  final bool compact;

  const PromptSeriesCard({
    super.key,
    required this.group,
    required this.onOpen,
    required this.onSendToAgent,
    required this.onManageMembers,
    required this.onRename,
    required this.onDissolve,
    this.loadImage = true,
    this.compact = false,
  });

  void _showContextMenu(BuildContext context, Offset position) {
    final l10n = context.l10n;
    showStudioContextMenu(
      context,
      position: position,
      actions: [
        ContextMenuItem(
          icon: Icons.layers_outlined,
          label: l10n.libraryMenuOpenSeries,
          onTap: onOpen,
        ),
        ContextMenuItem(
          icon: Icons.chat_bubble_outline_rounded,
          label: l10n.libraryMenuSendToAgent,
          onTap: onSendToAgent,
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          icon: Icons.playlist_add_rounded,
          label: l10n.librarySeriesAddMembers,
          onTap: onManageMembers,
        ),
        ContextMenuItem(
          icon: Icons.drive_file_rename_outline_rounded,
          label: l10n.libraryMenuRenameSeries,
          onTap: onRename,
        ),
        ContextMenuItem(
          icon: Icons.link_off_rounded,
          label: l10n.libraryMenuDissolveSeries,
          onTap: onDissolve,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final previews = group.previewImagePaths
        .where((p) => !PromptImageProbe.isKnownMissing(p))
        .toList(growable: false);
    final memberPreviewText = group.entries
        .take(5)
        .map((e) => e.title.trim())
        .where((t) => t.isNotEmpty)
        .join(' · ');
    final categoriesText = group.categories
        .take(3)
        .map((c) => comboCategoryLabelOf(l10n, c))
        .join(' / ');

    return AppCard(
      onTap: onOpen,
      onContextMenu: (pos) => _showContextMenu(context, pos),
      radius: compact ? AppRadius.md : AppRadius.lg,
      backgroundColor: compact
          ? colors.cardBackground
          : colors.elevatedBackground,
      borderColor: colors.primary.withValues(alpha: 0.28),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (previews.isNotEmpty)
            _SeriesCollageHeader(
              imagePaths: previews,
              countBadge: l10n.librarySeriesCountBadge(group.count),
              loadImage: loadImage,
            ),
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(8, 7, 8, 7)
                : const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.layers_outlined,
                      size: compact ? 13.5 : 15,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 12.5 : 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppBadge.pill(
                      label: l10n.librarySeriesCountBadge(group.count),
                      variant: AppBadgeVariant.primary,
                      fontSize: compact ? 9.5 : 10,
                    ),
                  ],
                ),
                if (memberPreviewText.isNotEmpty) ...[
                  SizedBox(height: compact ? 3 : 4),
                  Text(
                    memberPreviewText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 10.5 : 11.5,
                      height: 1.38,
                      color: colors.textMuted,
                    ),
                  ),
                ],
                if (categoriesText.isNotEmpty) ...[
                  SizedBox(height: compact ? 4 : 5),
                  Text(
                    categoriesText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 10 : 10.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                SizedBox(height: compact ? 6 : 8),
                Row(
                  children: [
                    Expanded(
                      child: _SeriesActionPill(
                        icon: Icons.layers_outlined,
                        label: l10n.libraryMenuOpenSeries,
                        compact: compact,
                        onTap: onOpen,
                      ),
                    ),
                    const SizedBox(width: 4),
                    AppIconButton(
                      icon: Icons.chat_bubble_outline_rounded,
                      tooltip: l10n.libraryMenuSendToAgent,
                      size: compact ? 26 : 28,
                      iconSize: compact ? 13.5 : 14.5,
                      radius: AppRadius.sm,
                      iconColor: colors.primary,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onSendToAgent,
                    ),
                    const SizedBox(width: 2),
                    AppIconButton(
                      icon: Icons.playlist_add_rounded,
                      tooltip: l10n.librarySeriesAddMembers,
                      size: compact ? 26 : 28,
                      iconSize: compact ? 14 : 15,
                      radius: AppRadius.sm,
                      iconColor: colors.textSecondary,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onManageMembers,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SeriesCollageHeader extends StatelessWidget {
  final List<String> imagePaths;
  final String countBadge;
  final bool loadImage;

  const _SeriesCollageHeader({
    required this.imagePaths,
    required this.countBadge,
    required this.loadImage,
  });

  Widget _tile(BuildContext context, String path) {
    final colors = context.colors;
    if (!loadImage) {
      return ColoredBox(color: colors.elevatedBackground);
    }
    return Image(
      image: ResizeImage(
        FileImage(File(path)),
        width: 320,
        height: 320,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(color: colors.elevatedBackground),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const gap = 2.0;

    Widget collage;
    if (imagePaths.length == 1) {
      collage = _tile(context, imagePaths[0]);
    } else if (imagePaths.length == 2) {
      collage = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _tile(context, imagePaths[0])),
          const SizedBox(width: gap),
          Expanded(child: _tile(context, imagePaths[1])),
        ],
      );
    } else if (imagePaths.length == 3) {
      collage = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: _tile(context, imagePaths[0])),
          const SizedBox(width: gap),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _tile(context, imagePaths[1])),
                const SizedBox(height: gap),
                Expanded(child: _tile(context, imagePaths[2])),
              ],
            ),
          ),
        ],
      );
    } else {
      collage = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _tile(context, imagePaths[0])),
                const SizedBox(width: gap),
                Expanded(child: _tile(context, imagePaths[1])),
              ],
            ),
          ),
          const SizedBox(height: gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _tile(context, imagePaths[2])),
                const SizedBox(width: gap),
                Expanded(child: _tile(context, imagePaths[3])),
              ],
            ),
          ),
        ],
      );
    }

    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ColoredBox(color: colors.elevatedBackground, child: collage),
    );
  }
}

class _SeriesActionPill extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool compact;
  final VoidCallback onTap;

  const _SeriesActionPill({
    required this.icon,
    required this.label,
    required this.compact,
    required this.onTap,
  });

  @override
  State<_SeriesActionPill> createState() => _SeriesActionPillState();
}

class _SeriesActionPillState extends State<_SeriesActionPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseBg = Color.alphaBlend(colors.primaryTint, colors.cardBackground);
    final hoverBg = Color.alphaBlend(
      colors.primary.withValues(alpha: isDark ? 0.12 : 0.08),
      baseBg,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          height: 26,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 6 : 8),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : baseBg,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: widget.compact ? 11.5 : 12.5,
                color: colors.primary,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.compact ? 10.5 : 11,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 批量收录/调整词条所属系列的弹窗结果
class PromptSeriesAssignResult {
  final String seriesName;
  final Set<String> selectedIds;
  final Set<String> removedIds;

  const PromptSeriesAssignResult({
    required this.seriesName,
    required this.selectedIds,
    this.removedIds = const {},
  });
}

/// 收录到系列 / 批量管理系列成员弹窗：
/// - 单条模式：快速为单个词条选定已有系列、新建系列或移出系列
/// - 批量模式：指定系列名并勾选任意分类词条（如同一角色不同发型/服装形态）一次性归入
class PromptSeriesAssignDialog extends StatefulWidget {
  final List<PromptComboEntry> allEntries;
  final String initialSeriesName;
  final Set<String> initialSelectedIds;
  final bool singleEntryMode;

  const PromptSeriesAssignDialog({
    super.key,
    required this.allEntries,
    this.initialSeriesName = '',
    this.initialSelectedIds = const {},
    this.singleEntryMode = false,
  });

  static Future<PromptSeriesAssignResult?> show(
    BuildContext context, {
    required List<PromptComboEntry> allEntries,
    String initialSeriesName = '',
    Set<String> initialSelectedIds = const {},
    bool singleEntryMode = false,
  }) {
    return AppDialogScaffold.show<PromptSeriesAssignResult>(
      context: context,
      builder: (_) => PromptSeriesAssignDialog(
        allEntries: allEntries,
        initialSeriesName: initialSeriesName,
        initialSelectedIds: initialSelectedIds,
        singleEntryMode: singleEntryMode,
      ),
    );
  }

  @override
  State<PromptSeriesAssignDialog> createState() =>
      _PromptSeriesAssignDialogState();
}

class _PromptSeriesAssignDialogState extends State<PromptSeriesAssignDialog> {
  late final TextEditingController _nameController;
  late final Set<String> _selectedIds;
  late final Set<String> _originalIds;
  String _searchQuery = '';
  String _categoryFilter = '全部';

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.initialSeriesName.trim())
          ..addListener(() {
            if (mounted) setState(() {});
          });
    _selectedIds = Set<String>.from(widget.initialSelectedIds);
    _originalIds = Set<String>.from(widget.initialSelectedIds);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit({bool removeOnly = false}) {
    if (removeOnly) {
      Navigator.of(context).pop(
        PromptSeriesAssignResult(
          seriesName: '',
          selectedIds: const {},
          removedIds: _originalIds,
        ),
      );
      return;
    }
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    final removed = _originalIds.difference(_selectedIds);
    Navigator.of(context).pop(
      PromptSeriesAssignResult(
        seriesName: name,
        selectedIds: Set<String>.from(_selectedIds),
        removedIds: removed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final existingSeries = listLibrarySeriesNames(widget.allEntries);
    final currentName = _nameController.text.trim();
    final currentNameLower = currentName.toLowerCase();

    final categories = <String>{'全部'};
    for (final e in widget.allEntries) {
      final cat = e.category.trim();
      if (cat.isNotEmpty) categories.add(cat);
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = widget.allEntries
        .where((e) {
          if (_categoryFilter != '全部' && e.category.trim() != _categoryFilter) {
            return false;
          }
          if (q.isEmpty) return true;
          return e.title.toLowerCase().contains(q) ||
              e.series.toLowerCase().contains(q) ||
              e.tags.any((t) => t.toLowerCase().contains(q));
        })
        .toList(growable: false);

    final formHeader = <Widget>[
      Text(
        l10n.librarySeriesNameLabel,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: colors.textMuted,
        ),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _nameController,
        autofocus: currentName.isEmpty,
        style: TextStyle(fontSize: 13, color: colors.textPrimary),
        decoration: settingsSoftInputDecoration(
          context,
          hintText: l10n.librarySeriesNameHint,
        ),
        onSubmitted: (_) {
          if (widget.singleEntryMode && currentName.isNotEmpty) {
            _submit();
          }
        },
      ),
      if (existingSeries.isNotEmpty) ...[
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 84),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final name in existingSeries.take(14))
                  AppToolChip(
                    icon: Icons.layers_outlined,
                    label: name,
                    isSelected: name.toLowerCase() == currentNameLower,
                    variant: AppToolChipVariant.tinted,
                    unselectedBackgroundColor: colors.elevatedBackground,
                    fontSize: 11.5,
                    iconSize: 12.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onTap: () {
                      _nameController.text = name;
                      if (!widget.singleEntryMode) {
                        setState(() {
                          for (final e in widget.allEntries) {
                            if (e.series.trim().toLowerCase() ==
                                name.toLowerCase()) {
                              _selectedIds.add(e.id);
                            }
                          }
                        });
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    ];

    return AppDialogScaffold(
      title: l10n.librarySeriesManageTitle,
      width: widget.singleEntryMode ? 440 : 560,
      maxHeight: widget.singleEntryMode ? 420 : 620,
      minimalChrome: true,
      body: widget.singleEntryMode
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: formHeader,
              ),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...formHeader,
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 360;
                      final countLabel = Text(
                        '${l10n.librarySeriesSelectEntries} (${_selectedIds.length})',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                        ),
                      );
                      final searchBox = SizedBox(
                        width: isNarrow ? double.infinity : 190,
                        height: 30,
                        child: AppSearchField(
                          hintText: l10n.librarySearchHint,
                          debounceDuration: Duration.zero,
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      );
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            countLabel,
                            const SizedBox(height: 6),
                            searchBox,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: countLabel),
                          const SizedBox(width: 8),
                          searchBox,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  AppSegmentedPillBar<String>(
                    scrollable: true,
                    variant: AppPillVariant.soft,
                    spacing: 4,
                    itemPadding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    selectedValue: _categoryFilter,
                    onValueChanged: (cat) =>
                        setState(() => _categoryFilter = cat),
                    items: [
                      for (final cat in categories)
                        AppSegmentedItem<String>(
                          value: cat,
                          label: cat == '全部'
                              ? l10n.chatLibraryPickerAll
                              : comboCategoryLabelOf(l10n, cat),
                          activeColor: PromptComboEntry.isCharacterCategory(cat)
                              ? colors.error
                              : null,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 280),
                      decoration: BoxDecoration(
                        color: colors.elevatedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: filtered.isEmpty
                          ? Center(
                              heightFactor: 1.0,
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  l10n.chatLibraryPickerEmpty,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(4),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final entry = filtered[index];
                                final selected = _selectedIds.contains(
                                  entry.id,
                                );
                                final previewPath = entry.previewImagePath
                                    ?.trim();
                                final hasPreview =
                                    previewPath != null &&
                                    previewPath.isNotEmpty &&
                                    !PromptImageProbe.isKnownMissing(
                                      previewPath,
                                    );
                                return InkWell(
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm,
                                  ),
                                  onTap: () {
                                    setState(() {
                                      if (selected) {
                                        _selectedIds.remove(entry.id);
                                      } else {
                                        _selectedIds.add(entry.id);
                                      }
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? colors.primaryTint
                                          : null,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          selected
                                              ? Icons.check_box_rounded
                                              : Icons
                                                    .check_box_outline_blank_rounded,
                                          size: 17,
                                          color: selected
                                              ? colors.primary
                                              : colors.textMuted,
                                        ),
                                        const SizedBox(width: 8),
                                        if (hasPreview)
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.sm,
                                            ),
                                            child: SizedBox(
                                              width: 26,
                                              height: 26,
                                              child: Image(
                                                image: ResizeImage(
                                                  FileImage(File(previewPath)),
                                                  width: 64,
                                                  height: 64,
                                                  policy: ResizeImagePolicy.fit,
                                                ),
                                                fit: BoxFit.cover,
                                                gaplessPlayback: true,
                                              ),
                                            ),
                                          )
                                        else
                                          Container(
                                            width: 26,
                                            height: 26,
                                            decoration: BoxDecoration(
                                              color: colors.mutedBackground,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadius.sm,
                                                  ),
                                            ),
                                            child: Icon(
                                              entry.isCharacter
                                                  ? Icons.person_outline_rounded
                                                  : Icons.bookmark_outline,
                                              size: 14,
                                              color: colors.textMuted,
                                            ),
                                          ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            entry.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        if (entry.hasSeries) ...[
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 104,
                                            ),
                                            child: AppBadge.pill(
                                              label: entry.series.trim(),
                                              variant: AppBadgeVariant.neutral,
                                              fontSize: 9.5,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          comboCategoryLabelOf(
                                            l10n,
                                            entry.category,
                                          ),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: entry.isCharacter
                                                ? colors.error
                                                : colors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
      footerLeading:
          widget.singleEntryMode && widget.initialSeriesName.trim().isNotEmpty
          ? AppActionButton(
              label: l10n.librarySeriesRemoveFromSeries,
              variant: AppActionButtonVariant.ghost,
              onPressed: () => _submit(removeOnly: true),
            )
          : null,
      actions: [
        AppActionButton(
          label: l10n.cancel,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.save,
          icon: Icons.check_rounded,
          variant: AppActionButtonVariant.primary,
          onPressed:
              currentName.isEmpty ||
                  (!widget.singleEntryMode &&
                      _selectedIds.isEmpty &&
                      _originalIds.isEmpty)
              ? null
              : () => _submit(),
        ),
      ],
    );
  }
}

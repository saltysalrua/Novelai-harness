import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/tag_search_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_inspiration_presets.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_suggestion_tile.dart';

/// 标签灵感浏览器弹窗
class TagBrowserDialog extends StatefulWidget {
  final ValueChanged<String> onTagSelected;

  /// 是否显示中文释义 (设置项控制)
  final bool showTranslation;

  /// 标签查询回调（未注入时默认走 TagSearchController）
  final Future<List<TagSuggestion>> Function(String query, {int limit})?
  onSearchTags;

  const TagBrowserDialog({
    super.key,
    required this.onTagSelected,
    this.showTranslation = true,
    this.onSearchTags,
  });

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<String> onTagSelected,
    bool showTranslation = true,
    Future<List<TagSuggestion>> Function(String query, {int limit})?
    onSearchTags,
  }) {
    return AppDialogScaffold.show(
      context: context,
      builder: (ctx) => TagBrowserDialog(
        onTagSelected: onTagSelected,
        showTranslation: showTranslation,
        onSearchTags: onSearchTags,
      ),
    );
  }

  @override
  State<TagBrowserDialog> createState() => _TagBrowserDialogState();
}

class _TagBrowserDialogState extends State<TagBrowserDialog> {
  final TextEditingController _searchController = TextEditingController();
  final SmoothWheelScrollController _presetScrollController =
      SmoothWheelScrollController();
  final SmoothWheelScrollController _searchScrollController =
      SmoothWheelScrollController();
  int _searchSeq = 0;
  List<TagSuggestion> _searchResults = [];
  bool _isSearching = false;
  bool _isSearchPending = false;
  int _activeCategoryIndex = 0;

  @override
  void dispose() {
    _presetScrollController.dispose();
    _searchScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onSearchChanged(String query) async {
    final q = query.trim();
    final seq = ++_searchSeq;

    if (q.isEmpty) {
      setState(() {
        _isSearching = false;
        _isSearchPending = false;
        _searchResults = const [];
      });
      return;
    }

    if (!_isSearching || !_isSearchPending) {
      setState(() {
        _isSearching = true;
        _isSearchPending = true;
      });
    }

    // AppSearchField 已自带 120ms 防抖，这里直接检索并用递增序号防过期结果覆盖
    final results =
        await (widget.onSearchTags ?? TagSearchController().searchOfflineTags)(
          q,
          limit: 30,
        );
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _searchResults = results;
      _isSearchPending = false;
    });
  }

  void _addTag(String tag, [String? zh, String? displayTag]) {
    widget.onTagSelected(tag);
    final shownTag = displayTag ?? tag;
    final l10n = context.l10n;
    showAppToast(
      context,
      message: zh == null
          ? l10n.tagBrowserAddedTag(shownTag)
          : l10n.tagBrowserAddedTagWithZh(shownTag, zh),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AppDialogScaffold(
      minimalChrome: true,
      title: l10n.tagBrowserTitle,
      width: 720,
      height: 600,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部搜索条
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xsSm,
              AppSpacing.xl,
              AppSpacing.smMd,
            ),
            child: AppSearchField(
              controller: _searchController,
              hintText: l10n.tagBrowserSearchHint,
              debounceDuration: AppMotionDurations.searchDebounce,
              onChanged: _onSearchChanged,
              onClear: () {
                _searchController.clear();
                unawaited(_onSearchChanged(''));
              },
            ),
          ),
          Divider(height: 1, color: colors.borderSubtle),

          // 主体内容 (使用 AppPageStack 单向入场，避免双视图叠影残留)
          Expanded(
            child: AppPageStack(
              index: _isSearching ? 1 : 0,
              itemCount: 2,
              itemBuilder: (context, index) => index == 1
                  ? _buildSearchResults(context)
                  : _buildPresetBrowser(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    if (_searchResults.isEmpty) {
      if (_isSearchPending) {
        return const Center(
          child: AppMatrixDotLoader(
            variant: AppMatrixDotVariant.orbit,
            dotSize: 3.0,
            gap: 2.0,
          ),
        );
      }
      return AppEmptyState(
        icon: Icons.search_off_outlined,
        title: l10n.tagBrowserNoMatchingTitle,
        isCompact: true,
      );
    }

    return ListView.separated(
      controller: _searchScrollController,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.smMd,
      ),
      itemCount: _searchResults.length,
      separatorBuilder: (context, index) =>
          Divider(height: 1, color: colors.borderDefault),
      itemBuilder: (context, index) {
        final item = _searchResults[index];
        return AppTactileSurface(
          tier: AppTactileTier.row,
          onTap: () => _addTag(
            item.insertText ?? item.tag,
            item.isPromptCombo ? null : item.translation,
            item.tag,
          ),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          hoverColor: colors.primaryTint.withValues(alpha: AppOpacity.half),
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.sm,
            horizontal: AppSpacing.xsSm,
          ),
          semanticLabel: item.tag,
          child: Row(
            children: [
              TagCategoryPill(
                category: item.category,
                customLabel: item.customCategoryLabel,
                fontSize: 11,
              ),
              const SizedBox(width: AppSpacing.smMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.tag,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (widget.showTranslation &&
                        item.translation != null &&
                        item.translation!.isNotEmpty)
                      Text(
                        item.translation!,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              TagCountText(formattedCount: item.formattedCount, fontSize: 11),
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.add_circle_outline, size: 16, color: colors.primary),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPresetBrowser(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final tagList = ListView(
      controller: _presetScrollController,
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (tag, zh)
                in kTagInspirationGroups[_activeCategoryIndex].tags)
              _TagChipItem(
                tag: tag,
                zh: widget.showTranslation ? zh : '',
                onTap: () => _addTag(tag, zh),
              ),
          ],
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  border: Border(
                    bottom: BorderSide(color: colors.borderSubtle),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xsSm,
                ),
                child: AppSegmentedPillBar<int>(
                  scrollable: true,
                  variant: AppPillVariant.soft,
                  selectedValue: _activeCategoryIndex,
                  onValueChanged: (index) =>
                      setState(() => _activeCategoryIndex = index),
                  items: [
                    for (var i = 0; i < kTagInspirationGroups.length; i++)
                      AppSegmentedItem<int>(
                        value: i,
                        icon: kTagInspirationGroups[i].icon,
                        label: kTagInspirationGroups[i].localizedTitle(l10n),
                      ),
                  ],
                ),
              ),
              Expanded(child: tagList),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 左侧分类导航
            Container(
              width: 164,
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                border: Border(right: BorderSide(color: colors.borderSubtle)),
              ),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                itemCount: kTagInspirationGroups.length,
                itemBuilder: (context, index) {
                  final group = kTagInspirationGroups[index];
                  final isSelected = index == _activeCategoryIndex;

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    child: AppNavTile(
                      icon: group.icon,
                      title: group.localizedTitle(l10n),
                      isSelected: isSelected,
                      onTap: () => setState(() => _activeCategoryIndex = index),
                    ),
                  );
                },
              ),
            ),

            // 右侧标签卡片列表
            Expanded(child: tagList),
          ],
        );
      },
    );
  }
}

class _TagChipItem extends StatelessWidget {
  final String tag;
  final String zh;
  final VoidCallback onTap;

  const _TagChipItem({
    required this.tag,
    required this.zh,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      backgroundColor: colors.cardBackground,
      hoverColor: colors.primaryTint.withValues(alpha: AppOpacity.mutedHover),
      borderColor: colors.borderDefault,
      hoverBorderColor: colors.borderHover,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      ),
      semanticLabel: tag,
      semanticButton: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tag,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              if (zh.isNotEmpty)
                Text(
                  zh,
                  style: TextStyle(fontSize: 11, color: colors.textMuted),
                ),
            ],
          ),
          const SizedBox(width: AppSpacing.xsSm),
          Icon(Icons.add, size: 14, color: colors.primary),
        ],
      ),
    );
  }
}

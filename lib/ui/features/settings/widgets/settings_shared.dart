import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 格式化字节数为人类可读的 B / KB / MB 文本。
String formatByteSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

/// 统一设置页布局度量：与绘画设置页保持一致的居中宽、左右留白、顶底留白与双列断点。
abstract final class SettingsPageMetrics {
  static const double compactFormMaxWidth = 780.0;
  static const double formMaxWidth = 920.0;
  static const double billMaxWidth = 1040.0;
  static const double gridMaxWidth = 920.0;
  static const double narrowPaddingBreakpoint = 560.0;
  static const double twoColumnBreakpoint = 720.0;
  static const double bottomScrollPadding = 76.0;

  static double horizontalPadding(
    double maxWidth, {
    double maxContentWidth = formMaxWidth,
  }) {
    final wideThreshold = maxContentWidth + AppSpacing.xxl * 2 + 16;
    if (maxWidth > wideThreshold) {
      return (maxWidth - maxContentWidth) / 2;
    }
    return maxWidth < narrowPaddingBreakpoint ? AppSpacing.md : 32.0;
  }

  static double topPadding({required bool showSegmentBar}) =>
      showSegmentBar ? 2.0 : AppSpacing.lg;
}

/// 分段设置页子页面构建器，接收由 [SettingsPageMetrics] 统一计算的水平与顶部留白。
typedef SettingsSegmentedPageBuilder =
    Widget Function(
      BuildContext context,
      int index,
      double horizontalPadding,
      double topPadding,
    );

/// 统一分段设置页外壳：封装响应式留白、可选子分段条与 [AppPageStack] 切页容器。
class SettingsSegmentedTabScaffold<T extends Enum> extends StatelessWidget {
  final bool showSegmentBar;
  final List<AppSegmentedItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onValueChanged;
  final int itemCount;
  final SettingsSegmentedPageBuilder itemBuilder;
  final double maxContentWidth;
  final bool scrollableSegmentBar;

  const SettingsSegmentedTabScaffold({
    super.key,
    required this.showSegmentBar,
    required this.items,
    required this.selectedValue,
    required this.onValueChanged,
    required this.itemCount,
    required this.itemBuilder,
    this.maxContentWidth = SettingsPageMetrics.formMaxWidth,
    this.scrollableSegmentBar = true,
  });

  @override
  Widget build(BuildContext context) {
    final visibleSegmentBar = showSegmentBar && items.length > 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
          maxContentWidth: maxContentWidth,
        );
        final topPad = SettingsPageMetrics.topPadding(
          showSegmentBar: visibleSegmentBar,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (visibleSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpacing.md,
                  hPad,
                  AppSpacing.mdLg,
                ),
                child: AppSegmentedCardBar<T>(
                  highlightSelectedIcon: true,
                  scrollable: scrollableSegmentBar,
                  items: items,
                  selectedValue: selectedValue,
                  onValueChanged: onValueChanged,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: selectedValue.index,
                itemCount: itemCount,
                itemBuilder: (context, index) =>
                    itemBuilder(context, index, hPad, topPad),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 统一设置页宽屏双列 / 窄屏单列响应式容器（与绘画页「保护与模式 / 模型与采样器」同款节奏）。
class SettingsResponsiveTwoColumn extends StatelessWidget {
  final Widget left;
  final Widget right;
  final double breakpoint;
  final double spacing;

  const SettingsResponsiveTwoColumn({
    super.key,
    required this.left,
    required this.right,
    this.breakpoint = SettingsPageMetrics.twoColumnBreakpoint,
    this.spacing = AppSpacing.lg,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= breakpoint) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              SizedBox(width: spacing),
              Expanded(child: right),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            left,
            SizedBox(height: spacing),
            right,
          ],
        );
      },
    );
  }
}

/// 支持变更通知的设置草稿最小接口。
abstract interface class NotifiableSettingsDraft {
  void notifyChanged();
}

/// 统一设置页分区 State 的草稿变更封装：`setState(fn)` 后同步通知草稿脏状态。
mixin SettingsDraftMutateMixin<T extends StatefulWidget> on State<T> {
  NotifiableSettingsDraft get settingsDraft;

  void mutateDraft(VoidCallback fn) {
    setState(fn);
    settingsDraft.notifyChanged();
  }
}

/// 统一设置页多子分段 State 的 `segmentNotifier` 双向同步生命周期封装。
mixin SettingsSegmentStateMixin<W extends StatefulWidget, S extends Enum>
    on State<W> {
  S get initialSegment;
  ValueNotifier<S>? get segmentNotifier;

  ValueNotifier<S>? _attachedSegmentNotifier;
  late S _activeSegment;

  S get activeSegment => _activeSegment;

  /// 子分段发生切换时的可选钩子（本地切换与外部 notifier 切换均会触发）。
  void onSegmentSelected(S next) {}

  @override
  void initState() {
    super.initState();
    _attachedSegmentNotifier = segmentNotifier;
    _activeSegment = _attachedSegmentNotifier?.value ?? initialSegment;
    _attachedSegmentNotifier?.addListener(_onExternalSegmentChanged);
  }

  @override
  void didUpdateWidget(covariant W oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextNotifier = segmentNotifier;
    if (!identical(_attachedSegmentNotifier, nextNotifier)) {
      _attachedSegmentNotifier?.removeListener(_onExternalSegmentChanged);
      _attachedSegmentNotifier = nextNotifier;
      _attachedSegmentNotifier?.addListener(_onExternalSegmentChanged);
      if (nextNotifier != null) {
        _activeSegment = nextNotifier.value;
      }
    }
  }

  void _onExternalSegmentChanged() {
    final next = _attachedSegmentNotifier?.value;
    if (next == null || next == _activeSegment || !mounted) return;
    onSegmentSelected(next);
    setState(() => _activeSegment = next);
  }

  void selectSegment(S next) {
    if (_activeSegment == next) return;
    onSegmentSelected(next);
    setState(() => _activeSegment = next);
    final notifier = _attachedSegmentNotifier;
    if (notifier != null && notifier.value != next) {
      notifier.value = next;
    }
  }

  @override
  void dispose() {
    _attachedSegmentNotifier?.removeListener(_onExternalSegmentChanged);
    _attachedSegmentNotifier = null;
    super.dispose();
  }
}

/// 响应式 ID / 名称 / 描述三段式表单块 (Skill 与 Tool 编辑器共用)
///
/// 窄屏 (`< 420`) 自动退化为上下堆叠，宽屏并排展示 ID 与名称。
class SettingsIdentityFormFields extends StatelessWidget {
  final TextEditingController idController;
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final String idLabel;
  final String idHint;
  final String nameLabel;
  final String nameHint;
  final String descriptionLabel;
  final String descriptionHint;
  final bool readOnlyId;

  const SettingsIdentityFormFields({
    super.key,
    required this.idController,
    required this.nameController,
    required this.descriptionController,
    required this.idLabel,
    required this.idHint,
    required this.nameLabel,
    required this.nameHint,
    required this.descriptionLabel,
    required this.descriptionHint,
    this.readOnlyId = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final idField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppFieldLabel(label: idLabel),
                const SizedBox(height: AppSpacing.xsSm),
                AppTextField(
                  controller: idController,
                  enabled: !readOnlyId,
                  readOnly: readOnlyId,
                  monospace: true,
                  hintText: idHint,
                ),
              ],
            );
            final nameField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppFieldLabel(label: nameLabel),
                const SizedBox(height: AppSpacing.xsSm),
                AppTextField(controller: nameController, hintText: nameHint),
              ],
            );
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  idField,
                  const SizedBox(height: AppSpacing.smMd),
                  nameField,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: idField),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: nameField),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppFieldLabel(label: descriptionLabel),
        const SizedBox(height: AppSpacing.xsSm),
        AppTextField(
          controller: descriptionController,
          minLines: 2,
          maxLines: 4,
          hintText: descriptionHint,
        ),
      ],
    );
  }
}

/// 设置表单字段行尾共用的带复制成功动效的内联操作按钮（预设提示词、工具 Schema 等复用）。
class SettingsInlineCopyAction extends StatelessWidget {
  final String label;
  final bool isCopied;
  final VoidCallback onTap;

  const SettingsInlineCopyAction({
    super.key,
    required this.label,
    required this.isCopied,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      focusBorderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: AppSpacing.xxs,
      ),
      semanticButton: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconSwap(
            swapKey: isCopied,
            enableBlur: false,
            child: isCopied
                ? AppSuccessCheck(
                    key: const ValueKey<bool>(true),
                    size: 13,
                    color: colors.success,
                  )
                : Icon(
                    Icons.copy_rounded,
                    key: const ValueKey<bool>(false),
                    size: 13,
                    color: colors.primary,
                  ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: isCopied ? colors.success : colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

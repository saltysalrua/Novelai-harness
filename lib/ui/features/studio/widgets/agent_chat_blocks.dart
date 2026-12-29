import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// Gemini 风格时间线左侧轨道几何常量：图标中心与竖线精确共轴 (x = 9.0)，文字统一左起 x = 28.0
const double kChatTimelineTrackWidth = 18.0;
const double kChatTimelineTrackGap = 10.0;
const double kChatTimelineContentIndent =
    kChatTimelineTrackWidth + kChatTimelineTrackGap;
const double kChatTimelineTrackAxisOffset = 8.5;
const double kChatTimelineThoughtTextIndent = kChatTimelineContentIndent - 9.5;

/// 工具与状态行左侧图标盒高度与纵向轨道节点中心（headerPadding.top = 2 + 10 = 12.0）
const double kChatTimelineNodeBoxHeight = 20.0;
const double kChatTimelineNodeAxisCenterY =
    AppSpacing.xxs + kChatTimelineNodeBoxHeight / 2;

/// 一轮 Agent 响应内的统一过程步骤模型（跨多条中间助手/工具消息聚合）
sealed class AgentProcessStep {
  const AgentProcessStep();
}

/// 思考过程步骤
final class AgentThoughtStep extends AgentProcessStep {
  final String sourceMessageId;
  final String text;

  const AgentThoughtStep({required this.sourceMessageId, required this.text});
}

/// 工具调用与配对结果步骤
final class AgentToolStep extends AgentProcessStep {
  final String sourceMessageId;
  final int callIndex;
  final ToolCall call;
  final AgentMessage? result;

  const AgentToolStep({
    required this.sourceMessageId,
    required this.callIndex,
    required this.call,
    this.result,
  });
}

/// 通用折叠块: 头部行 + 可展开主体 (支持无框极简与胶囊卡片双样式)
class CollapsibleTile extends StatefulWidget {
  final Widget header;
  final Widget? body;
  final WidgetBuilder? bodyBuilder;
  final EdgeInsetsGeometry margin;

  /// 外部受控展开状态 (为 null 时使用内部自持状态)
  final bool? isExpanded;

  /// 外部展开切换回调 (为 null 时点击切换内部状态)
  final VoidCallback? onToggle;

  /// 是否对状态变更执行平滑折叠动画；批量快捷键切换时可置 false 即时对齐锚点
  final bool animate;

  /// 可选背景色与边框色 (未指定时保持透明无框)
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry bodyPadding;

  /// 为 true 时折叠箭头紧跟在头部内容后方 (Gemini 风格)，为 false 时固定在最右侧
  final bool inlineChevron;

  /// 是否渲染折叠指示箭头 (时间线内嵌工具详情行可设为 false 保持界面极简)
  final bool showChevron;

  /// 为 true 时使用 Gemini 风格的右箭头 `›` 展开顺时针旋转 90° 为 `⌄`；
  /// 为 false 时使用经典的向下箭头 `⌄` 翻转。
  final bool rotateChevronRightToDown;

  const CollapsibleTile({
    super.key,
    required this.header,
    this.body,
    this.bodyBuilder,
    this.margin = const EdgeInsets.only(bottom: AppSpacing.xs),
    this.isExpanded,
    this.onToggle,
    this.animate = true,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = AppRadius.md,
    this.headerPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: 7,
    ),
    this.bodyPadding = const EdgeInsets.fromLTRB(
      AppSpacing.smMd,
      0,
      AppSpacing.smMd,
      AppSpacing.smMd,
    ),
    this.inlineChevron = false,
    this.showChevron = true,
    this.rotateChevronRightToDown = false,
  });

  @override
  State<CollapsibleTile> createState() => _CollapsibleTileState();
}

class _CollapsibleTileState extends State<CollapsibleTile>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;

  bool get _effectiveExpanded => widget.isExpanded ?? _expanded;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      value: _effectiveExpanded ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOut.flipped,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (_reduceMotion || !_tickerEnabled) {
      _controller.value = _effectiveExpanded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant CollapsibleTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldExpanded = oldWidget.isExpanded ?? _expanded;
    final nextExpanded = _effectiveExpanded;
    if (oldExpanded != nextExpanded) {
      _syncController(nextExpanded);
    }
  }

  void _syncController(bool expanded) {
    if (_reduceMotion || !_tickerEnabled || !widget.animate) {
      _controller.value = expanded ? 1.0 : 0.0;
    } else if (expanded) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleToggle() {
    if (widget.onToggle != null) {
      widget.onToggle!();
    } else {
      setState(() {
        _expanded = !_expanded;
        _syncController(_expanded);
      });
    }
  }

  Widget _buildChevron(Color color) {
    if (widget.rotateChevronRightToDown) {
      return AnimatedBuilder(
        animation: _curved,
        builder: (context, child) => Transform.rotate(
          angle: _curved.value * (math.pi / 2),
          child: child,
        ),
        child: Icon(Icons.chevron_right_rounded, size: 17, color: color),
      );
    }
    return AnimatedBuilder(
      animation: _curved,
      builder: (context, child) {
        final scaleY = 1.0 - 2.0 * _curved.value;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(1.0, scaleY, 1.0),
          child: child,
        );
      },
      child: Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasBody = widget.body != null || widget.bodyBuilder != null;
    final expanded = _effectiveExpanded;
    final hasDecoration =
        widget.backgroundColor != null || widget.borderColor != null;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTactileSurface(
          tier: AppTactileTier.row,
          onTap: hasBody ? _handleToggle : null,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          hoverColor: colors.textPrimary.withValues(
            alpha: AppOpacity.hoverLight,
          ),
          padding: widget.headerPadding,
          child: Row(
            mainAxisSize: widget.inlineChevron
                ? MainAxisSize.min
                : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.inlineChevron)
                Flexible(child: widget.header)
              else
                Expanded(child: widget.header),
              if (hasBody && widget.showChevron) ...[
                SizedBox(
                  width: widget.inlineChevron ? AppSpacing.xs : AppSpacing.xsSm,
                ),
                _buildChevron(colors.textMuted),
              ],
            ],
          ),
        ),
        if (hasBody)
          SelectionContainer.disabled(
            child: AnimatedBuilder(
              animation: _curved,
              builder: (context, child) {
                final t = _curved.value.clamp(0.0, 1.0);
                if (t <= 0.0 && !expanded) {
                  return const SizedBox.shrink();
                }
                final bodyContent =
                    child ??
                    Padding(
                      padding: widget.bodyPadding,
                      child: widget.bodyBuilder?.call(context) ?? widget.body,
                    );
                if (t >= 1.0 && expanded) {
                  return bodyContent;
                }
                return ClipRect(
                  child: ExcludeFocus(
                    excluding: !expanded,
                    child: Align(
                      alignment: Alignment.topLeft,
                      heightFactor: t,
                      child: FadeTransition(
                        opacity: _curved,
                        child: bodyContent,
                      ),
                    ),
                  ),
                );
              },
              // 展开或动画期间构建一次并缓存 child，避免展开帧循环重复执行 bodyBuilder (如 JSON 格式化)
              child: (expanded || !_controller.isDismissed)
                  ? Padding(
                      padding: widget.bodyPadding,
                      child: widget.bodyBuilder?.call(context) ?? widget.body,
                    )
                  : null,
            ),
          ),
      ],
    );

    if (!hasDecoration) {
      return Padding(padding: widget.margin, child: column);
    }

    final bgColor = widget.backgroundColor;
    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
      curve: AppMotionCurves.smoothOut,
      margin: widget.margin,
      decoration: BoxDecoration(
        color: (bgColor != null && bgColor.a == 0) ? null : bgColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: widget.borderColor != null
            ? Border.all(color: widget.borderColor!)
            : null,
      ),
      child: column,
    );
  }
}

/// 思考过程块 (用于流式思考及独立展示): Gemini 极简无框风格
///
/// [forceExpanded] 为 ViewModel 的 Ctrl+O 全局开关，开启时叠加本地展开状态
/// 直接展开全文，关闭后恢复各自的折叠状态。
class ThinkingBlock extends StatefulWidget {
  final String thoughts;
  final bool forceExpanded;
  final bool isThinking;

  /// 上游是否已执行过 `ReplyMarker.strip`（避免流式刷新重复全量剥离）
  final bool alreadyStripped;

  /// 流式思考折叠态展示的实时尾段预览（由外层在 `isThinking` 时传入，与竖线无缝串联）
  final Widget? collapsedPreview;

  /// 流式思考进行中底部的共轴状态文案（如「正在思考...」），直接挂在左侧竖线正下方
  final String? activeStatusLabel;

  const ThinkingBlock({
    super.key,
    required this.thoughts,
    this.forceExpanded = false,
    this.isThinking = false,
    this.alreadyStripped = false,
    this.collapsedPreview,
    this.activeStatusLabel,
  });

  @override
  State<ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<ThinkingBlock> {
  final IncrementalThoughtSanitizer _sanitizer = IncrementalThoughtSanitizer();
  final List<Widget> _cachedBlockWidgets = <Widget>[];
  Color? _cachedTextColor;
  bool _expanded = false;
  bool _animateNext = true;
  late String _resolvedThoughts;

  @override
  void initState() {
    super.initState();
    _resolvedThoughts = _resolveThoughts(
      widget.thoughts,
      widget.alreadyStripped,
    );
    _sanitizer.advance(_resolvedThoughts);
  }

  @override
  void didUpdateWidget(covariant ThinkingBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Ctrl+O 全局切换会同步触发视口锚点补偿，需即时生效避免高度渐缩引起漂移
    if (oldWidget.forceExpanded != widget.forceExpanded) {
      _animateNext = false;
    }
    if (oldWidget.thoughts != widget.thoughts ||
        oldWidget.alreadyStripped != widget.alreadyStripped) {
      _resolvedThoughts = _resolveThoughts(
        widget.thoughts,
        widget.alreadyStripped,
      );
      if (_sanitizer.advance(_resolvedThoughts)) {
        _cachedBlockWidgets.clear();
      }
    }
  }

  static String _resolveThoughts(String raw, bool alreadyStripped) =>
      alreadyStripped ? raw : ReplyMarker.strip(raw);

  Widget _buildExpandedBody(BuildContext context) {
    final colors = context.colors;
    final textColor = colors.textSecondary;
    final textStyle = TextStyle(fontSize: 13, color: textColor, height: 1.6);

    if (_cachedTextColor != textColor) {
      _cachedTextColor = textColor;
      _cachedBlockWidgets.clear();
    }

    final committed = _sanitizer.committedBlocks;
    while (_cachedBlockWidgets.length < committed.length) {
      final index = _cachedBlockWidgets.length;
      final blockText = committed[index].text;
      _cachedBlockWidgets.add(
        RepaintBoundary(
          key: ValueKey('thought_block_$index'),
          child: Text(blockText, style: textStyle),
        ),
      );
    }

    final tailText = _sanitizer.tailText(_resolvedThoughts);
    const double blankLineHeight = 13.0 * 1.6;

    final children = <Widget>[];
    for (var i = 0; i < committed.length; i++) {
      children.add(_cachedBlockWidgets[i]);
      final hasMore = i < committed.length - 1 || tailText.isNotEmpty;
      if (hasMore && committed[i].hasBlankGapAfter) {
        children.add(const SizedBox(height: blankLineHeight));
      }
    }
    if (tailText.isNotEmpty) {
      children.add(
        Text(
          tailText,
          key: ValueKey('thought_tail_${committed.length}'),
          style: textStyle,
        ),
      );
    }

    final hasActiveFooter =
        widget.isThinking &&
        widget.activeStatusLabel != null &&
        widget.activeStatusLabel!.isNotEmpty;
    final railColor = colors.borderDefault.withValues(alpha: 0.8);

    final thoughtContent = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(left: kChatTimelineTrackAxisOffset),
      padding: EdgeInsets.only(
        left: kChatTimelineThoughtTextIndent,
        bottom: hasActiveFooter ? AppSpacing.smMd : 0,
      ),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: railColor, width: 1.0)),
      ),
      child: SelectionArea(
        child: children.length == 1
            ? children.first
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: children,
              ),
      ),
    );

    if (!hasActiveFooter) return thoughtContent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        thoughtContent,
        TimelineRailStatusNode(
          status: widget.activeStatusLabel!,
          connectTopRail: true,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final toggleTooltip = context.isDesktopPlatform
        ? context.maybeL10n?.chatThinkingToggleTooltip(
            context.isMacPlatform ? '⌘O' : 'Ctrl+O',
          )
        : null;
    final expanded = _expanded || widget.forceExpanded;
    final preview = _sanitizer.firstCleanLine(_resolvedThoughts);
    final headerText = preview.isNotEmpty
        ? preview
        : (context.maybeL10n?.chatThinkingProcess ?? '思考过程');
    final shimmerActive = widget.isThinking && !expanded;
    final headerContent = SelectionContainer.disabled(
      child: shimmerActive
          ? AppShimmerText(
              text: headerText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              baseColor: colors.textSecondary,
              highlightColor: colors.textPrimary,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            )
          : Text(
              headerText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
    );

    final hasCollapsedActiveTrack =
        !expanded &&
        widget.isThinking &&
        ((widget.activeStatusLabel != null &&
                widget.activeStatusLabel!.isNotEmpty) ||
            widget.collapsedPreview != null);

    final tile = CollapsibleTile(
      margin: hasCollapsedActiveTrack
          ? EdgeInsets.zero
          : const EdgeInsets.only(bottom: AppSpacing.xs),
      borderRadius: AppRadius.md,
      inlineChevron: true,
      rotateChevronRightToDown: true,
      headerPadding: const EdgeInsets.fromLTRB(
        0,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      bodyPadding: const EdgeInsets.fromLTRB(
        0,
        AppSpacing.xsSm,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      isExpanded: expanded,
      animate: _animateNext,
      onToggle: () => setState(() {
        _animateNext = true;
        _expanded = !_expanded;
      }),
      header: toggleTooltip != null
          ? AppTooltip(message: toggleTooltip, child: headerContent)
          : headerContent,
      bodyBuilder: _buildExpandedBody,
    );

    if (!hasCollapsedActiveTrack) return tile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.xs,
            bottom: AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.collapsedPreview != null) widget.collapsedPreview!,
              if (widget.activeStatusLabel != null &&
                  widget.activeStatusLabel!.isNotEmpty)
                TimelineRailStatusNode(
                  status: widget.activeStatusLabel!,
                  connectTopRail: true,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 时间线左侧轨道共轴的运行/处理中状态节点（矩阵点动画中心稳钉在 x = 9.0，文字左起 x = 28.0），
/// 可无缝承接上方 1px 细竖线，统一「处理中... / 正在思考... / 正在执行...」的视觉锚点。
class TimelineRailStatusNode extends StatelessWidget {
  final String status;
  final bool connectTopRail;

  const TimelineRailStatusNode({
    super.key,
    required this.status,
    this.connectTopRail = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      color: colors.textMuted,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: SelectionContainer.disabled(
        child: AppIconLabel(
          leading: SizedBox(
            width: kChatTimelineTrackWidth,
            height: kChatTimelineNodeBoxHeight,
            child: Center(
              child: SizedBox(
                width: 14,
                height: 14,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: 1.9,
                    gap: 1.4,
                    baseColor: colors.primary.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                    activeColor: colors.primary,
                  ),
                ),
              ),
            ),
          ),
          gap: kChatTimelineTrackGap,
          label: status,
          style: labelStyle,
          labelWidget: AppThinkingStatus(
            status: status,
            enableBlur: false,
            style: labelStyle,
            baseColor: colors.textMuted,
            highlightColor: colors.textPrimary,
          ),
        ),
      ),
    );

    if (!connectTopRail) return row;

    return Stack(
      children: [
        Positioned(
          left: kChatTimelineTrackAxisOffset,
          top: 0,
          height: AppSpacing.xxs,
          width: 1.0,
          child: ColoredBox(color: colors.borderDefault.withValues(alpha: 0.8)),
        ),
        row,
      ],
    );
  }
}

/// 纯 Dart 流式思考段落增量清洗器：
/// - 每行仅在到达完整换行时清洗一次，保证单调流式增长严格线性 O(L)；
/// - 遇空行或段落超过 8 行时提交已完成块，供 `ThinkingBlock` 缓存为 `RepaintBoundary`。
class IncrementalThoughtSanitizer {
  static const int _maxLinesPerBlock = 8;

  final List<({String text, bool hasBlankGapAfter})> _committedBlocks = [];
  final List<String> _pendingLines = <String>[];
  String _committedPrefix = '';
  int _scanOffset = 0;
  String _lastScannedSource = '';
  String _firstCleanLine = '';
  int _totalScannedChars = 0;

  List<({String text, bool hasBlankGapAfter})> get committedBlocks =>
      _committedBlocks;

  /// 累计扫描字符数（供单测验证增量清洗严格线性 O(L)）
  @visibleForTesting
  int get totalScannedChars => _totalScannedChars;

  void reset() {
    _committedBlocks.clear();
    _pendingLines.clear();
    _committedPrefix = '';
    _scanOffset = 0;
    _lastScannedSource = '';
    _firstCleanLine = '';
  }

  /// 增量扫描新增完整行；若因非追加改写清空了已提交块则返回 true。
  bool advance(String source) {
    var didReset = false;
    if (_committedPrefix.isNotEmpty && !source.startsWith(_committedPrefix)) {
      reset();
      didReset = true;
    } else if (_lastScannedSource.isNotEmpty &&
        !source.startsWith(_lastScannedSource)) {
      _scanOffset = _committedPrefix.length;
      _pendingLines.clear();
      if (_committedBlocks.isEmpty) {
        _firstCleanLine = '';
      }
    }

    final len = source.length;
    while (_scanOffset < len) {
      final nl = source.indexOf('\n', _scanOffset);
      if (nl < 0) break;
      final lineStart = _scanOffset;
      final nextLineStart = nl + 1;
      final rawLine = source.substring(lineStart, nl);
      _totalScannedChars += nextLineStart - lineStart;
      _scanOffset = nextLineStart;

      if (_firstCleanLine.isEmpty) {
        final preview = sanitizeProcessLine(rawLine, alreadyStripped: true);
        if (preview.isNotEmpty) {
          _firstCleanLine = preview;
        }
      }

      final cleanedLine = _sanitizeThoughtLine(rawLine);
      if (cleanedLine.isEmpty) {
        if (_pendingLines.isNotEmpty) {
          _committedBlocks.add((
            text: _pendingLines.join('\n'),
            hasBlankGapAfter: true,
          ));
          _pendingLines.clear();
          _committedPrefix = source.substring(0, _scanOffset);
        } else if (_committedBlocks.isNotEmpty) {
          final last = _committedBlocks.last;
          if (!last.hasBlankGapAfter) {
            _committedBlocks[_committedBlocks.length - 1] = (
              text: last.text,
              hasBlankGapAfter: true,
            );
          }
          _committedPrefix = source.substring(0, _scanOffset);
        }
      } else {
        _pendingLines.add(cleanedLine);
        if (_pendingLines.length >= _maxLinesPerBlock) {
          _committedBlocks.add((
            text: _pendingLines.join('\n'),
            hasBlankGapAfter: false,
          ));
          _pendingLines.clear();
          _committedPrefix = source.substring(0, _scanOffset);
        }
      }
    }
    _lastScannedSource = source;
    return didReset;
  }

  /// 当前未提交的尾段清洗文本
  String tailText(String source) {
    final incomplete = _scanOffset < source.length
        ? _sanitizeThoughtLine(source.substring(_scanOffset))
        : '';
    if (_pendingLines.isEmpty) return incomplete;
    if (incomplete.isEmpty) return _pendingLines.join('\n');
    return '${_pendingLines.join('\n')}\n$incomplete';
  }

  /// 首条有效清洗摘要行（已命中时直接复用缓存，不再重扫）
  String firstCleanLine(String source) {
    if (_firstCleanLine.isNotEmpty) return _firstCleanLine;
    if (_scanOffset < source.length) {
      return sanitizeProcessLine(
        source.substring(_scanOffset),
        alreadyStripped: true,
      );
    }
    return '';
  }

  /// 拼接全部已提交块与尾段文本（供单测核对与 [sanitizeThoughtParagraphs] 等价）
  @visibleForTesting
  String joinAll(String source) {
    final tail = tailText(source);
    final buffer = StringBuffer();
    for (var i = 0; i < _committedBlocks.length; i++) {
      final block = _committedBlocks[i];
      if (buffer.isNotEmpty) {
        final prevGap = _committedBlocks[i - 1].hasBlankGapAfter;
        buffer.write(prevGap ? '\n\n' : '\n');
      }
      buffer.write(block.text);
    }
    if (tail.isNotEmpty) {
      if (buffer.isNotEmpty) {
        final prevGap = _committedBlocks.last.hasBlankGapAfter;
        buffer.write(prevGap ? '\n\n' : '\n');
      }
      buffer.write(tail);
    }
    return buffer.toString();
  }
}

final RegExp _leadingMarkdownNoise = RegExp(
  r'^(?:#{1,6}\s+|[-*•]\s+|\d+\.\s+)',
);
final RegExp _boldDoubleAsterisk = RegExp(r'\*\*([^*]+)\*\*');
final RegExp _boldDoubleUnderscore = RegExp(r'__([^_]+)__');
final RegExp _inlineCodeTick = RegExp(r'`([^`]+)`');
final RegExp _trailingPunctNoise = RegExp(r'[:：;；\s]+$');
final RegExp _multiSpace = RegExp(r'\s{2,}');

String _sanitizeThoughtLine(String rawLine) {
  final trimmed = rawLine.trim();
  if (trimmed.isEmpty) return '';
  var line = trimmed.replaceFirst(_leadingMarkdownNoise, '');
  line = line.replaceAllMapped(_boldDoubleAsterisk, (m) => m.group(1) ?? '');
  line = line.replaceAllMapped(_boldDoubleUnderscore, (m) => m.group(1) ?? '');
  line = line.replaceAll('**', '');
  return line.trim();
}

/// 清洗过程摘要/标题单行文本：去除 Markdown 星号/井号、列表符与末尾多余冒号。
String sanitizeProcessLine(String raw, {bool alreadyStripped = false}) {
  var text = (alreadyStripped ? raw : ReplyMarker.strip(raw)).trim();
  if (text.isEmpty) return '';
  text = text.replaceFirst(_leadingMarkdownNoise, '');
  text = text.replaceAllMapped(_boldDoubleAsterisk, (m) => m.group(1) ?? '');
  text = text.replaceAllMapped(_boldDoubleUnderscore, (m) => m.group(1) ?? '');
  text = text.replaceAllMapped(_inlineCodeTick, (m) => m.group(1) ?? '');
  text = text.replaceAll('**', '').replaceAll('__', '');
  text = text.replaceFirst(_trailingPunctNoise, '');
  text = text.replaceAll(_multiSpace, ' ').trim();
  return text;
}

/// 清洗多段思考正文：剥离显眼 Markdown 粗体/标题符号，保留干净自然段排版。
String sanitizeThoughtParagraphs(String raw, {bool alreadyStripped = false}) {
  final stripped = (alreadyStripped ? raw : ReplyMarker.strip(raw)).trim();
  if (stripped.isEmpty) return '';
  final lines = stripped.split('\n');
  final cleaned = <String>[];
  for (final rawLine in lines) {
    final line = _sanitizeThoughtLine(rawLine);
    if (line.isEmpty) {
      if (cleaned.isNotEmpty && cleaned.last.isNotEmpty) {
        cleaned.add('');
      }
      continue;
    }
    cleaned.add(line);
  }
  while (cleaned.isNotEmpty && cleaned.last.isEmpty) {
    cleaned.removeLast();
  }
  return cleaned.join('\n');
}

/// 仅扫描到第一条清洗后有效的单行文本（用于流式与摘要，不拆分整段全文）。
String firstCleanProcessLine(String text) {
  var start = 0;
  while (start < text.length) {
    final end = text.indexOf('\n', start);
    final line = text.substring(start, end < 0 ? text.length : end);
    final cleaned = sanitizeProcessLine(line);
    if (cleaned.isNotEmpty) return cleaned;
    if (end < 0) break;
    start = end + 1;
  }
  return '';
}

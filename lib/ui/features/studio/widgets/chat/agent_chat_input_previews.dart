part of '../agent_chat_input_bar.dart';

extension _AgentChatInputPreviews on _AgentChatInputBarState {
  /// 输入框顶部已引用的 `/session` 历史会话胶囊条（授权 Agent 只读查阅对应历史会话）
  Widget _buildStagedSessionsPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _stagedSessions.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 12,
                      color: colors.primary,
                    ),
                    label: l10n.slashSessionChipLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final session in _stagedSessions)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: _StagedSessionChip(
                      session: session,
                      removeTooltip: l10n.slashSessionChipRemoveTooltip,
                      onRemove: () {
                        _mutateState(
                          () => _stagedSessions.removeWhere(
                            (s) => s.id == session.id,
                          ),
                        );
                        widget.viewModel.chat.revokeSessionReference(
                          session.id,
                        );
                        _syncComposerNotifiers();
                        _inputFocusNode.requestFocus();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 输入框顶部已挂载的 `/skill` 技能胶囊条（可一键移除，发送时自动注入 LLM 上下文）
  Widget _buildStagedSkillsPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _stagedSkills.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.extension_outlined,
                      size: 12,
                      color: colors.primary,
                    ),
                    label: l10n.slashSkillMountedChipLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final skill in _stagedSkills)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: _StagedSkillChip(
                      skill: skill,
                      removeTooltip: l10n.slashSkillChipRemoveTooltip,
                      onRemove: () {
                        _mutateState(
                          () => _stagedSkills.removeWhere(
                            (s) => s.id == skill.id,
                          ),
                        );
                        _syncComposerNotifiers();
                        _inputFocusNode.requestFocus();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 输入框顶部轻量自动关联提示条（仅在正文隐式命中角色或系列时显示，支持一键移除或展开选形态）
  Widget _buildImplicitAutoLinksPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _implicitMatches.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.link_rounded,
                      size: 12,
                      color: colors.textMuted,
                    ),
                    label: l10n.chatLibraryAutoLinkedLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final match in _implicitMatches)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: Builder(
                      builder: (chipCtx) => CharacterMentionChip(
                        title: match.displayTitle,
                        category: match.entry?.category,
                        previewImagePath:
                            match.series?.coverImagePath ??
                            match.entry?.previewImagePath,
                        isSeries: match.isSeries,
                        seriesCount: match.series?.count,
                        hasVariants:
                            match.isSeries ||
                            (match.entry != null &&
                                match.entry!.hasSeries &&
                                widget.viewModel.library.mentionIndex
                                    .hasSeriesSiblings(match.entry!)),
                        tooltip: buildLibraryMentionTooltip(
                          context,
                          entry: match.entry,
                          series: match.series,
                        ),
                        removeTooltip: l10n.chatLibraryAutoLinkDismissTooltip,
                        onTap: () {
                          final token = match.isSeries
                              ? formatSeriesMentionToken(match.series!.name)
                              : match.entry!.title;
                          unawaited(
                            showAnchoredPopover<void>(
                              context: chipCtx,
                              preferAbove: true,
                              minWidth: widget.compact ? 280 : 260,
                              maxWidth: widget.compact ? 380 : 320,
                              maxHeight: 380,
                              builder: (_) => MentionChipPopoverSheet(
                                rawToken: token,
                                allEntries: widget.viewModel.library.entries,
                                onSwapToken: (selectedToken) {
                                  _inputController.appendMentionAtCursor(
                                    selectedToken,
                                  );
                                  _inputFocusNode.requestFocus();
                                },
                                onAppendToken: (extraToken) {
                                  _inputController.appendMentionAtCursor(
                                    extraToken,
                                  );
                                  _inputFocusNode.requestFocus();
                                },
                                onRemove: () {
                                  _mutateState(() {
                                    _suppressedImplicitKeys.add(match.key);
                                  });
                                  _refreshImplicitMatches();
                                },
                              ),
                            ),
                          );
                        },
                        onRemove: () {
                          _mutateState(() {
                            _suppressedImplicitKeys.add(match.key);
                          });
                          _refreshImplicitMatches();
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 待发送附件预览栏 (输入框内部顶部，有图片/动图/视频分帧或文本文件或处理中时平滑展开)
  Widget _buildAttachmentPreview() {
    final colors = context.colors;
    final hasContent =
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _processingImage;
    return AppPanelReveal(
      visible: hasContent,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xs,
        ),
        child: SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(
              top: AppSpacing.xsSm,
              right: AppSpacing.xsSm,
            ),
            children: [
              for (final attachment in _pendingAttachments)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.md),
                  child: ChatImageThumbnail(
                    bytes: attachment.bytes,
                    badgeLabel: attachment.image.isGif
                        ? 'GIF'
                        : (attachment.image.isVideoStoryboard ? 'VIDEO' : null),
                    onTap: () =>
                        showImageLightboxBytes(context, attachment.bytes),
                    onRemove: () {
                      _mutateState(
                        () => _pendingAttachments.remove(attachment),
                      );
                      _syncComposerNotifiers();
                    },
                  ),
                ),
              for (final file in _pendingFiles)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.md),
                  child: Center(
                    child: ChatFileAttachmentChip(
                      fileName: file.name,
                      sizeLabel: formatChatAttachmentSize(file.sizeBytes),
                      onTap: () => showChatFilePreviewDialog(context, file),
                      onRemove: () {
                        _mutateState(() => _pendingFiles.remove(file));
                        _syncComposerNotifiers();
                      },
                    ),
                  ),
                ),
              if (_processingImage)
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Center(
                    child: AppMatrixDotLoader(
                      variant: AppMatrixDotVariant.pulse,
                      rounded: true,
                      dotSize: 2.5,
                      gap: 2.0,
                      baseColor: colors.primary.withValues(
                        alpha: AppOpacity.borderSubtle,
                      ),
                      activeColor: colors.primary,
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

/// 输入框顶部已引用的历史会话胶囊
class _StagedSessionChip extends StatelessWidget {
  final SlashSessionChipInfo session;
  final String removeTooltip;
  final VoidCallback onRemove;

  const _StagedSessionChip({
    required this.session,
    required this.removeTooltip,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final tip = session.messageCount > 0
        ? '${session.title} (${context.l10n.slashSessionMsgCount(session.messageCount)})'
        : session.title;
    return _StagedMetaChip(
      icon: Icons.chat_bubble_outline_rounded,
      label: session.title,
      tooltip: tip,
      removeTooltip: removeTooltip,
      maxLabelWidth: 180,
      onRemove: onRemove,
    );
  }
}

/// 输入框顶部已挂载技能胶囊（视觉对齐 `CharacterMentionChip`）
class _StagedSkillChip extends StatelessWidget {
  final SlashSkillChipInfo skill;
  final String removeTooltip;
  final VoidCallback onRemove;

  const _StagedSkillChip({
    required this.skill,
    required this.removeTooltip,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final tip = skill.description.trim().isNotEmpty
        ? '${skill.name}\n${skill.description.trim()}'
        : skill.name;
    return _StagedMetaChip(
      icon: Icons.extension_outlined,
      label: skill.name,
      tooltip: tip,
      removeTooltip: removeTooltip,
      maxLabelWidth: 168,
      onRemove: onRemove,
    );
  }
}

class _StagedMetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final String removeTooltip;
  final double maxLabelWidth;
  final VoidCallback onRemove;

  const _StagedMetaChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.removeTooltip,
    required this.maxLabelWidth,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelStyle = TextStyle(
      fontSize: 11.5,
      height: 1.1,
      fontWeight: FontWeight.w500,
      color: colors.primary,
    );

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xsSm,
          AppSpacing.xxs,
          AppSpacing.xs,
          AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.primaryTint,
          borderRadius: BorderRadius.circular(AppRadius.smMd),
          border: Border.all(
            color: colors.primary.withValues(alpha: AppOpacity.borderSubtle),
          ),
        ),
        child: AppIconLabel(
          gap: AppSpacing.xs,
          trailingGap: AppSpacing.xs,
          leading: Icon(icon, size: 11.5, color: colors.primary),
          label: label,
          style: labelStyle,
          labelWidget: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxLabelWidth),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle,
            ),
          ),
          trailing: AppTactilePressable(
            tier: AppTactileTier.micro,
            onTap: onRemove,
            semanticLabel: removeTooltip,
            semanticButton: true,
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: removeTooltip,
              child: Icon(
                Icons.close_rounded,
                size: 12,
                color: colors.primary.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

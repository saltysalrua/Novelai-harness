part of '../presets_settings_tab.dart';

extension _PresetsSkillsToolsSections on _PresetsSettingsTabState {
  Widget _buildSkillsSection(
    BuildContext context, {
    required AgentPreset currentPreset,
    required List<Skill> availableSkills,
    required int enabledSkillCount,
  }) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title:
              '${l10n.settingsSectionAvailableSkills} ($enabledSkillCount/${availableSkills.length})',
          trailing: AppControlFlow(
            spacing: 6,
            children: [
              if (widget.onOpenExtensionsTab != null)
                AppActionButton(
                  icon: Icons.extension_outlined,
                  label: l10n.skillManageLibraryButton,
                  iconSize: 14,
                  height: AppFormMetrics.toolbarHeight,
                  onPressed: widget.onOpenExtensionsTab,
                ),
              AppActionButton(
                icon: Icons.file_upload_outlined,
                label: l10n.skillDialogImportTitle,
                iconSize: 14,
                height: AppFormMetrics.toolbarHeight,
                onPressed: _openImportSkillDialog,
              ),
              AppActionButton(
                icon: Icons.add_rounded,
                label: l10n.skillDialogNewTitle,
                variant: AppActionButtonVariant.tonal,
                height: AppFormMetrics.toolbarHeight,
                onPressed: _openNewSkillDialog,
              ),
            ],
          ),
        ),
        if (availableSkills.length > 4 || !currentPreset.isBuiltin) ...[
          _buildFilterStrip(
            controller: _skillSearchController,
            searchHint: l10n.skillSearchHint,
            showSearch: availableSkills.length > 4,
            showBulkActions: !currentPreset.isBuiltin,
            onSearchChanged: (val) => _skillSearchQueryNotifier.value = val,
            onSearchClear: () => _skillSearchQueryNotifier.value = '',
            onEnableAll: () => _mutateState(
              () => _draft.setAllSkills(
                availableSkills.map((s) => s.id).toList(),
                l10n.presetDefaultCustomName,
              ),
            ),
            onDisableAll: () => _mutateState(
              () => _draft.setAllSkills(const [], l10n.presetDefaultCustomName),
            ),
          ),
          const SizedBox(height: 10),
        ],
        ValueListenableBuilder<String>(
          valueListenable: _skillSearchQueryNotifier,
          builder: (context, rawQuery, _) {
            final skillQuery = rawQuery.trim().toLowerCase();
            final filteredSkills = skillQuery.isEmpty
                ? availableSkills
                : availableSkills
                      .where(
                        (s) =>
                            s.name.toLowerCase().contains(skillQuery) ||
                            s.id.toLowerCase().contains(skillQuery) ||
                            s.description.toLowerCase().contains(skillQuery),
                      )
                      .toList();
            if (filteredSkills.isEmpty) {
              return AppEmptyState(
                icon: Icons.search_off_rounded,
                title: l10n.skillNoMatching,
                isCompact: true,
              );
            }
            return _buildResponsiveGrid(
              itemCount: filteredSkills.length,
              itemBuilder: (index, cardWidth) {
                final skill = filteredSkills[index];
                final isEnabled = currentPreset.enabledSkillIds.contains(
                  skill.id,
                );
                final isPinned = currentPreset.pinnedSkillIds.contains(
                  skill.id,
                );
                final isOverridden = widget.viewModel.isBuiltinSkillOverridden(
                  skill.id,
                );
                return SkillCard(
                  width: cardWidth,
                  skill: skill,
                  isEnabled: isEnabled,
                  isPinned: isPinned,
                  isOverridden: isOverridden,
                  onToggle: currentPreset.isBuiltin
                      ? null
                      : (val) => _mutateState(
                          () => _draft.toggleSkill(
                            skill.id,
                            val,
                            l10n.presetDefaultCustomName,
                          ),
                        ),
                  onTogglePin: currentPreset.isBuiltin
                      ? null
                      : (val) => _mutateState(
                          () => _draft.togglePinnedSkill(
                            skill.id,
                            val,
                            l10n.presetDefaultCustomName,
                          ),
                        ),
                  onEdit: _openEditSkillDialog,
                  onExport: _exportSkillPackage,
                  onResetDefault: isOverridden
                      ? () => _resetBuiltinSkill(skill)
                      : null,
                  onDelete: !skill.isBuiltin ? () => _deleteSkill(skill) : null,
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildToolsSection(
    BuildContext context, {
    required AgentPreset currentPreset,
    required List<AgentTool> availableTools,
    required int enabledToolCount,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title:
              '${l10n.settingsSectionEnabledTools} ($enabledToolCount/${availableTools.length})',
          trailing: AppActionButton(
            icon: Icons.add_rounded,
            label: l10n.toolDialogNewTitle,
            variant: AppActionButtonVariant.tonal,
            height: AppFormMetrics.toolbarHeight,
            onPressed: _openNewToolDialog,
          ),
        ),
        AppSoftContainer(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 9,
          ),
          child: Row(
            children: [
              Icon(
                Icons.hub_outlined,
                size: 16,
                color: currentPreset.allowMcpTools
                    ? colors.primary
                    : colors.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.presetAllowMcpTools,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              AppSwitch(
                value: currentPreset.allowMcpTools,
                onChanged: currentPreset.isBuiltin
                    ? null
                    : (val) => _mutateState(
                        () => _draft.setAllowMcpTools(
                          val,
                          l10n.presetDefaultCustomName,
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildFilterStrip(
          controller: _toolSearchController,
          searchHint: l10n.toolSearchHint,
          showSearch: availableTools.length > 4,
          showBulkActions: !currentPreset.isBuiltin,
          onSearchChanged: (val) => _toolSearchQueryNotifier.value = val,
          onSearchClear: () => _toolSearchQueryNotifier.value = '',
          onEnableAll: () => _mutateState(
            () => _draft.setAllTools(
              availableTools.map((t) => t.name).toList(),
              l10n.presetDefaultCustomName,
            ),
          ),
          onDisableAll: () => _mutateState(
            () => _draft.setAllTools(const [], l10n.presetDefaultCustomName),
          ),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<String>(
          valueListenable: _toolSearchQueryNotifier,
          builder: (context, rawQuery, _) {
            final toolQuery = rawQuery.trim().toLowerCase();
            final filteredTools = toolQuery.isEmpty
                ? availableTools
                : availableTools
                      .where(
                        (t) =>
                            t.label.toLowerCase().contains(toolQuery) ||
                            t.name.toLowerCase().contains(toolQuery) ||
                            t.description.toLowerCase().contains(toolQuery),
                      )
                      .toList();
            if (filteredTools.isEmpty) {
              return AppEmptyState(
                icon: Icons.search_off_rounded,
                title: l10n.toolNoMatching,
                isCompact: true,
              );
            }
            return _buildResponsiveGrid(
              itemCount: filteredTools.length,
              itemBuilder: (index, cardWidth) {
                final tool = filteredTools[index];
                final isEnabled = currentPreset.isToolEnabled(tool.name);
                return ToolCard(
                  width: cardWidth,
                  tool: tool,
                  isEnabled: isEnabled,
                  onToggle: currentPreset.isBuiltin
                      ? null
                      : (val) => _mutateState(
                          () => _draft.toggleTool(
                            tool.name,
                            val,
                            l10n.presetDefaultCustomName,
                          ),
                        ),
                  onInspectSchema: _openInspectToolSchemaDialog,
                  onEditCustomTool: tool is CustomAgentTool
                      ? _openEditToolDialog
                      : null,
                  onDelete: !tool.isBuiltin ? () => _deleteTool(tool) : null,
                );
              },
            );
          },
        ),
      ],
    );
  }
}

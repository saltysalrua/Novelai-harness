part of '../presets_settings_tab.dart';

extension _PresetsSkillsToolsSections on _PresetsSettingsTabState {
  Widget _buildSkillsSection(
    BuildContext context, {
    required AgentPreset currentPreset,
    required List<Skill> availableSkills,
    required int enabledSkillCount,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.settingsSectionAvailableSkills} ($enabledSkillCount/${availableSkills.length})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              if (widget.onOpenExtensionsTab != null) ...[
                AppIconButton(
                  icon: Icons.extension_outlined,
                  size: 30,
                  iconSize: 15,
                  radius: AppRadius.pill,
                  variant: AppIconButtonVariant.outlined,
                  tooltip: l10n.skillManageLibraryButton,
                  onPressed: widget.onOpenExtensionsTab,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              AppIconButton(
                icon: Icons.file_upload_outlined,
                size: 30,
                iconSize: 15,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.skillDialogImportTitle,
                onPressed: _openImportSkillDialog,
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.add_rounded,
                size: 30,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                backgroundColor: colors.primaryTint,
                iconColor: colors.primary,
                tooltip: l10n.skillDialogNewTitle,
                onPressed: _openNewSkillDialog,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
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
          const SizedBox(height: AppSpacing.sm),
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
                            s.category.toLowerCase().contains(skillQuery) ||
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
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.settingsSectionEnabledTools} ($enabledToolCount/${availableTools.length})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              AppIconButton(
                icon: Icons.add_rounded,
                size: 30,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                backgroundColor: colors.primaryTint,
                iconColor: colors.primary,
                tooltip: l10n.toolDialogNewTitle,
                onPressed: _openNewToolDialog,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSettingGroup(
          children: [
            AppSettingTile.switchTile(
              title: l10n.presetAllowMcpTools,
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
        const SizedBox(height: AppSpacing.sm),
        if (availableTools.length > 4 || !currentPreset.isBuiltin) ...[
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
          const SizedBox(height: AppSpacing.sm),
        ],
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

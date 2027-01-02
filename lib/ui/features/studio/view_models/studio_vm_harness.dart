part of 'studio_view_model.dart';

/// Agent Harness 装配 / LLM 与思考强度切换 / 预设技能工具 CRUD
mixin _StudioHarnessMixin on _StudioCore {
  void _setupHarnessAndTools() {
    final host = _StudioToolAssemblerHost(this as StudioViewModel);
    StudioToolAssembler.assemble(host);
    _localMcpTools = StudioToolAssembler.assembleLocalMcpTools(
      host,
      getPaidPolicy: () => _config.localMcpServer.paidPolicy,
    );
    _localMcpServer.refreshExposedTools();
  }

  void _syncMcpToolsToRegistry() {
    final oldMcpNames = _toolRegistry
        .getAll()
        .whereType<McpAgentTool>()
        .map((t) => t.name)
        .toList();
    for (final name in oldMcpNames) {
      _toolRegistry.unregister(name);
    }
    for (final mcpTool in _mcpManager.buildAgentTools(
      isModelMultimodal: () =>
          _config.activeLlmProvider.activeModel.isMultimodal,
    )) {
      _toolRegistry.register(mcpTool);
    }
    _harness.memoryChanged();
  }

  /// 动态调整 Agent 思考强度 (在对话工作台中随点随切)
  void setThinkingEffort(ThinkingEffort effort) {
    final normalized = _config.activeLlmProvider.activeModel
        .normalizeThinkingEffort(effort);
    if (_currentThinkingEffort == normalized) return;
    _currentThinkingEffort = normalized;
    _setupHarnessAndTools();
    _sessionLog.recordThinkingLevelChange(normalized.id);
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  /// 动态切换当前生效的供应商
  void switchActiveProvider(String providerId) {
    if (!_config.llmProviders.any((p) => p.id == providerId)) return;
    _config = _config.copyWith(activeLlmProviderId: providerId);
    _currentThinkingEffort =
        _config.activeLlmProvider.activeModel.defaultThinkingEffort;

    unawaited(_configService.saveConfig(_config));
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _sessionLog.recordModelChange(
      providerId,
      _config.activeLlmProvider.activeModel.id,
    );
    _setupHarnessAndTools();
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  /// 原子切换当前生效的供应商与模型 (单次落盘与重建 Harness)
  void switchActiveProviderAndModel(String providerId, String modelId) {
    LlmProviderConfig? targetProvider;
    for (final p in _config.llmProviders) {
      if (p.id == providerId) {
        targetProvider = p;
        break;
      }
    }
    if (targetProvider == null) return;
    LlmModelConfig? targetModel;
    for (final m in targetProvider.models) {
      if (m.id == modelId) {
        targetModel = m;
        break;
      }
    }
    if (targetModel == null) return;

    if (_config.activeLlmProviderId == providerId &&
        targetProvider.activeModelId == modelId) {
      return;
    }

    final updatedProviders = _config.llmProviders
        .map((p) => p.id == providerId ? p.copyWith(activeModelId: modelId) : p)
        .toList();

    _config = _config.copyWith(
      llmProviders: updatedProviders,
      activeLlmProviderId: providerId,
    );
    _currentThinkingEffort = targetModel.defaultThinkingEffort;

    unawaited(_configService.saveConfig(_config));
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _sessionLog.recordModelChange(providerId, modelId);
    _setupHarnessAndTools();
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  /// 立即持久化当前激活的工作区项目名（仅当目标目录与已保存工作区目录一致时写入，避免草稿目录与持久化项目错配）
  Future<bool> persistWorkspaceActiveProject(
    String projectName, {
    required String expectedWorkspaceDirectory,
  }) async {
    final sameWorkspace = await WorkspacePathGuard.areSameWorkspaceRoot(
      _config.workspaceDirectory,
      expectedWorkspaceDirectory,
    );
    if (!sameWorkspace) return false;
    final normalized = WorkspaceProjectService.normalizeProjectName(
      projectName,
    );
    if (_config.workspaceActiveProject == normalized) return true;
    _config = _config.copyWith(workspaceActiveProject: normalized);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    notifyListeners();
    return true;
  }

  /// 立即持久化 LLM 供应商列表 (设置对话框在线拉取后写盘，避免忘记点保存丢失)
  Future<void> persistLlmProviders(
    List<LlmProviderConfig> providers,
    String activeProviderId,
  ) async {
    _config = _config.copyWith(
      llmProviders: List<LlmProviderConfig>.unmodifiable(providers),
      activeLlmProviderId: activeProviderId,
    );
    _currentThinkingEffort =
        _config.activeLlmProvider.activeModel.defaultThinkingEffort;

    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  // ------------------------- 预设管理 -------------------------

  /// 切换 Agent 当前预设（仅更新预设与工具配置，不往对话上下文插入提示消息）
  @override
  void selectPreset(AgentPreset preset) {
    _harness.setPreset(preset);
    _config = _config.copyWith(activePresetId: preset.id);
    unawaited(_configService.saveConfig(_config));
    _syncChangeBus.markDirty(SyncChangeSource.config);
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  /// 保存/更新预设配置
  Future<void> savePreset(AgentPreset preset) async {
    final currentList = presets.toList();
    final index = currentList.indexWhere((p) => p.id == preset.id);
    if (index >= 0) {
      currentList[index] = preset;
    } else {
      currentList.add(preset);
    }
    _config = _config.copyWith(presets: currentList);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  /// 删除自定义预设
  Future<void> deletePreset(String presetId) async {
    if (presets.length <= 1) return;
    final currentList = presets.where((p) => p.id != presetId).toList();
    var activeId = _config.activePresetId;
    if (activeId == presetId) {
      activeId = currentList.first.id;
    }
    _config = _config.copyWith(presets: currentList, activePresetId: activeId);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    chat.notifyMessagesChanged();
    notifyListeners();
  }

  // ------------------------- 技能管理 -------------------------

  Future<T> _withSkillWrite<T>(Future<T> Function() operation) {
    final result = _skillWriteQueue.then((_) => operation());
    _skillWriteQueue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  Future<SkillPackage> readSkillImportFile(String path, {String? filename}) =>
      _skillPackageService.readImportFile(path, filename: filename);
  Future<List<SkillPackage>> readSkillImportFileAll(
    String path, {
    String? filename,
  }) => _skillPackageService.readImportFileAll(path, filename: filename);
  Future<SkillPackage> readSkillImportBytes(Uint8List bytes, String filename) =>
      _skillPackageService.readImportBytes(bytes, filename);
  Future<List<SkillPackage>> readSkillImportBytesAll(
    Uint8List bytes,
    String filename,
  ) => _skillPackageService.readImportBytesAll(bytes, filename);
  Future<SkillPackage> readSkillImportDirectory(String path) =>
      _skillPackageService.readImportDirectory(path);
  Future<List<SkillPackage>> readSkillImportDirectoryAll(String path) =>
      _skillPackageService.readImportDirectoryAll(path);
  Future<List<SkillPackage>> readSkillImportPathAll(String path) =>
      _skillPackageService.readImportPathAll(path);
  Future<Uint8List> readSkillResource(Skill skill, String path) =>
      _skillPackageService.readResource(skill, path);
  Future<Uint8List> exportSkillPackage(Skill skill) =>
      _skillPackageService.exportPackage(skill);

  /// 获取所有已有技能的去重有序分类列表（不含空字符串）
  List<String> get skillCategories {
    final seen = <String>{};
    final result = <String>[];
    for (final skill in availableSkills) {
      final cat = skill.category.trim();
      if (cat.isNotEmpty && seen.add(cat)) {
        result.add(cat);
      }
    }
    result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List<String>.unmodifiable(result);
  }

  /// 判断内置技能是否存在本地覆盖版本
  bool isBuiltinSkillOverridden(String skillId) =>
      BuiltinSkills.all.any((b) => b.id == skillId) &&
      _config.customSkills.any((s) => s.id == skillId);

  /// 将被覆盖修改过的内置技能恢复为出厂默认版本
  Future<void> resetBuiltinSkill(String skillId) => _withSkillWrite(() async {
    if (!isBuiltinSkillOverridden(skillId)) return;
    await _commitSkillConfig(
      _config.copyWith(
        customSkills: _config.customSkills
            .where((s) => s.id != skillId)
            .toList(),
      ),
    );
  });

  /// 确认后才安装。重名拒绝覆盖（可在编辑框改 ID），配置提交失败清理本次安装。
  Future<Skill> importSkillPackage(SkillPackage package, Skill edited) =>
      _withSkillWrite(() async {
        _checkSkillConflict(edited.id);
        if (package.skill.resourcePaths.isNotEmpty) {
          SkillPackageService.validateSkill(edited);
        }
        final installed = await _skillPackageService.install(package, edited);
        try {
          await _saveSkill(installed, requireNew: true);
          return installed;
        } catch (_) {
          await _discardSkillPackage(installed);
          rethrow;
        }
      });

  void _checkSkillConflict(String id, {String? originalId}) {
    if (id.trim().isEmpty) throw FormatException(vmL10n.skillIdEmptyError);
    final conflict = availableSkills.any(
      (s) => s.id.toLowerCase() == id.toLowerCase() && s.id != originalId,
    );
    if (conflict) throw FormatException(vmL10n.skillDuplicateId(id));
  }

  /// 编辑保留托管资源；改 ID 时同步预设引用，避免旧条目与资源丢失。
  Future<void> saveCustomSkill(
    Skill skill, {
    String? originalId,
    bool requireNew = false,
  }) => _withSkillWrite(
    () => _saveSkill(skill, originalId: originalId, requireNew: requireNew),
  );

  Future<void> _saveSkill(
    Skill skill, {
    String? originalId,
    bool requireNew = false,
  }) async {
    final oldId = requireNew ? null : (originalId ?? skill.id);
    _checkSkillConflict(skill.id, originalId: oldId);
    final old = oldId == null ? null : _skillRegistry.get(oldId);
    if (old?.isBuiltin == true && skill.id != old!.id) {
      throw FormatException(vmL10n.skillDuplicateId(skill.id));
    }
    final saved = old == null
        ? skill
        : skill.copyWith(
            packageId: old.packageId,
            resourcePaths: old.resourcePaths,
            isBuiltin: old.isBuiltin,
          );
    final customList = _config.customSkills.where((s) => s.id != oldId).toList()
      ..add(saved);
    final updatedPresets = _config.presets
        .map(
          (preset) => oldId != null && oldId != saved.id
              ? preset.copyWith(
                  enabledSkillIds: preset.enabledSkillIds
                      .map((id) => id == oldId ? saved.id : id)
                      .toList(),
                )
              : preset,
        )
        .toList();
    await _commitSkillConfig(
      _config.copyWith(customSkills: customList, presets: updatedPresets),
    );
  }

  Future<void> _commitSkillConfig(AppConfig next) async {
    final previous = _config;
    _config = next;
    try {
      await _configService.saveConfig(next);
    } catch (_) {
      if (identical(_config, next)) _config = previous;
      rethrow;
    }
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    notifyListeners();
  }

  Future<void> _discardSkillPackage(Skill skill) async {
    try {
      await _skillPackageService.deletePackage(skill);
    } catch (error, stackTrace) {
      // 已提交的配置不回滚；清理失败最多遗留不可寻址的托管资源。
      DiagnosticLogger.logError(
        scope: 'StudioViewModel',
        operation: 'cleanupSkillPackage',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 先提交移除配置，再清理托管包；绝不删除用户导入源。
  Future<void> deleteCustomSkill(String skillId) async {
    await deleteCustomSkills(<String>[skillId]);
  }

  /// 批量删除多个自定义技能（自动跳过内置技能，单次提交配置并清理无主托管包）。
  Future<int> deleteCustomSkills(Iterable<String> skillIds) =>
      _withSkillWrite(() async {
        final targets = <Skill>[];
        final targetIds = <String>{};
        for (final rawId in skillIds) {
          if (!targetIds.add(rawId)) continue;
          final existing = _skillRegistry.get(rawId);
          if (existing != null && !existing.isBuiltin) {
            targets.add(existing);
          }
        }
        if (targets.isEmpty) return 0;
        final removeIdSet = targets.map((s) => s.id).toSet();
        await _commitSkillConfig(
          _config.copyWith(
            customSkills: _config.customSkills
                .where((s) => !removeIdSet.contains(s.id))
                .toList(),
            presets: _config.presets
                .map(
                  (preset) => preset.copyWith(
                    enabledSkillIds: preset.enabledSkillIds
                        .where((id) => !removeIdSet.contains(id))
                        .toList(),
                    pinnedSkillIds: preset.pinnedSkillIds
                        .where((id) => !removeIdSet.contains(id))
                        .toList(),
                  ),
                )
                .toList(),
          ),
        );
        final referencedPackages = _config.customSkills
            .map((s) => s.packageId)
            .whereType<String>()
            .toSet();
        for (final old in targets) {
          if (old.packageId != null &&
              !referencedPackages.contains(old.packageId)) {
            await _discardSkillPackage(old);
          }
        }
        return targets.length;
      });

  /// 批量更新技能分类（留空表示清除分类；支持自定义与内置技能，单次提交配置）。
  Future<int> updateSkillsCategory(
    Iterable<String> skillIds,
    String category,
  ) => _withSkillWrite(() async {
    final normalizedCategory = category.trim();
    final targetIds = skillIds.toSet();
    if (targetIds.isEmpty) return 0;

    final customById = <String, Skill>{
      for (final s in _config.customSkills) s.id: s,
    };
    var updatedCount = 0;
    for (final id in targetIds) {
      final existing = _skillRegistry.get(id);
      if (existing == null) continue;
      if (existing.category.trim() == normalizedCategory) continue;
      customById[existing.id] = existing.copyWith(category: normalizedCategory);
      updatedCount++;
    }
    if (updatedCount == 0) return 0;

    await _commitSkillConfig(
      _config.copyWith(customSkills: customById.values.toList()),
    );
    return updatedCount;
  });

  // ------------------------- 自定义工具管理 -------------------------

  /// 保存/更新自定义扩展工具
  Future<void> saveCustomTool(CustomAgentTool tool) async {
    final customTools = _config.customTools.toList();
    final idx = customTools.indexWhere((t) => t.name == tool.name);
    if (idx >= 0) {
      customTools[idx] = tool;
    } else {
      customTools.add(tool);
    }
    _config = _config.copyWith(customTools: customTools);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    notifyListeners();
  }

  /// 删除自定义扩展工具
  Future<void> deleteCustomTool(String toolName) async {
    final customTools = _config.customTools
        .where((t) => t.name != toolName)
        .toList();
    _config = _config.copyWith(customTools: customTools);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    _setupHarnessAndTools();
    notifyListeners();
  }

  // ------------------------- MCP 服务管理 (CodeMode) -------------------------

  List<McpServerConfig> get mcpServers => _config.mcpServers;

  McpServerRuntimeState mcpServerState(String serverId) =>
      _mcpManager.stateOf(serverId);

  List<McpToolDescriptor> get discoveredMcpTools => _mcpManager.discoveredTools;

  /// 新增或更新单个 MCP 服务配置并同步连接
  Future<void> saveMcpServer(
    McpServerConfig server, {
    String? originalId,
  }) async {
    final list = _config.mcpServers.toList();
    final targetId = originalId ?? server.id;
    final idx = list.indexWhere((s) => s.id == targetId);
    if (idx >= 0) {
      list[idx] = server;
    } else {
      // 防止 ID 碰撞
      var uniqueId = server.id;
      var suffix = 2;
      while (list.any((s) => s.id == uniqueId)) {
        uniqueId = '${server.id}-$suffix';
        suffix++;
      }
      list.add(uniqueId == server.id ? server : server.copyWith(id: uniqueId));
    }
    _config = _config.copyWith(mcpServers: list);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    notifyListeners();
  }

  /// 批量导入 MCP 服务配置（重名按 ID 更新，不重复堆叠）
  Future<int> importMcpServers(List<McpServerConfig> incoming) async {
    if (incoming.isEmpty) return 0;
    final list = _config.mcpServers.toList();
    for (final server in incoming) {
      final idx = list.indexWhere((s) => s.id == server.id);
      if (idx >= 0) {
        list[idx] = server;
      } else {
        list.add(server);
      }
    }
    _config = _config.copyWith(mcpServers: list);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    notifyListeners();
    return incoming.length;
  }

  /// 启停指定 MCP 服务
  Future<void> toggleMcpServer(String serverId, bool enabled) async {
    final list = _config.mcpServers
        .map((s) => s.id == serverId ? s.copyWith(enabled: enabled) : s)
        .toList();
    _config = _config.copyWith(mcpServers: list);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    notifyListeners();
  }

  /// 删除 MCP 服务
  Future<void> deleteMcpServer(String serverId) async {
    final list = _config.mcpServers.where((s) => s.id != serverId).toList();
    _config = _config.copyWith(mcpServers: list);
    await _configService.saveConfig(_config);
    _syncChangeBus.markDirty(SyncChangeSource.config);
    await _mcpManager.syncConfigs(_config.mcpServers);
    _syncMcpToolsToRegistry();
    notifyListeners();
  }

  /// 立即连接/刷新指定 MCP 服务
  Future<McpServerRuntimeState> reconnectMcpServer(String serverId) =>
      _mcpManager.connectServer(serverId);

  /// 重连所有已启用的 MCP 服务
  Future<void> reconnectAllMcpServers() => _mcpManager.reconnectAllEnabled();

  // ------------------------- 本机 MCP Server (对外暴露应用能力) -------------------------

  LocalMcpServerConfig get localMcpServerConfig => _config.localMcpServer;

  LocalMcpServerRuntimeState get localMcpServerState => _localMcpServer.state;

  bool get isLocalMcpServerRunning => _localMcpServer.isRunning;

  List<AgentTool> get localMcpExposableTools =>
      List<AgentTool>.unmodifiable(_localMcpTools);

  Future<void> _syncLocalMcpServerOnStartup() async {
    var serverCfg = _config.localMcpServer;
    if (serverCfg.enabled && serverCfg.authToken.trim().isEmpty) {
      serverCfg = serverCfg.copyWith(
        authToken: LocalMcpServerConfig.generateAuthToken(),
      );
      _config = _config.copyWith(localMcpServer: serverCfg);
      try {
        await _configService.saveConfig(_config);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'StudioViewModel',
          operation: 'syncLocalMcpServerOnStartup.saveToken',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    await _localMcpServer.syncConfig(serverCfg);
  }

  /// 更新本机 MCP Server 配置并立即应用到运行中的监听实例。
  Future<LocalMcpServerRuntimeState> updateLocalMcpServerConfig(
    LocalMcpServerConfig next,
  ) async {
    var resolved = next.copyWith(
      port: LocalMcpServerConfig.normalizePort(next.port),
    );
    if (resolved.enabled && resolved.authToken.trim().isEmpty) {
      resolved = resolved.copyWith(
        authToken: LocalMcpServerConfig.generateAuthToken(),
      );
    }
    _config = _config.copyWith(localMcpServer: resolved);
    await _configService.saveConfig(_config);
    final runtime = await _localMcpServer.syncConfig(resolved);
    notifyListeners();
    return runtime;
  }

  /// 启停本机 MCP Server（首次启用且未生成密钥时自动签发随机 Bearer Token）。
  Future<LocalMcpServerRuntimeState> setLocalMcpServerEnabled(bool enabled) =>
      updateLocalMcpServerConfig(
        _config.localMcpServer.copyWith(enabled: enabled),
      );

  /// 轮换本机 MCP Server 的 Bearer Token（旧会话将自动失效）。
  Future<LocalMcpServerRuntimeState> regenerateLocalMcpServerToken() =>
      updateLocalMcpServerConfig(
        _config.localMcpServer.copyWith(
          authToken: LocalMcpServerConfig.generateAuthToken(),
        ),
      );

  /// 重启本机 MCP Server 监听端口。
  Future<LocalMcpServerRuntimeState> restartLocalMcpServer() =>
      _localMcpServer.restart();

  // ------------------------- 会话上下文导出与图文资产打包 -------------------------

  /// 当前会话按轮次切分的只读列表（供导出与打包弹窗勾选）。
  List<ChatExportTurnItem> get exportableChatTurns {
    final slices = ContextExportFormatter.groupTurns(_harness.messages);
    return List<ChatExportTurnItem>.unmodifiable([
      for (final s in slices)
        ChatExportTurnItem(
          turnIndex: s.turnIndex,
          replyNumbers: s.replyNumbers,
          chatImageCount: s.chatImageCount,
          userPreview: s.userPreview,
          assistantPreview: s.assistantPreview,
          createdAt: s.createdAt,
        ),
    ]);
  }

  /// 当前选定轮次内可打包的聊天区图片数量。
  int countExportableChatImages({Set<int>? turnIndices}) {
    final selected = ContextExportFormatter.selectMessages(
      _harness.messages,
      turnIndices: turnIndices,
    );
    return ContextExportFormatter.collectChatImages(selected).length;
  }

  /// 将选定轮次上下文保存至当前激活工作区。
  Future<ChatContextExportOutcome> exportChatContextToWorkspace({
    required Set<int> turnIndices,
    ChatContextExportFormat format = ChatContextExportFormat.markdown,
    String? relativePath,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
  }) async {
    final messages = ContextExportFormatter.selectMessages(
      _harness.messages,
      turnIndices: turnIndices,
    );
    if (messages.isEmpty) {
      return const ChatContextExportOutcome(
        savedPath: null,
        messageCount: 0,
        byteLength: 0,
      );
    }
    final workspaceRoot = await WorkspaceProjectService.instance
        .resolveActiveProjectRoot(
          workspaceDirectory: _config.workspaceDirectory,
          activeProject: _config.workspaceActiveProject,
        );
    final result = await SessionExportService.saveContextToWorkspace(
      workspaceRoot: workspaceRoot,
      request: ContextExportRequest(
        messages: messages,
        format: _toCoreExportFormat(format),
        relativePath: relativePath,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        title: title,
      ),
    );
    return ChatContextExportOutcome(
      savedPath: result.relativePath,
      messageCount: result.messageCount,
      byteLength: result.byteLength,
    );
  }

  /// 将选定轮次上下文通过系统另存为对话框导出到本地文件。
  Future<ChatContextExportOutcome> exportChatContextToFile({
    required Set<int> turnIndices,
    ChatContextExportFormat format = ChatContextExportFormat.markdown,
    String? fileName,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
    String? dialogTitle,
  }) async {
    final messages = ContextExportFormatter.selectMessages(
      _harness.messages,
      turnIndices: turnIndices,
    );
    if (messages.isEmpty) {
      return const ChatContextExportOutcome(
        savedPath: null,
        messageCount: 0,
        byteLength: 0,
      );
    }
    final exportableCount = ContextExportFormatter.filterExportableMessages(
      messages,
      includeToolCalls: includeToolCalls,
    ).length;
    final coreFormat = _toCoreExportFormat(format);
    final bytes = SessionExportService.buildContextBytes(
      messages: messages,
      format: coreFormat,
      includeThoughts: includeThoughts,
      includeToolCalls: includeToolCalls,
      title: title,
    );
    final suggestedName = _resolveExportFileName(
      customName: fileName,
      fallback: SessionExportService.defaultContextFileName(coreFormat),
      extension: coreFormat.extension,
    );
    final savedPath = await saveLocalFileBytes(
      fileName: suggestedName,
      bytes: bytes,
      allowedExtensions: [coreFormat.extension],
      dialogTitle: dialogTitle,
    );
    return ChatContextExportOutcome(
      savedPath: savedPath,
      messageCount: exportableCount,
      byteLength: bytes.length,
    );
  }

  /// 将上下文、聊天区图片与画板图片打包为 ZIP 并写入当前激活工作区。
  Future<ChatAssetBundleOutcome> packSessionAssetsToWorkspace({
    required Set<int> turnIndices,
    required bool includeContext,
    required bool includeChatImages,
    required Set<String> canvasImageIds,
    String? relativePath,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
  }) async {
    final messages = (includeContext || includeChatImages)
        ? ContextExportFormatter.selectMessages(
            _harness.messages,
            turnIndices: turnIndices,
          )
        : const <AgentMessage>[];
    final selectedCanvas = canvasImageIds.isEmpty
        ? const <NaiGeneratedImage>[]
        : canvas.gallery
              .where((img) => canvasImageIds.contains(img.id))
              .toList(growable: false);
    final workspaceRoot = await WorkspaceProjectService.instance
        .resolveActiveProjectRoot(
          workspaceDirectory: _config.workspaceDirectory,
          activeProject: _config.workspaceActiveProject,
        );
    final result = await SessionExportService.saveAssetBundleToWorkspace(
      workspaceRoot: workspaceRoot,
      request: AssetBundleRequest(
        messages: messages,
        relativePath: relativePath,
        includeContext: includeContext,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        includeChatImages: includeChatImages,
        includeCanvasImages: selectedCanvas.isNotEmpty,
        title: title,
      ),
      canvasImages: selectedCanvas,
      config: _config,
      loadCanvasBytes: canvas.ensureImageLoaded,
    );
    return ChatAssetBundleOutcome(
      savedPath: result.relativePath,
      messageCount: result.messageCount,
      chatImageCount: result.chatImageCount,
      canvasImageCount: result.canvasImageCount,
      byteLength: result.byteLength,
    );
  }

  /// 将上下文、聊天区图片与画板图片打包为 ZIP 并通过系统另存为导出。
  Future<ChatAssetBundleOutcome> exportSessionAssetsZip({
    required Set<int> turnIndices,
    required bool includeContext,
    required bool includeChatImages,
    required Set<String> canvasImageIds,
    String? fileName,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
    String? dialogTitle,
  }) async {
    final messages = (includeContext || includeChatImages)
        ? ContextExportFormatter.selectMessages(
            _harness.messages,
            turnIndices: turnIndices,
          )
        : const <AgentMessage>[];
    final selectedCanvas = canvasImageIds.isEmpty
        ? const <NaiGeneratedImage>[]
        : canvas.gallery
              .where((img) => canvasImageIds.contains(img.id))
              .toList(growable: false);
    final payload = await SessionExportService.buildAssetBundleZip(
      messages: messages,
      includeContext: includeContext,
      includeChatImages: includeChatImages,
      canvasImages: selectedCanvas,
      config: _config,
      loadCanvasBytes: canvas.ensureImageLoaded,
      includeThoughts: includeThoughts,
      includeToolCalls: includeToolCalls,
      title: title,
    );
    final suggestedName = _resolveExportFileName(
      customName: fileName,
      fallback: SessionExportService.defaultBundleFileName(),
      extension: 'zip',
    );
    final savedPath = await saveLocalFileBytes(
      fileName: suggestedName,
      bytes: payload.zipBytes,
      allowedExtensions: const ['zip'],
      dialogTitle: dialogTitle,
    );
    return ChatAssetBundleOutcome(
      savedPath: savedPath,
      messageCount: payload.messageCount,
      chatImageCount: payload.chatImageCount,
      canvasImageCount: payload.canvasImageCount,
      byteLength: payload.zipBytes.length,
    );
  }

  ContextExportFormat _toCoreExportFormat(ChatContextExportFormat format) =>
      switch (format) {
        ChatContextExportFormat.markdown => ContextExportFormat.markdown,
        ChatContextExportFormat.json => ContextExportFormat.json,
      };

  String _resolveExportFileName({
    required String? customName,
    required String fallback,
    required String extension,
  }) {
    final trimmed = customName?.trim();
    if (trimmed == null || trimmed.isEmpty) return fallback;
    final base = p.basename(trimmed.replaceAll('\\', '/'));
    if (base.isEmpty || base == '.' || base == '..') return fallback;
    final suffix = '.$extension';
    return base.toLowerCase().endsWith(suffix) ? base : '$base$suffix';
  }
}

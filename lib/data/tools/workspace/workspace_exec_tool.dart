part of '../workspace_tools.dart';

/// 跨平台编程工作区终端工具（桌面端本机 Shell / 安卓端 PRoot 微型 Linux）
class WorkspaceExecTool extends AgentTool {
  WorkspaceExecTool({
    required this._shellExecutor,
    required this._getConfig,
    this._resolveWorkspaceRoot,
    this._onConfirmCommand,
    this._onRememberCommands,
    this._getCancellationToken,
  }) : super(
         name: 'workspace_exec',
         label: '工作区终端',
         executionMode: ToolExecutionMode.sequential,
         description:
             '在当前激活编程项目目录执行 Shell 命令（Windows 为 PowerShell，macOS/Linux 为 /bin/sh，'
             'Android 为内置 PRoot 微型 Linux 容器的 /bin/sh，当前项目挂载在 /workspace）。'
             '临时中间文件请写入 tmp/ 并在完成后清理，最终成品输出至 output/。',
         parameters: const {
           'type': 'object',
           'properties': {
             'command': {'type': 'string', 'description': '待执行的 Shell 命令'},
             'working_dir': {
               'type': 'string',
               'description': '相对于工作区根目录的子目录（默认 "."）',
             },
             'timeout_seconds': {
               'type': 'integer',
               'description': '超时秒数（默认 60，范围 5–300）',
             },
           },
           'required': ['command'],
         },
       );

  final WorkspaceShellExecutor _shellExecutor;
  final AppConfig Function() _getConfig;
  final Future<String> Function()? _resolveWorkspaceRoot;
  final OnConfirmWorkspaceCommandCallback? _onConfirmCommand;
  final OnRememberWorkspaceCommandsCallback? _onRememberCommands;
  final ManagedSubprocessCancellationToken? Function()? _getCancellationToken;

  ToolResult _cancelledToolResult(String toolCallId, String workingDir) =>
      ToolResult.error(
        toolCallId: toolCallId,
        content: '命令执行已取消 (exitCode=-1, 0ms, cwd=$workingDir)\n(无输出)',
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final command = parseOptionalStringArg(args['command'])?.trim() ?? '';
    if (command.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：command 不能为空。',
      );
    }
    final workingDir = parseOptionalStringArg(args['working_dir']) ?? '.';
    final timeoutSeconds = parseIntArg(
      args['timeout_seconds'],
      60,
    ).clamp(5, 300);

    final config = _getConfig();
    final cancellationToken = _getCancellationToken?.call();
    if (cancellationToken?.isCancelled ?? false) {
      return _cancelledToolResult(toolCallId, workingDir);
    }

    final mode = config.workspaceApprovalMode;
    final analysis = WorkspaceCommandPolicy.analyze(command);
    final needsConfirm = WorkspaceCommandPolicy.needsConfirmation(
      mode: mode,
      command: command,
      approvedCommands: config.workspaceApprovedCommands,
    );

    if (needsConfirm) {
      final onConfirm = _onConfirmCommand;
      if (onConfirm == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：当前终端命令需要用户审批确认，但未配置确认回调，已拒绝执行：$command',
        );
      }
      final canRemember =
          mode == WorkspaceApprovalMode.allowApproved &&
          !analysis.isHighRisk &&
          analysis.executables.isNotEmpty;
      final decision = await onConfirm(
        command: command,
        workingDir: workingDir,
        analysis: analysis,
        canRemember: canRemember,
      );
      if (cancellationToken?.isCancelled ?? false) {
        return _cancelledToolResult(toolCallId, workingDir);
      }
      if (decision == WorkspaceApprovalDecision.deny) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '用户拒绝执行该终端命令：$command',
        );
      }
      if (decision == WorkspaceApprovalDecision.allowAndRemember &&
          canRemember &&
          _onRememberCommands != null) {
        await _onRememberCommands(analysis.executables);
        if (cancellationToken?.isCancelled ?? false) {
          return _cancelledToolResult(toolCallId, workingDir);
        }
      }
    }

    if (cancellationToken?.isCancelled ?? false) {
      return _cancelledToolResult(toolCallId, workingDir);
    }

    try {
      final root = await resolveWorkspaceToolRoot(_resolveWorkspaceRoot);
      if (cancellationToken?.isCancelled ?? false) {
        return _cancelledToolResult(toolCallId, workingDir);
      }
      final result = await _shellExecutor.execute(
        workspaceRoot: root,
        command: command,
        workingDir: workingDir,
        timeout: Duration(seconds: timeoutSeconds),
        androidDistro: config.androidLinuxDistro,
        cancellationToken: cancellationToken,
      );

      final statusLabel = result.cancelled
          ? '已取消'
          : (result.timedOut ? '超时' : (result.exitCode == 0 ? '成功' : '结束'));
      final lines = <String>[
        '命令执行$statusLabel '
            '(exitCode=${result.exitCode}, ${result.durationMs}ms, cwd=${result.workingDir})',
      ];
      if (result.stdout.trim().isNotEmpty) {
        lines.add('--- stdout ---\n${result.stdout.trimRight()}');
      }
      if (result.stderr.trim().isNotEmpty) {
        lines.add('--- stderr ---\n${result.stderr.trimRight()}');
      }
      if (result.stdout.trim().isEmpty && result.stderr.trim().isEmpty) {
        lines.add('(无输出)');
      }

      if (result.cancelled || result.timedOut) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: lines.join('\n'),
        );
      }
      return ToolResult(toolCallId: toolCallId, content: lines.join('\n'));
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '工作区终端执行失败: $e');
    }
  }
}

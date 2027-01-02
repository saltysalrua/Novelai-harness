part of '../workspace_tools.dart';

/// 终端命令执行前的用户审批回调
typedef OnConfirmWorkspaceCommandCallback =
    Future<WorkspaceApprovalDecision> Function({
      required String command,
      required String workingDir,
      required WorkspaceCommandAnalysis analysis,
      required bool canRemember,
    });

/// 审批记住新命令时的回调（持久化追加到 AppConfig.workspaceApprovedCommands）
typedef OnRememberWorkspaceCommandsCallback = Future<void> Function(
  List<String> executables,
);

/// 统一解析工作区根目录（优先使用自定义回调，否则回退默认项目目录）。
Future<String> resolveWorkspaceToolRoot(
  Future<String> Function()? customResolver,
) async {
  if (customResolver != null) return customResolver();
  final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot();
  return dir.path;
}

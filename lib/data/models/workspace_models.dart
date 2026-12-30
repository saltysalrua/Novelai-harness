import 'package:flutter/foundation.dart' show immutable;

/// Agent 终端命令执行审批策略
enum WorkspaceApprovalMode {
  askAlways('ask_always'),
  allowApproved('allow_approved'),
  allowAll('allow_all');

  const WorkspaceApprovalMode(this.id);

  final String id;

  static WorkspaceApprovalMode fromId(String? value) => switch (value?.trim()) {
    'ask_always' => WorkspaceApprovalMode.askAlways,
    'allow_all' => WorkspaceApprovalMode.allowAll,
    _ => WorkspaceApprovalMode.allowApproved,
  };
}

/// 安卓端 PRoot 微型 Linux 发行版选项
enum AndroidLinuxDistro {
  ubuntu('ubuntu'),
  alpine('alpine');

  const AndroidLinuxDistro(this.id);

  final String id;

  static AndroidLinuxDistro fromId(String? value) => switch (value?.trim()) {
    'alpine' => AndroidLinuxDistro.alpine,
    _ => AndroidLinuxDistro.ubuntu,
  };
}

/// 命令审批弹窗返回结果
enum WorkspaceApprovalDecision { allowOnce, allowAndRemember, deny }

/// 安卓端 PRoot 微型 Linux 运行时状态快照
@immutable
class AndroidLinuxStatus {
  const AndroidLinuxStatus({
    required this.supported,
    required this.abi,
    required this.hasProotBinaries,
    required this.distro,
    required this.installed,
    required this.rootfsDir,
    required this.workspaceDir,
    required this.rootfsSizeBytes,
  });

  final bool supported;
  final String abi;
  final bool hasProotBinaries;
  final AndroidLinuxDistro distro;
  final bool installed;
  final String rootfsDir;
  final String workspaceDir;
  final int rootfsSizeBytes;

  factory AndroidLinuxStatus.unsupported(AndroidLinuxDistro distro) =>
      AndroidLinuxStatus(
        supported: false,
        abi: '',
        hasProotBinaries: false,
        distro: distro,
        installed: false,
        rootfsDir: '',
        workspaceDir: '',
        rootfsSizeBytes: 0,
      );

  factory AndroidLinuxStatus.fromMap(Map<Object?, Object?> map) {
    int readInt(Object? v) => switch (v) {
      final int i => i,
      final double d => d.round(),
      _ => 0,
    };
    return AndroidLinuxStatus(
      supported: map['supported'] == true,
      abi: map['abi'] is String ? map['abi']! as String : '',
      hasProotBinaries: map['hasProotBinaries'] == true,
      distro: AndroidLinuxDistro.fromId(
        map['distro'] is String ? map['distro']! as String : null,
      ),
      installed: map['installed'] == true,
      rootfsDir: map['rootfsDir'] is String ? map['rootfsDir']! as String : '',
      workspaceDir: map['workspaceDir'] is String
          ? map['workspaceDir']! as String
          : '',
      rootfsSizeBytes: readInt(map['rootfsSizeBytes']),
    );
  }
}

/// 工作区 Shell 命令执行结果
@immutable
class WorkspaceExecResult {
  const WorkspaceExecResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.timedOut,
    required this.durationMs,
    required this.workingDir,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
  final int durationMs;
  final String workingDir;

  bool get isSuccess => !timedOut && exitCode == 0;
}

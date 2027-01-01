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
    this.busy = false,
  });

  final bool supported;
  final String abi;
  final bool hasProotBinaries;
  final AndroidLinuxDistro distro;
  final bool installed;
  final String rootfsDir;
  final String workspaceDir;
  final int rootfsSizeBytes;
  final bool busy;

  factory AndroidLinuxStatus.unsupported(
    AndroidLinuxDistro distro, {
    bool busy = false,
  }) => AndroidLinuxStatus(
    supported: false,
    abi: '',
    hasProotBinaries: false,
    distro: distro,
    installed: false,
    rootfsDir: '',
    workspaceDir: '',
    rootfsSizeBytes: 0,
    busy: busy,
  );

  factory AndroidLinuxStatus.fromMap(
    Map<Object?, Object?> map, {
    bool? busyOverride,
  }) {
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
      busy: busyOverride ?? (map['busy'] == true),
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
    this.cancelled = false,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
  final int durationMs;
  final String workingDir;
  final bool cancelled;

  bool get isSuccess => !timedOut && !cancelled && exitCode == 0;
}

/// 编程工作区项目摘要信息（对应工作区根目录下的独立项目子目录）
@immutable
class WorkspaceProjectInfo {
  const WorkspaceProjectInfo({
    required this.name,
    required this.path,
    required this.isActive,
    required this.fileCount,
    required this.totalBytes,
    required this.tempBytes,
    required this.modifiedAt,
    this.isIncomplete = false,
  });

  final String name;
  final String path;
  final bool isActive;
  final int fileCount;
  final int totalBytes;
  final int tempBytes;
  final DateTime modifiedAt;
  final bool isIncomplete;
}

/// 项目文件浏览器单条目录/文件信息
@immutable
class WorkspaceEntryInfo {
  const WorkspaceEntryInfo({
    required this.relativePath,
    required this.name,
    required this.isDirectory,
    required this.sizeBytes,
    required this.modifiedAt,
    this.isIncomplete = false,
  });

  final String relativePath;
  final String name;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime modifiedAt;
  final bool isIncomplete;
}

/// 工作区垃圾清理结果
@immutable
class WorkspaceCleanupResult {
  const WorkspaceCleanupResult({
    required this.removedCount,
    required this.freedBytes,
  });

  final int removedCount;
  final int freedBytes;
}

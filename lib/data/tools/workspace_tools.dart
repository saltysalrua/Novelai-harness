import 'dart:io';
import 'dart:typed_data';

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/workspace/managed_subprocess_runner.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/services/workspace/workspace_file_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:novelai_harness/data/tools/canvas_view_tool.dart'
    show ModelVisionChecker;
import 'package:novelai_harness/data/tools/novelai_tools.dart';
import 'package:novelai_harness/data/tools/tool_image_helpers.dart';
import 'package:path/path.dart' as p;

/// 终端命令执行前的用户审批回调
typedef OnConfirmWorkspaceCommandCallback =
    Future<WorkspaceApprovalDecision> Function({
      required String command,
      required String workingDir,
      required WorkspaceCommandAnalysis analysis,
      required bool canRemember,
    });

/// 审批记住新命令时的回调（持久化追加到 AppConfig.workspaceApprovedCommands）
typedef OnRememberWorkspaceCommandsCallback =
    Future<void> Function(List<String> executables);

/// 通用编程工作区文件工具（list / read / write / edit / delete / search）
class WorkspaceFilesTool extends AgentTool {
  WorkspaceFilesTool({
    WorkspaceFileService? fileService,
    this._resolveWorkspaceRoot,
  }) : _fileService = fileService ?? const WorkspaceFileService(),
       super(
         name: 'workspace_files',
         label: '工作区文件',
         description:
             '读写和管理当前激活编程项目目录中的任意文件与代码（路径严格限定在当前项目内，与其他项目隔离）。'
             '约定：临时脚本和中间帧放 tmp/，最终导出产物放 output/，避免污染项目根目录。'
             'action: list | read | write | edit | delete | search。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['list', 'read', 'write', 'edit', 'delete', 'search'],
               'description': '文件操作类型',
             },
             'path': {
               'type': 'string',
               'description': '相对于工作区根目录的路径（list/search 可省略默认 "."）',
             },
             'content': {'type': 'string', 'description': 'write 时写入的文本内容'},
             'append': {
               'type': 'boolean',
               'description': 'write 时是否追加到文件末尾（默认 false）',
             },
             'old_text': {'type': 'string', 'description': 'edit 时待替换的原始精确文本'},
             'new_text': {'type': 'string', 'description': 'edit 时替换后的新文本'},
             'replace_all': {
               'type': 'boolean',
               'description': 'edit 时是否替换全部匹配项（默认 false）',
             },
             'start_line': {
               'type': 'integer',
               'description': 'read 起始行号（从 1 开始）',
             },
             'end_line': {'type': 'integer', 'description': 'read 结束行号（含）'},
             'recursive': {
               'type': 'boolean',
               'description': 'list/delete 是否递归（默认 false）',
             },
             'query': {'type': 'string', 'description': 'search 关键词或正则表达式'},
             'is_regex': {
               'type': 'boolean',
               'description': 'search 是否按正则表达式匹配（默认 false）',
             },
             'max_results': {
               'type': 'integer',
               'description': 'list/search 最大返回条数',
             },
           },
           'required': ['action'],
         },
       );

  final WorkspaceFileService _fileService;
  final Future<String> Function()? _resolveWorkspaceRoot;

  Future<String> _getRoot() async {
    final resolver = _resolveWorkspaceRoot;
    if (resolver != null) return resolver();
    final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot();
    return dir.path;
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = parseOptionalStringArg(args['action'])?.trim() ?? '';
    final path = parseOptionalStringArg(args['path']) ?? '.';
    try {
      final root = await _getRoot();
      final output = switch (action) {
        'list' => await _fileService.listEntries(
          workspaceRoot: root,
          relativePath: path,
          recursive: parseBoolArg(args['recursive'], false),
          maxEntries: parseIntArg(
            args['max_results'],
            WorkspaceFileService.defaultMaxListEntries,
          ),
        ),
        'read' => await _fileService.readTextFile(
          workspaceRoot: root,
          relativePath: path,
          startLine: _parseOptionalInt(args['start_line']),
          endLine: _parseOptionalInt(args['end_line']),
        ),
        'write' => await _fileService.writeTextFile(
          workspaceRoot: root,
          relativePath: path,
          content: parseOptionalStringArg(args['content']) ?? '',
          append: parseBoolArg(args['append'], false),
        ),
        'edit' => await _fileService.editTextFile(
          workspaceRoot: root,
          relativePath: path,
          oldText: parseOptionalStringArg(args['old_text']) ?? '',
          newText: parseOptionalStringArg(args['new_text']) ?? '',
          replaceAll: parseBoolArg(args['replace_all'], false),
        ),
        'delete' => await _fileService.deleteEntry(
          workspaceRoot: root,
          relativePath: path,
          recursive: parseBoolArg(args['recursive'], false),
        ),
        'search' => await _fileService.searchText(
          workspaceRoot: root,
          query: parseOptionalStringArg(args['query']) ?? '',
          relativePath: path,
          isRegex: parseBoolArg(args['is_regex'], false),
          maxMatches: parseIntArg(
            args['max_results'],
            WorkspaceFileService.defaultMaxSearchMatches,
          ),
        ),
        _ => throw FormatException('不支持的 action: "$action"'),
      };
      return ToolResult(toolCallId: toolCallId, content: output);
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '工作区文件操作失败: $e');
    }
  }
}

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

  Future<String> _getRoot() async {
    final resolver = _resolveWorkspaceRoot;
    if (resolver != null) return resolver();
    final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot();
    return dir.path;
  }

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
      final root = await _getRoot();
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

/// 画布 ↔ 编程工作区媒体桥接与工作区视觉检视工具
class WorkspaceMediaBridgeTool extends AgentTool {
  WorkspaceMediaBridgeTool({
    required this._repository,
    required this._configService,
    required this._getCurrentParams,
    required this._isModelMultimodal,
    this._resolveWorkspaceRoot,
    this._onExportedToCanvas,
    this._shellExecutor,
    this._getConfig,
    this._getChatMessages,
    WorkspaceMediaService? mediaService,
  }) : _mediaService = mediaService ?? const WorkspaceMediaService(),
       super(
         name: 'workspace_media_bridge',
         label: '工作区画布桥接',
         executionMode: ToolExecutionMode.sequential,
         description:
             '在 Studio 画板历史、用户聊天附件与编程工作区之间搬运媒体，并直接检视工作区内的图片、GIF 动图或 MP4 等视频分帧。'
             'import_from_canvas：将画板历史图复制到工作区指定路径供代码读取；'
             'import_from_chat：将用户在聊天输入框发送的图片/GIF/视频原文件复制到工作区指定路径供代码读取（chat_image_index=0 为最新一张）；'
             'export_to_canvas：将工作区中代码生成的 PNG/GIF/WebP/JPEG 导入画板历史并可选回传视觉预览（不支持 MP4 视频，视频请用 send_chat_image 直发聊天区）；'
             'inspect_workspace：直接查看工作区中的图片、GIF 动图或 MP4/WebM/MOV/MKV/AVI 视频（自动分帧拼图或返回单帧，可选落盘帧文件至 save_frames_dir），仅用于 Agent 自检不刷屏聊天区。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': [
                 'import_from_canvas',
                 'import_from_chat',
                 'export_to_canvas',
                 'inspect_workspace',
               ],
               'description': '媒体操作方向',
             },
             'path': {
               'type': 'string',
               'description':
                   '工作区相对路径（import_from_canvas 默认 inputs/source.png；import_from_chat 默认 inputs/chat_input_0.<ext>；export/inspect 填目标文件路径）',
             },
             'paths': {
               'type': 'array',
               'items': {'type': 'string'},
               'maxItems': 4,
               'description': 'inspect_workspace 批量查看工作区图片相对路径（最多 4 张）',
             },
             'chat_image_index': {
               'type': 'integer',
               'description':
                   'import_from_chat 时选中的用户聊天媒体附件索引（0=最新发送的一张，1=倒数第二张，默认 0）',
             },
             'image_index': {
               'type': 'integer',
               'description': 'import_from_canvas 时选中的画板历史图索引（0=最新，默认 0）',
             },
             'image_path': {
               'type': 'string',
               'description': 'import_from_canvas 时的本地图片路径（优先于 image_index）',
             },
             'title': {
               'type': 'string',
               'description': 'export_to_canvas 时记入历史记录的简短标题',
             },
             'return_preview': {
               'type': 'boolean',
               'description': 'export_to_canvas 时是否附带压缩视觉预览图供自检（默认 true）',
             },
             'full_resolution': {
               'type': 'boolean',
               'description':
                   'inspect_workspace 查看静态图时是否返回原尺寸（默认 false，压至 ≤1024px）',
             },
             'mode': {
               'type': 'string',
               'enum': ['storyboard', 'frames'],
               'description':
                   'inspect_workspace 查看 GIF/视频时的返回方式：storyboard（默认，合成带帧号时间戳的分帧拼图）或 frames（返回最多 4 张独立单帧）',
             },
             'max_frames': {
               'type': 'integer',
               'description': 'GIF/视频采样帧数（默认 6，范围 1–16；frames 模式上限 4）',
             },
             'start_sec': {
               'type': 'number',
               'description': 'GIF/视频采样起始时间（秒，可选）',
             },
             'end_sec': {'type': 'number', 'description': 'GIF/视频采样结束时间（秒，可选）'},
             'timestamps': {
               'type': 'array',
               'items': {'type': 'number'},
               'description': 'GIF/视频指定采样时间点数组（秒，可选）',
             },
             'fps': {
               'type': 'number',
               'description': '视频按固定帧率抽帧（可选，受 max_frames 上限约束）',
             },
             'save_frames_dir': {
               'type': 'string',
               'description': '可选，将提取出的单帧保存至工作区子目录（如 tmp/frames）便于后续精查或处理',
             },
           },
           'required': ['action'],
         },
       );

  final NovelAiRepository _repository;
  final ConfigService _configService;
  final NaiGenerationParams Function() _getCurrentParams;
  final ModelVisionChecker _isModelMultimodal;
  final Future<String> Function()? _resolveWorkspaceRoot;
  final OnImageGeneratedCallback? _onExportedToCanvas;
  final WorkspaceShellExecutor? _shellExecutor;
  final AppConfig Function()? _getConfig;
  final List<AgentMessage> Function()? _getChatMessages;
  final WorkspaceMediaService _mediaService;

  static const int maxExportImageBytes = 48 * 1024 * 1024;

  Future<String> _getRoot() async {
    final resolver = _resolveWorkspaceRoot;
    if (resolver != null) return resolver();
    final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot();
    return dir.path;
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = parseOptionalStringArg(args['action'])?.trim() ?? '';
    return switch (action) {
      'import_from_canvas' => _importFromCanvas(toolCallId, args),
      'import_from_chat' => _importFromChat(toolCallId, args),
      'export_to_canvas' => _exportToCanvas(toolCallId, args),
      'inspect_workspace' => _inspectWorkspace(toolCallId, args),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：不支持的 action "$action"，请使用 import_from_canvas、import_from_chat、export_to_canvas 或 inspect_workspace。',
      ),
    };
  }

  Future<ToolResult> _importFromChat(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final messages = _getChatMessages?.call() ?? const <AgentMessage>[];
      // 按倒序收集用户发送的全部媒体附件（index 0 = 最新一条用户消息里的最后一张图）
      final userMedia = <AgentMessageImage>[];
      for (var i = messages.length - 1; i >= 0; i--) {
        final msg = messages[i];
        if (msg.role != AgentRole.user || msg.images.isEmpty) continue;
        for (var j = msg.images.length - 1; j >= 0; j--) {
          userMedia.add(msg.images[j]);
        }
      }
      if (userMedia.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：当前对话中没有用户发送的图片或媒体附件可导入。',
        );
      }

      final requestedIndex = parseIntArg(args['chat_image_index'], 0);
      if (requestedIndex < 0 || requestedIndex >= userMedia.length) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：chat_image_index=$requestedIndex 越界，当前对话共有 ${userMedia.length} 个用户媒体附件（有效范围 0..${userMedia.length - 1}）。',
        );
      }

      final target = userMedia[requestedIndex];
      final root = await _getRoot();

      final sourcePath = target.sourceFilePath?.trim();
      final sourceFile = (sourcePath != null && sourcePath.isNotEmpty)
          ? File(sourcePath)
          : null;
      final hasOriginalSource = sourceFile != null && await sourceFile.exists();

      String inferredExt;
      if (hasOriginalSource) {
        final srcExt = p.extension(sourceFile.path).toLowerCase();
        inferredExt = srcExt.isNotEmpty
            ? srcExt
            : _inferChatAttachmentExt(target, null);
      } else {
        final fallbackBytes = await target.loadBytes();
        if (fallbackBytes.isEmpty) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：无法读取对话媒体附件 #$requestedIndex 的数据。',
          );
        }
        inferredExt = _inferChatAttachmentExt(target, fallbackBytes);
      }

      final rawRel = parseOptionalStringArg(args['path'])?.trim();
      final relPath = (rawRel != null && rawRel.isNotEmpty)
          ? rawRel
          : 'inputs/chat_input_$requestedIndex$inferredExt';
      final destPath = WorkspacePathGuard.resolveContainedPath(
        workspaceRoot: root,
        relativePath: relPath,
      );
      final destFile = File(destPath);
      await destFile.parent.create(recursive: true);

      int sizeBytes;
      String dimNote = '';
      if (hasOriginalSource) {
        await sourceFile.copy(destPath);
        sizeBytes = await destFile.length();
        if (!WorkspaceMediaService.isVideoPath(destPath)) {
          final bytes = await destFile.readAsBytes();
          final dims = await AnlasCalculator.decodeImageDimensions(bytes);
          if (dims != null) {
            dimNote = '${dims.width}x${dims.height}, ';
          }
        }
      } else {
        final bytes = await target.loadBytes();
        await destFile.writeAsBytes(bytes, flush: true);
        sizeBytes = bytes.lengthInBytes;
        final dims = await AnlasCalculator.decodeImageDimensions(bytes);
        if (dims != null) {
          dimNote = '${dims.width}x${dims.height}, ';
        }
      }

      final displayRel = WorkspacePathGuard.toRelativeDisplayPath(
        root,
        destPath,
      );
      final sourceTag = hasOriginalSource ? '原始文件' : '对话附件';
      return ToolResult(
        toolCallId: toolCallId,
        content:
            '已将对话$sourceTag (#$requestedIndex${target.fileName != null ? ' ${target.fileName}' : ''}) '
            '导入至工作区：$displayRel ($dimNote${(sizeBytes / 1024).toStringAsFixed(1)} KB)\n'
            '提示：Android Linux 容器内对应路径为 /workspace/$displayRel。',
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '导入对话媒体失败: $e');
    }
  }

  static String _inferChatAttachmentExt(
    AgentMessageImage target,
    Uint8List? bytes,
  ) {
    final name = target.fileName?.trim() ?? '';
    if (name.isNotEmpty) {
      final ext = p.extension(name).toLowerCase();
      if (ext.isNotEmpty && ext.length <= 6) {
        return ext;
      }
    }
    if (bytes != null && bytes.isNotEmpty) {
      final detected = detectSupportedImageMimeType(bytes, allowBmp: true);
      if (detected != null) {
        return '.${imageExtensionFromMimeType(detected)}';
      }
    }
    return '.${imageExtensionFromMimeType(target.mimeType)}';
  }

  Future<ToolResult> _importFromCanvas(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      final resolved = await resolveToolTargetImage(
        toolCallId: toolCallId,
        args: args,
        allowedRoots: [config.saveDirectory],
        history: _repository.history,
        missingTargetMessage: '错误：画板当前没有可导入的图片，请先生成或导入图片。',
        failOnMissingPath: true,
      );
      if (resolved.error != null) return resolved.error!;
      final target = resolved.image!;
      final bytes = await _repository.loadHistoryImageBytes(target);
      if (bytes == null || bytes.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：无法读取目标图片的原图字节。',
        );
      }

      final root = await _getRoot();
      final defaultExt = _sniffExt(bytes);
      final rawRel = parseOptionalStringArg(args['path'])?.trim();
      final relPath = (rawRel != null && rawRel.isNotEmpty)
          ? rawRel
          : 'inputs/source$defaultExt';
      final destPath = WorkspacePathGuard.resolveContainedPath(
        workspaceRoot: root,
        relativePath: relPath,
      );
      final file = File(destPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);

      final dims = await AnlasCalculator.decodeImageDimensions(bytes);
      final displayRel = WorkspacePathGuard.toRelativeDisplayPath(
        root,
        destPath,
      );
      return ToolResult(
        toolCallId: toolCallId,
        content:
            '已导入画板图片至工作区：$displayRel '
            '(${dims?.width ?? target.params.width}x${dims?.height ?? target.params.height}, '
            '${(bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB)\n'
            '提示：Android Linux 容器内对应路径为 /workspace/$displayRel。',
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '导入画板图片失败: $e');
    }
  }

  Future<ToolResult> _exportToCanvas(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final rawRel = parseOptionalStringArg(args['path'])?.trim() ?? '';
    if (rawRel.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：export_to_canvas 必须指定工作区内的产物图片路径（path）。',
      );
    }
    try {
      final root = await _getRoot();
      final srcPath = WorkspacePathGuard.resolveContainedPath(
        workspaceRoot: root,
        relativePath: rawRel,
      );
      final file = File(srcPath);
      if (!await file.exists()) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：工作区文件不存在：$rawRel',
        );
      }
      final stat = await file.stat();
      if (stat.size <= 0) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：目标文件为空：$rawRel',
        );
      }
      if (stat.size > maxExportImageBytes) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：产物图片过大（超过 48 MB），请先压缩后再导入画板。',
        );
      }

      if (WorkspaceMediaService.isVideoPath(srcPath)) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：画板仅支持静态图片与 GIF 动图，不支持直接挂载视频文件（$rawRel）。'
              '如需将视频发送给用户播放与下载，请直接调用 send_chat_image(path: "$rawRel")。',
        );
      }

      final bytes = await file.readAsBytes();
      final mime = detectSupportedImageMimeType(bytes, strict: true);
      final isSupportedImage =
          mime == 'image/png' ||
          mime == 'image/gif' ||
          mime == 'image/jpeg' ||
          mime == 'image/webp';
      if (!isSupportedImage) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：文件 "$rawRel" 不是受支持的图片/动图格式（仅支持 PNG / GIF / JPEG / WebP）。'
              '若为 MP4 等视频文件，请调用 send_chat_image(path: "$rawRel") 直接发送至聊天区。',
        );
      }

      final dims = await AnlasCalculator.decodeImageDimensions(bytes);
      final width = dims?.width ?? _getCurrentParams().width;
      final height = dims?.height ?? _getCurrentParams().height;

      final config = await _configService.loadConfig();
      final title = parseOptionalStringArg(args['title']);
      final persisted = await _repository.recordWorkspaceMediaOutput(
        bytes: bytes,
        width: width,
        height: height,
        baseParams: _getCurrentParams(),
        persistence: config.imagePersistenceOptions,
        title: title ?? rawRel,
        outputModel: mime == 'image/gif' ? 'workspace-gif' : 'workspace-output',
      );
      _onExportedToCanvas?.call(persisted);

      final returnPreview = parseBoolArg(args['return_preview'], true);
      String? previewBase64;
      String? previewMime;
      if (returnPreview && _isModelMultimodal()) {
        final compressed = await compressVisionImage(bytes);
        previewBase64 = await base64EncodeIsolated(compressed.bytes);
        previewMime = compressed.mimeType;
      }

      final lines = <String>[
        '已将工作区产物导入画板：$rawRel ($mime, ${width}x$height, '
            '${(bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB)',
        if (persisted.localFilePath != null &&
            persisted.localFilePath!.isNotEmpty)
          '保存路径: ${persisted.localFilePath}',
        if (previewBase64 != null) '已附带视觉预览图供你检查最终效果。',
      ];
      return ToolResult(
        toolCallId: toolCallId,
        content: lines.join('\n'),
        imageBase64: previewBase64,
        imageMimeType: previewMime ?? 'image/png',
        displayInChat: false,
      );
    } catch (e) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '导出工作区产物到画板失败: $e',
      );
    }
  }

  Future<ToolResult> _inspectWorkspace(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    if (!_isModelMultimodal()) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '当前对话模型不支持图像输入，无法直接查看工作区媒体。如需将图片/GIF/视频分帧直接发给用户查看，可调用 send_chat_image。',
      );
    }

    final relPaths = <String>[];
    final singlePath = parseOptionalStringArg(args['path'])?.trim();
    if (singlePath != null && singlePath.isNotEmpty) {
      relPaths.add(singlePath);
    }
    final rawPaths = args['paths'];
    if (rawPaths is List<Object?>) {
      for (final item in rawPaths) {
        if (item is String && item.trim().isNotEmpty) {
          relPaths.add(item.trim());
        }
      }
    }
    if (relPaths.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：inspect_workspace 必须指定 path 或 paths。',
      );
    }
    if (relPaths.length > 4) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：inspect_workspace 单次最多查看 4 个媒体路径。',
      );
    }

    final mode =
        parseOptionalStringArg(args['mode'])?.trim().toLowerCase() ??
        'storyboard';
    final fullResolution = parseBoolArg(args['full_resolution'], false);
    final maxFrames = parseIntArg(args['max_frames'], 6).clamp(1, 16);
    final startSec = _parseOptionalDouble(args['start_sec']);
    final endSec = _parseOptionalDouble(args['end_sec']);
    final fps = _parseOptionalDouble(args['fps']);
    final timestamps = _parseDoubleList(args['timestamps']);
    final saveFramesDir = parseOptionalStringArg(args['save_frames_dir']);

    try {
      final root = await _getRoot();
      final androidDistro =
          _getConfig?.call().androidLinuxDistro ?? AndroidLinuxDistro.ubuntu;
      final outImages = <AgentMessageImage>[];
      final lines = <String>[];

      for (final rel in relPaths) {
        final fullPath = WorkspacePathGuard.resolveContainedPath(
          workspaceRoot: root,
          relativePath: rel,
        );
        final displayRel = WorkspacePathGuard.toRelativeDisplayPath(
          root,
          fullPath,
        );
        final inspected = await _mediaService.inspectMediaFile(
          filePath: fullPath,
          workspaceRoot: root,
          saveFramesDir: saveFramesDir,
          maxFrames: mode == 'frames' ? maxFrames.clamp(1, 4) : maxFrames,
          startSec: startSec,
          endSec: endSec,
          timestamps: timestamps,
          fps: fps,
          fullResolution: fullResolution,
          shellExecutor: _shellExecutor,
          androidDistro: androidDistro,
        );

        final sizeKb = (inspected.fileSizeBytes / 1024).toStringAsFixed(1);
        final dimText = inspected.width > 0 && inspected.height > 0
            ? '${inspected.width}x${inspected.height}'
            : '未知尺寸';

        switch (inspected.kind) {
          case WorkspaceMediaKind.image:
            final payload = inspected.staticImage;
            if (payload != null && payload.bytes.isNotEmpty) {
              outImages.add(
                await AgentMessageImage.fromBytesAsync(
                  bytes: payload.bytes,
                  mimeType: payload.mimeType,
                  fileName: p.basename(fullPath),
                  mediaKind: 'image',
                ),
              );
            }
            lines.add(
              '工作区图片 $displayRel ($dimText, ${inspected.mimeType}, $sizeKb KB, '
              '${fullResolution ? '原尺寸' : '≤1024px'})',
            );
          case WorkspaceMediaKind.gif:
          case WorkspaceMediaKind.video:
            final kindLabel = inspected.kind == WorkspaceMediaKind.video
                ? '工作区视频'
                : '工作区动图';
            final durText = inspected.durationSec > 0
                ? '${inspected.durationSec.toStringAsFixed(2)}s'
                : '未知时长';
            final fpsText = inspected.fps > 0
                ? ', ${inspected.fps.toStringAsFixed(1)} fps'
                : '';
            final codecText = inspected.codec.isNotEmpty
                ? ', ${inspected.codec}'
                : '';
            final frameLabels = inspected.frames.map((f) => f.label).join(', ');
            lines.add(
              '$kindLabel $displayRel ($dimText, $durText$fpsText$codecText, $sizeKb KB) | '
              '采样 ${inspected.frames.length} 帧: [$frameLabels]',
            );
            if (mode == 'frames') {
              for (final frame in inspected.frames.take(4)) {
                if (outImages.length >= 4) break;
                outImages.add(
                  await AgentMessageImage.fromBytesAsync(
                    bytes: frame.bytes,
                    mimeType: frame.mimeType,
                    fileName: p.basename(fullPath),
                    caption: frame.label,
                    mediaKind: inspected.kind == WorkspaceMediaKind.video
                        ? 'video_storyboard'
                        : 'gif',
                  ),
                );
              }
            } else if (inspected.storyboard != null) {
              outImages.add(
                await AgentMessageImage.fromBytesAsync(
                  bytes: inspected.storyboard!.bytes,
                  mimeType: inspected.storyboard!.mimeType,
                  fileName: p.basename(fullPath),
                  caption: '$displayRel ($dimText, $durText)',
                  mediaKind: inspected.kind == WorkspaceMediaKind.video
                      ? 'video_storyboard'
                      : 'gif',
                ),
              );
            }
            if (inspected.savedFramePaths.isNotEmpty) {
              lines.add(
                '• 已保存单帧至工作区 (${inspected.savedFramePaths.length} 个): '
                '${inspected.savedFramePaths.join(', ')}',
              );
            }
        }
      }

      if (outImages.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未能读取到可查看的图像数据。',
        );
      }

      return ToolResult(
        toolCallId: toolCallId,
        content: lines.join('\n'),
        images: outImages,
        displayInChat: false,
        sendImageToLlm: true,
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '查看工作区媒体失败: $e');
    }
  }

  static String _sniffExt(Uint8List bytes) {
    final mime = sniffImageMimeType(bytes);
    return switch (mime) {
      'image/gif' => '.gif',
      'image/jpeg' => '.jpg',
      'image/webp' => '.webp',
      _ => '.png',
    };
  }
}

int? _parseOptionalInt(Object? raw) => switch (raw) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v.trim()),
  _ => null,
};

double? _parseOptionalDouble(Object? raw) => switch (raw) {
  final double d when d.isFinite => d,
  final int i => i.toDouble(),
  final String s => double.tryParse(s.trim()),
  _ => null,
};

List<double>? _parseDoubleList(Object? raw) {
  if (raw is! List<Object?> || raw.isEmpty) return null;
  final result = <double>[];
  for (final item in raw) {
    final v = _parseOptionalDouble(item);
    if (v != null && v.isFinite && v >= 0) {
      result.add(v);
    }
  }
  return result.isEmpty ? null : result;
}

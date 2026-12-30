import 'dart:io';
import 'dart:typed_data';

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/services/workspace/workspace_file_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:novelai_harness/data/tools/canvas_view_tool.dart'
    show ModelVisionChecker;
import 'package:novelai_harness/data/tools/novelai_tools.dart';
import 'package:novelai_harness/data/tools/tool_image_helpers.dart';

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
    final mode = config.workspaceApprovalMode;
    final analysis = WorkspaceCommandPolicy.analyze(command);
    final needsConfirm = WorkspaceCommandPolicy.needsConfirmation(
      mode: mode,
      command: command,
      approvedCommands: config.workspaceApprovedCommands,
    );

    if (needsConfirm && _onConfirmCommand != null) {
      final canRemember =
          mode == WorkspaceApprovalMode.allowApproved &&
          !analysis.isHighRisk &&
          analysis.executables.isNotEmpty;
      final decision = await _onConfirmCommand(
        command: command,
        workingDir: workingDir,
        analysis: analysis,
        canRemember: canRemember,
      );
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
      }
    }

    try {
      final root = await _getRoot();
      final result = await _shellExecutor.execute(
        workspaceRoot: root,
        command: command,
        workingDir: workingDir,
        timeout: Duration(seconds: timeoutSeconds),
        androidDistro: config.androidLinuxDistro,
      );

      final lines = <String>[
        '命令执行${result.timedOut ? '超时' : (result.exitCode == 0 ? '成功' : '结束')} '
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

      if (result.timedOut) {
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

/// 画布 ↔ 编程工作区媒体桥接工具（纯文件搬运，不做预设图像处理）
class WorkspaceMediaBridgeTool extends AgentTool {
  WorkspaceMediaBridgeTool({
    required this._repository,
    required this._configService,
    required this._getCurrentParams,
    required this._isModelMultimodal,
    this._resolveWorkspaceRoot,
    this._onExportedToCanvas,
  }) : super(
         name: 'workspace_media_bridge',
         label: '工作区画布桥接',
         executionMode: ToolExecutionMode.sequential,
         description:
             '在 Studio 画板历史与编程工作区之间搬运图片/动图文件。'
             'import_from_canvas：将画板历史图复制到工作区指定路径供代码读取；'
             'export_to_canvas：将工作区中代码生成的 PNG/GIF/WebP/JPEG 导入画板历史并可选回传视觉预览。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['import_from_canvas', 'export_to_canvas'],
               'description': '桥接方向',
             },
             'path': {
               'type': 'string',
               'description':
                   '工作区相对路径（import 默认 inputs/source.png；export 必填产物文件路径）',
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
      'export_to_canvas' => _exportToCanvas(toolCallId, args),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：不支持的 action "$action"，请使用 import_from_canvas 或 export_to_canvas。',
      ),
    };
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

      final bytes = await file.readAsBytes();
      final mime = sniffImageMimeType(bytes);
      final isSupportedImage =
          mime == 'image/png' ||
          mime == 'image/gif' ||
          mime == 'image/jpeg' ||
          mime == 'image/webp';
      if (!isSupportedImage) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：文件 "$rawRel" 不是受支持的图片/动图格式（仅支持 PNG / GIF / JPEG / WebP）。',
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
      );
    } catch (e) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '导出工作区产物到画板失败: $e',
      );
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

import 'package:novelai_harness/data/models/workspace_models.dart';

/// 单条命令的静态策略分析结果
class WorkspaceCommandAnalysis {
  const WorkspaceCommandAnalysis({
    required this.executables,
    required this.isHighRisk,
    this.highRiskReason,
  });

  /// 解析出的去重有序基础可执行命令名（如 `['python3']` 或 `['ffmpeg', 'python3']`）
  final List<String> executables;

  /// 是否命中高危特征（命中后在 `allowApproved` 模式下永不自动放行，必须人工确认）
  final bool isHighRisk;
  final String? highRiskReason;

  String get signature => executables.join(' + ');
}

/// 工作区终端命令解析与三档审批策略判定器（纯 Dart，零副作用）：
/// - `askAlways`：每次都弹窗询问
/// - `allowApproved`：仅当命令不含高危特征且其中全部基础命令均在已记住列表中时自动放行
/// - `allowAll`：始终允许
abstract final class WorkspaceCommandPolicy {
  static const Set<String> _highRiskExecutables = {
    'rm',
    'rmdir',
    'del',
    'erase',
    'rd',
    'remove-item',
    'format',
    'diskpart',
    'mkfs',
    'dd',
    'shutdown',
    'reboot',
    'poweroff',
    'halt',
    'sudo',
    'su',
    'chmod',
    'chown',
    'reg',
    'bcdedit',
    'sc',
    'net',
    'taskkill',
    'stop-process',
    'killall',
    'pkill',
  };

  static final RegExp _envAssignmentPattern = RegExp(
    r'^[A-Za-z_][A-Za-z0-9_]*=',
  );

  static final RegExp _encodedPowerShellPattern = RegExp(
    r'(?:^|\s)-(?:enc|encodedcommand)\b',
    caseSensitive: false,
  );

  static final RegExp _pipeToShellPattern = RegExp(
    r'\|\s*(?:sh|bash|zsh|ash|dash|pwsh|powershell|cmd|python3?|node)\b',
    caseSensitive: false,
  );

  static final RegExp _commandSubstitutionPattern = RegExp(r'\$\(|`');

  /// 解析命令中的基础可执行程序列表与高危特征
  static WorkspaceCommandAnalysis analyze(String command) {
    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      return const WorkspaceCommandAnalysis(
        executables: [],
        isHighRisk: true,
        highRiskReason: '空命令',
      );
    }

    final segments = _splitCommandSegments(trimmed);
    final executables = <String>{};
    String? highRiskReason;

    if (_encodedPowerShellPattern.hasMatch(trimmed)) {
      highRiskReason = '包含编码命令参数 (-EncodedCommand)';
    } else if (_pipeToShellPattern.hasMatch(trimmed)) {
      highRiskReason = '包含管道直接送入解释器执行';
    } else if (_commandSubstitutionPattern.hasMatch(trimmed)) {
      highRiskReason = '包含命令替换子表达式';
    }

    for (final segment in segments) {
      final tokens = _tokenizeSegment(segment);
      if (tokens.isEmpty) continue;

      var idx = 0;
      while (idx < tokens.length &&
          _envAssignmentPattern.hasMatch(tokens[idx])) {
        idx++;
      }
      // 跳过 env / command / time / nohup 等常见包装前缀
      while (idx < tokens.length) {
        final normalized = _normalizeExecutable(tokens[idx]);
        if (normalized == 'env' ||
            normalized == 'command' ||
            normalized == 'time' ||
            normalized == 'nohup') {
          idx++;
          while (idx < tokens.length &&
              (tokens[idx].startsWith('-') ||
                  _envAssignmentPattern.hasMatch(tokens[idx]))) {
            idx++;
          }
          continue;
        }
        break;
      }

      if (idx >= tokens.length) continue;
      final exe = _normalizeExecutable(tokens[idx]);
      if (exe.isEmpty) continue;
      executables.add(exe);

      if (highRiskReason == null && _highRiskExecutables.contains(exe)) {
        highRiskReason = '包含高风险命令 "$exe"';
      }
    }

    final sorted = executables.toList()..sort();
    if (sorted.isEmpty && highRiskReason == null) {
      highRiskReason = '无法识别基础命令';
    }

    return WorkspaceCommandAnalysis(
      executables: sorted,
      isHighRisk: highRiskReason != null,
      highRiskReason: highRiskReason,
    );
  }

  /// 判断当前命令是否需要弹窗向用户确认
  static bool needsConfirmation({
    required WorkspaceApprovalMode mode,
    required String command,
    required Iterable<String> approvedCommands,
  }) {
    if (mode == WorkspaceApprovalMode.allowAll) return false;
    if (mode == WorkspaceApprovalMode.askAlways) return true;

    final analysis = analyze(command);
    if (analysis.isHighRisk || analysis.executables.isEmpty) {
      return true;
    }
    final approvedSet = {
      for (final item in approvedCommands) item.trim().toLowerCase(),
    };
    return !analysis.executables.every(approvedSet.contains);
  }

  /// 将新批准的基础命令并入已记住集合（去重、规范化、保留稳定排序）
  static List<String> mergeApprovedCommands(
    Iterable<String> existing,
    Iterable<String> newlyApproved,
  ) {
    final merged = <String>{
      for (final item in existing)
        if (item.trim().isNotEmpty) item.trim().toLowerCase(),
      for (final item in newlyApproved)
        if (item.trim().isNotEmpty &&
            !_highRiskExecutables.contains(item.trim().toLowerCase()))
          item.trim().toLowerCase(),
    };
    final sorted = merged.toList()..sort();
    return sorted;
  }

  static String _normalizeExecutable(String token) {
    var s = token.trim();
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      if (s.length >= 2) s = s.substring(1, s.length - 1);
    }
    final lastSlash = s.lastIndexOf('/');
    final lastBackslash = s.lastIndexOf('\\');
    final sep = lastSlash > lastBackslash ? lastSlash : lastBackslash;
    if (sep >= 0 && sep < s.length - 1) {
      s = s.substring(sep + 1);
    }
    s = s.toLowerCase();
    if (s.endsWith('.exe') || s.endsWith('.cmd') || s.endsWith('.bat')) {
      s = s.substring(0, s.length - 4);
    }
    return s;
  }

  static List<String> _splitCommandSegments(String command) {
    final segments = <String>[];
    final current = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    var escaped = false;

    for (var i = 0; i < command.length; i++) {
      final ch = command[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == '\\' && !inSingle) {
        escaped = true;
        current.write(ch);
        continue;
      }
      if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
        current.write(ch);
        continue;
      }
      if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
        current.write(ch);
        continue;
      }
      if (!inSingle && !inDouble) {
        final isSep =
            ch == ';' ||
            ch == '\n' ||
            ch == '|' ||
            (ch == '&' && i + 1 < command.length && command[i + 1] == '&');
        if (isSep) {
          final seg = current.toString().trim();
          if (seg.isNotEmpty) segments.add(seg);
          current.clear();
          if ((ch == '&' || ch == '|') &&
              i + 1 < command.length &&
              command[i + 1] == ch) {
            i++;
          }
          continue;
        }
      }
      current.write(ch);
    }
    final last = current.toString().trim();
    if (last.isNotEmpty) segments.add(last);
    return segments;
  }

  static List<String> _tokenizeSegment(String segment) {
    final tokens = <String>[];
    final current = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    var escaped = false;

    for (var i = 0; i < segment.length; i++) {
      final ch = segment[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == '\\' && !inSingle) {
        escaped = true;
        continue;
      }
      if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
        continue;
      }
      if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
        continue;
      }
      if (!inSingle && !inDouble && (ch == ' ' || ch == '\t' || ch == '\r')) {
        if (current.isNotEmpty) {
          tokens.add(current.toString());
          current.clear();
        }
        continue;
      }
      current.write(ch);
    }
    if (current.isNotEmpty) {
      tokens.add(current.toString());
    }
    return tokens;
  }
}

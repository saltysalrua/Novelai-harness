import 'dart:io';

import 'package:novelai_harness/data/models/workspace_models.dart';

/// 终端 Shell 语法方言（用于按目标平台准确解析引号、转义与高危结构）
enum WorkspaceShellDialect {
  posix,
  powershell;

  static WorkspaceShellDialect get platformDefault =>
      Platform.isWindows ? powershell : posix;
}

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
    // 破坏性文件系统与系统管理命令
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
    'spps',
    'kill',
    'killall',
    'pkill',
    'ri',
    // 动态执行内建与子 Shell 启动器
    'eval',
    'exec',
    'source',
    '.',
    'xargs',
    'sh',
    'bash',
    'zsh',
    'dash',
    'ash',
    'cmd',
    'powershell',
    'pwsh',
    'iex',
    'invoke-expression',
    'invoke-command',
    'icm',
    'start-process',
    'saps',
    'start',
    // 未解包的命令启动器与提权/隔离包装器
    'watch',
    'strace',
    'flock',
    'chroot',
    'proot',
    'doas',
    'pkexec',
    'runuser',
    'unshare',
    'nsenter',
  };

  static const Set<String> _posixControlFlowKeywords = {
    'if',
    'then',
    'elif',
    'else',
    'fi',
    'for',
    'while',
    'until',
    'do',
    'done',
    'case',
    'in',
    'esac',
    'select',
    'coproc',
    'function',
  };

  static const Set<String> _leadingPrefixKeywords = {
    'if',
    'then',
    'elif',
    'else',
    'while',
    'until',
    'do',
    '!',
    'builtin',
  };

  static const Set<String> _wrapperExecutables = {
    'env',
    'command',
    'time',
    'nohup',
    'timeout',
    'nice',
    'ionice',
    'setsid',
    'stdbuf',
    'busybox',
  };

  static bool _isAllowedForApproval(String normalized) =>
      normalized.isNotEmpty &&
      !_highRiskExecutables.contains(normalized) &&
      !_posixControlFlowKeywords.contains(normalized) &&
      !_leadingPrefixKeywords.contains(normalized) &&
      !_wrapperExecutables.contains(normalized);

  static const Set<String> _highRiskEnvVars = {
    'LD_PRELOAD',
    'LD_LIBRARY_PATH',
    'LD_AUDIT',
    'DYLD_INSERT_LIBRARIES',
    'DYLD_LIBRARY_PATH',
    'DYLD_FRAMEWORK_PATH',
    'PATH',
    'BASH_ENV',
    'ENV',
    'IFS',
    'CDPATH',
    'FPATH',
    'PERL5OPT',
    'PYTHONSTARTUP',
    'PYTHONPATH',
    'NODE_OPTIONS',
    'RUBYOPT',
    'JAVA_TOOL_OPTIONS',
    'PROMPT_COMMAND',
    'SHELLOPTS',
    'BASHOPTS',
    'ZDOTDIR',
  };

  static final RegExp _envAssignmentPattern = RegExp(
    r'^[A-Za-z_][A-Za-z0-9_]*=',
  );

  static final RegExp _encodedPowerShellPattern = RegExp(
    r'(?:^|\s)-(?:enc|encodedcommand)\b',
    caseSensitive: false,
  );

  static final RegExp _shortEncodedPowerShellPattern = RegExp(
    r'(?:^|\s)-(?:e|ec|en|enc|encodedcommand)\b',
    caseSensitive: false,
  );

  static final RegExp _pipeToShellPattern = RegExp(
    r'\|\s*(?:sh|bash|zsh|ash|dash|pwsh|powershell|cmd|python3?|node)\b',
    caseSensitive: false,
  );

  static final RegExp _standaloneRedirectPattern = RegExp(
    r'^(?:\d*>>?|\d*<<?<?|&>>?|>&|<&)$',
  );

  static final RegExp _attachedRedirectPattern = RegExp(
    r'^(?:\d*>>?|\d*<<?<?|&>>?)(?:&\d+|&-|\S+)$',
  );

  /// 解析命令中的基础可执行程序列表与高危特征
  static WorkspaceCommandAnalysis analyze(
    String command, {
    WorkspaceShellDialect? dialect,
  }) {
    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      return const WorkspaceCommandAnalysis(
        executables: [],
        isHighRisk: true,
        highRiskReason: '空命令',
      );
    }

    final resolvedDialect = dialect ?? WorkspaceShellDialect.platformDefault;
    final normalizedCommand = resolvedDialect == WorkspaceShellDialect.posix
        ? _stripPosixLineContinuations(trimmed)
        : trimmed;
    final split = _splitCommandSegments(normalizedCommand, resolvedDialect);
    final executables = <String>{};
    String? highRiskReason;

    if (split.hasUnclosedQuote) {
      highRiskReason = '包含未闭合的引号';
    } else if (split.hasHighRiskSyntax) {
      highRiskReason = split.highRiskSyntaxReason;
    } else if (_encodedPowerShellPattern.hasMatch(normalizedCommand) ||
        (resolvedDialect == WorkspaceShellDialect.powershell &&
            _shortEncodedPowerShellPattern.hasMatch(normalizedCommand))) {
      highRiskReason = '包含编码命令参数 (-EncodedCommand)';
    } else if (_pipeToShellPattern.hasMatch(normalizedCommand)) {
      highRiskReason = '包含管道直接送入解释器执行';
    }

    for (final segment in split.segments) {
      if (highRiskReason == null &&
          _hasUnquotedOutputRedirection(segment, resolvedDialect)) {
        highRiskReason = '包含文件输出重定向';
      }
      final tokenized = _tokenizeSegment(segment, resolvedDialect);
      if (tokenized.hasUnclosedQuote && highRiskReason == null) {
        highRiskReason = '包含未闭合的引号';
      }
      final tokens = tokenized.tokens;
      if (tokens.isEmpty) continue;

      final extracted = _extractExecutableFromTokens(tokens);
      if (extracted.highRiskReason != null && highRiskReason == null) {
        highRiskReason = extracted.highRiskReason;
      }
      final exe = extracted.executable;
      if (exe == null || exe.isEmpty) continue;
      executables.add(exe);

      if (highRiskReason == null &&
          (exe == 'powershell' || exe == 'pwsh') &&
          _shortEncodedPowerShellPattern.hasMatch(segment)) {
        highRiskReason = '包含编码命令参数 (-EncodedCommand)';
      }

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
    WorkspaceShellDialect? dialect,
  }) {
    if (mode == WorkspaceApprovalMode.allowAll) return false;
    if (mode == WorkspaceApprovalMode.askAlways) return true;

    final analysis = analyze(command, dialect: dialect);
    if (analysis.isHighRisk || analysis.executables.isEmpty) {
      return true;
    }
    final approvedSet = {
      for (final item in approvedCommands)
        if (_isAllowedForApproval(item.trim().toLowerCase()))
          item.trim().toLowerCase(),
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
        if (_isAllowedForApproval(item.trim().toLowerCase()))
          item.trim().toLowerCase(),
      for (final item in newlyApproved)
        if (_isAllowedForApproval(item.trim().toLowerCase()))
          item.trim().toLowerCase(),
    };
    final sorted = merged.toList()..sort();
    return sorted;
  }

  static String? _checkHighRiskEnvAssignment(String token) {
    final eqIdx = token.indexOf('=');
    if (eqIdx <= 0) return null;
    final varName = token.substring(0, eqIdx).toUpperCase();
    if (_highRiskEnvVars.contains(varName)) {
      return '包含高风险环境变量覆写 ($varName)';
    }
    return null;
  }

  static ({String? executable, String? highRiskReason})
  _extractExecutableFromTokens(List<String> tokens) {
    var idx = 0;
    String? highRiskReason;

    void skipLeadingEnvAndRedirects() {
      while (idx < tokens.length) {
        final token = tokens[idx];
        if (_envAssignmentPattern.hasMatch(token)) {
          highRiskReason ??= _checkHighRiskEnvAssignment(token);
          idx++;
          continue;
        }
        if (_standaloneRedirectPattern.hasMatch(token)) {
          // 跳过重定向符及其目标文件名
          idx += (idx + 1 < tokens.length) ? 2 : 1;
          continue;
        }
        if (_attachedRedirectPattern.hasMatch(token)) {
          idx++;
          continue;
        }
        break;
      }
    }

    skipLeadingEnvAndRedirects();

    // 解包 POSIX Shell 控制流关键字与常见包装命令（env/command/time/nohup/timeout/nice/ionice/setsid/stdbuf/busybox）
    while (idx < tokens.length) {
      final normalized = _normalizeExecutable(tokens[idx]);

      if (_posixControlFlowKeywords.contains(normalized)) {
        highRiskReason ??= '包含 Shell 控制流关键字 "$normalized"';
        if (_leadingPrefixKeywords.contains(normalized)) {
          idx++;
          skipLeadingEnvAndRedirects();
          continue;
        }
        return (executable: null, highRiskReason: highRiskReason);
      }

      if (normalized == '!') {
        idx++;
        skipLeadingEnvAndRedirects();
        continue;
      }

      if (normalized == 'builtin') {
        idx++;
        if (idx < tokens.length && tokens[idx] == '--') {
          idx++;
        }
        skipLeadingEnvAndRedirects();
        continue;
      }

      if (normalized == 'env') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (_envAssignmentPattern.hasMatch(tok)) {
            highRiskReason ??= _checkHighRiskEnvAssignment(tok);
            idx++;
            continue;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-i' ||
              tok == '-0' ||
              tok == '--ignore-environment' ||
              tok == '--null') {
            idx++;
            continue;
          }
          if (tok == '-C' || tok == '--chdir') {
            highRiskReason ??= '包含目录切换参数 (env $tok)';
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--chdir=')) {
            highRiskReason ??= '包含目录切换参数 (env --chdir)';
            idx++;
            continue;
          }
          if (tok == '-u' || tok == '--unset' || tok == '-P' || tok == '-a') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--unset=')) {
            idx++;
            continue;
          }
          // env -S / --split-string 或无法识别的包装参数一律按高危处理
          highRiskReason ??= '包含未受支持的包装命令参数 (env $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (env)';
        }
        continue;
      }

      if (normalized == 'command') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-p' || tok == '-v' || tok == '-V') {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (command $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (command)';
        }
        continue;
      }

      if (normalized == 'time') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-p' || tok == '-v' || tok == '-a' || tok == '--verbose') {
            idx++;
            continue;
          }
          if (tok == '-o' ||
              tok == '-f' ||
              tok == '--output' ||
              tok == '--format') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--output=') || tok.startsWith('--format=')) {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (time $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (time)';
        }
        continue;
      }

      if (normalized == 'nohup') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          highRiskReason ??= '包含未受支持的包装命令参数 (nohup $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (nohup)';
        }
        continue;
      }

      if (normalized == 'timeout') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '--preserve-status' ||
              tok == '--foreground' ||
              tok == '-v' ||
              tok == '--verbose') {
            idx++;
            continue;
          }
          if (tok == '-k' ||
              tok == '--kill-after' ||
              tok == '-s' ||
              tok == '--signal') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--kill-after=') || tok.startsWith('--signal=')) {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (timeout $tok)';
          idx++;
        }
        // timeout 必须跟一个时长参数，随后才是目标命令
        if (idx < tokens.length) {
          idx++;
        } else {
          highRiskReason ??= '包装命令缺少持续时间与目标程序 (timeout)';
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (timeout)';
        }
        continue;
      }

      if (normalized == 'nice') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-n' || tok == '--adjustment') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--adjustment=') ||
              RegExp(r'^-n-?\d+$').hasMatch(tok) ||
              RegExp(r'^-\d+$').hasMatch(tok)) {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (nice $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (nice)';
        }
        continue;
      }

      if (normalized == 'ionice') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-t' || tok == '--ignore') {
            idx++;
            continue;
          }
          if (tok == '-c' ||
              tok == '--class' ||
              tok == '-n' ||
              tok == '--classdata') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--class=') ||
              tok.startsWith('--classdata=') ||
              RegExp(r'^-[cn]\d+$').hasMatch(tok)) {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (ionice $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (ionice)';
        }
        continue;
      }

      if (normalized == 'setsid') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-c' ||
              tok == '--ctty' ||
              tok == '-f' ||
              tok == '--fork' ||
              tok == '-w' ||
              tok == '--wait') {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (setsid $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (setsid)';
        }
        continue;
      }

      if (normalized == 'stdbuf') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          if (tok == '-i' ||
              tok == '--input' ||
              tok == '-o' ||
              tok == '--output' ||
              tok == '-e' ||
              tok == '--error') {
            idx += (idx + 1 < tokens.length) ? 2 : 1;
            continue;
          }
          if (tok.startsWith('--input=') ||
              tok.startsWith('--output=') ||
              tok.startsWith('--error=') ||
              RegExp(r'^-[ioe](?:L|\d+[KMGTPEZY]?B?)$').hasMatch(tok)) {
            idx++;
            continue;
          }
          highRiskReason ??= '包含未受支持的包装命令参数 (stdbuf $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (stdbuf)';
        }
        continue;
      }

      if (normalized == 'busybox') {
        idx++;
        while (idx < tokens.length) {
          final tok = tokens[idx];
          if (tok == '--') {
            idx++;
            break;
          }
          if (!tok.startsWith('-') || tok == '-') break;
          highRiskReason ??= '包含未受支持的包装命令参数 (busybox $tok)';
          idx++;
        }
        skipLeadingEnvAndRedirects();
        if (idx >= tokens.length) {
          highRiskReason ??= '包装命令缺少目标可执行程序 (busybox)';
        }
        continue;
      }

      break;
    }

    if (idx >= tokens.length) {
      return (executable: null, highRiskReason: highRiskReason);
    }
    return (
      executable: _normalizeExecutable(tokens[idx]),
      highRiskReason: highRiskReason,
    );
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

  static ({
    List<String> segments,
    bool hasUnclosedQuote,
    bool hasHighRiskSyntax,
    String? highRiskSyntaxReason,
  })
  _splitCommandSegments(String command, WorkspaceShellDialect dialect) {
    final segments = <String>[];
    final current = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    String? highRiskSyntaxReason;

    final isPosix = dialect == WorkspaceShellDialect.posix;
    final escapeChar = isPosix ? '\\' : '`';

    for (var i = 0; i < command.length; i++) {
      final ch = command[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }

      // 识别命令替换：单引号外（含双引号内）的 $( 与 POSIX 反引号
      if (!inSingle) {
        if (ch == r'$' && i + 1 < command.length && command[i + 1] == '(') {
          highRiskSyntaxReason ??= '包含命令替换子表达式';
        } else if (isPosix && ch == '`') {
          highRiskSyntaxReason ??= '包含命令替换子表达式';
        }
      }

      if (ch == escapeChar && !inSingle) {
        escaped = true;
        current.write(ch);
        continue;
      }

      if (ch == "'" && !inDouble) {
        // PowerShell 单引号内连续两个单引号 '' 表示字面单引号
        if (!isPosix &&
            inSingle &&
            i + 1 < command.length &&
            command[i + 1] == "'") {
          current.write("''");
          i++;
          continue;
        }
        inSingle = !inSingle;
        current.write(ch);
        continue;
      }

      if (ch == '"' && !inSingle) {
        // PowerShell 双引号内连续两个双引号 "" 表示字面双引号
        if (!isPosix &&
            inDouble &&
            i + 1 < command.length &&
            command[i + 1] == '"') {
          current.write('""');
          i++;
          continue;
        }
        inDouble = !inDouble;
        current.write(ch);
        continue;
      }

      if (!inSingle && !inDouble) {
        // 引号外的子 Shell (...)、进程替换 <(...)/>(...) 与脚本块 {...}
        if ((ch == '<' || ch == '>') &&
            i + 1 < command.length &&
            command[i + 1] == '(') {
          highRiskSyntaxReason ??= '包含进程替换子表达式';
        } else if (ch == '(' || ch == ')') {
          highRiskSyntaxReason ??= '包含子 Shell 表达式';
        } else if (ch == '{' || ch == '}') {
          highRiskSyntaxReason ??= '包含脚本块表达式';
        }

        // 避免将 2>&1 / >&2 / <&0 误拆为后台分隔符
        final isRedirectAmp =
            ch == '&' &&
            i > 0 &&
            (command[i - 1] == '>' || command[i - 1] == '<');
        final isSep =
            ch == ';' ||
            ch == '\n' ||
            ch == '|' ||
            (ch == '&' && !isRedirectAmp);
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

    return (
      segments: segments,
      hasUnclosedQuote: inSingle || inDouble,
      hasHighRiskSyntax: highRiskSyntaxReason != null,
      highRiskSyntaxReason: highRiskSyntaxReason,
    );
  }

  static String _stripPosixLineContinuations(String command) {
    if (!command.contains('\\\n') && !command.contains('\\\r\n')) {
      return command;
    }
    final out = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    for (var i = 0; i < command.length; i++) {
      final ch = command[i];
      if (!inSingle && ch == '\\') {
        if (i + 1 < command.length && command[i + 1] == '\n') {
          i++;
          continue;
        }
        if (i + 2 < command.length &&
            command[i + 1] == '\r' &&
            command[i + 2] == '\n') {
          i += 2;
          continue;
        }
        out.write(ch);
        if (i + 1 < command.length) {
          out.write(command[++i]);
        }
        continue;
      }
      if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
      } else if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
      }
      out.write(ch);
    }
    return out.toString();
  }

  static bool _hasUnquotedOutputRedirection(
    String segment,
    WorkspaceShellDialect dialect,
  ) {
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    final isPosix = dialect == WorkspaceShellDialect.posix;
    final escapeChar = isPosix ? '\\' : '`';

    for (var i = 0; i < segment.length; i++) {
      final ch = segment[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == escapeChar && !inSingle) {
        escaped = true;
        continue;
      }
      if (ch == "'" && !inDouble) {
        if (!isPosix &&
            inSingle &&
            i + 1 < segment.length &&
            segment[i + 1] == "'") {
          i++;
          continue;
        }
        inSingle = !inSingle;
        continue;
      }
      if (ch == '"' && !inSingle) {
        if (!isPosix &&
            inDouble &&
            i + 1 < segment.length &&
            segment[i + 1] == '"') {
          i++;
          continue;
        }
        inDouble = !inDouble;
        continue;
      }
      if (inSingle || inDouble) continue;

      if (ch == '>') {
        // 允许 fd-to-fd 重定向（如 2>&1、>&2、>&-）
        if (i + 1 < segment.length && segment[i + 1] == '&') {
          var j = i + 2;
          while (j < segment.length &&
              (segment[j] == ' ' || segment[j] == '\t')) {
            j++;
          }
          if (j < segment.length && segment[j] == '-') {
            final after = j + 1;
            if (after >= segment.length ||
                segment[after] == ' ' ||
                segment[after] == '\t' ||
                segment[after] == '\r') {
              i = j;
              continue;
            }
          }
          final digitStart = j;
          while (j < segment.length &&
              segment.codeUnitAt(j) >= 0x30 &&
              segment.codeUnitAt(j) <= 0x39) {
            j++;
          }
          if (j > digitStart &&
              (j >= segment.length ||
                  segment[j] == ' ' ||
                  segment[j] == '\t' ||
                  segment[j] == '\r')) {
            i = j - 1;
            continue;
          }
          return true;
        }
        return true;
      }
    }
    return false;
  }

  static ({List<String> tokens, bool hasUnclosedQuote}) _tokenizeSegment(
    String segment,
    WorkspaceShellDialect dialect,
  ) {
    final tokens = <String>[];
    final current = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    var escaped = false;

    final isPosix = dialect == WorkspaceShellDialect.posix;
    final escapeChar = isPosix ? '\\' : '`';

    for (var i = 0; i < segment.length; i++) {
      final ch = segment[i];
      if (escaped) {
        if (isPosix && ch == '\n') {
          escaped = false;
          continue;
        }
        if (isPosix &&
            ch == '\r' &&
            i + 1 < segment.length &&
            segment[i + 1] == '\n') {
          i++;
          escaped = false;
          continue;
        }
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == escapeChar && !inSingle) {
        escaped = true;
        continue;
      }
      if (ch == "'" && !inDouble) {
        if (!isPosix &&
            inSingle &&
            i + 1 < segment.length &&
            segment[i + 1] == "'") {
          current.write("'");
          i++;
          continue;
        }
        inSingle = !inSingle;
        continue;
      }
      if (ch == '"' && !inSingle) {
        if (!isPosix &&
            inDouble &&
            i + 1 < segment.length &&
            segment[i + 1] == '"') {
          current.write('"');
          i++;
          continue;
        }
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
    return (tokens: tokens, hasUnclosedQuote: inSingle || inDouble);
  }
}

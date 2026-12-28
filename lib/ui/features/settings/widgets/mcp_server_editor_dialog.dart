import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

/// MCP 服务新建 / 编辑弹窗
class McpServerEditorDialog extends StatefulWidget {
  final McpServerConfig? server;

  const McpServerEditorDialog({super.key, this.server});

  @override
  State<McpServerEditorDialog> createState() => _McpServerEditorDialogState();
}

class _McpServerEditorDialogState extends State<McpServerEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _idController;
  late final TextEditingController _urlController;
  late final TextEditingController _headersController;
  late final TextEditingController _commandController;
  late final TextEditingController _argsController;
  late final TextEditingController _envController;
  late final TextEditingController _timeoutController;
  late final SmoothWheelScrollController _scrollController;
  late McpTransportType _transport;
  String? _nameError;
  String? _urlError;
  String? _commandError;
  int _nameShakeTrigger = 0;
  int _urlShakeTrigger = 0;
  int _commandShakeTrigger = 0;

  bool get _isDesktop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    _transport = s?.transport ?? McpTransportType.http;
    _nameController = TextEditingController(text: s?.name ?? '');
    _idController = TextEditingController(text: s?.id ?? '');
    _urlController = TextEditingController(text: s?.url ?? '');
    _headersController = TextEditingController(
      text: s == null
          ? ''
          : s.headers.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
    );
    _commandController = TextEditingController(text: s?.command ?? '');
    _argsController = TextEditingController(text: s?.args.join('\n') ?? '');
    _envController = TextEditingController(
      text: s == null
          ? ''
          : s.env.entries.map((e) => '${e.key}=${e.value}').join('\n'),
    );
    _timeoutController = TextEditingController(
      text: '${s?.timeoutSeconds ?? 30}',
    );
    _scrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _nameController.dispose();
    _idController.dispose();
    _urlController.dispose();
    _headersController.dispose();
    _commandController.dispose();
    _argsController.dispose();
    _envController.dispose();
    _timeoutController.dispose();
    super.dispose();
  }

  Map<String, String> _parseKeyValueLines(String raw, String sep) {
    final map = <String, String>{};
    for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final idx = trimmed.indexOf(sep);
      if (idx <= 0) continue;
      final key = trimmed.substring(0, idx).trim();
      final value = trimmed.substring(idx + sep.length).trim();
      if (key.isNotEmpty) map[key] = value;
    }
    return map;
  }

  List<String> _parseLines(String raw) => raw
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  void _save() {
    final l10n = context.l10n;
    final name = _nameController.text.trim();
    final url = _urlController.text.trim();
    final command = _commandController.text.trim();
    final missingName = name.isEmpty;
    final missingUrl = _transport == McpTransportType.http && url.isEmpty;
    final missingCommand =
        _transport == McpTransportType.stdio && command.isEmpty;
    if (missingName || missingUrl || missingCommand) {
      setState(() {
        _nameError = missingName ? l10n.mcpValidationError : null;
        _urlError = missingUrl ? l10n.mcpValidationError : null;
        _commandError = missingCommand ? l10n.mcpValidationError : null;
        if (missingName) _nameShakeTrigger++;
        if (missingUrl) _urlShakeTrigger++;
        if (missingCommand) _commandShakeTrigger++;
      });
      return;
    }
    final rawId = _idController.text.trim();
    final resolvedId = rawId.isNotEmpty
        ? McpServerConfig.sanitizeServerId(rawId)
        : (widget.server?.id ?? McpServerConfig.sanitizeServerId(name));
    final timeout = (int.tryParse(_timeoutController.text.trim()) ?? 30).clamp(
      5,
      300,
    );

    final config = McpServerConfig(
      id: resolvedId,
      name: name,
      transport: _transport,
      enabled: widget.server?.enabled ?? true,
      url: _transport == McpTransportType.http ? url : '',
      headers: _transport == McpTransportType.http
          ? _parseKeyValueLines(_headersController.text, ':')
          : const {},
      command: _transport == McpTransportType.stdio ? command : '',
      args: _transport == McpTransportType.stdio
          ? _parseLines(_argsController.text)
          : const [],
      env: _transport == McpTransportType.stdio
          ? _parseKeyValueLines(_envController.text, '=')
          : const {},
      timeoutSeconds: timeout,
    );
    Navigator.of(context).pop(config);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AppDialogScaffold(
      minimalChrome: true,
      title: widget.server == null
          ? l10n.mcpAddServer
          : l10n.mcpDialogEditTitle(widget.server!.name),
      subtitle: widget.server?.id,
      width: 580,
      height: 580,
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(
          22,
          AppSpacing.sm,
          22,
          AppSpacing.mdLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppFieldLabel(label: l10n.mcpFieldTransport),
            const SizedBox(height: AppSpacing.xsSm),
            AppSegmentedCardBar<McpTransportType>(
              items: [
                AppSegmentedItem(
                  value: McpTransportType.http,
                  label: l10n.mcpTransportHttp,
                ),
                AppSegmentedItem(
                  value: McpTransportType.stdio,
                  label: l10n.mcpTransportStdio,
                ),
              ],
              selectedValue: _transport,
              onValueChanged: (v) => setState(() {
                _transport = v;
                _urlError = null;
                _commandError = null;
              }),
            ),
            AppPanelReveal(
              visible: _transport == McpTransportType.stdio && !_isDesktop,
              enableBlur: false,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AppSoftContainer(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: 7,
                  ),
                  child: Text(
                    l10n.mcpStdioDesktopOnly,
                    style: TextStyle(fontSize: 11.5, color: colors.warning),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.mdLg),
            LayoutBuilder(
              builder: (context, constraints) {
                final nameField = AppErrorShake(
                  trigger: _nameShakeTrigger,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppFieldLabel(label: l10n.mcpFieldName),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppTextField(
                        controller: _nameController,
                        hintText: l10n.mcpFieldNameHint,
                        errorText: _nameError,
                        onChanged: (_) {
                          if (_nameError != null) {
                            setState(() => _nameError = null);
                          }
                        },
                      ),
                    ],
                  ),
                );
                final idField = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppFieldLabel(label: l10n.mcpFieldId),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppTextField(
                      controller: _idController,
                      hintText: l10n.mcpFieldIdHint,
                      monospace: true,
                    ),
                  ],
                );
                if (constraints.maxWidth < 400) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      nameField,
                      const SizedBox(height: AppSpacing.smMd),
                      idField,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: nameField),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: idField),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            AppPanelReveal(
              visible: _transport == McpTransportType.http,
              enableBlur: false,
              maintainState: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppErrorShake(
                    trigger: _urlShakeTrigger,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppFieldLabel(label: l10n.mcpFieldUrl),
                        const SizedBox(height: AppSpacing.xsSm),
                        AppTextField(
                          controller: _urlController,
                          hintText: l10n.mcpFieldUrlHint,
                          errorText: _urlError,
                          monospace: true,
                          onChanged: (_) {
                            if (_urlError != null) {
                              setState(() => _urlError = null);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFieldLabel(label: l10n.mcpFieldHeaders),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _headersController,
                    minLines: 3,
                    maxLines: 5,
                    monospace: true,
                    hintText: l10n.mcpFieldHeadersHint,
                  ),
                ],
              ),
            ),
            AppPanelReveal(
              visible: _transport == McpTransportType.stdio,
              enableBlur: false,
              maintainState: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppErrorShake(
                    trigger: _commandShakeTrigger,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppFieldLabel(label: l10n.mcpFieldCommand),
                        const SizedBox(height: AppSpacing.xsSm),
                        AppTextField(
                          controller: _commandController,
                          hintText: l10n.mcpFieldCommandHint,
                          errorText: _commandError,
                          monospace: true,
                          onChanged: (_) {
                            if (_commandError != null) {
                              setState(() => _commandError = null);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFieldLabel(label: l10n.mcpFieldArgs),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _argsController,
                    minLines: 3,
                    maxLines: 6,
                    monospace: true,
                    hintText: l10n.mcpFieldArgsHint,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFieldLabel(label: l10n.mcpFieldEnv),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _envController,
                    minLines: 2,
                    maxLines: 4,
                    monospace: true,
                    hintText: l10n.mcpFieldEnvHint,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: 140,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppFieldLabel(label: l10n.mcpFieldTimeout),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _timeoutController,
                    hintText: '30',
                    monospace: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.save,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          onPressed: _save,
        ),
      ],
    );
  }
}

/// 粘贴标准 mcpServers JSON 一键导入弹窗
class McpJsonImportDialog extends StatefulWidget {
  const McpJsonImportDialog({super.key});

  @override
  State<McpJsonImportDialog> createState() => _McpJsonImportDialogState();
}

class _McpJsonImportDialogState extends State<McpJsonImportDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _importError;
  int _shakeTrigger = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _import() {
    try {
      final parsed = McpServerConfig.parseMcpServersJson(_controller.text);
      Navigator.of(context).pop(parsed);
    } catch (error) {
      setState(() {
        _importError = error is FormatException
            ? error.message
            : error.toString();
        _shakeTrigger++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return AppDialogScaffold(
      minimalChrome: true,
      title: l10n.mcpImportJsonTitle,
      width: 600,
      height: 460,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          22,
          AppSpacing.sm,
          22,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: AppErrorShake(
                trigger: _shakeTrigger,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    boxShadow: context.shadowControl,
                  ),
                  child: TextField(
                    controller: _controller,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    onChanged: (_) {
                      if (_importError != null) {
                        setState(() => _importError = null);
                      }
                    },
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      height: 1.48,
                    ),
                    decoration: appSoftInputDecoration(
                      context,
                      hintText:
                          '{\n  "mcpServers": {\n    "context7": {\n      "url": "https://mcp.context7.com/mcp"\n    },\n    "filesystem": {\n      "command": "npx",\n      "args": ["-y", "@modelcontextprotocol/server-filesystem", "D:/Workspace"]\n    }\n  }\n}',
                      contentPadding: const EdgeInsets.all(AppSpacing.md),
                    ),
                  ),
                ),
              ),
            ),
            AppPanelReveal(
              visible: _importError != null,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AppStatusBanner(
                  isSuccess: false,
                  message: _importError ?? '',
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppActionButton(
          label: l10n.mcpImportJson,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          onPressed: _import,
        ),
      ],
    );
  }
}

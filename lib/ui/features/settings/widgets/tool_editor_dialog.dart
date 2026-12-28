import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_copy_feedback_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// Tool 查看 Schema / 编辑 / 新建自定义工具对话框 (Pi 风格工具构建器)
///
/// 采用 Notion 极简一体无分割线布局：
/// 只读 Schema 模式直接渲染轻底可划选文档块 (零禁用态灰框)；
/// 编辑模式提供柔底无框表单与一键 JSON 格式化。
class ToolEditorDialog extends StatefulWidget {
  final AgentTool? tool;
  final bool isReadOnlySchemaView;

  const ToolEditorDialog({
    super.key,
    this.tool,
    this.isReadOnlySchemaView = false,
  });

  @override
  State<ToolEditorDialog> createState() => _ToolEditorDialogState();
}

class _ToolEditorDialogState extends State<ToolEditorDialog>
    with AppCopyFeedbackMixin {
  late final TextEditingController _nameController;
  late final TextEditingController _labelController;
  late final TextEditingController _descController;
  late final TextEditingController _schemaController;
  late final TextEditingController _templateController;
  late final SmoothWheelScrollController _scrollController;
  int _errorShakeTrigger = 0;

  @override
  void initState() {
    super.initState();
    final t = widget.tool;
    _scrollController = SmoothWheelScrollController();
    _nameController = TextEditingController(text: t?.name ?? '');
    _labelController = TextEditingController(text: t?.label ?? '');
    _descController = TextEditingController(text: t?.description ?? '');

    const encoder = JsonEncoder.withIndent('  ');
    final schemaJson = t != null
        ? encoder.convert(t.parameters)
        : '''{
  "type": "object",
  "properties": {
    "query": {
      "type": "string",
      "description": "输入参数描述"
    }
  },
  "required": ["query"]
}''';
    _schemaController = TextEditingController(text: schemaJson);

    final custom = t is CustomAgentTool ? t : null;
    _templateController = TextEditingController(
      text: custom?.outputTemplate ?? '',
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _nameController.dispose();
    _labelController.dispose();
    _descController.dispose();
    _schemaController.dispose();
    _templateController.dispose();
    super.dispose();
  }

  void _copySchema() {
    unawaited(Clipboard.setData(ClipboardData(text: _schemaController.text)));
    triggerCopyFeedback();
    showAppToast(
      context,
      message: context.l10n.toolCopySchemaSuccess,
      tone: AppToastTone.success,
    );
  }

  void _formatSchemaJson() {
    try {
      final decoded = jsonDecode(_schemaController.text.trim());
      const encoder = JsonEncoder.withIndent('  ');
      setState(() {
        _schemaController.text = encoder.convert(decoded);
      });
    } catch (_) {
      setState(() => _errorShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.toolFormatSchemaInvalid,
        tone: AppToastTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isReadOnly =
        widget.isReadOnlySchemaView ||
        (widget.tool != null && widget.tool!.isBuiltin);

    return AppDialogScaffold(
      minimalChrome: true,
      title: isReadOnly
          ? l10n.toolDialogSchemaTitle(
              widget.tool?.label ?? widget.tool?.name ?? '',
            )
          : (widget.tool == null
                ? l10n.toolDialogNewTitle
                : l10n.toolDialogEditTitle(widget.tool!.label)),
      subtitle: widget.tool?.name,
      width: 640,
      maxHeight: 640,
      body: AppErrorShake(
        trigger: _errorShakeTrigger,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(
            22,
            AppSpacing.sm,
            22,
            AppSpacing.md,
          ),
          child: isReadOnly
              ? _buildReadOnlySchemaBody(context)
              : _buildEditableFormBody(context),
        ),
      ),
      actions: isReadOnly
          ? [
              AppActionButton(
                label: l10n.close,
                height: AppFormMetrics.controlHeight,
                variant: AppActionButtonVariant.outlined,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]
          : [
              AppActionButton(
                label: l10n.cancel,
                height: AppFormMetrics.controlHeight,
                variant: AppActionButtonVariant.ghost,
                onPressed: () => Navigator.of(context).pop(),
              ),
              AppActionButton(
                label: l10n.toolSave,
                height: AppFormMetrics.controlHeight,
                variant: AppActionButtonVariant.primary,
                onPressed: _saveCustomTool,
              ),
            ],
    );
  }

  Widget _buildReadOnlySchemaBody(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final tool = widget.tool;
    final desc = tool?.description.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tool != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge(
                label: tool.isBuiltin
                    ? l10n.settingsBadgeBuiltin
                    : l10n.commonCustom,
                variant: tool.isBuiltin
                    ? AppBadgeVariant.neutral
                    : AppBadgeVariant.success,
                fontSize: 11,
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: SelectableText(
                  tool.name,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.mdLg),
        ],
        AppFieldLabel(label: l10n.toolFieldDescription),
        const SizedBox(height: AppSpacing.xsSm),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SelectableText(
            desc.isNotEmpty ? desc : l10n.toolNoDescription,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: desc.isNotEmpty ? colors.textPrimary : colors.textMuted,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.mdLg),
        AppFieldLabel(
          label: l10n.toolFieldSchema,
          trailing: _buildCopySchemaAction(context),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SelectableText(
            _schemaController.text,
            style: TextStyle(
              fontSize: 12,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              height: 1.45,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditableFormBody(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsIdentityFormFields(
          idController: _nameController,
          nameController: _labelController,
          descriptionController: _descController,
          idLabel: l10n.toolFieldId,
          idHint: l10n.toolFieldIdHint,
          nameLabel: l10n.toolFieldName,
          nameHint: l10n.toolFieldNameHint,
          descriptionLabel: l10n.toolFieldDescription,
          descriptionHint: l10n.toolFieldDescriptionHint,
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                l10n.toolFieldSchema,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppInlineLink(
                    label: l10n.toolFormatSchema,
                    icon: Icons.auto_fix_high_rounded,
                    onTap: _formatSchemaJson,
                  ),
                  _buildCopySchemaAction(context),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        TextField(
          controller: _schemaController,
          maxLines: 8,
          style: const TextStyle(
            fontSize: 12,
            fontFamily: AppTheme.monoFontFamily,
            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
            height: 1.45,
          ),
          decoration: appSoftInputDecoration(
            context,
            contentPadding: const EdgeInsets.all(AppSpacing.md),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppFieldLabel(label: l10n.toolFieldOutputTemplate),
        const SizedBox(height: AppSpacing.xsSm),
        TextField(
          controller: _templateController,
          maxLines: 3,
          style: const TextStyle(
            fontSize: 12,
            fontFamily: AppTheme.monoFontFamily,
            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
          ),
          decoration: appSoftInputDecoration(
            context,
            hintText: l10n.toolFieldOutputTemplateHint('{{query}}'),
            contentPadding: const EdgeInsets.all(AppSpacing.md),
          ),
        ),
      ],
    );
  }

  Widget _buildCopySchemaAction(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: _copySchema,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: AppSpacing.xxs,
      ),
      semanticButton: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconSwap(
            swapKey: isCopied,
            enableBlur: false,
            child: isCopied
                ? AppSuccessCheck(
                    key: const ValueKey<bool>(true),
                    size: 13,
                    color: colors.success,
                  )
                : Icon(
                    Icons.copy_rounded,
                    key: const ValueKey<bool>(false),
                    size: 13,
                    color: colors.primary,
                  ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            l10n.toolCopySchema,
            style: TextStyle(
              fontSize: 11.5,
              color: isCopied ? colors.success : colors.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  void _saveCustomTool() {
    final name = _nameController.text.trim();
    final label = _labelController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.toolNameEmptyError,
        tone: AppToastTone.error,
      );
      return;
    }

    Map<String, dynamic> parsedParams = const {
      'type': 'object',
      'properties': <String, dynamic>{},
    };
    try {
      final decoded = jsonDecode(_schemaController.text.trim());
      if (decoded is Map<String, dynamic>) {
        parsedParams = decoded;
      }
    } catch (e) {
      setState(() => _errorShakeTrigger++);
      showAppToast(
        context,
        message: context.l10n.toolSchemaParseError('$e'),
        tone: AppToastTone.error,
      );
      return;
    }

    final customTool = CustomAgentTool(
      name: name,
      label: label.isNotEmpty ? label : name,
      description: _descController.text.trim(),
      parameters: parsedParams,
      outputTemplate: _templateController.text.trim(),
    );

    Navigator.of(context).pop(customTool);
  }
}

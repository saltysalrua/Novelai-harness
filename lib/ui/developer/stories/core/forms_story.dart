import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'core.forms',
  category: DevStoryCategory.core,
  title: 'Forms, Inputs & Sliders',
  subtitle: 'ui/core/widgets/app_{text_fields,search_field,dropdown,slider}*',
  icon: Icons.input_rounded,
  estimatedHeight: 740,
  order: 30,
)
Widget buildCoreFormsStory(BuildContext context, DevStoryContext storyContext) {
  return DeveloperFormsShowcase(triggerAllEpoch: storyContext.triggerAllEpoch);
}

/// 节点 3：表单输入框、搜索溶散框、下拉选择、双向滑块与开关勾选
class DeveloperFormsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperFormsShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperFormsShowcase> createState() => _DeveloperFormsShowcaseState();
}

class _DeveloperFormsShowcaseState extends State<DeveloperFormsShowcase> {
  final TextEditingController _textController = TextEditingController(
    text: '1girl, white_stockings, masterpiece',
  );
  final TextEditingController _keyController = TextEditingController(
    text: 'sk-demo-token-placeholder',
  );
  final TextEditingController _searchController = TextEditingController(
    text: 'click clear icon',
  );
  final TextEditingController _actionRowController = TextEditingController(
    text: 'https://api.example.com/v1',
  );
  String _dropdownValue = 'k_euler_ancestral';
  int _intSliderValue = 28;
  double _floatSliderValue = 5.5;
  bool _switchA = true;
  bool _switchB = false;
  bool _checkA = true;
  bool _checkB = false;
  int _contextMenuCount = 0;

  @override
  void didUpdateWidget(covariant DeveloperFormsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _switchA = !_switchA;
        _switchB = !_switchB;
        _checkA = !_checkA;
        _checkB = !_checkB;
      });
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _keyController.dispose();
    _searchController.dispose();
    _actionRowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppTextField & AppKeyField'),
        const AppFieldLabel(label: 'AppFieldLabel · Prompt'),
        const SizedBox(height: AppSpacing.xs),
        AppTextField(controller: _textController, hintText: 'AppTextField'),
        const SizedBox(height: AppSpacing.sm),
        AppKeyField(controller: _keyController, hintText: 'AppKeyField'),
        const SizedBox(height: AppSpacing.sm),
        AppInputActionRow(
          controller: _actionRowController,
          hintText: 'AppInputActionRow',
          monospace: true,
          actionLabel: 'Ping',
          actionIcon: Icons.bolt_rounded,
          onActionPressed: () {},
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppSearchField (13-clear-dissolve)',
        ),
        AppSearchField(
          controller: _searchController,
          hintText: context.l10n.devBoardSearchClearHint,
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppDropdown'),
        AppDropdown<String>(
          value: _dropdownValue,
          items: const [
            AppDropdownItem(
              value: 'k_euler_ancestral',
              label: 'Euler Ancestral',
            ),
            AppDropdownItem(value: 'k_dpmpp_2s_ancestral', label: 'DPM++ 2S a'),
            AppDropdownItem(value: 'k_dpmpp_sde', label: 'DPM++ SDE'),
          ],
          onChanged: (next) => setState(() => _dropdownValue = next),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppNumberSlider'),
        AppNumberSlider.integer(
          title: 'Steps',
          value: _intSliderValue,
          min: 1,
          max: 50,
          onChanged: (v) => setState(() => _intSliderValue = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppNumberSlider(
          title: 'CFG Scale',
          value: _floatSliderValue,
          min: 1.0,
          max: 12.0,
          fractionDigits: 1,
          step: 0.5,
          onChanged: (v) => setState(() => _floatSliderValue = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppSwitch & AppCheckbox'),
        Wrap(
          spacing: AppSpacing.lg,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppSwitch(
              value: _switchA,
              onChanged: (v) => setState(() => _switchA = v),
            ),
            AppSwitch(
              value: _switchB,
              onChanged: (v) => setState(() => _switchB = v),
            ),
            AppCheckbox(
              value: _checkA,
              label: 'Check A',
              onChanged: (v) => setState(() => _checkA = v),
            ),
            AppCheckbox(
              value: _checkB,
              label: 'Check B',
              onChanged: (v) => setState(() => _checkB = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppContextMenuRegion'),
        AppContextMenuRegion(
          onShow: (_) => setState(() => _contextMenuCount++),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: context.colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.mouse_outlined,
                  size: 15,
                  color: context.colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Right-click / long-press (${_contextMenuCount}x)',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

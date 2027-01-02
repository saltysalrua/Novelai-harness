import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/tools/character_prompt_tools.dart'
    show buildCharacterPromptsReport;
import 'package:novelai_harness/data/tools/reference_guide_tools.dart'
    show buildReferenceGuidesReport;

part 'studio_params/studio_get_params_tool.dart';
part 'studio_params/studio_params_reports.dart';
part 'studio_params/studio_update_params_tool.dart';

/// 回调类型：更新生图参数
typedef OnStudioParamsUpdate = void Function(NaiGenerationParams newParams);

/// 回调类型：获取当前生图参数
typedef CurrentParamsGetter = NaiGenerationParams Function();

/// 当前生图后端实际消费的正负提示词。
typedef StudioEffectivePrompts = ({
  String backend,
  String prompt,
  String negativePrompt,
});

/// 按当次参数快照解析当前后端的实际发送串。
typedef StudioEffectivePromptsResolver = StudioEffectivePrompts Function(
  NaiGenerationParams params,
);

/// 回调类型：检查参数是否允许修改
typedef ParamPermissionChecker = bool Function(String paramKey);

/// `update_studio_parameters` 对外公开的精确模型 ID。
///
/// 数据模型还包含其他模型，但本工具只接受 schema 公开的值，
/// 避免 [NaiModel.fromId] 的宽松回退将未知值静默替换为另一模型。
const _studioModelIds = <String>[
  'nai-diffusion-5-full',
  'nai-diffusion-5-curated',
  'nai-diffusion-4-5-full',
  'nai-diffusion-4-5-curated',
  'nai-diffusion-4-full',
  'nai-diffusion-3',
];

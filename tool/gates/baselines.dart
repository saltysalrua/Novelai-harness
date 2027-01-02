// 静态门禁的存量棘轮基线（单一事实源）。
//
// 所有基线均为对称精确棘轮（symmetric exact ratchet）：
// - 实际命中 > 基线：阻断（禁止新增跨层依赖 / 空 catch）；
// - 实际命中 < 基线（含基线条目归零）：阻断（要求同步收紧或删除陈旧基线条目）。

/// 已审计的低风险清理/释放/格式探测与中风险降级空 catch 基线 (file -> exact count)。
/// 禁止新增任何超出基线的空 `catch (...) {}`；新错误处理应通过
/// `DiagnosticLogger.logError(...)` 记录诊断信息。
const Map<String, int> kEmptyCatchBaseline = {};

/// 已审计的空类型 `on <Type> {}` 子句存量基线（精确棘轮）。
const Map<String, int> kEmptyOnClauseBaseline = {};

/// 已审计的空 `.catchError((...) {})` 回调存量基线（精确棘轮）。
const Map<String, int> kEmptyCatchErrorBaseline = {};

/// 已审计的 `lib/data/` 依赖 Flutter UI / `dart:ui` 存量基线（精确棘轮）。
const Map<String, int> kDataToFlutterUiBaseline = {
  'lib/data/models/canvas_board_models.dart': 1,
  'lib/data/models/image_annotation.dart': 1,
  'lib/data/models/inpaint_models.dart': 1,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/services/annotation_overlay_renderer.dart': 2,
  'lib/data/services/engine_image_codec.dart': 1,
  'lib/data/services/image_thumbnail_service.dart': 1,
  'lib/data/services/inpaint_service.dart': 1,
  'lib/data/services/window_state_service.dart': 1,
};

/// 已审计的非控制器 `lib/ui/` 依赖 `core/harness/` 存量基线（精确棘轮）。
const Map<String, int> kUiToCoreHarnessBaseline = {};

/// 已审计的 `settings` <-> `studio` 跨特性依赖存量基线（精确棘轮）。
const Map<String, int> kSettingsStudioCrossFeatureBaseline = {};

/// 已审计的非标尺裸数字间距调用存量基线 (`EdgeInsets.*` 与无子组件单轴 `SizedBox`，精确棘轮)。
/// 命中 `AppSpacing` 标尺 (`2/4/6/8/10/12/14/16/20/24`) 的裸间距零容忍阻断；非标尺存量仅允许收紧、禁止新增。
const Map<String, int> kRawSpacingBaseline = {};

/// 已审计的非标尺裸数字透明度调用存量基线 (`.withValues(alpha: <literal>)`，精确棘轮)。
/// 命中 `AppOpacity` 18 个语义令牌的裸小数零容忍阻断；`0`/`0.0`/`1`/`1.0` 允许直写；
/// 非标尺存量仅允许收紧、禁止新增。
const Map<String, int> kRawOpacityBaseline = {};

/// 已审计的非特性层裸数字毫秒时长存量基线 (`Duration(milliseconds: <literal>)`，精确棘轮)。
/// 业务特性层 (`lib/ui/features/` 视图与组件) 与全仓运行期 `.flipped` 零容忍阻断；
/// 非特性层基础定时器/演示计时存量仅允许收紧、禁止新增。
const Map<String, int> kRawMotionDurationBaseline = {};

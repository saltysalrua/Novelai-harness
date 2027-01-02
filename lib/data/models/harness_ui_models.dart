/// UI 表现层可安全消费的 Harness 纯数据模型与展示契约出口。
///
/// 仅转发不可变数据值对象、枚举、异常类型与纯格式常量，
/// 严禁导出 `AgentHarness`、`LlmProvider`、`McpManager`、`ToolRegistry`、`SkillRegistry` 等运行时服务。
library;

export 'package:novelai_harness/core/harness/mcp/local_mcp_server_models.dart'
    show
        LocalMcpPaidPolicy,
        LocalMcpServerConfig,
        LocalMcpToolCatalog,
        localMcpPaidPolicyStorage,
        parseLocalMcpPaidPolicy;
export 'package:novelai_harness/core/harness/mcp/mcp_models.dart'
    show
        McpConnectionStatus,
        McpException,
        McpServerConfig,
        McpServerRuntimeState,
        McpToolDescriptor,
        McpTransportType,
        kMcpProtocolVersion,
        mcpTransportTypeStorage;
export 'package:novelai_harness/core/harness/presets/agent_preset.dart'
    show AgentPreset, BuiltinPresets, PresetParamKeys, PresetToolKeys;
export 'package:novelai_harness/core/harness/reply_marker.dart'
    show ReplyMarker, ReplyMarkerStreamFilter;
export 'package:novelai_harness/core/harness/skills/skill_format_exception.dart'
    show SkillFormatError, SkillFormatException;
export 'package:novelai_harness/core/harness/skills/skills.dart'
    show BuiltinSkills, Skill;
export 'package:novelai_harness/core/harness/tools/agent_tool.dart'
    show AgentTool, CustomAgentTool, ToolExecutionMode;
export 'package:novelai_harness/core/harness/types.dart'
    show
        AgentMessage,
        AgentMessageFile,
        AgentMessageImage,
        AgentRole,
        HarnessErrorCode,
        ReasoningRecord,
        TokenUsage,
        ToolCall,
        ToolResult;

part of 'llm_models.dart';

/// 当前 Anthropic 官方出厂预设模型列表（同时供目录与旧版迁移共用）。
const List<LlmModelConfig> kCurrentAnthropicModels = [
  LlmModelConfig(
    id: 'claude-sonnet-5',
    name: 'Claude Sonnet 5',
    input: ['text', 'image'],
    contextWindow: 1000000,
    maxTokens: 128000,
    temperature: 1.0,
  ),
  LlmModelConfig(
    id: 'claude-haiku-4-5-20251001',
    name: 'Claude Haiku 4.5',
    input: ['text', 'image'],
    contextWindow: 200000,
    maxTokens: 64000,
    temperature: 1.0,
  ),
];

// 官方文档核验于 2026-09-17：
// https://api-docs.deepseek.com/quick_start/pricing
// https://api-docs.deepseek.com/guides/thinking_mode/
// https://api-docs.deepseek.com/guides/vision/
const LlmProviderConfig kDefaultDeepSeekProvider = LlmProviderConfig(
  id: 'deepseek',
  name: 'DeepSeek',
  baseUrl: 'https://api.deepseek.com',
  protocol: LlmProtocol.openAiChat,
  activeModelId: 'deepseek-flash',
  models: [
    LlmModelConfig(
      id: 'deepseek-flash',
      name: 'DeepSeek V4.1 Flash',
      reasoning: true,
      input: ['text', 'image'],
      supportedThinkingLevels: [
        ThinkingEffort.low,
        ThinkingEffort.high,
        ThinkingEffort.max,
      ],
      preferredThinkingEffort: ThinkingEffort.high,
      contextWindow: 1000000,
      maxTokens: 393216,
      temperature: 1.0,
    ),
    LlmModelConfig(
      id: 'deepseek-v4-pro',
      name: 'DeepSeek V4 Pro',
      reasoning: true,
      input: ['text'],
      supportedThinkingLevels: [
        ThinkingEffort.low,
        ThinkingEffort.high,
        ThinkingEffort.max,
      ],
      preferredThinkingEffort: ThinkingEffort.high,
      contextWindow: 1000000,
      maxTokens: 393216,
      temperature: 1.0,
    ),
  ],
);

/// 内置出厂预设供应商与模型目录（七大供应商）。
List<LlmProviderConfig> buildDefaultLlmProviders() => [
  // 1. DeepSeek 官方
  kDefaultDeepSeekProvider,

  // 2. OpenAI 官方
  const LlmProviderConfig(
    id: 'openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    protocol: LlmProtocol.openAiChat,
    apiKey: '',
    activeModelId: 'gpt-4o',
    models: [
      LlmModelConfig(
        id: 'gpt-4o',
        name: 'GPT-4o',
        reasoning: false,
        input: ['text', 'image'],
        contextWindow: 128000,
        maxTokens: 16384,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'gpt-4o-mini',
        name: 'GPT-4o Mini',
        reasoning: false,
        input: ['text', 'image'],
        contextWindow: 128000,
        maxTokens: 16384,
        temperature: 1.0,
      ),
    ],
  ),

  // 3. Anthropic 官方
  const LlmProviderConfig(
    id: 'anthropic',
    name: 'Anthropic',
    baseUrl: 'https://api.anthropic.com/v1',
    protocol: LlmProtocol.openAiChat,
    apiKey: '',
    activeModelId: 'claude-sonnet-5',
    models: kCurrentAnthropicModels,
  ),

  // 4. Google (Gemini)
  const LlmProviderConfig(
    id: 'google',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    protocol: LlmProtocol.openAiChat,
    apiKey: '',
    activeModelId: 'gemini-2.5-flash',
    models: [
      LlmModelConfig(
        id: 'gemini-2.5-flash',
        name: 'Gemini 2.5 Flash',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
        contextWindow: 1048576,
        maxTokens: 65536,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'gemini-2.5-pro',
        name: 'Gemini 2.5 Pro',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
        supportsThinkingOff: false,
        contextWindow: 1048576,
        maxTokens: 65536,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'gemini-4-argon',
        name: 'Gemini 4 Argon',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
        preferredThinkingEffort: ThinkingEffort.medium,
        supportsThinkingOff: false,
        contextWindow: 1048576,
        maxTokens: 65536,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'gemini-3.8-flash',
        name: 'Gemini 3.8 Flash',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
        preferredThinkingEffort: ThinkingEffort.medium,
        supportsThinkingOff: false,
        contextWindow: 1048576,
        maxTokens: 65536,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'gemini-nano-banana-3',
        name: 'Nano Banana 3',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.medium,
          ThinkingEffort.high,
        ],
        preferredThinkingEffort: ThinkingEffort.medium,
        contextWindow: 1048576,
        maxTokens: 65536,
        temperature: 1.0,
        imageOutput: true,
      ),
    ],
  ),

  // 5. SiliconFlow (硅基流动)
  const LlmProviderConfig(
    id: 'siliconflow',
    name: 'SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
    protocol: LlmProtocol.openAiChat,
    apiKey: '',
    activeModelId: 'deepseek-ai/DeepSeek-V3',
    models: [
      LlmModelConfig(
        id: 'deepseek-ai/DeepSeek-V3',
        name: 'DeepSeek V3 (SiliconFlow)',
        reasoning: false,
        input: ['text'],
        contextWindow: 64000,
        maxTokens: 8192,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'deepseek-ai/DeepSeek-R1',
        name: 'DeepSeek R1 (SiliconFlow)',
        reasoning: true,
        input: ['text'],
        supportedThinkingLevels: [ThinkingEffort.high],
        contextWindow: 64000,
        maxTokens: 8192,
        temperature: 0.6,
      ),
    ],
  ),

  // 6. Ollama 本地模型
  const LlmProviderConfig(
    id: 'ollama',
    name: 'Ollama (Local)',
    baseUrl: 'http://localhost:11434/v1',
    protocol: LlmProtocol.openAiChat,
    apiKey: '',
    activeModelId: 'llama3.3',
    models: [
      LlmModelConfig(
        id: 'llama3.3',
        name: 'Llama 3.3 70B',
        reasoning: false,
        input: ['text'],
        contextWindow: 128000,
        maxTokens: 8192,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'deepseek-r1:14b',
        name: 'DeepSeek R1 14B',
        reasoning: true,
        input: ['text'],
        supportedThinkingLevels: [ThinkingEffort.high],
        contextWindow: 64000,
        maxTokens: 8192,
        temperature: 0.6,
      ),
      LlmModelConfig(
        id: 'qwen2.5:7b',
        name: 'Qwen 2.5 7B',
        reasoning: false,
        input: ['text'],
        contextWindow: 32000,
        maxTokens: 8192,
        temperature: 1.0,
      ),
    ],
  ),

  // 7. VolcEngine Seedream (AgentPlan 图像生成与编辑)
  const LlmProviderConfig(
    id: 'volcengine_seedream',
    name: 'VolcEngine Seedream',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
    protocol: LlmProtocol.openAiImages,
    apiKey: '',
    activeModelId: 'doubao-seedream-5-0-flash',
    models: [
      LlmModelConfig(
        id: 'doubao-seedream-5-0-flash',
        name: 'Seedream 5.0 Flash',
        reasoning: false,
        input: ['text', 'image'],
        contextWindow: 32000,
        maxTokens: 4096,
        temperature: 1.0,
        imageOutput: true,
      ),
      LlmModelConfig(
        id: 'doubao-seedream-5.0-pro',
        name: 'Seedream 5.0 Pro',
        reasoning: false,
        input: ['text', 'image'],
        contextWindow: 32000,
        maxTokens: 4096,
        temperature: 1.0,
        imageOutput: true,
      ),
    ],
  ),
];

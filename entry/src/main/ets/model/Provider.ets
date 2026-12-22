import { t } from './I18n';
export const DEFAULT_PROVIDER_ID: string = 'deepseek';
export const LEGACY_PROVIDER_ID: string = 'openai-compatible';
export const OPENROUTER_URL: string = 'https://openrouter.ai/api/v1';
export const OPENCODE_GO_URL: string = 'https://opencode.ai/inference/go/openai/v1';
export const COMMAND_CODE_URL: string = 'https://api.commandcode.ai/provider/v1';
export const VERCEL_GATEWAY_URL: string = 'https://ai-gateway.vercel.sh/v1';

export interface ProviderInfo {
  channel?: string;
  promptCaching?: boolean;
  id: string;
  name: string;
  protocol: string;
  defaultBaseUrl: string;
  defaultModel: string;
  models?: string[];
  description?: string;
  endpointPlaceholder?: string;
  noApiKey?: boolean;
  apiKeyUrl?: string;
  balanceConsoleUrl?: string;
}

export function copyProviderInfo(info: ProviderInfo): ProviderInfo {
  return { id: info.id, name: info.name, protocol: info.protocol, channel: info.channel, promptCaching: info.promptCaching,
    defaultBaseUrl: info.defaultBaseUrl, defaultModel: info.defaultModel,
    models: info.models?.slice(), description: info.description,
    endpointPlaceholder: info.endpointPlaceholder, noApiKey: info.noApiKey, apiKeyUrl: info.apiKeyUrl,
    balanceConsoleUrl: info.balanceConsoleUrl };
}

// Keep IDs, endpoints and curated models aligned with Tinybot's built-in presets.
export function builtinProviderInfos(): ProviderInfo[] {
  return [
    { id: DEFAULT_PROVIDER_ID, name: 'DeepSeek', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.deepseek.com', defaultModel: 'deepseek-flash',
      models: ['deepseek-flash', 'deepseek-v4-pro'], apiKeyUrl: 'https://platform.deepseek.com/' },
    { id: 'dashscope', name: t("DashScope · 阿里云百炼"), protocol: 'chat-completions',
      defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1', defaultModel: 'qwen-plus',
      models: ['qwen-plus', 'qwen-max', 'qwen-turbo'],
      apiKeyUrl: 'https://bailian.console.aliyun.com/cn-beijing?tab=model',
      description: t("默认连接北京地域；其他地域或 Coding Plan 请填写对应的服务地址和密钥。") },
    { id: 'openai', name: 'OpenAI', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.openai.com/v1', defaultModel: 'gpt-4.1', models: ['gpt-4.1'],
      apiKeyUrl: 'https://platform.openai.com/api-keys' },
    { id: 'zai', name: t("Z.ai · 智谱"), protocol: 'chat-completions',
      defaultBaseUrl: 'https://open.bigmodel.cn/api/paas/v4', defaultModel: 'glm-5.3',
      models: ['glm-5.3', 'glm-5.3-flash', 'glm-5.2'],
      apiKeyUrl: 'https://bigmodel.cn/usercenter/proj-mgmt/apikeys',
      description: t("默认连接智谱通用 API；国际站或 Coding Plan 请填写对应的服务地址和密钥。") },
    { id: 'kimi', name: 'Kimi', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.moonshot.cn/v1', defaultModel: 'kimi-k3.1-pro',
      models: ['kimi-k3.1-pro', 'kimi-k3'], apiKeyUrl: 'https://platform.kimi.com/console/api-keys' },
    { id: 'minimax', name: 'MiniMax', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.minimax.cn/v1', defaultModel: 'MiniMax-M3.1-Flash',
      models: ['MiniMax-M3.1-Flash'], apiKeyUrl: 'https://platform.minimax.cn/console/keys' },
    { id: 'mimo', name: 'Xiaomi MiMo', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.xiaomimimo.com/v1', defaultModel: 'mimo-v2.6-flash',
      models: ['mimo-v2.6-flash', 'mimo-v2.6-pro'], apiKeyUrl: 'https://platform.xiaomimimo.com/' },
    { id: 'volcengine', name: t("火山引擎 · 方舟"), protocol: 'chat-completions',
      defaultBaseUrl: 'https://ark.cn-beijing.volces.com/api/v3', defaultModel: 'doubao-seed-2-1-lite-260915',
      models: ['doubao-seed-2-1-lite-260915', 'doubao-seed-2-1-pro-260915'],
      apiKeyUrl: 'https://ark.volcengine.com/region:cn-beijing/apikey',
      description: t("请先在方舟控制台开通模型服务。若使用自定义推理接入点，可将模型名称改为接入点 ID。") },
    { id: 'ollama', name: 'Ollama', protocol: 'chat-completions', defaultBaseUrl: '', defaultModel: '', models: [],
      noApiKey: true, endpointPlaceholder: 'http://192.168.1.100:11434/v1',
      description: t("填写手机可访问的 Ollama 服务器地址和已安装的模型名称。127.0.0.1 指手机自身。HTTP 未加密，请在可信网络中使用。") },
    { id: LEGACY_PROVIDER_ID, name: t("自定义兼容服务"), protocol: 'chat-completions',
      defaultBaseUrl: '', defaultModel: '', models: [] },
    { id: 'openai-responses', name: 'OpenAI Responses', protocol: 'responses',
      defaultBaseUrl: 'https://api.openai.com/v1', defaultModel: 'gpt-4.1', models: ['gpt-4.1'],
      apiKeyUrl: 'https://platform.openai.com/api-keys' },
    { id: 'google', name: 'Google Gemini', protocol: 'gemini',
      defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta', defaultModel: '', models: [],
      apiKeyUrl: 'https://aistudio.google.com/apikey' },
    { id: 'anthropic', name: 'Anthropic', protocol: 'anthropic-messages', promptCaching: true,
      defaultBaseUrl: 'https://api.anthropic.com/v1', defaultModel: '', models: [],
      apiKeyUrl: 'https://platform.claude.com/settings/keys' },
    { id: 'openrouter', name: 'OpenRouter', channel: 'gateway', protocol: 'chat-completions',
      defaultBaseUrl: OPENROUTER_URL, defaultModel: 'deepseek/deepseek-v4.1-flash',
      models: ['deepseek/deepseek-v4.1-flash', 'openai/gpt-5-mini', 'moonshotai/kimi-k3.1-pro'],
      apiKeyUrl: 'https://openrouter.ai/settings/keys' },
    { id: 'siliconflow', name: t('SiliconFlow · 硅基流动'), channel: 'gateway', protocol: 'chat-completions',
      defaultBaseUrl: 'https://api.siliconflow.cn/v1', defaultModel: 'deepseek-ai/DeepSeek-V4-Flash',
      models: ['deepseek-ai/DeepSeek-V4-Flash', 'deepseek-ai/DeepSeek-V4-Pro', 'Qwen/Qwen3-Coder-480B-A35B-Instruct'],
      apiKeyUrl: 'https://cloud.siliconflow.cn/account/ak', balanceConsoleUrl: 'https://cloud.siliconflow.cn/' },
    { id: 'vercel', name: 'Vercel AI Gateway', channel: 'gateway', protocol: 'chat-completions',
      defaultBaseUrl: VERCEL_GATEWAY_URL, defaultModel: 'openai/gpt-5-mini',
      models: ['openai/gpt-5-mini', 'deepseek/deepseek-v4.1-flash', 'moonshotai/kimi-k3.1-pro'],
      apiKeyUrl: 'https://vercel.com/~/ai-gateway/api-keys' },
    { id: 'opencode-go', name: 'OpenCode Go', channel: 'subscription', protocol: 'chat-completions',
      defaultBaseUrl: OPENCODE_GO_URL, defaultModel: 'glm-5.3-flash',
      models: ['glm-5.3-flash', 'kimi-k3', 'deepseek-v4.1-flash'], apiKeyUrl: 'https://opencode.ai/console',
      description: t('请使用已订阅 Go 的工作区密钥。Go 面向编程任务，可用模型受工作区隐私设置影响。') },
    { id: 'command-code', name: 'Command Code', channel: 'subscription', protocol: 'chat-completions',
      defaultBaseUrl: COMMAND_CODE_URL, defaultModel: 'deepseek/deepseek-v4.1-flash',
      models: ['deepseek/deepseek-v4.1-flash', 'deepseek/deepseek-v4-pro', 'z-ai/glm-5.3-flash'],
      apiKeyUrl: 'https://commandcode.ai/settings/keys',
      description: t('请使用支持 API 的 Command Code 套餐或按量余额。Go 套餐不含 API 权限。') },
    { id: 'opendesign', name: 'OpenDesign', channel: 'subscription', protocol: 'chat-completions',
      defaultBaseUrl: 'https://amr-link.open-design.ai/v1', defaultModel: 'deepseek-v4.1-flash',
      models: ['deepseek-v4.1-flash'], apiKeyUrl: 'https://open-design.ai/cloud/api-keys',
      balanceConsoleUrl: 'https://open-design.ai/cloud/usage-records',
      description: t('API 与 OpenDesign 应用共用工作区额度。可用模型请查看控制台。') }
  ];
}

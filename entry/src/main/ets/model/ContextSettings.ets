import { t } from './I18n';
import { ModelConfig } from './Conversation';
import { ModelLimits } from './ModelMetadata';

export const DEFAULT_CONTEXT_WINDOW: number = 200000;
// Tinybot desktop: src-tauri/src/agent/provider/model-defaults.json.
const MILLION_TOKEN_MODELS: string[] = ['deepseek-flash', 'deepseek-v4-flash', 'deepseek-v4-flash-vision-exp',
  'deepseek-v4-pro', 'glm-5.3', 'glm-5.3-flash'];
// Used only when neither the model nor its service has an explicit override.
export function defaultContextWindow(model: string): number {
  return MILLION_TOKEN_MODELS.includes(model.trim().toLowerCase()) ? 1000000 : DEFAULT_CONTEXT_WINDOW;
}
// pi coding-agent compaction defaults. Small windows retain usable input space.
export const DEFAULT_CONTEXT_RESERVE: number = 16384;
export const DEFAULT_KEEP_RECENT: number = 20000;
export const SUMMARY_MAX_TOKENS: number = 4096;
export function contextInputBudget(window: number, outputLimit: number = DEFAULT_CONTEXT_RESERVE): number {
  return window - Math.min(DEFAULT_CONTEXT_RESERVE, Math.floor(window / 2), outputLimit);
}

export interface ResolvedContextWindow {
  window: number;
  estimated: boolean;
}

export function resolveContextWindow(model: string, override?: number, limits?: ModelLimits): ResolvedContextWindow {
  const known = override ?? limits?.contextWindow ?? limits?.maxInputTokens;
  return { window: known ?? defaultContextWindow(model), estimated: known === undefined };
}

export interface ContextSettings extends ResolvedContextWindow {
  inputBudget: number;
  autoCompact: boolean;
  keepRecent: number;
}

export function contextSettings(config: ModelConfig, outputReserve: number = DEFAULT_CONTEXT_RESERVE): ContextSettings {
  const override = config.contextWindow;
  const limits = config.modelLimits;
  const resolved = resolveContextWindow(config.model, override, limits);
  const window = resolved.window;
  const autoCompact = config.autoCompact === undefined ? true : config.autoCompact;
  if ((override !== undefined && (!Number.isInteger(override) || override < 8192 || override > 2000000)) ||
    typeof autoCompact !== 'boolean') {
    throw new Error(t("上下文窗口必须是 8192 至 2000000 的整数，自动压缩设置必须是布尔值。"));
  }
  let inputBudget = contextInputBudget(window, outputReserve);
  if (override === undefined && limits) {
    const input = limits.maxInputTokens;
    if (limits.contextWindow === undefined && input !== undefined) { inputBudget = input; }
    else { inputBudget = Math.min(input ?? window, contextInputBudget(window, Math.min(outputReserve, limits.maxOutputTokens ?? outputReserve))); }
  }
  const inputWindow = override === undefined ? Math.min(window, limits?.maxInputTokens ?? window) : window;
  return { window: window, estimated: resolved.estimated, inputBudget: inputBudget, autoCompact: autoCompact,
    keepRecent: Math.min(DEFAULT_KEEP_RECENT, Math.floor(inputWindow / 4)) };
}

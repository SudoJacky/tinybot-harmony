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
export const DEFAULT_COMPACT_PERCENT: number = 75;
export const DEFAULT_KEEP_RECENT: number = 20000;
export const SUMMARY_MAX_TOKENS: number = 65536;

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
  compactThreshold: number;
  summaryMaxTokens: number;
  autoCompact: boolean;
  keepRecent: number;
}

export function contextSettings(config: ModelConfig, outputReserve: number = 0): ContextSettings {
  const override = config.contextWindow;
  const limits = config.modelLimits;
  const resolved = resolveContextWindow(config.model, override, limits);
  const window = resolved.window;
  const autoCompact = config.autoCompact === undefined ? true : config.autoCompact;
  if ((override !== undefined && (!Number.isInteger(override) || override < 8192 || override > 2000000)) ||
    typeof autoCompact !== 'boolean') {
    throw new Error(t("上下文窗口必须是 8192 至 2000000 的整数，自动压缩设置必须是布尔值。"));
  }
  const inputWindow = override === undefined ? Math.min(window, limits?.maxInputTokens ?? window) : window;
  // Only callers with an explicit output reservation (e.g. memory extraction) need it deducted.
  const inputOnly = override === undefined && limits?.contextWindow === undefined && limits?.maxInputTokens !== undefined;
  const reserve = inputOnly ? 0 : Math.min(outputReserve, limits?.maxOutputTokens ?? outputReserve, Math.floor(window / 2));
  const inputBudget = Math.min(inputWindow, window - reserve);
  return { window: window, estimated: resolved.estimated, inputBudget: inputBudget, autoCompact: autoCompact,
    compactThreshold: Math.min(Math.ceil(window * DEFAULT_COMPACT_PERCENT / 100), inputBudget),
    summaryMaxTokens: Math.min(SUMMARY_MAX_TOKENS, limits?.maxOutputTokens ?? SUMMARY_MAX_TOKENS),
    keepRecent: Math.min(DEFAULT_KEEP_RECENT, Math.floor(inputWindow / 4)) };
}

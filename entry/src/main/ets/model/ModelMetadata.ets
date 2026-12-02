export interface ModelLimits {
  contextWindow?: number;
  maxInputTokens?: number;
  maxOutputTokens?: number;
}

export interface ListedModel {
  id: string;
  limits?: ModelLimits;
}

function tokenLimit(value: number | null | undefined): number | undefined {
  return typeof value === 'number' && Number.isSafeInteger(value) && value > 0 ? value : undefined;
}

export function modelLimits(context: number | null | undefined, input: number | null | undefined,
  output: number | null | undefined): ModelLimits | undefined {
  const contextWindow = tokenLimit(context);
  const maxInputTokens = tokenLimit(input);
  const maxOutputTokens = tokenLimit(output);
  if (contextWindow === undefined && maxInputTokens === undefined && maxOutputTokens === undefined) { return undefined; }
  return { contextWindow: contextWindow, maxInputTokens: maxInputTokens, maxOutputTokens: maxOutputTokens };
}

export function mergeReportedLimits(latest?: ModelLimits, previous?: ModelLimits): ModelLimits | undefined {
  if (!latest || !previous) { return latest ?? previous; }
  // Use older fields only while they remain compatible with the freshly reported limits.
  const previousWindow = previous.contextWindow;
  const largestLimit = Math.max(latest.maxInputTokens ?? 0, latest.maxOutputTokens ?? 0);
  const context = latest.contextWindow ?? (previousWindow !== undefined && previousWindow >= largestLimit ? previousWindow : undefined);
  const previousInput = previous.maxInputTokens;
  const previousOutput = previous.maxOutputTokens;
  return modelLimits(context, latest.maxInputTokens ??
    (context === undefined || (previousInput ?? 0) <= context ? previousInput : undefined), latest.maxOutputTokens ??
    (context === undefined || (previousOutput ?? 0) <= context ? previousOutput : undefined));
}

export function mergeModelLimits(reported?: ModelLimits, catalog?: ModelLimits): ModelLimits | undefined {
  // A reported input cap already defines the request budget for APIs with separate input and output limits.
  if (reported?.maxInputTokens !== undefined && reported.contextWindow === undefined && catalog) {
    return mergeReportedLimits(reported, modelLimits(undefined, catalog.maxInputTokens, catalog.maxOutputTokens));
  }
  return mergeReportedLimits(reported, catalog);
}

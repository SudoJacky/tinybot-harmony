import { t } from './I18n';

export interface ModelLimits {
  contextWindow?: number;
  maxInputTokens?: number;
  maxOutputTokens?: number;
}

export interface ModelMedia {
  textInput?: boolean;
  imageInput?: boolean;
  textOutput?: boolean;
  imageOutput?: boolean;
}

export interface ListedModel {
  id: string;
  limits?: ModelLimits;
  media?: ModelMedia;
}

function mediaValue(value?: boolean): boolean | undefined {
  return typeof value === 'boolean' ? value : undefined;
}

export function modelMedia(textInput?: boolean, imageInput?: boolean, textOutput?: boolean, imageOutput?: boolean): ModelMedia | undefined {
  const inputText = mediaValue(textInput);
  const inputImage = mediaValue(imageInput);
  const outputText = mediaValue(textOutput);
  const outputImage = mediaValue(imageOutput);
  if (inputText === undefined && inputImage === undefined && outputText === undefined && outputImage === undefined) { return undefined; }
  return { textInput: inputText, imageInput: inputImage, textOutput: outputText, imageOutput: outputImage };
}

export function modalityIncludes(values: string[] | undefined, type: string): boolean | undefined {
  if (!Array.isArray(values) || values.length === 0 || values.some((value: string) => typeof value !== 'string' || !value.trim())) {
    return undefined;
  }
  return values.some((value: string) => value === type || value.startsWith(type + '/'));
}

export function mergeModelMedia(primary?: ModelMedia, secondary?: ModelMedia): ModelMedia | undefined {
  if (!primary || !secondary) { return primary ?? secondary; }
  return modelMedia(primary.textInput ?? secondary.textInput, primary.imageInput ?? secondary.imageInput,
    primary.textOutput ?? secondary.textOutput, primary.imageOutput ?? secondary.imageOutput);
}

function mediaSideDescription(text?: boolean, image?: boolean): string {
  if (text === true && image === true) { return t('文本和图片'); }
  if (text === true) { return t('文本'); }
  if (image === true) { return t('图片'); }
  return t('未知');
}

export function modelMediaDescription(media?: ModelMedia): string {
  if (!media || !(media.textInput || media.imageInput || media.textOutput || media.imageOutput)) { return ''; }
  return t('模型输入 {0}，输出 {1}', [mediaSideDescription(media.textInput, media.imageInput),
    mediaSideDescription(media.textOutput, media.imageOutput)]);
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

import { t } from './I18n';
export const MEMORY_DRAFT_LIMIT: number = 200;
export const MEMORY_DRAFT_COUNT: number = 5;

export function memoryKey(text: string): string { return text.trim().replace(/\s+/g, ' ').toLocaleLowerCase(); }

export function validateMemorySuggestions(items: string[]): string[] {
  if (!Array.isArray(items) || items.length > MEMORY_DRAFT_COUNT ||
    items.some((item) => typeof item !== 'string' || !item.trim() || item.trim().length > MEMORY_DRAFT_LIMIT)) {
    throw new Error(t("每次最多保存 5 条记忆，每条需为 1–200 字符。"));
  }
  const keys = new Set<string>();
  return items.map((item) => item.trim()).filter((item) => {
    const key = memoryKey(item); if (keys.has(key)) { return false; } keys.add(key); return true;
  });
}

export function parseMemorySuggestions(text: string): string[] {
  const json = text.trim().replace(/^```(?:json)?\s*|\s*```$/g, '');
  let items: string[];
  try { items = JSON.parse(json) as string[]; }
  catch (error) {
    if (!(error instanceof SyntaxError)) { throw error as Error; }
    // Native parser messages may quote the model response.
    throw new Error(t('模型返回的记忆格式有误，未保存。'));
  }
  if (!Array.isArray(items) || items.some((item) => typeof item !== 'string')) {
    throw new Error(t('模型返回的记忆格式有误，未保存。'));
  }
  return validateMemorySuggestions(items);
}

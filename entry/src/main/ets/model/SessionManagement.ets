import { t } from './I18n';
import { MessageData } from './Conversation';

export function threadTitle(value: string): string {
  const title = value.trim();
  if (title.length === 0 || title.length > 80) { throw new Error(t("对话名称需要 1 至 80 个字符。")); }
  return title;
}

export interface ThreadSearchMatch { messageId: string; excerpt: string; titleOnly?: boolean; }

export function searchExcerpt(content: string, needle: string): string | undefined {
  const offset = needle ? content.toLocaleLowerCase().indexOf(needle) : 0;
  if (offset < 0) { return undefined; }
  let start = Math.max(0, offset - 18);
  let end = Math.min(content.length, offset + 60);
  if (start > 0 && content.charCodeAt(start) >= 0xdc00 && content.charCodeAt(start) <= 0xdfff) { start--; }
  if (content.charCodeAt(end) >= 0xdc00 && content.charCodeAt(end) <= 0xdfff) { end--; }
  return (start > 0 ? '…' : '') + content.slice(start, end).replace(/\s+/g, ' ').trim();
}

export function searchMessages(messages: MessageData[], needle: string): ThreadSearchMatch | undefined {
  let steering = false;
  for (const message of messages) {
    const excerpt = searchExcerpt(message.content, needle);
    if (excerpt !== undefined) { return { messageId: message.id, excerpt: excerpt }; }
    steering = steering || (message.steps || []).some((step) => step.steering?.text.toLocaleLowerCase().includes(needle));
  }
  return steering ? { messageId: '', excerpt: '' } : undefined;
}

export function compareThreadOrder(leftPinned: boolean, leftAt: number, rightPinned: boolean, rightAt: number): number {
  const pinned = Number(rightPinned) - Number(leftPinned);
  return pinned !== 0 ? pinned : rightAt - leftAt;
}

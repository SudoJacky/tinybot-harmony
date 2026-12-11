import { t } from './I18n';
import { MessageData, ThreadData } from './Conversation';
import { PendingInput } from './PendingInput';

export function threadTitle(value: string): string {
  const title = value.trim();
  if (title.length === 0 || title.length > 80) { throw new Error(t("对话名称需要 1 至 80 个字符。")); }
  return title;
}

export interface ThreadSearchMatch { messageId: string; excerpt: string; titleOnly?: boolean; }

export function searchMessages(messages: MessageData[], needle: string): ThreadSearchMatch | undefined {
  let steering = false;
  for (const message of messages) {
    const content = message.content;
    const offset = content.toLocaleLowerCase().indexOf(needle);
    if (offset >= 0) {
      const start = Math.max(0, offset - 18);
      return { messageId: message.id, excerpt: (start ? '…' : '') + content.slice(start, offset + 60).replace(/\s+/g, ' ').trim() };
    }
    steering = steering || (message.steps || []).some((step) => step.steering?.text.toLocaleLowerCase().includes(needle));
  }
  return steering ? { messageId: '', excerpt: '' } : undefined;
}

export function searchThread(title: string, messages: MessageData[], pending: PendingInput[], needle: string): ThreadSearchMatch | undefined {
  // A title hit qualifies before a row needs its message excerpt.
  if (title.toLocaleLowerCase().includes(needle)) { return { messageId: '', excerpt: '', titleOnly: true }; }
  const match = searchMessages(messages, needle);
  if (match) { return match; }
  return pending.some((input) => input.text.toLocaleLowerCase().includes(needle)) ? { messageId: '', excerpt: '' } : undefined;
}

export function compareThreadOrder(leftPinned: boolean, leftAt: number, rightPinned: boolean, rightAt: number): number {
  const pinned = Number(rightPinned) - Number(leftPinned);
  return pinned !== 0 ? pinned : rightAt - leftAt;
}

export function matchingThreads(threads: ThreadData[], query: string, archived: boolean): ThreadData[] {
  const needle = query.trim().toLocaleLowerCase();
  return threads.filter((thread: ThreadData) => thread.sideChatContext === undefined && thread.subagent === undefined && (thread.archived === true) === archived &&
    (!needle || searchThread(thread.title, thread.messages, thread.pendingInputs || [], needle) !== undefined))
    .sort((left, right) => compareThreadOrder(left.pinned === true, left.updatedAt, right.pinned === true, right.updatedAt));
}

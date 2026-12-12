import { MessageData } from './Conversation';
import { t } from './I18n';
import { MarkdownSpan } from './Markdown';

export interface ConversationEntry {
  id: string;
  turn: number;
  question: boolean;
  before: string;
  match: string;
  after: string;
}

// Keep snippets small even for pasted documents. Never split a UTF-16 surrogate pair.
function boundary(text: string, offset: number): number {
  const code = text.charCodeAt(offset);
  return code >= 0xdc00 && code <= 0xdfff ? offset - 1 : offset;
}

function literal(needle: string, flags: string): RegExp {
  return new RegExp(needle.replace(/[.*+?^$()|[\]\\]/g, '\\$&'), flags);
}

function excerpt(text: string, question: boolean): string {
  const visible = question ? text : text.replace(/(^|\n)\s*(?:#{1,6} |>\s*|[-*]\s+)/g, ' ')
    .replace(/\*\*|~~/g, '').replace(/(?:\s*\|)+\s*/g, ' · ');
  return visible.replace(/\s+/g, ' ');
}

// A literal match can straddle a link, emphasis or a syntax token. Split only
// the affected spans, retaining style, URL and exact text for copy/selection.
export function markMatches(spans: MarkdownSpan[], query: string): MarkdownSpan[] {
  if (!query || !spans.length) { return spans; }
  const text = spans.map((span) => span.text).join('');
  const pattern = literal(query, 'giu');
  let match = pattern.exec(text);
  if (!match) { return spans; }
  const result: MarkdownSpan[] = [];
  let offset = 0;
  let hits = 0;
  for (const span of spans) {
    const end = offset + span.text.length;
    if (!match || match.index >= end) {
      result.push(span);
    } else {
      let start = offset;
      while (start < end) {
        const marked = match !== null && match.index <= start;
        const next = !match ? end : Math.min(end, marked ? pattern.lastIndex : match.index);
        result.push({ text: text.slice(start, next), kind: span.kind, url: span.url, marked });
        start = next;
        // Bound the number of extra native Span nodes for a large pasted document.
        if (marked && start === pattern.lastIndex) { match = ++hits < 80 ? pattern.exec(text) : null; }
      }
    }
    offset = end;
  }
  return result;
}

function entry(id: string, turn: number, question: boolean, text: string, pattern?: RegExp): ConversationEntry | undefined {
  const hit = pattern?.exec(text);
  if (pattern && !hit) { return undefined; }
  const offset = hit?.index ?? 0;
  const start = boundary(text, Math.max(0, offset - 14));
  const end = boundary(text, Math.min(text.length, offset + 88));
  const matchEnd = Math.min(end, offset + (hit?.[0].length ?? 0));
  return {
    id, turn, question,
    before: (start ? '…' : '') + excerpt(text.slice(start, offset), question).trimStart(),
    match: text.slice(offset, matchEnd).replace(/\s+/g, ' '),
    after: excerpt(text.slice(matchEnd, end), question).trimEnd() + (end < text.length ? '…' : '')
  };
}

// One destination per visible message, in transcript order. Hidden prompts, tool output,
// chain of thought and inactive versions must never appear in the outline or its search.
export function conversationEntries(messages: MessageData[], query: string): ConversationEntry[] {
  const needle = query.trim();
  const pattern = needle ? literal(needle, 'iu') : undefined;
  const results: ConversationEntry[] = [];
  let turn = 0;
  for (const message of messages) {
    const question = message.role === 'user';
    if (question) { turn++; }
    if (!question && (!pattern || message.role !== 'assistant')) { continue; }
    let result = message.content.trim() ? entry(message.id, turn, question, message.content, pattern) : undefined;
    if (question && !result) {
      const names = (message.attachments || []).map((file) => file.name)
        .concat((message.references || []).map((ref) => ref.title), (message.annotations || []).map((note) => note.path));
      if (names.length || !pattern) {
        result = entry(message.id, turn, true, names.join(' · ') || t('附件'), pattern);
      }
    }
    if (!question && !result) {
      for (const step of message.steps || []) {
        if (!step.steering?.text) { continue; }
        result = entry(message.id, turn, true, step.steering.text, pattern);
        if (result) { break; }
      }
    }
    if (result) { results.push(result); }
  }
  return results;
}

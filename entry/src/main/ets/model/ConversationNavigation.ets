import { MessageData } from './Conversation';
import { t } from './I18n';
import { MarkdownSpan } from './Markdown';
import { MemoryEntry } from './Productivity';

export interface ConversationEntry {
  id: string;
  turn: number;
  question: boolean;
  before: string;
  match: string;
  after: string;
  memory?: MemoryEntry;
}

export interface ConversationMemory {
  id: string;
  turn: number;
  question: boolean;
  memory: MemoryEntry;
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

export function matchOffset(text: string, query: string): number {
  return query ? literal(query, 'iu').exec(text)?.index ?? -1 : -1;
}

// Keep syntax highlighting bounded even if the first match is deep into a pasted file.
export function codePreviewStart(text: string, query: string, lines: number, limit: number): number {
  if (lines <= limit) { return 0; }
  const hit = matchOffset(text, query);
  if (hit < 0) { return 0; }
  let line = 0;
  for (let at = text.indexOf('\n'); at >= 0 && at < hit; at = text.indexOf('\n', at + 1)) { line++; }
  return line < limit ? 0 : Math.min(lines - limit, line - Math.floor(limit / 2));
}

export function conversationExcerpt(content: string): string {
  return excerpt(content.slice(0, boundary(content, 220)), false).trim();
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

// Resolve the visible branch once, then search only the saved texts. Multiple notes
// may share a single source message. A hidden alternative is never a destination.
export function memorySources(messages: MessageData[], memories: MemoryEntry[]): ConversationMemory[] {
  if (!memories.length) { return []; }
  const bySource = new Map<string, MemoryEntry[]>();
  for (const memory of memories) {
    if (!memory.sourceMessageId) { continue; }
    const rows = bySource.get(memory.sourceMessageId) || [];
    rows.push(memory);
    bySource.set(memory.sourceMessageId, rows);
  }
  const result: ConversationMemory[] = [];
  let turn = 0;
  for (const message of messages) {
    const question = message.role === 'user';
    if (question) { turn++; }
    else if (message.role !== 'assistant') { continue; }
    const group = bySource.get(message.id);
    if (!group) { continue; }
    for (const memory of group.sort((a, b) => a.updatedAt - b.updatedAt)) {
      result.push({ id: message.id, turn, question, memory });
    }
  }
  return result;
}

export function memoryPattern(query: string): RegExp | undefined {
  const needle = query.trim();
  return needle ? literal(needle, 'iu') : undefined;
}

export function memoryExcerpt(memory: MemoryEntry, query: string): ConversationEntry | undefined {
  const pattern = memoryPattern(query);
  return pattern ? entry(memory.id, 0, true, memory.content, pattern) : undefined;
}

export function memoryEntries(sources: ConversationMemory[], query: string): ConversationEntry[] {
  const pattern = memoryPattern(query);
  const rows: ConversationEntry[] = [];
  for (const source of sources) {
    const row = entry(source.id, source.turn, true, source.memory.content, pattern);
    if (!row) { continue; }
    row.question = source.question;
    row.memory = source.memory;
    rows.push(row);
  }
  return rows;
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

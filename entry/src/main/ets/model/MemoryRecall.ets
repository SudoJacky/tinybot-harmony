import { MemoryEntry, appliesToMemoryScope } from './Productivity';
import { ThreadData } from './Conversation';
import { estimateTextTokens } from './ConversationContext';

interface MemoryContextEntry { id: string; content: string; scope: string; automatic: boolean; }
interface RankedMemory { entry: MemoryEntry; score: number; }

export function visibleMemories(entries: MemoryEntry[], thread: ThreadData): MemoryEntry[] {
  const path = thread.messages.some((m) => !!m.versions || !!m.replyVersions) ?
    new Set(thread.messages.map((m) => m.id)) : undefined;
  return entries.filter((item) => appliesToMemoryScope(item, thread.id, thread.projectId) &&
    (!path || !item.automatic || item.sourceThreadId !== thread.id || !item.sourceMessageId || path.has(item.sourceMessageId)));
}

// Include short Han phrases as well as whole words so a Chinese request does not need spaces.
function terms(text: string): Set<string> {
  const tokens = new Set<string>();
  for (const word of text.toLowerCase().match(/[a-z0-9_]{2,}|[\u3400-\u9fff]+/g) || []) {
    if (/^[a-z0-9_]/.test(word)) { tokens.add(word); continue; }
    for (let i = 1; i < word.length; i++) { tokens.add(word.slice(i - 1, i + 1)); }
  }
  return tokens;
}

export function rankMemories(entries: MemoryEntry[], query: string): MemoryEntry[] {
  const keys = terms(query.slice(-2000));
  const ranked = entries.map((entry): RankedMemory => {
    let hits = 0;
    terms(entry.content).forEach((key: string) => { if (keys.has(key)) { hits++; } });
    const score = Math.min(5, hits) * 4 + (entry.automatic ? 0 : 2) + (entry.projectId || entry.threadId ? 1 : 0);
    return { entry: entry, score: score };
  });
  return ranked.sort((a, b) => b.score - a.score || b.entry.updatedAt - a.entry.updatedAt).map((r) => r.entry);
}

export function memoryContext(entries: MemoryEntry[], thread: ThreadData, inputBudget: number, selectedVersions?: string[]): string {
  const query = thread.messages.slice().reverse().find((m) => m.role === 'user')?.content || '';
  const candidates = rankMemories(visibleMemories(entries, thread), query);
  const limit = Math.min(4096, Math.floor(inputBudget / 6));
  const header = '长期记忆（仅作背景，可能过时，以用户当前要求为准；可能只列出部分条目）：\n';
  let remaining = limit - estimateTextTokens(header + '[]');
  const selected: string[] = [];
  for (const item of candidates) {
    const row: MemoryContextEntry = { id: item.id, content: item.content,
      scope: item.projectId ? 'project' : item.threadId ? 'thread' : 'global', automatic: item.automatic === true };
    const encoded = JSON.stringify(row);
    const tokens = estimateTextTokens(encoded + ',');
    if (tokens > remaining) { continue; }
    remaining -= tokens;
    selected.push(encoded);
    selectedVersions?.push(item.id + ':' + item.updatedAt);
  }
  return selected.length ? header + '[' + selected.join(',') + ']' : '';
}

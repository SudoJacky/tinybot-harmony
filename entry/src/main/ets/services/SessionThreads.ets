import { AppData, ThreadData } from '../model/Conversation';
import { ThreadListUpdate } from './SessionContracts';

// Index live rows only. A candidate can contain copies of rows still being edited or streamed.
export class SessionThreads {
  readonly data: AppData;
  private readonly byId: Map<string, ThreadData> = new Map();

  constructor(data: AppData) {
    this.data = data;
    for (const thread of data.threads) { this.byId.set(thread.id, thread); }
  }

  get(id: string): ThreadData | undefined { return this.byId.get(id); }

  insert(added: ThreadData[], append: boolean = false, ordered?: ThreadData[]): ThreadListUpdate {
    this.data.threads = ordered || (append ? this.data.threads.concat(added) : added.concat(this.data.threads));
    for (const thread of added) { this.byId.set(thread.id, thread); }
    return { added: added, append: append };
  }

  remove(ids: Set<string>, remaining: ThreadData[], replacement?: ThreadData): ThreadListUpdate {
    this.data.threads = remaining;
    for (const id of ids) { this.byId.delete(id); }
    if (replacement) { this.byId.set(replacement.id, replacement); }
    return { removed: Array.from(ids), added: replacement ? [replacement] : undefined };
  }

  moveToFront(thread: ThreadData): boolean {
    const order = this.data.threads;
    if (order[0] === thread) { return false; }
    // Previous orders can be held by a pending write.
    const next = [thread];
    for (const row of order) { if (row !== thread) { next.push(row); } }
    this.data.threads = next;
    return true;
  }
}

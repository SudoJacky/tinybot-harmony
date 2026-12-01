import { AppData, MessageData, ThreadData, TurnVersions } from './Conversation';
import { ThreadCheckpoint } from '../services/SessionContracts';

export interface CapturedConversation { header: string; threads: Map<string, string>; }
export interface CapturedRecords { header: string; threads: Map<string, CapturedThread>; }

// Encode metadata without walking the excluded message or thread collection.
function metadataJson(record: Object, excluded: string): string {
  const fields = record as Record<string, Object>;
  const parts: string[] = [];
  for (const key of Object.keys(fields)) {
    if (key === excluded) { continue; }
    const text = JSON.stringify(fields[key]);
    if (text !== undefined) { parts.push(JSON.stringify(key) + ':' + text); }
  }
  return '{' + parts.join(',') + '}';
}

interface MessageSource { message: MessageData; replyVersions?: TurnVersions; }

export class CapturedThread {
  readonly metadata: string;
  readonly messages: Map<string, string> = new Map<string, string>();
  private sources: Map<string, MessageSource> = new Map<string, MessageSource>();
  private fullText?: string;

  constructor(thread: ThreadData, previous?: CapturedThread, checkpoint?: ThreadCheckpoint) {
    this.metadata = metadataJson(thread, 'messages');
    for (const message of thread.messages) {
      if (this.messages.has(message.id)) { throw new Error('Duplicate message ID in conversation'); }
      const source = previous?.sources.get(message.id);
      const cached = checkpoint?.threadId === thread.id && checkpoint.messageId !== message.id &&
        source?.message === message && source.replyVersions === message.replyVersions ? previous?.messages.get(message.id) : undefined;
      this.messages.set(message.id, cached ?? JSON.stringify(message));
      this.sources.set(message.id, { message: message, replyVersions: message.replyVersions });
    }
  }

  // Only the legacy JSON file store needs a contiguous transcript.
  json(): string {
    if (this.fullText === undefined) {
      this.fullText = this.metadata.slice(0, -1) + ',"messages":[' + Array.from(this.messages.values()).join(',') + ']}';
    }
    return this.fullText;
  }
}

export class ConversationCapture {
  private captured: Map<string, CapturedThread> = new Map<string, CapturedThread>();
  clear(): void { this.captured.clear(); }

  captureRecords(data: AppData, changedThreadIds?: string[], checkpoint?: ThreadCheckpoint): CapturedRecords {
    const changed = changedThreadIds === undefined ? undefined : new Set(changedThreadIds);
    const threads = new Map<string, CapturedThread>();
    for (const thread of data.threads) {
      const previous = this.captured.get(thread.id);
      threads.set(thread.id, previous && changed && !changed.has(thread.id) ? previous :
        new CapturedThread(thread, previous, checkpoint));
    }
    this.captured = threads;
    const header = metadataJson(data, 'threads').slice(0, -1) + ',"threads":[]}';
    return { header: header, threads: threads };
  }

  capture(data: AppData, changedThreadIds?: string[], checkpoint?: ThreadCheckpoint): CapturedConversation {
    const snapshot = this.captureRecords(data, changedThreadIds, checkpoint);
    const threads = new Map<string, string>();
    snapshot.threads.forEach((thread, id) => { threads.set(id, thread.json()); });
    return { header: snapshot.header, threads: threads };
  }
}

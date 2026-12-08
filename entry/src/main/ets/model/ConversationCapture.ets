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

export function copyThreadForMetadataSave(thread: ThreadData): ThreadData {
  const copy = JSON.parse(metadataJson(thread, 'messages')) as ThreadData;
  copy.messages = thread.messages;
  return copy;
}

interface MessageSource { message: MessageData; replyVersions?: TurnVersions; }

export class CapturedThread {
  readonly metadata: string;
  readonly messages: Map<string, string>;
  private sources: Map<string, MessageSource>;
  private sourceMessages: MessageData[];
  private fullText?: string;

  constructor(thread: ThreadData, previous?: CapturedThread, checkpoint?: ThreadCheckpoint) {
    this.metadata = metadataJson(thread, 'messages');
    this.sourceMessages = thread.messages;
    // Metadata writes retain the captured transcript. A replaced path must still
    // capture the new membership and any changed version selectors.
    if (previous && checkpoint?.threadId === thread.id && checkpoint.messageId === undefined &&
      previous.sourceMessages === thread.messages && previous.messages.size === thread.messages.length) {
      this.messages = previous.messages;
      this.sources = previous.sources;
      return;
    }
    this.messages = new Map<string, string>();
    this.sources = new Map<string, MessageSource>();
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

  captureRecords(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): CapturedRecords {
    const changed = changedThreadIds === undefined ? undefined : new Set(changedThreadIds);
    const byThread = new Map<string, ThreadCheckpoint>();
    for (const checkpoint of checkpoints || []) { byThread.set(checkpoint.threadId, checkpoint); }
    const threads = new Map<string, CapturedThread>();
    for (const thread of data.threads) {
      const previous = this.captured.get(thread.id);
      threads.set(thread.id, previous && changed && !changed.has(thread.id) ? previous :
        new CapturedThread(thread, previous, byThread.get(thread.id)));
    }
    this.captured = threads;
    const header = metadataJson(data, 'threads').slice(0, -1) + ',"threads":[]}';
    return { header: header, threads: threads };
  }

  capture(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): CapturedConversation {
    const snapshot = this.captureRecords(data, changedThreadIds, checkpoints);
    const threads = new Map<string, string>();
    snapshot.threads.forEach((thread, id) => { threads.set(id, thread.json()); });
    return { header: snapshot.header, threads: threads };
  }
}

import { AppData, DeferredHistory, MessageData, ThreadData, TurnVersions } from './Conversation';
import { hasLegacyTeamHistory } from './TurnVersions';
import { ThreadCheckpoint } from '../services/SessionContracts';

export interface CapturedConversation { header: string; threads: Map<string, string>; }
export interface CapturedRecords { header: string; threads: Map<string, CapturedThread>; }

// Preserve property order and nested fields without walking excluded top-level collections.
export function recordJsonWithout(record: Object, ...excluded: string[]): string {
  const fields = record as Record<string, Object>;
  const parts: string[] = [];
  for (const key of Object.keys(fields)) {
    if (excluded.includes(key)) { continue; }
    const text = JSON.stringify(fields[key]);
    if (text !== undefined) { parts.push(JSON.stringify(key) + ':' + text); }
  }
  return '{' + parts.join(',') + '}';
}

export function copyThreadForMetadataSave(thread: ThreadData): ThreadData {
  const copy = JSON.parse(recordJsonWithout(thread, 'messages')) as ThreadData;
  copy.messages = thread.messages;
  return copy;
}

interface MessageSource { message: MessageData; index: number; replyVersions?: TurnVersions; }
export interface CapturedMessageRow { id: string; text: string; }

export class CapturedThread {
  readonly metadata: string;
  readonly messageIdsJson: string;
  readonly messageCount: number;
  readonly deferredHistory?: DeferredHistory;
  readonly legacyTeams?: boolean;
  private rows: Map<string, string>;
  private override?: CapturedMessageRow;
  private overrideSource?: MessageSource;
  private sources: Map<string, MessageSource>;
  private sourceMessages: MessageData[];
  private fullText?: string;

  constructor(thread: ThreadData, previous?: CapturedThread, checkpoint?: ThreadCheckpoint) {
    this.metadata = recordJsonWithout(thread, 'messages', 'deferredHistory');
    const deferred = thread.deferredHistory;
    this.deferredHistory = deferred ? { count: deferred.count, legacyTeams: deferred.legacyTeams } : undefined;
    this.sourceMessages = thread.messages;
    this.messageCount = thread.messages.length;
    if (previous && checkpoint?.threadId === thread.id && previous.sourceMessages === thread.messages &&
      previous.rows.size === thread.messages.length) {
      const id = checkpoint.messageId;
      const source = id === undefined ? undefined : previous.messageSource(id);
      const message = source ? thread.messages[source.index] : undefined;
      if (id === undefined || (id === message?.id && (!previous.override || previous.override.id === id))) {
        this.legacyTeams = deferred ? deferred.legacyTeams : previous.legacyTeams;
        this.rows = previous.rows;
        this.messageIdsJson = previous.messageIdsJson;
        this.sources = previous.sources;
        this.override = previous.override;
        this.overrideSource = previous.overrideSource;
        if (id !== undefined && message && source) {
          this.override = { id: id, text: JSON.stringify(message) };
          this.overrideSource = { message: message, index: source.index, replyVersions: message.replyVersions };
        }
        return;
      }
    }
    this.legacyTeams = deferred ? deferred.legacyTeams : hasLegacyTeamHistory(thread);
    this.rows = new Map<string, string>();
    this.sources = new Map<string, MessageSource>();
    let index = 0;
    for (const message of thread.messages) {
      if (this.rows.has(message.id)) { throw new Error('Duplicate message ID in conversation'); }
      const source = previous?.messageSource(message.id);
      const cached = checkpoint?.threadId === thread.id && checkpoint.messageId !== message.id &&
        source?.message === message && source.replyVersions === message.replyVersions ? previous?.row(message.id) : undefined;
      this.rows.set(message.id, cached ?? JSON.stringify(message));
      this.sources.set(message.id, { message: message, index: index++, replyVersions: message.replyVersions });
    }
    this.messageIdsJson = JSON.stringify(Array.from(this.rows.keys()));
  }

  private messageSource(id: string): MessageSource | undefined {
    return this.override?.id === id ? this.overrideSource : this.sources.get(id);
  }
  row(id: string): string | undefined { return this.override?.id === id ? this.override.text : this.rows.get(id); }
  get messages(): Map<string, string> {
    if (!this.override) { return this.rows; }
    const materialized = new Map(this.rows);
    materialized.set(this.override.id, this.override.text);
    return materialized;
  }
  sameRows(previous?: CapturedThread): boolean { return this.rows === previous?.rows && this.override === previous?.override; }
  changedRow(previous?: CapturedThread): CapturedMessageRow | undefined {
    if (this.rows !== previous?.rows || !this.override || (previous.override && previous.override.id !== this.override.id)) {
      return undefined;
    }
    return this.override;
  }

  // Only the legacy JSON file store needs a contiguous transcript.
  json(): string {
    if (this.deferredHistory) { throw new Error('Cannot serialize unloaded conversation history'); }
    if (this.fullText === undefined) {
      this.fullText = this.metadata.slice(0, -1) + ',"messages":[' + Array.from(this.messages.values()).join(',') + ']}';
    }
    return this.fullText;
  }
}

export class ConversationCapture {
  private captured: Map<string, CapturedThread> = new Map<string, CapturedThread>();
  clear(): void { this.captured.clear(); }
  forget(id: string): void { this.captured.delete(id); }

  captureRecords(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): CapturedRecords {
    return this.captureRows(data, changedThreadIds, checkpoints, false);
  }

  // A partial snapshot is safe only against the same committed membership and order.
  captureUpdates(data: AppData, order: string[], changedThreadIds: string[], checkpoints?: ThreadCheckpoint[]): CapturedRecords | undefined {
    if (order.length !== data.threads.length || data.threads.some((thread, i) => thread.id !== order[i])) { return undefined; }
    return this.captureRows(data, changedThreadIds, checkpoints, true);
  }

  private captureRows(data: AppData, changedThreadIds: string[] | undefined, checkpoints: ThreadCheckpoint[] | undefined,
    updatesOnly: boolean): CapturedRecords {
    const changed = changedThreadIds === undefined ? undefined : new Set(changedThreadIds);
    const byThread = new Map<string, ThreadCheckpoint>();
    for (const checkpoint of checkpoints || []) { byThread.set(checkpoint.threadId, checkpoint); }
    const threads = new Map<string, CapturedThread>();
    for (const thread of data.threads) {
      const previous = this.captured.get(thread.id);
      const loaded = previous?.deferredHistory !== undefined && thread.deferredHistory === undefined;
      if (previous && changed && !changed.has(thread.id) && !loaded) {
        if (!updatesOnly) { threads.set(thread.id, previous); }
      } else { threads.set(thread.id, new CapturedThread(thread, previous, byThread.get(thread.id))); }
    }
    if (updatesOnly) { threads.forEach((thread, id) => { this.captured.set(id, thread); }); }
    else { this.captured = threads; }
    const header = recordJsonWithout(data, 'threads').slice(0, -1) + ',"threads":[]}';
    return { header: header, threads: threads };
  }

  capture(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): CapturedConversation {
    const snapshot = this.captureRecords(data, changedThreadIds, checkpoints);
    const threads = new Map<string, string>();
    snapshot.threads.forEach((thread, id) => { threads.set(id, thread.json()); });
    return { header: snapshot.header, threads: threads };
  }
}

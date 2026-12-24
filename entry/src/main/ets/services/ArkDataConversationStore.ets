import { AppData, DeferredHistory, MessageData, ThreadData, normalizeAppData, normalizeThreadHistory } from '../model/Conversation';
import { Diagnostics } from '../model/Diagnostics';
import { ConversationCapture, CapturedRecords, CapturedThread, copyThreadForMetadataSave } from '../model/ConversationCapture';
import { searchMessages, ThreadSearchMatch } from '../model/SessionManagement';
import { Cancellation } from './Cancellation';
import { SessionRepository, ThreadCheckpoint } from './SessionContracts';
import { ArkDataRecords, StoredRecord } from './ArkDataRecords';

import { ProviderProfile, migrateProfiles, validateProviderProfiles } from '../model/ProviderProfiles';

import { MESSAGE_SCOPE_PREFIX } from './HistoryIndex';
export { MESSAGE_SCOPE_PREFIX };
export const MESSAGE_ORDER_SCOPE = 'thread-message-order';
const TRANSCRIPT_BATCH_SIZE = 32;
interface ThreadManifest {
  version: number;
  metadata: string;
  messageCount?: number;
  messageIds?: string[];
  legacyTeams?: boolean;
}
interface SavedThread {
  manifest: string;
  hasOrder: boolean;
  order?: string;
  legacyIds?: string[];
  unreadCount?: number;
  messages?: Map<string, string>;
  capture?: CapturedThread;
  legacy?: boolean;
}
interface ConversationIndex { metadata: string; threadIds: string[]; }
interface PendingTranscript { thread: ThreadData; saved: SavedThread; count: number; }

// Launcher requests need the saved provider settings, without loading conversations or starting a UI session.
export async function savedProviderProfiles(db: ArkDataRecords): Promise<ProviderProfile[]> {
  const raw = await db.read('app', 'index');
  if (!raw) { throw new Error('ArkData conversation index is missing'); }
  const header = JSON.parse((JSON.parse(raw) as ConversationIndex).metadata) as AppData;
  const profiles = header.providerProfiles || migrateProfiles(header.config);
  validateProviderProfiles(profiles);
  return profiles;
}

function appIndex(snapshot: CapturedRecords, order?: string[]): ConversationIndex {
  return { metadata: snapshot.header, threadIds: order || Array.from(snapshot.threads.keys()) };
}

function sameIndex(a: ConversationIndex | undefined, b: ConversationIndex): boolean {
  return !!a && a.metadata === b.metadata && (a.threadIds === b.threadIds ||
    (a.threadIds.length === b.threadIds.length && a.threadIds.every((id, i) => id === b.threadIds[i])));
}

function threadManifest(metadata: string, count: number, legacyTeams?: boolean): string {
  const manifest: ThreadManifest = { version: 3, metadata: metadata, messageCount: count, legacyTeams: legacyTeams };
  return JSON.stringify(manifest);
}

function validateMessageIds(ids: string[], count: number): string[] {
  if (!Array.isArray(ids) || ids.length !== count || ids.length % 2 !== 0 || new Set(ids).size !== ids.length ||
    ids.some((id) => typeof id !== 'string' || !id)) { throw new Error('Invalid ArkData conversation message order'); }
  return ids;
}

function parseMessageOrder(order: string | undefined, count: number): string[] {
  if (order === undefined) { throw new Error('ArkData conversation message order is missing'); }
  return validateMessageIds(JSON.parse(order) as string[], count);
}

function savedRow(thread: SavedThread | undefined, id: string): string | undefined {
  return thread?.messages?.get(id) ?? thread?.capture?.row(id);
}

function threadChanges(records: StoredRecord[], id: string, thread: CapturedThread, previous?: SavedThread): SavedThread {
  if (previous?.capture === thread) { return previous; }
  if (thread.deferredHistory !== undefined) {
    if (!previous || previous.unreadCount !== thread.deferredHistory.count || thread.messageCount !== 0) {
      throw new Error('Missing saved transcript for unloaded conversation: ' + id);
    }
    const manifest = threadManifest(thread.metadata, thread.deferredHistory.count, thread.legacyTeams);
    let order = previous.order;
    if (!previous.hasOrder) {
      if (!previous.legacyIds) { throw new Error('Missing saved message order'); }
      order = JSON.stringify(previous.legacyIds);
      records.push({ scope: MESSAGE_ORDER_SCOPE, id: id, text: order });
    }
    if (manifest !== previous.manifest) { records.push({ scope: 'thread', id: id, text: manifest }); }
    return { manifest: manifest, hasOrder: true, order: order, unreadCount: previous.unreadCount,
      messages: previous.messages, capture: thread };
  }
  if (previous?.unreadCount !== undefined && !previous.messages) { throw new Error('Cannot overwrite unloaded conversation: ' + id); }
  const manifest = threadManifest(thread.metadata, thread.messageCount, thread.legacyTeams);
  const scope = MESSAGE_SCOPE_PREFIX + id;
  if (previous?.legacy) {
    // Convert an inline transcript atomically on its first change. An unrelated save can leave it in place.
    if (manifest === previous.manifest) {
      let unchanged = true;
      for (const key of thread.messages.keys()) {
        if (savedRow(previous, key) !== thread.row(key)) { unchanged = false; break; }
      }
      if (unchanged) { return previous; }
    }
    previous = undefined;
  }
  if (manifest !== previous?.manifest) { records.push({ scope: 'thread', id: id, text: manifest }); }
  if (!previous?.hasOrder || previous.order !== thread.messageIdsJson) {
    records.push({ scope: MESSAGE_ORDER_SCOPE, id: id, text: thread.messageIdsJson });
  }
  if (!thread.sameRows(previous?.capture)) {
    const row = thread.changedRow(previous?.capture);
    if (row) {
      if (row.text !== savedRow(previous, row.id)) { records.push({ scope: scope, id: row.id, text: row.text }); }
    } else {
      const messages = thread.messages;
      messages.forEach((text, key) => {
        if (text !== savedRow(previous, key)) { records.push({ scope: scope, id: key, text: text }); }
      });
      (previous?.messages || previous?.capture?.messages)?.forEach((_text, key) => {
        if (!messages.has(key)) { records.push({ scope: scope, id: key }); }
      });
    }
  }
  return { manifest: manifest, hasOrder: true, order: thread.messageIdsJson, capture: thread };
}

function decodeHistory(ids: string[], rows: Map<string, string>): MessageData[] {
  if (rows.size !== ids.length) { throw new Error('ArkData message count does not match its manifest'); }
  return ids.map((key: string): MessageData => {
    const body = rows.get(key);
    if (body === undefined) { throw new Error('ArkData conversation message is missing'); }
    const message = JSON.parse(body) as MessageData;
    if (message.id !== key) { throw new Error('ArkData message does not match its manifest'); }
    return message;
  });
}

export function conversationRecords(snapshot: CapturedRecords): StoredRecord[] {
  const records: StoredRecord[] = [{ scope: 'app', id: 'index', text: JSON.stringify(appIndex(snapshot)) }];
  snapshot.threads.forEach((thread, id) => { threadChanges(records, id, thread); });
  return records;
}

export class ArkDataConversationStore implements SessionRepository {
  private database: () => Promise<ArkDataRecords>;
  private capture: ConversationCapture = new ConversationCapture();
  private saved: Map<string, SavedThread> = new Map();
  private index?: ConversationIndex;
  private pending: Promise<void> = Promise.resolve();
  private failed: boolean = false;
  private saving: number = 0;
  private indexing: boolean = false;
  private indexRequested: boolean = false;

  constructor(database: () => Promise<ArkDataRecords>) { this.database = database; }

  load(): Promise<AppData> { return this.readIndex(false); }
  loadStartup(): Promise<AppData> { return this.readIndex(true); }

  async loadHistory(thread: ThreadData, retainRows: boolean = true): Promise<MessageData[]> {
    await this.pending;
    const saved = this.saved.get(thread.id);
    if (!thread.deferredHistory || !saved || saved.unreadCount !== thread.deferredHistory.count) {
      throw new Error('Missing saved transcript for unloaded conversation: ' + thread.id);
    }
    const db = await this.database();
    const order = saved.hasOrder ? saved.order ?? await db.read(MESSAGE_ORDER_SCOPE, thread.id) : undefined;
    const ids = saved.legacyIds ?? parseMessageOrder(order, saved.unreadCount);
    const messages = saved.messages ?? await db.readScope(MESSAGE_SCOPE_PREFIX + thread.id);
    const loaded = copyThreadForMetadataSave(thread);
    loaded.messages = decodeHistory(ids, messages);
    normalizeThreadHistory(loaded);
    if (retainRows) { saved.messages = messages; saved.order = order; }
    return loaded.messages;
  }

  async loadHistoryPage(thread: ThreadData, end: number, limit: number): Promise<MessageData[]> {
    await this.pending;
    const saved = this.saved.get(thread.id);
    if (!thread.deferredHistory || !saved || saved.unreadCount !== thread.deferredHistory.count ||
      !Number.isInteger(end) || end < 0 || end > saved.unreadCount || end % 2 !== 0 ||
      !Number.isInteger(limit) || limit <= 0 || limit % 2 !== 0) { throw new Error('Invalid conversation history page'); }
    const db = await this.database();
    const order = saved.hasOrder ? saved.order ?? await db.read(MESSAGE_ORDER_SCOPE, thread.id) : undefined;
    const ids = saved.legacyIds ?? parseMessageOrder(order, saved.unreadCount);
    const page = ids.slice(Math.max(0, end - limit), end);
    const rows = await db.readScope(MESSAGE_SCOPE_PREFIX + thread.id, page);
    const loaded = copyThreadForMetadataSave(thread);
    loaded.messages = decodeHistory(page, rows);
    normalizeThreadHistory(loaded, false);
    return loaded.messages;
  }

  // Called after a detached import fails. Only rows still deferred in the live session
  // were borrowed for comparison. Keep all loaded, potentially edited histories intact.
  discardStagedHistories(live: ThreadData[]): void {
    for (const thread of live) {
      if (!thread.deferredHistory) { continue; }
      const saved = this.saved.get(thread.id);
      if (saved?.unreadCount !== undefined && saved.messages) {
        saved.messages = undefined;
        saved.order = undefined;
      }
    }
  }

  releaseHistory(thread: ThreadData): DeferredHistory | undefined {
    const saved = this.saved.get(thread.id);
    if (this.failed || this.saving || !saved?.hasOrder || !saved.order || saved.legacy) { return undefined; }
    // An idle thread can still have an uncommitted edit. Verify both order and payload before dropping it.
    if (saved.order !== JSON.stringify(thread.messages.map(message => message.id)) ||
      thread.messages.some(message => savedRow(saved, message.id) !== JSON.stringify(message))) { return undefined; }
    const manifest = JSON.parse(saved.manifest) as ThreadManifest;
    if (manifest.messageCount !== thread.messages.length) { return undefined; }
    this.capture.forget(thread.id);
    this.saved.set(thread.id, { manifest: saved.manifest, hasOrder: true, unreadCount: thread.messages.length });
    return { count: thread.messages.length, legacyTeams: manifest.legacyTeams };
  }

  scheduleHistoryIndex(): void {
    this.indexRequested = true;
    if (this.indexing) { return; }
    this.indexing = true;
    setTimeout(() => { void this.buildHistoryIndex(); }, 0);
  }

  private async buildHistoryIndex(): Promise<void> {
    try {
      const db = await this.database();
      do {
        this.indexRequested = false;
        if (!await db.indexHistoryBatch() && !this.indexRequested) { break; }
        await new Promise<void>((resolve) => { setTimeout(resolve, 0); });
      } while (true);
    } catch (error) {
      Diagnostics.log('error', 'storage', 'history_index_failed', undefined, error as Error);
    } finally { this.indexing = false; }
  }

  async historyCandidates(needle: string): Promise<Map<string, Set<string>> | undefined> {
    await this.pending;
    try { return await (await this.database()).historyCandidates(needle); }
    catch (error) {
      // The transcript remains authoritative if the derived index cannot be queried.
      Diagnostics.log('error', 'storage', 'history_index_failed', undefined, error as Error);
      return undefined;
    }
  }

  async searchHistory(thread: ThreadData, needle: string, cancellation: Cancellation, candidates?: Set<string>): Promise<ThreadSearchMatch | undefined> {
    await this.pending;
    cancellation.check();
    const saved = this.saved.get(thread.id);
    if (!thread.deferredHistory || !saved || saved.unreadCount !== thread.deferredHistory.count) {
      throw new Error('Missing saved transcript for search: ' + thread.id);
    }
    const db = await this.database();
    const order = saved.hasOrder ? saved.order ?? await db.read(MESSAGE_ORDER_SCOPE, thread.id) : undefined;
    const ordered = saved.legacyIds ?? parseMessageOrder(order, saved.unreadCount);
    const ids = candidates ? ordered.filter(id => candidates.has(id)) : ordered;
    let steering: ThreadSearchMatch | undefined = undefined;
    const batchSize = 64;
    for (let start = 0; start < ids.length; start += batchSize) {
      cancellation.check();
      const batch = ids.slice(start, start + batchSize);
      const rows = await db.readScope(MESSAGE_SCOPE_PREFIX + thread.id, batch);
      cancellation.check();
      const match = searchMessages(decodeHistory(batch, rows), needle);
      if (match?.messageId) { return match; }
      if (match) { steering = match; }
    }
    return steering;
  }

  // Upgrade inline ID lists after the chat is ready, with one atomic save.
  promoteHistoryOrders(): Promise<void> {
    if (!Array.from(this.saved.values()).some((thread) => !thread.hasOrder && thread.legacyIds !== undefined)) {
      return Promise.resolve();
    }
    const result = this.pending.then(async () => {
      const next = new Map(this.saved);
      const changes: StoredRecord[] = [];
      this.saved.forEach((saved, id) => {
        if (saved.hasOrder || !saved.legacyIds) { return; }
        const legacy = JSON.parse(saved.manifest) as ThreadManifest;
        const manifest = threadManifest(legacy.metadata, saved.legacyIds.length, legacy.legacyTeams);
        const order = JSON.stringify(saved.legacyIds);
        changes.push({ scope: 'thread', id: id, text: manifest }, { scope: MESSAGE_ORDER_SCOPE, id: id, text: order });
        next.set(id, { manifest: manifest, hasOrder: true, order: saved.messages ? order : undefined,
          unreadCount: saved.unreadCount, messages: saved.messages, capture: saved.capture });
      });
      if (changes.length) { await (await this.database()).commit(changes); this.saved = next; }
    });
    this.pending = result.catch(() => { this.failed = true; });
    return result;
  }

  private async readIndex(deferHistory: boolean): Promise<AppData> {
    await this.pending;
    const db = await this.database(), raw = await db.read('app', 'index');
    if (raw === undefined) { throw new Error('ArkData conversation index is missing'); }
    const index = JSON.parse(raw) as ConversationIndex;
    if (typeof index.metadata !== 'string' || !Array.isArray(index.threadIds) || new Set(index.threadIds).size !== index.threadIds.length) {
      throw new Error('ArkData conversation index is invalid');
    }
    const data = JSON.parse(index.metadata) as AppData;
    const saved = new Map<string, SavedThread>();
    const manifests = await db.readScope('thread', index.threadIds);
    for (let start = 0; start < index.threadIds.length; start += TRANSCRIPT_BATCH_SIZE) {
      const pending: PendingTranscript[] = [];
      for (const id of index.threadIds.slice(start, start + TRANSCRIPT_BATCH_SIZE)) {
        const text = manifests.get(id);
        if (text === undefined) { throw new Error('ArkData conversation is missing'); }
        manifests.delete(id);
        const value = JSON.parse(text) as Object;
        let thread = value as ThreadData;
        if (Array.isArray(thread.messages)) {
          const inline = new CapturedThread(thread);
          saved.set(id, { manifest: threadManifest(inline.metadata, inline.messageCount, inline.legacyTeams),
            hasOrder: false, messages: inline.messages, legacy: true });
        } else {
          const manifest = value as ThreadManifest;
          const hasOrder = manifest.version === 3;
          if ((manifest.version !== 2 && !hasOrder) || typeof manifest.metadata !== 'string' ||
            (manifest.legacyTeams !== undefined && typeof manifest.legacyTeams !== 'boolean')) {
            throw new Error('Invalid ArkData conversation manifest');
          }
          const ids = hasOrder ? undefined : validateMessageIds(manifest.messageIds ?? [], manifest.messageIds?.length ?? -1);
          const count = ids?.length ?? manifest.messageCount ?? -1;
          if (!Number.isSafeInteger(count) || count < 0 || count % 2 !== 0) { throw new Error('Invalid ArkData conversation message count'); }
          thread = JSON.parse(manifest.metadata) as ThreadData;
          if (thread.deferredHistory !== undefined) { throw new Error('Unexpected unloaded history in stored conversation'); }
          const savedThread: SavedThread = { manifest: text, hasOrder: hasOrder, legacyIds: ids };
          if (deferHistory) {
            thread.messages = [];
            thread.deferredHistory = { count: count, legacyTeams: manifest.legacyTeams };
            savedThread.unreadCount = count;
          } else { pending.push({ thread: thread, saved: savedThread, count: count }); }
          saved.set(id, savedThread);
        }
        if (thread.id !== id) { throw new Error('ArkData conversation does not match its index'); }
        data.threads.push(thread);
      }
      if (pending.length === 0) { continue; }
      const orderedIds = pending.filter((item) => item.saved.hasOrder).map((item) => item.thread.id);
      const orders = orderedIds.length ? await db.readScope(MESSAGE_ORDER_SCOPE, orderedIds) : new Map<string, string>();
      const scopes = await db.readScopes(pending.map((item) => MESSAGE_SCOPE_PREFIX + item.thread.id));
      for (const item of pending) {
        const messages = scopes.get(MESSAGE_SCOPE_PREFIX + item.thread.id) ?? new Map<string, string>();
        const order = orders.get(item.thread.id);
        const ids = item.saved.legacyIds ?? parseMessageOrder(order, item.count);
        item.thread.messages = decodeHistory(ids, messages);
        item.saved.messages = messages;
        item.saved.order = order;
      }
    }
    const loaded = normalizeAppData(data, deferHistory);
    this.index = index; this.saved = saved;
    this.capture.clear(); this.failed = false;
    return loaded;
  }

  save(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): Promise<void> {
    if (this.failed) { this.capture.clear(); }
    // An in-flight commit can still fail. Queued saves must be self-contained.
    const order = !this.failed && !this.saving ? this.index?.threadIds : undefined;
    const updates = order && changedThreadIds ? this.capture.captureUpdates(data, order, changedThreadIds, checkpoints) : undefined;
    const snapshot = updates || this.capture.captureRecords(data, this.failed ? undefined : changedThreadIds, this.failed ? undefined : checkpoints);
    const index = appIndex(snapshot, updates ? order : undefined);
    this.saving++;
    this.failed = false;
    const result = this.pending.then(async () => {
      const db = await this.database();
      const changes: StoredRecord[] = [];
      if (!sameIndex(this.index, index)) { changes.push({ scope: 'app', id: 'index', text: JSON.stringify(index) }); }
      const next = new Map<string, SavedThread>();
      snapshot.threads.forEach((thread, id) => { next.set(id, threadChanges(changes, id, thread, this.saved.get(id))); });
      if (!updates) {
        for (const id of this.saved.keys()) {
          if (next.has(id)) { continue; }
          const before = this.saved.get(id)!;
          changes.push({ scope: 'thread', id: id });
          if (before.hasOrder) { changes.push({ scope: MESSAGE_ORDER_SCOPE, id: id }); }
          if (!before.legacy) {
            if (before.unreadCount !== undefined) {
              const ids = before.legacyIds ?? parseMessageOrder(before.order ?? await db.read(MESSAGE_ORDER_SCOPE, id), before.unreadCount);
              for (const key of ids) { changes.push({ scope: MESSAGE_SCOPE_PREFIX + id, id: key }); }
            } else {
              (before.capture?.messages || before.messages)?.forEach((_text, key) => {
                changes.push({ scope: MESSAGE_SCOPE_PREFIX + id, id: key });
              });
            }
          }
        }
      }
      await db.commit(changes);
      this.index = index;
      if (updates) { next.forEach((thread, id) => { this.saved.set(id, thread); }); }
      else { this.saved = next; }
      if (changes.some(record => record.scope.startsWith(MESSAGE_SCOPE_PREFIX))) { this.scheduleHistoryIndex(); }
    }).finally(() => { this.saving--; });
    this.pending = result.catch(() => {
      this.failed = true;
      // The failed capture may contain an entire import. Queued writes own their snapshots.
      this.capture = new ConversationCapture();
    });
    return result;
  }
}

import { AppData, MessageData, ThreadData, normalizeAppData } from '../model/Conversation';
import { ConversationCapture, CapturedRecords, CapturedThread } from '../model/ConversationCapture';
import { SessionRepository, ThreadCheckpoint } from './SessionContracts';
import { ArkDataRecords, StoredRecord } from './ArkDataRecords';

import { ProviderProfile, migrateProfiles, validateProviderProfiles } from '../model/ProviderProfiles';

export const MESSAGE_SCOPE_PREFIX = 'thread-messages:';
interface ThreadManifest { version: number; metadata: string; messageIds: string[]; }
interface SavedThread { manifest: string; messages?: Map<string, string>; capture?: CapturedThread; legacy?: boolean; }
interface ConversationIndex { metadata: string; threadIds: string[]; }

// Launcher requests need the saved provider settings, without loading conversations or starting a UI session.
export async function savedProviderProfiles(db: ArkDataRecords): Promise<ProviderProfile[]> {
  const raw = await db.read('app', 'index');
  if (!raw) { throw new Error('ArkData conversation index is missing'); }
  const header = JSON.parse((JSON.parse(raw) as ConversationIndex).metadata) as AppData;
  const profiles = header.providerProfiles || migrateProfiles(header.config);
  validateProviderProfiles(profiles);
  return profiles;
}

function appIndex(snapshot: CapturedRecords): string {
  const index: ConversationIndex = { metadata: snapshot.header, threadIds: Array.from(snapshot.threads.keys()) };
  return JSON.stringify(index);
}

function threadManifest(thread: CapturedThread): string {
  return '{"version":2,"metadata":' + JSON.stringify(thread.metadata) + ',"messageIds":' + thread.messageIdsJson + '}';
}

function savedRow(thread: SavedThread | undefined, id: string): string | undefined {
  return thread?.capture ? thread.capture.row(id) : thread?.messages?.get(id);
}

function threadChanges(records: StoredRecord[], id: string, thread: CapturedThread, previous?: SavedThread): SavedThread {
  if (previous?.capture === thread) { return previous; }
  const manifest = previous?.capture?.metadata === thread.metadata && previous.capture.messageIdsJson === thread.messageIdsJson ?
    previous.manifest : threadManifest(thread);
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
  if (!thread.sameRows(previous?.capture)) {
    const row = thread.changedRow(previous?.capture);
    if (row) {
      if (row.text !== savedRow(previous, row.id)) { records.push({ scope: scope, id: row.id, text: row.text }); }
    } else {
      const messages = thread.messages;
      messages.forEach((text, key) => {
        if (text !== savedRow(previous, key)) { records.push({ scope: scope, id: key, text: text }); }
      });
      (previous?.capture?.messages || previous?.messages)?.forEach((_text, key) => {
        if (!messages.has(key)) { records.push({ scope: scope, id: key }); }
      });
    }
  }
  return { manifest: manifest, capture: thread };
}

export function conversationRecords(snapshot: CapturedRecords): StoredRecord[] {
  const records: StoredRecord[] = [{ scope: 'app', id: 'index', text: appIndex(snapshot) }];
  snapshot.threads.forEach((thread, id) => { threadChanges(records, id, thread); });
  return records;
}

export class ArkDataConversationStore implements SessionRepository {
  private database: () => Promise<ArkDataRecords>;
  private capture: ConversationCapture = new ConversationCapture();
  private saved: Map<string, SavedThread> = new Map();
  private index: string = '';
  private pending: Promise<void> = Promise.resolve();
  private failed: boolean = false;

  constructor(database: () => Promise<ArkDataRecords>) { this.database = database; }

  async load(): Promise<AppData> {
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
    for (const id of index.threadIds) {
      const text = manifests.get(id);
      if (text === undefined) { throw new Error('ArkData conversation is missing'); }
      manifests.delete(id);
      const value = JSON.parse(text) as Object;
      let thread = value as ThreadData;
      if (Array.isArray(thread.messages)) {
        const inline = new CapturedThread(thread);
        saved.set(id, { manifest: threadManifest(inline), messages: inline.messages, legacy: true });
      } else {
        const manifest = value as ThreadManifest;
        if (manifest.version !== 2 || typeof manifest.metadata !== 'string' || !Array.isArray(manifest.messageIds)) {
          throw new Error('Invalid ArkData conversation manifest');
        }
        thread = JSON.parse(manifest.metadata) as ThreadData;
        const messages = await db.readScope(MESSAGE_SCOPE_PREFIX + id);
        if (messages.size !== manifest.messageIds.length) { throw new Error('ArkData message count does not match its manifest'); }
        thread.messages = manifest.messageIds.map((key: string): MessageData => {
          const body = messages.get(key);
          if (body === undefined) { throw new Error('ArkData conversation message is missing'); }
          const message = JSON.parse(body) as MessageData;
          if (message.id !== key) { throw new Error('ArkData message does not match its manifest'); }
          return message;
        });
        saved.set(id, { manifest: text, messages: messages });
      }
      if (thread.id !== id) { throw new Error('ArkData conversation does not match its index'); }
      data.threads.push(thread);
    }
    const loaded = normalizeAppData(data);
    this.index = raw; this.saved = saved;
    this.capture.clear(); this.capture.captureRecords(loaded); this.failed = false;
    return loaded;
  }

  save(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): Promise<void> {
    if (this.failed) { this.capture.clear(); }
    const snapshot = this.capture.captureRecords(data, this.failed ? undefined : changedThreadIds, this.failed ? undefined : checkpoints);
    this.failed = false;
    const result = this.pending.then(async () => {
      const db = await this.database();
      const index = appIndex(snapshot);
      const changes: StoredRecord[] = [];
      if (index !== this.index) { changes.push({ scope: 'app', id: 'index', text: index }); }
      const next = new Map<string, SavedThread>();
      snapshot.threads.forEach((thread, id) => { next.set(id, threadChanges(changes, id, thread, this.saved.get(id))); });
      this.saved.forEach((before, id) => {
        if (next.has(id)) { return; }
        changes.push({ scope: 'thread', id: id });
        if (!before.legacy) {
          (before.capture?.messages || before.messages)?.forEach((_text, key) => {
            changes.push({ scope: MESSAGE_SCOPE_PREFIX + id, id: key });
          });
        }
      });
      await db.commit(changes);
      this.index = index; this.saved = next;
    });
    this.pending = result.catch(() => { this.failed = true; });
    return result;
  }
}

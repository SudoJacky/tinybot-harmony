import { AppData, ThreadData, normalizeAppData } from '../model/Conversation';
import { ConversationCapture, CapturedConversation } from '../model/ConversationCapture';
import { SessionRepository, ThreadCheckpoint } from './SessionContracts';
import { ArkDataRecords, StoredRecord } from './ArkDataRecords';

import { ProviderProfile, migrateProfiles, validateProviderProfiles } from '../model/ProviderProfiles';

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

export function conversationRecords(snapshot: CapturedConversation): StoredRecord[] {
  const index: ConversationIndex = { metadata: snapshot.header, threadIds: Array.from(snapshot.threads.keys()) };
  const records: StoredRecord[] = [{ scope: 'app', id: 'index', text: JSON.stringify(index) }];
  snapshot.threads.forEach((text: string, id: string) => { records.push({ scope: 'thread', id: id, text: text }); });
  return records;
}

export class ArkDataConversationStore implements SessionRepository {
  private database: () => Promise<ArkDataRecords>;
  private capture: ConversationCapture = new ConversationCapture();
  private saved: Map<string, string> = new Map();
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
    const saved = new Map<string, string>();
    const positions = new Map<string, number>();
    index.threadIds.forEach((id, position) => positions.set(id, data.threads.length + position));
    await db.readEach('thread', index.threadIds, (id, text) => {
      const thread = JSON.parse(text) as ThreadData;
      if (thread.id !== id) { throw new Error('ArkData conversation does not match its index'); }
      data.threads[positions.get(id)!] = thread;
      saved.set(id, text);
    });
    if (saved.size !== index.threadIds.length) { throw new Error('ArkData conversation is missing'); }
    const loaded = normalizeAppData(data);
    this.index = raw; this.saved = saved;
    this.capture.clear(); this.capture.capture(loaded); this.failed = false;
    return loaded;
  }

  save(data: AppData, changedThreadIds?: string[], checkpoint?: ThreadCheckpoint): Promise<void> {
    if (this.failed) { this.capture.clear(); }
    const snapshot = this.capture.capture(data, this.failed ? undefined : changedThreadIds, this.failed ? undefined : checkpoint);
    this.failed = false;
    const result = this.pending.then(async () => {
      const db = await this.database();
      const records = conversationRecords(snapshot);
      const changed = records.filter((record) => record.scope === 'app' ? record.text !== this.index : record.text !== this.saved.get(record.id));
      for (const id of this.saved.keys()) {
        if (!snapshot.threads.has(id)) { changed.push({ scope: 'thread', id: id }); }
      }
      await db.commit(changed);
      this.index = records[0].text!; this.saved = snapshot.threads;
    });
    this.pending = result.catch(() => { this.failed = true; });
    return result;
  }
}

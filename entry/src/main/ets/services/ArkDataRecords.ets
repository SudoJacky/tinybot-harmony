import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';

export interface StoredRecord { scope: string; id: string; text?: string; }
export interface RecordSize { id: string; bytes: number; }
type WriteRecord = (record: StoredRecord) => Promise<void>;
const CHUNK_LENGTH = 128 * 1024;
export const LOCAL_DATABASE = 'tinybot.db';
export const DATABASE_KEY_UNAVAILABLE = 14800020;

export function selectedDatabaseName(context: common.Context): string {
  const name = preferences.getPreferencesSync(context, { name: 'tinybot-local-data' }).getSync('database', '') as string;
  return /^tinybot-recovery-[0-9a-f-]{36}\.db$/.test(name) ? name : LOCAL_DATABASE;
}

// A record may hold a long transcript. Keep each SQL row below the ResultSet
// limit, including for UTF-8 text, and never split a UTF-16 surrogate pair.
function chunks(text: string): string[] {
  const parts: string[] = [];
  let start = 0;
  do {
    let end = Math.min(start + CHUNK_LENGTH, text.length);
    const last = text.charCodeAt(end - 1);
    if (end < text.length && last >= 0xd800 && last <= 0xdbff) { end--; }
    parts.push(text.slice(start, end));
    start = end;
  } while (start < text.length);
  return parts;
}

export class ArkDataRecords {
  private store: relationalStore.RdbStore;
  private writes: Promise<void> = Promise.resolve();

  private constructor(store: relationalStore.RdbStore) { this.store = store; }

  static async open(context: common.Context, name: string = LOCAL_DATABASE, readOnly: boolean = false): Promise<ArkDataRecords> {
    const store = await relationalStore.getRdbStore(context, {
      name: name, securityLevel: relationalStore.SecurityLevel.S3, encrypt: true, isReadOnly: readOnly
    });
    if (!readOnly) { await store.executeSql('CREATE TABLE IF NOT EXISTS records (scope TEXT NOT NULL, record_id TEXT NOT NULL, part INTEGER NOT NULL, part_count INTEGER NOT NULL, body TEXT NOT NULL, PRIMARY KEY (scope, record_id, part))'); }
    return new ArkDataRecords(store);
  }

  async close(): Promise<void> { await this.store.close(); }

  async read(scope: string, id: string): Promise<string | undefined> {
    const rows = await this.store.querySql('SELECT part, part_count, body FROM records WHERE scope = ? AND record_id = ? ORDER BY part', [scope, id]);
    return this.readParts(rows);
  }

  // Bound the number of bindings and release the cursor between pages of history.
  async readEach(scope: string, ids: string[], visit: (id: string, text: string) => void): Promise<void> {
    const pageSize = 64;
    for (let start = 0; start < ids.length; start += pageSize) {
      const page = ids.slice(start, start + pageSize);
      const rows = await this.store.querySql('SELECT part, part_count, body, record_id FROM records WHERE scope = ? ' +
        'AND record_id IN (' + page.map(() => '?').join(',') + ') ORDER BY record_id, part', [scope].concat(page));
      try {
        let batchStarted = Date.now();
        while (rows.goToNextRow()) {
          const id = rows.getString(3);
          visit(id, this.recordText(rows, id));
          // A page may contain several long transcripts. Let the UI run between records.
          if (Date.now() - batchStarted >= 8) {
            await new Promise<void>((resolve) => setTimeout(resolve, 0));
            batchStarted = Date.now();
          }
        }
      } finally { rows.close(); }
    }
  }

  // Positioned on the first part on entry and on the last one on return.
  private recordText(rows: relationalStore.ResultSet, id?: string): string {
    const count = rows.getLong(1);
    if (count < 1) { throw new Error('Invalid ArkData record chunks'); }
    const parts: string[] = [];
    for (let part = 0; part < count; part++) {
      if (part > 0 && !rows.goToNextRow()) { throw new Error('Incomplete ArkData record'); }
      if (rows.getLong(0) !== part || rows.getLong(1) !== count || (id !== undefined && rows.getString(3) !== id)) {
        throw new Error('Invalid ArkData record chunks');
      }
      parts.push(rows.getString(2));
    }
    return parts.length === 1 ? parts[0] : parts.join('');
  }

  private readParts(rows: relationalStore.ResultSet): string | undefined {
    try {
      if (!rows.goToNextRow()) { return undefined; }
      const text = this.recordText(rows);
      if (rows.goToNextRow()) { throw new Error('Invalid ArkData record chunks'); }
      return text;
    } finally { rows.close(); }
  }

  async ids(scope: string): Promise<string[]> {
    const rows = await this.store.querySql('SELECT record_id FROM records WHERE scope = ? AND part = 0 ORDER BY record_id', [scope]);
    try {
      const ids: string[] = [];
      while (rows.goToNextRow()) { ids.push(rows.getString(0)); }
      return ids;
    } finally { rows.close(); }
  }

  async sizes(scope: string): Promise<RecordSize[]> {
    const rows = await this.store.querySql('SELECT record_id, SUM(length(CAST(body AS BLOB))) FROM records WHERE scope = ? GROUP BY record_id', [scope]);
    try {
      const result: RecordSize[] = [];
      while (rows.goToNextRow()) { result.push({ id: rows.getString(0), bytes: rows.getLong(1) }); }
      return result;
    } finally { rows.close(); }
  }

  commit(records: StoredRecord[], expected: StoredRecord[] = []): Promise<void> {
    if (!records.length) { return Promise.resolve(); }
    const operation = this.writes.then(() => this.transact(async (transaction) => {
      for (const before of expected) {
        const rows = await transaction.querySql('SELECT part, part_count, body FROM records WHERE scope = ? AND record_id = ? ORDER BY part',
          [before.scope, before.id]);
        if (this.readParts(rows) !== before.text) { throw new Error('Record changed before saving: ' + before.id); }
      }
      for (const record of records) { await this.replace(transaction, record); }
    }));
    this.writes = operation.catch(() => {});
    return operation;
  }

  // A crash leaves either the complete import and its marker, or an empty store.
  async importLegacy(source: (write: WriteRecord) => Promise<void>): Promise<boolean> {
    const version = await this.read('migration', 'version');
    if (version === '1') { return false; }
    if (version !== undefined) { throw new Error('Unsupported ArkData storage version'); }
    return this.transact(async (transaction) => {
      const marker = await transaction.querySql('SELECT part, part_count, body FROM records WHERE scope = ? AND record_id = ? ORDER BY part',
        ['migration', 'version']);
      const current = this.readParts(marker);
      if (current === '1') { return false; }
      if (current !== undefined) { throw new Error('Unsupported ArkData storage version'); }
      await source(async (record) => {
        await this.replace(transaction, record);
        const rows = await transaction.querySql('SELECT part, part_count, body FROM records WHERE scope = ? AND record_id = ? ORDER BY part',
          [record.scope, record.id]);
        if (this.readParts(rows) !== record.text) { throw new Error('ArkData migration readback mismatch'); }
      });
      await this.replace(transaction, { scope: 'migration', id: 'version', text: '1' });
      return true;
    });
  }

  private async transact<T>(write: (transaction: relationalStore.Transaction) => Promise<T>): Promise<T> {
    const transaction = await this.store.createTransaction();
    try {
      const value = await write(transaction);
      await transaction.commit();
      return value;
    } catch (error) {
      try { await transaction.rollback(); }
      catch (rollback) { throw new Error((error as Error).message + ' | rollback: ' + (rollback as Error).message); }
      throw error as Error;
    }
  }

  private async replace(transaction: relationalStore.Transaction, record: StoredRecord): Promise<void> {
    await transaction.execute('DELETE FROM records WHERE scope = ? AND record_id = ?', [record.scope, record.id]);
    if (record.text === undefined) { return; }
    const parts = chunks(record.text);
    for (let part = 0; part < parts.length; part++) {
      await transaction.execute('INSERT INTO records (scope, record_id, part, part_count, body) VALUES (?, ?, ?, ?, ?)',
        [record.scope, record.id, part, parts.length, parts[part]]);
    }
  }
}

import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { MessageData } from '../model/Conversation';
import { historyDocument, historyPhrase, MESSAGE_SCOPE_PREFIX } from './HistoryIndex';

const SELECT_RECORD = 'SELECT part, part_count, body, record_id FROM records WHERE scope = ? AND record_id = ? ORDER BY part';

export interface StoredRecord { scope: string; id: string; text?: string; }
export interface RecordSize { id: string; bytes: number; }
interface PendingDocument { docid: number; scope: string; id: string; }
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
  private historyReady?: Promise<void>;

  private constructor(store: relationalStore.RdbStore) { this.store = store; }

  static async open(context: common.Context, name: string = LOCAL_DATABASE, readOnly: boolean = false): Promise<ArkDataRecords> {
    const store = await relationalStore.getRdbStore(context, {
      name: name, securityLevel: relationalStore.SecurityLevel.S3, encrypt: true, isReadOnly: readOnly
    });
    if (!readOnly) {
      await store.executeSql('CREATE TABLE IF NOT EXISTS records (scope TEXT NOT NULL, record_id TEXT NOT NULL, part INTEGER NOT NULL, part_count INTEGER NOT NULL, body TEXT NOT NULL, PRIMARY KEY (scope, record_id, part))');
      await store.executeSql('CREATE TABLE IF NOT EXISTS history_docs (docid INTEGER PRIMARY KEY, scope TEXT NOT NULL, record_id TEXT NOT NULL, pending INTEGER NOT NULL DEFAULT 1, UNIQUE(scope, record_id))');
      await store.executeSql('CREATE INDEX IF NOT EXISTS history_pending ON history_docs(docid) WHERE pending = 1');
    }
    return new ArkDataRecords(store);
  }

  async close(): Promise<void> { await this.store.close(); }

  private prepareHistory(): Promise<void> {
    if (this.historyReady) { return this.historyReady; }
    const task = this.writes.then(async () => {
      await this.store.executeSql('CREATE VIRTUAL TABLE IF NOT EXISTS history_fts USING fts4(body, tokenize=unicode61)');
      if (await this.read('migration', 'history-fts-v1') === '1') { return; }
      await this.transact(async (tx) => {
        await tx.execute('INSERT OR IGNORE INTO history_docs(scope, record_id) SELECT scope, record_id FROM records WHERE scope GLOB ? AND part = 0',
          [MESSAGE_SCOPE_PREFIX + '*']);
        await this.replace(tx, { scope: 'migration', id: 'history-fts-v1', text: '1' });
      });
    });
    this.historyReady = task;
    this.writes = task.catch(() => { this.historyReady = undefined; });
    return task;
  }

  // Both the queue and the derived index live in the encrypted conversation database.
  // Yield the writer between batches so normal saves never queue behind the whole migration.
  async indexHistoryBatch(): Promise<boolean> {
    await this.prepareHistory();
    const task = this.writes.then(() => this.transact(async (tx) => {
      const rows = await tx.querySql('SELECT docid, scope, record_id FROM history_docs WHERE pending = 1 ORDER BY docid LIMIT 32', []);
      const batch: PendingDocument[] = [];
      try {
        while (rows.goToNextRow()) {
          batch.push({ docid: rows.getLong(0), scope: rows.getString(1), id: rows.getString(2) });
        }
      } finally { rows.close(); }
      for (const doc of batch) {
        const record = await tx.querySql(SELECT_RECORD, [doc.scope, doc.id]);
        const raw = this.collectRecords(record).get(doc.id);
        if (raw === undefined) {
          await tx.execute('DELETE FROM history_fts WHERE docid = ?', [doc.docid]);
          await tx.execute('DELETE FROM history_docs WHERE docid = ?', [doc.docid]);
        } else {
          const body = historyDocument(JSON.parse(raw) as MessageData);
          await tx.execute('INSERT OR REPLACE INTO history_fts(docid, body) VALUES (?, ?)', [doc.docid, body]);
          await tx.execute('UPDATE history_docs SET pending = 0 WHERE docid = ?', [doc.docid]);
        }
      }
      return batch.length === 32;
    }));
    this.writes = task.then(() => {}, () => {});
    return task;
  }

  async historyCandidates(needle: string): Promise<Map<string, Set<string>>> {
    await this.prepareHistory();
    // Pending rows must be checked against the source even if an older index entry exists.
    // Force MATCH first. With a normal join SQLite can probe the FTS table once per stored message.
    const rows = await this.store.querySql('SELECT d.scope, d.record_id FROM history_fts f CROSS JOIN history_docs d ON d.docid = f.docid ' +
      'WHERE f.body MATCH ? AND d.pending = 0 UNION ALL SELECT scope, record_id FROM history_docs WHERE pending = 1',
      [historyPhrase(needle)]);
    const hits = new Map<string, Set<string>>();
    try {
      while (rows.goToNextRow()) {
        const id = rows.getString(0).slice(MESSAGE_SCOPE_PREFIX.length);
        let ids = hits.get(id);
        if (!ids) { ids = new Set<string>(); hits.set(id, ids); }
        ids.add(rows.getString(1));
      }
    } finally { rows.close(); }
    return hits;
  }

  async read(scope: string, id: string): Promise<string | undefined> {
    const rows = await this.store.querySql(SELECT_RECORD, [scope, id]);
    return this.collectRecords(rows).get(id);
  }

  async readScope(scope: string, ids?: string[]): Promise<Map<string, string>> {
    const select = 'SELECT part, part_count, body, record_id FROM records WHERE scope = ?';
    const order = ' ORDER BY record_id, part';
    if (ids === undefined) { return this.collectRecords(await this.store.querySql(select + order, [scope])); }
    const records = new Map<string, string>();
    const batchSize = 200;
    for (let start = 0; start < ids.length; start += batchSize) {
      const batch = ids.slice(start, start + batchSize);
      const query = select + ' AND record_id IN (' + batch.map(() => '?').join(',') + ')' + order;
      const rows = this.collectRecords(await this.store.querySql(query, [scope].concat(batch)));
      rows.forEach((text, id) => { records.set(id, text); });
    }
    return records;
  }

  async readScopes(scopes: string[]): Promise<Map<string, Map<string, string>>> {
    const result = new Map<string, Map<string, string>>();
    if (scopes.length === 0) { return result; }
    const query = 'SELECT part, part_count, body, record_id, scope FROM records WHERE scope IN (' +
      scopes.map(() => '?').join(',') + ') ORDER BY scope, record_id, part';
    const rows = await this.store.querySql(query, scopes);
    this.visitRecords(rows, (id, body, scope) => {
      let records = result.get(scope);
      if (records === undefined) { records = new Map<string, string>(); result.set(scope, records); }
      records.set(id, body);
    }, true);
    return result;
  }

  private collectRecords(rows: relationalStore.ResultSet): Map<string, string> {
    const result = new Map<string, string>();
    this.visitRecords(rows, (id, body) => { result.set(id, body); });
    return result;
  }

  private visitRecords(rows: relationalStore.ResultSet, visit: (id: string, body: string, scope: string) => void,
    scoped: boolean = false): void {
    try {
      let parts: string[] = [];
      let count = 0, id = '', scope = '';
      while (rows.goToNextRow()) {
        const rowId = rows.getString(3);
        const rowScope = scoped ? rows.getString(4) : '';
        const rowCount = rows.getLong(1);
        if (!parts.length) { count = rowCount; id = rowId; scope = rowScope; }
        if (rowId !== id || rowScope !== scope || rows.getLong(0) !== parts.length || rowCount !== count || count < 1) {
          throw new Error('Invalid ArkData record chunks');
        }
        parts.push(rows.getString(2));
        if (parts.length === count) { visit(id, parts.join(''), scope); parts = []; }
      }
      if (parts.length) { throw new Error('Incomplete ArkData record'); }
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

  async sizes(scope: string, childScopePrefix?: string): Promise<RecordSize[]> {
    // Child records belong to the parent whose ID follows the scope prefix.
    const rows = childScopePrefix ? await this.store.querySql(
      'SELECT owner, SUM(bytes) FROM (SELECT record_id AS owner, length(CAST(body AS BLOB)) AS bytes FROM records WHERE scope = ? ' +
      'UNION ALL SELECT substr(scope, ?), length(CAST(body AS BLOB)) FROM records WHERE scope GLOB ?) GROUP BY owner',
      [scope, childScopePrefix.length + 1, childScopePrefix + '*']) :
      await this.store.querySql('SELECT record_id, SUM(length(CAST(body AS BLOB))) FROM records WHERE scope = ? GROUP BY record_id', [scope]);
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
        const rows = await transaction.querySql(SELECT_RECORD,
          [before.scope, before.id]);
        if (this.collectRecords(rows).get(before.id) !== before.text) { throw new Error('Record changed before saving: ' + before.id); }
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
      const marker = await transaction.querySql(SELECT_RECORD,
        ['migration', 'version']);
      const current = this.collectRecords(marker).get('version');
      if (current === '1') { return false; }
      if (current !== undefined) { throw new Error('Unsupported ArkData storage version'); }
      await source(async (record) => {
        await this.replace(transaction, record);
        const rows = await transaction.querySql(SELECT_RECORD,
          [record.scope, record.id]);
        if (this.collectRecords(rows).get(record.id) !== record.text) { throw new Error('ArkData migration readback mismatch'); }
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
    if (record.scope.startsWith(MESSAGE_SCOPE_PREFIX)) {
      // Mark edits and deletions atomically, including changes made before the first backfill.
      await transaction.execute('INSERT INTO history_docs(scope, record_id) VALUES (?, ?) ON CONFLICT(scope, record_id) DO UPDATE SET pending = 1',
        [record.scope, record.id]);
    }
    await transaction.execute('DELETE FROM records WHERE scope = ? AND record_id = ?', [record.scope, record.id]);
    if (record.text === undefined) { return; }
    const parts = chunks(record.text);
    for (let part = 0; part < parts.length; part++) {
      await transaction.execute('INSERT INTO records (scope, record_id, part, part_count, body) VALUES (?, ?, ?, ?, ?)',
        [record.scope, record.id, part, parts.length, parts[part]]);
    }
  }
}

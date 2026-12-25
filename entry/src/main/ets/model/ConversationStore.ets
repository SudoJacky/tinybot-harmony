import { Diagnostics } from './Diagnostics';
import { t } from './I18n';
import { fileIo as fs } from '@kit.CoreFileKit';
import { taskpool, util } from '@kit.ArkTS';
import { AppData, ThreadData, emptyData, parseAppData } from './Conversation';
import { SessionRepository, ThreadCheckpoint } from '../services/SessionContracts';
import { ConversationCapture } from './ConversationCapture';
import { writeConversationFile } from '../services/ConversationWriter';
import { tryCleanup } from '../services/ResourceCleanup';
import { removeIfPresent, replaceFile } from '../services/StorageAccess';
import { mergeSavedConfiguration } from './SavedConfiguration';

interface ThreadFile { id: string; file: string; }
interface Manifest { version: number; data: AppData; threads: ThreadFile[]; }

// Changed threads are immutable; the atomic manifest switch commits the entire snapshot.
export class ConversationStore implements SessionRepository {
  private root: string;
  private legacy: string;
  private pendingSave: Promise<void> = Promise.resolve();
  private serialized: Map<string, string> = new Map<string, string>();
  private capture: ConversationCapture = new ConversationCapture();
  private captureFailed: boolean = false;
  private files: Map<string, string> = new Map<string, string>();
  private manifest?: Manifest;
  constructor(filesDir: string) { this.root = filesDir + '/sessions-v2'; this.legacy = filesDir + '/tinybot-v1.json'; }
  async load(initializeLegacy: boolean = true): Promise<AppData> {
    if (!await fs.access(this.root + '/index.json')) {
      const data = await fs.access(this.legacy) ? parseAppData(await fs.readText(this.legacy)) : emptyData();
      if (initializeLegacy) { await this.save(data); }
      return data;
    }
    const manifest = JSON.parse(await fs.readText(this.root + '/index.json')) as Manifest;
    if (!manifest || manifest.version !== 2 || !manifest.data || !Array.isArray(manifest.threads)) { throw new Error(t("会话索引损坏，原文件已保留。")); }
    const threads: ThreadData[] = [];
    for (const entry of manifest.threads) {
      if (!entry || !/^[a-zA-Z0-9-]+\.json$/.test(entry.file)) { throw new Error(t("会话文件索引无效。")); }
      const text = await fs.readText(this.root + '/' + entry.file);
      const thread = JSON.parse(text) as ThreadData;
      if (thread.id !== entry.id) { throw new Error(t("会话索引与内容不一致。")); }
      threads.push(thread);
      if (initializeLegacy) { this.files.set(entry.id, entry.file); this.serialized.set(entry.id, text); }
    }
    manifest.data.threads = threads;
    const data = parseAppData(JSON.stringify(manifest.data));
    if (!initializeLegacy) { return data; }
    manifest.data.threads = [];
    this.manifest = manifest;
    // Recovery/normalization belongs to the loaded state, even for an inactive thread.
    this.capture.clear(); this.capture.capture(data);
    this.captureFailed = false;
    return data;
  }
  save(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): Promise<void> {
    // Capture synchronously, before any queued IO. Immutable strings can be shared across saves.
    // Failed candidates may have been rolled back by the caller. Re-capture its authoritative state.
    const mark = Diagnostics.begin();
    if (this.captureFailed) { this.capture.clear(); }
    const snapshot = this.capture.capture(data, this.captureFailed ? undefined : changedThreadIds, checkpoints);
    const header = snapshot.header; const next = snapshot.threads;
    this.captureFailed = false;
    if (Diagnostics.recording) { Diagnostics.end('storage.capture', mark, { threads: data.threads.length, changed: changedThreadIds ? changedThreadIds.length : data.threads.length, metadataChars: header.length }); }
    const saved = this.pendingSave.then(() => this.commit(header, next));
    // Keep the queue usable; the failed operation still rejects to its caller.
    this.pendingSave = saved.catch(() => { this.captureFailed = true; }); return saved;
  }
  private async commit(header: string, next: Map<string, string>): Promise<void> {
    if (!await fs.access(this.root)) { await fs.mkdir(this.root); }
    const entries: ThreadFile[] = [];
    const staged: string[] = [];
    let manifest: Manifest;
    try {
      for (const id of Array.from(next.keys())) {
        const text = next.get(id) as string;
        let name = this.files.get(id);
        if (!name || text !== this.serialized.get(id)) {
          name = util.generateRandomUUID() + '.json';
          const path = this.root + '/' + name;
          staged.push(path);
          await this.write(path, text);
        }
        entries.push({ id: id, file: name });
      }
      const edited: Manifest = { version: 2, data: JSON.parse(header) as AppData, threads: entries };
      manifest = mergeSavedConfiguration(this.manifest, edited);
      const index = JSON.stringify(manifest);
      await replaceFile(this.root + '/index.json', (path) => this.write(path, index));
    } catch (error) {
      for (const path of staged) { await tryCleanup(() => removeIfPresent(path)); }
      throw error as Error;
    }
    this.manifest = manifest;
    const old = Array.from(this.files.values());
    const retained = new Set<string>();
    this.files.clear(); this.serialized = next;
    for (const entry of entries) {
      this.files.set(entry.id, entry.file);
      retained.add(entry.file);
    }
    for (const file of old) {
      if (!retained.has(file)) {
        // The manifest already committed. Cleanup failure must remain visible without rolling it back.
        try { await fs.unlink(this.root + '/' + file); }
        catch (error) { Diagnostics.log('warn', 'storage', 'cleanup_failed', undefined, error as Error); }
      }
    }
  }
  private async write(path: string, text: string): Promise<void> {
    const mark = Diagnostics.begin();
    let bytes = 0;
    try {
      bytes = await taskpool.execute(writeConversationFile, path, text) as number;
    } finally { if (Diagnostics.recording) { Diagnostics.end('storage.write', mark, { bytes: bytes }); } }
  }
}

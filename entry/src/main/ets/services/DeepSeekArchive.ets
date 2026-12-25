import { withOpenFile } from './StorageAccess';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { ThreadData, emptyData, normalizeAppData } from '../model/Conversation';
import { Attachment } from '../model/Productivity';
import { DEEPSEEK_SESSION_PATH, DeepSeekDataError, DeepSeekFile, DeepSeekPlan, appendDeepSeekSession } from '../model/DeepSeekImport';
import { Diagnostics } from '../model/Diagnostics';
import { rollbackBackupActions, rollbackBackupFailure } from '../model/BackupImport';
import { t } from '../model/I18n';
import { Attachments } from './Attachments';
import { ZipArchive } from './ZipArchive';

interface DeepSeekManifest { export_format_version: number; }
export type PrepareImportedFiles = (threads: ThreadData[]) => Promise<() => Promise<void>>;
type CommitImport = (threads: ThreadData[], prepare: PrepareImportedFiles) => Promise<number>;
const MiB: number = 1024 * 1024;
export interface DeepSeekImportResult {
  imported: number;
  existing: number;
  skipped: number;
  skippedFiles: number;
}

export async function readDeepSeekPlan(zip: ZipArchive): Promise<DeepSeekPlan> {
  const manifest = zip.entry('manifest.json');
  if (!manifest) { throw new Error(t('请选择 DeepSeek 导出的会话 ZIP 文件。')); }
  const decoder = new util.TextDecoder('utf-8', { fatal: true, ignoreBOM: true });
  const header = JSON.parse(decoder.decodeToString(new Uint8Array(await zip.read(manifest, 64 * 1024)))) as DeepSeekManifest;
  if (!header || header.export_format_version !== 3) { throw new Error(t('此 DeepSeek 导出版本暂不支持。')); }
  const plan = new DeepSeekPlan();
  const sessions = new Set<string>();
  let jsonBytes = 0;
  let messages = 0;
  for (const entry of zip.entries()) {
    const match = DEEPSEEK_SESSION_PATH.exec(entry.name);
    if (!match) {
      if (/^chat_sessions\/[^/]+\.json$/i.test(entry.name)) { plan.skipped++; }
      continue;
    }
    if (sessions.has(match[1])) { plan.skipped++; continue; }
    if (entry.size > 16 * MiB) {
      Diagnostics.log('warn', 'backup', 'deepseek_session_invalid', { reason: 'session_size' });
      plan.skipped++;
      continue;
    }
    jsonBytes += entry.size;
    if (jsonBytes > 128 * MiB) { throw new Error(t('DeepSeek 导出包中的会话超过导入上限。')); }
    // A late validation failure must not leak partially converted branches or file references.
    const session = new DeepSeekPlan();
    let reason = 'session_read';
    try {
      const bytes = await zip.read(entry, 16 * MiB);
      reason = 'session_json';
      appendDeepSeekSession(session, match[1], decoder.decodeToString(new Uint8Array(bytes)));
      reason = 'session_validation';
      const snapshot = emptyData();
      snapshot.threads = session.threads;
      normalizeAppData(snapshot);
    } catch (error) {
      if (!(error instanceof DeepSeekDataError)) {
        Diagnostics.log('warn', 'backup', 'deepseek_session_invalid', { reason: reason });
      }
      plan.skipped++;
      continue;
    }
    plan.skipped += session.skipped;
    if (!session.threads.length) {
      if (!session.skipped) { plan.skipped++; }
      continue;
    }
    sessions.add(match[1]);
    for (const thread of session.threads) {
      messages += thread.messages.length;
      if (plan.threads.length >= 10000 || messages > 250000) { throw new Error(t('DeepSeek 导出包中的会话超过导入上限。')); }
      plan.threads.push(thread);
      for (const message of thread.messages) {
        const files = session.files.get(message.id);
        if (files) { plan.files.set(message.id, files); }
        const omitted = session.omittedFiles.get(message.id);
        if (omitted) { plan.omittedFiles.set(message.id, omitted); }
      }
    }
  }
  if (!plan.threads.length) { throw new Error(t('此 DeepSeek 导出包中没有可导入的会话。')); }
  return plan;
}

async function stageFiles(zip: ZipArchive, plan: DeepSeekPlan, threads: ThreadData[],
  result: DeepSeekImportResult): Promise<() => Promise<void>> {
  const saved = new Map<string, Attachment>();
  const unavailable = new Set<string>();
  const completed = new Set<string>();
  let bytes = 0;
  const rollback = async (): Promise<void> => {
    await rollbackBackupActions(Array.from(saved.values()).map(item => () => Attachments.discardImportedFile(item)));
  };
  const skip = (path: string, reason: string): undefined => {
    Diagnostics.log('warn', 'backup', 'deepseek_attachment_skipped', { reason: reason });
    unavailable.add(path);
    result.skippedFiles++;
    return undefined;
  };
  const stage = async (file: DeepSeekFile): Promise<Attachment | undefined> => {
    if (unavailable.has(file.path) || saved.has(file.path)) { return saved.get(file.path); }
    const entry = zip.entry(file.path);
    if (!entry) { return skip(file.path, 'attachment_missing'); }
    if (entry.size > 20 * MiB) { return skip(file.path, 'attachment_size'); }
    bytes += entry.size;
    if (bytes > 256 * MiB) { throw new Error(t('DeepSeek 导出包中的附件超过导入上限。')); }
    let content: ArrayBuffer;
    try { content = await zip.read(entry, 20 * MiB); }
    catch (_) { return skip(file.path, 'attachment_read'); }
    const attachment = await Attachments.saveImportedFile(content, file.name, file.image);
    if (!attachment) { return skip(file.path, 'attachment_image'); }
    saved.set(file.path, attachment);
    return attachment;
  };
  try {
    for (const thread of threads) {
      for (const message of thread.messages) {
        const files = plan.files.get(message.id);
        const omitted = plan.omittedFiles.get(message.id) || 0;
        if ((!files && !omitted) || completed.has(message.id)) { continue; }
        completed.add(message.id);
        result.skippedFiles += omitted;
        if (!files) { continue; }
        const attachments: Attachment[] = [];
        for (const file of files) {
          const attachment = await stage(file);
          if (attachment) { attachments.push(attachment); }
          else {
            const note = t('未能导入附件：{0}', [file.name.slice(0, 200)]);
            message.content += (message.content ? '\n\n' : '') + note;
            if (message.steps?.length === 1) { message.steps[0].content = message.content; }
          }
        }
        if (attachments.length) { message.attachments = attachments; }
      }
    }
  } catch (error) { await rollbackBackupFailure(error as Error, rollback); }
  return rollback;
}

export async function chooseDeepSeekArchive(context: common.UIAbilityContext, commit: CommitImport): Promise<DeepSeekImportResult | undefined> {
  const uris = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 1, fileSuffixFilters: ['DeepSeek|.zip'] });
  if (!uris.length) { return undefined; }
  return importDeepSeekArchive(uris[0], commit);
}

export async function importDeepSeekArchive(path: string,
  commit: (threads: ThreadData[], prepare: PrepareImportedFiles) => Promise<number>): Promise<DeepSeekImportResult> {
  return withOpenFile(path, fs.OpenMode.READ_ONLY, async (fd) => {
    const zip = await ZipArchive.readDirectory(fd);
    const plan = await readDeepSeekPlan(zip);
    const result: DeepSeekImportResult = { imported: 0, existing: 0, skipped: plan.skipped, skippedFiles: 0 };
    result.imported = await commit(plan.threads, (threads: ThreadData[]) => stageFiles(zip, plan, threads, result));
    if (result.imported >= 0) { result.existing = plan.threads.length - result.imported; }
    return result;
  });
}

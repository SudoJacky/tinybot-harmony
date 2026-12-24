import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { t } from '../model/I18n';
import { HubIdentity, SkillData, SkillFile, validHubIdentity, validSkillArchive } from '../model/Skills';
import { HUB_ARCHIVE_BYTES, HUB_ASSET_BYTES, HUB_EXPANDED_BYTES, HubFile, hubBinary, hubFileProblem, hubSize, hubNamespace } from '../model/SkillHub';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { writeBytes } from './FileBytes';
import { HubContent, HubPackages, HubProgress } from './SkillHub';
import { ZipArchive } from './ZipArchive';

export type HubFetch = (path: string, signal: Cancellation, limit: number, allowStorage: boolean) => Promise<ArrayBuffer>;

function overBudget(error: Error): boolean {
  const failure = error as ToolFailure;
  return failure.code === 'RESPONSE_BUDGET_EXCEEDED' ||
    (failure.code === 'LIMIT_EXCEEDED' && failure.recovery === 'increase_download_budget');
}

async function verified(bytes: ArrayBuffer, file: HubFile): Promise<HubContent> {
  const raw = new Uint8Array(bytes);
  let hex: string;
  try {
    const hash = cryptoFramework.createMd('SHA256');
    if (raw.length) { await hash.update({ data: raw }); }
    hex = Array.from((await hash.digest()).data).map((b: number) => b.toString(16).padStart(2, '0')).join('');
  } catch (error) {
    throw new Error(t('无法计算 {0} 的 SHA-256。', [file.path]) + ' ' + (error as Error).message);
  }
  if (file.size !== raw.length || hex !== file.sha256.toLowerCase()) {
    throw new ToolFailure('DIGEST_MISMATCH', t('文件校验失败，请重新打开详情。') + ' ' + file.path, 'inspect_service');
  }
  if (hubBinary(file.path)) { return { bytes: bytes }; }
  if (!raw.length) { return { bytes: bytes, text: '' }; }
  let text: string;
  try { text = new util.TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decodeToString(raw); }
  catch (_) { return { bytes: bytes }; }
  return { bytes: bytes, text: text.includes('\u0000') ? undefined : text };
}

async function member(zip: ZipArchive, file: HubFile): Promise<HubContent> {
  const entry = zip.entry(file.path);
  if (!entry || entry.size !== file.size) {
    throw new Error(t('文件校验失败，请重新打开详情。') + ' ' + file.path);
  }
  return verified(await zip.read(entry, HUB_ASSET_BYTES), file);
}

export function skillArchiveName(id: string): string {
  if (!validSkillArchive(id)) { throw new Error(t('SkillHub 来源信息无效。')); }
  return id + '.zip';
}

async function checkAssets(zip: ZipArchive, files: SkillFile[], signal: Cancellation, progress?: HubProgress): Promise<void> {
  let count = 0;
  let size = 0;
  for (const file of files) {
    signal.check();
    const asset = file.asset;
    if (!asset) { continue; }
    size += asset.size;
    if (size > HUB_EXPANDED_BYTES) { throw new Error(t('解压后超过 {0}，请在电脑上查看。', [hubSize(HUB_EXPANDED_BYTES)])); }
    await member(zip, { path: file.path, size: asset.size, sha256: asset.sha256 });
    count++;
    progress?.(count, file.path);
  }
  if (!count) { throw new Error(t('SkillHub 文件清单无效或包含重复路径。')); }
}

export async function verifySkillBackup(path: string, files: SkillFile[], signal: Cancellation): Promise<void> {
  const input = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
  try { await checkAssets(await ZipArchive.readDirectory(input.fd), files, signal); }
  finally { await fs.close(input); }
}

// Keep large bundles out of the frequently serialized conversation index. Never extract archive paths
// to the filesystem. Only a locally generated UUID is used as a filename.
export class NativeSkillPackages implements HubPackages {
  private root: string;
  private fetch: HubFetch;
  constructor(filesDir: string, fetch: HubFetch) {
    this.root = filesDir + '/skillhub';
    this.fetch = fetch;
  }

  private path(id: string): string {
    return this.root + '/' + skillArchiveName(id);
  }

  async available(id: string): Promise<boolean> { return fs.access(this.path(id)); }
  async remove(id: string): Promise<void> {
    const path = this.path(id);
    if (await fs.access(path)) { await fs.unlink(path); }
  }

  async remote(item: HubIdentity, file: HubFile, signal: Cancellation): Promise<HubContent> {
    if (!validHubIdentity(item)) { throw new Error(t('SkillHub 来源信息无效。')); }
    const issue = hubFileProblem(file);
    if (issue) { throw new Error(issue); }
    const route = 'v1/skills/' + encodeURIComponent(item.slug) + '/file?version=' + encodeURIComponent(item.version) +
      '&path=' + encodeURIComponent(file.path);
    try {
      const response: Promise<ArrayBuffer> = this.fetch(route + hubNamespace(item), signal, Math.max(file.size, 4096), true);
      const bytes = await response;
      signal.check();
      return await verified(bytes, file);
    } catch (error) {
      signal.check();
      // For colliding slugs the individual file endpoint can return another publisher's bytes.
      // Only the same namespace/version archive, checked against the original manifest, can supply this file.
      const code = (error as ToolFailure).code;
      if (!item.namespace || file.path === '_meta.json' || (code !== 'DIGEST_MISMATCH' && !overBudget(error as Error))) {
        throw error as Error;
      }
      let result: HubContent | undefined = undefined;
      await this.stage(item, util.generateRandomUUID(), signal, async (zip: ZipArchive): Promise<boolean> => {
        result = await member(zip, file);
        return false;
      });
      return result!;
    }
  }

  async local(id: string, file: SkillFile, signal: Cancellation): Promise<HubContent> {
    signal.check();
    const asset = file.asset;
    if (!asset || !await this.available(id)) {
      throw new ToolFailure('NOT_FOUND', t('本机缺少附件，请在“我的技能”中恢复。'), 'check_resource');
    }
    const input = await fs.open(this.path(id), fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const result = await member(await ZipArchive.readDirectory(input.fd),
        { path: file.path, sha256: asset.sha256, size: asset.size });
      signal.check();
      return result;
    } finally { await fs.close(input); }
  }

  async install(item: HubIdentity, files: HubFile[], skill: SkillData, signal: Cancellation, progress?: HubProgress): Promise<void> {
    const id = util.generateRandomUUID();
    const refs = files.filter((file) => file.path !== 'SKILL.md');
    const small = refs.reduce((sum, file) => sum + file.size, 0) <= 96 * 1024;
    const references: SkillFile[] = [];
    await this.stage(item, id, signal, async (zip: ZipArchive): Promise<boolean> => {
      const main = files.find((file) => file.path === 'SKILL.md')!;
      await member(zip, main);
      for (const file of refs) {
        signal.check();
        // The packaging service generates its own _meta.json. Get the publisher's exact version
        // from the single-file API whenever this path is part of the signed-off manifest.
        const meta = file.path === '_meta.json';
        const result = meta ? await this.remote(item, file, signal) : await member(zip, file);
        if (meta && result.text === undefined) { throw new Error(t('文件不是 UTF-8 文本。') + ' ' + file.path); }
        if ((small || meta) && result.text !== undefined) {
          references.push({ path: file.path, content: result.text });
        } else {
          references.push({ path: file.path, content: '', asset: {
            size: file.size, sha256: file.sha256, binary: result.text === undefined } });
        }
        progress?.(references.length + 1, file.path);
      }
      skill.files = references;
      if (references.some((file) => !!file.asset)) { skill.source!.archive = id; return true; }
      return false;
    });
  }

  async restore(id: string, item: HubIdentity, files: SkillFile[], signal: Cancellation, progress?: HubProgress): Promise<void> {
    await this.stage(item, id, signal, async (zip: ZipArchive): Promise<boolean> => {
      await checkAssets(zip, files, signal, progress);
      return true;
    });
  }

  private async stage(item: HubIdentity, id: string, signal: Cancellation, check: (zip: ZipArchive) => Promise<boolean>): Promise<void> {
    if (!validHubIdentity(item)) { throw new Error(t('SkillHub 来源信息无效。')); }
    signal.check();
    const target = this.path(id);
    const route = 'v1/download?slug=' + encodeURIComponent(item.slug) + '&version=' + encodeURIComponent(item.version) + hubNamespace(item);
    let bytes: ArrayBuffer;
    try {
      const response: Promise<ArrayBuffer> = this.fetch(route, signal, HUB_ARCHIVE_BYTES, true);
      bytes = await response;
    } catch (error) {
      if (overBudget(error as Error)) {
        throw new Error(t('技能压缩包超过 {0}。', [hubSize(HUB_ARCHIVE_BYTES)]));
      }
      throw error as Error;
    }
    signal.check();
    if (!await fs.access(this.root)) { await fs.mkdir(this.root, true); }
    const staging = this.path(util.generateRandomUUID()) + '.part';
    let moved = false;
    try {
      await writeBytes(staging, bytes);
      signal.check();
      const input = await fs.open(staging, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
      let retain = false;
      try { retain = await check(await ZipArchive.readDirectory(input.fd)); }
      finally { await fs.close(input); }
      signal.check();
      if (retain) { await fs.rename(staging, target); moved = true; }
    } finally {
      if (!moved && await fs.access(staging)) { await fs.unlink(staging); }
    }
  }
}

import { writeAll } from './FileWrite';
import { tryCleanup } from './ResourceCleanup';
import { useFile, withOpenFile } from './StorageAccess';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { Cancellation } from './Cancellation';

// v3: 8-byte magic, uint32 LE index length, UTF-8 index, raw blobs, SHA-256.
// Only the index is materialized. Binary I/O and hashing use 256 KiB chunks.
const MAGIC = 'TINYBOT3';
const CHUNK = 256 * 1024;
interface ArchiveIndex { metadata: string; sizes: number[]; }
interface VerifiedBlob { offset: number; length: number; digest: Uint8Array; }
export type BackupBlob = string | Uint8Array;

async function readExactly(fd: number, length: number, cancellation?: Cancellation, offset?: number): Promise<Uint8Array> {
  const result = new Uint8Array(length);
  let position = 0;
  while (position < length) {
    cancellation?.check();
    const buffer = new ArrayBuffer(Math.min(CHUNK, length - position));
    const count = offset === undefined ? await fs.read(fd, buffer) : await fs.read(fd, buffer, { offset: offset + position });
    if (count <= 0) { throw new Error(t('备份不完整或已损坏。')); }
    result.set(new Uint8Array(buffer, 0, count), position); position += count;
  }
  return result;
}

async function writePart(fd: number, bytes: Uint8Array, position: number, cancellation?: Cancellation): Promise<number> {
  await writeAll(fd, bytes, t('文件写入未完成。'), position, cancellation, CHUNK);
  return position + bytes.byteLength;
}

async function cleanupBackupArchive(directory: string): Promise<void> {
  try { await fs.rmdir(directory); }
  catch (error) { Diagnostics.log('warn', 'backup', 'cleanup_failed', undefined, error as Error); }
}

// Bind extraction to the original descriptor and check each blob again before returning its staged path.
// Changes made by another writer after archive verification cannot reach the restore target.
export class OpenBackupArchive {
  readonly metadata: string;
  readonly sizes: number[];
  private directory: string = '';
  private staged: Map<number, string> = new Map<number, string>();
  private stagedBytes: number = 0;
  private input: fs.File;
  private blobs: VerifiedBlob[];
  private cacheDir: string;
  private cancellation?: Cancellation;

  constructor(input: fs.File, index: ArchiveIndex, blobs: VerifiedBlob[], cacheDir: string, cancellation?: Cancellation) {
    this.metadata = index.metadata;
    this.sizes = index.sizes;
    this.input = input;
    this.blobs = blobs;
    this.cacheDir = cacheDir;
    this.cancellation = cancellation;
  }

  private async readBlob(index: number, consume: (chunk: Uint8Array, position: number) => Promise<void>): Promise<void> {
    this.cancellation?.check();
    const blob = this.blobs[index];
    if (!blob) { throw new Error(t('备份文件无效。')); }
    const hash = cryptoFramework.createMd('SHA256');
    let position = 0;
    while (position < blob.length) {
      const chunk = await readExactly(this.input.fd, Math.min(CHUNK, blob.length - position), this.cancellation, blob.offset + position);
      await hash.update({ data: chunk });
      await consume(chunk, position);
      position += chunk.length;
    }
    const actual = (await hash.digest()).data;
    if (!blob.digest.every((value, i) => value === actual[i])) { throw new Error(t('备份不完整或已损坏。')); }
    this.cancellation?.check();
  }

  async readText(index: number): Promise<string> {
    const decoder = new util.TextDecoder('utf-8', { fatal: true });
    const parts: string[] = [];
    await this.readBlob(index, async (chunk: Uint8Array): Promise<void> => {
      parts.push(decoder.decodeToString(chunk, { stream: true }));
    });
    parts.push(decoder.decodeToString(new Uint8Array(0), { stream: false }));
    return parts.join('');
  }

  async extract(index: number): Promise<string> {
    this.cancellation?.check();
    const cached = this.staged.get(index);
    if (cached !== undefined) { return cached; }
    if (!this.blobs[index]) { throw new Error(t('备份文件无效。')); }
    if (!this.directory) {
      const directory = this.cacheDir + '/restore-' + util.generateRandomUUID();
      await fs.mkdir(directory);
      this.directory = directory;
    }
    this.cancellation?.check();
    const path = this.directory + '/' + index;
    await withOpenFile(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW, async (fd) => {
      await this.readBlob(index, async (chunk: Uint8Array, position: number): Promise<void> => {
        await writePart(fd, chunk, position, this.cancellation);
      });
    });
    this.staged.set(index, path);
    this.stagedBytes += this.sizes[index];
    return path;
  }

  async close(): Promise<void> {
    try { await fs.close(this.input); }
    catch (error) { Diagnostics.log('warn', 'backup', 'cleanup_failed', undefined, error as Error); }
    finally { if (this.directory) { await cleanupBackupArchive(this.directory); } }
    Diagnostics.log('info', 'backup', 'archive_staged', { count: this.staged.size, bytes: this.stagedBytes });
  }
}

export async function writeBackupArchive(path: string, metadata: string, sources: BackupBlob[], cancellation?: Cancellation): Promise<void> {
  cancellation?.check();
  const sizes: number[] = [];
  for (const source of sources) {
    cancellation?.check();
    if (typeof source !== 'string') { sizes.push(source.byteLength); continue; }
    const stat = await fs.lstat(source);
    if (!stat.isFile() || stat.isSymbolicLink() || !Number.isSafeInteger(stat.size) || stat.size < 0) { throw new Error(t('备份文件无效。')); }
    sizes.push(stat.size);
  }
  const index: ArchiveIndex = { metadata: metadata, sizes: sizes };
  const bytes = new util.TextEncoder().encodeInto(JSON.stringify(index));
  const header = new Uint8Array(12);
  header.set(new util.TextEncoder().encodeInto(MAGIC));
  new DataView(header.buffer).setUint32(8, bytes.length, true);
  const output = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC | fs.OpenMode.NOFOLLOW);
  try {
    const size = await useFile(output, async (fd) => {
      const hash = cryptoFramework.createMd('SHA256');
      let position = await writePart(fd, header, 0, cancellation);
      await hash.update({ data: header });
      position = await writePart(fd, bytes, position, cancellation); await hash.update({ data: bytes });
      for (let index = 0; index < sources.length; index++) {
        cancellation?.check();
        const source = sources[index];
        if (typeof source !== 'string') {
          position = await writePart(fd, source, position, cancellation);
          await hash.update({ data: source }); continue;
        }
        await withOpenFile(source, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW, async (input) => {
          const stat = await fs.stat(input);
          if (!stat.isFile() || stat.size !== sizes[index]) { throw new Error(t('备份期间文件发生变化，请重试。')); }
          let remaining = sizes[index];
          while (remaining > 0) {
            cancellation?.check();
            const chunk = await readExactly(input, Math.min(CHUNK, remaining));
            position = await writePart(fd, chunk, position, cancellation); await hash.update({ data: chunk });
            remaining -= chunk.length;
          }
          if (await fs.read(input, new ArrayBuffer(1)) !== 0 || Number((await fs.stat(input)).mtime) !== Number(stat.mtime)) {
            throw new Error(t('备份期间文件发生变化，请重试。'));
          }
        });
      }
      cancellation?.check();
      position = await writePart(fd, (await hash.digest()).data, position, cancellation);
      await fs.fsync(fd);
      return position;
    });
    Diagnostics.log('info', 'backup', 'archive_written', { count: sources.length, bytes: size });
  } catch (error) {
    Diagnostics.log('error', 'backup', 'archive_write_failed', undefined, error as Error);
    await tryCleanup(() => fs.unlink(path));
    throw error as Error;
  }
}

// Unknown magic is handled only by the v1/v2 JSON reader, never as v3.
// Verify the entire archive even when the restore needs only a subset of its blobs.
export async function openBackupArchive(path: string, cacheDir: string,
  authorize?: (metadata: string, fileCount: number) => Promise<void>, cancellation?: Cancellation): Promise<OpenBackupArchive | undefined> {
  cancellation?.check();
  const input = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
  let archive: OpenBackupArchive | undefined;
  try { archive = await readArchive(input, cacheDir, authorize, cancellation); }
  catch (error) {
    await tryCleanup(() => fs.close(input));
    throw error as Error;
  }
  // The v3 reader takes ownership. A legacy JSON backup is reopened as text.
  if (!archive) { await fs.close(input); }
  return archive;
}

async function readArchive(input: fs.File, cacheDir: string,
  authorize?: (metadata: string, fileCount: number) => Promise<void>, cancellation?: Cancellation): Promise<OpenBackupArchive | undefined> {
  const stat = await fs.stat(input.fd);
  if (!stat.isFile()) { throw new Error(t('备份文件无效。')); }
  if (stat.size < 12) { return undefined; }
  const header = await readExactly(input.fd, 12, cancellation);
  if (!header.slice(0, 8).every((value, index) => value === MAGIC.charCodeAt(index))) { return undefined; }
  const length = new DataView(header.buffer).getUint32(8, true);
  if (length === 0 || length + 44 > stat.size) { throw new Error(t('备份不完整或已损坏。')); }
  const bytes = await readExactly(input.fd, length, cancellation);
  const index = JSON.parse(new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes)) as ArchiveIndex;
  if (!index || typeof index.metadata !== 'string' || !Array.isArray(index.sizes)) {
    throw new Error(t('备份格式无效。'));
  }
  let total = length + 44;
  for (const size of index.sizes) {
    if (!Number.isSafeInteger(size) || size < 0) { throw new Error(t('备份文件无效。')); }
    total += size;
    if (!Number.isSafeInteger(total) || total > stat.size) { throw new Error(t('备份不完整或已损坏。')); }
  }
  if (total !== stat.size) { throw new Error(t('备份不完整或已损坏。')); }
  cancellation?.check();
  if (authorize) { await authorize(index.metadata, index.sizes.length); }
  cancellation?.check();
  const blobs: VerifiedBlob[] = [];
  const hash = cryptoFramework.createMd('SHA256');
  await hash.update({ data: header }); await hash.update({ data: bytes });
  let offset = header.length + bytes.length;
  for (const size of index.sizes) {
    cancellation?.check();
    const blob = cryptoFramework.createMd('SHA256');
    let remaining = size;
    while (remaining > 0) {
      const chunk = await readExactly(input.fd, Math.min(CHUNK, remaining), cancellation);
      await hash.update({ data: chunk });
      await blob.update({ data: chunk });
      remaining -= chunk.length;
    }
    blobs.push({ offset: offset, length: size, digest: (await blob.digest()).data });
    offset += size;
  }
  const expected = await readExactly(input.fd, 32, cancellation);
  const actual = (await hash.digest()).data;
  if (!expected.every((value, index) => value === actual[index]) || await fs.read(input.fd, new ArrayBuffer(1)) !== 0) {
    throw new Error(t('备份不完整或已损坏。'));
  }
  cancellation?.check();
  Diagnostics.log('info', 'backup', 'archive_verified', { count: blobs.length, bytes: total });
  return new OpenBackupArchive(input, index, blobs, cacheDir, cancellation);
}

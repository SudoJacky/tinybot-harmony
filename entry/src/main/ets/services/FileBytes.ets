import { fileIo as fs } from '@kit.CoreFileKit';
import { t } from '../model/I18n';
import { Cancellation } from './Cancellation';
import { writeAll } from './FileWrite';
import { tryCleanup } from './ResourceCleanup';
import { useFile, withOpenFile } from './StorageAccess';

const READ_CHUNK_BYTES = 256 * 1024;

export async function readBounded(fd: number, maximum: number, cancellation?: Cancellation): Promise<ArrayBuffer> {
  cancellation?.check();
  const stat = await fs.stat(fd);
  if (!stat.isFile() || stat.size > maximum) { throw new Error(t('文件超出读取上限。')); }
  let bytes = new Uint8Array(stat.size + 1);
  let length = 0;
  while (length <= maximum) {
    cancellation?.check();
    if (length === bytes.length) {
      const grown = new Uint8Array(Math.min(maximum + 1, Math.max(bytes.length * 2, READ_CHUNK_BYTES)));
      grown.set(bytes);
      bytes = grown;
    }
    const buffer = new ArrayBuffer(Math.min(READ_CHUNK_BYTES, bytes.length - length));
    const count = await fs.read(fd, buffer);
    cancellation?.check();
    if (count === 0) { return bytes.buffer.slice(0, length); }
    bytes.set(new Uint8Array(buffer, 0, count), length);
    length += count;
  }
  throw new Error(t('文件超出读取上限。'));
}

export function readBoundedFile(path: string, maximum: number, cancellation?: Cancellation): Promise<ArrayBuffer> {
  return withOpenFile(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW, (fd) => readBounded(fd, maximum, cancellation));
}

export async function writeBytes(path: string, bytes: ArrayBuffer): Promise<void> {
  await withOpenFile(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC, async (fd) => {
    await writeAll(fd, new Uint8Array(bytes), t('文件写入未完成。'), 0);
    await fs.fsync(fd);
  });
}

// Native copying preserves binary bytes and avoids loading a whole attachment into JS memory.
export async function copyFileBytes(source: string, destination: string): Promise<number> {
  return withOpenFile(source, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW, (fd) => copyOpenFileBytes(fd, destination));
}

// The caller owns the source descriptor, including when it came from a granted URI.
export async function copyOpenFileBytes(fd: number, destination: string): Promise<number> {
  const stat = await fs.stat(fd);
  if (!stat.isFile()) { throw new Error(t('请选择普通文件。')); }
  if (await fs.access(destination)) { throw new Error('The destination already exists: ' + destination); }
  const output = await fs.open(destination, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
  try {
    await useFile(output, async (target) => {
      await fs.copyFile(fd, target);
      if ((await fs.stat(target)).size !== stat.size) { throw new Error(t('文件写入未完成。')); }
      await fs.fsync(target);
    });
    return stat.size;
  } catch (error) {
    await tryCleanup(() => fs.unlink(destination));
    throw error as Error;
  }
}

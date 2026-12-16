import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Cancellation } from './Cancellation';

const COPY_CHUNK: number = 1024 * 1024;
export const LINUX_TREE_OFFSET: number = 4 * 1024 * 1024;

async function createDisk(path: string, bytes: number, warmShellTools: boolean = false): Promise<void> {
  const file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    await fs.truncate(file.fd, bytes);
    if (warmShellTools) {
      // The supervisor reads this hint once at boot. Task metadata travels over serial.
      const marker = new util.TextEncoder().encodeInto('TBW1');
      await writeLinuxBytes(file.fd, marker.buffer as ArrayBuffer, 0);
      await fs.fsync(file.fd);
    }
  } finally { await fs.close(file); }
}

export async function createLinuxDisks(dir: string, bytes: number, warmShellTools: boolean): Promise<void> {
  await createDisk(dir + '/exchange', bytes, warmShellTools);
  await createDisk(dir + '/workspace', bytes);
  await createDisk(dir + '/terminal', Math.min(bytes, 1024 * 1024 * 1024));
}

export async function resetLinuxDisk(fd: number, bytes: number): Promise<void> {
  await fs.truncate(fd, 0);
  await fs.truncate(fd, bytes);
}

export async function writeLinuxBytes(fd: number, bytes: ArrayBuffer, offset: number): Promise<void> {
  let written = 0;
  while (written < bytes.byteLength) {
    const count = await fs.write(fd, written === 0 ? bytes : bytes.slice(written), { offset: offset + written });
    if (count <= 0) { throw new Error('Incomplete Linux request'); }
    written += count;
  }
}

export async function readLinuxBytes(fd: number, buffer: ArrayBuffer, offset: number): Promise<void> {
  const size = buffer.byteLength;
  let read = await fs.read(fd, buffer, { offset: offset });
  if (read <= 0) { throw new Error('Incomplete Linux receipt'); }
  if (read === size) { return; }
  const bytes = new Uint8Array(buffer);
  while (read < size) {
    const chunk = new ArrayBuffer(size - read);
    const count = await fs.read(fd, chunk, { offset: offset + read });
    if (count <= 0) { throw new Error('Incomplete Linux receipt'); }
    bytes.set(new Uint8Array(chunk, 0, count), read);
    read += count;
  }
}

export async function copyLinuxBytes(source: number, destination: number, sourceOffset: number, destinationOffset: number,
  length: number, signal: Cancellation): Promise<void> {
  if (length === 0) { return; }
  let copied = 0;
  let bytes = new ArrayBuffer(Math.min(COPY_CHUNK, length));
  while (copied < length) {
    signal.check();
    // Every write is awaited. Only the shorter last chunk needs another buffer.
    const remaining = length - copied;
    if (remaining < bytes.byteLength) { bytes = new ArrayBuffer(remaining); }
    await readLinuxBytes(source, bytes, sourceOffset + copied);
    signal.check();
    await writeLinuxBytes(destination, bytes, destinationOffset + copied);
    copied += bytes.byteLength;
  }
}

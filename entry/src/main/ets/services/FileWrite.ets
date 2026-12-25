import { fileIo as fs } from '@kit.CoreFileKit';
import { Cancellation } from './Cancellation';

// Full writes reuse their source buffer. A partial write or a view into a
// larger buffer needs a copy because the native API has no source offset.
const MAX_COPY_BYTES = 256 * 1024;

function pendingBytes(bytes: Uint8Array, written: number, limit: number): ArrayBuffer {
  if (written === 0 && bytes.byteLength === bytes.buffer.byteLength && bytes.byteLength <= limit) {
    return bytes.buffer as ArrayBuffer;
  }
  const start = bytes.byteOffset + written;
  const length = Math.min(bytes.byteLength - written, limit, MAX_COPY_BYTES);
  return bytes.buffer.slice(start, start + length) as ArrayBuffer;
}

export function writeAllSync(fd: number, bytes: Uint8Array): number {
  let written = 0;
  while (written < bytes.byteLength) {
    const count = fs.writeSync(fd, pendingBytes(bytes, written, bytes.byteLength));
    if (count <= 0) { throw new Error('File write made no progress.'); }
    written += count;
  }
  return written;
}

export async function writeAll(fd: number, bytes: Uint8Array, failure: string,
  offset?: number, cancellation?: Cancellation, limit: number = bytes.byteLength): Promise<void> {
  let written = 0;
  while (written < bytes.byteLength) {
    cancellation?.check();
    const remaining = pendingBytes(bytes, written, limit);
    // Append-only descriptors must keep their native cursor.
    const count = offset === undefined ? await fs.write(fd, remaining) :
      await fs.write(fd, remaining, { offset: offset + written });
    if (count <= 0) { throw new Error(failure); }
    written += count;
  }
}

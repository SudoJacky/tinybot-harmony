import { writeAll } from './FileWrite';
import { withOpenFile } from './StorageAccess';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

// The UI submits an immutable string. Encoding, buffer copies and filesystem work
// belong to the worker; a worker/IO failure rejects the original save barrier.
@Concurrent
export async function writeConversationFile(path: string, text: string): Promise<number> {
  const bytes = new util.TextEncoder().encodeInto(text);
  return withOpenFile(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC, async (fd) => {
    await writeAll(fd, bytes, 'Conversation file write made no progress.', 0);
    await fs.fsync(fd);
    return bytes.byteLength;
  });
}

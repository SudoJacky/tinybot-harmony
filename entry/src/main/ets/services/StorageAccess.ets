import { relationalStore } from '@kit.ArkData';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Diagnostics } from '../model/Diagnostics';
import { tryCleanup, tryCleanupSync, withCleanup } from './ResourceCleanup';

export function useFile<T>(file: fs.File, use: (fd: number) => Promise<T>): Promise<T> {
  return withCleanup(() => use(file.fd), () => fs.close(file));
}

export async function withOpenFile<T>(path: string, mode: number, use: (fd: number) => Promise<T>): Promise<T> {
  return useFile(await fs.open(path, mode), use);
}

export async function removeIfPresent(path: string): Promise<void> {
  if (await fs.access(path)) { await fs.unlink(path); }
}

export function withTemporaryFile<T>(path: string, use: (path: string) => Promise<T>): Promise<T> {
  return withCleanup(() => use(path), () => removeIfPresent(path));
}

// For serialized writes to a single path. The published file remains intact
// until the writer and its close have both completed.
export async function replaceFile(path: string, write: (temporary: string) => Promise<void>): Promise<void> {
  const temporary = path + '.tmp';
  try {
    await write(temporary);
    await fs.rename(temporary, path);
  } catch (error) {
    await tryCleanup(() => removeIfPresent(temporary));
    throw error as Error;
  }
}

export function readRows<T>(rows: relationalStore.ResultSet, read: () => T): T {
  let result: T;
  try { result = read(); }
  catch (error) {
    tryCleanupSync(() => rows.close());
    throw error as Error;
  }
  rows.close();
  return result;
}

export async function inTransaction<T>(store: relationalStore.RdbStore,
  write: (transaction: relationalStore.Transaction) => Promise<T>): Promise<T> {
  const transaction = await store.createTransaction();
  try {
    const result = await write(transaction);
    await transaction.commit();
    return result;
  } catch (error) {
    try { await transaction.rollback(); }
    catch (rollback) { Diagnostics.log('error', 'storage', 'database_rollback_failed', undefined, rollback as Error); }
    throw error as Error;
  }
}

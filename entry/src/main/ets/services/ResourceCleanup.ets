import { Diagnostics } from '../model/Diagnostics';

// Use only after failure or final publication. Cleanup must not replace the
// original error or cause a completed user operation to be repeated.
export async function tryCleanup(cleanup: () => Promise<void>): Promise<void> {
  try { await cleanup(); }
  catch (error) { Diagnostics.log('warn', 'app', 'resource_release_failed', undefined, error as Error); }
}

export function tryCleanupSync(cleanup: () => void): void {
  try { cleanup(); }
  catch (error) { Diagnostics.log('warn', 'app', 'resource_release_failed', undefined, error as Error); }
}

// Before publication a failed close is itself an error. If the operation
// already failed, still release the resource and propagate the original cause.
export async function withCleanup<T>(operation: () => Promise<T>, release: () => Promise<void>): Promise<T> {
  let result: T;
  try { result = await operation(); }
  catch (error) {
    await tryCleanup(release);
    throw error as Error;
  }
  await release();
  return result;
}

export function withCleanupSync<T>(operation: () => T, release: () => void): T {
  let result: T;
  try { result = operation(); }
  catch (error) {
    tryCleanupSync(release);
    throw error as Error;
  }
  release();
  return result;
}

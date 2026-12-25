import { preferences } from '@kit.ArkData';
import { Diagnostics } from '../model/Diagnostics';

export interface PreferenceChange {
  key: string;
  value: preferences.ValueType;
}

export function savePreference(store: preferences.Preferences, key: string, value: preferences.ValueType): void {
  savePreferences(store, [{ key: key, value: value }]);
}

// Preferences updates the in-memory view before flushSync persists it. Restore
// missing keys as missing so a later flush or backup merge cannot publish defaults.
export function savePreferences(store: preferences.Preferences, changes: PreferenceChange[]): void {
  if (!changes.length) { return; }
  const previous: (preferences.ValueType | undefined)[] = [];
  try {
    for (const change of changes) {
      previous.push(store.hasSync(change.key) ? store.getSync(change.key, change.value) : undefined);
      store.putSync(change.key, change.value);
    }
    store.flushSync();
  } catch (error) {
    let restored = true;
    for (let i = previous.length - 1; i >= 0; i--) {
      const key = changes[i].key, value = previous[i];
      try {
        if (value === undefined) { store.deleteSync(key); }
        else { store.putSync(key, value); }
      } catch (rollback) {
        restored = false;
        Diagnostics.log('error', 'storage', 'preference_rollback_failed', undefined, rollback as Error);
      }
    }
    if (previous.length && restored) {
      try { store.flushSync(); }
      catch (rollback) { Diagnostics.log('error', 'storage', 'preference_rollback_failed', undefined, rollback as Error); }
    }
    throw error as Error;
  }
}

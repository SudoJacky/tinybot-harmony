// Snapshots contain acyclic JSON data. Copy containers only, without serializing message
// bodies, images or other large strings. Preserve the wire format's handling of empty slots.
export function copyData<T extends Object>(source: T): T {
  return copyValue(source) as T;
}

function copyValue(value: Object | null | undefined): Object | null {
  if (value === undefined || value === null || typeof value === 'function') { return null; }
  if (typeof value === 'number') { return Number.isFinite(value) ? value || 0 : null; }
  if (typeof value !== 'object') { return value; }
  if (Array.isArray(value)) {
    const items = new Array<Object | null>(value.length);
    for (let index = 0; index < value.length; index++) { items[index] = copyValue(value[index]); }
    return items;
  }
  const fields = value as Record<string, Object | null | undefined>;
  const keys = Object.keys(fields);
  // A computed key creates an own data property, even for a provider-supplied "__proto__".
  const result: Record<string, Object | null> = keys.includes('__proto__') ? { ['__proto__']: null } : {};
  for (const key of keys) {
    const item = fields[key];
    if (item === undefined || typeof item === 'function') { continue; }
    result[key] = copyValue(item);
  }
  return result;
}

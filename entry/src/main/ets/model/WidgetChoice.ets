export interface ChoiceTarget { flip?: boolean; id: string; label: string; x: number; y: number; w: number; h: number; }
export interface ChoiceEdit { scope: string; revision: string; value: Object | null; }
export interface StoredChoice { target: ChoiceTarget; picture: string; }

export function choiceTargets(message: string): ChoiceTarget[] {
  return checkedTargets(JSON.parse(message) as ChoiceTarget[]);
}

function checkedTargets(items: ChoiceTarget[]): ChoiceTarget[] {
  if (!Array.isArray(items) || items.length > 32) { throw new Error('Invalid widget choices'); }
  const ids = new Set<string>();
  for (const t of items) {
    if (!t || (t.flip !== undefined && typeof t.flip !== 'boolean') || !/^(?:[a-zA-Z][\w-]{0,63}|@\d{1,5})$/.test(t.id) || ids.has(t.id) || typeof t.label !== 'string' || !t.label || t.label.length > 96 ||
      ![t.x, t.y, t.w, t.h].every((n: number) => Number.isFinite(n)) || t.x < 0 || t.y < 0 ||
      t.w <= 0 || t.h <= 0 || t.x + t.w > 1.001 || t.y + t.h > 1.001) { throw new Error('Invalid widget choice bounds'); }
    ids.add(t.id);
  }
  return items;
}

export interface ChoiceResult extends ChoiceEdit { targets: ChoiceTarget[]; }
interface ChoiceReport extends ChoiceResult { target: ChoiceTarget; }

export function choiceEdit(message: string, expected: ChoiceTarget): ChoiceResult | undefined {
  if (!message || message === 'null') { return undefined; }
  const edit = JSON.parse(message) as ChoiceReport;
  if (!edit || !['shared', 'placement'].includes(edit.scope) || typeof edit.revision !== 'string' ||
    !edit.revision || edit.revision.length > 128 || edit.value === undefined ||
    (edit.value !== null && typeof edit.value !== 'object') || message.length > 16384) { throw new Error('Invalid widget choice state'); }
  const actual = edit.target;
  if (!actual || actual.id !== expected.id || actual.label !== expected.label ||
    [actual.x - expected.x, actual.y - expected.y, actual.w - expected.w, actual.h - expected.h].some((n: number) => !Number.isFinite(n) || Math.abs(n) > 0.01)) {
    return undefined;
  }
  return { scope: edit.scope, revision: edit.revision, value: edit.value, targets: checkedTargets(edit.targets) };
}

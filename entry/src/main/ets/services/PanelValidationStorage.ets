import { copyData } from '../model/DataCopy';
import { WebUiStorage, WebUiSnapshot } from '../model/WebUi';
import { validatePanelViewState } from '../model/LifePanel';

// Each validation width gets its own detached state. Tests never write live card data.
export class PanelValidationStorage implements WebUiStorage {
  private snapshot: WebUiSnapshot;
  private sequence: number = 0;
  constructor(initial: WebUiSnapshot) { this.snapshot = copyData(initial); }
  async load(): Promise<WebUiSnapshot> { return copyData(this.snapshot); }
  async save(value: Object | null, revision: string): Promise<WebUiSnapshot> {
    if (revision !== this.snapshot.revision) { throw new Error('Test state revision conflict'); }
    const next: WebUiSnapshot = { value: value, revision: 'test-' + (++this.sequence) };
    validatePanelViewState(next); this.snapshot = copyData(next);
    return this.load();
  }
}

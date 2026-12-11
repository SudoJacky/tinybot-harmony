import { CollaborationHistoryEntry } from '../model/DeviceCollaboration';
import { NativeData } from './NativeData';

const SCOPE = 'collaboration-history';

export class CollaborationHistory {
  private readonly data: NativeData;

  constructor(data: NativeData) { this.data = data; }

  async load(): Promise<CollaborationHistoryEntry[]> {
    const records = await (await this.data.open()).readScope(SCOPE);
    return Array.from(records.values()).map((text) => JSON.parse(text) as CollaborationHistoryEntry);
  }

  async save(entry: CollaborationHistoryEntry): Promise<void> {
    await (await this.data.open()).commit([{ scope: SCOPE, id: entry.id, text: JSON.stringify(entry) }]);
  }

  async remove(id: string): Promise<void> {
    await (await this.data.open()).commit([{ scope: SCOPE, id: id }]);
  }
}

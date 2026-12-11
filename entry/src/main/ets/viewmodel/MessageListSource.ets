import { MessageViewModel } from './SessionViewModels';
import { MessageData } from '../model/Conversation';

// LazyForEach owns mounted rows; the existing view models retain disclosure and saved UI state.
export class MessageListSource implements IDataSource {
  private messages: MessageData[] = [];
  private project?: (index: number, record: MessageData) => MessageViewModel | undefined;
  private start: number = 0;
  private end: number = 0;
  private threadId: string = '';
  private listeners: DataChangeListener[] = [];
  // ThreadViewModel replaces the array when its message membership changes.
  update(threadId: string, messages: MessageData[], limit: number = messages.length, replaceSuffix: boolean = false,
    windowEnd: number = messages.length, project?: (index: number, record: MessageData) => MessageViewModel | undefined): void {
    this.project = project;
    const end = Math.min(messages.length, windowEnd);
    const start = Math.max(0, end - limit);
    const sameThread = threadId === this.threadId;
    if (sameThread && this.messages === messages && this.start === start && this.end === end) { return; }
    const previousCount = this.totalCount();
    const count = end - start;
    const added = count - previousCount;
    const operations: DataOperation[] = [];
    if (replaceSuffix && sameThread && start === this.start) {
      let prefix = 0;
      while (prefix < Math.min(previousCount, count) && this.messages[this.start + prefix] === messages[start + prefix]) {
        prefix++;
      }
      // Batched operations address the original list. Insert at its end so the
      // addition and the removed suffix have disjoint indexes.
      if (prefix < previousCount) { operations.push({ type: DataOperationType.DELETE, index: prefix, count: previousCount - prefix }); }
      if (prefix < count) { operations.push({ type: DataOperationType.ADD, index: previousCount, count: count - prefix }); }
    } else if (sameThread && added >= 0 && this.matches(messages, start)) {
      if (added > 0) { operations.push({ type: DataOperationType.ADD, index: previousCount, count: added }); }
    } else if (sameThread && added > 0 && this.matches(messages, start + added)) {
      // Older history extends the front of the same list. Retain the visible rows and their position.
      operations.push({ type: DataOperationType.ADD, index: 0, count: added });
    } else {
      operations.push({ type: DataOperationType.RELOAD });
    }
    this.threadId = threadId; this.messages = messages; this.start = start; this.end = end;
    if (operations.length > 0) {
      for (const listener of this.listeners) { listener.onDatasetChange(operations); }
    }
  }
  private matches(messages: MessageData[], start: number): boolean {
    if (this.messages === messages && this.start === start) { return true; }
    for (let index = 0; index < this.totalCount(); index++) {
      if (this.messages[this.start + index] !== messages[start + index]) { return false; }
    }
    return true;
  }
  totalCount(): number { return this.end - this.start; }
  getData(index: number): MessageViewModel | undefined {
    if (index < 0 || index >= this.totalCount()) { return undefined; }
    const position = this.start + index;
    const record = this.messages[position];
    return this.project ? this.project(position, record) : record as MessageViewModel;
  }
  indexOf(id: string): number {
    for (let i = this.start; i < this.end; i++) {
      if (this.messages[i].id === id) { return i - this.start; }
    }
    return -1;
  }
  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) { this.listeners.push(listener); }
  }
  unregisterDataChangeListener(listener: DataChangeListener): void {
    this.listeners = this.listeners.filter((item) => item !== listener);
  }
}

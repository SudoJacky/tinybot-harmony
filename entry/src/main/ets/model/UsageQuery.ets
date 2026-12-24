import { RequestUsage } from './Usage';
import { UsageAccumulator, UsageFilter, UsageGroup, UsageStatistics, addUsageGroup, compareUsage, matchesUsage, usageStart } from './UsageStatistics';

export const USAGE_PAGE_SIZE = 30;
export interface UsageCursor { id: string; startedAt: number; }
export class UsageRequestPage {
  records: RequestUsage[] = [];
  next?: UsageCursor;
}
export class UsageOptions {
  providers: string[] = [];
  models: string[] = [];
  sessions: UsageGroup[] = [];
}
interface UsageIndex {
  threads: Map<string, RequestUsage[]>;
  models: Map<string, Set<string>>;
  providers: string[];
  allModels: string[];
  sessions: UsageGroup[];
}

// Yield between bounded batches so navigation and incoming stream updates can run.
export async function usageYield(): Promise<void> { await new Promise<void>((resolve) => setTimeout(resolve, 0)); }
export class UsageQuery {
  private records: RequestUsage[];
  private alive: boolean = true;
  private lookup?: Promise<UsageIndex>;
  private ordered: Map<string, Promise<RequestUsage[]>> = new Map();
  constructor(records: RequestUsage[]) { this.records = records; }
  cancel(): void { this.alive = false; }
  private check(current?: () => boolean): void { if (!this.alive || (current && !current())) { throw new Error('Usage query superseded'); } }
  private async scan(filter: UsageFilter, visit: (item: RequestUsage) => void, current?: () => boolean): Promise<void> {
    const records = await this.recordsFor(filter.threadId);
    this.check(current);
    const start = usageStart(filter);
    let batchStarted = Date.now();
    for (let index = 0; index < records.length; index++) {
      if (index % 64 === 0 && (index === 0 || Date.now() - batchStarted >= 4)) { await usageYield(); this.check(current); batchStarted = Date.now(); }
      const item = records[index];
      if (matchesUsage(item, filter, start)) { visit(item); }
    }
  }
  async summary(filter: UsageFilter, current?: () => boolean): Promise<UsageStatistics> {
    const builder = new UsageAccumulator(filter);
    await this.scan(filter, (item: RequestUsage) => builder.push(item), current);
    this.check(current);
    return builder.finish();
  }
  async options(provider: string, current?: () => boolean): Promise<UsageOptions> {
    const index = await this.index();
    this.check(current);
    const options = new UsageOptions();
    options.providers = index.providers;
    options.models = provider ? Array.from(index.models.get(provider) || []).sort() : index.allModels;
    options.sessions = index.sessions;
    return options;
  }
  private index(): Promise<UsageIndex> {
    if (!this.lookup) { this.lookup = this.buildIndex(); }
    return this.lookup;
  }
  private async recordsFor(thread: string): Promise<RequestUsage[]> {
    return thread ? (await this.index()).threads.get(thread) || [] : this.records;
  }
  private async buildIndex(): Promise<UsageIndex> {
    const allModels = new Set<string>(); const models = new Map<string, Set<string>>();
    const threads = new Map<string, RequestUsage[]>(); const sessions = new Map<string, UsageGroup>();
    let batchStarted = Date.now();
    for (let index = 0; index < this.records.length; index++) {
      if (index % 64 === 0 && (index === 0 || Date.now() - batchStarted >= 4)) { await usageYield(); this.check(); batchStarted = Date.now(); }
      const item = this.records[index];
      allModels.add(item.model);
      let providerModels = models.get(item.provider);
      if (!providerModels) { providerModels = new Set<string>(); models.set(item.provider, providerModels); }
      providerModels.add(item.model);
      const key = item.origin?.threadId || 'unassigned';
      let entries = threads.get(key);
      if (!entries) { entries = []; threads.set(key, entries); }
      entries.push(item);
      let session = sessions.get(key);
      if (!session) { session = new UsageGroup(); session.key = key; sessions.set(key, session); }
      if (item.startedAt >= session.startedAt) { session.label = item.origin?.threadTitle || session.label; session.startedAt = item.startedAt; }
    }
    return { threads: threads, models: models, providers: Array.from(models.keys()).sort(), allModels: Array.from(allModels).sort(),
      sessions: Array.from(sessions.values()).sort((a, b) => b.startedAt - a.startedAt || a.key.localeCompare(b.key)) };
  }
  async turns(filter: UsageFilter, thread: string, current?: () => boolean): Promise<UsageGroup[]> {
    if (!thread) { this.check(current); return []; }
    const scoped: UsageFilter = { range: filter.range, now: filter.now, provider: filter.provider, model: filter.model, threadId: thread };
    const turns: UsageGroup[] = [];
    const index = new Map<string, UsageGroup>();
    await this.scan(scoped, (item: RequestUsage) => {
      addUsageGroup(turns, index, item.origin?.turnId || 'unassigned', item.origin?.turnLabel || '', item);
    }, current);
    this.check(current);
    return turns.sort((a, b) => b.startedAt - a.startedAt || a.key.localeCompare(b.key));
  }
  private requestOrder(scope: string): Promise<RequestUsage[]> {
    const cached = this.ordered.get(scope);
    if (cached) { return cached; }
    const order = this.recordsFor(scope).then((records) => this.sortRequests(records));
    this.ordered.set(scope, order);
    return order;
  }

  async page(filter: UsageFilter, cursor?: UsageCursor, thread: string = '', turn: string = '', current?: () => boolean): Promise<UsageRequestPage> {
    const result = new UsageRequestPage();
    const scope = thread || filter.threadId;
    const records = await this.requestOrder(scope);
    this.check(current);
    const start = usageStart(filter);
    let low = 0; let high = records.length;
    while (low < high) {
      const middle = Math.floor((low + high) / 2);
      const item = records[middle];
      if (item.startedAt > filter.now || (cursor && (item.startedAt > cursor.startedAt ||
        (item.startedAt === cursor.startedAt && item.id.localeCompare(cursor.id) <= 0)))) { low = middle + 1; }
      else { high = middle; }
    }
    let batchStarted = Date.now();
    for (let index = low; index < records.length; index++) {
      if (index % 64 === 0 && Date.now() - batchStarted >= 4) { await usageYield(); batchStarted = Date.now(); }
      this.check(current); const item = records[index];
      if (filter.range !== 3 && item.startedAt < start) { break; }
      if (!matchesUsage(item, filter, start) ||
        (turn && (item.origin?.turnId || 'unassigned') !== turn)) { continue; }
      if (result.records.length === USAGE_PAGE_SIZE) {
        const last = result.records[USAGE_PAGE_SIZE - 1];
        result.next = { id: last.id, startedAt: last.startedAt };
        break;
      }
      result.records.push(item);
    }
    this.check(current); return result;
  }
  private async sortRequests(records: RequestUsage[]): Promise<RequestUsage[]> {
    const batch = 2048;
    let runs: RequestUsage[][] = [];
    let since = Date.now();
    for (let start = 0; start < records.length; start += batch) {
      if (Date.now() - since >= 4) { await usageYield(); this.check(); since = Date.now(); }
      runs.push(records.slice(start, start + batch).filter((item) => Number.isFinite(item.startedAt)).sort(compareUsage));
    }
    // Sort bounded runs and merge cooperatively. This index is built once per
    // selected scope, independently of which page or filters requested it.
    while (runs.length > 1) {
      const merged: RequestUsage[][] = [];
      for (let i = 0; i < runs.length; i += 2) {
        const left = runs[i]; const right = runs[i + 1];
        if (!right) { merged.push(left); continue; }
        const ordered: RequestUsage[] = [];
        let a = 0, b = 0;
        while (a < left.length || b < right.length) {
          if (ordered.length % batch === 0 && Date.now() - since >= 4) {
            await usageYield(); this.check(); since = Date.now();
          }
          if (a < left.length && (b === right.length || compareUsage(left[a], right[b]) <= 0)) { ordered.push(left[a++]); }
          else { ordered.push(right[b++]); }
        }
        merged.push(ordered);
      }
      runs = merged;
    }
    this.check();
    return runs[0] || [];
  }
}

import { HubCategory, HubEntry, hubKey } from '../model/SkillHub';
import { Cancellation } from '../services/Cancellation';
import { HUB_PAGE_SIZE, SkillHub } from '../services/SkillHub';

@Observed
export class SkillMarketViewModel {
  keyword: string = '';
  category: string = '';
  sort: string = 'downloads';
  hidePaid: boolean = false;
  noKey: boolean = false;
  categories: HubCategory[] = [];
  entries: HubEntry[] = [];
  duplicateSlugs: string[] = [];
  total: number = 0;
  page: number = 0;
  more: boolean = false;
  busy: boolean = false;
  slow: boolean = false;
  error: string = '';
  categoryError: string = '';
  private listing?: Cancellation;
  private dictionary?: Cancellation;
  private timer: number = -1;

  async loadCategories(client: SkillHub): Promise<void> {
    this.dictionary?.cancel();
    const signal = new Cancellation();
    this.dictionary = signal;
    this.categoryError = '';
    try {
      const categories = await client.categories(signal);
      if (!signal.cancelled) { this.categories = categories; }
    } catch (error) {
      if (!signal.cancelled) { this.categoryError = (error as Error).message; }
    }
  }

  search(client: SkillHub, value: string, delay: boolean): void {
    if (!!value.trim() !== !!this.keyword.trim()) { this.sort = value.trim() ? 'score' : 'downloads'; }
    this.keyword = value;
    this.reset(client, delay);
  }

  submit(client: SkillHub, value: string): void {
    if (this.keyword !== value || this.error) { this.search(client, value, false); }
    else if (this.busy && !this.listing) {
      clearTimeout(this.timer);
      this.next(client);
    }
  }

  applyFilters(client: SkillHub, category: string, hidePaid: boolean, noKey: boolean): void {
    const hide = hidePaid && category !== 'pay-skill';
    if (this.category === category && this.hidePaid === hide && this.noKey === noKey) { return; }
    this.category = category;
    this.hidePaid = hide;
    this.noKey = noKey;
    this.reset(client);
  }

  clearFilters(): void {
    this.hidePaid = false; this.noKey = false; this.category = '';
  }

  reset(client: SkillHub, delay: boolean = false): void {
    clearTimeout(this.timer);
    this.listing?.cancel();
    this.listing = undefined;
    this.slow = false;
    this.entries = []; this.duplicateSlugs = []; this.error = ''; this.page = 0; this.more = false; this.total = 0; this.busy = true;
    if (delay) { this.timer = setTimeout(() => this.next(client), 450); }
    else { this.next(client); }
  }

  async next(client: SkillHub, retry: boolean = false): Promise<void> {
    if (this.listing && !retry) { return; }
    this.listing?.cancel();
    const signal = new Cancellation();
    this.listing = signal;
    this.busy = true; this.error = ''; this.slow = false;
    const slowTimer = setTimeout(() => { if (this.listing === signal) { this.slow = true; } }, 5000);
    try {
      const result = await client.search(this.keyword, this.category, this.sort, this.page + 1, signal, HUB_PAGE_SIZE,
        { hidePaid: this.hidePaid, noKey: this.noKey });
      if (signal.cancelled) { return; }
      // A slug can be listed by several publishers. Never collapse distinct owners.
      const seen = new Set(this.entries.map((item) => hubKey(item)));
      const fresh = result.entries.filter((item) => {
        const id = hubKey(item);
        if (seen.has(id)) { return false; }
        seen.add(id);
        return true;
      });
      const slugs = new Set(this.entries.map((item) => item.slug));
      const duplicates = new Set(this.duplicateSlugs);
      for (const item of fresh) {
        if (slugs.has(item.slug)) { duplicates.add(item.slug); }
        slugs.add(item.slug);
      }
      this.duplicateSlugs = Array.from(duplicates);
      this.entries = this.entries.concat(fresh);
      this.total = result.total;
      this.page++;
      this.more = result.entries.length > 0 && this.page * HUB_PAGE_SIZE < this.total;
    } catch (error) {
      if (!signal.cancelled) { this.error = (error as Error).message; }
    } finally {
      clearTimeout(slowTimer);
      if (this.listing === signal) { this.busy = false; this.slow = false; this.listing = undefined; }
    }
  }

  cancel(): void {
    clearTimeout(this.timer);
    this.listing?.cancel(); this.dictionary?.cancel();
    this.listing = undefined;
    this.busy = false; this.slow = false;
  }
}

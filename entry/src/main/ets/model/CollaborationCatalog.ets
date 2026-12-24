import { CollaborationControls, CollaborationPacket, CollaborationThread, MAX_PACKET_CHARS } from './DeviceCollaboration';
import { t } from './I18n';

// A receiver keeps one unfinished revision per connection. Bound it even if the sender never completes it.
const MAX_CATALOG_PAGES = 32;

export function catalogError(error: string): CollaborationPacket {
  return { version: 2, kind: 'catalog', threads: [], error };
}

export function catalogPackets(threads: CollaborationThread[], controls: CollaborationControls | undefined,
  revision: number): CollaborationPacket[] {
  const packet: CollaborationPacket = { version: 2, kind: 'catalog', threads: [], controls };
  let total = JSON.stringify(packet).length;
  const lengths: number[] = [];
  for (const thread of threads) {
    // Never allocate a string for the entire library just to find out it needs paging.
    const length = JSON.stringify(thread).length;
    total += length + (lengths.length ? 1 : 0);
    if (total > MAX_PACKET_CHARS * MAX_CATALOG_PAGES) { return [catalogError(t('会话列表超出设备协同传输上限。'))]; }
    lengths.push(length);
  }
  if (total <= MAX_PACKET_CHARS) { packet.threads = threads; return [packet]; }

  const pages: CollaborationPacket[] = [];
  let start = 0;
  // Include JSON escaping, commas and the longest possible page header in the budget.
  while (start < threads.length && pages.length < MAX_CATALOG_PAGES) {
    const page: CollaborationPacket = { version: 2, kind: 'catalog', threads: [], controls: start ? undefined : controls,
      page: { revision, index: pages.length, count: MAX_CATALOG_PAGES } };
    let length = JSON.stringify(page).length;
    let end = start;
    while (end < threads.length) {
      length += lengths[end] + (end === start ? 0 : 1);
      if (length > MAX_PACKET_CHARS) { break; }
      end++;
    }
    if (end === start) { break; }
    page.threads = threads.slice(start, end);
    pages.push(page);
    start = end;
  }
  if (start < threads.length || pages.length < 2) {
    return [catalogError(t('会话列表超出设备协同传输上限。'))];
  }
  for (const page of pages) { page.page!.count = pages.length; }
  return pages;
}

export class CatalogReceiver {
  private revision: number = -1;
  private next: number = 0;
  private pending?: CollaborationPacket;

  accept(packet: CollaborationPacket): CollaborationPacket | undefined {
    if (!Array.isArray(packet.threads)) { throw new Error('Invalid catalog'); }
    const page = packet.page;
    if (!page) {
      this.pending = undefined;
      return packet;
    }
    if (!Number.isSafeInteger(page.revision) || page.revision < 0 || !Number.isInteger(page.count) ||
      page.count < 2 || page.count > MAX_CATALOG_PAGES || !Number.isInteger(page.index) ||
      page.index < 0 || page.index >= page.count || !packet.threads.length || packet.error) {
      throw new Error('Invalid catalog page');
    }
    if (!page.index) {
      if (page.revision <= this.revision) { throw new Error('Stale catalog revision'); }
      this.revision = page.revision;
      this.next = 1;
      this.pending = { version: 2, kind: 'catalog', threads: packet.threads.slice(), controls: packet.controls, page };
      return undefined;
    }
    const pending = this.pending;
    if (!pending || page.revision !== this.revision || page.count !== pending.page?.count || page.index !== this.next ||
      packet.controls !== undefined) { throw new Error('Unexpected catalog page'); }
    for (const thread of packet.threads) { pending.threads!.push(thread); }
    if (++this.next !== page.count) { return undefined; }
    this.pending = undefined;
    pending.page = undefined;
    return pending;
  }
}

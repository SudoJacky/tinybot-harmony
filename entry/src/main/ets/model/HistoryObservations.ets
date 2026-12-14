import { ModelMessage, ToolExecution } from './Agent';

// Scan completed turns newest first. Only the request copy is shortened. A later retained
// receipt survives any prefix cut that keeps the earlier call.
const MIN_RECEIPT_CHARS = 2048;
const READ_TOOLS: string[] = ['read_file', 'read_web', 'search_web', 'read_attachment', 'read_reference', 'read_skill', 'browser_snapshot'];

interface Page { url: string; text: string; snapshotId: string; truncated?: boolean; }
interface Receipt {
  path?: string;
  written?: boolean;
  page?: Page;
  conclusion?: Object;
  error?: Object;
  truncated?: boolean;
  linksTruncated?: boolean;
}

export class HistoryObservations {
  private writes = new Set<string>();
  private reads = new Map<string, Map<string, string>>();
  private pages = new Map<string, Page>();

  project(message: ModelMessage, tool: ToolExecution): void {
    if (tool.status !== 'complete') { return; }
    const name = tool.call.function.name;
    const write = name === 'write_file' || name === 'edit_file';
    if (!write && (message.content.length < MIN_RECEIPT_CHARS || !READ_TOOLS.includes(name))) { return; }
    // Older receipts can be plain text. Opaque payloads have no reliable completion metadata.
    let receipt: Receipt;
    try { receipt = JSON.parse(message.content) as Receipt; } catch (_) { return; }
    if (!receipt || typeof receipt !== 'object' || Array.isArray(receipt) || receipt.conclusion ||
      receipt.error || receipt.truncated || receipt.linksTruncated || receipt.page?.truncated) { return; }
    if (write) {
      if (receipt.written === true && typeof receipt.path === 'string') { this.writes.add(receipt.path); }
      return;
    }
    const size = message.content.length;
    if (name === 'read_file' && receipt.path && this.writes.has(receipt.path)) {
      message.content = JSON.stringify({ path: receipt.path, originalChars: size,
        history: 'Superseded file read omitted after a successful write. Read the current file before editing.' });
      return;
    }
    if (name === 'browser_snapshot') {
      const page = receipt.page;
      if (!page?.url || !page.snapshotId || typeof page.text !== 'string' || !page.text.trim()) { return; }
      const newer = this.pages.get(page.url);
      if (!newer || newer.text !== page.text) { this.pages.set(page.url, page); return; }
      message.content = JSON.stringify({ url: page.url, originalChars: size,
        history: 'Stale controls omitted. Identical page text in later snapshot. Take a fresh snapshot before acting.',
        laterSnapshotId: newer.snapshotId });
      return;
    }
    let seen = this.reads.get(name);
    if (!seen) { seen = new Map<string, string>(); this.reads.set(name, seen); }
    const later = seen.get(message.content);
    if (!later) { seen.set(message.content, tool.call.id); return; }
    message.content = JSON.stringify({ originalChars: size, history: 'Identical observation retained in a later tool result.', laterCallId: later });
  }
}

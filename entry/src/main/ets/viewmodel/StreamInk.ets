import { MarkdownBlock, MarkdownSpan } from '../model/Markdown';

// A closing marker can arrive one character at a time. Preview only the
// unfinished line and never pass the synthetic closer to history or the parser cache.
export function liveInline(text: string): string {
  if (!/[*_`~]/.test(text)) { return text; }
  const tokens = /\\.|\*\*|__|~~|`/g;
  tokens.lastIndex = text.lastIndexOf('\n') + 1;
  let opening = -1;
  let marker = '';
  let match = tokens.exec(text);
  while (match) {
    const token = match[0];
    if (token === marker) {
      marker = '';
    } else if (!marker && token[0] !== '\\' && !/\s/.test(text.charAt(tokens.lastIndex)) &&
      !(token === '__' && /[a-zA-Z0-9_]/.test(text.charAt(match.index - 1)))) {
      marker = token;
      opening = match.index;
    }
    match = tokens.exec(text);
  }
  if (!marker) { return text; }
  const tail = text.slice(opening + marker.length);
  if (!tail) { return text.slice(0, opening); }
  if (tail.includes(marker[0])) {
    return tail.indexOf(marker[0]) === tail.length - 1 && tail.length > 1 ? text + marker[0] : text;
  }
  return text + marker;
}

export interface InkSpan extends MarkdownSpan {
  arrived?: number;
}

interface Arrival {
  start: number;
  at: number;
}

// Colour only the leading edge of a live reply. The parser and the selectable
// Text always see all of the content, even when the provider sends a large batch.
export class StreamInk {
  static readonly duration: number = 152;
  private key: string = '';
  private arrivals: Arrival[] = [];

  append(previous: MarkdownBlock[], next: MarkdownBlock[], now: number): boolean {
    const index = next.length - 1;
    const block = next[index];
    if (!block || next.length < previous.length ||
      !['text', 'heading', 'list', 'quote'].includes(block.kind)) { return false; }
    const before = previous[index];
    if (before && (before.kind !== block.kind || !block.text.startsWith(before.text))) { return false; }
    // Never replay a restored paragraph, a rewrite or a completed block.
    const start = before?.text.length || 0;
    if (start >= block.text.length) { return false; }
    const key = index.toString();
    this.arrivals = this.key === key ? this.arrivals.filter(item => now - item.at < StreamInk.duration).slice(-3) : [];
    this.key = key;
    this.arrivals.push({ start: Math.max(start, block.text.length - 16), at: now });
    return true;
  }

  live(now: number): boolean {
    const last = this.arrivals[this.arrivals.length - 1];
    return !!last && now >= last.at && now - last.at < StreamInk.duration;
  }

  // Split only a verbatim plain suffix. Leave shaping, links, code, math,
  // marked text and grapheme clusters at unsafe boundaries to the native Text.
  spans(key: string, source: string, spans: MarkdownSpan[]): InkSpan[] {
    if (key !== this.key) { return spans; }
    const tail = spans[spans.length - 1];
    if (!tail || tail.kind !== 'text' || tail.marked || tail.url || !source.endsWith(tail.text)) { return spans; }
    const result: InkSpan[] = spans.slice(0, -1);
    const base = source.length - tail.text.length;
    let cursor = base;
    let arrived: number | undefined = undefined;
    for (const item of this.arrivals) {
      const start = Math.max(base, item.start);
      if (start > cursor) {
        if (!this.canSplit(source, start)) { continue; }
        result.push({ kind: 'text', url: '', text: source.slice(cursor, start), arrived });
        cursor = start;
      }
      arrived = item.at;
    }
    result.push({ kind: 'text', url: '', text: source.slice(cursor), arrived });
    return result;
  }

  private canSplit(text: string, index: number): boolean {
    // A boundary next to a surrogate, combining mark, joiner or complex script
    // stays in a single span. Prefer an immediate glyph over a broken sequence.
    return /^[\x20-\x7e\u3000-\u303f\u3400-\u9fff\uff01-\uff5e]{2}$/.test(text.slice(index - 1, index + 1));
  }

  static opacity(elapsed: number, strength: number): number {
    const progress = Math.min(1, Math.max(0, elapsed / StreamInk.duration));
    return 1 - 0.54 * Math.min(1, Math.max(0, strength)) * (1 - progress) * (1 - progress);
  }
}

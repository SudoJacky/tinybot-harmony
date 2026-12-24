export interface MarkdownBlock { kind: string; text: string; level: number; rows: string[][]; fenceClosed?: boolean; }
export interface MarkdownSpan { text: string; kind: string; url: string; marked?: boolean; }

// A span may change in place as text streams, links close or a search match moves.
export function markdownSpanKey(span: MarkdownSpan, index: number): string {
  return index + ':' + span.kind + (span.marked ? ':1:' : ':0:') + span.url.length + ':' + span.url + span.text;
}

interface TableTail { rows: string[][]; complete: number; }
interface CodeFence { language: string; close: RegExp; body: number; }
interface MarkdownTail { start: number; offset: number; table?: TableTail; fence?: CodeFence; }
interface MarkdownParse { blocks: MarkdownBlock[]; starts: number[]; tail?: MarkdownTail; }
// Only a whole line turns into an image block; an image written inside prose stays a link.
// HTTPS only: a model reply must not make the app fetch cleartext or local sources.
const IMAGE_LINE: RegExp = /^\s*!\[([^\]]*)\]\((https:\/\/[^\s)]+)(?:\s+"[^"]*")?\)\s*$/;
export function markdownBlocks(source: string): MarkdownBlock[] {
  return parseMarkdown(source.replace(/\r\n/g, '\n')).blocks;
}
export function isMermaidBlock(block: MarkdownBlock): boolean {
  return block.kind === 'code' && block.fenceClosed === true && /^mermaid(?:\s|$)/i.test(block.rows[0][0]);
}
// The editor is opt-in and only offered for complete, labelled programs.
export function linuxCodeLanguage(block: MarkdownBlock): string {
  if (block.kind !== 'code' || !block.fenceClosed || !block.text.trim()) { return ''; }
  const name = block.rows[0][0].split(/\s+/, 1)[0].toLowerCase();
  if (['py', 'python', 'python3'].includes(name)) { return 'python'; }
  if (['sh', 'shell', 'ash', 'bash'].includes(name)) { return 'shell'; }
  if (['js', 'javascript', 'node', 'nodejs', 'mjs', 'cjs'].includes(name)) { return 'javascript'; }
  if (['tsx', 'jsx', 'ts', 'typescript'].includes(name)) { return 'tsx'; }
  return '';
}

function parseMarkdown(source: string, from: number = 0, resume?: MarkdownTail): MarkdownParse {
  const lines = source.slice(from).split('\n');
  const blocks: MarkdownBlock[] = [], starts: number[] = [], offsets: number[] = [];
  let offset = from;
  for (const line of lines) { offsets.push(offset); offset += line.length + 1; }
  let index = 0;
  let tail: MarkdownTail | undefined;

  const readTable = (rows: string[][]): void => {
    const first = index;
    while (index < lines.length && lines[index].includes('|')) { rows.push(tableCells(lines[index++])); }
    blocks.push({ kind: 'table', text: '', level: 0, rows });
    // Even a trailing line without a pipe may turn into a row on the next append.
    if (first < lines.length && index >= lines.length - 1) {
      const complete = rows.length - (index === lines.length ? 1 : 0);
      tail = { start: starts[starts.length - 1], offset: offsets[lines.length - 1], table: { rows, complete } };
    }
  };

  const readCode = (fence: CodeFence): void => {
    const bodyStarted = index < lines.length;
    while (index < lines.length && !fence.close.test(lines[index].trim())) { index++; }
    const closed = index < lines.length;
    const text = source.slice(fence.body, closed ? offsets[index] - 1 : source.length);
    if (closed) { index++; }
    blocks.push({ kind: 'code', text, level: 0, rows: [[fence.language]], fenceClosed: closed });
    // A closing fence without a newline can still become ordinary code.
    if (bodyStarted && index === lines.length) {
      tail = { start: starts[starts.length - 1], offset: offsets[lines.length - 1], fence };
    }
  };

  if (resume) {
    starts.push(resume.start);
    if (resume.table) { readTable(resume.table.rows.slice(0, resume.table.complete)); }
    else if (resume.fence) { readCode(resume.fence); }
  }
  while (index < lines.length) {
    const line = lines[index];
    if (!line.trim()) { index++; continue; }
    // Our export header is metadata, not prose. Fence bodies are consumed below
    // as one block, so examples of the marker inside code remain visible.
    if (/^<!-- tinybot-export-aigc \{[^\r\n]*\} -->$/.test(line)) { index++; continue; }
    starts.push(offsets[index]);
    const fence = line.match(/^\s*(```+|~~~+)(.*)$/);
    if (fence) {
      index++;
      readCode({ language: fence[2].trim(), close: new RegExp('^' + fence[1] + fence[1][0] + '*$'),
        body: offsets[index] ?? source.length });
      continue;
    }
    const math = line.match(/^\s*(\$\$|\\\[)(.*)$/);
    if (math) {
      const close = math[1] === '$$' ? '$$' : '\\]';
      const body: string[] = [math[2]]; const raw: string[] = [line]; index++;
      while (!body[body.length - 1].trimEnd().endsWith(close) && index < lines.length) {
        const next = lines[index++]; body.push(next); raw.push(next);
      }
      const complete = body[body.length - 1].trimEnd().endsWith(close);
      if (complete) { body[body.length - 1] = body[body.length - 1].trimEnd().slice(0, -close.length); }
      // Retain an open display as one block, so incremental updates can revisit its opener.
      blocks.push({ kind: complete ? 'math' : 'math-pending', text: complete ? body.join('\n').trim() : raw.join('\n'), level: 0, rows: [] }); continue;
    }
    if (index + 1 < lines.length && line.includes('|') && /^\s*\|?\s*:?-{3,}/.test(lines[index + 1])) {
      index += 2;
      readTable([tableCells(line)]);
      continue;
    }
    if (/^>\s?/.test(line)) {
      // Consecutive quote lines form one block so the accent bar stays continuous.
      const quoted: string[] = [];
      while (index < lines.length && /^>\s?/.test(lines[index])) { quoted.push(lines[index++].replace(/^>\s?/, '')); }
      blocks.push({ kind: 'quote', text: quoted.join('\n'), level: 0, rows: [] }); continue;
    }
    const image = line.match(IMAGE_LINE);
    if (image) {
      // rows[0] is [alt, url]; an unclosed or still-streaming URL keeps parsing as text.
      blocks.push({ kind: 'image', text: '', level: 0, rows: [[image[1], image[2]]] });
      index++; continue;
    }
    const heading = line.match(/^(#{1,6})\s+(.+)$/);
    const bullet = line.match(/^(\s*)([-*+]|\d+[.)])\s+(.*)$/);
    if (bullet && !/^\s*([-*_])(?:\s*\1){2,}\s*$/.test(line)) {
      // rows[0][0] is the gutter marker: bullet, number or task checkbox; level is the nesting depth.
      const task = bullet[3].match(/^\[([ xX])\]\s+(.*)$/);
      const marker = task ? (task[1] === ' ' ? '☐' : '☑') : /\d/.test(bullet[2]) ? bullet[2].replace(')', '.') : '•';
      blocks.push({ kind: 'list', text: task ? task[2] : bullet[3], rows: [[marker]],
        level: Math.min(3, Math.floor(bullet[1].replace(/\t/g, '  ').length / 2)) });
      index++; continue;
    }
    blocks.push({ kind: heading ? 'heading' : /^\s*([-*_])(?:\s*\1){2,}\s*$/.test(line) ? 'rule' : 'text',
      text: heading ? heading[2] : line, level: heading ? heading[1].length : 0, rows: [] });
    index++;
  }
  return { blocks, starts, tail };
}

function sameRow(a: string[], b: string[]): boolean {
  return a === b || (a.length === b.length && a.every((cell, index) => cell === b[index]));
}

export function sameMarkdownBlock(a: MarkdownBlock, b: MarkdownBlock): boolean {
  if (a.kind !== b.kind || a.text !== b.text || a.level !== b.level ||
    a.fenceClosed !== b.fenceClosed || a.rows.length !== b.rows.length) { return false; }
  if (!a.rows.length || a.rows === b.rows) { return true; }
  // Only append updates share the header. Every row before the tail is immutable.
  if (a.kind === 'table' && a.rows[0] === b.rows[0]) {
    const last = a.rows.length - 1;
    return sameRow(a.rows[last], b.rows[last]);
  }
  return a.rows.every((row, index) => sameRow(row, b.rows[index]));
}

export interface MarkdownUpdate { start: number; blocks: MarkdownBlock[]; cached?: boolean; }

interface CachedMarkdown extends MarkdownParse { weight: number; }
const MIN_CACHED_MARKDOWN_CHARS: number = 1024;
const MARKDOWN_CACHE_WEIGHT: number = 512 * 1024;
const settledMarkdown: Map<string, CachedMarkdown> = new Map();
let markdownCacheWeight: number = 0;

// Keep the final two blocks mutable: a partial table separator may initially
// parse as its own block, then turn the preceding line into a table header.
export class MarkdownDocument {
  private source: string = '';
  private starts: number[] = [];
  private tail?: MarkdownTail;
  update(content: string, settled: boolean = false): MarkdownUpdate {
    const source = content.replace(/\r\n/g, '\n');
    if (source === this.source) { return { start: this.starts.length, blocks: [] }; }
    const cached = settled ? settledMarkdown.get(source) : undefined;
    if (cached) {
      settledMarkdown.delete(source); settledMarkdown.set(source, cached);
      this.source = source; this.starts = cached.starts.slice(); this.tail = undefined;
      return { start: 0, blocks: cached.blocks, cached: true };
    }
    // A CR arriving before its LF belongs to the unfinished final line.
    const append = source.startsWith(this.source) ||
      (this.source.endsWith('\r') && source.startsWith(this.source.slice(0, -1) + '\n'));
    const resume = append ? this.tail : undefined;
    const start = resume ? this.starts.lastIndexOf(resume.start) : append ? Math.max(0, this.starts.length - 2) : 0;
    const parsed = parseMarkdown(source, resume?.offset ?? (append ? this.starts[start] ?? 0 : 0), resume);
    this.starts.length = start;
    for (const position of parsed.starts) { this.starts.push(position); }
    this.tail = parsed.tail;
    this.source = source;
    return { start: start, blocks: parsed.blocks };
  }

  retainComplete(blocks: MarkdownBlock[]): void {
    if (this.source.length < MIN_CACHED_MARKDOWN_CHARS || settledMarkdown.has(this.source)) { return; }
    // Weight accounts for both source text and per-block objects. Keep the cache useful for several replies.
    const weight = this.source.length + 32 * blocks.length;
    if (weight > MARKDOWN_CACHE_WEIGHT / 4) { return; }
    for (const source of settledMarkdown.keys()) {
      if (markdownCacheWeight + weight <= MARKDOWN_CACHE_WEIGHT) { break; }
      markdownCacheWeight -= settledMarkdown.get(source)!.weight;
      settledMarkdown.delete(source);
    }
    settledMarkdown.set(this.source, { starts: this.starts.slice(), blocks: blocks.slice(), weight: weight });
    markdownCacheWeight += weight;
  }
}
function tableCells(line: string): string[] { return line.trim().replace(/^\|/, '').replace(/\|$/, '').split('|').map((cell) => cell.trim()); }
// Bare URLs stop before CJK/fullwidth punctuation and trailing sentence punctuation.
const SPAN_PATTERN: RegExp = new RegExp('!?\\[([^\\]]*)\\]\\((https?://[^\\s)]+|tinybot://go/[a-z][a-z0-9-]*)\\)|\\*\\*([^*]+)\\*\\*|__([^_]+)__|`([^`]+)`|\\*([^*]+)\\*|~~([^~]+)~~|' +
  '(https?://[^\\s<>()\\[\\]\\u3000-\\u303f\\uff01-\\uff1f]*[^\\s<>()\\[\\].,;:!?\'"\\u3000-\\u303f\\uff01-\\uff1f])');
export function markdownSpans(text: string): MarkdownSpan[] {
  if (!text.includes('$') && !text.includes('\\(')) { return plainSpans(text); }
  const spans: MarkdownSpan[] = [];
  // Consume the earliest token, so code protects delimiters and math protects TeX asterisks.
  const protectedToken = /(`+)[\s\S]*?\1|!?\[[^\]]*\]\((?:https?:\/\/[^\s)]+|tinybot:\/\/go\/[a-z][a-z0-9-]*)\)|\*\*[^*]+\*\*|__[^_]+__|\*[^*]+\*|~~[^~]+~~/g;
  let start = 0; let index = 0; let match = protectedToken.exec(text);
  while (index < text.length) {
    if (match && index === match.index) {
      spans.push(...plainSpans(text.slice(start, index)));
      if (match[1]) { spans.push({ kind: 'code', text: match[0].slice(match[1].length, -match[1].length), url: '' }); }
      else {
        for (const span of plainSpans(match[0])) {
          if (span.kind === 'link') { spans.push(span); }
          else {
            spans.push(...markdownSpans(span.text).map((part: MarkdownSpan): MarkdownSpan => {
              return { text: part.text, kind: part.kind === 'math' ? 'math' : span.kind, url: part.url };
            }));
          }
        }
      }
      index += match[0].length; start = index; match = protectedToken.exec(text); continue;
    }
    const paren = text.slice(index, index + 2) === '\\(';
    const dollar = text[index] === '$' && text[index + 1] !== '$' && text[index - 1] !== '$';
    if ((!paren && !dollar) || escaped(text, index) || (dollar && /\s/.test(text[index + 1] || ' '))) { index++; continue; }
    const size = paren ? 2 : 1; const close = paren ? '\\)' : '$'; let end = index + size;
    while (end < text.length && text[end] !== '\n') {
      // An unmatched currency marker must not consume a later code span or link.
      if (dollar && match && end === match.index && (match[1] || /^!?\[/.test(match[0]))) { end = text.length; break; }
      if (text.slice(end, end + size) === close && !escaped(text, end)) {
        if (paren || (!/\s/.test(text[end - 1]) && !/[\d$]/.test(text[end + 1] || ''))) { break; }
        end = text.length; break;
      }
      end++;
    }
    if (end === text.length || text[end] === '\n') { index += size; continue; }
    spans.push(...plainSpans(text.slice(start, index)));
    spans.push({ kind: 'math', text: text.slice(index + size, end), url: '' });
    index = end + size; start = index;
    protectedToken.lastIndex = index; match = protectedToken.exec(text);
  }
  spans.push(...plainSpans(text.slice(start)));
  return spans;
}
function escaped(text: string, index: number): boolean {
  let slashes = 0;
  while (index > 0 && text[--index] === '\\') { slashes++; }
  return slashes % 2 === 1;
}
function plainSpans(text: string): MarkdownSpan[] {
  const spans: MarkdownSpan[] = []; const pattern = new RegExp(SPAN_PATTERN.source, 'g');
  let start = 0; let match = pattern.exec(text);
  while (match) {
    if (match.index > start) { spans.push({ text: text.slice(start, match.index), kind: 'text', url: '' }); }
    // Capturing groups are undefined when they do not take part in the match.
    const groups: (string | undefined)[] = match;
    const link = groups[1] !== undefined; const bare = groups[8] !== undefined;
    const url = link ? groups[2] || '' : bare ? groups[8] || '' : '';
    // An inline image without alt text keeps its URL as the visible link label.
    const label = link ? (groups[1] || url) : groups[3] || groups[4] || groups[5] || groups[6] || groups[7] || groups[8] || '';
    const bold = groups[3] !== undefined || groups[4] !== undefined;
    // A whole link wrapped in emphasis is common in model replies. Reuse the
    // normal link grammar without recursively parsing arbitrary nested markup.
    const inner = bold && (label.startsWith('[') || label.startsWith('http')) ? label.match(SPAN_PATTERN) : null;
    if (inner && inner[0] === label && (inner[2] || inner[8])) {
      spans.push({ text: inner[1] || inner[2] || label, kind: 'link', url: inner[2] || inner[8] });
    } else {
      spans.push({ text: label, kind: link || bare ? 'link' : bold ? 'bold' :
        groups[5] !== undefined ? 'code' : groups[7] !== undefined ? 'strike' : 'italic', url: url });
    }
    start = match.index + match[0].length; match = pattern.exec(text);
  }
  if (start < text.length) { spans.push({ text: text.slice(start), kind: 'text', url: '' }); }
  return spans;
}

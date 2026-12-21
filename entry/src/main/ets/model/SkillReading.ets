import { hubBinary, hubCount, HubFile } from './SkillHub';
import { t } from './I18n';

export function skillFileCount(count: number): string {
  return count === 1 ? t('1 个文件') : t('{0} 个文件', [count]);
}

export function skillCharacters(count: number): string {
  return count === 1 ? t('1 字符') : t('{0} 字符', [count]);
}

export function skillResultCount(count: number): string {
  return count === 1 ? t('1 项') : t('{0} 项', [hubCount(count)]);
}

export function skillFileKind(path: string): string {
  if (/\.(png|jpe?g|gif|webp|bmp|ico|avif|heic|svg)$/i.test(path)) { return 'images'; }
  if (/\.(txt|mdx?|markdown|rst|docx?|pdf|rtf|pptx?)$/i.test(path)) { return 'documents'; }
  if (/\.(json[l5]?|ya?ml|toml|csv|tsv|xlsx?|xml|ini)$/i.test(path)) { return 'data'; }
  if (/\.(py|bash|sh|zsh|[cm]?js|tsx?|jsx|ets|css|html?|java|cpp|rs|sql|go|rb|php)$/i.test(path)) { return 'code'; }
  return hubBinary(path) ? 'assets' : 'other';
}

export function skillFileTypeLabel(kind: string): string {
  if (kind === 'images') { return t('图片'); }
  if (kind === 'documents') { return t('文档'); }
  if (kind === 'code') { return t('代码'); }
  if (kind === 'data') { return t('数据'); }
  if (kind === 'assets') { return t('附件'); }
  return kind ? t('其他') : t('全部类型');
}

export function skillFileSummary(files: HubFile[]): string {
  const counts = new Map<string, number>();
  for (const file of files) {
    const kind = skillFileKind(file.path);
    counts.set(kind, (counts.get(kind) || 0) + 1);
  }
  return Array.from(counts.keys()).map((kind) => skillFileTypeLabel(kind) + ' ' + counts.get(kind)).join('  ·  ');
}

// Keep complete paragraphs together where possible. Offsets point into the original text,
// so a match can be located on any page, including one that crosses a page boundary.
const PAGE_LENGTH: number = 12000;

export function skillPageStarts(value: string): number[] {
  const starts = [0];
  let cursor = 0;
  while (cursor + PAGE_LENGTH < value.length) {
    let end = cursor + PAGE_LENGTH;
    const tail = value.slice(end - 1200, end);
    const gap = tail.lastIndexOf('\n\n');
    const line = gap < 0 ? tail.lastIndexOf('\n') : gap + 1;
    if (line >= 0) { end = end - tail.length + line + 1; }
    else if (/[\uDC00-\uDFFF]/.test(value.charAt(end)) || value.slice(end - 1, end + 1) === '\r\n') { end--; }
    starts.push(end);
    cursor = end;
  }
  return starts;
}

export function skillReadPage(source: string, path: string, first: boolean): string {
  if (!first || path !== 'SKILL.md') { return source; }
  // Frontmatter stays available in Source and in the exported file.
  const header = /^\uFEFF?---\r?\n[\s\S]*?\n---\r?\n/.exec(source);
  return header && source.slice(header[0].length).trim() ? source.slice(header[0].length) : source;
}

function literalExpression(value: string): RegExp {
  return new RegExp(value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'giu');
}

// Index common searches once. A repeated character in a large source file can have millions of
// matches, so bound the counter's memory and continue navigating the entire text on demand.
const COUNT_LIMIT: number = 1000;

export class SkillTextSearch {
  private offsets: number[] = [];
  private text: string;
  private needle: string;

  constructor(text: string, needle: string) {
    this.text = text;
    this.needle = needle;
    if (!needle) { return; }
    const literal = literalExpression(needle);
    while (this.offsets.length < COUNT_LIMIT) {
      const found = literal.exec(text);
      if (!found) { break; }
      this.offsets.push(found.index);
    }
  }

  step(current: number, backwards: boolean): number {
    const count = this.offsets.length;
    if (!count) { return -1; }
    if (count === COUNT_LIMIT) { return findSkillText(this.text, this.needle, current, backwards); }
    const index = this.offsets.indexOf(current);
    if (index < 0) { return this.offsets[backwards ? count - 1 : 0]; }
    return this.offsets[(index + count + (backwards ? -1 : 1)) % count];
  }

  label(current: number): string {
    if (current < 0) { return ''; }
    if (this.offsets.length === COUNT_LIMIT) { return (COUNT_LIMIT - 1) + '+'; }
    return (this.offsets.indexOf(current) + 1) + ' / ' + this.offsets.length;
  }
}

export function findSkillText(text: string, needle: string, current: number, backwards: boolean): number {
  if (!needle) { return -1; }
  const literal = literalExpression(needle);
  if (!backwards) {
    literal.lastIndex = current < 0 ? 0 : current + needle.length;
    const next = literal.exec(text);
    if (next || current < 0) { return next?.index ?? -1; }
    return literal.exec(text)?.index ?? -1;
  }
  // Walk backwards through overlapping windows so Previous remains cheap near the end.
  let end = current > 0 ? current : text.length;
  for (let pass = 0; pass < 2; pass++) {
    while (end > 0) {
      const start = Math.max(0, end - PAGE_LENGTH);
      const window = text.slice(start, end + needle.length - 1);
      let last = -1;
      literal.lastIndex = 0;
      let match = literal.exec(window);
      while (match && start + match.index < end) {
        last = start + match.index;
        match = literal.exec(window);
      }
      if (last >= 0) { return last; }
      end = start;
    }
    if (current <= 0) { break; }
    end = text.length;
  }
  return -1;
}

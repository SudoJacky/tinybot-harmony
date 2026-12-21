import { builtinSkillInfo } from './BuiltinSkills';
import { t } from './I18n';
import { SkillData } from './Skills';

export interface SkillQuery { start: number; end: number; text: string; token: string; }
export interface SkillDraft { text: string; caret: number; }

export function skillQuery(text: string, caret: number = text.length): SkillQuery | undefined {
  if (!Number.isInteger(caret) || caret < 0 || caret > text.length) { return undefined; }
  const start = text.lastIndexOf('$', caret - 1);
  if (start < 0 || start >= caret || (start > 0 && !/[\s，。！？；：、（《【「『“‘(]/.test(text[start - 1]))) {
    return undefined;
  }
  // Match the whole mention while editing its prefix. Stop at surrounding prose,
  // including CJK punctuation without spaces. Numeric starts are currency.
  const token = /^\$(?:[\p{L}_](?:[\p{L}\p{M}\p{N}_+#-]|[./](?=[\p{L}\p{N}_]))*)?/u.exec(text.slice(start))![0];
  const end = start + token.length;
  if (caret > end || (token === '$' && /\p{N}/u.test(text.charAt(start + 1)))) { return undefined; }
  return { start: start, end: end, text: text.slice(start + 1, caret), token: token };
}

export function skillDisplayName(skill: SkillData): string {
  const builtin = builtinSkillInfo(skill);
  return builtin ? t(builtin.title) : (skill.source?.hub && !skill.source.modified && skill.source.title) || skill.name;
}

export function skillDescription(skill: SkillData): string {
  return builtinSkillInfo(skill) ? t(skill.description) : skill.description;
}

export interface SkillFragment { text: string; hit: boolean; }

// Show why a long description matched, even when the term would fall beyond the card's two lines.
export function skillFragments(value: string, query: string, title: boolean): SkillFragment[] {
  const text = value.replace(/\s+/g, ' ');
  if (!query.trim()) { return [{ text: text, hit: false }]; }
  const terms = query.trim().split(/\s+/).filter((word) => word.length <= text.length);
  if (!terms.length) { return [{ text: text, hit: false }]; }
  const expression = terms.sort((a, b) => b.length - a.length)
    .map((word) => word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|');
  const literal = new RegExp(expression, 'giu');
  let match = literal.exec(text);
  if (!match) { return [{ text: text, hit: false }]; }
  let start = !title && match.index > 20 ? match.index - 10 : 0;
  if (start && /[\uDC00-\uDFFF]/.test(text.charAt(start))) { start--; }
  const parts: SkillFragment[] = [];
  let cursor = start;
  // Only build spans for the visible portion. The rest stays available as plain text.
  while (match && match.index < start + 160) {
    if (match.index > cursor) {
      parts.push({ text: (cursor === start && start ? '…' : '') + text.slice(cursor, match.index), hit: false });
    }
    parts.push({ text: match[0], hit: true });
    cursor = literal.lastIndex;
    match = literal.exec(text);
  }
  if (cursor < text.length) { parts.push({ text: text.slice(cursor), hit: false }); }
  return parts;
}

interface SkillMatch { skill: SkillData; rank: number; }

// Rank the same way in the composer and in My skills. Preserve library order for equal matches.
export function matchingSkills(skills: SkillData[], query: string, includeDisabled: boolean = false): SkillData[] {
  const search = query.trim().toLowerCase();
  const available = includeDisabled ? skills : skills.filter((skill) => skill.enabled);
  if (!search) { return available; }
  const terms = search.split(/\s+/);
  const found: SkillMatch[] = [];
  for (const skill of available) {
    const hub = skill.source?.hub;
    const names = [skill.name, skillDisplayName(skill), hub?.slug || ''].map((value) => value.toLowerCase());
    const parts = names.concat([(hub?.owner || '').toLowerCase(), (hub?.namespace || '').toLowerCase(),
      skillDescription(skill).toLowerCase()]);
    if (!terms.every((term) => parts.some((part) => part.includes(term)))) { continue; }
    const rank = names.includes(search) ? 0 : names.some((name) => name.startsWith(search)) ? 1 :
      terms.every((term) => names.some((name) => name.includes(term))) ? 2 : 3;
    found.push({ skill: skill, rank: rank });
  }
  return found.sort((a, b) => a.rank - b.rank).map((hit) => hit.skill);
}

// Keep the existing single-Skill command and stored expansion semantics for every entry point.
export function skillDraft(text: string, name: string, query?: SkillQuery): SkillDraft {
  let body = text;
  let caret = text.length;
  if (query) {
    let suffix = text.slice(query.end);
    let prefix = text.slice(0, query.start);
    if (prefix.endsWith(' ') && suffix.startsWith(' ')) { suffix = suffix.slice(1); }
    if (prefix.endsWith(' ') && /^[，。！？；：、）》】」』”’.,!?;:)]/.test(suffix)) { prefix = prefix.slice(0, -1); }
    body = prefix + suffix; caret = prefix.length;
  }
  const command = /^\/skill:[^\s]+\s*/.exec(body)?.[0] || '';
  body = body.slice(command.length); caret = Math.max(0, caret - command.length);
  if (query) {
    const whitespace = /^\s*/.exec(body)?.[0].length || 0;
    body = body.slice(whitespace); caret = Math.max(0, caret - whitespace);
  }
  const prefix = '/skill:' + name + ' ';
  return { text: prefix + body, caret: prefix.length + caret };
}

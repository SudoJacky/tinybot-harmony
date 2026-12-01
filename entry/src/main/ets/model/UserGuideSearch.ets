import { USER_GUIDE_PAGES } from './BuiltinSkillCatalog';
import { GuideLink, passageLinks } from './UserGuideLinks';
import { SkillFile } from './Skills';

const PASSAGE_LENGTH = 1200;
const MAX_MATCHES = 3;

export interface UserGuideMatch { path: string; heading: string; offset: number; content: string; links?: GuideLink[]; }
interface Passage { match: UserGuideMatch; heading: string; text: string; topics: string; }
interface RankedPassage { passage: Passage; score: number; }
let index: Passage[] | undefined;

function normalize(text: string): string {
  return text.normalize('NFKC').toLowerCase();
}

// The manual's task tables already connect everyday questions to the section
// that answers them. Index those phrases on the destination as well.
function guideTopics(): Map<string, string> {
  const topics = new Map<string, string>();
  const overview = USER_GUIDE_PAGES.find((page: SkillFile) => page.path === 'guide/index.md');
  if (!overview) { throw new Error('Missing guide/index.md'); }
  for (const row of overview.content.split('\n')) {
    if (!row.startsWith('|')) { continue; }
    const cells = row.split('|');
    if (cells.length !== 4) { continue; }
    const links = /\[([^\]]+)\]\(\/([\w/-]+)(?:#([^)]+))?\)/g;
    let link: RegExpExecArray | null;
    while ((link = links.exec(cells[2])) !== null) {
      const key = link[2] + '.md#' + (link[3] || '');
      topics.set(key, (topics.get(key) || '') + ' ' + normalize(cells[1] + ' ' + link[1]));
    }
  }
  return topics;
}

function addSection(passages: Passage[], page: SkillFile, heading: string, start: number, end: number, topics: string): void {
  for (let offset = start; offset < end;) {
    let stop = Math.min(offset + PASSAGE_LENGTH, end);
    if (stop < end) {
      // Keep a list or paragraph intact when it fits, otherwise split on a line.
      const paragraph = page.content.lastIndexOf('\n\n', stop - 2);
      const line = page.content.lastIndexOf('\n', stop - 1);
      if (paragraph >= offset + PASSAGE_LENGTH / 2) { stop = paragraph + 2; }
      else if (line > offset) { stop = line + 1; }
    }
    const content = page.content.slice(offset, stop);
    if (content.trim()) {
      const match: UserGuideMatch = { path: page.path, heading: heading, offset: offset, content: content };
      passages.push({ match: match, heading: offset === start ? normalize(heading) : '', text: normalize(content),
        topics: offset === start ? topics : '' });
    }
    offset = stop;
  }
}

function guideIndex(): Passage[] {
  if (index) { return index; }
  const passages: Passage[] = [];
  const topics = guideTopics();
  for (const page of USER_GUIDE_PAGES) {
    let heading = '', start = 0, offset = 0, fence = '', sectionTopics = '';
    for (const line of page.content.split('\n')) {
      const marker = /^ {0,3}(`{3,}|~{3,})(.*)$/.exec(line);
      if (marker) {
        if (!fence) { fence = marker[1]; }
        else if (marker[1].startsWith(fence) && !marker[2].trim()) { fence = ''; }
      } else if (!fence) {
        const title = /^#{1,6}\s+(.+)$/.exec(line);
        if (title) {
          addSection(passages, page, heading, start, offset, sectionTopics);
          heading = title[1].trim(); start = offset;
          const anchor = line.startsWith('# ') ? '' : normalize(heading).replace(/\s+/g, '-');
          sectionTopics = topics.get(page.path + '#' + anchor) || '';
        }
      }
      offset += line.length + 1;
    }
    addSection(passages, page, heading, start, page.content.length, sectionTopics);
  }
  index = passages;
  return passages;
}

function queryTerms(query: string): string[] {
  const terms = new Set<string>();
  // A Chinese question has no word separators. Overlapping pairs let the same
  // feature match in “如何导入会话” and “导入 DeepSeek 会话”.
  const words = query.replace(/怎么|如何|请问|我想|能不能|可不可以/g, ' ').match(/[\u3400-\u9fff]+|[a-z0-9]+/g) || [];
  for (const word of words) {
    if (word.length > 1 && /^[\u3400-\u9fff]/.test(word)) {
      for (let i = 1; i < word.length; i++) { terms.add(word.slice(i - 1, i + 1)); }
    } else {
      terms.add(word);
    }
  }
  return Array.from(terms);
}

export function searchUserGuide(query: string): UserGuideMatch[] {
  const phrase = normalize(query.trim());
  const passages = guideIndex();
  const terms = queryTerms(phrase);
  const weights = terms.map((term: string): number => {
    const count = passages.filter((p: Passage) => p.text.includes(term) || p.topics.includes(term)).length;
    return Math.log(1 + passages.length / Math.max(count, 1));
  });
  const ranked: RankedPassage[] = [];
  for (const passage of passages) {
    let score = 0, hits = 0;
    for (let i = 0; i < terms.length; i++) {
      const term = terms[i];
      const inTopic = passage.topics.includes(term);
      if (!inTopic && !passage.text.includes(term)) { continue; }
      hits++;
      let strength = inTopic && passage.match.offset > 0 ? 2 : 1;
      if (passage.heading.includes(term)) { strength = 4; }
      score += weights[i] * strength;
    }
    if (hits > 0) {
      if (passage.text.includes(phrase)) { score *= 1.5; }
      // Prefer the instructions themselves when the table of contents also matches.
      if (passage.match.path === 'guide/index.md') { score *= 0.6; }
      ranked.push({ passage: passage, score: score * hits });
    }
  }
  ranked.sort((a: RankedPassage, b: RankedPassage): number => b.score - a.score);
  return ranked.slice(0, MAX_MATCHES).filter((item: RankedPassage) => item.score >= ranked[0].score * 0.3)
    .map((item: RankedPassage): UserGuideMatch => {
      const match = item.passage.match;
      return { path: match.path, heading: match.heading, offset: match.offset, content: match.content,
        links: passageLinks(match.path, match.heading, match.content, phrase) };
    });
}
